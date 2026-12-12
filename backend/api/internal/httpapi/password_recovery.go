package httpapi

import (
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/mail"
	"strings"
)

type passwordResetRequest struct {
	Email string `json:"email"`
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
	// Provider errors are logged without recording the user's email address.
	if err := r.passwordRecovery.SendRecoveryCode(req.Context(), strings.ToLower(body.Email)); err != nil {
		r.logger.Warn("password recovery delivery did not complete", "error", err)
	}
	writeJSON(w, http.StatusAccepted, map[string]string{
		"message": "If an account exists for this address, a recovery code will be sent.",
	})
}
