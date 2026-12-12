package contribution

import (
	"context"
	"errors"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
)

var (
	ErrInvalidAudioTarget = errors.New("invalid audio target")
	ErrAudioTargetUnavailable = errors.New("audio target unavailable")
	ErrAudioConsentRequired = errors.New("community playback consent required")
	ErrAudioNotFound = errors.New("audio contribution not found")
	ErrAudioPlaybackForbidden = errors.New("audio playback forbidden")
)

type AudioMetadata struct {
	SizeBytes int64
	DurationMS int32
	SampleRateHz int32
	Channels int16
	ChecksumSHA256 string
}

type AudioSubmission struct {
	ID string `json:"id"`
	ReviewTaskID string `json:"review_task_id"`
	ObjectKey string `json:"-"`
	Status string `json:"status"`
	CreatedAt time.Time `json:"created_at"`
}

func (r *Repository) SubmitAudio(ctx context.Context, contributorID, itemID, translationID, objectKey string, metadata AudioMetadata) (AudioSubmission, error) {
	if (itemID == "") == (translationID == "") || contributorID == "" ||
		!strings.HasPrefix(objectKey, contributorID+"/audio/") ||
		metadata.SizeBytes < 44 || metadata.DurationMS < 500 || metadata.DurationMS > 120000 ||
		metadata.SampleRateHz != 16000 || metadata.Channels != 1 || len(metadata.ChecksumSHA256) != 64 {
		return AudioSubmission{}, ErrInvalidAudioTarget
	}
	tx, err := r.db.BeginTx(ctx, pgx.TxOptions{})
	if err != nil { return AudioSubmission{}, err }
	defer tx.Rollback(ctx)

	var sourceItemID string
	if itemID != "" {
		err = tx.QueryRow(ctx, `SELECT id::text FROM linguistic_items WHERE id = $1::uuid AND visibility = 'public'`, itemID).Scan(&sourceItemID)
	} else {
		err = tx.QueryRow(ctx, `SELECT item_id::text FROM translations WHERE id = $1::uuid AND status IN ('submitted','accepted')`, translationID).Scan(&sourceItemID)
	}
	if err == pgx.ErrNoRows { return AudioSubmission{}, ErrAudioTargetUnavailable }
	if err != nil { return AudioSubmission{}, err }

	// Serialize speaker creation by Hlang account without requiring a schema
	// migration or assuming a uniqueness constraint exists in older databases.
	if _, err = tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtextextended($1, 0))`, contributorID); err != nil {
		return AudioSubmission{}, err
	}
	var speakerID string
	err = tx.QueryRow(ctx, `SELECT id::text FROM speaker_profiles WHERE user_id = $1::uuid ORDER BY created_at, id LIMIT 1 FOR UPDATE`, contributorID).Scan(&speakerID)
	if err == pgx.ErrNoRows {
		err = tx.QueryRow(ctx, `INSERT INTO speaker_profiles (user_id) VALUES ($1::uuid) RETURNING id::text`, contributorID).Scan(&speakerID)
	}
	if err != nil { return AudioSubmission{}, err }
	var playbackGranted bool
	err = tx.QueryRow(ctx, `
		SELECT EXISTS (
			SELECT 1 FROM speaker_consents current_consent
			WHERE current_consent.speaker_id = $1::uuid
				AND current_consent.purpose = 'community_playback'
				AND current_consent.status = 'granted'
				AND NOT EXISTS (
					SELECT 1 FROM speaker_consents newer
					WHERE newer.speaker_id = current_consent.speaker_id
						AND newer.purpose = current_consent.purpose
						AND (newer.created_at, newer.id) > (current_consent.created_at, current_consent.id)
				)
		)
	`, speakerID).Scan(&playbackGranted)
	if err != nil { return AudioSubmission{}, err }
	if !playbackGranted { return AudioSubmission{}, ErrAudioConsentRequired }

	var result AudioSubmission
	err = tx.QueryRow(ctx, `
		INSERT INTO audio_contributions (
			item_id, translation_id, speaker_id, contributor_id, object_key,
			mime_type, file_size_bytes, duration_ms, sample_rate_hz, channels,
			checksum_sha256, status, captured_at
		) VALUES (
			NULLIF($1, '')::uuid, NULLIF($2, '')::uuid, $3::uuid, $4::uuid, $5,
			'audio/wav', $6, $7, $8, $9, $10, 'under_review', now()
		)
		RETURNING id::text, status, created_at
	`, itemID, translationID, speakerID, contributorID, objectKey,
		metadata.SizeBytes, metadata.DurationMS, metadata.SampleRateHz,
		metadata.Channels, metadata.ChecksumSHA256,
	).Scan(&result.ID, &result.Status, &result.CreatedAt)
	if err != nil { return AudioSubmission{}, err }

	err = tx.QueryRow(ctx, `
		INSERT INTO review_tasks (audio_contribution_id, contributor_id, required_votes)
		VALUES ($1::uuid, $2::uuid, 2)
		RETURNING id::text
	`, result.ID, contributorID).Scan(&result.ReviewTaskID)
	if err != nil { return AudioSubmission{}, err }

	_, err = tx.Exec(ctx, `
		INSERT INTO contribution_events (entity_type, entity_id, actor_id, event_type, metadata)
		VALUES ('audio', $1::uuid, $2::uuid, 'uploaded',
			jsonb_build_object('mime_type','audio/wav','file_size_bytes',$3,'duration_ms',$4,'checksum_sha256',$5))
	`, result.ID, contributorID, metadata.SizeBytes, metadata.DurationMS, metadata.ChecksumSHA256)
	if err != nil { return AudioSubmission{}, err }
	if err := tx.Commit(ctx); err != nil { return AudioSubmission{}, err }
	result.ObjectKey = objectKey
	return result, nil
}

func ValidateAudioTarget(itemID, translationID string) error {
	if (strings.TrimSpace(itemID) == "") == (strings.TrimSpace(translationID) == "") {
		return ErrInvalidAudioTarget
	}
	if itemID != "" && len(itemID) != 36 { return ErrInvalidAudioTarget }
	if translationID != "" && len(translationID) != 36 { return ErrInvalidAudioTarget }
	return nil
}


func (r *Repository) AudioObjectForPlayback(ctx context.Context, requesterID, audioID string) (string, error) {
	var objectKey, contributorID string
	var reviewerAllowed bool
	err := r.db.QueryRow(ctx, `
		SELECT ac.object_key, ac.contributor_id::text,
			EXISTS (
				SELECT 1 FROM review_tasks rt
				WHERE rt.audio_contribution_id = ac.id
					AND rt.status IN ('open','in_progress')
					AND rt.contributor_id <> $2::uuid
					AND (rt.due_at IS NULL OR rt.due_at > now())
			)
		FROM audio_contributions ac
		WHERE ac.id = $1::uuid
	`, audioID, requesterID).Scan(&objectKey, &contributorID, &reviewerAllowed)
	if err == pgx.ErrNoRows { return "", ErrAudioNotFound }
	if err != nil { return "", err }
	if contributorID == requesterID { return objectKey, nil }
	if !reviewerAllowed { return "", ErrAudioPlaybackForbidden }

	var playbackGranted bool
	err = r.db.QueryRow(ctx, `
		SELECT EXISTS (
			SELECT 1 FROM audio_contributions ac
			JOIN speaker_consents current_consent ON current_consent.speaker_id = ac.speaker_id
			WHERE ac.id = $1::uuid
				AND current_consent.purpose = 'community_playback'
				AND current_consent.status = 'granted'
				AND NOT EXISTS (
					SELECT 1 FROM speaker_consents newer
					WHERE newer.speaker_id = current_consent.speaker_id
						AND newer.purpose = current_consent.purpose
						AND (newer.created_at, newer.id) > (current_consent.created_at, current_consent.id)
				)
		)
	`, audioID).Scan(&playbackGranted)
	if err != nil { return "", err }
	if !playbackGranted { return "", ErrAudioPlaybackForbidden }
	return objectKey, nil
}
