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
	Status string `json:"status"`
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
			sort_order, version, published_at, publication_status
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
			sort_order, version, published_at, publication_status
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
		&rawSections, &unit.SortOrder, &unit.Version, &unit.PublishedAt, &unit.Status,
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
		&rawSections, &unit.SortOrder, &unit.Version, &unit.PublishedAt, &unit.Status,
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


// EditorialInput is a validated learning unit draft supplied by an authorized author.
type EditorialInput struct {
	LanguageCode string
	OrthographyID string
	Slug string
	Type string
	Title string
	Summary string
	Level string
	EstimatedMinutes int
	Sections []Section
	SortOrder int
}

var ErrInvalidEditorialInput = errors.New("invalid editorial input")
var ErrEditorialConflict = errors.New("editorial state conflict")

func (r *Repository) CreateDraft(ctx context.Context, authorID string, input EditorialInput) (Unit, error) {
	if err := validateEditorialInput(input); err != nil { return Unit{}, err }
	sections, err := json.Marshal(input.Sections)
	if err != nil { return Unit{}, ErrInvalidEditorialInput }
	var unit Unit
	var orthographyID sql.NullString
	var rawSections string
	err = r.db.QueryRow(ctx, `
		INSERT INTO language_learning_units
			(language_code, orthography_id, slug, unit_type, title, summary, level,
			 estimated_minutes, sections, sort_order, publication_status, version, created_by)
		VALUES ($1, NULLIF($2, '')::uuid, $3, $4, $5, $6, $7, $8, $9::jsonb, $10,
			'draft', COALESCE((SELECT MAX(version) + 1 FROM language_learning_units
				WHERE language_code = $1 AND slug = $3), 1), $11::uuid)
		RETURNING id::text, language_code, orthography_id::text, slug, unit_type, title,
			summary, level, estimated_minutes, sections::text, sort_order, version,
			COALESCE(published_at, now()), publication_status
	`, input.LanguageCode, input.OrthographyID, input.Slug, input.Type, input.Title,
		input.Summary, input.Level, input.EstimatedMinutes, sections, input.SortOrder, authorID).Scan(
		&unit.ID, &unit.LanguageCode, &orthographyID, &unit.Slug, &unit.Type, &unit.Title,
		&unit.Summary, &unit.Level, &unit.EstimatedMinutes, &rawSections, &unit.SortOrder,
		&unit.Version, &unit.PublishedAt, &unit.Status)
	if err != nil { return Unit{}, err }
	if orthographyID.Valid { unit.OrthographyID = &orthographyID.String }
	if err := json.Unmarshal([]byte(rawSections), &unit.Sections); err != nil { return Unit{}, err }
	return unit, nil
}

func (r *Repository) UpdateDraft(ctx context.Context, authorID, id string, input EditorialInput) (Unit, error) {
	if !validUUIDString(id) || !validUUIDString(authorID) { return Unit{}, ErrInvalidEditorialInput }
	if err := validateEditorialInput(input); err != nil { return Unit{}, err }
	sections, err := json.Marshal(input.Sections)
	if err != nil { return Unit{}, ErrInvalidEditorialInput }
	var unit Unit
	var orthographyID sql.NullString
	var rawSections string
	err = r.db.QueryRow(ctx, `
		UPDATE language_learning_units SET
			language_code=$3, orthography_id=NULLIF($4, '')::uuid, slug=$5, unit_type=$6,
			title=$7, summary=$8, level=$9, estimated_minutes=$10, sections=$11::jsonb,
			sort_order=$12, updated_at=now()
		WHERE id=$1::uuid AND created_by=$2::uuid AND publication_status='draft'
		RETURNING id::text, language_code, orthography_id::text, slug, unit_type, title,
			summary, level, estimated_minutes, sections::text, sort_order, version,
			COALESCE(published_at, now()), publication_status
	`, id, authorID, input.LanguageCode, input.OrthographyID, input.Slug, input.Type,
		input.Title, input.Summary, input.Level, input.EstimatedMinutes, sections, input.SortOrder).Scan(
		&unit.ID, &unit.LanguageCode, &orthographyID, &unit.Slug, &unit.Type, &unit.Title,
		&unit.Summary, &unit.Level, &unit.EstimatedMinutes, &rawSections, &unit.SortOrder,
		&unit.Version, &unit.PublishedAt, &unit.Status)
	if errors.Is(err, pgx.ErrNoRows) { return Unit{}, ErrEditorialConflict }
	if err != nil { return Unit{}, err }
	if orthographyID.Valid { unit.OrthographyID = &orthographyID.String }
	if err := json.Unmarshal([]byte(rawSections), &unit.Sections); err != nil { return Unit{}, err }
	return unit, nil
}

