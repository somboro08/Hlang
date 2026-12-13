package httpapi

import (
	"archive/zip"
	"bytes"
	"context"
	"encoding/json"
	"io"
	"errors"
	"net/http"
	"strings"
	"time"

	"hlang/backend/api/internal/auth"
	"github.com/jackc/pgx/v5"

)

type privacyRequestPayload struct {
	RequestType string `json:"request_type"`
}

func (r *Router) listMyPrivacyRequests(w http.ResponseWriter, req *http.Request) {
	profileResult, err := r.authenticatedProfile(req)
	if err != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "authentication_required"})
		return
	}
	ctx, cancel := contextWithTimeout(req, 5*time.Second)
	defer cancel()

	rows, err := r.db.Query(ctx, `
		SELECT id::text, request_type, status, requested_at, completed_at, completion_note
		FROM privacy_requests
		WHERE user_id = $1::uuid
		ORDER BY requested_at DESC, id DESC
		LIMIT 50
	`, profileResult.ID)
	if err != nil {
		r.logger.Error("list privacy requests failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could_not_list_privacy_requests"})
		return
	}
	defer rows.Close()

	type privacyRequest struct {
		ID string `json:"id"`
		RequestType string `json:"request_type"`
		Status string `json:"status"`
		RequestedAt time.Time `json:"requested_at"`
		CompletedAt *time.Time `json:"completed_at,omitempty"`
		CompletionNote *string `json:"completion_note,omitempty"`
	}
	items := make([]privacyRequest, 0)
	for rows.Next() {
		var item privacyRequest
		if err := rows.Scan(&item.ID, &item.RequestType, &item.Status, &item.RequestedAt, &item.CompletedAt, &item.CompletionNote); err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could_not_list_privacy_requests"})
			return
		}
		items = append(items, item)
	}
	if err := rows.Err(); err != nil {
		r.logger.Error("iterate privacy requests failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could_not_list_privacy_requests"})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"requests": items})
}

func (r *Router) createMyPrivacyRequest(w http.ResponseWriter, req *http.Request) {
	req.Body = http.MaxBytesReader(w, req.Body, 4096)
	decoder := json.NewDecoder(req.Body)
	decoder.DisallowUnknownFields()
	var body privacyRequestPayload
	if err := decoder.Decode(&body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid_privacy_request"})
		return
	}
	var extra any
	if err := decoder.Decode(&extra); !errors.Is(err, io.EOF) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid_privacy_request"})
		return
	}
	body.RequestType = strings.TrimSpace(body.RequestType)
	if body.RequestType != "export" && body.RequestType != "deletion" {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid_privacy_request_type"})
		return
	}
	if body.RequestType == "deletion" {
		identity, ok := auth.IdentityFromContext(req.Context())
		if !ok {
			writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "authentication_required"})
			return
		}
		if !auth.HasRecentAuthentication(identity.AuthTime, time.Now(), 5*time.Minute) {
			writeJSON(w, http.StatusPreconditionRequired, map[string]string{"error": "recent_reauthentication_required"})
			return
		}
	}
	profileResult, err := r.authenticatedProfile(req)
	if err != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "authentication_required"})
		return
	}
	ctx, cancel := contextWithTimeout(req, 5*time.Second)
	defer cancel()

	var id, status string
	var requestedAt time.Time
	err = r.db.QueryRow(ctx, `
		INSERT INTO privacy_requests (user_id, request_type)
		VALUES ($1::uuid, $2)
		ON CONFLICT (user_id, request_type)
			WHERE status IN ('requested', 'processing')
		DO NOTHING
		RETURNING id::text, status, requested_at
	`, profileResult.ID, body.RequestType).Scan(&id, &status, &requestedAt)
	if errors.Is(err, pgx.ErrNoRows) {
		writeJSON(w, http.StatusConflict, map[string]string{"error": "privacy_request_already_open"})
		return
	}
	if err != nil {
		r.logger.Error("create privacy request failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could_not_create_privacy_request"})
		return
	}
	writeJSON(w, http.StatusAccepted, map[string]any{
		"id": id, "request_type": body.RequestType, "status": status, "requested_at": requestedAt,
	})
}

