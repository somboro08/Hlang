package profile

import (
	"context"
	"errors"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"

	"hlang/backend/api/internal/auth"
)

var ErrAccountUnavailable = errors.New("account is unavailable")

type Profile struct {
	ID string `json:"id"`
	DisplayName string `json:"display_name"`
	Bio *string `json:"bio,omitempty"`
	AvatarURL *string `json:"avatar_url,omitempty"`
	PreferredLocale string `json:"preferred_locale"`
	CreatedAt time.Time `json:"created_at"`
}

type Repository struct { db *pgxpool.Pool }

func NewRepository(db *pgxpool.Pool) *Repository { return &Repository{db: db} }

func (r *Repository) ResolveOrCreate(ctx context.Context, identity *auth.Identity) (Profile, error) {
	if identity == nil || strings.TrimSpace(identity.Issuer) == "" || strings.TrimSpace(identity.Subject) == "" {
		return Profile{}, errors.New("verified identity is required")
	}
	for attempt := 0; attempt < 3; attempt++ {
		result, err := r.resolveOnce(ctx, identity)
		if err == nil || !isUniqueViolation(err) { return result, err }
	}
	return Profile{}, errors.New("could not resolve identity after concurrent account creation")
}

func (r *Repository) resolveOnce(ctx context.Context, identity *auth.Identity) (Profile, error) {
	tx, err := r.db.BeginTx(ctx, pgx.TxOptions{})
	if err != nil { return Profile{}, err }
	defer tx.Rollback(ctx)

	var userID string
	err = tx.QueryRow(ctx, `SELECT user_id::text FROM user_identities WHERE issuer = $1 AND subject = $2 FOR UPDATE`, identity.Issuer, identity.Subject).Scan(&userID)
	if errors.Is(err, pgx.ErrNoRows) {
		err = tx.QueryRow(ctx, `INSERT INTO user_accounts DEFAULT VALUES RETURNING id::text`).Scan(&userID)
		if err != nil { return Profile{}, err }
		_, err = tx.Exec(ctx, `INSERT INTO user_identities (user_id, issuer, subject, email, email_verified, last_authenticated_at) VALUES ($1::uuid, $2, $3, NULLIF($4, ''), $5, now())`, userID, identity.Issuer, identity.Subject, identity.Email, identity.EmailVerified)
		if err != nil { return Profile{}, err }
	} else if err != nil { return Profile{}, err } else {
		_, err = tx.Exec(ctx, `UPDATE user_identities SET email = NULLIF($3, ''), email_verified = $4, last_authenticated_at = now() WHERE issuer = $1 AND subject = $2`, identity.Issuer, identity.Subject, identity.Email, identity.EmailVerified)
		if err != nil { return Profile{}, err }
	}

	var status string
	if err := tx.QueryRow(ctx, `SELECT status FROM user_accounts WHERE id = $1::uuid`, userID).Scan(&status); err != nil { return Profile{}, err }
	if status != "active" { return Profile{}, ErrAccountUnavailable }

	name := strings.TrimSpace(identity.DisplayName)
	if name == "" { name = "Utilisateur Hlang" }
	_, err = tx.Exec(ctx, `INSERT INTO user_profiles (user_id, display_name) VALUES ($1::uuid, $2) ON CONFLICT (user_id) DO NOTHING`, userID, name)
	if err != nil { return Profile{}, err }

	var result Profile
	err = tx.QueryRow(ctx, `SELECT user_id::text, display_name, bio, avatar_url, preferred_locale, created_at FROM user_profiles WHERE user_id = $1::uuid`, userID).Scan(&result.ID, &result.DisplayName, &result.Bio, &result.AvatarURL, &result.PreferredLocale, &result.CreatedAt)
	if err != nil { return Profile{}, err }
	if err := tx.Commit(ctx); err != nil { return Profile{}, err }
	return result, nil
}

func isUniqueViolation(err error) bool {
	var pgErr *pgconn.PgError
	return errors.As(err, &pgErr) && pgErr.Code == "23505"
}
