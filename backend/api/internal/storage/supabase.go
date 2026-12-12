package storage

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
	"time"
)

type Supabase struct {
	baseURL string
	serviceKey string
	bucket string
	client *http.Client
}

func NewSupabase(projectURL, serviceKey, bucket string) (*Supabase, error) {
	if strings.TrimSpace(projectURL) == "" || strings.TrimSpace(serviceKey) == "" || strings.TrimSpace(bucket) == "" {
		return nil, fmt.Errorf("Supabase Storage configuration is incomplete")
	}
	parsed, err := url.Parse(strings.TrimRight(projectURL, "/"))
	if err != nil || parsed.Scheme != "https" || parsed.Host == "" {
		return nil, fmt.Errorf("Supabase Storage URL must be HTTPS")
	}
	return &Supabase{
		baseURL: strings.TrimRight(projectURL, "/"),
		serviceKey: serviceKey,
		bucket: bucket,
		client: &http.Client{Timeout: 15 * time.Second},
	}, nil
}

type signedUploadResponse struct {
	SignedURL string `json:"signedURL"`
	SignedUrl string `json:"signedUrl"`
	Token string `json:"token"`
}

func (s *Supabase) CreateSignedUpload(ctx context.Context, objectKey, contentType string) (string, error) {
	if contentType != "audio/wav" {
		return "", fmt.Errorf("unsupported audio content type")
	}
	path := "/storage/v1/object/upload/sign/" + url.PathEscape(s.bucket) + "/" + escapeObjectKey(objectKey)
	body, _ := json.Marshal(map[string]any{"upsert": false})
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, s.baseURL+path, bytes.NewReader(body))
	if err != nil { return "", err }
	req.Header.Set("Authorization", "Bearer "+s.serviceKey)
	req.Header.Set("apikey", s.serviceKey)
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("x-upsert", "false")
	resp, err := s.client.Do(req)
	if err != nil { return "", err }
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
		return "", fmt.Errorf("Supabase Storage could not create a signed upload URL (status %d)", resp.StatusCode)
	}
	var payload signedUploadResponse
	if err := json.NewDecoder(io.LimitReader(resp.Body, 16*1024)).Decode(&payload); err != nil { return "", fmt.Errorf("invalid Supabase signed-upload response: %w", err) }
	if payload.SignedURL == "" { payload.SignedURL = payload.SignedUrl }
	if payload.SignedURL == "" { return "", fmt.Errorf("Supabase returned an empty signed-upload URL") }
	if strings.HasPrefix(payload.SignedURL, "https://") { return payload.SignedURL, nil }
	if strings.HasPrefix(payload.SignedURL, "/storage/v1/") { return s.baseURL + payload.SignedURL, nil }
	if strings.HasPrefix(payload.SignedURL, "/") { return s.baseURL + "/storage/v1" + payload.SignedURL, nil }
	return s.baseURL + "/storage/v1/" + strings.TrimLeft(payload.SignedURL, "/"), nil
}

func (s *Supabase) ObjectExists(ctx context.Context, objectKey string) (bool, error) {
	path := "/storage/v1/object/" + url.PathEscape(s.bucket) + "/" + escapeObjectKey(objectKey)
	req, err := http.NewRequestWithContext(ctx, http.MethodHead, s.baseURL+path, nil)
	if err != nil { return false, err }
	req.Header.Set("Authorization", "Bearer "+s.serviceKey)
	req.Header.Set("apikey", s.serviceKey)
	resp, err := s.client.Do(req)
	if err != nil { return false, err }
	defer resp.Body.Close()
	if resp.StatusCode == http.StatusNotFound { return false, nil }
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return false, fmt.Errorf("Supabase Storage object lookup failed (status %d)", resp.StatusCode)
	}
	return true, nil
}

func (s *Supabase) VerifyObject(ctx context.Context, objectKey string, expectedSize int64, expectedChecksum string) (bool, error) {
	path := "/storage/v1/object/" + url.PathEscape(s.bucket) + "/" + escapeObjectKey(objectKey)
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, s.baseURL+path, nil)
	if err != nil { return false, err }
	req.Header.Set("Authorization", "Bearer "+s.serviceKey)
	req.Header.Set("apikey", s.serviceKey)
	resp, err := s.client.Do(req)
	if err != nil { return false, err }
	defer resp.Body.Close()
	if resp.StatusCode == http.StatusNotFound { return false, nil }
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
		return false, fmt.Errorf("Supabase Storage object verification failed (status %d)", resp.StatusCode)
	}
	if contentType := strings.ToLower(strings.TrimSpace(strings.Split(resp.Header.Get("Content-Type"), ";")[0])); contentType != "" && contentType != "audio/wav" && contentType != "application/octet-stream" {
		return false, nil
	}
	hasher := sha256.New()
	size, err := io.Copy(hasher, io.LimitReader(resp.Body, expectedSize+1))
	if err != nil { return false, err }
	if size != expectedSize { return false, nil }
	return hex.EncodeToString(hasher.Sum(nil)) == expectedChecksum, nil
}

func escapeObjectKey(key string) string {
	parts := strings.Split(key, "/")
	for i := range parts { parts[i] = url.PathEscape(parts[i]) }
	return strings.Join(parts, "/")
}