type accountDeletionConfirmationPayload struct {
	Confirmation string `json:"confirmation"`
}

func (r *Router) confirmMyAccountDeletion(w http.ResponseWriter, req *http.Request) {
	req.Body = http.MaxBytesReader(w, req.Body, 1024)
	decoder := json.NewDecoder(req.Body)
	decoder.DisallowUnknownFields()
	var body accountDeletionConfirmationPayload
	if err := decoder.Decode(&body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid_deletion_confirmation"})
		return
	}
	var extra any
	if err := decoder.Decode(&extra); !errors.Is(err, io.EOF) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid_deletion_confirmation"})
		return
	}
	if strings.TrimSpace(body.Confirmation) != "SUPPRIMER" {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "deletion_confirmation_phrase_mismatch"})
		return
	}
	identity, ok := auth.IdentityFromContext(req.Context())
	if !ok {
		writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "authentication_required"})
		return
	}
	if !auth.HasRecentAuthentication(identity.AuthTime, time.Now(), 5*time.Minute) {
		writeJSON(w, http.StatusPreconditionRequired, map[string]string{"error": "recent_reauthentication_required"})
		return
	}
	requestID := strings.TrimSpace(req.PathValue("id"))
	if !validUUID(requestID) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "valid_privacy_request_id_required"})
		return
	}
	profileResult, err := r.authenticatedProfile(req)
	if err != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "authentication_required"})
		return
	}
	ctx, cancel := contextWithTimeout(req, 8*time.Second)
	defer cancel()
	tx, err := r.db.Begin(ctx)
	if err != nil {
		r.logger.Error("begin account deletion confirmation failed", "error", err)
		writeJSON(w, http.StatusServiceUnavailable, map[string]string{"error": "could_not_confirm_deletion"})
		return
	}
	defer tx.Rollback(ctx)

	var status string
	var requestedAt time.Time
	err = tx.QueryRow(ctx, `
		UPDATE privacy_requests
		SET status = 'processing',
			processing_started_at = NULL,
			attempt_count = 0,
			last_error = NULL,
			completed_at = NULL,
			completion_note = NULL
		WHERE id = $1::uuid
			AND user_id = $2::uuid
			AND request_type = 'deletion'
			AND status = 'requested'
		RETURNING status, requested_at
	`, requestID, profileResult.ID).Scan(&status, &requestedAt)
	if errors.Is(err, pgx.ErrNoRows) {
		err = tx.QueryRow(ctx, `
			SELECT status, requested_at FROM privacy_requests
			WHERE id = $1::uuid AND user_id = $2::uuid AND request_type = 'deletion'
		`, requestID, profileResult.ID).Scan(&status, &requestedAt)
		if errors.Is(err, pgx.ErrNoRows) {
			writeJSON(w, http.StatusNotFound, map[string]string{"error": "deletion_request_not_found"})
			return
		}
		if err != nil {
			r.logger.Error("read existing deletion request failed", "error", err)
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could_not_confirm_deletion"})
			return
		}
		if status != "processing" {
			writeJSON(w, http.StatusConflict, map[string]string{"error": "deletion_request_not_confirmable"})
			return
		}
	} else if err != nil {
		r.logger.Error("confirm account deletion failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could_not_confirm_deletion"})
		return
	}
	// Block all authenticated API routes immediately. The signed access token
	// can remain cryptographically valid until expiry, so the API also checks
	// this account status on every authenticated request.
	if _, err := tx.Exec(ctx, `
		UPDATE user_accounts SET status = 'suspended', updated_at = now()
		WHERE id = $1::uuid AND status = 'active'
	`, profileResult.ID); err != nil {
		r.logger.Error("suspend account for deletion failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could_not_confirm_deletion"})
		return
	}
	if err := tx.Commit(ctx); err != nil {
		r.logger.Error("commit account deletion confirmation failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could_not_confirm_deletion"})
		return
	}
	writeJSON(w, http.StatusAccepted, map[string]any{
		"id": requestID,
		"request_type": "deletion",
		"status": status,
		"requested_at": requestedAt,
	})
}

