package httpapi

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"net/http"
	"strconv"
	"sync"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"hlang/backend/api/internal/auth"
	"hlang/backend/api/internal/corpus"
	"hlang/backend/api/internal/learning"
	"hlang/backend/api/internal/contribution"
	"hlang/backend/api/internal/profile"
	"hlang/backend/api/internal/storage"
	"hlang/backend/api/internal/emailer"
)

type ResumableAudioStorage interface {
	CreateSignedResumableUpload(context.Context, string, string) (storage.SignedResumableUpload, error)
}

type AudioStorage interface {
	CreateSignedUpload(context.Context, string, string) (string, error)
	CreateSignedDownload(context.Context, string, int) (string, error)
	ObjectExists(context.Context, string) (bool, error)
	DeleteAudioObject(context.Context, string) error
	VerifyObject(context.Context, string, int64, string) (bool, error)
}

type ImageStorage interface {
	CreateSignedImageUpload(context.Context, string, string) (string, error)
	CreateSignedImageDownload(context.Context, string, int) (string, error)
	VerifyImageObject(context.Context, string, string, int64, string) (bool, error)
	DeleteImageObject(context.Context, string) error
}

type Dependencies struct {
	Logger *slog.Logger
	DB *pgxpool.Pool
	AuthVerifier auth.TokenVerifier
	AudioStorage AudioStorage
	ImageStorage ImageStorage
	PasswordRecovery emailer.PasswordRecovery
}
type Router struct {
	logger *slog.Logger
	db *pgxpool.Pool
	corpus *corpus.Repository
	learning *learning.Repository
	profiles *profile.Repository
	consents *contribution.Repository
	verifier auth.TokenVerifier
	audioStorage AudioStorage
	imageStorage ImageStorage
	passwordRecovery emailer.PasswordRecovery
	recoveryMu sync.Mutex
	recoveryRequests map[string]time.Time
}

func (r *Router) requireIdentity(next http.Handler) http.Handler {
	return auth.RequireIdentity(r.verifier, http.HandlerFunc(func(w http.ResponseWriter, req *http.Request) {
		identity, ok := auth.IdentityFromContext(req.Context())
		if !ok {
			writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "authentication_required"})
			return
		}
		ctx, cancel := context.WithTimeout(req.Context(), 3*time.Second)
		defer cancel()
		if err := r.profiles.EnsureActive(ctx, identity); errors.Is(err, profile.ErrAccountUnavailable) {
			writeJSON(w, http.StatusForbidden, map[string]string{"error": "account_unavailable"})
			return
		} else if err != nil {
			r.logger.Error("verify active account failed", "error", err)
			writeJSON(w, http.StatusServiceUnavailable, map[string]string{"error": "account_status_unavailable"})
			return
		}
		next.ServeHTTP(w, req)
	}))
}

func NewRouter(deps Dependencies) http.Handler {
	logger := deps.Logger
	if logger == nil { logger = slog.Default() }
	r := &Router{logger:logger, db:deps.DB, verifier:deps.AuthVerifier, audioStorage:deps.AudioStorage, imageStorage:deps.ImageStorage, passwordRecovery:deps.PasswordRecovery}
	if deps.DB != nil {
		r.corpus = corpus.NewRepository(deps.DB)
		r.learning = learning.NewRepository(deps.DB)
		r.profiles = profile.NewRepository(deps.DB)
		r.consents = contribution.NewRepository(deps.DB)
	}
	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", r.health)
	mux.HandleFunc("POST /v1/auth/password-reset", r.requestPasswordReset)
	mux.HandleFunc("GET /readyz", r.readiness)
	mux.HandleFunc("GET /v1/meta", r.metadata)
	mux.HandleFunc("GET /v1/languages", r.listLanguages)
	mux.HandleFunc("GET /v1/items", r.listItems)
	mux.HandleFunc("GET /v1/items/page", r.listItemsPage)
	mux.HandleFunc("GET /v1/categories", r.listCategories)
	mux.HandleFunc("GET /v1/learning/units", r.listLearningUnits)
	mux.HandleFunc("GET /v1/learning/units/{slug}", r.getLearningUnit)
	mux.HandleFunc("GET /v1/learning/reference", r.getLearningReference)
	mux.HandleFunc("GET /v1/items/{id}", r.getItem)
	if r.consents != nil {
		mux.HandleFunc("GET /v1/oral-traditions", r.listPublicOralTraditions)
	}
	if r.verifier != nil && r.profiles != nil {
		mux.Handle("GET /v1/me", r.requireIdentity(http.HandlerFunc(r.me)))
		mux.Handle("PATCH /v1/me", r.requireIdentity(http.HandlerFunc(r.updateMe)))
		mux.Handle("GET /v1/editorial/units", r.requireIdentity(auth.RequireAnyRole("language_author", "language_reviewer", "language_admin")(http.HandlerFunc(r.listEditorialUnits))))
		mux.Handle("POST /v1/relations/proposals", r.requireIdentity(http.HandlerFunc(r.createRelationProposal)))
		mux.Handle("GET /v1/me/relations/proposals", r.requireIdentity(http.HandlerFunc(r.listMyRelationProposals)))
		mux.Handle("GET /v1/review/relations", r.requireIdentity(auth.RequireAnyRole("language_reviewer", "language_admin")(http.HandlerFunc(r.listRelationReviewQueue))))
		mux.Handle("POST /v1/review/relations/{id}/decision", r.requireIdentity(auth.RequireAnyRole("language_reviewer", "language_admin")(http.HandlerFunc(r.decideRelationProposal))))
		mux.Handle("POST /v1/editorial/units", r.requireIdentity(auth.RequireAnyRole("language_author", "language_admin")(http.HandlerFunc(r.createEditorialUnit))))
		mux.Handle("PUT /v1/editorial/units/{id}", r.requireIdentity(auth.RequireAnyRole("language_author", "language_admin")(http.HandlerFunc(r.updateEditorialUnit))))
		mux.Handle("POST /v1/editorial/units/{id}/submit", r.requireIdentity(auth.RequireAnyRole("language_author", "language_admin")(http.HandlerFunc(r.submitEditorialUnit))))
		mux.Handle("POST /v1/editorial/units/{id}/decision", r.requireIdentity(auth.RequireAnyRole("language_reviewer", "language_admin")(http.HandlerFunc(r.decideEditorialUnit))))
		mux.Handle("GET /v1/editorial/units/{id}/reviews", r.requireIdentity(auth.RequireAnyRole("language_author", "language_reviewer", "language_admin")(http.HandlerFunc(r.listEditorialReviewHistory))))
		mux.Handle("GET /v1/me/export", r.requireIdentity(http.HandlerFunc(r.exportMyData)))
		mux.Handle("GET /v1/me/export/archive", r.requireIdentity(http.HandlerFunc(r.exportMyMediaArchive)))
		mux.Handle("GET /v1/me/speaker-profile", r.requireIdentity(http.HandlerFunc(r.getOrCreateMySpeakerProfile)))
		mux.Handle("GET /v1/me/media/images", r.requireIdentity(http.HandlerFunc(r.listMyMediaAssets)))
		mux.Handle("POST /v1/me/media/images", r.requireIdentity(http.HandlerFunc(r.createMyMediaAsset)))
		mux.Handle("POST /v1/me/media/images/{id}/complete", r.requireIdentity(http.HandlerFunc(r.completeMyMediaAssetUpload)))
		mux.Handle("DELETE /v1/me/media/images/{id}", r.requireIdentity(http.HandlerFunc(r.deleteMyMediaAsset)))
		mux.Handle("GET /v1/me/media/images/{id}/url", r.requireIdentity(http.HandlerFunc(r.getMyMediaAssetURL)))
		mux.Handle("GET /v1/media/images/{id}/url", r.requireIdentity(http.HandlerFunc(r.getMyMediaAssetURL)))
		mux.Handle("POST /v1/media/images/{id}/decision", r.requireIdentity(auth.RequireAnyRole("language_reviewer", "language_admin")(http.HandlerFunc(r.decideMediaAsset))))
		mux.Handle("GET /v1/me/oral-traditions", r.requireIdentity(http.HandlerFunc(r.listMyOralTraditions)))
		mux.Handle("POST /v1/me/oral-traditions", r.requireIdentity(http.HandlerFunc(r.createMyOralTradition)))
		mux.Handle("POST /v1/me/oral-traditions/{id}/submit", r.requireIdentity(http.HandlerFunc(r.submitMyOralTradition)))
		mux.Handle("PUT /v1/me/oral-traditions/{id}/visibility", r.requireIdentity(http.HandlerFunc(r.setMyOralTraditionVisibility)))
		mux.Handle("POST /v1/oral-traditions/{id}/decision", r.requireIdentity(auth.RequireAnyRole("language_reviewer", "language_admin")(http.HandlerFunc(r.decideOralTradition))))
		mux.Handle("GET /v1/review/oral-traditions", r.requireIdentity(auth.RequireAnyRole("language_reviewer", "language_admin")(http.HandlerFunc(r.listOralTraditionReviewQueue))))
		mux.Handle("GET /v1/review/media/images", r.requireIdentity(auth.RequireAnyRole("language_reviewer", "language_admin")(http.HandlerFunc(r.listMediaAssetReviewQueue))))
		mux.Handle("GET /v1/review/media/images/{id}/url", r.requireIdentity(auth.RequireAnyRole("language_reviewer", "language_admin")(http.HandlerFunc(r.getReviewMediaAssetURL))))
		mux.Handle("GET /v1/me/privacy-requests", r.requireIdentity(http.HandlerFunc(r.listMyPrivacyRequests)))
		mux.Handle("POST /v1/me/privacy-requests", r.requireIdentity(http.HandlerFunc(r.createMyPrivacyRequest)))
		mux.Handle("POST /v1/me/privacy-requests/{id}/confirm-deletion", r.requireIdentity(http.HandlerFunc(r.confirmMyAccountDeletion)))
		mux.Handle("GET /v1/me/consents", r.requireIdentity(http.HandlerFunc(r.listMyConsents)))
		mux.Handle("PUT /v1/me/consents/{purpose}", r.requireIdentity(http.HandlerFunc(r.updateMyConsent)))
		mux.Handle("GET /v1/reviews", r.requireIdentity(http.HandlerFunc(r.listReviewTasks)))
		mux.Handle("GET /v1/reviews/{id}/audio", r.requireIdentity(http.HandlerFunc(r.getReviewAudioURL)))
		mux.Handle("POST /v1/reviews/{id}/votes", r.requireIdentity(http.HandlerFunc(r.submitReviewVote)))
		mux.Handle("POST /v1/translations", r.requireIdentity(http.HandlerFunc(r.submitTranslation)))
		mux.Handle("POST /v1/contributions/lexical", r.requireIdentity(http.HandlerFunc(r.submitLexicalContribution)))
		mux.Handle("GET /v1/me/contributions", r.requireIdentity(http.HandlerFunc(r.listMyContributions)))
		mux.Handle("PATCH /v1/me/contributions/{id}/correction", r.requireIdentity(http.HandlerFunc(r.correctMyContribution)))
		mux.Handle("POST /v1/me/audio/uploads", r.requireIdentity(http.HandlerFunc(r.createAudioUpload)))
		mux.Handle("POST /v1/me/audio/uploads/{uploadID}/complete", r.requireIdentity(http.HandlerFunc(r.completeAudioUpload)))
		mux.Handle("GET /v1/me/audio/{audioID}/segments", r.requireIdentity(http.HandlerFunc(r.listMyAudioSegments)))
		mux.Handle("PUT /v1/me/audio/{audioID}/segments", r.requireIdentity(http.HandlerFunc(r.replaceMyAudioSegments)))
		mux.Handle("GET /v1/me/audio/{audioID}/playback", r.requireIdentity(http.HandlerFunc(r.getMyAudioPlaybackURL)))
	}
	return securityHeaders(requestLogger(logger, mux))
}

