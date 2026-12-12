package httpapi

import (
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"strings"
	"time"

	"hlang/backend/api/internal/contribution"
)

type mediaAssetRequest struct {
	LinguisticItemID string `json:"linguistic_item_id"`
	OralTraditionID string `json:"oral_tradition_id"`
	SpeakerID string `json:"speaker_id"`
	MimeType string `json:"mime_type"`
	FileSizeBytes int64 `json:"file_size_bytes"`
	ChecksumSHA256 string `json:"checksum_sha256"`
	SourceType string `json:"source_type"`
	SourceURL string `json:"source_url"`
	CreatorName string `json:"creator_name"`
	LicenseCode string `json:"license_code"`
	RightsEvidence string `json:"rights_evidence"`
	RightsConfirmed bool `json:"rights_confirmed"`
	AllowedUses []string `json:"allowed_uses"`
}

func (r *Router) listMyMediaAssets(w http.ResponseWriter, req *http.Request) {
	profileResult, err := r.authenticatedProfile(req)
	if err != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "authentication_required"})
		return
	}
	ctx, cancel := contextWithTimeout(req, 8*time.Second)
	defer cancel()
	items, err := r.consents.ListMyMediaAssets(ctx, profileResult.ID, 100)
	if err != nil {
		r.logger.Error("list personal media assets failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could_not_list_media_assets"})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"assets": items})
}

func (r *Router) createMyMediaAsset(w http.ResponseWriter, req *http.Request) {
	if r.imageStorage == nil {
		writeJSON(w, http.StatusServiceUnavailable, map[string]string{"error": "image_storage_not_configured"})
		return
	}
	req.Body = http.MaxBytesReader(w, req.Body, 16*1024)
	decoder := json.NewDecoder(req.Body)
	decoder.DisallowUnknownFields()
	var body mediaAssetRequest
	if err := decoder.Decode(&body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid_media_asset_payload"})
		return
	}
	var extra any
	if err := decoder.Decode(&extra); !errors.Is(err, io.EOF) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid_media_asset_payload"})
		return
	}
	profileResult, err := r.authenticatedProfile(req)
	if err != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "authentication_required"})
		return
	}
	ctx, cancel := contextWithTimeout(req, 10*time.Second)
	defer cancel()
	asset, objectKey, err := r.consents.CreateMediaAsset(ctx, profileResult.ID, contribution.MediaAssetInput{
		LinguisticItemID: body.LinguisticItemID,
		OralTraditionID: body.OralTraditionID,
		SpeakerID: body.SpeakerID,
		MimeType: body.MimeType,
		FileSizeBytes: body.FileSizeBytes,
		ChecksumSHA256: body.ChecksumSHA256,
		SourceType: body.SourceType,
		SourceURL: body.SourceURL,
		CreatorName: body.CreatorName,
		LicenseCode: body.LicenseCode,
		RightsEvidence: body.RightsEvidence,
		RightsConfirmed: body.RightsConfirmed,
		AllowedUses: body.AllowedUses,
	})
	switch {
	case errors.Is(err, contribution.ErrInvalidMediaAsset):
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid_media_asset_payload"})
		return
	case errors.Is(err, contribution.ErrMediaAssetNotAllowed):
		writeJSON(w, http.StatusForbidden, map[string]string{"error": "media_parent_or_speaker_not_owned"})
		return
	case err != nil:
		r.logger.Error("create media asset metadata failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could_not_create_media_asset"})
		return
	}
	uploadURL, err := r.imageStorage.CreateSignedImageUpload(ctx, objectKey, body.MimeType)
	if err != nil {
		r.logger.Error("create signed image upload URL failed", "error", err)
		writeJSON(w, http.StatusBadGateway, map[string]string{"error": "could_not_prepare_image_upload"})
		return
	}
	writeJSON(w, http.StatusCreated, map[string]any{
		"asset": asset,
		"upload_url": uploadURL,
		"upload_method": "PUT",
		"expires_in": 300,
	})
}