func (r *Router) exportMyData(w http.ResponseWriter, req *http.Request) {
	profileResult, err := r.authenticatedProfile(req)
	if err != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "authentication_required"})
		return
	}
	ctx, cancel := contextWithTimeout(req, 12*time.Second)
	defer cancel()

	var payload []byte
	err = r.db.QueryRow(ctx, `
		WITH user_item_ids AS (
			SELECT id FROM linguistic_items WHERE created_by = $1::uuid
			UNION SELECT item_id FROM translations WHERE contributor_id = $1::uuid AND item_id IS NOT NULL
			UNION SELECT item_id FROM linguistic_examples WHERE contributor_id = $1::uuid AND item_id IS NOT NULL
			UNION SELECT item_id FROM audio_contributions WHERE (contributor_id = $1::uuid OR speaker_id IN (SELECT id FROM speaker_profiles WHERE user_id = $1::uuid)) AND item_id IS NOT NULL
		)
		SELECT jsonb_build_object(
			'format', 'hlang-user-export-v2',
			'exported_at', now(),
			'profile', (SELECT to_jsonb(p) FROM user_profiles p WHERE p.user_id = $1::uuid),
			'identities', COALESCE((SELECT jsonb_agg(to_jsonb(i) ORDER BY i.linked_at) FROM user_identities i WHERE i.user_id = $1::uuid), '[]'::jsonb),
			'speaker_profile', (SELECT to_jsonb(s) FROM speaker_profiles s WHERE s.user_id = $1::uuid),
			'consents', COALESCE((
				SELECT jsonb_agg(to_jsonb(c) ORDER BY c.created_at, c.id)
				FROM speaker_consents c
				JOIN speaker_profiles s ON s.id = c.speaker_id
				WHERE s.user_id = $1::uuid
			), '[]'::jsonb),
			'linguistic_items', COALESCE((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at, x.id) FROM linguistic_items x WHERE x.created_by = $1::uuid OR x.id IN (SELECT id FROM user_item_ids)), '[]'::jsonb),
			'translations', COALESCE((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at, x.id) FROM translations x WHERE x.contributor_id = $1::uuid), '[]'::jsonb),
			'examples', COALESCE((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at, x.id) FROM linguistic_examples x WHERE x.contributor_id = $1::uuid), '[]'::jsonb),
			'linguistic_senses', COALESCE((
				SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at, x.id)
				FROM linguistic_senses x
				WHERE x.created_by = $1::uuid
			), '[]'::jsonb),
			'linguistic_relation_proposals', COALESCE((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at, x.id) FROM linguistic_relation_proposals x WHERE x.created_by = $1::uuid OR x.reviewer_id = $1::uuid), '[]'::jsonb),
			'linguistic_relations', COALESCE((
				SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at, x.id)
				FROM linguistic_relations x
				WHERE x.created_by = $1::uuid
			), '[]'::jsonb),
			'linguistic_variants', COALESCE((
				SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at, x.id)
				FROM linguistic_variants x
				WHERE x.contributor_id = $1::uuid
			), '[]'::jsonb),
			'linguistic_categories', COALESCE((
				SELECT jsonb_agg(to_jsonb(x) ORDER BY x.sort_order, x.id)
				FROM linguistic_categories x
				WHERE x.id IN (SELECT category_id FROM linguistic_items WHERE id IN (SELECT id FROM user_item_ids) AND category_id IS NOT NULL)
			), '[]'::jsonb),
			'source_references', COALESCE((
				SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at, x.id)
				FROM source_references x
				WHERE x.id IN (
					SELECT source_reference_id FROM linguistic_items WHERE id IN (SELECT id FROM user_item_ids) AND source_reference_id IS NOT NULL
					UNION
					SELECT source_reference_id FROM oral_tradition_records WHERE (contributor_id = $1::uuid OR speaker_id IN (SELECT id FROM speaker_profiles WHERE user_id = $1::uuid)) AND source_reference_id IS NOT NULL
				)
			), '[]'::jsonb),
			'dialects', COALESCE((
				SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at, x.id)
				FROM dialects x
				WHERE x.id IN (
					SELECT dialect_id FROM linguistic_senses WHERE created_by = $1::uuid AND dialect_id IS NOT NULL
					UNION SELECT dialect_id FROM translations WHERE contributor_id = $1::uuid AND dialect_id IS NOT NULL
					UNION SELECT dialect_id FROM linguistic_examples WHERE contributor_id = $1::uuid AND dialect_id IS NOT NULL
					UNION SELECT dialect_id FROM linguistic_variants WHERE contributor_id = $1::uuid AND dialect_id IS NOT NULL
					UNION SELECT dialect_id FROM oral_tradition_records WHERE (contributor_id = $1::uuid OR speaker_id IN (SELECT id FROM speaker_profiles WHERE user_id = $1::uuid)) AND dialect_id IS NOT NULL
				)
			), '[]'::jsonb),
			'orthographies', COALESCE((
				SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at, x.id)
				FROM orthographies x
				WHERE x.id IN (
					SELECT orthography_id FROM translations WHERE contributor_id = $1::uuid AND orthography_id IS NOT NULL
					UNION SELECT orthography_id FROM linguistic_variants WHERE contributor_id = $1::uuid AND orthography_id IS NOT NULL
					UNION SELECT orthography_id FROM language_learning_units WHERE created_by = $1::uuid AND orthography_id IS NOT NULL
				)
			), '[]'::jsonb),
			'language_graphemes', COALESCE((
				SELECT jsonb_agg(to_jsonb(x) ORDER BY x.sort_order, x.id)
				FROM language_graphemes x
				WHERE x.orthography_id IN (
					SELECT orthography_id FROM language_learning_units WHERE created_by = $1::uuid AND orthography_id IS NOT NULL
					UNION SELECT orthography_id FROM translations WHERE contributor_id = $1::uuid AND orthography_id IS NOT NULL
				)
			), '[]'::jsonb),
			'orthography_rules', COALESCE((
				SELECT jsonb_agg(to_jsonb(x) ORDER BY x.sort_order, x.id)
				FROM orthography_rules x
				WHERE x.orthography_id IN (
					SELECT orthography_id FROM language_learning_units WHERE created_by = $1::uuid AND orthography_id IS NOT NULL
					UNION SELECT orthography_id FROM translations WHERE contributor_id = $1::uuid AND orthography_id IS NOT NULL
				)
			), '[]'::jsonb),
			'audio_contributions', COALESCE((
				SELECT jsonb_agg(to_jsonb(x) - 'object_key' ORDER BY x.created_at, x.id)
				FROM audio_contributions x WHERE x.contributor_id = $1::uuid OR x.speaker_id IN (SELECT id FROM speaker_profiles WHERE user_id = $1::uuid)
			), '[]'::jsonb),
			'audio_segments', COALESCE((
				SELECT jsonb_agg(to_jsonb(seg) ORDER BY seg.created_at, seg.id)
				FROM audio_segments seg
				JOIN audio_contributions ac ON ac.id = seg.audio_contribution_id
				WHERE ac.contributor_id = $1::uuid OR ac.speaker_id IN (SELECT id FROM speaker_profiles WHERE user_id = $1::uuid)
			), '[]'::jsonb),
			'review_tasks', COALESCE((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at, x.id) FROM review_tasks x WHERE x.contributor_id = $1::uuid), '[]'::jsonb),
			'review_votes', COALESCE((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at, x.id) FROM review_votes x WHERE x.reviewer_id = $1::uuid OR x.task_id IN (SELECT id FROM review_tasks WHERE contributor_id = $1::uuid)), '[]'::jsonb),
			'language_learning_units', COALESCE((
				SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at, x.id)
				FROM language_learning_units x WHERE x.created_by = $1::uuid
			), '[]'::jsonb),
			'language_learning_reviews', COALESCE((
				SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at, x.id)
				FROM language_learning_reviews x
				WHERE x.reviewer_id = $1::uuid
					OR x.unit_id IN (SELECT id FROM language_learning_units WHERE created_by = $1::uuid)
			), '[]'::jsonb),
			'oral_tradition_reviews', COALESCE((
				SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at, x.id)
				FROM oral_tradition_reviews x
				WHERE x.reviewer_id = $1::uuid
					OR x.oral_tradition_id IN (SELECT id FROM oral_tradition_records WHERE contributor_id = $1::uuid OR speaker_id IN (SELECT id FROM speaker_profiles WHERE user_id = $1::uuid))
			), '[]'::jsonb),
			'media_asset_reviews', COALESCE((
				SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at, x.id)
				FROM media_asset_reviews x
				WHERE x.reviewer_id = $1::uuid
					OR x.media_asset_id IN (SELECT id FROM media_assets WHERE owner_id = $1::uuid OR speaker_id IN (SELECT id FROM speaker_profiles WHERE user_id = $1::uuid))
			), '[]'::jsonb),
			'privacy_requests', COALESCE((
				SELECT jsonb_agg(to_jsonb(x) ORDER BY x.requested_at, x.id)
				FROM privacy_requests x WHERE x.user_id = $1::uuid
			), '[]'::jsonb),
			'oral_tradition_records', COALESCE((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at, x.id) FROM oral_tradition_records x WHERE x.contributor_id = $1::uuid OR x.speaker_id IN (SELECT id FROM speaker_profiles WHERE user_id = $1::uuid)), '[]'::jsonb),
			'media_assets', COALESCE((
				SELECT jsonb_agg(to_jsonb(x) - 'object_key' ORDER BY x.created_at, x.id)
				FROM media_assets x WHERE x.owner_id = $1::uuid OR x.speaker_id IN (SELECT id FROM speaker_profiles WHERE user_id = $1::uuid)
			), '[]'::jsonb),
			'contribution_events', COALESCE((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at, x.id) FROM contribution_events x WHERE x.actor_id = $1::uuid OR (x.entity_type = 'translation' AND x.entity_id IN (SELECT id FROM translations WHERE contributor_id = $1::uuid)) OR (x.entity_type = 'audio' AND x.entity_id IN (SELECT id FROM audio_contributions WHERE contributor_id = $1::uuid)) OR (x.entity_type = 'review_task' AND x.entity_id IN (SELECT id FROM review_tasks WHERE contributor_id = $1::uuid)) OR (x.entity_type = 'audio_segment' AND x.entity_id IN (SELECT seg.id FROM audio_segments seg JOIN audio_contributions ac ON ac.id = seg.audio_contribution_id WHERE ac.contributor_id = $1::uuid))), '[]'::jsonb)
		)::text
	`, profileResult.ID).Scan(&payload)
	if err != nil {
		r.logger.Error("build personal data export failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could_not_export_personal_data"})
		return
	}
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Header().Set("Content-Disposition", "attachment; filename=hlang-data-export.json")
	w.Header().Set("Cache-Control", "no-store")
	w.WriteHeader(http.StatusOK)
	_, _ = w.Write(payload)
}

