package contribution

import (
	"context"
	"errors"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
)

var (
	ErrInvalidTranslation = errors.New("invalid translation submission")
	ErrTargetItemUnavailable = errors.New("target item unavailable")
	ErrLanguageUnavailable = errors.New("target language unavailable")
	ErrDialectUnavailable = errors.New("dialect unavailable for target language")
	ErrOrthographyUnavailable = errors.New("orthography unavailable for target language")
)

type TranslationInput struct {
	ItemID string
	LanguageCode string
	Text string
	DialectID string
	OrthographyID string
	ConfidenceNote string
}

type TranslationSubmission struct {
	TranslationID string `json:"translation_id"`
	ReviewTaskID string `json:"review_task_id"`
	Status string `json:"status"`
	CreatedAt time.Time `json:"created_at"`
}

func validTranslationInput(input TranslationInput) bool {
	text := strings.TrimSpace(input.Text)
	if len(text) == 0 || len(text) > 1000 ||
		len(input.LanguageCode) < 2 || len(input.LanguageCode) > 16 ||
		len(strings.TrimSpace(input.ConfidenceNote)) > 500 {
		return false
	}
	for _, char := range input.LanguageCode {
		if !((char >= 'a' && char <= 'z') || (char >= '0' && char <= '9') || char == '-') {
			return false
		}
	}
	return true
}

func (r *Repository) SubmitTranslation(ctx context.Context, contributorID string, input TranslationInput) (TranslationSubmission, error) {
	input.Text = strings.TrimSpace(input.Text)
	input.LanguageCode = strings.TrimSpace(input.LanguageCode)
	input.ConfidenceNote = strings.TrimSpace(input.ConfidenceNote)
	if !validTranslationInput(input) { return TranslationSubmission{}, ErrInvalidTranslation }

	tx, err := r.db.BeginTx(ctx, pgx.TxOptions{})
	if err != nil { return TranslationSubmission{}, err }
	defer tx.Rollback(ctx)

	var sourceLanguage string
	err = tx.QueryRow(ctx, `
		SELECT language_code FROM linguistic_items
		WHERE id = $1::uuid AND visibility = 'public'
		FOR SHARE
	`, input.ItemID).Scan(&sourceLanguage)
	if err == pgx.ErrNoRows { return TranslationSubmission{}, ErrTargetItemUnavailable }
	if err != nil { return TranslationSubmission{}, err }

	var active bool
	err = tx.QueryRow(ctx, `SELECT is_active FROM languages WHERE code = $1`, input.LanguageCode).Scan(&active)
	if err == pgx.ErrNoRows || (err == nil && !active) { return TranslationSubmission{}, ErrLanguageUnavailable }
	if err != nil { return TranslationSubmission{}, err }

	if input.DialectID != "" {
		err = tx.QueryRow(ctx, `SELECT EXISTS(SELECT 1 FROM dialects WHERE id = $1::uuid AND language_code = $2)`, input.DialectID, input.LanguageCode).Scan(&active)
		if err != nil { return TranslationSubmission{}, err }
		if !active { return TranslationSubmission{}, ErrDialectUnavailable }
	}
	if input.OrthographyID != "" {
		err = tx.QueryRow(ctx, `SELECT EXISTS(SELECT 1 FROM orthographies WHERE id = $1::uuid AND language_code = $2)`, input.OrthographyID, input.LanguageCode).Scan(&active)
		if err != nil { return TranslationSubmission{}, err }
		if !active { return TranslationSubmission{}, ErrOrthographyUnavailable }
	}

	var result TranslationSubmission
	err = tx.QueryRow(ctx, `
		INSERT INTO translations (
			item_id, language_code, dialect_id, orthography_id,
			text, status, contributor_id, confidence_note
		) VALUES (
			$1::uuid, $2, NULLIF($3, '')::uuid, NULLIF($4, '')::uuid,
			$5, 'submitted', $6::uuid, NULLIF($7, '')
		)
		RETURNING id::text, status, created_at
	`, input.ItemID, input.LanguageCode, input.DialectID, input.OrthographyID,
		input.Text, contributorID, input.ConfidenceNote,
	).Scan(&result.TranslationID, &result.Status, &result.CreatedAt)
	if err != nil { return TranslationSubmission{}, err }

	err = tx.QueryRow(ctx, `
		INSERT INTO review_tasks (translation_id, required_votes)
		VALUES ($1::uuid, 2)
		RETURNING id::text
	`, result.TranslationID).Scan(&result.ReviewTaskID)
	if err != nil { return TranslationSubmission{}, err }

	_, err = tx.Exec(ctx, `
		INSERT INTO contribution_events (entity_type, entity_id, actor_id, event_type, next_state)
		VALUES ('translation', $1::uuid, $2::uuid, 'submitted',
			jsonb_build_object('status', 'submitted', 'language_code', $3))
	`, result.TranslationID, contributorID, input.LanguageCode)
	if err != nil { return TranslationSubmission{}, err }

	if err := tx.Commit(ctx); err != nil { return TranslationSubmission{}, err }
	return result, nil
}