func (r *Router) completeMyMediaAssetUpload(w http.ResponseWriter, req *http.Request) {
	if r.imageStorage == nil {
		writeJSON(w, http.StatusServiceUnavailable, map[string]string{"error": "image_storage_not_configured"})
		return
	}
	assetID := strings.TrimSpace(req.PathValue("id"))
	if !validUUID(assetID) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "valid_media_asset_id_required"})
		return
	}
	profileResult, err := r.authenticatedProfile(req)
	if err != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "authentication_required"})
		return
	}
	ctx, cancel := contextWithTimeout(req, 15*time.Second)
	defer cancel()
	metadata, err := r.consents.MediaAssetUploadMetadata(ctx, profileResult.ID, assetID)
	if errors.Is(err, contribution.ErrMediaAssetNotFound) {
		writeJSON(w, http.StatusNotFound, map[string]string{"error": "media_asset_not_found"})
		return
	}
	if err != nil {
		r.logger.Error("load media upload metadata failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could_not_verify_media_upload"})
		return
	}
	valid, err := r.imageStorage.VerifyImageObject(ctx, metadata.ObjectKey, metadata.MimeType, metadata.FileSizeBytes, metadata.ChecksumSHA256)
	if err != nil {
		r.logger.Error("verify uploaded image failed", "error", err)
		writeJSON(w, http.StatusBadGateway, map[string]string{"error": "could_not_verify_media_upload"})
		return
	}
	if !valid {
		writeJSON(w, http.StatusConflict, map[string]string{"error": "image_missing_or_integrity_mismatch"})
		return
	}
	if err := r.consents.CompleteMediaAssetUpload(ctx, profileResult.ID, assetID); err != nil {
		r.logger.Error("complete media upload failed", "error", err)
		writeJSON(w, http.StatusConflict, map[string]string{"error": "media_asset_not_completable"})
		return
	}
	writeJSON(w, http.StatusOK, map[string]string{"status": "pending_review"})
}

func (r *Router) deleteMyMediaAsset(w http.ResponseWriter, req *http.Request) {
	if r.imageStorage == nil {
		writeJSON(w, http.StatusServiceUnavailable, map[string]string{"error": "image_storage_not_configured"})
		return
	}
	assetID := strings.TrimSpace(req.PathValue("id"))
	if !validUUID(assetID) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "valid_media_asset_id_required"})
		return
	}
	profileResult, err := r.authenticatedProfile(req)
	if err != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "authentication_required"})
		return
	}
	ctx, cancel := contextWithTimeout(req, 12*time.Second)
	defer cancel()
	objectKey, err := r.consents.RemoveMyMediaAsset(ctx, profileResult.ID, assetID)
	if errors.Is(err, contribution.ErrMediaAssetNotFound) {
		writeJSON(w, http.StatusNotFound, map[string]string{"error": "media_asset_not_found"})
		return
	}
	if err != nil {
		r.logger.Error("mark media asset removed failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could_not_remove_media_asset"})
		return
	}
	if err := r.imageStorage.DeleteImageObject(ctx, objectKey); err != nil {
		r.logger.Error("delete media object failed after revocation", "error", err)
		writeJSON(w, http.StatusBadGateway, map[string]string{"error": "media_access_revoked_storage_cleanup_pending"})
		return
	}
	writeJSON(w, http.StatusOK, map[string]string{"status": "removed"})
}