func (r *Router) health(w http.ResponseWriter, _ *http.Request) {
	writeJSON(w, http.StatusOK, map[string]string{"status":"ok"})
}
func (r *Router) readiness(w http.ResponseWriter, req *http.Request) {
	capabilities := map[string]string{
		"database": "unavailable",
		"authentication": "disabled",
		"audio_storage": "disabled",
	}
	if r.verifier != nil { capabilities["authentication"] = "configured" }
	if r.audioStorage != nil { capabilities["audio_storage"] = "configured" }
	if r.db == nil {
		capabilities["status"] = "not_ready"
		capabilities["reason"] = "database_not_configured"
		writeJSON(w, http.StatusServiceUnavailable, capabilities)
		return
	}
	ctx, cancel := context.WithTimeout(req.Context(), 2*time.Second)
	defer cancel()
	if err := r.db.Ping(ctx); err != nil {
		r.logger.Warn("readiness database ping failed", "error", err)
		capabilities["status"] = "not_ready"
		capabilities["reason"] = "database_unavailable"
		writeJSON(w, http.StatusServiceUnavailable, capabilities)
		return
	}
	capabilities["database"] = "ready"
	capabilities["status"] = "ready"
	writeJSON(w, http.StatusOK, capabilities)
}
func (r *Router) metadata(w http.ResponseWriter, _ *http.Request) {
	authStatus := "disabled"
	if r.verifier != nil { authStatus = "enabled" }
	writeJSON(w, http.StatusOK, map[string]string{"name":"Hlang API","api_version":"v1","status":"foundation","authentication":authStatus})
}
type profileUpdateRequest struct {
	DisplayName string `json:"display_name"`
	Bio string `json:"bio"`
	PreferredLocale string `json:"preferred_locale"`
}

func (r *Router) updateMe(w http.ResponseWriter, req *http.Request) {
	req.Body = http.MaxBytesReader(w, req.Body, 4096)
	decoder := json.NewDecoder(req.Body)
	decoder.DisallowUnknownFields()
	var body profileUpdateRequest
	if err := decoder.Decode(&body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_profile_payload"})
		return
	}
	var extra any
	if err := decoder.Decode(&extra); err != io.EOF {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_profile_payload"})
		return
	}
	body.DisplayName = strings.TrimSpace(body.DisplayName)
	body.Bio = strings.TrimSpace(body.Bio)
	body.PreferredLocale = strings.TrimSpace(body.PreferredLocale)
	if len(body.DisplayName) < 1 || len(body.DisplayName) > 80 || len(body.Bio) > 500 ||
		!validLocaleTag(body.PreferredLocale) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_profile_payload"})
		return
	}
	identity, ok := auth.IdentityFromContext(req.Context())
	if !ok { writeJSON(w, http.StatusUnauthorized, map[string]string{"error":"authentication_required"}); return }
	ctx, cancel := context.WithTimeout(req.Context(), 5*time.Second)
	defer cancel()
	current, err := r.profiles.ResolveOrCreate(ctx, identity)
	if errors.Is(err, profile.ErrAccountUnavailable) {
		writeJSON(w, http.StatusForbidden, map[string]string{"error":"account_unavailable"})
		return
	}
	if err != nil {
		r.logger.Error("resolve profile for update failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_update_profile"})
		return
	}
	updated, err := r.profiles.Update(ctx, current.ID, profile.UpdateInput{
		DisplayName:body.DisplayName, Bio:body.Bio, PreferredLocale:body.PreferredLocale,
	})
	if err != nil {
		r.logger.Error("update profile failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_update_profile"})
		return
	}
	writeJSON(w, http.StatusOK, updated)
}

