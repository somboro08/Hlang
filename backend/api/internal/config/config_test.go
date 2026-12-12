package config

import (
	"os"
	"testing"
)

func clearConfig(t *testing.T) {
	t.Helper()
	for _, key := range []string{"PORT","APP_ENV","DATABASE_URL","OIDC_ISSUER","OIDC_AUDIENCE","SUPABASE_URL","SUPABASE_SECRET_KEY","SUPABASE_AUDIO_BUCKET"} {
		t.Setenv(key, "")
		_ = os.Unsetenv(key)
	}
}

func TestLoadRejectsPartialOIDCConfiguration(t *testing.T) {
	clearConfig(t)
	t.Setenv("OIDC_ISSUER", "https://issuer.example")
	if _, err := Load(); err == nil { t.Fatal("expected partial OIDC configuration to fail") }
}
func TestLoadRejectsInsecureOIDCIssuer(t *testing.T) {
	clearConfig(t)
	t.Setenv("OIDC_ISSUER", "http://issuer.example")
	t.Setenv("OIDC_AUDIENCE", "hlang-api")
	if _, err := Load(); err == nil { t.Fatal("expected HTTP issuer to fail") }
}
func TestLoadDefaults(t *testing.T) {
	clearConfig(t)
	cfg, err := Load()
	if err != nil { t.Fatal(err) }
	if cfg.Port != "8080" || cfg.Environment != "development" { t.Fatalf("unexpected defaults: %+v", cfg) }
}
func TestLoadSupabaseStorageConfiguration(t *testing.T) {
	clearConfig(t)
	t.Setenv("SUPABASE_URL", "https://project.supabase.co")
	t.Setenv("SUPABASE_SECRET_KEY", "server-only-secret")
	t.Setenv("SUPABASE_AUDIO_BUCKET", "hlang-audio")
	cfg, err := Load()
	if err != nil { t.Fatal(err) }
	if cfg.SupabaseURL != "https://project.supabase.co" || cfg.SupabaseAudioBucket != "hlang-audio" || cfg.SupabaseSecretKey == "" { t.Fatalf("unexpected storage config: %+v", cfg) }
}
func TestLoadRejectsPartialSupabaseStorageConfiguration(t *testing.T) {
	clearConfig(t)
	t.Setenv("SUPABASE_URL", "https://project.supabase.co")
	if _, err := Load(); err == nil { t.Fatal("expected incomplete storage config to fail") }
}
func TestLoadRejectsInsecureSupabaseStorageURL(t *testing.T) {
	clearConfig(t)
	t.Setenv("SUPABASE_URL", "http://project.supabase.co")
	t.Setenv("SUPABASE_SECRET_KEY", "server-only-secret")
	t.Setenv("SUPABASE_AUDIO_BUCKET", "hlang-audio")
	if _, err := Load(); err == nil { t.Fatal("expected insecure storage URL to fail") }
}
