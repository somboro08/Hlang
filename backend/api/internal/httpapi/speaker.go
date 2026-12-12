package httpapi

import (
	"net/http"
	"strings"
	"time"
)

func (r *Router) getOrCreateMySpeakerProfile(w http.ResponseWriter, req *http.Request) {
	profileResult, err := r.authenticatedProfile(req)
	if err != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "authentication_required"})
		return
	}
	ctx, cancel := contextWithTimeout(req, 5*time.Second)
	defer cancel()

	displayName := strings.TrimSpace(profileResult.DisplayName)
	if displayName == "" {
		displayName = "Contributeur HLang"
	}
	var result struct {
		ID string `json:"id"`
		DisplayName *string `json:"display_name,omitempty"`
	}
	err = r.db.QueryRow(ctx, `
		INSERT INTO speaker_profiles (user_id, display_name)
		VALUES ($1::uuid, $2)
		ON CONFLICT (user_id) WHERE user_id IS NOT NULL
		DO UPDATE SET display_name = COALESCE(speaker_profiles.display_name, EXCLUDED.display_name)
		RETURNING id::text, display_name
	`, profileResult.ID, displayName).Scan(&result.ID, &result.DisplayName)
	if err != nil {
		r.logger.Error("resolve speaker profile failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "could_not_resolve_speaker_profile"})
		return
	}
	writeJSON(w, http.StatusOK, result)
}