func validLocaleTag(locale string) bool {
	if len(locale) < 2 || len(locale) > 24 { return false }
	parts := strings.Split(locale, "-")
	if len(parts[0]) < 2 || len(parts[0]) > 3 { return false }
	for i, part := range parts {
		min, max := 2, 8
		if i == 0 { min, max = 2, 3 }
		if len(part) < min || len(part) > max { return false }
		for _, char := range part {
			if i == 0 {
				if char < 'a' || char > 'z' { return false }
			} else if !((char >= 'a' && char <= 'z') || (char >= '0' && char <= '9')) {
				return false
			}
		}
	}
	return true
}

func (r *Router) me(w http.ResponseWriter, req *http.Request) {
	identity, ok := auth.IdentityFromContext(req.Context())
	if !ok { writeJSON(w, http.StatusUnauthorized, map[string]string{"error":"authentication_required"}); return }
	ctx, cancel := context.WithTimeout(req.Context(), 5*time.Second); defer cancel()
	result, err := r.profiles.ResolveOrCreate(ctx, identity)
	if errors.Is(err, profile.ErrAccountUnavailable) { writeJSON(w, http.StatusForbidden, map[string]string{"error":"account_unavailable"}); return }
	if err != nil { r.logger.Error("resolve authenticated profile failed", "error", err); writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_load_profile"}); return }
	writeJSON(w, http.StatusOK, result)
}



func (r *Router) getMyAudioPlaybackURL(w http.ResponseWriter, req *http.Request) {
	audioID := strings.TrimSpace(req.PathValue("audioID"))
	if !validUUID(audioID) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"valid_audio_id_required"})
		return
	}
	if r.audioStorage == nil {
		writeJSON(w, http.StatusServiceUnavailable, map[string]string{"error":"audio_storage_not_configured"})
		return
	}
	identity, ok := auth.IdentityFromContext(req.Context())
	if !ok {
		writeJSON(w, http.StatusUnauthorized, map[string]string{"error":"authentication_required"})
		return
	}
	ctx, cancel := context.WithTimeout(req.Context(), 5*time.Second)
	defer cancel()
	profileResult, err := r.profiles.ResolveOrCreate(ctx, identity)
	if errors.Is(err, profile.ErrAccountUnavailable) {
		writeJSON(w, http.StatusForbidden, map[string]string{"error":"account_unavailable"})
		return
	}
	if err != nil {
		r.logger.Error("resolve audio owner profile failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_prepare_audio_playback"})
		return
	}
	objectKey, durationMS, err := r.consents.AudioPlaybackMetadata(ctx, profileResult.ID, audioID)
	if errors.Is(err, contribution.ErrAudioAlignmentNotAllowed) {
		writeJSON(w, http.StatusNotFound, map[string]string{"error":"audio_not_found_or_not_playable"})
		return
	}
	if err != nil {
		r.logger.Error("load owner audio metadata failed", "error", err, "audio_id", audioID)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_prepare_audio_playback"})
		return
	}
	signedURL, err := r.audioStorage.CreateSignedDownload(ctx, objectKey, 300)
	if err != nil {
		r.logger.Error("create owner audio playback URL failed", "error", err, "audio_id", audioID)
		writeJSON(w, http.StatusBadGateway, map[string]string{"error":"could_not_prepare_audio_playback"})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"audio_url":signedURL, "duration_ms":durationMS, "expires_in":300})
}

type audioSegmentRequest struct {
	SegmentIndex int `json:"segment_index"`
	StartMS int `json:"start_ms"`
	EndMS int `json:"end_ms"`
	Text string `json:"text"`
	LanguageCode string `json:"language_code"`
	ItemID string `json:"item_id"`
}

type replaceAudioSegmentsRequest struct {
	Segments []audioSegmentRequest `json:"segments"`
}

func (r *Router) listMyAudioSegments(w http.ResponseWriter, req *http.Request) {
	audioID := strings.TrimSpace(req.PathValue("audioID"))
	if !validUUID(audioID) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"valid_audio_id_required"})
		return
	}
	identity, ok := auth.IdentityFromContext(req.Context())
	if !ok {
		writeJSON(w, http.StatusUnauthorized, map[string]string{"error":"authentication_required"})
		return
	}
	ctx, cancel := context.WithTimeout(req.Context(), 5*time.Second)
	defer cancel()
	profileResult, err := r.profiles.ResolveOrCreate(ctx, identity)
	if errors.Is(err, profile.ErrAccountUnavailable) {
		writeJSON(w, http.StatusForbidden, map[string]string{"error":"account_unavailable"})
		return
	}
	if err != nil {
		r.logger.Error("resolve audio alignment author failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_load_audio_alignment"})
		return
	}
	segments, err := r.consents.ListAudioSegments(ctx, profileResult.ID, audioID)
	if errors.Is(err, contribution.ErrAudioAlignmentNotAllowed) {
		writeJSON(w, http.StatusNotFound, map[string]string{"error":"audio_not_found"})
		return
	}
	if err != nil {
		r.logger.Error("list audio alignment failed", "error", err, "audio_id", audioID)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_load_audio_alignment"})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"segments":segments})
}

func (r *Router) replaceMyAudioSegments(w http.ResponseWriter, req *http.Request) {
	audioID := strings.TrimSpace(req.PathValue("audioID"))
	if !validUUID(audioID) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"valid_audio_id_required"})
		return
	}
	req.Body = http.MaxBytesReader(w, req.Body, 512*1024)
	decoder := json.NewDecoder(req.Body)
	decoder.DisallowUnknownFields()
	var body replaceAudioSegmentsRequest
	if err := decoder.Decode(&body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_audio_alignment_payload"})
		return
	}
	var extra any
	if err := decoder.Decode(&extra); err != io.EOF {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_audio_alignment_payload"})
		return
	}
	if len(body.Segments) == 0 || len(body.Segments) > 300 {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_audio_alignment_payload"})
		return
	}
	segments := make([]contribution.AudioSegmentInput, 0, len(body.Segments))
	for _, segment := range body.Segments {
		segment.LanguageCode = strings.TrimSpace(segment.LanguageCode)
		segment.ItemID = strings.TrimSpace(segment.ItemID)
		if !validLanguageCode(segment.LanguageCode) || (segment.ItemID != "" && !validUUID(segment.ItemID)) {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_audio_alignment_payload"})
			return
		}
		segments = append(segments, contribution.AudioSegmentInput{
			SegmentIndex:segment.SegmentIndex, StartMS:segment.StartMS, EndMS:segment.EndMS,
			Text:segment.Text, LanguageCode:segment.LanguageCode, ItemID:segment.ItemID,
		})
	}
	identity, ok := auth.IdentityFromContext(req.Context())
	if !ok {
		writeJSON(w, http.StatusUnauthorized, map[string]string{"error":"authentication_required"})
		return
	}
	ctx, cancel := context.WithTimeout(req.Context(), 12*time.Second)
	defer cancel()
	profileResult, err := r.profiles.ResolveOrCreate(ctx, identity)
	if errors.Is(err, profile.ErrAccountUnavailable) {
		writeJSON(w, http.StatusForbidden, map[string]string{"error":"account_unavailable"})
		return
	}
	if err != nil {
		r.logger.Error("resolve audio alignment author failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_save_audio_alignment"})
		return
	}
	result, err := r.consents.ReplaceAudioSegments(ctx, profileResult.ID, audioID, segments)
	switch {
	case errors.Is(err, contribution.ErrInvalidAudioAlignment):
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_audio_alignment"})
	case errors.Is(err, contribution.ErrAudioAlignmentNotAllowed):
		writeJSON(w, http.StatusNotFound, map[string]string{"error":"audio_not_found_or_not_editable"})
	case err != nil:
		r.logger.Error("replace audio alignment failed", "error", err, "audio_id", audioID)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_save_audio_alignment"})
	default:
		writeJSON(w, http.StatusOK, map[string]any{"segments":result, "status":"text_aligned"})
	}
}

