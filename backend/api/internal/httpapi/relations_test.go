package httpapi

import (
	"net/http/httptest"
	"strings"
	"testing"
)

func TestValidRelationKind(t *testing.T) {
	valid := []string{"refers_to", "part_of", "synonym_of", "antonym_of", "derived_from", "related_to", "used_in", "variant_of"}
	for _, kind := range valid {
		if !validRelationKind(kind) { t.Errorf("validRelationKind(%q) = false", kind) }
	}
	for _, kind := range []string{"", "translation_of", "SYNONYM_OF", "delete"} {
		if validRelationKind(kind) { t.Errorf("validRelationKind(%q) = true, want false", kind) }
	}
}

func TestCreateRelationProposalRejectsInvalidIDsBeforeAuthentication(t *testing.T) {
	router := &Router{}
	request := httptest.NewRequest("POST", "/v1/relations/proposals", strings.NewReader(`{"from_item_id":"bad","to_item_id":"also-bad","relation_kind":"synonym_of"}`))
	response := httptest.NewRecorder()
	router.createRelationProposal(response, request)
	if response.Code != 400 {
		t.Fatalf("status = %d, want 400; body=%s", response.Code, response.Body.String())
	}
}

func TestCreateRelationProposalRejectsUnknownFields(t *testing.T) {
	router := &Router{}
	request := httptest.NewRequest("POST", "/v1/relations/proposals", strings.NewReader(`{"from_item_id":"00000000-0000-0000-0000-000000000001","to_item_id":"00000000-0000-0000-0000-000000000002","relation_kind":"synonym_of","created_by":"other"}`))
	response := httptest.NewRecorder()
	router.createRelationProposal(response, request)
	if response.Code != 400 {
		t.Fatalf("status = %d, want 400; body=%s", response.Code, response.Body.String())
	}
}

func TestDecideRelationProposalRejectsInvalidDecisionBeforeAuthentication(t *testing.T) {
	router := &Router{}
	request := httptest.NewRequest("POST", "/v1/review/relations/00000000-0000-0000-0000-000000000001/decision", strings.NewReader(`{"decision":"publish"}`))
	request.SetPathValue("id", "00000000-0000-0000-0000-000000000001")
	response := httptest.NewRecorder()
	router.decideRelationProposal(response, request)
	if response.Code != 400 {
		t.Fatalf("status = %d, want 400; body=%s", response.Code, response.Body.String())
	}
}
