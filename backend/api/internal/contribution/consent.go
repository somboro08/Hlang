package contribution

import (
	"context"
	"errors"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

var ErrInvalidConsent = errors.New("invalid consent")

var allowedPurposes = map[string]struct{}{
	"community_playback": {},
	"research": {},
	"model_training": {},
	"public_distribution": {},
}

type Consent struct {
	Purpose string `json:"purpose"`
	Status string `json:"status"`
	ConsentTextVersion string `json:"consent_text_version"`
	GrantedAt *time.Time `json:"granted_at,omitempty"`
	WithdrawnAt *time.Time `json:"withdrawn_at,omitempty"`
	UpdatedAt time.Time `json:"updated_at"`
}

type Repository struct { db *pgxpool.Pool }

func NewRepository(db *pgxpool.Pool) *Repository { return &Repository{db: db} }

func validConsent(purpose, status, version string) bool {
	_, ok := allowedPurposes[purpose]
	return ok && (status == "granted" || status == "withdrawn") && len(strings.TrimSpace(version)) > 0 && len(version) <= 64
}

func (r *Repository) ListConsents(ctx context.Context, userID string) ([]Consent, error) {
	rows, err := r.db.Query(ctx, `
		SELECT DISTINCT ON (c.purpose)
			c.purpose, c.status, c.consent_text_version, c.granted_at, c.withdrawn_at, c.created_at
		FROM speaker_profiles s
		JOIN speaker_consents c ON c.speaker_id = s.id
		WHERE s.user_id = $1::uuid
		ORDER BY c.purpose, c.created_at DESC, c.id DESC
	`, userID)
	if err != nil { return nil, err }
	defer rows.Close()
	result := make([]Consent, 0, len(allowedPurposes))
	for rows.Next() {
		var item Consent
		if err := rows.Scan(&item.Purpose, &item.Status, &item.ConsentTextVersion, &item.GrantedAt, &item.WithdrawnAt, &item.UpdatedAt); err != nil { return nil, err }
		result = append(result, item)
	}
	return result, rows.Err()
}

func (r *Repository) SetConsent(ctx context.Context, userID, purpose, status, version string) (Consent, error) {
	if !validConsent(purpose, status, version) { return Consent{}, ErrInvalidConsent }
	tx, err := r.db.BeginTx(ctx, pgx.TxOptions{})
	if err != nil { return Consent{}, err }
	defer tx.Rollback(ctx)

	// Use the same account-scoped advisory lock as audio submission. This
	// keeps concurrent profile creation deterministic even before migration 006
	// installs the database-level partial unique index.
	if _, err = tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtextextended($1, 0))`, userID); err != nil {
		return Consent{}, err
	}
	var speakerID string
	err = tx.QueryRow(ctx, `
		SELECT id::text FROM speaker_profiles
		WHERE user_id = $1::uuid
		ORDER BY created_at, id
		LIMIT 1 FOR UPDATE
	`, userID).Scan(&speakerID)
	if err == pgx.ErrNoRows {
		err = tx.QueryRow(ctx, `INSERT INTO speaker_profiles (user_id) VALUES ($1::uuid) RETURNING id::text`, userID).Scan(&speakerID)
	}
	if err != nil { return Consent{}, err }

	var result Consent
	err = tx.QueryRow(ctx, `
		INSERT INTO speaker_consents (
			speaker_id, purpose, status, consent_text_version, granted_at, withdrawn_at
		) VALUES (
			$1::uuid, $2, $3, $4,
			CASE WHEN $3 = 'granted' THEN now() ELSE NULL END,
			CASE WHEN $3 = 'withdrawn' THEN now() ELSE NULL END
		)
		RETURNING purpose, status, consent_text_version, granted_at, withdrawn_at, created_at
	`, speakerID, purpose, status, version).Scan(
		&result.Purpose, &result.Status, &result.ConsentTextVersion,
		&result.GrantedAt, &result.WithdrawnAt, &result.UpdatedAt,
	)
	if err != nil { return Consent{}, err }
	if err := tx.Commit(ctx); err != nil { return Consent{}, err }
	return result, nil
}
