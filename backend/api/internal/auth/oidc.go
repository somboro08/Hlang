package auth

import (
	"context"
	"errors"
	"net/http"
	"strings"

	"github.com/coreos/go-oidc/v3/oidc"
)

type Identity struct {
	Issuer string
	Subject string
	Email string
	EmailVerified bool
	DisplayName string
}

type TokenVerifier interface {
	Verify(context.Context, string) (*Identity, error)
}

type OIDCVerifier struct {
	verifier *oidc.IDTokenVerifier
	issuer string
}

func NewOIDCVerifier(ctx context.Context, issuer, audience string) (*OIDCVerifier, error) {
	issuer = strings.TrimSpace(issuer)
	audience = strings.TrimSpace(audience)
	if issuer == "" || audience == "" {
		return nil, errors.New("OIDC_ISSUER and OIDC_AUDIENCE are required")
	}
	if !strings.HasPrefix(issuer, "https://") {
		return nil, errors.New("OIDC_ISSUER must use HTTPS")
	}
	provider, err := oidc.NewProvider(ctx, issuer)
	if err != nil {
		return nil, err
	}
	return &OIDCVerifier{
		issuer: issuer,
		verifier: provider.Verifier(&oidc.Config{
			ClientID: audience,
			SkipClientIDCheck: false,
		}),
	}, nil
}

func (v *OIDCVerifier) Verify(ctx context.Context, raw string) (*Identity, error) {
	token, err := v.verifier.Verify(ctx, raw)
	if err != nil {
		return nil, err
	}
	if token.Issuer != v.issuer || strings.TrimSpace(token.Subject) == "" {
		return nil, errors.New("OIDC identity issuer or subject is invalid")
	}
	identity := &Identity{Issuer: token.Issuer, Subject: token.Subject}
	var claims struct {
		Email string `json:"email"`
		EmailVerified bool `json:"email_verified"`
		Name string `json:"name"`
		PreferredUsername string `json:"preferred_username"`
	}
	if err := token.Claims(&claims); err != nil {
		return nil, err
	}
	identity.Email = strings.TrimSpace(claims.Email)
	identity.EmailVerified = claims.EmailVerified && identity.Email != ""
	identity.DisplayName = strings.TrimSpace(claims.Name)
	if identity.DisplayName == "" {
		identity.DisplayName = strings.TrimSpace(claims.PreferredUsername)
	}
	return identity, nil
}

type identityContextKey struct{}

func IdentityFromContext(ctx context.Context) (*Identity, bool) {
	identity, ok := ctx.Value(identityContextKey{}).(*Identity)
	return identity, ok && identity != nil
}

func RequireIdentity(verifier TokenVerifier, next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		header := r.Header.Get("Authorization")
		if !strings.HasPrefix(header, "Bearer ") {
			http.Error(w, `{"error":"authentication_required"}`, http.StatusUnauthorized)
			return
		}
		raw := strings.TrimSpace(strings.TrimPrefix(header, "Bearer "))
		if raw == "" || strings.ContainsAny(raw, " \t\r\n") {
			http.Error(w, `{"error":"invalid_access_token"}`, http.StatusUnauthorized)
			return
		}
		identity, err := verifier.Verify(r.Context(), raw)
		if err != nil || identity == nil || identity.Issuer == "" || identity.Subject == "" {
			http.Error(w, `{"error":"invalid_access_token"}`, http.StatusUnauthorized)
			return
		}
		ctx := context.WithValue(r.Context(), identityContextKey{}, identity)
		next.ServeHTTP(w, r.WithContext(ctx))
	})
}