type audioUploadRequest struct {
	UploadID string `json:"upload_id"`
	LanguageCode string `json:"language_code"`
	SourceText string `json:"source_text"`
	TargetText string `json:"target_text"`
	ContextNote string `json:"context_note"`
	MimeType string `json:"mime_type"`
	FileSizeBytes int64 `json:"file_size_bytes"`
	DurationMS int `json:"duration_ms"`
	SampleRateHz int `json:"sample_rate_hz"`
	Channels int `json:"channels"`
	ChecksumSHA256 string `json:"checksum_sha256"`
}

func (r *Router) createAudioUpload(w http.ResponseWriter, req *http.Request) {
	if r.audioStorage == nil {
		writeJSON(w, http.StatusServiceUnavailable, map[string]string{"error":"audio_storage_not_configured"})
		return
	}
	req.Body = http.MaxBytesReader(w, req.Body, 16*1024)
	decoder := json.NewDecoder(req.Body)
	decoder.DisallowUnknownFields()
	var body audioUploadRequest
	if err := decoder.Decode(&body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_audio_upload_payload"})
		return
	}
	var extra any
	if err := decoder.Decode(&extra); err != io.EOF {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_audio_upload_payload"})
		return
	}
	if !validUUID(body.UploadID) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"valid_upload_id_required"})
		return
	}
	identity, ok := auth.IdentityFromContext(req.Context())
	if !ok {
		writeJSON(w, http.StatusUnauthorized, map[string]string{"error":"authentication_required"})
		return
	}
	ctx, cancel := context.WithTimeout(req.Context(), 12*time.Second)
	defer cancel()
	profileResult, err := r.profiles.ResolveOrCreate(ctx, identity)
	if errors.Is(err, profile.ErrAccountUnavailable) {
		writeJSON(w, http.StatusForbidden, map[string]string{"error":"account_unavailable"})
		return
	}
	if err != nil {
		r.logger.Error("resolve audio contributor profile failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_prepare_audio_upload"})
		return
	}
	upload, err := r.consents.CreateAudioUpload(ctx, profileResult.ID, contribution.AudioUploadInput{
		UploadID:body.UploadID, LanguageCode:body.LanguageCode,
		SourceText:body.SourceText, TargetText:body.TargetText, ContextNote:body.ContextNote,
		MimeType:body.MimeType, FileSizeBytes:body.FileSizeBytes,
		DurationMS:body.DurationMS, SampleRateHz:body.SampleRateHz,
		Channels:body.Channels, ChecksumSHA256:body.ChecksumSHA256,
	})
	if errors.Is(err, contribution.ErrInvalidAudioUpload) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_audio_upload_metadata"})
		return
	}
	if errors.Is(err, contribution.ErrAudioUploadConflict) {
		writeJSON(w, http.StatusConflict, map[string]string{"error":"audio_upload_id_conflict"})
		return
	}
	if err != nil {
		r.logger.Error("create audio upload record failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_prepare_audio_upload"})
		return
	}
	exists, err := r.audioStorage.ObjectExists(ctx, upload.ObjectKey)
	if err != nil {
		r.logger.Error("check existing audio object failed", "error", err)
		writeJSON(w, http.StatusBadGateway, map[string]string{"error":"could_not_check_audio_object"})
		return
	}
	if exists {
		valid, verifyErr := r.audioStorage.VerifyObject(ctx, upload.ObjectKey, body.FileSizeBytes, body.ChecksumSHA256)
		if verifyErr != nil {
			r.logger.Error("verify existing audio object failed", "error", verifyErr)
			writeJSON(w, http.StatusBadGateway, map[string]string{"error":"could_not_verify_audio_object"})
			return
		}
		if !valid {
			writeJSON(w, http.StatusConflict, map[string]string{"error":"existing_audio_object_integrity_mismatch"})
			return
		}
		completed, completeErr := r.consents.CompleteAudioUpload(ctx, profileResult.ID, upload.UploadID)
		if completeErr != nil {
			r.logger.Error("complete recovered audio upload failed", "error", completeErr)
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_complete_audio_upload"})
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{
			"upload_id":upload.UploadID, "audio_contribution_id":completed.AudioContributionID,
			"status":completed.Status, "already_uploaded":true, "upload_url":"",
			"content_type":body.MimeType,
		})
		return
	}
	if resumableStorage, ok := r.audioStorage.(ResumableAudioStorage); ok {
		ticket, ticketErr := resumableStorage.CreateSignedResumableUpload(ctx, upload.ObjectKey, body.MimeType)
		if ticketErr != nil {
			r.logger.Error("create signed resumable audio upload failed", "error", ticketErr)
			writeJSON(w, http.StatusBadGateway, map[string]string{"error":"could_not_create_upload_url"})
			return
		}
		writeJSON(w, http.StatusCreated, map[string]any{
			"upload_id":upload.UploadID, "audio_contribution_id":upload.ID,
			"object_key":upload.ObjectKey, "status":upload.Status, "upload_url":ticket.UploadURL,
			"tus_endpoint":ticket.Endpoint, "upload_token":ticket.Token,
			"bucket_name":ticket.Bucket, "object_name":ticket.ObjectName,
			"already_uploaded":false, "method":"TUS", "content_type":body.MimeType,
		})
		return
	}
	signedURL, err := r.audioStorage.CreateSignedUpload(ctx, upload.ObjectKey, body.MimeType)
	if err != nil {
		r.logger.Error("create signed audio upload URL failed", "error", err)
		writeJSON(w, http.StatusBadGateway, map[string]string{"error":"could_not_create_upload_url"})
		return
	}
	writeJSON(w, http.StatusCreated, map[string]any{
		"upload_id":upload.UploadID, "audio_contribution_id":upload.ID,
		"object_key":upload.ObjectKey, "status":upload.Status, "upload_url":signedURL,
		"already_uploaded":false, "method":"PUT", "content_type":body.MimeType,
	})
}

func (r *Router) completeAudioUpload(w http.ResponseWriter, req *http.Request) {
	if r.audioStorage == nil {
		writeJSON(w, http.StatusServiceUnavailable, map[string]string{"error":"audio_storage_not_configured"})
		return
	}
	uploadID := strings.TrimSpace(req.PathValue("uploadID"))
	if !validUUID(uploadID) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"valid_upload_id_required"})
		return
	}
	identity, ok := auth.IdentityFromContext(req.Context())
	if !ok {
		writeJSON(w, http.StatusUnauthorized, map[string]string{"error":"authentication_required"})
		return
	}
	ctx, cancel := context.WithTimeout(req.Context(), 12*time.Second)
	defer cancel()
	profileResult, err := r.profiles.ResolveOrCreate(ctx, identity)
	if errors.Is(err, profile.ErrAccountUnavailable) {
		writeJSON(w, http.StatusForbidden, map[string]string{"error":"account_unavailable"})
		return
	}
	if err != nil {
		r.logger.Error("resolve audio contributor profile failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_complete_audio_upload"})
		return
	}
	metadata, err := r.consents.AudioObjectMetadata(ctx, profileResult.ID, uploadID)
	if errors.Is(err, contribution.ErrAudioUploadNotFound) {
		writeJSON(w, http.StatusNotFound, map[string]string{"error":"audio_upload_not_found"})
		return
	}
	if err != nil {
		r.logger.Error("resolve audio object metadata failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_complete_audio_upload"})
		return
	}
	exists, err := r.audioStorage.VerifyObject(ctx, metadata.ObjectKey, metadata.FileSizeBytes, metadata.ChecksumSHA256)
	if err != nil {
		r.logger.Error("verify uploaded audio object failed", "error", err)
		writeJSON(w, http.StatusBadGateway, map[string]string{"error":"could_not_verify_audio_object"})
		return
	}
	if !exists {
		writeJSON(w, http.StatusConflict, map[string]string{"error":"audio_object_missing_or_integrity_mismatch"})
		return
	}
	result, err := r.consents.CompleteAudioUpload(ctx, profileResult.ID, uploadID)
	if errors.Is(err, contribution.ErrAudioUploadNotFound) {
		writeJSON(w, http.StatusNotFound, map[string]string{"error":"audio_upload_not_found"})
		return
	}
	if errors.Is(err, contribution.ErrAudioUploadConflict) {
		writeJSON(w, http.StatusConflict, map[string]string{"error":"audio_upload_not_completable"})
		return
	}
	if err != nil {
		r.logger.Error("complete audio upload failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_complete_audio_upload"})
		return
	}
	writeJSON(w, http.StatusOK, result)
}

