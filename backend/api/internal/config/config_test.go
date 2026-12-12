package config

import (
	"os"
	"testing"
)

func TestLoadRejectsPartialOIDCConfiguration(t *testing.T) {
	t.Setenv("PORT", "8080")
	t.Setenv("APP_ENV", "test")
	t.Setenv("DATABASE_URL", "")
	t.Setenv("OIDC_ISSUER", "https://issuer.example")
	t.Setenv("OIDC_AUDIENCE", "")
	if _, err := Load(); err == nil { t.Fatal("expected partial OIDC configuration to fail") }
}
func TestLoadRejectsInsecureOIDCIssuer(t *testing.T) {
	t.Setenv("PORT", "8080")
	t.Setenv("APP_ENV", "test")
	t.Setenv("DATABASE_URL", "")
	t.Setenv("OIDC_ISSUER", "http://issuer.example")
	t.Setenv("OIDC_AUDIENCE", "hlang-api")
	if _, err := Load(); err == nil { t.Fatal("expected HTTP issuer to fail") }
}
func TestLoadDefaults(t *testing.T) {
	for _, key := range []string{"PORT","APP_ENV","DATABASE_URL","OIDC_ISSUER","OIDC_AUDIENCE","SUPABASE_URL","SUPABASE_SERVICE_ROLE_KEY","RESEND_API_KEY","HLANG_EMAIL_FROM"} { _ = os.Unsetenv(key) }
	t.Setenv("PORT", "")
	t.Setenv("APP_ENV", "")
	cfg, err := Load()
	if err != nil { t.Fatal(err) }
	if cfg.Port != "8080" || cfg.Environment != "development" || cfg.AudioBucket != "hlang-audio" { t.Fatalf("unexpected defaults: %+v", cfg) }
}

func TestLoadRequiresSupabaseStorageCredentialsTogether(t *testing.T) {
	t.Setenv("SUPABASE_URL", "https://project.supabase.co")
	t.Setenv("SUPABASE_SERVICE_ROLE_KEY", "")
	if _, err := Load(); err == nil {
		t.Fatal("expected partial Supabase Storage configuration to fail")
	}
}

func TestLoadAcceptsPrivateStorageConfiguration(t *testing.T) {
	t.Setenv("SUPABASE_URL", "https://project.supabase.co")
	t.Setenv("SUPABASE_SERVICE_ROLE_KEY", "server-only-secret")
	t.Setenv("HLANG_AUDIO_BUCKET", "hlang-audio-private")
	cfg, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	if cfg.AudioBucket != "hlang-audio-private" {
		t.Fatalf("AudioBucket = %q", cfg.AudioBucket)
	}
}

func TestLoadRequiresResendSettingsTogether(t *testing.T) {
	t.Setenv("PORT", "8080")
	t.Setenv("APP_ENV", "test")
	t.Setenv("DATABASE_URL", "")
	t.Setenv("OIDC_ISSUER", "")
	t.Setenv("OIDC_AUDIENCE", "")
	t.Setenv("SUPABASE_URL", "https://project.supabase.co")
	t.Setenv("SUPABASE_SERVICE_ROLE_KEY", "service-role")
	t.Setenv("RESEND_API_KEY", "resend-key")
	t.Setenv("HLANG_EMAIL_FROM", "")
	if _, err := Load(); err == nil {
		t.Fatal("expected partial Resend configuration to fail")
	}
}

func TestLoadRequiresSupabaseAdminCredentialsForResend(t *testing.T) {
	t.Setenv("PORT", "8080")
	t.Setenv("APP_ENV", "test")
	t.Setenv("DATABASE_URL", "")
	t.Setenv("OIDC_ISSUER", "")
	t.Setenv("OIDC_AUDIENCE", "")
	t.Setenv("SUPABASE_URL", "")
	t.Setenv("SUPABASE_SERVICE_ROLE_KEY", "")
	t.Setenv("RESEND_API_KEY", "resend-key")
	t.Setenv("HLANG_EMAIL_FROM", "Hlang <noreply@example.com>")
	if _, err := Load(); err == nil {
		t.Fatal("expected Resend without Supabase admin configuration to fail")
	}
}

func TestLoadAcceptsResendPasswordRecoveryConfiguration(t *testing.T) {
	t.Setenv("PORT", "8080")
	t.Setenv("APP_ENV", "test")
	t.Setenv("DATABASE_URL", "")
	t.Setenv("OIDC_ISSUER", "")
	t.Setenv("OIDC_AUDIENCE", "")
	t.Setenv("SUPABASE_URL", "https://project.supabase.co")
	t.Setenv("SUPABASE_SERVICE_ROLE_KEY", "service-role")
	t.Setenv("RESEND_API_KEY", "resend-key")
	t.Setenv("HLANG_EMAIL_FROM", "Hlang <noreply@example.com>")
	cfg, err := Load()
	if err != nil { t.Fatal(err) }
	if cfg.ResendAPIKey != "resend-key" || cfg.EmailFrom != "Hlang <noreply@example.com>" {
		t.Fatalf("unexpected email config: %+v", cfg)
	}
}

func TestLoadRequiresSupabaseAdminForOIDCAccountLifecycle(t *testing.T) {
	t.Setenv("PORT", "8080")
	t.Setenv("APP_ENV", "test")
	t.Setenv("DATABASE_URL", "postgres://example")
	t.Setenv("OIDC_ISSUER", "https://project.supabase.co/auth/v1")
	t.Setenv("OIDC_AUDIENCE", "authenticated")
	t.Setenv("SUPABASE_URL", "")
	t.Setenv("SUPABASE_SERVICE_ROLE_KEY", "")
	if _, err := Load(); err == nil {
		t.Fatal("OIDC deployments must configure Supabase Auth Admin and Storage")
	}
}
