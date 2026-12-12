package httpapi

import (
	"encoding/json"
	"errors"
	"net/http"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"hlang/backend/api/internal/auth"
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
		SELECT jsonb_build_object(
			'format', 'hlang-user-export-v1',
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
			'linguistic_items', COALESCE((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at, x.id) FROM linguistic_items x WHERE x.created_by = $1::uuid), '[]'::jsonb),
			'translations', COALESCE((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at, x.id) FROM translations x WHERE x.contributor_id = $1::uuid), '[]'::jsonb),
			'examples', COALESCE((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at, x.id) FROM linguistic_examples x WHERE x.contributor_id = $1::uuid), '[]'::jsonb),
			'audio_contributions', COALESCE((
				SELECT jsonb_agg(to_jsonb(x) - 'object_key' ORDER BY x.created_at, x.id)
				FROM audio_contributions x WHERE x.contributor_id = $1::uuid
			), '[]'::jsonb),
			'audio_segments', COALESCE((
				SELECT jsonb_agg(to_jsonb(seg) ORDER BY seg.created_at, seg.id)
				FROM audio_segments seg
				JOIN audio_contributions ac ON ac.id = seg.audio_contribution_id
				WHERE ac.contributor_id = $1::uuid
			), '[]'::jsonb),
			'review_tasks', COALESCE((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at, x.id) FROM review_tasks x WHERE x.contributor_id = $1::uuid), '[]'::jsonb),
			'review_votes', COALESCE((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at, x.id) FROM review_votes x WHERE x.reviewer_id = $1::uuid), '[]'::jsonb),
			'oral_tradition_records', COALESCE((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at, x.id) FROM oral_tradition_records x WHERE x.contributor_id = $1::uuid), '[]'::jsonb),
			'media_assets', COALESCE((
				SELECT jsonb_agg(to_jsonb(x) - 'object_key' ORDER BY x.created_at, x.id)
				FROM media_assets x WHERE x.owner_id = $1::uuid
			), '[]'::jsonb),
			'contribution_events', COALESCE((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at, x.id) FROM contribution_events x WHERE x.actor_id = $1::uuid), '[]'::jsonb)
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

// contextWithTimeout keeps the request context and gives database work a hard upper bound.
func contextWithTimeout(req *http.Request, timeout time.Duration) (context.Context, context.CancelFunc) {
	return context.WithTimeout(req.Context(), timeout)
}

// Keep the auth import explicit in this file's endpoint boundary.
var _ = auth.IdentityFromContext