type consentRequest struct {
	Status string `json:"status"`
	ConsentTextVersion string `json:"consent_text_version"`
}

func (r *Router) authenticatedProfile(req *http.Request) (profile.Profile, error) {
	identity, ok := auth.IdentityFromContext(req.Context())
	if !ok { return profile.Profile{}, errors.New("authentication_required") }
	ctx, cancel := context.WithTimeout(req.Context(), 5*time.Second)
	defer cancel()
	return r.profiles.ResolveOrCreate(ctx, identity)
}

func (r *Router) listMyConsents(w http.ResponseWriter, req *http.Request) {
	ctx, cancel := context.WithTimeout(req.Context(), 5*time.Second)
	defer cancel()
	identity, ok := auth.IdentityFromContext(req.Context())
	if !ok { writeJSON(w, http.StatusUnauthorized, map[string]string{"error":"authentication_required"}); return }
	profileResult, err := r.profiles.ResolveOrCreate(ctx, identity)
	if errors.Is(err, profile.ErrAccountUnavailable) { writeJSON(w, http.StatusForbidden, map[string]string{"error":"account_unavailable"}); return }
	if err != nil { r.logger.Error("resolve profile for consent list failed", "error", err); writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_load_consents"}); return }
	items, err := r.consents.ListConsents(ctx, profileResult.ID)
	if err != nil { r.logger.Error("list speaker consents failed", "error", err); writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_list_consents"}); return }
	writeJSON(w, http.StatusOK, map[string]any{"consents":items})
}

func (r *Router) updateMyConsent(w http.ResponseWriter, req *http.Request) {
	purpose := strings.TrimSpace(req.PathValue("purpose"))
	if _, ok := map[string]bool{
		"community_playback":true, "research":true,
		"model_training":true, "public_distribution":true,
	}[purpose]; !ok {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_consent_purpose"})
		return
	}
	req.Body = http.MaxBytesReader(w, req.Body, 4096)
	decoder := json.NewDecoder(req.Body)
	decoder.DisallowUnknownFields()
	var body consentRequest
	if err := decoder.Decode(&body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_consent_payload"})
		return
	}
	var extra any
	if err := decoder.Decode(&extra); err != nil && !errors.Is(err, io.EOF) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_consent_payload"})
		return
	} else if err == nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_consent_payload"})
		return
	}
	if (body.Status != "granted" && body.Status != "withdrawn") ||
		strings.TrimSpace(body.ConsentTextVersion) == "" || len(body.ConsentTextVersion) > 64 {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_consent_payload"})
		return
	}
	identity, ok := auth.IdentityFromContext(req.Context())
	if !ok { writeJSON(w, http.StatusUnauthorized, map[string]string{"error":"authentication_required"}); return }
	ctx, cancel := context.WithTimeout(req.Context(), 5*time.Second)
	defer cancel()
	profileResult, err := r.profiles.ResolveOrCreate(ctx, identity)
	if errors.Is(err, profile.ErrAccountUnavailable) { writeJSON(w, http.StatusForbidden, map[string]string{"error":"account_unavailable"}); return }
	if err != nil { r.logger.Error("resolve profile for consent update failed", "error", err); writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_update_consent"}); return }
	result, err := r.consents.SetConsent(ctx, profileResult.ID, purpose, body.Status, body.ConsentTextVersion)
	if errors.Is(err, contribution.ErrInvalidConsent) { writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_consent_payload"}); return }
	if err != nil { r.logger.Error("update speaker consent failed", "error", err); writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_update_consent"}); return }
	writeJSON(w, http.StatusOK, result)
}

type reviewVoteRequest struct {
	Decision string `json:"decision"`
	Comment string `json:"comment"`
}

func (r *Router) listReviewTasks(w http.ResponseWriter, req *http.Request) {
	identity, ok := auth.IdentityFromContext(req.Context())
	if !ok { writeJSON(w, http.StatusUnauthorized, map[string]string{"error":"authentication_required"}); return }
	ctx, cancel := context.WithTimeout(req.Context(), 5*time.Second)
	defer cancel()
	profileResult, err := r.profiles.ResolveOrCreate(ctx, identity)
	if errors.Is(err, profile.ErrAccountUnavailable) { writeJSON(w, http.StatusForbidden, map[string]string{"error":"account_unavailable"}); return }
	if err != nil { r.logger.Error("resolve reviewer profile failed", "error", err); writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_load_review_queue"}); return }
	limit := 30
	if raw := req.URL.Query().Get("limit"); raw != "" {
		parsed, parseErr := strconv.Atoi(raw)
		if parseErr != nil || parsed < 1 || parsed > 50 { writeJSON(w, http.StatusBadRequest, map[string]string{"error":"limit_must_be_between_1_and_50"}); return }
		limit = parsed
	}
	tasks, err := r.consents.ListReviewTasks(ctx, profileResult.ID, limit)
	if err != nil { r.logger.Error("list review tasks failed", "error", err); writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_load_review_queue"}); return }
	writeJSON(w, http.StatusOK, map[string]any{"tasks":tasks})
}

// getReviewAudioURL grants access only to a reviewer who is not the author
// and only while the speaker's latest community-playback consent is granted.
// The private Storage URL expires after five minutes and is never persisted.
func (r *Router) getReviewAudioURL(w http.ResponseWriter, req *http.Request) {
	if r.audioStorage == nil {
		writeJSON(w, http.StatusServiceUnavailable, map[string]string{"error":"audio_storage_not_configured"})
		return
	}
	downloadStorage, ok := r.audioStorage.(interface {
		CreateSignedDownload(context.Context, string, int) (string, error)
	})
	if !ok {
		writeJSON(w, http.StatusServiceUnavailable, map[string]string{"error":"audio_playback_not_configured"})
		return
	}
	taskID := strings.TrimSpace(req.PathValue("id"))
	if !validUUID(taskID) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"valid_review_task_id_required"})
		return
	}
	identity, ok := auth.IdentityFromContext(req.Context())
	if !ok {
		writeJSON(w, http.StatusUnauthorized, map[string]string{"error":"authentication_required"})
		return
	}
	ctx, cancel := context.WithTimeout(req.Context(), 8*time.Second)
	defer cancel()
	profileResult, err := r.profiles.ResolveOrCreate(ctx, identity)
	if errors.Is(err, profile.ErrAccountUnavailable) {
		writeJSON(w, http.StatusForbidden, map[string]string{"error":"account_unavailable"})
		return
	}
	if err != nil {
		r.logger.Error("resolve reviewer profile for audio playback failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_authorize_audio_playback"})
		return
	}
	var objectKey string
	err = r.db.QueryRow(ctx, `
		SELECT ac.object_key
		FROM review_tasks rt
		JOIN audio_contributions ac ON ac.id = rt.audio_contribution_id
		JOIN LATERAL (
			SELECT sc.status
			FROM speaker_consents sc
			WHERE sc.speaker_id = ac.speaker_id
				AND sc.purpose = 'community_playback'
			ORDER BY sc.created_at DESC, sc.id DESC
			LIMIT 1
		) consent ON consent.status = 'granted'
		WHERE rt.id = $1::uuid
			AND rt.contributor_id <> $2::uuid
			AND rt.status IN ('open', 'in_progress')
			AND (rt.due_at IS NULL OR rt.due_at > now())
			AND NOT EXISTS (
				SELECT 1 FROM review_votes rv
				WHERE rv.task_id = rt.id AND rv.reviewer_id = $2::uuid
			)
	`, taskID, profileResult.ID).Scan(&objectKey)
	if errors.Is(err, pgx.ErrNoRows) {
		writeJSON(w, http.StatusNotFound, map[string]string{"error":"review_audio_not_available"})
		return
	}
	if err != nil {
		r.logger.Error("authorize review audio playback failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_authorize_audio_playback"})
		return
	}
	const expiresInSeconds = 300
	signedURL, err := downloadStorage.CreateSignedDownload(ctx, objectKey, expiresInSeconds)
	if err != nil {
		r.logger.Error("create signed review audio URL failed", "error", err)
		writeJSON(w, http.StatusBadGateway, map[string]string{"error":"could_not_prepare_audio_playback"})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"audio_url":signedURL,
		"expires_in_seconds":expiresInSeconds,
	})
}

