package auth

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

type stubVerifier struct { identity *Identity; err error }
func (s stubVerifier) Verify(context.Context, string) (*Identity, error) { return s.identity, s.err }

func TestRequireIdentityRejectsMissingAndMalformedBearer(t *testing.T) {
	next := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { t.Fatal("protected handler must not run") })
	handler := RequireIdentity(stubVerifier{}, next)
	for _, header := range []string{"", "Basic abc", "Bearer ", "Bearer a b"} {
		req := httptest.NewRequest(http.MethodGet, "/v1/me", nil)
		if header != "" { req.Header.Set("Authorization", header) }
		rec := httptest.NewRecorder()
		handler.ServeHTTP(rec, req)
		if rec.Code != http.StatusUnauthorized { t.Errorf("header %q: status=%d", header, rec.Code) }
	}
}

func TestRequireIdentityInjectsVerifiedIdentity(t *testing.T) {
	want := &Identity{Issuer:"https://issuer.example", Subject:"stable-subject"}
	handler := RequireIdentity(stubVerifier{identity:want}, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		got, ok := IdentityFromContext(r.Context())
		if !ok || got.Issuer != want.Issuer || got.Subject != want.Subject { t.Fatal("verified identity missing from context") }
		w.WriteHeader(http.StatusNoContent)
	}))
	req := httptest.NewRequest(http.MethodGet, "/v1/me", nil)
	req.Header.Set("Authorization", "Bearer valid-token")
	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, req)
	if rec.Code != http.StatusNoContent { t.Fatalf("status=%d", rec.Code) }
}

func TestRequireIdentityRejectsVerifierFailure(t *testing.T) {
	handler := RequireIdentity(stubVerifier{err: context.Canceled}, http.HandlerFunc(func(http.ResponseWriter, *http.Request) {
		t.Fatal("protected handler must not run")
	}))
	req := httptest.NewRequest(http.MethodGet, "/v1/me", nil)
	req.Header.Set("Authorization", "Bearer invalid")
	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, req)
	if rec.Code != http.StatusUnauthorized { t.Fatalf("status=%d", rec.Code) }
}


func TestTrustedRolesAllowOnlyKnownSignedRoles(t *testing.T) {
	got := trustedRoles("language_admin", []string{"language_author", "language_author", "superuser", "language_reviewer"})
	want := []string{"language_admin", "language_author", "language_reviewer"}
	if len(got) != len(want) { t.Fatalf("roles = %#v, want %#v", got, want) }
	for i := range want { if got[i] != want[i] { t.Fatalf("roles = %#v, want %#v", got, want) } }
}

func TestRequireAnyRole(t *testing.T) {
	called := false
	next := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { called = true; w.WriteHeader(http.StatusNoContent) })
	handler := RequireIdentity(stubVerifier{identity:&Identity{Issuer:"https://issuer.example", Subject:"subject", Roles:[]string{"language_author"}}}, RequireAnyRole("language_author", "language_admin")(next))
	req := httptest.NewRequest(http.MethodPost, "/v1/editorial", nil)
	req.Header.Set("Authorization", "Bearer valid")
	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, req)
	if rec.Code != http.StatusNoContent || !called { t.Fatalf("authorized role: status=%d called=%v", rec.Code, called) }

	called = false
	handler = RequireIdentity(stubVerifier{identity:&Identity{Issuer:"https://issuer.example", Subject:"subject"}}, RequireAnyRole("language_author")(next))
	req = httptest.NewRequest(http.MethodPost, "/v1/editorial", nil)
	req.Header.Set("Authorization", "Bearer valid")
	rec = httptest.NewRecorder()
	handler.ServeHTTP(rec, req)
	if rec.Code != http.StatusForbidden || called { t.Fatalf("missing role: status=%d called=%v", rec.Code, called) }
}

func TestHasRecentAuthenticationUsesAuthTimeAndRejectsOldOrFutureClaims(t *testing.T) {
	now := time.Date(2026, 12, 13, 0, 0, 0, 0, time.UTC)
	if !HasRecentAuthentication(now.Add(-2*time.Minute).Unix(), now, 5*time.Minute) {
		t.Fatal("recent authentication should be accepted")
	}
	if HasRecentAuthentication(now.Add(-6*time.Minute).Unix(), now, 5*time.Minute) {
		t.Fatal("old authentication must be rejected")
	}
	if HasRecentAuthentication(now.Add(time.Minute).Unix(), now, 5*time.Minute) {
		t.Fatal("future auth_time must be rejected")
	}
	if HasRecentAuthentication(0, now, 5*time.Minute) {
		t.Fatal("missing auth_time must be rejected")
	}
}
