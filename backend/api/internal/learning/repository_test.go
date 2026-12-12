package learning

import (
	"database/sql"
	"reflect"
	"strings"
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
		"published",
	}}
	unit, err := scanUnit(row)
	if err != nil { t.Fatal(err) }
	if unit.LanguageCode != "bba" || unit.Type != "grammar" || unit.Version != 2 || unit.Status != "published" {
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
		"published",
	}}
	if _, err := scanUnit(row); err == nil {
		t.Fatal("expected malformed published sections to be rejected")
	}
}


func TestValidateEditorialInput(t *testing.T) {
	valid := EditorialInput{
		LanguageCode:"bba", Slug:"alphabet-basics", Type:"alphabet",
		Title:"Alphabet", Summary:"Présentation", Level:"beginner",
		EstimatedMinutes:10, Sections:[]Section{{Title:"Introduction",Body:"Texte validé",Examples:[]string{"exemple"}}},
	}
	if err:=validateEditorialInput(valid); err!=nil { t.Fatalf("valid input rejected: %v",err) }
	invalid:=valid; invalid.LanguageCode="BBA"
	if err:=validateEditorialInput(invalid); err==nil { t.Fatal("uppercase language code accepted") }
	invalid=valid; invalid.Slug="../admin"
	if err:=validateEditorialInput(invalid); err==nil { t.Fatal("path traversal slug accepted") }
	invalid=valid; invalid.Type="admin"
	if err:=validateEditorialInput(invalid); err==nil { t.Fatal("unknown unit type accepted") }
	invalid=valid; invalid.EstimatedMinutes=241
	if err:=validateEditorialInput(invalid); err==nil { t.Fatal("out-of-range duration accepted") }
	invalid=valid; invalid.Sections=nil
	if err:=validateEditorialInput(invalid); err==nil { t.Fatal("empty lesson accepted") }
	invalid=valid; invalid.OrthographyID="not-a-uuid"
	if err:=validateEditorialInput(invalid); err==nil { t.Fatal("invalid orthography id accepted") }
}

func TestEditorialSlugAndUUIDValidators(t *testing.T) {
	for _,value:=range []string{"ab","alphabet-basics","lesson-2"} { if !validEditorialSlug(value) { t.Errorf("slug %q should be valid",value) } }
	for _,value:=range []string{"a","../x","UPPER","lesson_2",""} { if validEditorialSlug(value) { t.Errorf("slug %q should be invalid",value) } }
	if !validUUIDString("00000000-0000-4000-8000-000000000001") { t.Fatal("canonical UUID rejected") }
	if validUUIDString("00000000-0000-4000-8000-00000000000z") { t.Fatal("invalid UUID accepted") }
}

func TestValidateReviewDecision(t *testing.T) {
	if err := validateReviewDecision(true, ""); err != nil { t.Fatalf("approval without note rejected: %v", err) }
	if err := validateReviewDecision(true, "Good work"); err != nil { t.Fatalf("approval with note rejected: %v", err) }
	if err := validateReviewDecision(false, "Please clarify the source"); err != nil { t.Fatalf("rejection with note rejected: %v", err) }
	if err := validateReviewDecision(false, "  "); err == nil { t.Fatal("rejection without actionable feedback accepted") }
	if err := validateReviewDecision(true, strings.Repeat("x", 4001)); err == nil { t.Fatal("oversized review note accepted") }
}
