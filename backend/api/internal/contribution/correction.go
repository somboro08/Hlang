package contribution

import (
	"context"
	"errors"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
)

var (
	ErrCorrectionNotAllowed = errors.New("correction is not allowed")
	ErrInvalidCorrection = errors.New("invalid contribution correction")
)

type ContributionCorrectionInput struct {
	Text string
	ConfidenceNote string
}

type ContributionCorrectionResult struct {
	TranslationID string `json:"translation_id"`
	ReviewTaskID string `json:"review_task_id"`
	Status string `json:"status"`
	Text string `json:"text"`
	CreatedAt time.Time `json:"created_at"`
}

func (r *Repository) CorrectContribution(ctx context.Context, contributorID, translationID string, input ContributionCorrectionInput) (ContributionCorrectionResult, error) {
	input.Text = strings.TrimSpace(input.Text)
	input.ConfidenceNote = strings.TrimSpace(input.ConfidenceNote)
	if input.Text == "" || len(input.Text) > 1000 || len(input.ConfidenceNote) > 500 {
		return ContributionCorrectionResult{}, ErrInvalidCorrection
	}

	tx, err := r.db.BeginTx(ctx, pgx.TxOptions{})
	if err != nil { return ContributionCorrectionResult{}, err }
	defer tx.Rollback(ctx)

	var currentStatus, latestTaskStatus string
	err = tx.QueryRow(ctx, `
		SELECT tr.status, rt.status
		FROM translations tr
		JOIN LATERAL (
			SELECT status FROM review_tasks
			WHERE translation_id = tr.id
			ORDER BY created_at DESC, id DESC
			LIMIT 1
		) rt ON true
		WHERE tr.id = $1::uuid AND tr.contributor_id = $2::uuid
		FOR UPDATE OF tr
	`, translationID, contributorID).Scan(&currentStatus, &latestTaskStatus)
	if err == pgx.ErrNoRows { return ContributionCorrectionResult{}, ErrCorrectionNotAllowed }
	if err != nil { return ContributionCorrectionResult{}, err }
	if currentStatus != "needs_revision" || latestTaskStatus != "needs_revision" {
		return ContributionCorrectionResult{}, ErrCorrectionNotAllowed
	}

	var result ContributionCorrectionResult
	err = tx.QueryRow(ctx, `
		UPDATE translations
		SET text = $3, confidence_note = NULLIF($4, ''),
			status = 'submitted', reviewed_at = NULL
		WHERE id = $1::uuid AND contributor_id = $2::uuid
		RETURNING id::text, text, status, created_at
	`, translationID, contributorID, input.Text, input.ConfidenceNote).Scan(
		&result.TranslationID, &result.Text, &result.Status, &result.CreatedAt,
	)
	if err != nil { return ContributionCorrectionResult{}, err }

	err = tx.QueryRow(ctx, `
		INSERT INTO review_tasks (translation_id, required_votes)
		VALUES ($1::uuid, 2)
		RETURNING id::text
	`, translationID).Scan(&result.ReviewTaskID)
	if err != nil { return ContributionCorrectionResult{}, err }

	_, err = tx.Exec(ctx, `
		INSERT INTO contribution_events (entity_type, entity_id, actor_id, event_type, previous_state, next_state, metadata)
		VALUES ('translation', $1::uuid, $2::uuid, 'correction_resubmitted',
			jsonb_build_object('status', 'needs_revision'),
			jsonb_build_object('status', 'submitted'),
			jsonb_build_object('review_task_id', $3::uuid))
	`, translationID, contributorID, result.ReviewTaskID)
	if err != nil { return ContributionCorrectionResult{}, err }

	if err := tx.Commit(ctx); err != nil { return ContributionCorrectionResult{}, err }
	return result, nil
}
