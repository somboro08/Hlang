package config

import (
	"fmt"
	"net/url"
	"os"
	"strconv"
	"strings"
)

type Config struct {
	Port string
	Environment string
	DatabaseURL string
	OIDCIssuer string
	OIDCAudience string
	SupabaseURL string
	SupabaseServiceRoleKey string
	AudioBucket string
	ImageBucket string
	ResendAPIKey string
	EmailFrom string
}

func Load() (Config, error) {
	cfg := Config{
		Port: strings.TrimSpace(os.Getenv("PORT")),
		Environment: strings.TrimSpace(os.Getenv("APP_ENV")),
		DatabaseURL: strings.TrimSpace(os.Getenv("DATABASE_URL")),
		OIDCIssuer: strings.TrimSpace(os.Getenv("OIDC_ISSUER")),
		OIDCAudience: strings.TrimSpace(os.Getenv("OIDC_AUDIENCE")),
		SupabaseURL: strings.TrimRight(strings.TrimSpace(os.Getenv("SUPABASE_URL")), "/"),
		SupabaseServiceRoleKey: strings.TrimSpace(os.Getenv("SUPABASE_SERVICE_ROLE_KEY")),
		AudioBucket: strings.TrimSpace(os.Getenv("HLANG_AUDIO_BUCKET")),
		ImageBucket: strings.TrimSpace(os.Getenv("HLANG_IMAGE_BUCKET")),
		ResendAPIKey: strings.TrimSpace(os.Getenv("RESEND_API_KEY")),
		EmailFrom: strings.TrimSpace(os.Getenv("HLANG_EMAIL_FROM")),
	}
	if cfg.Port == "" { cfg.Port = "8080" }
	if cfg.Environment == "" { cfg.Environment = "development" }
	if cfg.AudioBucket == "" { cfg.AudioBucket = "hlang-audio" }
	if cfg.ImageBucket == "" { cfg.ImageBucket = "hlang-images" }
	port, err := strconv.Atoi(cfg.Port)
	if err != nil || port < 1 || port > 65535 { return Config{}, fmt.Errorf("PORT must be an integer between 1 and 65535") }
	if (cfg.OIDCIssuer == "") != (cfg.OIDCAudience == "") {
		return Config{}, fmt.Errorf("OIDC_ISSUER and OIDC_AUDIENCE must be configured together")
	}
	if cfg.OIDCIssuer != "" {
		parsed, err := url.Parse(cfg.OIDCIssuer)
		if err != nil || parsed.Scheme != "https" || parsed.Host == "" || parsed.User != nil || parsed.RawQuery != "" || parsed.Fragment != "" {
			return Config{}, fmt.Errorf("OIDC_ISSUER must be a valid HTTPS issuer URL without credentials, query, or fragment")
		}
	}
	if (cfg.SupabaseURL == "") != (cfg.SupabaseServiceRoleKey == "") {
		return Config{}, fmt.Errorf("SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY must be configured together")
	}
	if cfg.OIDCIssuer != "" && cfg.SupabaseURL == "" {
		return Config{}, fmt.Errorf("Supabase Auth administration and Storage credentials are required when OIDC authentication is enabled")
	}
	if cfg.SupabaseURL != "" {
		parsed, err := url.Parse(cfg.SupabaseURL)
		if err != nil || parsed.Scheme != "https" || parsed.Host == "" || parsed.User != nil || parsed.RawQuery != "" || parsed.Fragment != "" {
			return Config{}, fmt.Errorf("SUPABASE_URL must be a valid HTTPS project URL")
		}
	}
	if (cfg.ResendAPIKey == "") != (cfg.EmailFrom == "") {
		return Config{}, fmt.Errorf("RESEND_API_KEY and HLANG_EMAIL_FROM must be configured together")
	}
	if cfg.ResendAPIKey != "" && (cfg.SupabaseURL == "" || cfg.SupabaseServiceRoleKey == "") {
		return Config{}, fmt.Errorf("Resend password recovery requires SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY")
	}
	return cfg, nil
}
