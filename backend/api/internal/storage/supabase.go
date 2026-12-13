package storage

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/binary"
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

// SignedResumableUpload contains only the short-lived capability needed by a
// TUS client. The service-role key is never returned to the caller.
type SignedResumableUpload struct {
	UploadURL string
	Endpoint string
	Token string
	Bucket string
	ObjectName string
}

// CreateSignedResumableUpload prepares a Supabase TUS upload. Supabase's
// signed-upload token is passed to the TUS endpoint as x-signature; the
// actual file bytes are sent directly by the mobile client in resumable chunks.
func (s *Supabase) CreateSignedResumableUpload(ctx context.Context, objectKey, contentType string) (SignedResumableUpload, error) {
	if contentType != "audio/wav" {
		return SignedResumableUpload{}, fmt.Errorf("unsupported audio content type")
	}
	path := "/storage/v1/object/upload/sign/" + url.PathEscape(s.bucket) + "/" + escapeObjectKey(objectKey)
	body, _ := json.Marshal(map[string]any{"upsert": false})
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, s.baseURL+path, bytes.NewReader(body))
	if err != nil { return SignedResumableUpload{}, err }
	req.Header.Set("Authorization", "Bearer "+s.serviceKey)
	req.Header.Set("apikey", s.serviceKey)
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("x-upsert", "false")
	resp, err := s.client.Do(req)
	if err != nil { return SignedResumableUpload{}, err }
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
		return SignedResumableUpload{}, fmt.Errorf("Supabase Storage could not create a signed resumable upload (status %d)", resp.StatusCode)
	}
	var payload signedUploadResponse
	if err := json.NewDecoder(io.LimitReader(resp.Body, 16*1024)).Decode(&payload); err != nil {
		return SignedResumableUpload{}, fmt.Errorf("invalid Supabase signed-upload response: %w", err)
	}
	if payload.Token == "" {
		return SignedResumableUpload{}, fmt.Errorf("Supabase returned no signed-upload token for TUS")
	}
	signedURL := payload.SignedURL
	if signedURL == "" { signedURL = payload.SignedUrl }
	if signedURL == "" { return SignedResumableUpload{}, fmt.Errorf("Supabase returned no signed upload URL") }
	if strings.HasPrefix(signedURL, "/storage/v1/") { signedURL = s.baseURL + signedURL
	} else if strings.HasPrefix(signedURL, "/") { signedURL = s.baseURL + "/storage/v1" + signedURL
	} else if !strings.HasPrefix(signedURL, "https://") { signedURL = s.baseURL + "/storage/v1/" + strings.TrimLeft(signedURL, "/") }
	projectURL, err := url.Parse(s.baseURL)
	if err != nil { return SignedResumableUpload{}, err }
	parts := strings.Split(projectURL.Hostname(), ".")
	if len(parts) < 3 || parts[1] != "supabase" || parts[2] != "co" {
		return SignedResumableUpload{}, fmt.Errorf("unsupported Supabase project hostname for resumable upload")
	}
	projectURL.Host = parts[0] + ".storage." + strings.Join(parts[1:], ".")
	projectURL.Path = "/storage/v1/upload/resumable"
	projectURL.RawQuery = ""
	projectURL.Fragment = ""
	return SignedResumableUpload{
		UploadURL: signedURL,
		Endpoint: projectURL.String(),
		Token: payload.Token,
		Bucket: s.bucket,
		ObjectName: objectKey,
	}, nil
}

// CreateSignedDownload returns a short-lived URL for a private object.
// The URL is only issued after the API has authorized the reviewer and checked
// the speaker's current community-playback consent.
func (s *Supabase) CreateSignedDownload(ctx context.Context, objectKey string, expiresInSeconds int) (string, error) {
	if expiresInSeconds < 60 || expiresInSeconds > 600 {
		return "", fmt.Errorf("signed download expiry must be between 60 and 600 seconds")
	}
	path := "/storage/v1/object/sign/" + url.PathEscape(s.bucket) + "/" + escapeObjectKey(objectKey)
	body, _ := json.Marshal(map[string]any{"expiresIn": expiresInSeconds})
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, s.baseURL+path, bytes.NewReader(body))
	if err != nil { return "", err }
	req.Header.Set("Authorization", "Bearer "+s.serviceKey)
	req.Header.Set("apikey", s.serviceKey)
	req.Header.Set("Content-Type", "application/json")
	resp, err := s.client.Do(req)
	if err != nil { return "", err }
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
		return "", fmt.Errorf("Supabase Storage could not create a signed download URL (status %d)", resp.StatusCode)
	}
	var payload signedUploadResponse
	if err := json.NewDecoder(io.LimitReader(resp.Body, 16*1024)).Decode(&payload); err != nil {
		return "", fmt.Errorf("invalid Supabase signed-download response: %w", err)
	}
	if payload.SignedURL == "" { payload.SignedURL = payload.SignedUrl }
	if payload.SignedURL == "" { return "", fmt.Errorf("Supabase returned an empty signed-download URL") }
	if strings.HasPrefix(payload.SignedURL, "https://") { return payload.SignedURL, nil }
	if strings.HasPrefix(payload.SignedURL, "/storage/v1/") { return s.baseURL + payload.SignedURL, nil }
	if strings.HasPrefix(payload.SignedURL, "/") { return s.baseURL + "/storage/v1" + payload.SignedURL, nil }
	return s.baseURL + "/storage/v1/" + strings.TrimLeft(payload.SignedURL, "/"), nil
}

