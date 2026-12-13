package contribution

import (
	"context"
	"errors"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
)

var (
	ErrInvalidMediaAsset = errors.New("invalid media asset")
	ErrMediaAssetNotFound = errors.New("media asset not found")
	ErrMediaAssetNotAllowed = errors.New("media asset operation not allowed")
)

type MediaAssetInput struct {
	LinguisticItemID string
	OralTraditionID string
	SpeakerID string
	MimeType string
	FileSizeBytes int64
	ChecksumSHA256 string
	SourceType string
	SourceURL string
	CreatorName string
	LicenseCode string
	RightsEvidence string
	RightsConfirmed bool
	AllowedUses []string
}

type MediaAsset struct {
	ID string `json:"id"`
	OwnerID *string `json:"owner_id,omitempty"`
	SpeakerID *string `json:"speaker_id,omitempty"`
	LinguisticItemID *string `json:"linguistic_item_id,omitempty"`
	OralTraditionID *string `json:"oral_tradition_id,omitempty"`
	MimeType string `json:"mime_type"`
	FileSizeBytes int64 `json:"file_size_bytes"`
	SourceType string `json:"source_type"`
	SourceURL *string `json:"source_url,omitempty"`
	CreatorName *string `json:"creator_name,omitempty"`
	LicenseCode *string `json:"license_code,omitempty"`
	RightsConfirmed bool `json:"rights_confirmed"`
	AllowedUses []string `json:"allowed_uses"`
	Visibility string `json:"visibility"`
	Status string `json:"status"`
	CreatedAt time.Time `json:"created_at"`
	UploadCompletedAt *time.Time `json:"upload_completed_at,omitempty"`
}

type MediaUploadMetadata struct {
	ObjectKey string
	MimeType string
	FileSizeBytes int64
	ChecksumSHA256 string
}

func validMediaAssetInput(in MediaAssetInput) bool {
	if (strings.TrimSpace(in.LinguisticItemID) == "") == (strings.TrimSpace(in.OralTraditionID) == "") ||
		(in.LinguisticItemID != "" && !oralUUIDPattern.MatchString(in.LinguisticItemID)) ||
		(in.OralTraditionID != "" && !oralUUIDPattern.MatchString(in.OralTraditionID)) ||
		(in.SpeakerID != "" && !oralUUIDPattern.MatchString(in.SpeakerID)) ||
		(in.MimeType != "image/jpeg" && in.MimeType != "image/png" && in.MimeType != "image/webp") ||
		in.FileSizeBytes < 1 || in.FileSizeBytes > 10*1024*1024 ||
		len(in.ChecksumSHA256) != 64 ||
		(in.SourceType != "author_owned" && in.SourceType != "public_domain" && in.SourceType != "open_license" && in.SourceType != "explicit_permission") ||
		!in.RightsConfirmed || len(strings.TrimSpace(in.RightsEvidence)) < 3 {
		return false
	}
	for _, char := range in.ChecksumSHA256 {
		if !((char >= '0' && char <= '9') || (char >= 'a' && char <= 'f')) {
			return false
		}
	}
	if in.SourceType == "public_domain" && strings.TrimSpace(in.SourceURL) == "" {
		return false
	}
	if in.SourceType == "open_license" && strings.TrimSpace(in.LicenseCode) == "" {
		return false
	}
	if in.SourceType == "explicit_permission" && strings.TrimSpace(in.RightsEvidence) == "" {
		return false
	}
	if len(in.AllowedUses) == 0 || len(in.AllowedUses) > 4 {
		return false
	}
	seen := map[string]bool{}
	for _, use := range in.AllowedUses {
		if use != "community" && use != "research" && use != "model_training" && use != "public_distribution" {
			return false
		}
		if seen[use] {
			return false
		}
		seen[use] = true
	}
	return true
}

const mediaAssetColumns = `
	id::text, linguistic_item_id::text, oral_tradition_id::text, mime_type,
	file_size_bytes, source_type, source_url, creator_name, license_code,
	rights_confirmed, allowed_uses, visibility, status, created_at, upload_completed_at
`

