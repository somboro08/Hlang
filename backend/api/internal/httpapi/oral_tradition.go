package httpapi

import (
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"strconv"
	"strings"
	"time"

	"hlang/backend/api/internal/contribution"
)

type oralTraditionRequest struct {
	LanguageCode string `json:"language_code"`
	DialectID string `json:"dialect_id"`
	RecordType string `json:"record_type"`
	Title string `json:"title"`
	OriginalText string `json:"original_text"`
	TranslationText string `json:"translation_text"`
	ContextNote string `json:"context_note"`
	Genre string `json:"genre"`
	SpeakerID string `json:"speaker_id"`
	AudioContributionID string `json:"audio_contribution_id"`
	SourceReferenceID string `json:"source_reference_id"`
	AttributionMode string `json:"attribution_mode"`
}

type oralTraditionVisibilityRequest struct {
	Visibility string `json:"visibility"`
}

type oralTraditionDecisionRequest struct {
	Decision string `json:"decision"`
	Note string `json:"note"`
}

func (r *Router) listPublicOralTraditions(w http.ResponseWriter, req *http.Request) {
	ctx, cancel := contextWithTimeout(req, 8*time.Second)
	defer cancel()
	limit := 50
	if raw := strings.TrimSpace(req.URL.Query().Get("limit")); raw != "" {
		parsed, err := strconv.Atoi(raw)
		if err != nil || parsed < 1 || parsed > 100 {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "limit_must_be_between_1_and_100"})
			return
		}
		limit = parsed
	}
	items, err := r.consents.ListPublicOralTraditionRecords(
		ctx,
		req.URL.Query().Get("language_code"),
		req.URL.Query().Get("record_type"),
		limit,
	)
	if errors.Is(err, contribution.ErrInvalidOralTradition) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid_oral_tradition_filter"})
		return
	}
	if err != nil {
		r.logger.Error("list public oral traditions failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could_not_list_oral_traditions"})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"records": items})
}

func (r *Router) listMyOralTraditions(w http.ResponseWriter, req *http.Request) {
	profileResult, err := r.authenticatedProfile(req)
	if err != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "authentication_required"})
		return
	}
	ctx, cancel := contextWithTimeout(req, 8*time.Second)
	defer cancel()
	items, err := r.consents.ListMyOralTraditionRecords(ctx, profileResult.ID, 100)
	if err != nil {
		r.logger.Error("list contributor oral traditions failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could_not_list_oral_traditions"})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"records": items})
}

func (r *Router) createMyOralTradition(w http.ResponseWriter, req *http.Request) {
	req.Body = http.MaxBytesReader(w, req.Body, 32*1024)
	decoder := json.NewDecoder(req.Body)
	decoder.DisallowUnknownFields()
	var body oralTraditionRequest
	if err := decoder.Decode(&body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid_oral_tradition_payload"})
		return
	}
	var extra any
	if err := decoder.Decode(&extra); !errors.Is(err, io.EOF) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid_oral_tradition_payload"})
		return
	}
	profileResult, err := r.authenticatedProfile(req)
	if err != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "authentication_required"})
		return
	}
	ctx, cancel := contextWithTimeout(req, 10*time.Second)
	defer cancel()
	item, err := r.consents.CreateOralTraditionRecord(ctx, profileResult.ID, contribution.OralTraditionInput{
		LanguageCode: body.LanguageCode,
		DialectID: body.DialectID,
		RecordType: body.RecordType,
		Title: body.Title,
		OriginalText: body.OriginalText,
		TranslationText: body.TranslationText,
		ContextNote: body.ContextNote,
		Genre: body.Genre,
		SpeakerID: body.SpeakerID,
		AudioContributionID: body.AudioContributionID,
		SourceReferenceID: body.SourceReferenceID,
		AttributionMode: body.AttributionMode,
	})
	switch {
	case errors.Is(err, contribution.ErrInvalidOralTradition):
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid_oral_tradition_payload"})
	case errors.Is(err, contribution.ErrOralTraditionNotAllowed):
		writeJSON(w, http.StatusForbidden, map[string]string{"error": "oral_tradition_speaker_or_audio_not_owned"})
	case err != nil:
		r.logger.Error("create oral tradition failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could_not_create_oral_tradition"})
	default:
		writeJSON(w, http.StatusCreated, item)
	}
}