// exportObjectReader is implemented by the configured private Supabase bucket clients.
type exportObjectReader interface {
	DownloadObject(context.Context, string, int64) ([]byte, string, error)
}

// exportMyMediaArchive creates a bounded ZIP containing the authenticated user's
// original audio and image files. Structured records remain in /v1/me/export;
// the mobile client shares both files together.
func (r *Router) exportMyMediaArchive(w http.ResponseWriter, req *http.Request) {
	profileResult, err := r.authenticatedProfile(req)
	if err != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "authentication_required"})
		return
	}
	audioReader, audioOK := r.audioStorage.(exportObjectReader)
	imageReader, imageOK := r.imageStorage.(exportObjectReader)
	if !audioOK || !imageOK {
		writeJSON(w, http.StatusServiceUnavailable, map[string]string{"error": "media_export_storage_unavailable"})
		return
	}

	ctx, cancel := context.WithTimeout(req.Context(), 90*time.Second)
	defer cancel()

	type exportObject struct {
		id string
		key string
		mime string
	}
	audioRows, err := r.db.Query(ctx, `
		SELECT id::text, object_key
		FROM audio_contributions
		WHERE (contributor_id = $1::uuid OR speaker_id IN (
			SELECT id FROM speaker_profiles WHERE user_id = $1::uuid
		)) AND object_key IS NOT NULL AND object_key <> ''
		ORDER BY created_at, id
	`, profileResult.ID)
	if err != nil {
		r.logger.Error("list personal audio files for export failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could_not_export_personal_media"})
		return
	}
	audioObjects := make([]exportObject, 0)
	for audioRows.Next() {
		var item exportObject
		if err := audioRows.Scan(&item.id, &item.key); err != nil {
			audioRows.Close()
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could_not_export_personal_media"})
			return
		}
		item.mime = "audio/wav"
		audioObjects = append(audioObjects, item)
	}
	if err := audioRows.Err(); err != nil {
		audioRows.Close()
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could_not_export_personal_media"})
		return
	}
	audioRows.Close()

	imageRows, err := r.db.Query(ctx, `
		SELECT id::text, object_key, mime_type
		FROM media_assets
		WHERE owner_id = $1::uuid OR speaker_id IN (
			SELECT id FROM speaker_profiles WHERE user_id = $1::uuid
		)
		ORDER BY created_at, id
	`, profileResult.ID)
	if err != nil {
		r.logger.Error("list personal image files for export failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could_not_export_personal_media"})
		return
	}
	imageObjects := make([]exportObject, 0)
	for imageRows.Next() {
		var item exportObject
		if err := imageRows.Scan(&item.id, &item.key, &item.mime); err != nil {
			imageRows.Close()
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could_not_export_personal_media"})
			return
		}
		imageObjects = append(imageObjects, item)
	}
	if err := imageRows.Err(); err != nil {
		imageRows.Close()
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could_not_export_personal_media"})
		return
	}
	imageRows.Close()

	const maxArchiveBytes int64 = 180 * 1024 * 1024
	var archive bytes.Buffer
	zipWriter := zip.NewWriter(&archive)
	var totalBytes int64
	writeObject := func(reader exportObjectReader, item exportObject, archivePath string, maxObjectBytes int64) error {
		data, contentType, err := reader.DownloadObject(ctx, item.key, maxObjectBytes)
		if err != nil { return err }
		actualType := strings.ToLower(strings.TrimSpace(strings.Split(contentType, ";")[0]))
		if actualType != item.mime && actualType != "application/octet-stream" {
			return errors.New("stored media content type does not match its metadata")
		}
		totalBytes += int64(len(data))
		if totalBytes > maxArchiveBytes { return errors.New("personal media export exceeds archive limit") }
		header := &zip.FileHeader{Name: archivePath, Method: zip.Deflate}
		header.SetMode(0600)
		entry, err := zipWriter.CreateHeader(header)
		if err != nil { return err }
		_, err = entry.Write(data)
		return err
	}
	for _, item := range audioObjects {
		if err := writeObject(audioReader, item, "audio/"+item.id+".wav", 12*1024*1024); err != nil {
			_ = zipWriter.Close()
			r.logger.Error("download personal audio for export failed", "error", err, "object_id", item.id)
			writeJSON(w, http.StatusBadGateway, map[string]string{"error": "could_not_export_personal_media"})
			return
		}
	}
	for _, item := range imageObjects {
		extension := ".img"
		switch item.mime {
		case "image/jpeg": extension = ".jpg"
		case "image/png": extension = ".png"
		case "image/webp": extension = ".webp"
		}
		if err := writeObject(imageReader, item, "images/"+item.id+extension, 10*1024*1024); err != nil {
			_ = zipWriter.Close()
			r.logger.Error("download personal image for export failed", "error", err, "object_id", item.id)
			writeJSON(w, http.StatusBadGateway, map[string]string{"error": "could_not_export_personal_media"})
			return
		}
	}
	if err := zipWriter.Close(); err != nil {
		r.logger.Error("finalize personal media archive failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could_not_finalize_personal_media_export"})
		return
	}
	w.Header().Set("Content-Type", "application/zip")
	w.Header().Set("Content-Disposition", "attachment; filename=hlang-personal-media.zip")
	w.Header().Set("Cache-Control", "no-store")
	w.WriteHeader(http.StatusOK)
	_, _ = w.Write(archive.Bytes())
}

// contextWithTimeout keeps the request context and gives database work a hard upper bound.
func contextWithTimeout(req *http.Request, timeout time.Duration) (context.Context, context.CancelFunc) {
	return context.WithTimeout(req.Context(), timeout)
}