func (r *Router) getMyMediaAssetURL(w http.ResponseWriter, req *http.Request) {
	if r.imageStorage == nil {
		writeJSON(w, http.StatusServiceUnavailable, map[string]string{"error": "image_storage_not_configured"})
		return
	}
	assetID := strings.TrimSpace(req.PathValue("id"))
	if !validUUID(assetID) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "valid_media_asset_id_required"})
		return
	}
	profileResult, err := r.authenticatedProfile(req)
	if err != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "authentication_required"})
		return
	}
	ctx, cancel := contextWithTimeout(req, 8*time.Second)
	defer cancel()
	objectKey, err := r.consents.MediaAssetDownloadMetadata(ctx, profileResult.ID, assetID)
	if errors.Is(err, contribution.ErrMediaAssetNotFound) {
		writeJSON(w, http.StatusNotFound, map[string]string{"error": "media_asset_not_found_or_not_approved"})
		return
	}
	if err != nil {
		r.logger.Error("load image download metadata failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could_not_prepare_image_download"})
		return
	}
	signedURL, err := r.imageStorage.CreateSignedImageDownload(ctx, objectKey, 300)
	if err != nil {
		r.logger.Error("create signed image download URL failed", "error", err)
		writeJSON(w, http.StatusBadGateway, map[string]string{"error": "could_not_prepare_image_download"})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"image_url": signedURL, "expires_in": 300})
}

func (r *Router) decideMediaAsset(w http.ResponseWriter, req *http.Request) {
	assetID := strings.TrimSpace(req.PathValue("id"))
	if !validUUID(assetID) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "valid_media_asset_id_required"})
		return
	}
	req.Body = http.MaxBytesReader(w, req.Body, 4096)
	decoder := json.NewDecoder(req.Body)
	decoder.DisallowUnknownFields()
	var body oralTraditionDecisionRequest
	if err := decoder.Decode(&body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid_media_asset_decision"})
		return
	}
	var extra any
	if err := decoder.Decode(&extra); !errors.Is(err, io.EOF) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid_media_asset_decision"})
		return
	}
	profileResult, err := r.authenticatedProfile(req)
	if err != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "authentication_required"})
		return
	}
	ctx, cancel := contextWithTimeout(req, 8*time.Second)
	defer cancel()
	err = r.consents.DecideMediaAsset(ctx, profileResult.ID, assetID, strings.TrimSpace(body.Decision), body.Note)
	switch {
	case errors.Is(err, contribution.ErrInvalidMediaAsset):
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid_media_asset_decision"})
	case errors.Is(err, contribution.ErrMediaAssetNotAllowed):
		writeJSON(w, http.StatusConflict, map[string]string{"error": "media_asset_not_reviewable"})
	case err != nil:
		r.logger.Error("decide media asset failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could_not_review_media_asset"})
	default:
		writeJSON(w, http.StatusOK, map[string]string{"status": "decision_recorded"})
	}
}


func (r *Router) listMediaAssetReviewQueue(w http.ResponseWriter, req *http.Request) {
	ctx, cancel := contextWithTimeout(req, 8*time.Second)
	defer cancel()
	items, err := r.consents.ListMediaAssetReviewQueue(ctx, 100)
	if err != nil {
		r.logger.Error("list image review queue failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could_not_list_media_review_queue"})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"assets": items})
}

func (r *Router) getReviewMediaAssetURL(w http.ResponseWriter, req *http.Request) {
	if r.imageStorage == nil {
		writeJSON(w, http.StatusServiceUnavailable, map[string]string{"error": "image_storage_not_configured"})
		return
	}
	assetID := strings.TrimSpace(req.PathValue("id"))
	if !validUUID(assetID) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "valid_media_asset_id_required"})
		return
	}
	ctx, cancel := contextWithTimeout(req, 8*time.Second)
	defer cancel()
	objectKey, err := r.consents.MediaAssetReviewDownloadMetadata(ctx, assetID)
	if errors.Is(err, contribution.ErrMediaAssetNotFound) {
		writeJSON(w, http.StatusNotFound, map[string]string{"error": "media_asset_not_in_review"})
		return
	}
	if err != nil {
		r.logger.Error("load image review metadata failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could_not_prepare_review_image"})
		return
	}
	signedURL, err := r.imageStorage.CreateSignedImageDownload(ctx, objectKey, 300)
	if err != nil {
		r.logger.Error("create reviewer image URL failed", "error", err)
		writeJSON(w, http.StatusBadGateway, map[string]string{"error": "could_not_prepare_review_image"})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"image_url": signedURL, "expires_in": 300})
}
