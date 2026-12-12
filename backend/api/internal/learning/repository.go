package learning

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

var ErrNotFound = errors.New("learning resource not found")

type Section struct {
	Title string `json:"title"`
	Body string `json:"body"`
	Examples []string `json:"examples,omitempty"`
}

type Unit struct {
	ID string `json:"id"`
	LanguageCode string `json:"language_code"`
	OrthographyID *string `json:"orthography_id,omitempty"`
	Slug string `json:"slug"`
	Type string `json:"type"`
	Title string `json:"title"`
	Summary string `json:"summary"`
	Level string `json:"level"`
	EstimatedMinutes int `json:"estimated_minutes"`
	Sections []Section `json:"sections"`
	SortOrder int `json:"sort_order"`
	Version int `json:"version"`
	PublishedAt time.Time `json:"published_at"`
}

type Orthography struct {
	ID string `json:"id"`
	Name string `json:"name"`
	Version string `json:"version"`
	Notes *string `json:"notes,omitempty"`
}

type Grapheme struct {
	ID string `json:"id"`
	Grapheme string `json:"grapheme"`
	Phoneme *string `json:"phoneme,omitempty"`
	DisplayName *string `json:"display_name,omitempty"`
	ExampleText *string `json:"example_text,omitempty"`
	ExampleTranslation *string `json:"example_translation,omitempty"`
	SortOrder int `json:"sort_order"`
}

type Rule struct {
	ID string `json:"id"`
	Slug string `json:"slug"`
	Title string `json:"title"`
	Explanation string `json:"explanation"`
	Examples []string `json:"examples"`
	SortOrder int `json:"sort_order"`
}

type Reference struct {
	Orthography *Orthography `json:"orthography,omitempty"`
	Graphemes []Grapheme `json:"graphemes"`
	Rules []Rule `json:"rules"`
}

type Repository struct { db *pgxpool.Pool }

func NewRepository(db *pgxpool.Pool) *Repository { return &Repository{db: db} }

func (r *Repository) ListUnits(ctx context.Context, languageCode, unitType, level string) ([]Unit, error) {
	rows, err := r.db.Query(ctx, `
		SELECT id::text, language_code, orthography_id::text, slug, unit_type,
			title, summary, level, estimated_minutes, sections::text,
			sort_order, version, published_at
		FROM language_learning_units AS unit
		WHERE unit.language_code = $1 AND unit.publication_status = 'published'
			AND ($2 = '' OR unit.unit_type = $2)
			AND ($3 = '' OR unit.level = $3)
			AND (unit.orthography_id IS NULL OR EXISTS (
				SELECT 1 FROM orthographies AS orthography
				WHERE orthography.id = unit.orthography_id
					AND orthography.publication_status = 'published'
			))
			AND NOT EXISTS (
				SELECT 1 FROM language_learning_units AS newer
				WHERE newer.language_code = unit.language_code
					AND newer.slug = unit.slug
					AND newer.publication_status = 'published'
					AND newer.version > unit.version
			)
		ORDER BY unit.sort_order ASC, unit.published_at DESC, unit.title ASC, unit.id ASC
	`, languageCode, unitType, level)
	if err != nil { return nil, err }
	defer rows.Close()
	units := make([]Unit, 0)
	for rows.Next() {
		unit, err := scanUnit(rows)
		if err != nil { return nil, err }
		units = append(units, unit)
	}
	return units, rows.Err()
}

func (r *Repository) GetUnit(ctx context.Context, languageCode, slug string) (Unit, error) {
	var unit Unit
	var orthographyID sql.NullString
	var rawSections string
	err := r.db.QueryRow(ctx, `
		SELECT id::text, language_code, orthography_id::text, slug, unit_type,
			title, summary, level, estimated_minutes, sections::text,
			sort_order, version, published_at
		FROM language_learning_units
		WHERE language_code = $1 AND slug = $2 AND publication_status = 'published'
			AND (orthography_id IS NULL OR EXISTS (
				SELECT 1 FROM orthographies
				WHERE orthographies.id = language_learning_units.orthography_id
					AND orthographies.publication_status = 'published'
			))
		ORDER BY version DESC
		LIMIT 1
	`, languageCode, slug).Scan(
		&unit.ID, &unit.LanguageCode, &orthographyID, &unit.Slug, &unit.Type,
		&unit.Title, &unit.Summary, &unit.Level, &unit.EstimatedMinutes,
		&rawSections, &unit.SortOrder, &unit.Version, &unit.PublishedAt,
	)
	if errors.Is(err, pgx.ErrNoRows) { return Unit{}, ErrNotFound }
	if err != nil { return Unit{}, err }
	if orthographyID.Valid { unit.OrthographyID = &orthographyID.String }
	if err := json.Unmarshal([]byte(rawSections), &unit.Sections); err != nil {
		return Unit{}, errors.New("invalid published learning sections")
	}
	if unit.Sections == nil { unit.Sections = []Section{} }
	return unit, nil
}