func (r *Repository) SubmitForReview(ctx context.Context, authorID, id string) error {
	tag, err := r.db.Exec(ctx, `
		UPDATE language_learning_units SET publication_status='under_review', updated_at=now()
		WHERE id=$1::uuid AND created_by=$2::uuid AND publication_status='draft'
	`, id, authorID)
	if err != nil { return err }
	if tag.RowsAffected() != 1 { return ErrEditorialConflict }
	return nil
}

func (r *Repository) ListEditorial(ctx context.Context, userID string, reviewer bool) ([]Unit, error) {
	statusFilter := "created_by = $1::uuid"
	if reviewer { statusFilter = "publication_status = 'under_review' AND created_by <> $1::uuid" }
	query := `
		SELECT id::text, language_code, orthography_id::text, slug, unit_type,
			title, summary, level, estimated_minutes, sections::text, sort_order,
			version, COALESCE(published_at, created_at), publication_status
		FROM language_learning_units WHERE `+statusFilter+`
		ORDER BY updated_at DESC, id DESC LIMIT 100
	`
	rows, err := r.db.Query(ctx, query, userID)
	if err != nil { return nil, err }
	defer rows.Close()
	result := make([]Unit, 0)
	for rows.Next() { item, err := scanUnit(rows); if err != nil { return nil, err }; result=append(result,item) }
	return result, rows.Err()
}

type ReviewEvent struct {
	ID string `json:"id"`
	UnitID string `json:"unit_id"`
	ReviewerID string `json:"reviewer_id"`
	Decision string `json:"decision"`
	Note string `json:"note"`
	CreatedAt time.Time `json:"created_at"`
}

var ErrInvalidReviewDecision = errors.New("invalid editorial review decision")

func validateReviewDecision(publish bool, note string) error {
	if len(note) > 4000 || (!publish && len(strings.TrimSpace(note)) == 0) {
		return ErrInvalidReviewDecision
	}
	return nil
}

func (r *Repository) DecideReview(ctx context.Context, reviewerID, id string, publish bool, note string) error {
	if !validUUIDString(reviewerID) || !validUUIDString(id) || validateReviewDecision(publish, note) != nil {
		return ErrInvalidReviewDecision
	}
	tx, err := r.db.Begin(ctx)
	if err != nil { return err }
	defer func() { _ = tx.Rollback(ctx) }()

	var authorID string
	if err := tx.QueryRow(ctx, `SELECT created_by::text FROM language_learning_units
		WHERE id=$1::uuid AND publication_status='under_review' FOR UPDATE`, id).Scan(&authorID); err != nil {
		if errors.Is(err, pgx.ErrNoRows) { return ErrEditorialConflict }
		return err
	}
	if authorID == reviewerID { return ErrEditorialConflict }

	decision, status := "changes_requested", "draft"
	if publish { decision, status = "approved", "published" }
	if _, err := tx.Exec(ctx, `INSERT INTO language_learning_reviews
		(unit_id, reviewer_id, decision, note) VALUES ($1::uuid, $2::uuid, $3, $4)`,
		id, reviewerID, decision, strings.TrimSpace(note)); err != nil { return err }

	var updateErr error
	if publish {
		_, updateErr = tx.Exec(ctx, `UPDATE language_learning_units SET
			publication_status=$2, reviewed_by=$3::uuid, reviewed_at=now(),
			published_at=now(), updated_at=now()
			WHERE id=$1::uuid AND publication_status='under_review'`, id, status, reviewerID)
	} else {
		_, updateErr = tx.Exec(ctx, `UPDATE language_learning_units SET
			publication_status=$2, reviewed_by=$3::uuid, reviewed_at=now(),
			published_at=NULL, updated_at=now()
			WHERE id=$1::uuid AND publication_status='under_review'`, id, status, reviewerID)
	}
	if updateErr != nil { return updateErr }
	return tx.Commit(ctx)
}

