package httpapi

import (
	"net/http/httptest"
	"strings"
	"testing"
)

func TestCreateMyPrivacyRequestRejectsUnknownTypeBeforeAuthentication(t *testing.T) {
	router := &Router{}
	request := httptest.NewRequest("POST", "/v1/me/privacy-requests", strings.NewReader(`{"request_type":"erase_everything"}`))
	response := httptest.NewRecorder()

	router.createMyPrivacyRequest(response, request)

	if response.Code != 400 {
		t.Fatalf("status = %d, want 400; body=%s", response.Code, response.Body.String())
	}
}

func TestCreateMyPrivacyRequestRejectsUnknownFields(t *testing.T) {
	router := &Router{}
	request := httptest.NewRequest("POST", "/v1/me/privacy-requests", strings.NewReader(`{"request_type":"export","user_id":"someone-else"}`))
	response := httptest.NewRecorder()

	router.createMyPrivacyRequest(response, request)

	if response.Code != 400 {
		t.Fatalf("status = %d, want 400; body=%s", response.Code, response.Body.String())
	}
}

func TestCreateMyPrivacyRequestRejectsMalformedJSON(t *testing.T) {
	router := &Router{}
	request := httptest.NewRequest("POST", "/v1/me/privacy-requests", strings.NewReader(`{"request_type":`))
	response := httptest.NewRecorder()

	router.createMyPrivacyRequest(response, request)

	if response.Code != 400 {
		t.Fatalf("status = %d, want 400; body=%s", response.Code, response.Body.String())
	}
}

func TestConfirmMyAccountDeletionRequiresTypedPhrase(t *testing.T) {
	router := &Router{}
	request := httptest.NewRequest("POST", "/v1/me/privacy-requests/550e8400-e29b-41d4-a716-446655440000/confirm-deletion", strings.NewReader(`{"confirmation":"DELETE"}`))
	response := httptest.NewRecorder()

	router.confirmMyAccountDeletion(response, request)

	if response.Code != 400 {
		t.Fatalf("status = %d, want 400; body=%s", response.Code, response.Body.String())
	}
}

func TestConfirmMyAccountDeletionRequiresAuthenticatedIdentity(t *testing.T) {
	router := &Router{}
	request := httptest.NewRequest("POST", "/v1/me/privacy-requests/550e8400-e29b-41d4-a716-446655440000/confirm-deletion", strings.NewReader(`{"confirmation":"SUPPRIMER"}`))
	response := httptest.NewRecorder()

	router.confirmMyAccountDeletion(response, request)

	if response.Code != 401 {
		t.Fatalf("status = %d, want 401; body=%s", response.Code, response.Body.String())
	}
}
