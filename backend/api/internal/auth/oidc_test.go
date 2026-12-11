package auth

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"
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
