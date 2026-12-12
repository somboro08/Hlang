package httpapi

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"strings"
	"time"

	"hlang/backend/api/internal/auth"
	"hlang/backend/api/internal/learning"
	"hlang/backend/api/internal/profile"
)

type editorialUnitRequest struct {
	LanguageCode string `json:"language_code"`
	OrthographyID string `json:"orthography_id"`
	Slug string `json:"slug"`
	Type string `json:"type"`
	Title string `json:"title"`
	Summary string `json:"summary"`
	Level string `json:"level"`
	EstimatedMinutes int `json:"estimated_minutes"`
	Sections []learning.Section `json:"sections"`
	SortOrder int `json:"sort_order"`
}

type editorialDecisionRequest struct { Decision string `json:"decision"`; Note string `json:"note"` }

func (r *Router) editorialProfile(req *http.Request) (profile.Profile, error) {
	identity, ok := auth.IdentityFromContext(req.Context())
	if !ok { return profile.Profile{}, errors.New("authentication_required") }
	ctx, cancel := context.WithTimeout(req.Context(), 5*time.Second)
	defer cancel()
	return r.profiles.ResolveOrCreate(ctx, identity)
}

func decodeEditorialBody(w http.ResponseWriter, req *http.Request, limit int64, target any) bool {
	req.Body = http.MaxBytesReader(w, req.Body, limit)
	decoder := json.NewDecoder(req.Body)
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(target); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_editorial_payload"})
		return false
	}
	var extra any
	if err := decoder.Decode(&extra); err != io.EOF {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_editorial_payload"})
		return false
	}
	return true
}

func (body editorialUnitRequest) input() learning.EditorialInput {
	return learning.EditorialInput{
		LanguageCode:strings.TrimSpace(body.LanguageCode),
		OrthographyID:strings.TrimSpace(body.OrthographyID),
		Slug:strings.TrimSpace(body.Slug), Type:strings.TrimSpace(body.Type),
		Title:strings.TrimSpace(body.Title), Summary:strings.TrimSpace(body.Summary),
		Level:strings.TrimSpace(body.Level), EstimatedMinutes:body.EstimatedMinutes,
		Sections:body.Sections, SortOrder:body.SortOrder,
	}
}

func (r *Router) listEditorialUnits(w http.ResponseWriter, req *http.Request) {
	identity, ok := auth.IdentityFromContext(req.Context())
	if !ok { writeJSON(w,http.StatusUnauthorized,map[string]string{"error":"authentication_required"}); return }
	reviewer := hasEditorialRole(identity, "language_reviewer", "language_admin")
	ctx, cancel := context.WithTimeout(req.Context(), 6*time.Second); defer cancel()
	p, err := r.profiles.ResolveOrCreate(ctx, identity)
	if errors.Is(err, profile.ErrAccountUnavailable) { writeJSON(w,http.StatusForbidden,map[string]string{"error":"account_unavailable"}); return }
	if err != nil { r.logger.Error("resolve editorial profile failed","error",err); writeJSON(w,http.StatusInternalServerError,map[string]string{"error":"could_not_load_editorial_units"}); return }
	items, err := r.learning.ListEditorial(ctx,p.ID,reviewer)
	if err != nil { r.logger.Error("list editorial units failed","error",err); writeJSON(w,http.StatusInternalServerError,map[string]string{"error":"could_not_load_editorial_units"}); return }
	writeJSON(w,http.StatusOK,map[string]any{"units":items,"queue":reviewer})
}