func (r *Repository) CreateMediaAsset(ctx context.Context, ownerID string, in MediaAssetInput) (MediaAsset, string, error) {
	in.SourceURL = strings.TrimSpace(in.SourceURL)
	in.CreatorName = strings.TrimSpace(in.CreatorName)
	in.LicenseCode = strings.TrimSpace(in.LicenseCode)
	in.RightsEvidence = strings.TrimSpace(in.RightsEvidence)
	if ownerID == "" || !validMediaAssetInput(in) {
		return MediaAsset{}, "", ErrInvalidMediaAsset
	}

	if in.SpeakerID != "" {
		var speakerOwned bool
		err := r.db.QueryRow(ctx, `
			SELECT EXISTS (SELECT 1 FROM speaker_profiles WHERE id = $1::uuid AND user_id = $2::uuid)
		`, in.SpeakerID, ownerID).Scan(&speakerOwned)
		if err != nil {
			return MediaAsset{}, "", err
		}
		if !speakerOwned {
			return MediaAsset{}, "", ErrMediaAssetNotAllowed
		}
	}
	if in.LinguisticItemID != "" {
		var exists bool
		err := r.db.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM linguistic_items WHERE id = $1::uuid)`, in.LinguisticItemID).Scan(&exists)
		if err != nil {
			return MediaAsset{}, "", err
		}
		if !exists {
			return MediaAsset{}, "", ErrInvalidMediaAsset
		}
	}
	if in.OralTraditionID != "" {
		var owned bool
		err := r.db.QueryRow(ctx, `
			SELECT EXISTS (SELECT 1 FROM oral_tradition_records WHERE id = $1::uuid AND contributor_id = $2::uuid)
		`, in.OralTraditionID, ownerID).Scan(&owned)
		if err != nil {
			return MediaAsset{}, "", err
		}
		if !owned {
			return MediaAsset{}, "", ErrMediaAssetNotAllowed
		}
	}

	extension := ".jpg"
	if in.MimeType == "image/png" {
		extension = ".png"
	} else if in.MimeType == "image/webp" {
		extension = ".webp"
	}
	var item MediaAsset
	var objectKey string
	err := r.db.QueryRow(ctx, `
		WITH generated AS (SELECT gen_random_uuid() AS id)
		INSERT INTO media_assets (
			id, owner_id, speaker_id, linguistic_item_id, oral_tradition_id,
			object_key, mime_type, file_size_bytes, checksum_sha256, source_type,
			source_url, creator_name, license_code, rights_evidence,
			rights_confirmed, allowed_uses, visibility, status
		)
		SELECT generated.id, $1::uuid, NULLIF($2, '')::uuid,
			NULLIF($3, '')::uuid, NULLIF($4, '')::uuid,
			$1 || '/' || generated.id::text || $5, $6, $7, $8, $9,
			NULLIF($10, ''), NULLIF($11, ''), NULLIF($12, ''), $13,
			$14, $15::text[], 'private', 'pending_upload'
		FROM generated
		RETURNING `+mediaAssetColumns+`, object_key
	`, ownerID, in.SpeakerID, in.LinguisticItemID, in.OralTraditionID,
		extension, in.MimeType, in.FileSizeBytes, in.ChecksumSHA256,
		in.SourceType, in.SourceURL, in.CreatorName, in.LicenseCode,
		in.RightsEvidence, in.RightsConfirmed, in.AllowedUses,
	).Scan(
		&item.ID, &item.LinguisticItemID, &item.OralTraditionID, &item.MimeType,
		&item.FileSizeBytes, &item.SourceType, &item.SourceURL, &item.CreatorName, &item.LicenseCode,
		&item.RightsConfirmed, &item.AllowedUses, &item.Visibility, &item.Status,
		&item.CreatedAt, &item.UploadCompletedAt, &objectKey,
	)
	return item, objectKey, err
}

func (r *Repository) ListMyMediaAssets(ctx context.Context, ownerID string, limit int) ([]MediaAsset, error) {
	if limit < 1 || limit > 100 {
		limit = 50
	}
	rows, err := r.db.Query(ctx, `
		SELECT `+mediaAssetColumns+`
		FROM media_assets
		WHERE owner_id = $1::uuid
		ORDER BY created_at DESC, id DESC
		LIMIT $2
	`, ownerID, limit)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	items := make([]MediaAsset, 0)
	for rows.Next() {
		var item MediaAsset
		if err := rows.Scan(
			&item.ID, &item.LinguisticItemID, &item.OralTraditionID, &item.MimeType,
			&item.FileSizeBytes, &item.SourceType, &item.SourceURL, &item.CreatorName, &item.LicenseCode,
			&item.RightsConfirmed, &item.AllowedUses, &item.Visibility, &item.Status,
			&item.CreatedAt, &item.UploadCompletedAt,
		); err != nil {
			return nil, err
		}
		items = append(items, item)
	}
	return items, rows.Err()
}

func (r *Repository) MediaAssetUploadMetadata(ctx context.Context, ownerID, assetID string) (MediaUploadMetadata, error) {
	var result MediaUploadMetadata
	err := r.db.QueryRow(ctx, `
		SELECT object_key, mime_type, file_size_bytes, checksum_sha256
		FROM media_assets
		WHERE id = $1::uuid AND owner_id = $2::uuid AND status IN ('pending_upload', 'pending_review')
	`, assetID, ownerID).Scan(&result.ObjectKey, &result.MimeType, &result.FileSizeBytes, &result.ChecksumSHA256)
	if errors.Is(err, pgx.ErrNoRows) {
		return MediaUploadMetadata{}, ErrMediaAssetNotFound
	}
	return result, err
}

func (r *Repository) CompleteMediaAssetUpload(ctx context.Context, ownerID, assetID string) error {
	tag, err := r.db.Exec(ctx, `
		UPDATE media_assets
		SET status = 'pending_review', upload_completed_at = COALESCE(upload_completed_at, now())
		WHERE id = $1::uuid AND owner_id = $2::uuid AND status IN ('pending_upload', 'pending_review')
	`, assetID, ownerID)
	if err != nil {
		return err
	}
	if tag.RowsAffected() == 0 {
		return ErrMediaAssetNotAllowed
	}
	return nil
}

func (r *Repository) MediaAssetDownloadMetadata(ctx context.Context, ownerID, assetID string) (string, error) {
	var objectKey string
	err := r.db.QueryRow(ctx, `
		SELECT object_key
		FROM media_assets
		WHERE id = $1::uuid
			AND status = 'approved'
			AND (
				owner_id = NULLIF($2, '')::uuid
				OR (
					visibility = 'community'
					AND 'community' = ANY(allowed_uses)
					AND (
						speaker_id IS NULL
						OR EXISTS (
							SELECT 1 FROM speaker_consents sc
							WHERE sc.speaker_id = media_assets.speaker_id
								AND sc.purpose = 'community_playback'
								AND sc.status = 'granted'
								AND sc.id = (
									SELECT latest.id FROM speaker_consents latest
									WHERE latest.speaker_id = media_assets.speaker_id
										AND latest.purpose = 'community_playback'
									ORDER BY latest.created_at DESC, latest.id DESC
									LIMIT 1
								)
						)
					)
				)
				OR (
					visibility = 'public'
					AND 'public_distribution' = ANY(allowed_uses)
					AND (
						speaker_id IS NULL
						OR EXISTS (
							SELECT 1 FROM speaker_consents sc
							WHERE sc.speaker_id = media_assets.speaker_id
								AND sc.purpose = 'public_distribution'
								AND sc.status = 'granted'
								AND sc.id = (
									SELECT latest.id FROM speaker_consents latest
									WHERE latest.speaker_id = media_assets.speaker_id
										AND latest.purpose = 'public_distribution'
									ORDER BY latest.created_at DESC, latest.id DESC
									LIMIT 1
								)
						)
					)
				)
			)
	`, assetID, ownerID).Scan(&objectKey)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", ErrMediaAssetNotFound
	}
	return objectKey, err
}

func (r *Repository) DecideMediaAsset(ctx context.Context, reviewerID, assetID, decision, note string) error {
	if decision != "approve" && decision != "reject" {
		return ErrInvalidMediaAsset
	}
	note = strings.TrimSpace(note)
	if len(note) > 2000 {
		return ErrInvalidMediaAsset
	}
	status := "rejected"
	if decision == "approve" {
		status = "approved"
	}
	tx, err := r.db.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx)
	tag, err := tx.Exec(ctx, `
		UPDATE media_assets
		SET status = $3, visibility = CASE WHEN $3 = 'approved' THEN 'community' ELSE 'private' END
		WHERE id = $1::uuid AND status = 'pending_review' AND owner_id <> $2::uuid
	`, assetID, reviewerID, status)
	if err != nil {
		return err
	}
	if tag.RowsAffected() == 0 {
		return ErrMediaAssetNotAllowed
	}
	_, err = tx.Exec(ctx, `
		INSERT INTO media_asset_reviews (media_asset_id, reviewer_id, decision, note)
		VALUES ($1::uuid, $2::uuid, $3, NULLIF($4, ''))
	`, assetID, reviewerID, decision, note)
	if err != nil {
		return err
	}
	return tx.Commit(ctx)
}

func (r *Repository) RemoveMyMediaAsset(ctx context.Context, ownerID, assetID string) (string, error) {
	var objectKey string
	err := r.db.QueryRow(ctx, `
		UPDATE media_assets
		SET status = 'removed', visibility = 'private'
		WHERE id = $1::uuid AND owner_id = $2::uuid AND status <> 'removed'
		RETURNING object_key
	`, assetID, ownerID).Scan(&objectKey)
	if errors.Is(err, pgx.ErrNoRows) {
		err = r.db.QueryRow(ctx, `
			SELECT object_key FROM media_assets
			WHERE id = $1::uuid AND owner_id = $2::uuid AND status = 'removed'
		`, assetID, ownerID).Scan(&objectKey)
	}
	if errors.Is(err, pgx.ErrNoRows) {
		return "", ErrMediaAssetNotFound
	}
	return objectKey, err
}


func (r *Repository) ListMediaAssetReviewQueue(ctx context.Context, limit int) ([]MediaAsset, error) {
	if limit < 1 || limit > 100 {
		limit = 50
	}
	rows, err := r.db.Query(ctx, `
		SELECT id::text, owner_id::text, speaker_id::text, linguistic_item_id::text,
			oral_tradition_id::text, mime_type, file_size_bytes, source_type,
			source_url, creator_name, license_code, rights_confirmed,
			allowed_uses, visibility, status, created_at, upload_completed_at
		FROM media_assets
		WHERE status = 'pending_review'
		ORDER BY created_at ASC, id ASC
		LIMIT $1
	`, limit)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	items := make([]MediaAsset, 0)
	for rows.Next() {
		var item MediaAsset
		if err := rows.Scan(
			&item.ID, &item.OwnerID, &item.SpeakerID, &item.LinguisticItemID,
			&item.OralTraditionID, &item.MimeType, &item.FileSizeBytes, &item.SourceType,
			&item.SourceURL, &item.CreatorName, &item.LicenseCode, &item.RightsConfirmed,
			&item.AllowedUses, &item.Visibility, &item.Status, &item.CreatedAt,
			&item.UploadCompletedAt,
		); err != nil {
			return nil, err
		}
		items = append(items, item)
	}
	return items, rows.Err()
}


func (r *Repository) MediaAssetReviewDownloadMetadata(ctx context.Context, assetID string) (string, error) {
	var objectKey string
	err := r.db.QueryRow(ctx, `
		SELECT object_key FROM media_assets
		WHERE id = $1::uuid AND status = 'pending_review'
	`, assetID).Scan(&objectKey)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", ErrMediaAssetNotFound
	}
	return objectKey, err
}
