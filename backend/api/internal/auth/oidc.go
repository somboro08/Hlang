package auth

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"strings"
	"time"

	"github.com/coreos/go-oidc/v3/oidc"
)

type Identity struct {
	Issuer        string
	Subject       string
	Email         string
	EmailVerified bool
	AuthTime      int64
	DisplayName   string
	Roles         []string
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
		AuthTime          int64  `json:"auth_time"`
		Name              string `json:"name"`
		PreferredUsername string `json:"preferred_username"`
		AppMetadata struct {
			Role string `json:"role"`
			Roles []string `json:"roles"`
		} `json:"app_metadata"`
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
		AuthTime:      claims.AuthTime,
		DisplayName:   strings.TrimSpace(claims.Name),
		Roles:         trustedRoles(claims.AppMetadata.Role, claims.AppMetadata.Roles),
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

// HasRecentAuthentication checks the signed auth_time claim, not iat.
// Refreshing an old session does not satisfy this check.
func HasRecentAuthentication(authTime int64, now time.Time, maxAge time.Duration) bool {
	if authTime <= 0 || maxAge <= 0 {
		return false
	}
	age := now.Sub(time.Unix(authTime, 0))
	return age >= 0 && age <= maxAge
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


// trustedRoles accepts authorization claims only from signed app_metadata.
// user_metadata is deliberately never consulted for permissions.
func trustedRoles(primary string, additional []string) []string {
	allowed := map[string]struct{}{
		"language_author": {},
		"language_reviewer": {},
		"language_admin": {},
	}
	seen := make(map[string]struct{}, len(additional)+1)
	result := make([]string, 0, len(additional)+1)
	for _, candidate := range append([]string{primary}, additional...) {
		role := strings.TrimSpace(candidate)
		if _, ok := allowed[role]; !ok { continue }
		if _, duplicate := seen[role]; duplicate { continue }
		seen[role] = struct{}{}
		result = append(result, role)
	}
	return result
}

// RequireAnyRole protects editorial routes. Roles must come from verified,
// signed app_metadata claims and are refreshed with the user's access token.
func RequireAnyRole(roles ...string) func(http.Handler) http.Handler {
	required := make(map[string]struct{}, len(roles))
	for _, role := range roles { required[role] = struct{}{} }
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			identity, ok := IdentityFromContext(r.Context())
			if !ok {
				http.Error(w, `{"error":"authentication_required"}`, http.StatusUnauthorized)
				return
			}
			for _, role := range identity.Roles {
				if _, allowed := required[role]; allowed {
					next.ServeHTTP(w, r)
					return
				}
			}
			http.Error(w, `{"error":"editorial_permission_required"}`, http.StatusForbidden)
		})
	}
}