func (r *Router) createEditorialUnit(w http.ResponseWriter, req *http.Request) {
	var body editorialUnitRequest
	if !decodeEditorialBody(w,req,256*1024,&body) { return }
	identity, ok := auth.IdentityFromContext(req.Context())
	if !ok { writeJSON(w,http.StatusUnauthorized,map[string]string{"error":"authentication_required"}); return }
	ctx, cancel := context.WithTimeout(req.Context(),8*time.Second); defer cancel()
	p, err := r.profiles.ResolveOrCreate(ctx,identity)
	if errors.Is(err,profile.ErrAccountUnavailable) { writeJSON(w,http.StatusForbidden,map[string]string{"error":"account_unavailable"}); return }
	if err != nil { r.logger.Error("resolve editorial author failed","error",err); writeJSON(w,http.StatusInternalServerError,map[string]string{"error":"could_not_create_draft"}); return }
	unit, err := r.learning.CreateDraft(ctx,p.ID,body.input())
	switch {
	case errors.Is(err,learning.ErrInvalidEditorialInput): writeJSON(w,http.StatusBadRequest,map[string]string{"error":"invalid_editorial_payload"})
	case err != nil: r.logger.Error("create learning draft failed","error",err); writeJSON(w,http.StatusConflict,map[string]string{"error":"could_not_create_draft"})
	default: writeJSON(w,http.StatusCreated,unit)
	}
}

func (r *Router) updateEditorialUnit(w http.ResponseWriter, req *http.Request) {
	id := strings.TrimSpace(req.PathValue("id"))
	if !validUUID(id) { writeJSON(w,http.StatusBadRequest,map[string]string{"error":"valid_unit_id_required"}); return }
	var body editorialUnitRequest
	if !decodeEditorialBody(w,req,256*1024,&body) { return }
	identity, ok := auth.IdentityFromContext(req.Context())
	if !ok { writeJSON(w,http.StatusUnauthorized,map[string]string{"error":"authentication_required"}); return }
	ctx,cancel := context.WithTimeout(req.Context(),8*time.Second); defer cancel()
	p,err := r.profiles.ResolveOrCreate(ctx,identity)
	if errors.Is(err,profile.ErrAccountUnavailable) { writeJSON(w,http.StatusForbidden,map[string]string{"error":"account_unavailable"}); return }
	if err != nil { r.logger.Error("resolve editorial author failed","error",err); writeJSON(w,http.StatusInternalServerError,map[string]string{"error":"could_not_update_draft"}); return }
	unit,err := r.learning.UpdateDraft(ctx,p.ID,id,body.input())
	switch {
	case errors.Is(err,learning.ErrInvalidEditorialInput): writeJSON(w,http.StatusBadRequest,map[string]string{"error":"invalid_editorial_payload"})
	case errors.Is(err,learning.ErrEditorialConflict): writeJSON(w,http.StatusConflict,map[string]string{"error":"draft_not_editable_or_not_owned"})
	case err != nil: r.logger.Error("update learning draft failed","error",err); writeJSON(w,http.StatusInternalServerError,map[string]string{"error":"could_not_update_draft"})
	default: writeJSON(w,http.StatusOK,unit)
	}
}

func (r *Router) submitEditorialUnit(w http.ResponseWriter, req *http.Request) {
	id:=strings.TrimSpace(req.PathValue("id"))
	if !validUUID(id) { writeJSON(w,http.StatusBadRequest,map[string]string{"error":"valid_unit_id_required"}); return }
	identity,ok:=auth.IdentityFromContext(req.Context())
	if !ok { writeJSON(w,http.StatusUnauthorized,map[string]string{"error":"authentication_required"}); return }
	ctx,cancel:=context.WithTimeout(req.Context(),6*time.Second); defer cancel()
	p,err:=r.profiles.ResolveOrCreate(ctx,identity)
	if err!=nil { writeJSON(w,http.StatusForbidden,map[string]string{"error":"account_unavailable"}); return }
	err=r.learning.SubmitForReview(ctx,p.ID,id)
	if errors.Is(err,learning.ErrEditorialConflict) { writeJSON(w,http.StatusConflict,map[string]string{"error":"draft_not_submittable_or_not_owned"}); return }
	if err!=nil { r.logger.Error("submit learning draft failed","error",err); writeJSON(w,http.StatusInternalServerError,map[string]string{"error":"could_not_submit_draft"}); return }
	writeJSON(w,http.StatusOK,map[string]string{"status":"under_review"})
}

