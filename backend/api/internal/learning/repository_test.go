package learning

import (
	"database/sql"
	"reflect"
	"testing"
	"time"
)

type testScanner struct { values []any }

func (s testScanner) Scan(dest ...any) error {
	for index, value := range s.values {
		reflect.ValueOf(dest[index]).Elem().Set(reflect.ValueOf(value))
	}
	return nil
}

func TestScanUnitDecodesPublishedSections(t *testing.T) {
	publishedAt := time.Date(2026, 12, 12, 12, 0, 0, 0, time.UTC)
	row := testScanner{values: []any{
		"00000000-0000-4000-8000-000000000001",
		"bba",
		sql.NullString{String: "00000000-0000-4000-8000-000000000002", Valid: true},
		"intro",
		"grammar",
		"Introduction",
		"Une introduction validée",
		"beginner",
		10,
		`[{"title":"Repères","body":"Contenu validé","examples":["Exemple"]}]`,
		1,
		2,
		publishedAt,
	}}
	unit, err := scanUnit(row)
	if err != nil { t.Fatal(err) }
	if unit.LanguageCode != "bba" || unit.Type != "grammar" || unit.Version != 2 {
		t.Fatalf("unexpected unit metadata: %+v", unit)
	}
	if len(unit.Sections) != 1 || unit.Sections[0].Title != "Repères" ||
		len(unit.Sections[0].Examples) != 1 || unit.Sections[0].Examples[0] != "Exemple" {
		t.Fatalf("unexpected decoded sections: %+v", unit.Sections)
	}
	if unit.OrthographyID == nil || *unit.OrthographyID == "" {
		t.Fatal("expected orthography association")
	}
}

func TestScanUnitRejectsMalformedPublishedSections(t *testing.T) {
	row := testScanner{values: []any{
		"00000000-0000-4000-8000-000000000001",
		"bba",
		sql.NullString{},
		"intro",
		"grammar",
		"Introduction",
		"",
		"beginner",
		5,
		`{"not":"an array"}`,
		0,
		1,
		time.Now().UTC(),
	}}
	if _, err := scanUnit(row); err == nil {
		t.Fatal("expected malformed published sections to be rejected")
	}
}
