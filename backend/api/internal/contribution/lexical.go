package contribution

import (
	"context"
	"errors"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
)

var (
	ErrInvalidLexicalContribution = errors.New("invalid lexical contribution")
	ErrSourceLanguageUnavailable = errors.New("source language unavailable")
)

type LexicalContributionInput struct {
	RequestID string
	SourceLanguageCode string
	TargetLanguageCode string
	SourceText string
	TargetText string
	ContextNote string
	ExampleSource string
	ExampleTarget string
}

type LexicalContributionSubmission struct {
	ItemID string `json:"item_id"`
	TranslationID string `json:"translation_id"`
	ReviewTaskID string `json:"review_task_id"`
	Status string `json:"status"`
	CreatedAt time.Time `json:"created_at"`
	Reused bool `json:"reused"`
}

func validLexicalContribution(in LexicalContributionInput) bool {
	if len(in.RequestID) != 36 || len(in.SourceLanguageCode) < 2 || len(in.SourceLanguageCode) > 16 ||
		len(in.TargetLanguageCode) < 2 || len(in.TargetLanguageCode) > 16 ||
		in.SourceLanguageCode == in.TargetLanguageCode ||
		len(strings.TrimSpace(in.SourceText)) == 0 || len(strings.TrimSpace(in.SourceText)) > 1000 ||
		len(strings.TrimSpace(in.TargetText)) == 0 || len(strings.TrimSpace(in.TargetText)) > 1000 ||
		len(strings.TrimSpace(in.ContextNote)) > 1000 ||
		len(strings.TrimSpace(in.ExampleSource)) > 1000 || len(strings.TrimSpace(in.ExampleTarget)) > 1000 {
		return false
	}
	for _, code := range []string{in.SourceLanguageCode, in.TargetLanguageCode} {
		for _, ch := range code {
			if !((ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9') || ch == '-') { return false }
		}
	}
	if (strings.TrimSpace(in.ExampleSource) == "") != (strings.TrimSpace(in.ExampleTarget) == "") { return false }
	return true
}

// SubmitLexicalContribution creates a private-to-review source entry and its
// proposed translation in one transaction. The stable request ID makes retries
// safe after a timeout or app restart.
func (r *Repository) SubmitLexicalContribution(ctx context.Context, contributorID string, in LexicalContributionInput) (LexicalContributionSubmission, error) {
	in.SourceText = strings.TrimSpace(in.SourceText)
	in.TargetText = strings.TrimSpace(in.TargetText)
	in.ContextNote = strings.TrimSpace(in.ContextNote)
	in.ExampleSource = strings.TrimSpace(in.ExampleSource)
	in.ExampleTarget = strings.TrimSpace(in.ExampleTarget)
	if !validLexicalContribution(in) { return LexicalContributionSubmission{}, ErrInvalidLexicalContribution }

	tx, err := r.db.BeginTx(ctx, pgx.TxOptions{})
	if err != nil { return LexicalContributionSubmission{}, err }
	defer tx.Rollback(ctx)

	// Serialize retries with the same author/request ID, even before the first
	// transaction has committed its unique-index entry.
	_, err = tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtextextended($1, 0))`, contributorID+":"+in.RequestID)
	if err != nil { return LexicalContributionSubmission{}, err }

	var existing LexicalContributionSubmission
	err = tx.QueryRow(ctx, `
		SELECT li.id::text, tr.id::text, rt.id::text, tr.status, tr.created_at
		FROM translations tr
		JOIN linguistic_items li ON li.id = tr.item_id
		JOIN review_tasks rt ON rt.translation_id = tr.id
		WHERE tr.contributor_id = $1::uuid AND tr.client_request_id = $2::uuid
	`, contributorID, in.RequestID).Scan(&existing.ItemID, &existing.TranslationID, &existing.ReviewTaskID, &existing.Status, &existing.CreatedAt)
	if err == nil {
		existing.Reused = true
		if err := tx.Commit(ctx); err != nil { return LexicalContributionSubmission{}, err }
		return existing, nil
	}
	if err != pgx.ErrNoRows { return LexicalContributionSubmission{}, err }

	var sourceActive, targetActive bool
	if err := tx.QueryRow(ctx, `SELECT is_active FROM languages WHERE code = $1`, in.SourceLanguageCode).Scan(&sourceActive); err != nil || !sourceActive {
		if err == pgx.ErrNoRows || err == nil { return LexicalContributionSubmission{}, ErrSourceLanguageUnavailable }
		return LexicalContributionSubmission{}, err
	}
	if err := tx.QueryRow(ctx, `SELECT is_active FROM languages WHERE code = $1`, in.TargetLanguageCode).Scan(&targetActive); err != nil || !targetActive {
		if err == pgx.ErrNoRows || err == nil { return LexicalContributionSubmission{}, ErrLanguageUnavailable }
		return LexicalContributionSubmission{}, err
	}

	var result LexicalContributionSubmission
	err = tx.QueryRow(ctx, `
		INSERT INTO linguistic_items (language_code, item_type, text, description, created_by, visibility)
		VALUES ($1, 'lexical_entry', $2, NULLIF($3, ''), $4::uuid, 'unlisted')
		RETURNING id::text, created_at
	`, in.SourceLanguageCode, in.SourceText, in.ContextNote, contributorID).Scan(&result.ItemID, &result.CreatedAt)
	if err != nil { return LexicalContributionSubmission{}, err }

	err = tx.QueryRow(ctx, `
		INSERT INTO translations (item_id, language_code, text, status, contributor_id, confidence_note, client_request_id)
		VALUES ($1::uuid, $2, $3, 'submitted', $4::uuid, NULLIF($5, ''), $6::uuid)
		RETURNING id::text, status, created_at
	`, result.ItemID, in.TargetLanguageCode, in.TargetText, contributorID, in.ContextNote, in.RequestID).Scan(&result.TranslationID, &result.Status, &result.CreatedAt)
	if err != nil { return LexicalContributionSubmission{}, err }

	if in.ExampleSource != "" {
		_, err = tx.Exec(ctx, `
			INSERT INTO linguistic_examples (item_id, source_language_code, source_text, target_language_code, target_text, context, contributor_id)
			VALUES ($1::uuid, $2, $3, $4, $5, NULLIF($6, ''), $7::uuid)
		`, result.ItemID, in.SourceLanguageCode, in.ExampleSource, in.TargetLanguageCode, in.ExampleTarget, in.ContextNote, contributorID)
		if err != nil { return LexicalContributionSubmission{}, err }
	}

	err = tx.QueryRow(ctx, `
		INSERT INTO review_tasks (translation_id, required_votes)
		VALUES ($1::uuid, 2) RETURNING id::text
	`, result.TranslationID).Scan(&result.ReviewTaskID)
	if err != nil { return LexicalContributionSubmission{}, err }

	_, err = tx.Exec(ctx, `
		INSERT INTO contribution_events (entity_type, entity_id, actor_id, event_type, next_state, metadata)
		VALUES ('translation', $1::uuid, $2::uuid, 'submitted',
			jsonb_build_object('status', 'submitted'),
			jsonb_build_object('source_language_code', $3, 'target_language_code', $4, 'request_id', $5))
	`, result.TranslationID, contributorID, in.SourceLanguageCode, in.TargetLanguageCode, in.RequestID)
	if err != nil { return LexicalContributionSubmission{}, err }

	if err := tx.Commit(ctx); err != nil { return LexicalContributionSubmission{}, err }
	return result, nil
}
