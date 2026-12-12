package httpapi

import (
 "encoding/json"
 "log/slog"
 "net/http"
 "net/http/httptest"
 "testing"
)

func TestHealthEndpoint(t *testing.T) {
 handler := NewRouter(Dependencies{Logger:slog.New(slog.NewTextHandler(discardWriter{}, nil))})
 req := httptest.NewRequest(http.MethodGet, "/healthz", nil)
 rec := httptest.NewRecorder()
 handler.ServeHTTP(rec, req)
 if rec.Code != http.StatusOK { t.Fatalf("status = %d, want %d", rec.Code, http.StatusOK) }
 var body map[string]string
 if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil { t.Fatal(err) }
 if body["status"] != "ok" { t.Fatalf("status body = %q, want ok", body["status"]) }
 if rec.Header().Get("X-Content-Type-Options") != "nosniff" { t.Fatal("security headers were not applied") }
}

func TestReadinessRequiresDatabaseAndReportsCapabilities(t *testing.T) {
 handler := NewRouter(Dependencies{})
 req := httptest.NewRequest(http.MethodGet, "/readyz", nil)
 rec := httptest.NewRecorder()
 handler.ServeHTTP(rec, req)
 if rec.Code != http.StatusServiceUnavailable { t.Fatalf("status = %d, want %d", rec.Code, http.StatusServiceUnavailable) }
 var body map[string]string
 if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil { t.Fatal(err) }
 if body["status"] != "not_ready" || body["database"] != "unavailable" {
  t.Fatalf("unexpected readiness payload: %#v", body)
 }
 if body["authentication"] != "disabled" || body["audio_storage"] != "disabled" {
  t.Fatalf("optional capability status missing: %#v", body)
 }
}

func TestMetadataEndpoint(t *testing.T) {
 handler := NewRouter(Dependencies{})
 req := httptest.NewRequest(http.MethodGet, "/v1/meta", nil)
 rec := httptest.NewRecorder()
 handler.ServeHTTP(rec, req)
 if rec.Code != http.StatusOK { t.Fatalf("status = %d, want %d", rec.Code, http.StatusOK) }
}

func TestCorpusEndpointsRequireDatabase(t *testing.T) {
 handler := NewRouter(Dependencies{})
 for _, path := range []string{"/v1/languages", "/v1/items?language_code=fr", "/v1/items/00000000-0000-4000-8000-000000000001"} {
  t.Run(path, func(t *testing.T) {
   req := httptest.NewRequest(http.MethodGet, path, nil)
   rec := httptest.NewRecorder()
   handler.ServeHTTP(rec, req)
   if rec.Code != http.StatusServiceUnavailable {
    t.Fatalf("status = %d, want %d", rec.Code, http.StatusServiceUnavailable)
   }
  })
 }
}


func TestLearningEndpointsRequireDatabase(t *testing.T) {
	handler := NewRouter(Dependencies{})
	for _, path := range []string{
		"/v1/learning/units?language_code=bba",
		"/v1/learning/units/intro?language_code=bba",
		"/v1/learning/reference?language_code=bba",
	} {
		t.Run(path, func(t *testing.T) {
			req := httptest.NewRequest(http.MethodGet, path, nil)
			rec := httptest.NewRecorder()
			handler.ServeHTTP(rec, req)
			if rec.Code != http.StatusServiceUnavailable {
				t.Fatalf("status = %d, want %d", rec.Code, http.StatusServiceUnavailable)
			}
		})
	}
}

func TestLearningFilterValidators(t *testing.T) {
	for _, value := range []string{"", "alphabet", "orthography", "grammar", "vocabulary", "exercise"} {
		if !validLearningUnitType(value) { t.Errorf("type %q should be valid", value) }
	}
	for _, value := range []string{"admin", "all", "Alphabet", "grammar;drop"} {
		if validLearningUnitType(value) { t.Errorf("type %q should be invalid", value) }
	}
	for _, value := range []string{"", "beginner", "intermediate", "advanced"} {
		if !validLearningLevel(value) { t.Errorf("level %q should be valid", value) }
	}
	for _, value := range []string{"expert", "BEGINNER", "1"} {
		if validLearningLevel(value) { t.Errorf("level %q should be invalid", value) }
	}
	for _, value := range []string{"ab", "bariba-basics", "lesson-1"} {
		if !validLearningSlug(value) { t.Errorf("slug %q should be valid", value) }
	}
	for _, value := range []string{"", "a", "UPPER", "lesson/1", "lesson_1"} {
		if validLearningSlug(value) { t.Errorf("slug %q should be invalid", value) }
	}
}

func TestValidUUID(t *testing.T) {
	if !validUUID("00000000-0000-4000-8000-000000000001") {
		t.Fatal("canonical UUID should be valid")
	}
	for _, value := range []string{"", "not-a-uuid", "00000000-0000-4000-8000-00000000000z"} {
		if validUUID(value) {
			t.Errorf("%q should be invalid", value)
		}
	}
}

func TestValidLanguageCode(t *testing.T) {
 for _, code := range []string{"fr", "bba", "zh-hant"} {
  if !validLanguageCode(code) { t.Errorf("%q should be valid", code) }
 }
 for _, code := range []string{"", "FRA", "a", "fr_FR", "fr;drop"} {
  if validLanguageCode(code) { t.Errorf("%q should be invalid", code) }
 }
}

type discardWriter struct{}
func (discardWriter) Write(p []byte) (int, error) { return len(p), nil }
