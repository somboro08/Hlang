package storage

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestValidImageBytesChecksMagicBytes(t *testing.T) {
	if !validImageBytes([]byte{0xff, 0xd8, 0xff, 0x00}, "image/jpeg") {
		t.Fatal("valid JPEG signature rejected")
	}
	if !validImageBytes([]byte{137, 80, 78, 71, 13, 10, 26, 10}, "image/png") {
		t.Fatal("valid PNG signature rejected")
	}
	if !validImageBytes([]byte("RIFFxxxxWEBP"), "image/webp") {
		t.Fatal("valid WebP signature rejected")
	}
	if validImageBytes([]byte("not an image"), "image/png") {
		t.Fatal("invalid image signature accepted")
	}
}

func TestVerifyImageObjectChecksSizeMimeAndChecksum(t *testing.T) {
	data := []byte{137, 80, 78, 71, 13, 10, 26, 10, 1, 2, 3, 4}
	sum := sha256.Sum256(data)
	checksum := hex.EncodeToString(sum[:])
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet {
			t.Fatalf("method = %s, want GET", r.Method)
		}
		if r.URL.Path != "/storage/v1/object/hlang-images/user/image.png" {
			t.Fatalf("unexpected storage path: %s", r.URL.Path)
		}
		w.Header().Set("Content-Type", "image/png")
		_, _ = w.Write(data)
	}))
	defer server.Close()

	client := &Supabase{
		baseURL: server.URL,
		serviceKey: "test-service-key",
		bucket: "hlang-images",
		client: server.Client(),
	}
	ok, err := client.VerifyImageObject(context.Background(), "user/image.png", "image/png", int64(len(data)), checksum)
	if err != nil || !ok {
		t.Fatalf("valid image verification = %v, %v", ok, err)
	}
	ok, err = client.VerifyImageObject(context.Background(), "user/image.png", "image/jpeg", int64(len(data)), checksum)
	if err != nil || ok {
		t.Fatalf("mismatched MIME verification = %v, %v; want false, nil", ok, err)
	}
	ok, err = client.VerifyImageObject(context.Background(), "user/image.png", "image/png", int64(len(data)+1), checksum)
	if err != nil || ok {
		t.Fatalf("mismatched size verification = %v, %v; want false, nil", ok, err)
	}
}

func TestCreateSignedImageUploadUsesPrivateBucketAndReturnsURL(t *testing.T) {
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			t.Fatalf("method = %s, want POST", r.Method)
		}
		if r.URL.Path != "/storage/v1/object/upload/sign/hlang-images/user/id.png" {
			t.Fatalf("unexpected signed upload path: %s", r.URL.Path)
		}
		if r.Header.Get("Authorization") != "Bearer service-key" {
			t.Fatal("service authorization header missing")
		}
		w.Header().Set("Content-Type", "application/json")
		_, _ = fmt.Fprint(w, `{"signedURL":"/storage/v1/upload/sign/token"}`)
	}))
	defer server.Close()

	client := &Supabase{
		baseURL: server.URL,
		serviceKey: "service-key",
		bucket: "hlang-images",
		client: server.Client(),
	}
	url, err := client.CreateSignedImageUpload(context.Background(), "user/id.png", "image/png")
	if err != nil {
		t.Fatal(err)
	}
	if url != server.URL+"/storage/v1/upload/sign/token" {
		t.Fatalf("signed URL = %q", url)
	}
	if _, err := client.CreateSignedImageUpload(context.Background(), "user/id.svg", "image/svg+xml"); err == nil {
		t.Fatal("unsupported SVG upload type was accepted")
	}
}
