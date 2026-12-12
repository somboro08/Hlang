package httpapi

import (
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

type recoverySenderFunc func(context.Context, string) error
func (f recoverySenderFunc) SendRecoveryCode(ctx context.Context, email string) error { return f(ctx, email) }

func TestPasswordResetReturnsGenericAcceptedResponse(t *testing.T) {
	called := false
	router := &Router{
		logger: slog.New(slog.NewTextHandler(discardWriter{}, nil)),
		passwordRecovery: recoverySenderFunc(func(_ context.Context, email string) error {
			called = true
			if email != "user@example.com" { t.Fatalf("email = %q, want normalized address", email) }
			return nil
		}),
	}
	request := httptest.NewRequest(http.MethodPost, "/v1/auth/password-reset", strings.NewReader(`{"email":"User@Example.com"}`))
	response := httptest.NewRecorder()
	router.requestPasswordReset(response, request)
	if response.Code != http.StatusAccepted { t.Fatalf("status = %d, body=%s", response.Code, response.Body.String()) }
	if !called { t.Fatal("recovery service was not called") }
	var body map[string]string
	if err := json.Unmarshal(response.Body.Bytes(), &body); err != nil { t.Fatal(err) }
	if !strings.Contains(body["message"], "If an account exists") { t.Fatalf("response may reveal account existence: %#v", body) }
}

func TestPasswordResetThrottlesRepeatedRequestsForSameAddress(t *testing.T) {
	calls := 0
	router := &Router{
		logger: slog.New(slog.NewTextHandler(discardWriter{}, nil)),
		passwordRecovery: recoverySenderFunc(func(context.Context, string) error {
			calls++
			return nil
		}),
	}
	for i := 0; i < 2; i++ {
		request := httptest.NewRequest(http.MethodPost, "/v1/auth/password-reset", strings.NewReader(`{"email":"person@example.com"}`))
		response := httptest.NewRecorder()
		router.requestPasswordReset(response, request)
		if response.Code != http.StatusAccepted {
			t.Fatalf("request %d status = %d, want 202", i, response.Code)
		}
	}
	if calls != 1 {
		t.Fatalf("recovery delivery calls = %d, want 1", calls)
	}
}

func TestPasswordResetDoesNotRevealProviderErrors(t *testing.T) {
	router := &Router{
		logger: slog.New(slog.NewTextHandler(discardWriter{}, nil)),
		passwordRecovery: recoverySenderFunc(func(context.Context, string) error { return errors.New("provider error") }),
	}
	request := httptest.NewRequest(http.MethodPost, "/v1/auth/password-reset", strings.NewReader(`{"email":"user@example.com"}`))
	response := httptest.NewRecorder()
	router.requestPasswordReset(response, request)
	if response.Code != http.StatusAccepted { t.Fatalf("status = %d, want 202", response.Code) }
	if strings.Contains(response.Body.String(), "provider error") { t.Fatal("provider error leaked to client") }
}

func TestPasswordResetRejectsInvalidPayload(t *testing.T) {
	router := &Router{passwordRecovery: recoverySenderFunc(func(context.Context, string) error {
		t.Fatal("recovery service must not be called")
		return nil
	})}
	for _, body := range []string{`{"email":"not-an-email"}`, `{"email":"user@example.com","admin":true}`, `{"email":`} {
		request := httptest.NewRequest(http.MethodPost, "/v1/auth/password-reset", strings.NewReader(body))
		response := httptest.NewRecorder()
		router.requestPasswordReset(response, request)
		if response.Code != http.StatusBadRequest { t.Errorf("payload %q: status = %d, want 400", body, response.Code) }
	}
}

func TestPasswordResetUnavailableWithoutEmailService(t *testing.T) {
	router := &Router{}
	request := httptest.NewRequest(http.MethodPost, "/v1/auth/password-reset", strings.NewReader(`{"email":"user@example.com"}`))
	response := httptest.NewRecorder()
	router.requestPasswordReset(response, request)
	if response.Code != http.StatusServiceUnavailable { t.Fatalf("status = %d, want 503", response.Code) }
}