func (r *Router) decideEditorialUnit(w http.ResponseWriter, req *http.Request) {
	id:=strings.TrimSpace(req.PathValue("id"))
	if !validUUID(id) { writeJSON(w,http.StatusBadRequest,map[string]string{"error":"valid_unit_id_required"}); return }
	var body editorialDecisionRequest
	if !decodeEditorialBody(w,req,4096,&body) { return }
	if body.Decision!="approve" && body.Decision!="reject" { writeJSON(w,http.StatusBadRequest,map[string]string{"error":"decision_must_be_approve_or_reject"}); return }
	body.Note = strings.TrimSpace(body.Note)
	if len(body.Note) > 4000 || (body.Decision=="reject" && body.Note=="") { writeJSON(w,http.StatusBadRequest,map[string]string{"error":"review_note_required_for_rejection"}); return }
	identity,ok:=auth.IdentityFromContext(req.Context())
	if !ok { writeJSON(w,http.StatusUnauthorized,map[string]string{"error":"authentication_required"}); return }
	ctx,cancel:=context.WithTimeout(req.Context(),6*time.Second); defer cancel()
	p,err:=r.profiles.ResolveOrCreate(ctx,identity)
	if err!=nil { writeJSON(w,http.StatusForbidden,map[string]string{"error":"account_unavailable"}); return }
	err=r.learning.DecideReview(ctx,p.ID,id,body.Decision=="approve",body.Note)
	if errors.Is(err,learning.ErrInvalidReviewDecision) { writeJSON(w,http.StatusBadRequest,map[string]string{"error":"invalid_review_decision"}); return }
	if errors.Is(err,learning.ErrEditorialConflict) { writeJSON(w,http.StatusConflict,map[string]string{"error":"unit_not_pending_review_or_self_review"}); return }
	if err!=nil { r.logger.Error("decide learning review failed","error",err); writeJSON(w,http.StatusInternalServerError,map[string]string{"error":"could_not_record_review"}); return }
	status:="draft"
	if body.Decision=="approve" { status="published" }
	writeJSON(w,http.StatusOK,map[string]string{"status":status})
}

func hasEditorialRole(identity *auth.Identity, roles ...string) bool {
	if identity==nil { return false }
	for _, have:=range identity.Roles { for _, want:=range roles { if have==want { return true } } }
	return false
}

func (r *Router) listEditorialReviewHistory(w http.ResponseWriter, req *http.Request) {
	id := strings.TrimSpace(req.PathValue("id"))
	if !validUUID(id) { writeJSON(w, http.StatusBadRequest, map[string]string{"error":"valid_unit_id_required"}); return }
	identity, ok := auth.IdentityFromContext(req.Context())
	if !ok { writeJSON(w, http.StatusUnauthorized, map[string]string{"error":"authentication_required"}); return }
	ctx, cancel := context.WithTimeout(req.Context(), 6*time.Second)
	defer cancel()
	p, err := r.profiles.ResolveOrCreate(ctx, identity)
	if errors.Is(err, profile.ErrAccountUnavailable) { writeJSON(w, http.StatusForbidden, map[string]string{"error":"account_unavailable"}); return }
	if err != nil { r.logger.Error("resolve review history profile failed", "error", err); writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_load_review_history"}); return }
	reviewer := hasEditorialRole(identity, "language_reviewer", "language_admin")
	events, err := r.learning.ListReviewHistory(ctx, id, p.ID, reviewer)
	if errors.Is(err, learning.ErrNotFound) { writeJSON(w, http.StatusNotFound, map[string]string{"error":"review_history_not_found"}); return }
	if err != nil { r.logger.Error("list editorial review history failed", "error", err, "unit_id", id); writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_load_review_history"}); return }
	writeJSON(w, http.StatusOK, map[string]any{"reviews":events})
}
