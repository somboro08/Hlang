package auth

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"strings"

	"github.com/coreos/go-oidc/v3/oidc"
)

type Identity struct {
	Issuer        string
	Subject       string
	Email         string
	EmailVerified bool
	DisplayName   string
}

type TokenVerifier interface {
	Verify(context.Context, string) (*Identity, error)
}

type OIDCVerifier struct {
	verifier *oidc.IDTokenVerifier
	issuer   string
}

func NewOIDCVerifier(ctx context.Context, issuer, audience string) (*OIDCVerifier, error) {
	issuer = strings.TrimRight(strings.TrimSpace(issuer), "/")
	audience = strings.TrimSpace(audience)
	if issuer == "" || audience == "" {
		return nil, errors.New("OIDC_ISSUER and OIDC_AUDIENCE are required")
	}
	if !strings.HasPrefix(issuer, "https://") {
		return nil, errors.New("OIDC_ISSUER must use HTTPS")
	}

	// Supabase Auth publishes its signing keys directly at this endpoint.
	// Avoid relying on generic OIDC discovery for access-token verification.
	jwksURL := fmt.Sprintf("%s/.well-known/jwks.json", issuer)
	keySet := oidc.NewRemoteKeySet(ctx, jwksURL)

	return &OIDCVerifier{
		issuer: issuer,
		verifier: oidc.NewVerifier(issuer, keySet, &oidc.Config{
			ClientID: audience,
			// Supabase's asymmetric signing keys use ES256 or RS256.
			// Do not accept symmetric HS256 tokens via a shared secret.
			SupportedSigningAlgs: []string{"ES256", "RS256"},
		}),
	}, nil
}

func (v *OIDCVerifier) Verify(ctx context.Context, raw string) (*Identity, error) {
	token, err := v.verifier.Verify(ctx, raw)
	if err != nil {
		return nil, err
	}
	if token.Issuer != v.issuer || strings.TrimSpace(token.Subject) == "" {
		return nil, errors.New("Supabase identity issuer or subject is invalid")
	}

	var claims struct {
		Role              string `json:"role"`
		IsAnonymous       bool   `json:"is_anonymous"`
		Email             string `json:"email"`
		EmailVerified     bool   `json:"email_verified"`
		Name              string `json:"name"`
		PreferredUsername string `json:"preferred_username"`
		UserMetadata      struct {
			DisplayName string `json:"display_name"`
			FullName    string `json:"full_name"`
			Name        string `json:"name"`
		} `json:"user_metadata"`
	}
	if err := token.Claims(&claims); err != nil {
		return nil, err
	}

	// Anonymous Supabase sessions also use the "authenticated" Postgres role.
	// Require both claims before creating or resolving a Hlang account.
	if claims.Role != "authenticated" || claims.IsAnonymous {
		return nil, errors.New("Supabase token is not for a non-anonymous authenticated user")
	}

	identity := &Identity{
		Issuer:        token.Issuer,
		Subject:       token.Subject,
		Email:         strings.TrimSpace(claims.Email),
		EmailVerified: claims.EmailVerified && strings.TrimSpace(claims.Email) != "",
		DisplayName:   strings.TrimSpace(claims.Name),
	}
	if identity.DisplayName == "" {
		identity.DisplayName = strings.TrimSpace(claims.UserMetadata.DisplayName)
	}
	if identity.DisplayName == "" {
		identity.DisplayName = strings.TrimSpace(claims.UserMetadata.FullName)
	}
	if identity.DisplayName == "" {
		identity.DisplayName = strings.TrimSpace(claims.UserMetadata.Name)
	}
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
		if !strings.HasPrefix(strings.ToLower(header), "bearer ") {
			http.Error(w, `{"error":"authentication_required"}`, http.StatusUnauthorized)
			return
		}
		raw := strings.TrimSpace(header[len("Bearer "):])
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