func (r *Repository) ListReviewHistory(ctx context.Context, unitID, userID string, reviewer bool) ([]ReviewEvent, error) {
	if !validUUIDString(unitID) || !validUUIDString(userID) { return nil, ErrNotFound }
	var owned bool
	if err := r.db.QueryRow(ctx, `SELECT EXISTS(
		SELECT 1 FROM language_learning_units WHERE id=$1::uuid AND created_by=$2::uuid
	)`, unitID, userID).Scan(&owned); err != nil { return nil, err }
	if !owned && !reviewer { return nil, ErrNotFound }
	rows, err := r.db.Query(ctx, `SELECT id::text, unit_id::text, reviewer_id::text,
		decision, note, created_at FROM language_learning_reviews
		WHERE unit_id=$1::uuid ORDER BY created_at ASC, id ASC`, unitID)
	if err != nil { return nil, err }
	defer rows.Close()
	result := make([]ReviewEvent, 0)
	for rows.Next() {
		var event ReviewEvent
		if err := rows.Scan(&event.ID, &event.UnitID, &event.ReviewerID,
			&event.Decision, &event.Note, &event.CreatedAt); err != nil { return nil, err }
		result = append(result, event)
	}
	return result, rows.Err()
}

func validateEditorialInput(input EditorialInput) error {
	if !validLanguageCode(input.LanguageCode) || !validEditorialSlug(input.Slug) ||
		!validEditorialType(input.Type) || len(strings.TrimSpace(input.Title)) < 2 ||
		len(input.Title) > 120 || len(input.Summary) > 500 ||
		!validEditorialLevel(input.Level) || input.EstimatedMinutes < 1 ||
		input.EstimatedMinutes > 240 || len(input.Sections) == 0 || len(input.Sections) > 40 {
		return ErrInvalidEditorialInput
	}
	for _, section := range input.Sections {
		if len(strings.TrimSpace(section.Title)) < 1 || len(section.Title) > 120 ||
			len(section.Body) > 8000 || len(section.Examples) > 20 { return ErrInvalidEditorialInput }
		for _, example := range section.Examples { if len(example) > 1000 { return ErrInvalidEditorialInput } }
	}
	if input.OrthographyID != "" && !validUUIDString(input.OrthographyID) { return ErrInvalidEditorialInput }
	return nil
}

func validEditorialSlug(value string) bool {
	if len(value) < 2 || len(value) > 80 { return false }
	for _, ch := range value { if !((ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9') || ch == '-') { return false } }
	return true
}
func validEditorialType(value string) bool {
	switch value { case "alphabet", "orthography", "grammar", "vocabulary", "exercise": return true }; return false
}
func validEditorialLevel(value string) bool {
	switch value { case "beginner", "intermediate", "advanced": return true }; return false
}
func validLanguageCode(value string) bool {
	if len(value) < 2 || len(value) > 16 { return false }
	for _, ch := range value { if !((ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9') || ch == '-') { return false } }
	return true
}
func validUUIDString(value string) bool {
	if len(value) != 36 { return false }
	for i, ch := range value {
		if i==8 || i==13 || i==18 || i==23 { if ch!='-' { return false }; continue }
		if !((ch>='0'&&ch<='9')||(ch>='a'&&ch<='f')||(ch>='A'&&ch<='F')) { return false }
	}
	return true
}
