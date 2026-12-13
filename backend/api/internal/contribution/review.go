package contribution

import (
	"context"
	"errors"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

var (
	ErrInvalidReviewVote = errors.New("invalid review vote")
	ErrReviewTaskNotFound = errors.New("review task not found")
	ErrReviewTaskClosed = errors.New("review task is closed")
	ErrSelfReview = errors.New("contributors cannot review their own work")
	ErrAlreadyVoted = errors.New("reviewer has already voted")
)

type ReviewTask struct {
	ID string `json:"id"`
	TargetType string `json:"target_type"`
	TargetID string `json:"target_id"`
	Text string `json:"text"`
	SourceText string `json:"source_text"`
	ProposedText string `json:"proposed_text"`
	RequiredVotes int16 `json:"required_votes"`
	CreatedAt time.Time `json:"created_at"`
	DueAt *time.Time `json:"due_at,omitempty"`
}

type ReviewOutcome struct {
	TaskID string `json:"task_id"`
	Decision string `json:"decision"`
	ApproveVotes int16 `json:"approve_votes"`
	RejectVotes int16 `json:"reject_votes"`
	NeedsRevisionVotes int16 `json:"needs_revision_votes"`
	RequiredVotes int16 `json:"required_votes"`
	TaskStatus string `json:"task_status"`
}

func validReviewDecision(decision, comment string) bool {
	return (decision == "approve" || decision == "reject" || decision == "needs_revision") &&
		len(strings.TrimSpace(comment)) <= 1000 &&
		(decision != "needs_revision" || strings.TrimSpace(comment) != "")
}

func (r *Repository) ListReviewTasks(ctx context.Context, reviewerID string, limit int) ([]ReviewTask, error) {
	rows, err := r.db.Query(ctx, `
		SELECT
			rt.id::text,
			CASE WHEN rt.audio_contribution_id IS NULL THEN 'translation' ELSE 'audio' END,
			COALESCE(rt.audio_contribution_id, rt.translation_id)::text,
			COALESCE(tr.text, ac.target_text, li.text, ac.source_text, ''),
			COALESCE(ac.source_text, li.text, ''),
			COALESCE(tr.text, ac.target_text, ''),
			rt.required_votes,
			rt.created_at,
			rt.due_at
		FROM review_tasks rt
		LEFT JOIN audio_contributions ac ON ac.id = rt.audio_contribution_id
		LEFT JOIN translations tr ON tr.id = rt.translation_id
		LEFT JOIN linguistic_items li ON li.id = COALESCE(ac.item_id, tr.item_id)
		WHERE rt.status IN ('open', 'in_progress')
			AND rt.contributor_id <> $1::uuid
			AND (
				rt.audio_contribution_id IS NULL
				OR EXISTS (
					SELECT 1
					FROM audio_contributions consent_audio
					JOIN speaker_consents consent
						ON consent.speaker_id = consent_audio.speaker_id
					WHERE consent_audio.id = rt.audio_contribution_id
						AND consent.purpose = 'community_playback'
						AND consent.status = 'granted'
						AND consent.id = (
							SELECT latest.id
							FROM speaker_consents latest
							WHERE latest.speaker_id = consent_audio.speaker_id
								AND latest.purpose = 'community_playback'
							ORDER BY latest.created_at DESC, latest.id DESC
							LIMIT 1
						)
				)
			)
			AND (rt.due_at IS NULL OR rt.due_at > now())
		ORDER BY rt.created_at ASC, rt.id ASC
		LIMIT $2
	`, reviewerID, limit)
	if err != nil { return nil, err }
	defer rows.Close()
	result := make([]ReviewTask, 0, limit)
	for rows.Next() {
		var task ReviewTask
		if err := rows.Scan(&task.ID, &task.TargetType, &task.TargetID, &task.Text, &task.SourceText, &task.ProposedText, &task.RequiredVotes, &task.CreatedAt, &task.DueAt); err != nil { return nil, err }
		result = append(result, task)
	}
	return result, rows.Err()
}

func (r *Repository) SubmitReviewVote(ctx context.Context, reviewerID, taskID, decision, comment string) (ReviewOutcome, error) {
	if !validReviewDecision(decision, comment) { return ReviewOutcome{}, ErrInvalidReviewVote }
	tx, err := r.db.BeginTx(ctx, pgx.TxOptions{})
	if err != nil { return ReviewOutcome{}, err }
	defer tx.Rollback(ctx)

	var authorID, status string
	var required int16
	var audioID, translationID *string
	err = tx.QueryRow(ctx, `
		SELECT contributor_id::text, status, required_votes,
			audio_contribution_id::text, translation_id::text
		FROM review_tasks WHERE id = $1::uuid FOR UPDATE
	`, taskID).Scan(&authorID, &status, &required, &audioID, &translationID)
	if err == pgx.ErrNoRows { return ReviewOutcome{}, ErrReviewTaskNotFound }
	if err != nil { return ReviewOutcome{}, err }
	if status != "open" && status != "in_progress" { return ReviewOutcome{}, ErrReviewTaskClosed }
	if authorID == reviewerID { return ReviewOutcome{}, ErrSelfReview }

	_, err = tx.Exec(ctx, `
		INSERT INTO review_votes (task_id, reviewer_id, decision, comment)
		VALUES ($1::uuid, $2::uuid, $3, NULLIF($4, ''))
	`, taskID, reviewerID, decision, strings.TrimSpace(comment))
	if err != nil {
		var pgErr *pgconn.PgError
		if errors.As(err, &pgErr) && pgErr.Code == "23505" { return ReviewOutcome{}, ErrAlreadyVoted }
		return ReviewOutcome{}, err
	}

	outcome := ReviewOutcome{TaskID:taskID, Decision:decision, RequiredVotes:required}
	err = tx.QueryRow(ctx, `
		SELECT
			count(*) FILTER (WHERE decision = 'approve')::smallint,
			count(*) FILTER (WHERE decision = 'reject')::smallint,
			count(*) FILTER (WHERE decision = 'needs_revision')::smallint
		FROM review_votes WHERE task_id = $1::uuid
	`, taskID).Scan(&outcome.ApproveVotes, &outcome.RejectVotes, &outcome.NeedsRevisionVotes)
	if err != nil { return ReviewOutcome{}, err }

	outcome.TaskStatus = "in_progress"
	var completedStatus string
	switch {
	case outcome.ApproveVotes >= required:
		completedStatus = "accepted"
	case outcome.RejectVotes >= required:
		completedStatus = "rejected"
	case outcome.NeedsRevisionVotes >= required:
		completedStatus = "needs_revision"
	}
	if completedStatus != "" {
		outcome.TaskStatus = completedStatus
		_, err = tx.Exec(ctx, `UPDATE review_tasks SET status = $2, completed_at = now() WHERE id = $1::uuid`, taskID, completedStatus)
		if err != nil { return ReviewOutcome{}, err }
		if audioID != nil {
			audioStatus := "community_verified"
			switch completedStatus {
			case "rejected": audioStatus = "rejected"
			case "needs_revision": audioStatus = "needs_rerecording"
			}
			_, err = tx.Exec(ctx, `UPDATE audio_contributions SET status = $2 WHERE id = $1::uuid`, *audioID, audioStatus)
		} else if translationID != nil {
			translationStatus := completedStatus
			_, err = tx.Exec(ctx, `UPDATE translations SET status = $2, reviewed_at = now() WHERE id = $1::uuid`, *translationID, translationStatus)
			if err == nil && completedStatus == "accepted" {
				// New lexical entries remain unlisted until the translation reaches
				// the approval quorum. Existing public corpus entries are unchanged.
				_, err = tx.Exec(ctx, `UPDATE linguistic_items SET visibility = 'public' WHERE id = (SELECT item_id FROM translations WHERE id = $1::uuid) AND visibility = 'unlisted'`, *translationID)
			}
		}
		if err != nil { return ReviewOutcome{}, err }
	} else {
		_, err = tx.Exec(ctx, `UPDATE review_tasks SET status = 'in_progress' WHERE id = $1::uuid`, taskID)
		if err != nil { return ReviewOutcome{}, err }
	}
	_, err = tx.Exec(ctx, `
		INSERT INTO contribution_events (entity_type, entity_id, actor_id, event_type, metadata)
		VALUES ('review_task', $1::uuid, $2::uuid, 'vote_submitted',
			jsonb_build_object('decision', $3, 'task_status', $4))
	`, taskID, reviewerID, decision, outcome.TaskStatus)
	if err != nil { return ReviewOutcome{}, err }
	if err := tx.Commit(ctx); err != nil { return ReviewOutcome{}, err }
	return outcome, nil
}
