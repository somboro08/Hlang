package privacy

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

const testAuthUserID = "715ed5db-f090-4b8c-a067-640ecee36aa0"

func TestAuthAdminDeleteUserPermanentlyDeletesAndUsesServerKey(t *testing.T) {
	var gotMethod, gotPath, gotKey string
	var gotBody map[string]bool
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		gotMethod = r.Method
		gotPath = r.URL.Path
		gotKey = r.Header.Get("Authorization")
		if err := json.NewDecoder(r.Body).Decode(&gotBody); err != nil {
			t.Errorf("decode request body: %v", err)
		}
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte(`{}`))
	}))
	defer server.Close()

	client, err := newAuthAdmin(strings.Replace(server.URL, "http://", "https://", 1), "server-secret", server.Client())
	if err != nil {
		t.Fatal(err)
	}
	// The client validates HTTPS at construction; the test server's TLS client
	// is used to exercise the same request shape without an external service.
	client.baseURL = server.URL
	if err := client.DeleteUser(context.Background(), testAuthUserID); err != nil {
		t.Fatal(err)
	}
	if gotMethod != http.MethodDelete || gotPath != "/auth/v1/admin/users/"+testAuthUserID {
		t.Fatalf("request = %s %s", gotMethod, gotPath)
	}
	if gotKey != "Bearer server-secret" {
		t.Fatalf("authorization header = %q", gotKey)
	}
	if gotBody["should_soft_delete"] {
		t.Fatal("account deletion must be permanent, not a soft delete")
	}
}

func TestAuthAdminDeleteUserTreatsMissingUserAsIdempotent(t *testing.T) {
	server := httptest.NewServer(http.NotFoundHandler())
	defer server.Close()
	client, err := newAuthAdmin("https://project.supabase.co", "server-secret", server.Client())
	if err != nil {
		t.Fatal(err)
	}
	client.baseURL = server.URL
	if err := client.DeleteUser(context.Background(), testAuthUserID); err != nil {
		t.Fatalf("404 should be idempotent: %v", err)
	}
}

func TestAuthAdminDeleteUserRejectsInvalidUUID(t *testing.T) {
	client, err := newAuthAdmin("https://project.supabase.co", "server-secret", nil)
	if err != nil {
		t.Fatal(err)
	}
	if err := client.DeleteUser(context.Background(), "not-a-uuid"); err == nil {
		t.Fatal("invalid user id should be rejected before making a request")
	}
}