func (r *Router) submitReviewVote(w http.ResponseWriter, req *http.Request) {
	taskID := strings.TrimSpace(req.PathValue("id"))
	if !validUUID(taskID) { writeJSON(w, http.StatusBadRequest, map[string]string{"error":"valid_review_task_id_required"}); return }
	req.Body = http.MaxBytesReader(w, req.Body, 8192)
	decoder := json.NewDecoder(req.Body)
	decoder.DisallowUnknownFields()
	var body reviewVoteRequest
	if err := decoder.Decode(&body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_review_vote_payload"})
		return
	}
	var extra any
	if err := decoder.Decode(&extra); err != nil && !errors.Is(err, io.EOF) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_review_vote_payload"})
		return
	} else if err == nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_review_vote_payload"})
		return
	}
	if (body.Decision != "approve" && body.Decision != "reject" && body.Decision != "needs_revision") ||
		len(strings.TrimSpace(body.Comment)) > 1000 {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_review_vote_payload"})
		return
	}
	identity, ok := auth.IdentityFromContext(req.Context())
	if !ok { writeJSON(w, http.StatusUnauthorized, map[string]string{"error":"authentication_required"}); return }
	ctx, cancel := context.WithTimeout(req.Context(), 5*time.Second)
	defer cancel()
	profileResult, err := r.profiles.ResolveOrCreate(ctx, identity)
	if errors.Is(err, profile.ErrAccountUnavailable) { writeJSON(w, http.StatusForbidden, map[string]string{"error":"account_unavailable"}); return }
	if err != nil { r.logger.Error("resolve reviewer profile failed", "error", err); writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_submit_review_vote"}); return }
	result, err := r.consents.SubmitReviewVote(ctx, profileResult.ID, taskID, body.Decision, body.Comment)
	switch {
	case errors.Is(err, contribution.ErrReviewTaskNotFound):
		writeJSON(w, http.StatusNotFound, map[string]string{"error":"review_task_not_found"})
	case errors.Is(err, contribution.ErrReviewTaskClosed):
		writeJSON(w, http.StatusConflict, map[string]string{"error":"review_task_closed"})
	case errors.Is(err, contribution.ErrSelfReview):
		writeJSON(w, http.StatusForbidden, map[string]string{"error":"self_review_forbidden"})
	case errors.Is(err, contribution.ErrAlreadyVoted):
		writeJSON(w, http.StatusConflict, map[string]string{"error":"review_vote_already_submitted"})
	case errors.Is(err, contribution.ErrInvalidReviewVote):
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_review_vote_payload"})
	case err != nil:
		r.logger.Error("submit review vote failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_submit_review_vote"})
	default:
		writeJSON(w, http.StatusOK, result)
	}
}



type contributionCorrectionRequest struct {
	Text string `json:"text"`
	ConfidenceNote string `json:"confidence_note"`
}

func (r *Router) correctMyContribution(w http.ResponseWriter, req *http.Request) {
	translationID := strings.TrimSpace(req.PathValue("id"))
	if !validUUID(translationID) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"valid_translation_id_required"})
		return
	}
	req.Body = http.MaxBytesReader(w, req.Body, 4096)
	decoder := json.NewDecoder(req.Body)
	decoder.DisallowUnknownFields()
	var body contributionCorrectionRequest
	if err := decoder.Decode(&body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_correction_payload"})
		return
	}
	var extra any
	if err := decoder.Decode(&extra); err != io.EOF {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_correction_payload"})
		return
	}
	body.Text = strings.TrimSpace(body.Text)
	body.ConfidenceNote = strings.TrimSpace(body.ConfidenceNote)
	if body.Text == "" || len(body.Text) > 1000 || len(body.ConfidenceNote) > 500 {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_correction_payload"})
		return
	}
	identity, ok := auth.IdentityFromContext(req.Context())
	if !ok {
		writeJSON(w, http.StatusUnauthorized, map[string]string{"error":"authentication_required"})
		return
	}
	ctx, cancel := context.WithTimeout(req.Context(), 8*time.Second)
	defer cancel()
	profileResult, err := r.profiles.ResolveOrCreate(ctx, identity)
	if errors.Is(err, profile.ErrAccountUnavailable) {
		writeJSON(w, http.StatusForbidden, map[string]string{"error":"account_unavailable"})
		return
	}
	if err != nil {
		r.logger.Error("resolve correction author profile failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_correct_contribution"})
		return
	}
	result, err := r.consents.CorrectContribution(ctx, profileResult.ID, translationID, contribution.ContributionCorrectionInput{
		Text:body.Text, ConfidenceNote:body.ConfidenceNote,
	})
	switch {
	case errors.Is(err, contribution.ErrInvalidCorrection):
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_correction_payload"})
	case errors.Is(err, contribution.ErrCorrectionNotAllowed):
		writeJSON(w, http.StatusConflict, map[string]string{"error":"contribution_not_awaiting_correction"})
	case err != nil:
		r.logger.Error("correct contribution failed", "error", err, "translation_id", translationID)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_correct_contribution"})
	default:
		writeJSON(w, http.StatusCreated, result)
	}
}

func (r *Router) listMyContributions(w http.ResponseWriter, req *http.Request) {
	limit := 30
	if raw := req.URL.Query().Get("limit"); raw != "" {
		parsed, err := strconv.Atoi(raw)
		if err != nil || parsed < 1 || parsed > 100 {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error":"limit_must_be_between_1_and_100"})
			return
		}
		limit = parsed
	}
	identity, ok := auth.IdentityFromContext(req.Context())
	if !ok {
		writeJSON(w, http.StatusUnauthorized, map[string]string{"error":"authentication_required"})
		return
	}
	ctx, cancel := context.WithTimeout(req.Context(), 5*time.Second)
	defer cancel()
	profileResult, err := r.profiles.ResolveOrCreate(ctx, identity)
	if errors.Is(err, profile.ErrAccountUnavailable) {
		writeJSON(w, http.StatusForbidden, map[string]string{"error":"account_unavailable"})
		return
	}
	if err != nil {
		r.logger.Error("resolve contribution history profile failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_load_contribution_history"})
		return
	}
	items, err := r.consents.ListMyContributions(ctx, profileResult.ID, limit)
	if err != nil {
		r.logger.Error("list contributor history failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_load_contribution_history"})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"contributions":items})
}

type lexicalContributionRequest struct {
	RequestID string `json:"request_id"`
	SourceLanguageCode string `json:"source_language_code"`
	TargetLanguageCode string `json:"target_language_code"`
	SourceText string `json:"source_text"`
	TargetText string `json:"target_text"`
	ContextNote string `json:"context_note"`
	ExampleSource string `json:"example_source"`
	ExampleTarget string `json:"example_target"`
}

