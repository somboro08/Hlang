package objectstorage

import (
 "context"
 "io"
 "net/http"
 "net/http/httptest"
 "testing"
)

func TestSupabaseSignedURLUsesBoundedExpiryAndPrivatePath(t *testing.T) {
 server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
  if r.Method != http.MethodPost { t.Fatalf("method = %s, want POST", r.Method) }
  if r.URL.Path != "/storage/v1/object/sign/hlang-audio/user-audio/a.wav" { t.Fatalf("unexpected path: %s", r.URL.Path) }
  if r.Header.Get("apikey") != "secret-test" || r.Header.Get("Authorization") != "" { t.Fatal("API key must be sent only in the apikey header") }
  body, _ := io.ReadAll(r.Body)
  if string(body) != "{\"expiresIn\":300}" { t.Fatalf("unexpected body: %s", body) }
  w.Header().Set("Content-Type", "application/json")
  _, _ = io.WriteString(w, "{\"signedURL\":\"/object/sign/hlang-audio/user-audio/a.wav?token=short-lived\"}")
 }))
 defer server.Close()
 store := &Supabase{baseURL:server.URL, bucket:"hlang-audio", secret:"secret-test", client:server.Client()}
 got, err := store.SignedURL(context.Background(), "user-audio/a.wav", 300)
 if err != nil { t.Fatal(err) }
 want := server.URL + "/storage/v1/object/sign/hlang-audio/user-audio/a.wav?token=short-lived"
 if got != want { t.Fatalf("signed URL = %q, want %q", got, want) }
 if _, err := store.SignedURL(context.Background(), "user-audio/a.wav", 3600); err == nil { t.Fatal("expiry beyond 15 minutes should fail") }
}
