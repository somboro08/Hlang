package corpus

import (
	"context"
	"database/sql"
	"encoding/base64"
	"encoding/json"
	"errors"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

type Language struct {
	Code     string  `json:"code"`
	Name     string  `json:"name"`
	Endonym  *string `json:"endonym,omitempty"`
	IsActive bool    `json:"is_active"`
}

type Item struct {
	ID            string  `json:"id"`
	LanguageCode  string  `json:"language_code"`
	Type          string  `json:"type"`
	Text          string  `json:"text"`
	Description   *string `json:"description,omitempty"`
	CategoryID    *string `json:"category_id,omitempty"`
	CategoryLabel *string `json:"category_label,omitempty"`
}

type Sense struct {
	ID           string  `json:"id"`
	Definition   string  `json:"definition"`
	PartOfSpeech *string `json:"part_of_speech,omitempty"`
	UsageNote    *string `json:"usage_note,omitempty"`
	DialectID    *string `json:"dialect_id,omitempty"`
	SortOrder    int     `json:"sort_order"`
}

type Translation struct {
	ID           string  `json:"id"`
	LanguageCode string  `json:"language_code"`
	Text         string  `json:"text"`
	Status       string  `json:"status"`
	DialectID    *string `json:"dialect_id,omitempty"`
	OrthographyID *string `json:"orthography_id,omitempty"`
}

type Example struct {
	ID                 string  `json:"id"`
	SourceLanguageCode *string `json:"source_language_code,omitempty"`
	SourceText         *string `json:"source_text,omitempty"`
	TargetLanguageCode *string `json:"target_language_code,omitempty"`
	TargetText         *string `json:"target_text,omitempty"`
	Context            *string `json:"context,omitempty"`
}

type Relation struct {
	ID string `json:"id"`
	RelationKind string `json:"relation_kind"`
	Note *string `json:"note,omitempty"`
	RelatedItemID string `json:"related_item_id"`
	RelatedLanguageCode string `json:"related_language_code"`
	RelatedText string `json:"related_text"`
	Direction string `json:"direction"`
}

type Variant struct {
	ID string `json:"id"`
	Form string `json:"form"`
	VariantKind string `json:"variant_kind"`
	DialectID *string `json:"dialect_id,omitempty"`
	OrthographyID *string `json:"orthography_id,omitempty"`
	Note *string `json:"note,omitempty"`
}

type ItemDetail struct {
	Item
	Senses []Sense `json:"senses"`
	Translations []Translation `json:"translations"`
	Examples []Example `json:"examples"`
	Relations []Relation `json:"relations"`
	Variants []Variant `json:"variants"`
}


type Category struct {
	ID string `json:"id"`
	LanguageCode *string `json:"language_code,omitempty"`
	ParentID *string `json:"parent_id,omitempty"`
	Slug string `json:"slug"`
	Label string `json:"label"`
	Description *string `json:"description,omitempty"`
	SortOrder int `json:"sort_order"`
}

type ItemPage struct {
	Items []Item `json:"items"`
	NextCursor string `json:"next_cursor,omitempty"`
	HasMore bool `json:"has_more"`
}

type itemCursor struct {
	CreatedAt time.Time `json:"created_at"`
	ID string `json:"id"`
}

func encodeCursor(cursor itemCursor) (string, error) {
	payload, err := json.Marshal(cursor)
	if err != nil { return "", err }
	return base64.RawURLEncoding.EncodeToString(payload), nil
}

func decodeCursor(value string) (itemCursor, error) {
	var cursor itemCursor
	if value == "" { return cursor, nil }
	payload, err := base64.RawURLEncoding.DecodeString(value)
	if err != nil { return cursor, errors.New("invalid corpus cursor") }
	if err := json.Unmarshal(payload, &cursor); err != nil || cursor.CreatedAt.IsZero() || !validCursorUUID(cursor.ID) {
		return itemCursor{}, errors.New("invalid corpus cursor")
	}
	return cursor, nil
}


func validCursorUUID(value string) bool {
	if len(value) != 36 { return false }
	for index, char := range value {
		if index == 8 || index == 13 || index == 18 || index == 23 {
			if char != '-' { return false }
			continue
		}
		if !((char >= '0' && char <= '9') || (char >= 'a' && char <= 'f') || (char >= 'A' && char <= 'F')) {
			return false
		}
	}
	return true
}

func (r *Repository) ListCategories(ctx context.Context, languageCode string) ([]Category, error) {
	rows, err := r.db.Query(ctx, `
		SELECT id::text, language_code, parent_id::text, slug, label, description, sort_order
		FROM linguistic_categories
		WHERE is_active = true AND (language_code IS NULL OR language_code = $1)
		ORDER BY sort_order ASC, label ASC, id ASC
	`, languageCode)
	if err != nil { return nil, err }
	defer rows.Close()
	result := make([]Category, 0)
	for rows.Next() {
		var item Category
		var language, parent, description sql.NullString
		if err := rows.Scan(&item.ID, &language, &parent, &item.Slug, &item.Label, &description, &item.SortOrder); err != nil {
			return nil, err
		}
		item.LanguageCode = nullableString(language)
		item.ParentID = nullableString(parent)
		item.Description = nullableString(description)
		result = append(result, item)
	}
	return result, rows.Err()
}

func (r *Repository) ListItemsPage(ctx context.Context, languageCode, query, categoryID, itemType, rawCursor string, limit int) (ItemPage, error) {
	cursor, err := decodeCursor(rawCursor)
	if err != nil { return ItemPage{}, err }
	if limit < 1 || limit > 100 { return ItemPage{}, errors.New("invalid corpus page size") }
	query = strings.TrimSpace(query)
	rows, err := r.db.Query(ctx, `
		SELECT i.id::text, i.language_code, i.item_type, i.text, i.description,
			i.category_id::text, c.label, i.created_at
		FROM linguistic_items AS i
		LEFT JOIN linguistic_categories AS c ON c.id = i.category_id
		WHERE i.visibility = 'public'
			AND i.language_code = $1
			AND ($2 = '' OR i.text ILIKE '%' || $2 || '%'
				OR COALESCE(i.description, '') ILIKE '%' || $2 || '%'
				OR COALESCE(c.label, '') ILIKE '%' || $2 || '%')
			AND ($3 = '' OR i.category_id = NULLIF($3, '')::uuid)
			AND ($4 = '' OR i.item_type = $4)
			AND ($5::timestamptz IS NULL OR (i.created_at, i.id) < ($5::timestamptz, $6::uuid))
		ORDER BY i.created_at DESC, i.id DESC
		LIMIT $7
	`, languageCode, query, categoryID, itemType, nullableCursorTime(cursor), nullableCursorID(cursor), limit+1)
	if err != nil { return ItemPage{}, err }
	defer rows.Close()
	items := make([]Item, 0, limit+1)
	var lastCreated time.Time
	for rows.Next() {
		var item Item
		var description, categoryIDValue, categoryLabel sql.NullString
		var createdAt time.Time
		if err := rows.Scan(&item.ID, &item.LanguageCode, &item.Type, &item.Text, &description, &categoryIDValue, &categoryLabel, &createdAt); err != nil {
			return ItemPage{}, err
		}
		item.Description = nullableString(description)
		item.CategoryID = nullableString(categoryIDValue)
		item.CategoryLabel = nullableString(categoryLabel)
		items = append(items, item)
		lastCreated = createdAt
	}
	if err := rows.Err(); err != nil { return ItemPage{}, err }
	page := ItemPage{Items: items, HasMore: len(items) > limit}
	if page.HasMore {
		items = items[:limit]
		page.Items = items
		last := items[len(items)-1]
		// The cursor timestamp is retrieved from the same stable ordering by ID.
		err := r.db.QueryRow(ctx, `SELECT created_at FROM linguistic_items WHERE id = $1::uuid`, last.ID).Scan(&lastCreated)
		if err != nil { return ItemPage{}, err }
		page.NextCursor, err = encodeCursor(itemCursor{CreatedAt:lastCreated, ID:last.ID})
		if err != nil { return ItemPage{}, err }
	}
	return page, nil
}

func nullableCursorTime(cursor itemCursor) any {
	if cursor.CreatedAt.IsZero() { return nil }
	return cursor.CreatedAt
}
func nullableCursorID(cursor itemCursor) any {
	if cursor.ID == "" { return nil }
	return cursor.ID
}

type Repository struct {
	db *pgxpool.Pool
}

func NewRepository(db *pgxpool.Pool) *Repository {
	return &Repository{db: db}
}

func (r *Repository) ListLanguages(ctx context.Context) ([]Language, error) {
	rows, err := r.db.Query(ctx, `
		SELECT code, name, endonym, is_active
		FROM languages
		WHERE is_active = true
		ORDER BY name ASC, code ASC
	`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	languages := make([]Language, 0)
	for rows.Next() {
		var language Language
		var endonym sql.NullString
		if err := rows.Scan(&language.Code, &language.Name, &endonym, &language.IsActive); err != nil {
			return nil, err
		}
		if endonym.Valid {
			language.Endonym = &endonym.String
		}
		languages = append(languages, language)
	}
	return languages, rows.Err()
}

func (r *Repository) ListItems(ctx context.Context, languageCode, query string, limit int) ([]Item, error) {
	query = strings.TrimSpace(query)
	rows, err := r.db.Query(ctx, `
		SELECT i.id::text, i.language_code, i.item_type, i.text, i.description,
			i.category_id::text, c.label
		FROM linguistic_items AS i
		LEFT JOIN linguistic_categories AS c ON c.id = i.category_id
		WHERE i.visibility = 'public'
			AND i.language_code = $1
			AND ($2 = '' OR i.text ILIKE '%' || $2 || '%'
				OR COALESCE(i.description, '') ILIKE '%' || $2 || '%'
				OR COALESCE(c.label, '') ILIKE '%' || $2 || '%')
		ORDER BY i.created_at DESC, i.id DESC
		LIMIT $3
	`, languageCode, query, limit)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	items := make([]Item, 0)
	for rows.Next() {
		item, err := scanItem(rows)
		if err != nil {
			return nil, err
		}
		items = append(items, item)
	}
	return items, rows.Err()
}

func (r *Repository) GetItem(ctx context.Context, id string) (ItemDetail, error) {
	tx, err := r.db.BeginTx(ctx, pgx.TxOptions{
		IsoLevel:   pgx.RepeatableRead,
		AccessMode: pgx.ReadOnly,
	})
	if err != nil {
		return ItemDetail{}, err
	}
	defer tx.Rollback(ctx)

	row := tx.QueryRow(ctx, `
		SELECT i.id::text, i.language_code, i.item_type, i.text, i.description,
			i.category_id::text, c.label
		FROM linguistic_items AS i
		LEFT JOIN linguistic_categories AS c ON c.id = i.category_id
		WHERE i.id::text = $1 AND i.visibility = 'public'
	`, id)

	var detail ItemDetail
	var description, categoryID, categoryLabel sql.NullString
	if err := row.Scan(
		&detail.ID, &detail.LanguageCode, &detail.Type, &detail.Text,
		&description, &categoryID, &categoryLabel,
	); err != nil {
		return ItemDetail{}, err
	}
	if description.Valid {
		detail.Description = &description.String
	}
	if categoryID.Valid {
		detail.CategoryID = &categoryID.String
	}
	if categoryLabel.Valid {
		detail.CategoryLabel = &categoryLabel.String
	}

	detail.Senses = make([]Sense, 0)
	senseRows, err := tx.Query(ctx, `
		SELECT id::text, definition, part_of_speech, usage_note,
			dialect_id::text, sort_order
		FROM linguistic_senses
		WHERE item_id::text = $1
		ORDER BY sort_order ASC, created_at ASC
	`, id)
	if err != nil {
		return ItemDetail{}, err
	}
	for senseRows.Next() {
		var sense Sense
		var partOfSpeech, usageNote, dialectID sql.NullString
		if err := senseRows.Scan(
			&sense.ID, &sense.Definition, &partOfSpeech, &usageNote,
			&dialectID, &sense.SortOrder,
		); err != nil {
			senseRows.Close()
			return ItemDetail{}, err
		}
		sense.PartOfSpeech = nullableString(partOfSpeech)
		sense.UsageNote = nullableString(usageNote)
		sense.DialectID = nullableString(dialectID)
		detail.Senses = append(detail.Senses, sense)
	}
	if err := senseRows.Err(); err != nil {
		senseRows.Close()
		return ItemDetail{}, err
	}
	senseRows.Close()

	detail.Translations = make([]Translation, 0)
	translationRows, err := tx.Query(ctx, `
		SELECT id::text, language_code, text, status,
			dialect_id::text, orthography_id::text
		FROM translations
		WHERE item_id::text = $1 AND status = 'accepted'
		ORDER BY created_at ASC
	`, id)
	if err != nil {
		return ItemDetail{}, err
	}
	for translationRows.Next() {
		var translation Translation
		var dialectID, orthographyID sql.NullString
		if err := translationRows.Scan(
			&translation.ID, &translation.LanguageCode, &translation.Text,
			&translation.Status, &dialectID, &orthographyID,
		); err != nil {
			translationRows.Close()
			return ItemDetail{}, err
		}
		translation.DialectID = nullableString(dialectID)
		translation.OrthographyID = nullableString(orthographyID)
		detail.Translations = append(detail.Translations, translation)
	}
	if err := translationRows.Err(); err != nil {
		translationRows.Close()
		return ItemDetail{}, err
	}
	translationRows.Close()

	detail.Examples = make([]Example, 0)
	exampleRows, err := tx.Query(ctx, `
		SELECT id::text, source_language_code, source_text,
			target_language_code, target_text, context
		FROM linguistic_examples
		WHERE item_id::text = $1
		ORDER BY created_at ASC
	`, id)
	if err != nil {
		return ItemDetail{}, err
	}
	for exampleRows.Next() {
		var example Example
		var sourceLanguage, sourceText, targetLanguage, targetText, exampleContext sql.NullString
		if err := exampleRows.Scan(
			&example.ID, &sourceLanguage, &sourceText,
			&targetLanguage, &targetText, &exampleContext,
		); err != nil {
			exampleRows.Close()
			return ItemDetail{}, err
		}
		example.SourceLanguageCode = nullableString(sourceLanguage)
		example.SourceText = nullableString(sourceText)
		example.TargetLanguageCode = nullableString(targetLanguage)
		example.TargetText = nullableString(targetText)
		example.Context = nullableString(exampleContext)
		detail.Examples = append(detail.Examples, example)
	}
	if err := exampleRows.Err(); err != nil {
		exampleRows.Close()
		return ItemDetail{}, err
	}
	exampleRows.Close()

	detail.Relations = make([]Relation, 0)
	relationRows, err := tx.Query(ctx, `
		SELECT r.id::text, r.relation_kind, r.note,
			related.id::text, related.language_code, related.text,
			CASE WHEN r.from_item_id::text = $1 THEN 'outgoing' ELSE 'incoming' END
		FROM linguistic_relations r
		JOIN linguistic_items related
			ON related.id = CASE WHEN r.from_item_id::text = $1 THEN r.to_item_id ELSE r.from_item_id END
		WHERE (r.from_item_id::text = $1 OR r.to_item_id::text = $1)
			AND related.visibility = 'public'
		ORDER BY r.relation_kind ASC, related.text ASC, r.id ASC
	`, id)
	if err != nil {
		return ItemDetail{}, err
	}
	for relationRows.Next() {
		var relation Relation
		var note sql.NullString
		if err := relationRows.Scan(
			&relation.ID, &relation.RelationKind, &note,
			&relation.RelatedItemID, &relation.RelatedLanguageCode, &relation.RelatedText,
			&relation.Direction,
		); err != nil {
			relationRows.Close()
			return ItemDetail{}, err
		}
		relation.Note = nullableString(note)
		detail.Relations = append(detail.Relations, relation)
	}
	if err := relationRows.Err(); err != nil {
		relationRows.Close()
		return ItemDetail{}, err
	}
	relationRows.Close()

	detail.Variants = make([]Variant, 0)
	variantRows, err := tx.Query(ctx, `
		SELECT id::text, form, variant_kind, dialect_id::text, orthography_id::text, note
		FROM linguistic_variants
		WHERE item_id::text = $1
		ORDER BY variant_kind ASC, form ASC, id ASC
	`, id)
	if err != nil {
		return ItemDetail{}, err
	}
	for variantRows.Next() {
		var variant Variant
		var dialectID, orthographyID, note sql.NullString
		if err := variantRows.Scan(
			&variant.ID, &variant.Form, &variant.VariantKind,
			&dialectID, &orthographyID, &note,
		); err != nil {
			variantRows.Close()
			return ItemDetail{}, err
		}
		variant.DialectID = nullableString(dialectID)
		variant.OrthographyID = nullableString(orthographyID)
		variant.Note = nullableString(note)
		detail.Variants = append(detail.Variants, variant)
	}
	if err := variantRows.Err(); err != nil {
		variantRows.Close()
		return ItemDetail{}, err
	}
	variantRows.Close()

	if err := tx.Commit(ctx); err != nil {
		return ItemDetail{}, err
	}
	return detail, nil
}

type rowScanner interface {
	Scan(dest ...any) error
}

func scanItem(row rowScanner) (Item, error) {
	var item Item
	var description, categoryID, categoryLabel sql.NullString
	if err := row.Scan(
		&item.ID, &item.LanguageCode, &item.Type, &item.Text,
		&description, &categoryID, &categoryLabel,
	); err != nil {
		return Item{}, err
	}
	item.Description = nullableString(description)
	item.CategoryID = nullableString(categoryID)
	item.CategoryLabel = nullableString(categoryLabel)
	return item, nil
}

func nullableString(value sql.NullString) *string {
	if !value.Valid {
		return nil
	}
	result := value.String
	return &result
}
