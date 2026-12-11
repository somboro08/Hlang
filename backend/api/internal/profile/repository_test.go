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
