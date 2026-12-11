package corpus

import (
 "context"
 "database/sql"
 "strings"

 "github.com/jackc/pgx/v5/pgxpool"
)

type Language struct {
 Code string `json:"code"`
 Name string `json:"name"`
 Endonym *string `json:"endonym,omitempty"`
 IsActive bool `json:"is_active"`
}
type Item struct {
 ID string `json:"id"`
 LanguageCode string `json:"language_code"`
 Type string `json:"type"`
 Text string `json:"text"`
 Description *string `json:"description,omitempty"`
 CategoryID *string `json:"category_id,omitempty"`
 CategoryLabel *string `json:"category_label,omitempty"`
}
type Repository struct { db *pgxpool.Pool }
func NewRepository(db *pgxpool.Pool) *Repository { return &Repository{db: db} }

func (r *Repository) ListLanguages(ctx context.Context) ([]Language, error) {
 rows, err := r.db.Query(ctx, `
  SELECT code, name, endonym, is_active
  FROM languages WHERE is_active = true
  ORDER BY name ASC, code ASC
 `)
 if err != nil { return nil, err }
 defer rows.Close()
 languages := make([]Language, 0)
 for rows.Next() {
  var language Language
  var endonym sql.NullString
  if err := rows.Scan(&language.Code, &language.Name, &endonym, &language.IsActive); err != nil { return nil, err }
  if endonym.Valid { language.Endonym = &endonym.String }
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
 if err != nil { return nil, err }
 defer rows.Close()
 items := make([]Item, 0)
 for rows.Next() {
  var item Item
  var description, categoryID, categoryLabel sql.NullString
  if err := rows.Scan(&item.ID, &item.LanguageCode, &item.Type, &item.Text, &description, &categoryID, &categoryLabel); err != nil { return nil, err }
  if description.Valid { item.Description = &description.String }
  if categoryID.Valid { item.CategoryID = &categoryID.String }
  if categoryLabel.Valid { item.CategoryLabel = &categoryLabel.String }
  items = append(items, item)
 }
 return items, rows.Err()
}