func (r *Router) submitMyOralTradition(w http.ResponseWriter, req *http.Request) {
	recordID := strings.TrimSpace(req.PathValue("id"))
	if !validUUID(recordID) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "valid_oral_tradition_id_required"})
		return
	}
	profileResult, err := r.authenticatedProfile(req)
	if err != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "authentication_required"})
		return
	}
	ctx, cancel := contextWithTimeout(req, 8*time.Second)
	defer cancel()
	err = r.consents.SubmitOralTraditionRecord(ctx, profileResult.ID, recordID)
	if errors.Is(err, contribution.ErrOralTraditionNotAllowed) {
		writeJSON(w, http.StatusConflict, map[string]string{"error": "oral_tradition_not_submittable"})
		return
	}
	if err != nil {
		r.logger.Error("submit oral tradition failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could_not_submit_oral_tradition"})
		return
	}
	writeJSON(w, http.StatusAccepted, map[string]string{"status": "under_review"})
}

func (r *Router) decideOralTradition(w http.ResponseWriter, req *http.Request) {
	recordID := strings.TrimSpace(req.PathValue("id"))
	if !validUUID(recordID) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "valid_oral_tradition_id_required"})
		return
	}
	req.Body = http.MaxBytesReader(w, req.Body, 4096)
	decoder := json.NewDecoder(req.Body)
	decoder.DisallowUnknownFields()
	var body oralTraditionDecisionRequest
	if err := decoder.Decode(&body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid_oral_tradition_decision"})
		return
	}
	var extra any
	if err := decoder.Decode(&extra); !errors.Is(err, io.EOF) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid_oral_tradition_decision"})
		return
	}
	profileResult, err := r.authenticatedProfile(req)
	if err != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "authentication_required"})
		return
	}
	ctx, cancel := contextWithTimeout(req, 8*time.Second)
	defer cancel()
	err = r.consents.DecideOralTraditionRecord(ctx, profileResult.ID, recordID, strings.TrimSpace(body.Decision), body.Note)
	switch {
	case errors.Is(err, contribution.ErrInvalidOralTradition):
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid_oral_tradition_decision"})
	case errors.Is(err, contribution.ErrOralTraditionNotAllowed):
		writeJSON(w, http.StatusConflict, map[string]string{"error": "oral_tradition_not_reviewable"})
	case err != nil:
		r.logger.Error("decide oral tradition failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could_not_review_oral_tradition"})
	default:
		writeJSON(w, http.StatusOK, map[string]string{"status": "decision_recorded"})
	}
}


func (r *Router) setMyOralTraditionVisibility(w http.ResponseWriter, req *http.Request) {
	recordID := strings.TrimSpace(req.PathValue("id"))
	if !validUUID(recordID) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "valid_oral_tradition_id_required"})
		return
	}
	req.Body = http.MaxBytesReader(w, req.Body, 4096)
	decoder := json.NewDecoder(req.Body)
	decoder.DisallowUnknownFields()
	var body oralTraditionVisibilityRequest
	if err := decoder.Decode(&body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid_oral_tradition_visibility"})
		return
	}
	var extra any
	if err := decoder.Decode(&extra); !errors.Is(err, io.EOF) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid_oral_tradition_visibility"})
		return
	}
	profileResult, err := r.authenticatedProfile(req)
	if err != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "authentication_required"})
		return
	}
	ctx, cancel := contextWithTimeout(req, 8*time.Second)
	defer cancel()
	err = r.consents.SetOralTraditionVisibility(ctx, profileResult.ID, recordID, strings.TrimSpace(body.Visibility))
	switch {
	case errors.Is(err, contribution.ErrInvalidOralTradition):
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid_oral_tradition_visibility"})
	case errors.Is(err, contribution.ErrOralTraditionNotAllowed):
		writeJSON(w, http.StatusForbidden, map[string]string{"error": "public_distribution_consent_required_or_record_not_owned"})
	case err != nil:
		r.logger.Error("change oral tradition visibility failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could_not_change_oral_tradition_visibility"})
	default:
		writeJSON(w, http.StatusOK, map[string]string{"visibility": body.Visibility})
	}
}


func (r *Router) listOralTraditionReviewQueue(w http.ResponseWriter, req *http.Request) {
	ctx, cancel := contextWithTimeout(req, 8*time.Second)
	defer cancel()
	items, err := r.consents.ListOralTraditionReviewQueue(ctx, 100)
	if err != nil {
		r.logger.Error("list oral tradition review queue failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could_not_list_review_queue"})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"records": items})
}
