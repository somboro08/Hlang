package objectstorage

import (
	"bytes"
	"context"
	"fmt"
	"encoding/json"
	"io"
	"net/http"
	"net/url"
	"strings"
	"time"
)

type Store interface {
	Put(ctx context.Context, key string, body []byte, contentType string) error
	Delete(ctx context.Context, key string) error
	SignedURL(ctx context.Context, key string, expiresInSeconds int) (string, error)
}

type Supabase struct {
	baseURL string
	bucket string
	secret string
	client *http.Client
}

func NewSupabase(baseURL, bucket, secret string, client *http.Client) (*Supabase, error) {
	baseURL = strings.TrimRight(strings.TrimSpace(baseURL), "/")
	bucket = strings.TrimSpace(bucket)
	secret = strings.TrimSpace(secret)
	parsed, err := url.Parse(baseURL)
	if err != nil || parsed.Scheme != "https" || parsed.Host == "" || parsed.User != nil || parsed.RawQuery != "" || parsed.Fragment != "" {
		return nil, fmt.Errorf("SUPABASE_URL must be a valid HTTPS URL")
	}
	if bucket == "" || strings.ContainsAny(bucket, "/\\") || secret == "" {
		return nil, fmt.Errorf("Supabase storage bucket and secret key are required")
	}
	if client == nil {
		client = &http.Client{
			Timeout: 3 * time.Minute,
			CheckRedirect: func(_ *http.Request, _ []*http.Request) error {
				// Never forward the server-only API key to a redirect target.
				return http.ErrUseLastResponse
			},
		}
	}
	return &Supabase{baseURL:baseURL, bucket:bucket, secret:secret, client:client}, nil
}

func (s *Supabase) objectURL(key string) (string, error) {
	key = strings.TrimSpace(key)
	if key == "" || strings.HasPrefix(key, "/") || strings.Contains(key, "\\") {
		return "", fmt.Errorf("invalid object key")
	}
	parts := strings.Split(key, "/")
	for _, part := range parts {
		if part == "" || part == "." || part == ".." {
			return "", fmt.Errorf("invalid object key")
		}
	}
	for i := range parts { parts[i] = url.PathEscape(parts[i]) }
	return s.baseURL + "/storage/v1/object/" + url.PathEscape(s.bucket) + "/" + strings.Join(parts, "/"), nil
}

func (s *Supabase) request(ctx context.Context, method, key, contentType string, body io.Reader) error {
	endpoint, err := s.objectURL(key)
	if err != nil { return err }
	req, err := http.NewRequestWithContext(ctx, method, endpoint, body)
	if err != nil { return err }
	req.Header.Set("apikey", s.secret)
	if contentType != "" { req.Header.Set("Content-Type", contentType) }
	if method == http.MethodPost { req.Header.Set("x-upsert", "false") }
	resp, err := s.client.Do(req)
	if err != nil { return fmt.Errorf("Supabase Storage request failed: %w", err) }
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		message, _ := io.ReadAll(io.LimitReader(resp.Body, 2048))
		return fmt.Errorf("Supabase Storage returned HTTP %d: %s", resp.StatusCode, strings.TrimSpace(string(message)))
	}
	_, _ = io.Copy(io.Discard, resp.Body)
	return nil
}

func (s *Supabase) Put(ctx context.Context, key string, body []byte, contentType string) error {
	if len(body) == 0 { return fmt.Errorf("empty object") }
	return s.request(ctx, http.MethodPost, key, contentType, bytes.NewReader(body))
}

func (s *Supabase) Delete(ctx context.Context, key string) error {
	return s.request(ctx, http.MethodDelete, key, "", nil)
}

func (s *Supabase) SignedURL(ctx context.Context, key string, expiresInSeconds int) (string, error) {
	if expiresInSeconds < 60 || expiresInSeconds > 900 {
		return "", fmt.Errorf("signed URL expiry must be between 60 and 900 seconds")
	}
	objectURL, err := s.objectURL(key)
	if err != nil { return "", err }
	endpoint := strings.Replace(objectURL, "/storage/v1/object/", "/storage/v1/object/sign/", 1)
	payload := strings.NewReader(fmt.Sprintf(`{"expiresIn":%d}`, expiresInSeconds))
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, endpoint, payload)
	if err != nil { return "", err }
	req.Header.Set("apikey", s.secret)
	req.Header.Set("Content-Type", "application/json")
	resp, err := s.client.Do(req)
	if err != nil { return "", fmt.Errorf("Supabase Storage signed URL request failed: %w", err) }
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		message, _ := io.ReadAll(io.LimitReader(resp.Body, 2048))
		return "", fmt.Errorf("Supabase Storage signed URL returned HTTP %d: %s", resp.StatusCode, strings.TrimSpace(string(message)))
	}
	var result struct { SignedURL string `json:"signedURL"` }
	if err := json.NewDecoder(io.LimitReader(resp.Body, 4096)).Decode(&result); err != nil { return "", fmt.Errorf("invalid Supabase signed URL response: %w", err) }
	if !strings.HasPrefix(result.SignedURL, "/object/sign/") && !strings.HasPrefix(result.SignedURL, "/storage/v1/object/sign/") {
		return "", fmt.Errorf("Supabase returned an invalid signed URL path")
	}
	if strings.HasPrefix(result.SignedURL, "/storage/v1/") { return s.baseURL + result.SignedURL, nil }
	return s.baseURL + "/storage/v1" + result.SignedURL, nil
}
