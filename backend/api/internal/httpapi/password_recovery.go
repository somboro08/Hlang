package httpapi

import (
	"encoding/json"
	"crypto/sha256"
	"encoding/hex"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"io"
	"net/http"
	"net/mail"
	"strings"
	"time"
)

type passwordResetRequest struct {
	Email string `json:"email"`
}

func (r *Router) allowPasswordRecovery(email string) bool {
	digest := sha256.Sum256([]byte(strings.ToLower(email)))
	key := hex.EncodeToString(digest[:])
	now := time.Now()
	r.recoveryMu.Lock()
	defer r.recoveryMu.Unlock()
	if r.recoveryRequests == nil {
		r.recoveryRequests = make(map[string]time.Time)
	}
	for existing, expiresAt := range r.recoveryRequests {
		if !now.Before(expiresAt) {
			delete(r.recoveryRequests, existing)
		}
	}
	if expiresAt, exists := r.recoveryRequests[key]; exists && now.Before(expiresAt) {
		return false
	}
	if len(r.recoveryRequests) >= 5000 {
		return false
	}
	r.recoveryRequests[key] = now.Add(time.Minute)
	return true
}

func (r *Router) requestPasswordReset(w http.ResponseWriter, req *http.Request) {
	if r.passwordRecovery == nil {
		writeJSON(w, http.StatusServiceUnavailable, map[string]string{"error": "password_recovery_unavailable"})
		return
	}
	req.Body = http.MaxBytesReader(w, req.Body, 4096)
	decoder := json.NewDecoder(req.Body)
	decoder.DisallowUnknownFields()
	var body passwordResetRequest
	if err := decoder.Decode(&body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid_password_reset_request"})
		return
	}
	var extra any
	if err := decoder.Decode(&extra); !errors.Is(err, io.EOF) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid_password_reset_request"})
		return
	}
	body.Email = strings.TrimSpace(body.Email)
	if len(body.Email) > 254 {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid_email"})
		return
	}
	address, err := mail.ParseAddress(body.Email)
	if err != nil || address.Address != body.Email {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid_email"})
		return
	}

	// Deliberately return the same response whether the account exists or not.
	// A short per-address cooldown limits abuse; only a digest is retained.
	if !r.allowPasswordRecovery(body.Email) {
		writeJSON(w, http.StatusAccepted, map[string]string{
			"message": "If an account exists for this address, a recovery code will be sent.",
		})
		return
	}
	// Provider errors are logged without recording the user's email address.
	if err := r.passwordRecovery.SendRecoveryCode(req.Context(), strings.ToLower(body.Email)); err != nil {
		r.logger.Warn("password recovery delivery did not complete", "error", err)
	}
	writeJSON(w, http.StatusAccepted, map[string]string{
		"message": "If an account exists for this address, a recovery code will be sent.",
	})
}