func (r *Router) submitLexicalContribution(w http.ResponseWriter, req *http.Request) {
	req.Body = http.MaxBytesReader(w, req.Body, 8*1024)
	decoder := json.NewDecoder(req.Body)
	decoder.DisallowUnknownFields()
	var body lexicalContributionRequest
	if err := decoder.Decode(&body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_lexical_contribution_payload"})
		return
	}
	var extra any
	if err := decoder.Decode(&extra); err != io.EOF {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_lexical_contribution_payload"})
		return
	}
	if !validUUID(strings.TrimSpace(body.RequestID)) ||
		!validLanguageCode(strings.TrimSpace(body.SourceLanguageCode)) ||
		!validLanguageCode(strings.TrimSpace(body.TargetLanguageCode)) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_lexical_contribution_payload"})
		return
	}
	identity, ok := auth.IdentityFromContext(req.Context())
	if !ok {
		writeJSON(w, http.StatusUnauthorized, map[string]string{"error":"authentication_required"})
		return
	}
	ctx, cancel := context.WithTimeout(req.Context(), 10*time.Second)
	defer cancel()
	profileResult, err := r.profiles.ResolveOrCreate(ctx, identity)
	if errors.Is(err, profile.ErrAccountUnavailable) {
		writeJSON(w, http.StatusForbidden, map[string]string{"error":"account_unavailable"})
		return
	}
	if err != nil {
		r.logger.Error("resolve lexical contributor profile failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_submit_lexical_contribution"})
		return
	}
	result, err := r.consents.SubmitLexicalContribution(ctx, profileResult.ID, contribution.LexicalContributionInput{
		RequestID:strings.TrimSpace(body.RequestID),
		SourceLanguageCode:strings.TrimSpace(body.SourceLanguageCode),
		TargetLanguageCode:strings.TrimSpace(body.TargetLanguageCode),
		SourceText:body.SourceText, TargetText:body.TargetText,
		ContextNote:body.ContextNote, ExampleSource:body.ExampleSource, ExampleTarget:body.ExampleTarget,
	})
	switch {
	case errors.Is(err, contribution.ErrInvalidLexicalContribution):
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_lexical_contribution_payload"})
	case errors.Is(err, contribution.ErrSourceLanguageUnavailable):
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"source_language_unavailable"})
	case errors.Is(err, contribution.ErrLanguageUnavailable):
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"target_language_unavailable"})
	case err != nil:
		r.logger.Error("submit lexical contribution failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_submit_lexical_contribution"})
	default:
		status := http.StatusCreated
		if result.Reused { status = http.StatusOK }
		writeJSON(w, status, result)
	}
}

type translationSubmissionRequest struct {
	ItemID string `json:"item_id"`
	LanguageCode string `json:"language_code"`
	Text string `json:"text"`
	DialectID string `json:"dialect_id"`
	OrthographyID string `json:"orthography_id"`
	ConfidenceNote string `json:"confidence_note"`
}

func (r *Router) submitTranslation(w http.ResponseWriter, req *http.Request) {
	req.Body = http.MaxBytesReader(w, req.Body, 8192)
	decoder := json.NewDecoder(req.Body)
	decoder.DisallowUnknownFields()
	var body translationSubmissionRequest
	if err := decoder.Decode(&body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_translation_payload"})
		return
	}
	var extra any
	if err := decoder.Decode(&extra); err != nil && !errors.Is(err, io.EOF) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_translation_payload"})
		return
	} else if err == nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_translation_payload"})
		return
	}
	body.ItemID = strings.TrimSpace(body.ItemID)
	body.LanguageCode = strings.TrimSpace(body.LanguageCode)
	if !validUUID(body.ItemID) || !validLanguageCode(body.LanguageCode) ||
		len(strings.TrimSpace(body.Text)) == 0 || len(strings.TrimSpace(body.Text)) > 1000 ||
		len(strings.TrimSpace(body.ConfidenceNote)) > 500 ||
		(body.DialectID != "" && !validUUID(body.DialectID)) ||
		(body.OrthographyID != "" && !validUUID(body.OrthographyID)) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_translation_payload"})
		return
	}
	identity, ok := auth.IdentityFromContext(req.Context())
	if !ok { writeJSON(w, http.StatusUnauthorized, map[string]string{"error":"authentication_required"}); return }
	ctx, cancel := context.WithTimeout(req.Context(), 8*time.Second)
	defer cancel()
	profileResult, err := r.profiles.ResolveOrCreate(ctx, identity)
	if errors.Is(err, profile.ErrAccountUnavailable) { writeJSON(w, http.StatusForbidden, map[string]string{"error":"account_unavailable"}); return }
	if err != nil { r.logger.Error("resolve contributor profile failed", "error", err); writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_submit_translation"}); return }
	result, err := r.consents.SubmitTranslation(ctx, profileResult.ID, contribution.TranslationInput{
		ItemID:body.ItemID, LanguageCode:body.LanguageCode, Text:body.Text,
		DialectID:body.DialectID, OrthographyID:body.OrthographyID,
		ConfidenceNote:body.ConfidenceNote,
	})
	switch {
	case errors.Is(err, contribution.ErrInvalidTranslation):
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_translation_payload"})
	case errors.Is(err, contribution.ErrTargetItemUnavailable):
		writeJSON(w, http.StatusNotFound, map[string]string{"error":"target_item_not_found"})
	case errors.Is(err, contribution.ErrLanguageUnavailable):
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"target_language_unavailable"})
	case errors.Is(err, contribution.ErrDialectUnavailable):
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"dialect_not_in_target_language"})
	case errors.Is(err, contribution.ErrOrthographyUnavailable):
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"orthography_not_in_target_language"})
	case err != nil:
		r.logger.Error("submit translation failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_submit_translation"})
	default:
		writeJSON(w, http.StatusCreated, result)
	}
}

func (r *Router) listLanguages(w http.ResponseWriter, req *http.Request) {
	if r.corpus == nil { writeJSON(w, http.StatusServiceUnavailable, map[string]string{"error":"database_unavailable"}); return }
	ctx, cancel := context.WithTimeout(req.Context(), 4*time.Second); defer cancel()
	languages, err := r.corpus.ListLanguages(ctx)
	if err != nil { r.logger.Error("list languages failed", "error", err); writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_list_languages"}); return }
	writeJSON(w, http.StatusOK, languages)
}
func (r *Router) listItems(w http.ResponseWriter, req *http.Request) {
	if r.corpus == nil { writeJSON(w, http.StatusServiceUnavailable, map[string]string{"error":"database_unavailable"}); return }
	languageCode := strings.TrimSpace(req.URL.Query().Get("language_code"))
	if !validLanguageCode(languageCode) { writeJSON(w, http.StatusBadRequest, map[string]string{"error":"valid_language_code_required"}); return }
	query := strings.TrimSpace(req.URL.Query().Get("q"))
	if len(query) > 120 { writeJSON(w, http.StatusBadRequest, map[string]string{"error":"search_query_too_long"}); return }
	limit := 50
	if rawLimit := req.URL.Query().Get("limit"); rawLimit != "" {
		parsed, err := strconv.Atoi(rawLimit)
		if err != nil || parsed < 1 || parsed > 100 { writeJSON(w, http.StatusBadRequest, map[string]string{"error":"limit_must_be_between_1_and_100"}); return }
		limit = parsed
	}
	ctx, cancel := context.WithTimeout(req.Context(), 4*time.Second); defer cancel()
	items, err := r.corpus.ListItems(ctx, languageCode, query, limit)
	if err != nil { r.logger.Error("list corpus items failed", "error", err, "language_code", languageCode); writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_list_items"}); return }
	writeJSON(w, http.StatusOK, items)
}


func (r *Router) listLearningUnits(w http.ResponseWriter, req *http.Request) {
	if r.learning == nil {
		writeJSON(w, http.StatusServiceUnavailable, map[string]string{"error":"database_unavailable"})
		return
	}
	values := req.URL.Query()
	languageCode := strings.TrimSpace(values.Get("language_code"))
	unitType := strings.TrimSpace(values.Get("type"))
	level := strings.TrimSpace(values.Get("level"))
	if !validLanguageCode(languageCode) || !validLearningUnitType(unitType) || !validLearningLevel(level) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_learning_filters"})
		return
	}
	ctx, cancel := context.WithTimeout(req.Context(), 5*time.Second)
	defer cancel()
	units, err := r.learning.ListUnits(ctx, languageCode, unitType, level)
	if err != nil {
		r.logger.Error("list published learning units failed", "error", err, "language_code", languageCode)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_list_learning_units"})
		return
	}
	writeJSON(w, http.StatusOK, units)
}

func (r *Router) getLearningUnit(w http.ResponseWriter, req *http.Request) {
	if r.learning == nil {
		writeJSON(w, http.StatusServiceUnavailable, map[string]string{"error":"database_unavailable"})
		return
	}
	languageCode := strings.TrimSpace(req.URL.Query().Get("language_code"))
	slug := strings.TrimSpace(req.PathValue("slug"))
	if !validLanguageCode(languageCode) || !validLearningSlug(slug) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_learning_resource"})
		return
	}
	ctx, cancel := context.WithTimeout(req.Context(), 5*time.Second)
	defer cancel()
	unit, err := r.learning.GetUnit(ctx, languageCode, slug)
	if errors.Is(err, learning.ErrNotFound) {
		writeJSON(w, http.StatusNotFound, map[string]string{"error":"learning_resource_not_found"})
		return
	}
	if err != nil {
		r.logger.Error("get published learning unit failed", "error", err, "language_code", languageCode, "slug", slug)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_load_learning_unit"})
		return
	}
	writeJSON(w, http.StatusOK, unit)
}

