package httpapi

import (
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"strconv"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"hlang/backend/api/internal/auth"
	"hlang/backend/api/internal/corpus"
	"hlang/backend/api/internal/profile"
)

type Dependencies struct {
	Logger *slog.Logger
	DB *pgxpool.Pool
	AuthVerifier auth.TokenVerifier
}
type Router struct {
	logger *slog.Logger
	db *pgxpool.Pool
	corpus *corpus.Repository
	profiles *profile.Repository
	verifier auth.TokenVerifier
}

func NewRouter(deps Dependencies) http.Handler {
	logger := deps.Logger
	if logger == nil { logger = slog.Default() }
	r := &Router{logger:logger, db:deps.DB, verifier:deps.AuthVerifier}
	if deps.DB != nil {
		r.corpus = corpus.NewRepository(deps.DB)
		r.profiles = profile.NewRepository(deps.DB)
	}
	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", r.health)
	mux.HandleFunc("GET /readyz", r.readiness)
	mux.HandleFunc("GET /v1/meta", r.metadata)
	mux.HandleFunc("GET /v1/languages", r.listLanguages)
	mux.HandleFunc("GET /v1/items", r.listItems)
	mux.HandleFunc("GET /v1/items/{id}", r.getItem)
	if r.verifier != nil && r.profiles != nil {
		mux.Handle("GET /v1/me", auth.RequireIdentity(r.verifier, http.HandlerFunc(r.me)))
	}
	return securityHeaders(requestLogger(logger, mux))
}

func (r *Router) health(w http.ResponseWriter, _ *http.Request) {
	writeJSON(w, http.StatusOK, map[string]string{"status":"ok"})
}
func (r *Router) readiness(w http.ResponseWriter, req *http.Request) {
	if r.db == nil { writeJSON(w, http.StatusServiceUnavailable, map[string]string{"status":"not_ready","reason":"database_not_configured"}); return }
	ctx, cancel := context.WithTimeout(req.Context(), 2*time.Second); defer cancel()
	if err := r.db.Ping(ctx); err != nil { r.logger.Warn("readiness database ping failed", "error", err); writeJSON(w, http.StatusServiceUnavailable, map[string]string{"status":"not_ready","reason":"database_unavailable"}); return }
	writeJSON(w, http.StatusOK, map[string]string{"status":"ready"})
}
func (r *Router) metadata(w http.ResponseWriter, _ *http.Request) {
	authStatus := "disabled"
	if r.verifier != nil { authStatus = "enabled" }
	writeJSON(w, http.StatusOK, map[string]string{"name":"Hlang API","api_version":"v1","status":"foundation","authentication":authStatus})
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
