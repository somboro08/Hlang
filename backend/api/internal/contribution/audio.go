package contribution

import (
	"context"
	"errors"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
)

var (
	ErrInvalidAudioUpload = errors.New("invalid audio upload")
	ErrAudioUploadNotFound = errors.New("audio upload not found")
	ErrAudioUploadConflict = errors.New("audio upload conflict")
)

type AudioUploadInput struct {
	UploadID string
	LanguageCode string
	SourceText string
	TargetText string
	ContextNote string
	MimeType string
	FileSizeBytes int64
	DurationMS int
	SampleRateHz int
	Channels int
	ChecksumSHA256 string
}

type AudioUpload struct {
	ID string `json:"id"`
	UploadID string `json:"upload_id"`
	ObjectKey string `json:"object_key"`
	Status string `json:"status"`
	CreatedAt time.Time `json:"created_at"`
}

type AudioUploadCompletion struct {
	AudioContributionID string `json:"audio_contribution_id"`
	ReviewTaskID string `json:"review_task_id"`
	Status string `json:"status"`
}

func validAudioUpload(input AudioUploadInput) bool {
	if len(input.UploadID) != 36 || len(input.LanguageCode) < 2 || len(input.LanguageCode) > 16 ||
		(len(strings.TrimSpace(input.SourceText)) == 0 && len(strings.TrimSpace(input.TargetText)) == 0) ||
		len(input.SourceText) > 1000 || len(input.TargetText) > 1000 || len(input.ContextNote) > 2000 ||
		input.MimeType != "audio/wav" || input.FileSizeBytes < 44 || input.FileSizeBytes > 12*1024*1024 ||
		input.DurationMS < 500 || input.DurationMS > 120000 || input.SampleRateHz != 16000 ||
		input.Channels != 1 || len(input.ChecksumSHA256) != 64 {
		return false
	}
	for _, c := range input.ChecksumSHA256 {
		if !((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f')) { return false }
	}
	for _, c := range input.LanguageCode {
		if !((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-') { return false }
	}
	return true
}

func (r *Repository) CreateAudioUpload(ctx context.Context, contributorID string, input AudioUploadInput) (AudioUpload, error) {
	input.SourceText = strings.TrimSpace(input.SourceText)
	input.TargetText = strings.TrimSpace(input.TargetText)
	input.ContextNote = strings.TrimSpace(input.ContextNote)
	input.LanguageCode = strings.TrimSpace(input.LanguageCode)
	if !validAudioUpload(input) { return AudioUpload{}, ErrInvalidAudioUpload }

	tx, err := r.db.BeginTx(ctx, pgx.TxOptions{})
	if err != nil { return AudioUpload{}, err }
	defer tx.Rollback(ctx)

	// Serialize retries that share the same client-generated idempotency key.
	if _, err := tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtextextended($1, 0))`, input.UploadID); err != nil {
		return AudioUpload{}, err
	}

	var existing AudioUpload
	var existingSize int64
	var existingDuration int
	var existingChecksum, existingLanguage, existingSource, existingTarget, existingContext string
	err = tx.QueryRow(ctx, `
		SELECT id::text, upload_id::text, object_key, status, created_at,
			file_size_bytes, duration_ms, checksum_sha256, language_code,
			COALESCE(source_text, ''), COALESCE(target_text, ''), COALESCE(context_note, '')
		FROM audio_contributions
		WHERE upload_id = $1::uuid AND contributor_id = $2::uuid
		FOR UPDATE
	`, input.UploadID, contributorID).Scan(
		&existing.ID, &existing.UploadID, &existing.ObjectKey, &existing.Status, &existing.CreatedAt,
		&existingSize, &existingDuration, &existingChecksum, &existingLanguage,
		&existingSource, &existingTarget, &existingContext,
	)
	if err == nil {
		if existingSize != input.FileSizeBytes || existingDuration != input.DurationMS ||
			existingChecksum != input.ChecksumSHA256 || existingLanguage != input.LanguageCode ||
			existingSource != input.SourceText || existingTarget != input.TargetText ||
			existingContext != input.ContextNote {
			return AudioUpload{}, ErrAudioUploadConflict
		}
		if existing.Status == "pending_upload" {
			if _, err := tx.Exec(ctx, `
				UPDATE audio_contributions
				SET upload_expires_at = now() + interval '2 hours'
				WHERE id = $1::uuid
			`, existing.ID); err != nil {
				return AudioUpload{}, err
			}
		}
		if err := tx.Commit(ctx); err != nil { return AudioUpload{}, err }
		return existing, nil
	}
	if !errors.Is(err, pgx.ErrNoRows) { return AudioUpload{}, err }

	var languageActive bool
	err = tx.QueryRow(ctx, `SELECT is_active FROM languages WHERE code = $1`, input.LanguageCode).Scan(&languageActive)
	if errors.Is(err, pgx.ErrNoRows) || (err == nil && !languageActive) { return AudioUpload{}, ErrInvalidAudioUpload }
	if err != nil { return AudioUpload{}, err }

	var speakerID string
	err = tx.QueryRow(ctx, `
		INSERT INTO speaker_profiles (user_id)
		VALUES ($1::uuid)
		ON CONFLICT (user_id) WHERE user_id IS NOT NULL
		DO UPDATE SET user_id = EXCLUDED.user_id
		RETURNING id::text
	`, contributorID).Scan(&speakerID)
	if err != nil { return AudioUpload{}, err }

	objectKey := contributorID + "/" + input.UploadID + ".wav"
	var result AudioUpload
	err = tx.QueryRow(ctx, `
		INSERT INTO audio_contributions (
			upload_id, speaker_id, contributor_id, object_key, mime_type,
			file_size_bytes, duration_ms, sample_rate_hz, channels,
			checksum_sha256, status, language_code, source_text, target_text,
			context_note, upload_expires_at
		) VALUES (
			$1::uuid, $2::uuid, $3::uuid, $4, $5, $6, $7, $8, $9,
			$10, 'pending_upload', $11, NULLIF($12, ''), NULLIF($13, ''),
			NULLIF($14, ''), now() + interval '2 hours'
		)
		RETURNING id::text, upload_id::text, object_key, status, created_at
	`, input.UploadID, speakerID, contributorID, objectKey, input.MimeType,
		input.FileSizeBytes, input.DurationMS, input.SampleRateHz, input.Channels,
		input.ChecksumSHA256, input.LanguageCode, input.SourceText, input.TargetText,
		input.ContextNote,
	).Scan(&result.ID, &result.UploadID, &result.ObjectKey, &result.Status, &result.CreatedAt)
	if err != nil { return AudioUpload{}, err }
	if err := tx.Commit(ctx); err != nil { return AudioUpload{}, err }
	return result, nil
}

func (r *Repository) CompleteAudioUpload(ctx context.Context, contributorID, uploadID string) (AudioUploadCompletion, error) {
	tx, err := r.db.BeginTx(ctx, pgx.TxOptions{})
	if err != nil { return AudioUploadCompletion{}, err }
	defer tx.Rollback(ctx)

	var contributionID, status string
	err = tx.QueryRow(ctx, `
		SELECT id::text, status
		FROM audio_contributions
		WHERE upload_id = $1::uuid AND contributor_id = $2::uuid
		FOR UPDATE
	`, uploadID, contributorID).Scan(&contributionID, &status)
	if errors.Is(err, pgx.ErrNoRows) { return AudioUploadCompletion{}, ErrAudioUploadNotFound }
	if err != nil { return AudioUploadCompletion{}, err }

	if status == "pending_upload" {
		_, err = tx.Exec(ctx, `
			UPDATE audio_contributions SET status = 'under_review', updated_at = now()
			WHERE id = $1::uuid
		`, contributionID)
		if err != nil { return AudioUploadCompletion{}, err }
		_, err = tx.Exec(ctx, `
			INSERT INTO review_tasks (audio_contribution_id, required_votes)
			SELECT $1::uuid, 2
			WHERE NOT EXISTS (
				SELECT 1 FROM review_tasks WHERE audio_contribution_id = $1::uuid
			)
		`, contributionID)
		if err != nil { return AudioUploadCompletion{}, err }
		_, err = tx.Exec(ctx, `
			INSERT INTO contribution_events (entity_type, entity_id, actor_id, event_type, next_state)
			VALUES ('audio', $1::uuid, $2::uuid, 'uploaded_for_review',
				jsonb_build_object('status', 'under_review'))
		`, contributionID, contributorID)
		if err != nil { return AudioUploadCompletion{}, err }
		status = "under_review"
	} else if status != "under_review" && status != "community_verified" && status != "ready_for_export" {
		return AudioUploadCompletion{}, ErrAudioUploadConflict
	}

	var taskID string
	err = tx.QueryRow(ctx, `
		SELECT id::text FROM review_tasks
		WHERE audio_contribution_id = $1::uuid
		ORDER BY created_at DESC LIMIT 1
	`, contributionID).Scan(&taskID)
	if err != nil && !errors.Is(err, pgx.ErrNoRows) { return AudioUploadCompletion{}, err }
	if err := tx.Commit(ctx); err != nil { return AudioUploadCompletion{}, err }
	return AudioUploadCompletion{AudioContributionID: contributionID, ReviewTaskID: taskID, Status: status}, nil
}

type AudioObjectMetadata struct {
	ObjectKey string
	FileSizeBytes int64
	ChecksumSHA256 string
}

func (r *Repository) AudioObjectMetadata(ctx context.Context, contributorID, uploadID string) (AudioObjectMetadata, error) {
	var result AudioObjectMetadata
	err := r.db.QueryRow(ctx, `
		SELECT object_key, file_size_bytes, checksum_sha256
		FROM audio_contributions
		WHERE upload_id = $1::uuid AND contributor_id = $2::uuid
	`, uploadID, contributorID).Scan(&result.ObjectKey, &result.FileSizeBytes, &result.ChecksumSHA256)
	if errors.Is(err, pgx.ErrNoRows) { return AudioObjectMetadata{}, ErrAudioUploadNotFound }
	return result, err
}

func (r *Repository) AudioPlaybackMetadata(ctx context.Context, contributorID, audioID string) (string, int, error) {
	var objectKey, status string
	var durationMS int
	err := r.db.QueryRow(ctx, `
		SELECT object_key, status, duration_ms
		FROM audio_contributions
		WHERE id = $1::uuid AND contributor_id = $2::uuid
	`, audioID, contributorID).Scan(&objectKey, &status, &durationMS)
	if errors.Is(err, pgx.ErrNoRows) { return "", 0, ErrAudioAlignmentNotAllowed }
	if err != nil { return "", 0, err }
	if status == "pending_upload" || status == "quarantined" || status == "rejected" {
		return "", 0, ErrAudioAlignmentNotAllowed
	}
	return objectKey, durationMS, nil
}
