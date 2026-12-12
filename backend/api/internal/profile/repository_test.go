package profile

import (
	"errors"
	"testing"

	"github.com/jackc/pgx/v5/pgconn"
)

func TestIsUniqueViolation(t *testing.T) {
	if !isUniqueViolation(&pgconn.PgError{Code:"23505"}) { t.Fatal("expected unique violation") }
	if isUniqueViolation(errors.New("other")) { t.Fatal("unexpected unique violation") }
}

func TestValidLocale(t *testing.T) {
	for _, locale := range []string{"fr", "en", "fr-bj", "en-us", "bar"} {
		if !validLocale(locale) { t.Errorf("expected locale %q to be valid", locale) }
	}
	for _, locale := range []string{"", "FRA", "fr_", "fr--BJ", "fr-BJ-extra-long", "1n", "fr-BJ!"} {
		if validLocale(locale) { t.Errorf("expected locale %q to be invalid", locale) }
	}
}
