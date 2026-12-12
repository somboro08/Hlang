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

// EnsureActive blocks existing access tokens as soon as an account enters
// deletion processing, even though Supabase JWTs remain valid until expiry.
func (r *Repository) EnsureActive(ctx context.Context, identity *auth.Identity) error {
	if identity == nil || strings.TrimSpace(identity.Issuer) == "" || strings.TrimSpace(identity.Subject) == "" {
		return errors.New("verified identity is required")
	}
	var status string
	err := r.db.QueryRow(ctx, `
		SELECT ua.status
		FROM user_accounts ua
		JOIN user_identities ui ON ui.user_id = ua.id
		WHERE ui.issuer = $1 AND ui.subject = $2
	`, identity.Issuer, identity.Subject).Scan(&status)
	if errors.Is(err, pgx.ErrNoRows) {
		_, err = r.ResolveOrCreate(ctx, identity)
		return err
	}
	if err != nil {
		return err
	}
	if status != "active" {
		return ErrAccountUnavailable
	}
	return nil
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


// UpdateInput contains the editable, non-identity profile fields.
type UpdateInput struct {
	DisplayName string
	Bio string
	PreferredLocale string
}

// Update changes only the authenticated user's own profile.
func (r *Repository) Update(ctx context.Context, userID string, input UpdateInput) (Profile, error) {
	input.DisplayName = strings.TrimSpace(input.DisplayName)
	input.Bio = strings.TrimSpace(input.Bio)
	input.PreferredLocale = strings.TrimSpace(input.PreferredLocale)
	if userID == "" || len(input.DisplayName) < 1 || len(input.DisplayName) > 80 ||
		len(input.Bio) > 500 || !validLocale(input.PreferredLocale) {
		return Profile{}, errors.New("invalid profile update")
	}
	var bio *string
	if input.Bio != "" { bio = &input.Bio }
	var result Profile
	err := r.db.QueryRow(ctx, `
		UPDATE user_profiles
		SET display_name = $2, bio = $3, preferred_locale = $4
		WHERE user_id = $1::uuid
		RETURNING user_id::text, display_name, bio, avatar_url, preferred_locale, created_at
	`, userID, input.DisplayName, bio, input.PreferredLocale).Scan(
		&result.ID, &result.DisplayName, &result.Bio, &result.AvatarURL,
		&result.PreferredLocale, &result.CreatedAt,
	)
	if err != nil { return Profile{}, err }
	return result, nil
}

func validLocale(locale string) bool {
	if len(locale) < 2 || len(locale) > 24 { return false }
	parts := strings.Split(locale, "-")
	if len(parts[0]) < 2 || len(parts[0]) > 3 { return false }
	for _, part := range parts {
		if len(part) < 2 || len(part) > 8 { return false }
		for _, char := range part {
			if !((char >= 'a' && char <= 'z') || (char >= '0' && char <= '9')) { return false }
		}
	}
	for _, char := range parts[0] {
		if char < 'a' || char > 'z' { return false }
	}
	return true
}
