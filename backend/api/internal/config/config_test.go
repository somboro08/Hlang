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
	for _, key := range []string{"PORT","APP_ENV","DATABASE_URL","OIDC_ISSUER","OIDC_AUDIENCE"} { _ = os.Unsetenv(key) }
	t.Setenv("PORT", "")
	t.Setenv("APP_ENV", "")
	cfg, err := Load()
	if err != nil { t.Fatal(err) }
	if cfg.Port != "8080" || cfg.Environment != "development" { t.Fatalf("unexpected defaults: %+v", cfg) }
}