func (r *Repository) GetReference(ctx context.Context, languageCode string) (Reference, error) {
	result := Reference{Graphemes: []Grapheme{}, Rules: []Rule{}}
	var orthography Orthography
	var notes sql.NullString
	err := r.db.QueryRow(ctx, `
		SELECT id::text, name, version, notes
		FROM orthographies
		WHERE language_code = $1 AND publication_status = 'published'
		ORDER BY is_default DESC, created_at DESC, id ASC
		LIMIT 1
	`, languageCode).Scan(&orthography.ID, &orthography.Name, &orthography.Version, &notes)
	if errors.Is(err, pgx.ErrNoRows) { return result, nil }
	if err != nil { return Reference{}, err }
	if notes.Valid { orthography.Notes = &notes.String }
	result.Orthography = &orthography

	graphemeRows, err := r.db.Query(ctx, `
		SELECT id::text, grapheme, phoneme, display_name, example_text,
			example_translation, sort_order
		FROM language_graphemes
		WHERE orthography_id = $1::uuid AND publication_status = 'published'
		ORDER BY sort_order ASC, grapheme ASC, id ASC
	`, orthography.ID)
	if err != nil { return Reference{}, err }
	for graphemeRows.Next() {
		var item Grapheme
		var phoneme, displayName, exampleText, exampleTranslation sql.NullString
		if err := graphemeRows.Scan(&item.ID, &item.Grapheme, &phoneme, &displayName,
			&exampleText, &exampleTranslation, &item.SortOrder); err != nil {
			graphemeRows.Close()
			return Reference{}, err
		}
		item.Phoneme = nullable(phoneme)
		item.DisplayName = nullable(displayName)
		item.ExampleText = nullable(exampleText)
		item.ExampleTranslation = nullable(exampleTranslation)
		result.Graphemes = append(result.Graphemes, item)
	}
	if err := graphemeRows.Err(); err != nil { graphemeRows.Close(); return Reference{}, err }
	graphemeRows.Close()

	ruleRows, err := r.db.Query(ctx, `
		SELECT id::text, slug, title, explanation, examples::text, sort_order
		FROM orthography_rules
		WHERE orthography_id = $1::uuid AND publication_status = 'published'
		ORDER BY sort_order ASC, title ASC, id ASC
	`, orthography.ID)
	if err != nil { return Reference{}, err }
	defer ruleRows.Close()
	for ruleRows.Next() {
		var item Rule
		var examples string
		if err := ruleRows.Scan(&item.ID, &item.Slug, &item.Title, &item.Explanation, &examples, &item.SortOrder); err != nil {
			return Reference{}, err
		}
		if err := json.Unmarshal([]byte(examples), &item.Examples); err != nil {
			return Reference{}, errors.New("invalid published orthography examples")
		}
		if item.Examples == nil { item.Examples = []string{} }
		result.Rules = append(result.Rules, item)
	}
	return result, ruleRows.Err()
}

type scanner interface { Scan(...any) error }

func scanUnit(row scanner) (Unit, error) {
	var unit Unit
	var orthographyID sql.NullString
	var rawSections string
	if err := row.Scan(
		&unit.ID, &unit.LanguageCode, &orthographyID, &unit.Slug, &unit.Type,
		&unit.Title, &unit.Summary, &unit.Level, &unit.EstimatedMinutes,
		&rawSections, &unit.SortOrder, &unit.Version, &unit.PublishedAt,
	); err != nil { return Unit{}, err }
	if orthographyID.Valid { unit.OrthographyID = &orthographyID.String }
	if err := json.Unmarshal([]byte(rawSections), &unit.Sections); err != nil {
		return Unit{}, errors.New("invalid published learning sections")
	}
	if unit.Sections == nil { unit.Sections = []Section{} }
	return unit, nil
}

func nullable(value sql.NullString) *string {
	if !value.Valid { return nil }
	result := strings.TrimSpace(value.String)
	return &result
}
