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
	SupabaseSecretKey string
	SupabaseAudioBucket string
}

func Load() (Config, error) {
	cfg := Config{
		Port: strings.TrimSpace(os.Getenv("PORT")),
		Environment: strings.TrimSpace(os.Getenv("APP_ENV")),
		DatabaseURL: strings.TrimSpace(os.Getenv("DATABASE_URL")),
		OIDCIssuer: strings.TrimSpace(os.Getenv("OIDC_ISSUER")),
		OIDCAudience: strings.TrimSpace(os.Getenv("OIDC_AUDIENCE")),
		SupabaseURL: strings.TrimSpace(os.Getenv("SUPABASE_URL")),
		SupabaseSecretKey: strings.TrimSpace(os.Getenv("SUPABASE_SECRET_KEY")),
		SupabaseAudioBucket: strings.TrimSpace(os.Getenv("SUPABASE_AUDIO_BUCKET")),
	}
	if cfg.Port == "" { cfg.Port = "8080" }
	if cfg.Environment == "" { cfg.Environment = "development" }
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
	storageConfigured := cfg.SupabaseURL != "" || cfg.SupabaseSecretKey != "" || cfg.SupabaseAudioBucket != ""
	if storageConfigured {
		parsed, parseErr := url.Parse(cfg.SupabaseURL)
		if parseErr != nil || parsed.Scheme != "https" || parsed.Host == "" || parsed.User != nil || parsed.RawQuery != "" || parsed.Fragment != "" {
			return Config{}, fmt.Errorf("SUPABASE_URL must be a valid HTTPS project URL when audio storage is configured")
		}
		if cfg.SupabaseSecretKey == "" || cfg.SupabaseAudioBucket == "" {
			return Config{}, fmt.Errorf("SUPABASE_SECRET_KEY and SUPABASE_AUDIO_BUCKET are required when SUPABASE_URL is configured")
		}
	}
	return cfg, nil
}