func (r *Router) getLearningReference(w http.ResponseWriter, req *http.Request) {
	if r.learning == nil {
		writeJSON(w, http.StatusServiceUnavailable, map[string]string{"error":"database_unavailable"})
		return
	}
	languageCode := strings.TrimSpace(req.URL.Query().Get("language_code"))
	if !validLanguageCode(languageCode) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"valid_language_code_required"})
		return
	}
	ctx, cancel := context.WithTimeout(req.Context(), 5*time.Second)
	defer cancel()
	reference, err := r.learning.GetReference(ctx, languageCode)
	if err != nil {
		r.logger.Error("get published language reference failed", "error", err, "language_code", languageCode)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_load_language_reference"})
		return
	}
	writeJSON(w, http.StatusOK, reference)
}

func validLearningUnitType(value string) bool {
	if value == "" { return true }
	switch value {
	case "alphabet", "orthography", "grammar", "vocabulary", "exercise":
		return true
	default:
		return false
	}
}

func validLearningLevel(value string) bool {
	if value == "" { return true }
	switch value {
	case "beginner", "intermediate", "advanced":
		return true
	default:
		return false
	}
}

func validLearningSlug(value string) bool {
	if len(value) < 2 || len(value) > 100 { return false }
	for _, char := range value {
		if !((char >= 'a' && char <= 'z') || (char >= '0' && char <= '9') || char == '-') {
			return false
		}
	}
	return true
}

func (r *Router) listCategories(w http.ResponseWriter, req *http.Request) {
	if r.corpus == nil {
		writeJSON(w, http.StatusServiceUnavailable, map[string]string{"error":"database_unavailable"})
		return
	}
	languageCode := strings.TrimSpace(req.URL.Query().Get("language_code"))
	if !validLanguageCode(languageCode) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"valid_language_code_required"})
		return
	}
	ctx, cancel := context.WithTimeout(req.Context(), 4*time.Second)
	defer cancel()
	categories, err := r.corpus.ListCategories(ctx, languageCode)
	if err != nil {
		r.logger.Error("list corpus categories failed", "error", err, "language_code", languageCode)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_list_categories"})
		return
	}
	writeJSON(w, http.StatusOK, categories)
}

func (r *Router) listItemsPage(w http.ResponseWriter, req *http.Request) {
	if r.corpus == nil {
		writeJSON(w, http.StatusServiceUnavailable, map[string]string{"error":"database_unavailable"})
		return
	}
	values := req.URL.Query()
	languageCode := strings.TrimSpace(values.Get("language_code"))
	query := strings.TrimSpace(values.Get("q"))
	categoryID := strings.TrimSpace(values.Get("category_id"))
	itemType := strings.TrimSpace(values.Get("type"))
	cursor := strings.TrimSpace(values.Get("cursor"))
	if !validLanguageCode(languageCode) || len(query) > 120 || len(cursor) > 1024 ||
		(categoryID != "" && !validUUID(categoryID)) || !validCorpusItemType(itemType) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_corpus_filters"})
		return
	}
	limit := 30
	if raw := values.Get("limit"); raw != "" {
		parsed, err := strconv.Atoi(raw)
		if err != nil || parsed < 1 || parsed > 100 {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error":"limit_must_be_between_1_and_100"})
			return
		}
		limit = parsed
	}
	ctx, cancel := context.WithTimeout(req.Context(), 5*time.Second)
	defer cancel()
	page, err := r.corpus.ListItemsPage(ctx, languageCode, query, categoryID, itemType, cursor, limit)
	if err != nil {
		if strings.Contains(err.Error(), "invalid corpus cursor") {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_corpus_cursor"})
			return
		}
		r.logger.Error("list paginated corpus items failed", "error", err, "language_code", languageCode)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_list_items"})
		return
	}
	writeJSON(w, http.StatusOK, page)
}

func validCorpusItemType(value string) bool {
	if value == "" { return true }
	switch value {
	case "lexical_entry", "phrase", "sentence", "passage", "document",
		"proverb", "idiom", "song", "concept", "image_prompt":
		return true
	default:
		return false
	}
}

func (r *Router) getItem(w http.ResponseWriter, req *http.Request) {
	if r.corpus == nil { writeJSON(w, http.StatusServiceUnavailable, map[string]string{"error":"database_unavailable"}); return }
	id := strings.TrimSpace(req.PathValue("id"))
	if !validUUID(id) { writeJSON(w, http.StatusBadRequest, map[string]string{"error":"valid_item_id_required"}); return }
	ctx, cancel := context.WithTimeout(req.Context(), 5*time.Second); defer cancel()
	item, err := r.corpus.GetItem(ctx, id)
	if errors.Is(err, pgx.ErrNoRows) { writeJSON(w, http.StatusNotFound, map[string]string{"error":"item_not_found"}); return }
	if err != nil { r.logger.Error("get corpus item failed", "error", err, "item_id", id); writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_get_item"}); return }
	writeJSON(w, http.StatusOK, item)
}
func validUUID(value string) bool {
	if len(value) != 36 { return false }
	for index, char := range value {
		if index == 8 || index == 13 || index == 18 || index == 23 { if char != '-' { return false }; continue }
		if !((char >= '0' && char <= '9') || (char >= 'a' && char <= 'f') || (char >= 'A' && char <= 'F')) { return false }
	}
	return true
}
func validLanguageCode(code string) bool {
	if len(code) < 2 || len(code) > 16 { return false }
	for _, char := range code { if !((char >= 'a' && char <= 'z') || (char >= '0' && char <= '9') || char == '-') { return false } }
	return true
}
func writeJSON(w http.ResponseWriter, status int, value any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(value)
}
func securityHeaders(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, req *http.Request) {
		w.Header().Set("X-Content-Type-Options", "nosniff")
		w.Header().Set("X-Frame-Options", "DENY")
		w.Header().Set("Referrer-Policy", "no-referrer")
		next.ServeHTTP(w, req)
	})
}
func requestLogger(logger *slog.Logger, next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, req *http.Request) {
		start := time.Now()
		next.ServeHTTP(w, req)
		logger.Info("http request", "method", req.Method, "path", req.URL.Path, "duration_ms", time.Since(start).Milliseconds())
	})
}
