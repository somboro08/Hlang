package emailer

import (
	"context"
	"io"
	"net/http"
	"strings"
	"testing"
)

type roundTripFunc func(*http.Request) (*http.Response, error)
func (f roundTripFunc) RoundTrip(req *http.Request) (*http.Response, error) { return f(req) }

func TestSendRecoveryCodeUsesSupabaseOTPAndResend(t *testing.T) {
	calls := 0
	client := &http.Client{Transport: roundTripFunc(func(req *http.Request) (*http.Response, error) {
		calls++
		switch req.URL.Host {
		case "project.supabase.co":
			if req.URL.Path != "/auth/v1/admin/generate_link" { t.Fatalf("unexpected Supabase path: %s", req.URL.Path) }
			if req.Header.Get("Authorization") != "Bearer service-role-test" { t.Fatal("missing admin authorization") }
			body, _ := io.ReadAll(req.Body)
			if !strings.Contains(string(body), `"type":"recovery"`) { t.Fatalf("unexpected Supabase payload: %s", body) }
			return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader(`{"email_otp":"123456"}`)), Header: make(http.Header)}, nil
		case "api.resend.com":
			if req.URL.Path != "/emails" { t.Fatalf("unexpected Resend path: %s", req.URL.Path) }
			if req.Header.Get("Authorization") != "Bearer resend-test" { t.Fatal("missing Resend authorization") }
			body, _ := io.ReadAll(req.Body)
			if !strings.Contains(string(body), "123456") || !strings.Contains(string(body), "user@example.com") {
				t.Fatalf("recovery email payload missing recipient or code: %s", body)
			}
			return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader(`{"id":"email-test"}`)), Header: make(http.Header)}, nil
		default:
			t.Fatalf("unexpected host: %s", req.URL.Host)
			return nil, nil
		}
	})}
	service, err := NewResendPasswordRecovery("https://project.supabase.co", "service-role-test", "resend-test", "Hlang <noreply@example.com>", client)
	if err != nil { t.Fatal(err) }
	if err := service.SendRecoveryCode(context.Background(), "user@example.com"); err != nil { t.Fatal(err) }
	if calls != 2 { t.Fatalf("calls = %d, want 2", calls) }
}

func TestNewResendPasswordRecoveryRejectsIncompleteOrInsecureConfig(t *testing.T) {
	for _, tc := range []struct{ name, url, service, resend, from string }{
		{"missing key", "https://project.supabase.co", "service", "", "noreply@example.com"},
		{"insecure Supabase", "http://project.supabase.co", "service", "resend", "noreply@example.com"},
		{"invalid sender", "https://project.supabase.co", "service", "resend", "not-an-address"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if _, err := NewResendPasswordRecovery(tc.url, tc.service, tc.resend, tc.from, nil); err == nil {
				t.Fatal("expected configuration validation error")
			}
		})
	}
}

func TestSendRecoveryCodeRejectsInvalidRecipient(t *testing.T) {
	service, err := NewResendPasswordRecovery("https://project.supabase.co", "service", "resend", "noreply@example.com", &http.Client{Transport: roundTripFunc(func(*http.Request) (*http.Response, error) {
		t.Fatal("network must not be called for invalid recipient")
		return nil, nil
	})})
	if err != nil { t.Fatal(err) }
	if err := service.SendRecoveryCode(context.Background(), "not-an-email"); err == nil {
		t.Fatal("expected invalid recipient error")
	}
}
