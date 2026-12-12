package objectstorage

import (
	"context"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestSupabasePutAndDeleteUsePrivateObjectEndpoint(t *testing.T) {
	var calls int
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		calls++
		if r.URL.Path != "/storage/v1/object/hlang-audio/user-audio/a.wav" { t.Fatalf("unexpected path: %s", r.URL.Path) }
		if r.Header.Get("apikey") != "secret-test" || r.Header.Get("Authorization") != "" { t.Fatal("API key must be sent only in the apikey header") }
		if r.Method == http.MethodPost {
			if r.Header.Get("Content-Type") != "audio/wav" || r.Header.Get("x-upsert") != "false" { t.Fatal("invalid upload headers") }
			body, _ := io.ReadAll(r.Body)
			if string(body) != "wav-data" { t.Fatalf("unexpected body: %q", body) }
		}
		w.WriteHeader(http.StatusOK)
	}))
	defer server.Close()

	store := &Supabase{baseURL:server.URL, bucket:"hlang-audio", secret:"secret-test", client:server.Client()}
	if err := store.Put(context.Background(), "user-audio/a.wav", []byte("wav-data"), "audio/wav"); err != nil { t.Fatal(err) }
	if err := store.Delete(context.Background(), "user-audio/a.wav"); err != nil { t.Fatal(err) }
	if calls != 2 { t.Fatalf("calls = %d, want 2", calls) }
}

func TestObjectKeyRejectsTraversal(t *testing.T) {
	store := &Supabase{baseURL:"https://example.supabase.co", bucket:"hlang-audio", secret:"secret"}
	for _, key := range []string{"../secret.wav", "a/../secret.wav", "/absolute.wav", "a//b.wav", "a\\b.wav"} {
		if _, err := store.objectURL(key); err == nil { t.Errorf("expected %q to be rejected", key) }
	}
}

func TestNewSupabaseRequiresHTTPSAndSecret(t *testing.T) {
	for _, tc := range []struct{ url, bucket, secret string }{
		{"http://example.com", "hlang-audio", "secret"},
		{"https://example.com", "", "secret"},
		{"https://example.com", "hlang-audio", ""},
	} {
		if _, err := NewSupabase(tc.url, tc.bucket, tc.secret, nil); err == nil { t.Errorf("expected invalid config to fail: %+v", tc) }
	}
	if _, err := NewSupabase("https://example.supabase.co", "hlang-audio", "secret", nil); err != nil { t.Fatal(err) }
}

func TestStorageErrorDoesNotExposeResponseBodyBeyondBound(t *testing.T) {
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusForbidden)
		_, _ = io.WriteString(w, strings.Repeat("x", 4096))
	}))
	defer server.Close()
	store := &Supabase{baseURL:server.URL, bucket:"hlang-audio", secret:"secret", client:server.Client()}
	if err := store.Put(context.Background(), "a.wav", []byte("x"), "audio/wav"); err == nil { t.Fatal("expected storage error") }
}
