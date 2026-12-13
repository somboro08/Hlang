package storage

import (
	"context"
	"encoding/binary"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func wavHeader(durationMS int) []byte {
	dataSize := uint32(32000 * durationMS / 1000)
	header := make([]byte, 44)
	copy(header[0:4], "RIFF")
	binary.LittleEndian.PutUint32(header[4:8], dataSize+36)
	copy(header[8:12], "WAVE")
	copy(header[12:16], "fmt ")
	binary.LittleEndian.PutUint32(header[16:20], 16)
	binary.LittleEndian.PutUint16(header[20:22], 1)
	binary.LittleEndian.PutUint16(header[22:24], 1)
	binary.LittleEndian.PutUint32(header[24:28], 16000)
	binary.LittleEndian.PutUint32(header[28:32], 32000)
	binary.LittleEndian.PutUint16(header[32:34], 2)
	binary.LittleEndian.PutUint16(header[34:36], 16)
	copy(header[36:40], "data")
	binary.LittleEndian.PutUint32(header[40:44], dataSize)
	return header
}

func TestValidWAVHeader(t *testing.T) {
	header := wavHeader(500)
	if !validWAVHeader(header, 16044) {
		t.Fatal("canonical 16 kHz mono PCM WAV should be accepted")
	}
	if validWAVHeader(header, 16045) {
		t.Fatal("mismatched file size should be rejected")
	}
	badChannels := append([]byte(nil), header...)
	binary.LittleEndian.PutUint16(badChannels[22:24], 2)
	if validWAVHeader(badChannels, 16044) {
		t.Fatal("stereo audio should be rejected")
	}
	if validWAVHeader(wavHeader(400), 12844) {
		t.Fatal("audio shorter than 500 ms should be rejected")
	}
	if validWAVHeader(wavHeader(120001), int64(32000*120001/1000)+44) {
		t.Fatal("audio longer than 120 seconds should be rejected")
	}
}

func TestCreateSignedDownloadUsesPrivateStorageEndpointAndExpiry(t *testing.T) {
	var gotPath, gotBody, gotAuthorization string
	server := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		gotPath = r.URL.Path
		gotAuthorization = r.Header.Get("Authorization")
		body := make([]byte, 256)
		n, _ := r.Body.Read(body)
		gotBody = string(body[:n])
		w.Header().Set("Content-Type", "application/json")
		_, _ = w.Write([]byte(`{"signedURL":"/storage/v1/object/sign/hlang-audio-private/user/file.wav?token=abc"}`))
	}))
	defer server.Close()

	client, err := NewSupabase(server.URL, "server-secret", "hlang-audio-private")
	if err != nil { t.Fatal(err) }
	client.client = server.Client()
	signedURL, err := client.CreateSignedDownload(context.Background(), "user/file.wav", 300)
	if err != nil { t.Fatal(err) }
	if gotPath != "/storage/v1/object/sign/hlang-audio-private/user/file.wav" {
		t.Fatalf("path = %q", gotPath)
	}
	if !strings.Contains(gotBody, `"expiresIn":300`) {
		t.Fatalf("request body = %q", gotBody)
	}
	if gotAuthorization != "Bearer server-secret" {
		t.Fatalf("authorization = %q", gotAuthorization)
	}
	if signedURL != server.URL+"/storage/v1/object/sign/hlang-audio-private/user/file.wav?token=abc" {
		t.Fatalf("signed URL = %q", signedURL)
	}
}

func TestCreateSignedDownloadRejectsUnsafeExpiry(t *testing.T) {
	client, err := NewSupabase("https://example.supabase.co", "server-secret", "hlang-audio-private")
	if err != nil { t.Fatal(err) }
	if _, err := client.CreateSignedDownload(context.Background(), "user/file.wav", 3600); err == nil {
		t.Fatal("expiry above ten minutes should be rejected")
	}
}

func TestDeleteAudioObjectUsesPrivateBucketAndIsIdempotent(t *testing.T) {
	var gotMethod, gotPath, gotAuthorization string
	server := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		gotMethod = r.Method
		gotPath = r.URL.Path
		gotAuthorization = r.Header.Get("Authorization")
		w.WriteHeader(http.StatusNoContent)
	}))
	defer server.Close()

	client, err := NewSupabase(server.URL, "server-secret", "hlang-audio-private")
	if err != nil {
		t.Fatal(err)
	}
	client.client = server.Client()
	if err := client.DeleteAudioObject(context.Background(), "account/upload.wav"); err != nil {
		t.Fatal(err)
	}
	if gotMethod != http.MethodDelete {
		t.Fatalf("method = %q, want DELETE", gotMethod)
	}
	if gotPath != "/storage/v1/object/hlang-audio-private/account/upload.wav" {
		t.Fatalf("path = %q", gotPath)
	}
	if gotAuthorization != "Bearer server-secret" {
		t.Fatalf("authorization = %q", gotAuthorization)
	}
}

func TestDeleteAudioObjectTreatsMissingObjectAsSuccess(t *testing.T) {
	server := httptest.NewTLSServer(http.NotFoundHandler())
	defer server.Close()
	client, err := NewSupabase(server.URL, "server-secret", "hlang-audio-private")
	if err != nil {
		t.Fatal(err)
	}
	client.client = server.Client()
	if err := client.DeleteAudioObject(context.Background(), "account/missing.wav"); err != nil {
		t.Fatalf("missing object should be idempotent: %v", err)
	}
}

func TestDownloadObjectUsesPrivateBucketAndEnforcesSizeLimit(t *testing.T) {
	var gotMethod, gotPath, gotAuthorization string
	server := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		gotMethod = r.Method
		gotPath = r.URL.Path
		gotAuthorization = r.Header.Get("Authorization")
		w.Header().Set("Content-Type", "audio/wav")
		_, _ = w.Write([]byte("private-audio"))
	}))
	defer server.Close()

	client, err := NewSupabase(server.URL, "server-secret", "hlang-audio-private")
	if err != nil { t.Fatal(err) }
	client.client = server.Client()
	data, mime, err := client.DownloadObject(context.Background(), "account/audio.wav", 32)
	if err != nil { t.Fatal(err) }
	if string(data) != "private-audio" || mime != "audio/wav" {
		t.Fatalf("download = %q, %q", data, mime)
	}
	if gotMethod != http.MethodGet || gotPath != "/storage/v1/object/hlang-audio-private/account/audio.wav" {
		t.Fatalf("request = %s %s", gotMethod, gotPath)
	}
	if gotAuthorization != "Bearer server-secret" {
		t.Fatalf("authorization = %q", gotAuthorization)
	}
	if _, _, err := client.DownloadObject(context.Background(), "account/audio.wav", 4); err == nil {
		t.Fatal("oversized object should be rejected")
	}
	if _, _, err := client.DownloadObject(context.Background(), "account/audio.wav", 20*1024*1024+1); err == nil {
		t.Fatal("unsafe per-object limit should be rejected")
	}
}
