package config

import (
	"testing"
)

func TestLoadUsesDefaults(t *testing.T) {
	t.Setenv("PORT", "")
	t.Setenv("APP_ENV", "")
	t.Setenv("DATABASE_URL", "")
	got, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	if got.Port != "8080" || got.Environment != "development" {
		t.Fatalf("unexpected defaults: %+v", got)
	}
}

func TestLoadRejectsInvalidPort(t *testing.T) {
	for _, port := range []string{"abc", "0", "65536", "-1"} {
		t.Run(port, func(t *testing.T) {
			t.Setenv("PORT", port)
			if _, err := Load(); err == nil {
				t.Fatalf("Load(%q) expected an error", port)
			}
		})
	}
}

func TestLoadAcceptsValidPort(t *testing.T) {
	t.Setenv("PORT", "9000")
	got, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	if got.Port != "9000" {
		t.Fatalf("port = %q, want 9000", got.Port)
	}
}