// DownloadObject reads a private object for an authenticated personal-data archive.
// The caller supplies a strict per-object limit; oversized objects are rejected.
func (s *Supabase) DownloadObject(ctx context.Context, objectKey string, maxBytes int64) ([]byte, string, error) {
	if maxBytes < 1 || maxBytes > 20*1024*1024 {
		return nil, "", fmt.Errorf("invalid object download limit")
	}
	path := "/storage/v1/object/" + url.PathEscape(s.bucket) + "/" + escapeObjectKey(objectKey)
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, s.baseURL+path, nil)
	if err != nil { return nil, "", err }
	req.Header.Set("Authorization", "Bearer "+s.serviceKey)
	req.Header.Set("apikey", s.serviceKey)
	resp, err := s.client.Do(req)
	if err != nil { return nil, "", err }
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
		return nil, "", fmt.Errorf("Supabase Storage object download failed (status %d)", resp.StatusCode)
	}
	data, err := io.ReadAll(io.LimitReader(resp.Body, maxBytes+1))
	if err != nil { return nil, "", err }
	if int64(len(data)) > maxBytes {
		return nil, "", fmt.Errorf("stored object exceeds personal export size limit")
	}
	return data, resp.Header.Get("Content-Type"), nil
}

// DeleteAudioObject removes a private audio object. Missing objects are treated
// as success so interrupted account-erasure jobs can be retried safely.
func (s *Supabase) DeleteAudioObject(ctx context.Context, objectKey string) error {
	path := "/storage/v1/object/" + url.PathEscape(s.bucket) + "/" + escapeObjectKey(objectKey)
	req, err := http.NewRequestWithContext(ctx, http.MethodDelete, s.baseURL+path, nil)
	if err != nil {
		return err
	}
	req.Header.Set("Authorization", "Bearer "+s.serviceKey)
	req.Header.Set("apikey", s.serviceKey)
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
		return fmt.Errorf("Supabase Storage audio deletion failed (status %d)", resp.StatusCode)
	}
	return nil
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
	if expectedSize < 44 || expectedSize > 12*1024*1024 {
		return false, nil
	}
	header := make([]byte, 44)
	if _, err := io.ReadFull(resp.Body, header); err != nil {
		return false, nil
	}
	hasher := sha256.New()
	_, _ = hasher.Write(header)
	remaining, err := io.Copy(hasher, io.LimitReader(resp.Body, expectedSize-44+1))
	if err != nil { return false, err }
	if remaining+44 != expectedSize || !validWAVHeader(header, expectedSize) {
		return false, nil
	}
	return hex.EncodeToString(hasher.Sum(nil)) == expectedChecksum, nil
}

func validWAVHeader(header []byte, fileSize int64) bool {
	if len(header) != 44 || fileSize < 44 ||
		string(header[0:4]) != "RIFF" ||
		string(header[8:12]) != "WAVE" ||
		string(header[12:16]) != "fmt " ||
		string(header[36:40]) != "data" {
		return false
	}
	formatSize := binary.LittleEndian.Uint32(header[16:20])
	audioFormat := binary.LittleEndian.Uint16(header[20:22])
	channels := binary.LittleEndian.Uint16(header[22:24])
	sampleRate := binary.LittleEndian.Uint32(header[24:28])
	byteRate := binary.LittleEndian.Uint32(header[28:32])
	blockAlign := binary.LittleEndian.Uint16(header[32:34])
	bitsPerSample := binary.LittleEndian.Uint16(header[34:36])
	dataSize := binary.LittleEndian.Uint32(header[40:44])
	if int64(binary.LittleEndian.Uint32(header[4:8])) != fileSize-8 ||
		formatSize != 16 || audioFormat != 1 || channels != 1 ||
		sampleRate != 16000 || byteRate != 32000 ||
		blockAlign != 2 || bitsPerSample != 16 ||
		int64(dataSize) != fileSize-44 || dataSize == 0 || dataSize%2 != 0 {
		return false
	}
	durationMS := int64(dataSize) * 1000 / int64(byteRate)
	return durationMS >= 500 && durationMS <= 120000
}

func escapeObjectKey(key string) string {
	parts := strings.Split(key, "/")
	for i := range parts { parts[i] = url.PathEscape(parts[i]) }
	return strings.Join(parts, "/")
}
