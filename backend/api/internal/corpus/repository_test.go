package corpus

import (
	"testing"
	"time"
)

func TestCorpusCursorRoundTrip(t *testing.T) {
	want := itemCursor{
		CreatedAt: time.Date(2026, 12, 12, 10, 30, 0, 0, time.UTC),
		ID: "123e4567-e89b-12d3-a456-426614174000",
	}
	encoded, err := encodeCursor(want)
	if err != nil { t.Fatal(err) }
	got, err := decodeCursor(encoded)
	if err != nil { t.Fatal(err) }
	if !got.CreatedAt.Equal(want.CreatedAt) || got.ID != want.ID {
		t.Fatalf("round trip mismatch: got %+v want %+v", got, want)
	}
}

func TestDecodeCorpusCursorRejectsInvalidValues(t *testing.T) {
	for _, value := range []string{
		"not-base64",
		"e30",
	} {
		if _, err := decodeCursor(value); err == nil {
			t.Errorf("expected cursor %q to be rejected", value)
		}
	}
}

func TestValidCursorUUID(t *testing.T) {
	if !validCursorUUID("123e4567-e89b-12d3-a456-426614174000") {
		t.Fatal("expected valid UUID")
	}
	for _, value := range []string{"", "123", "zzze4567-e89b-12d3-a456-426614174000"} {
		if validCursorUUID(value) {
			t.Errorf("expected invalid UUID %q", value)
		}
	}
}
