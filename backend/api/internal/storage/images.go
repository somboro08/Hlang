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
	"strings"
)

func (s *Supabase) CreateSignedImageUpload(ctx context.Context, objectKey, contentType string) (string, error) {
	if contentType != "image/jpeg" && contentType != "image/png" && contentType != "image/webp" {
		return "", fmt.Errorf("unsupported image content type")
	}
	path := "/storage/v1/object/upload/sign/" + escapeBucket(s.bucket) + "/" + escapeObjectKey(objectKey)
	body := []byte(`{"upsert":false}`)
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, s.baseURL+path, bytes.NewReader(body))
	if err != nil {
		return "", err
	}
	s.setStorageHeaders(req)
	resp, err := s.client.Do(req)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
		return "", fmt.Errorf("Supabase Storage could not create a signed image upload URL (status %d)", resp.StatusCode)
	}
	var payload signedUploadResponse
	if err := decodeSignedURL(resp.Body, &payload); err != nil {
		return "", err
	}
	return s.resolveSignedURL(payload)
}

func (s *Supabase) CreateSignedImageDownload(ctx context.Context, objectKey string, expiresInSeconds int) (string, error) {
	if expiresInSeconds < 60 || expiresInSeconds > 600 {
		return "", fmt.Errorf("signed image download expiry must be between 60 and 600 seconds")
	}
	path := "/storage/v1/object/sign/" + escapeBucket(s.bucket) + "/" + escapeObjectKey(objectKey)
	body := []byte(fmt.Sprintf(`{"expiresIn":%d}`, expiresInSeconds))
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, s.baseURL+path, bytes.NewReader(body))
	if err != nil {
		return "", err
	}
	s.setStorageHeaders(req)
	resp, err := s.client.Do(req)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
		return "", fmt.Errorf("Supabase Storage could not create a signed image download URL (status %d)", resp.StatusCode)
	}
	var payload signedUploadResponse
	if err := decodeSignedURL(resp.Body, &payload); err != nil {
		return "", err
	}
	return s.resolveSignedURL(payload)
}

func (s *Supabase) VerifyImageObject(ctx context.Context, objectKey, expectedMime string, expectedSize int64, expectedChecksum string) (bool, error) {
	if expectedSize < 1 || expectedSize > 10*1024*1024 ||
		(expectedMime != "image/jpeg" && expectedMime != "image/png" && expectedMime != "image/webp") ||
		len(expectedChecksum) != 64 {
		return false, nil
	}
	path := "/storage/v1/object/" + escapeBucket(s.bucket) + "/" + escapeObjectKey(objectKey)
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, s.baseURL+path, nil)
	if err != nil {
		return false, err
	}
	s.setStorageHeaders(req)
	resp, err := s.client.Do(req)
	if err != nil {
		return false, err
	}
	defer resp.Body.Close()
	if resp.StatusCode == http.StatusNotFound {
		return false, nil
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
		return false, fmt.Errorf("Supabase Storage image verification failed (status %d)", resp.StatusCode)
	}
	responseMime := strings.ToLower(strings.TrimSpace(strings.Split(resp.Header.Get("Content-Type"), ";")[0]))
	if responseMime != "" && responseMime != expectedMime && responseMime != "application/octet-stream" {
		return false, nil
	}
	data, err := io.ReadAll(io.LimitReader(resp.Body, expectedSize+1))
	if err != nil {
		return false, err
	}
	if int64(len(data)) != expectedSize || !validImageBytes(data, expectedMime) {
		return false, nil
	}
	sum := sha256.Sum256(data)
	return hex.EncodeToString(sum[:]) == strings.ToLower(expectedChecksum), nil
}

func (s *Supabase) DeleteImageObject(ctx context.Context, objectKey string) error {
	path := "/storage/v1/object/" + escapeBucket(s.bucket) + "/" + escapeObjectKey(objectKey)
	req, err := http.NewRequestWithContext(ctx, http.MethodDelete, s.baseURL+path, nil)
	if err != nil {
		return err
	}
	s.setStorageHeaders(req)
	resp, err := s.client.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode == http.StatusNotFound {
		return nil
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
		return fmt.Errorf("Supabase Storage image deletion failed (status %d)", resp.StatusCode)
	}
	return nil
}

func (s *Supabase) setStorageHeaders(req *http.Request) {
	req.Header.Set("Authorization", "Bearer "+s.serviceKey)
	req.Header.Set("apikey", s.serviceKey)
	req.Header.Set("Content-Type", "application/json")
}

func escapeBucket(bucket string) string {
	return strings.ReplaceAll(bucket, "/", "")
}

func decodeSignedURL(reader io.Reader, payload *signedUploadResponse) error {
	if err := json.NewDecoder(io.LimitReader(reader, 16*1024)).Decode(payload); err != nil {
		return fmt.Errorf("invalid Supabase signed URL response: %w", err)
	}
	if payload.SignedURL == "" {
		payload.SignedURL = payload.SignedUrl
	}
	if payload.SignedURL == "" {
		return fmt.Errorf("Supabase returned an empty signed URL")
	}
	return nil
}

func (s *Supabase) resolveSignedURL(payload signedUploadResponse) (string, error) {
	switch {
	case strings.HasPrefix(payload.SignedURL, "https://"):
		return payload.SignedURL, nil
	case strings.HasPrefix(payload.SignedURL, "/storage/v1/"):
		return s.baseURL + payload.SignedURL, nil
	case strings.HasPrefix(payload.SignedURL, "/"):
		return s.baseURL + "/storage/v1" + payload.SignedURL, nil
	default:
		return s.baseURL + "/storage/v1/" + strings.TrimLeft(payload.SignedURL, "/"), nil
	}
}

func validImageBytes(data []byte, mime string) bool {
	switch mime {
	case "image/jpeg":
		return len(data) >= 3 && data[0] == 0xff && data[1] == 0xd8 && data[2] == 0xff
	case "image/png":
		return len(data) >= 8 && string(data[:8]) == string([]byte{137, 80, 78, 71, 13, 10, 26, 10})
	case "image/webp":
		return len(data) >= 12 && string(data[:4]) == "RIFF" && string(data[8:12]) == "WEBP"
	default:
		return false
	}
}
