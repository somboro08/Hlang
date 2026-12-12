package contribution

import (
	"context"
	"errors"
	"regexp"
	"strconv"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
)

var (
	ErrInvalidOralTradition = errors.New("invalid oral tradition record")
	ErrOralTraditionNotFound = errors.New("oral tradition record not found")
	ErrOralTraditionNotAllowed = errors.New("oral tradition operation not allowed")
)

var oralUUIDPattern = regexp.MustCompile(`^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$`)

type OralTraditionInput struct {
	LanguageCode string
	DialectID string
	RecordType string
	Title string
	OriginalText string
	TranslationText string
	ContextNote string
	Genre string
	SpeakerID string
	AudioContributionID string
	SourceReferenceID string
	AttributionMode string
}

type OralTraditionRecord struct {
	ID string `json:"id"`
	LanguageCode string `json:"language_code"`
	DialectID *string `json:"dialect_id,omitempty"`
	RecordType string `json:"record_type"`
	Title string `json:"title"`
	OriginalText string `json:"original_text"`
	TranslationText *string `json:"translation_text,omitempty"`
	ContextNote *string `json:"context_note,omitempty"`
	Genre *string `json:"genre,omitempty"`
	SpeakerID string `json:"speaker_id"`
	SpeakerName *string `json:"speaker_name,omitempty"`
	ContributorID *string `json:"contributor_id,omitempty"`
	AudioContributionID *string `json:"audio_contribution_id,omitempty"`
	AttributionMode string `json:"attribution_mode"`
	Visibility string `json:"visibility"`
	PublicationStatus string `json:"publication_status"`
	CreatedAt time.Time `json:"created_at"`
	UpdatedAt time.Time `json:"updated_at"`
	PublishedAt *time.Time `json:"published_at,omitempty"`
}

func validOralTraditionInput(in OralTraditionInput) bool {
	in.LanguageCode = strings.TrimSpace(in.LanguageCode)
	in.RecordType = strings.TrimSpace(in.RecordType)
	in.Title = strings.TrimSpace(in.Title)
	in.OriginalText = strings.TrimSpace(in.OriginalText)
	in.SpeakerID = strings.TrimSpace(in.SpeakerID)
	if len(in.LanguageCode) < 2 || len(in.LanguageCode) > 16 ||
		(in.RecordType != "proverb" && in.RecordType != "song") ||
		len(in.Title) < 1 || len(in.Title) > 180 ||
		len(in.OriginalText) < 1 || len(in.OriginalText) > 12000 ||
		len(in.TranslationText) > 12000 || len(in.ContextNote) > 4000 ||
		len(in.Genre) > 80 || !oralUUIDPattern.MatchString(in.SpeakerID) ||
		(in.AttributionMode != "" && in.AttributionMode != "named" && in.AttributionMode != "anonymous") {
		return false
	}
	for _, char := range in.LanguageCode {
		if !((char >= 'a' && char <= 'z') || (char >= '0' && char <= '9') || char == '-') {
			return false
		}
	}
	for _, id := range []string{in.DialectID, in.AudioContributionID, in.SourceReferenceID} {
		if strings.TrimSpace(id) != "" && !oralUUIDPattern.MatchString(strings.TrimSpace(id)) {
			return false
		}
	}
	return true
}

const oralTraditionColumns = `
	otr.id::text, otr.language_code, otr.dialect_id::text, otr.record_type,
	otr.title, otr.original_text, otr.translation_text, otr.context_note, otr.genre,
	otr.speaker_id::text,
	CASE WHEN otr.attribution_mode = 'named' THEN NULLIF(sp.display_name, '') ELSE NULL END,
	otr.contributor_id::text, otr.audio_contribution_id::text,
	otr.attribution_mode, otr.visibility, otr.publication_status,
	otr.created_at, otr.updated_at, otr.published_at
`

func scanOralTradition(row pgx.Row) (OralTraditionRecord, error) {
	var item OralTraditionRecord
	err := row.Scan(
		&item.ID, &item.LanguageCode, &item.DialectID, &item.RecordType,
		&item.Title, &item.OriginalText, &item.TranslationText, &item.ContextNote, &item.Genre,
		&item.SpeakerID, &item.SpeakerName, &item.ContributorID, &item.AudioContributionID,
		&item.AttributionMode, &item.Visibility, &item.PublicationStatus,
		&item.CreatedAt, &item.UpdatedAt, &item.PublishedAt,
	)
	return item, err
}

func (r *Repository) CreateOralTraditionRecord(ctx context.Context, contributorID string, in OralTraditionInput) (OralTraditionRecord, error) {
	in.LanguageCode = strings.TrimSpace(in.LanguageCode)
	in.RecordType = strings.TrimSpace(in.RecordType)
	in.Title = strings.TrimSpace(in.Title)
	in.OriginalText = strings.TrimSpace(in.OriginalText)
	in.TranslationText = strings.TrimSpace(in.TranslationText)
	in.ContextNote = strings.TrimSpace(in.ContextNote)
	in.Genre = strings.TrimSpace(in.Genre)
	in.SpeakerID = strings.TrimSpace(in.SpeakerID)
	in.AttributionMode = strings.TrimSpace(in.AttributionMode)
	if in.AttributionMode == "" {
		in.AttributionMode = "anonymous"
	}
	if !validOralTraditionInput(in) || contributorID == "" {
		return OralTraditionRecord{}, ErrInvalidOralTradition
	}

	var languageActive bool
	err := r.db.QueryRow(ctx, `SELECT is_active FROM languages WHERE code = $1`, in.LanguageCode).Scan(&languageActive)
	if errors.Is(err, pgx.ErrNoRows) || (err == nil && !languageActive) {
		return OralTraditionRecord{}, ErrInvalidOralTradition
	}
	if err != nil {
		return OralTraditionRecord{}, err
	}

	var speakerOwned bool
	err = r.db.QueryRow(ctx, `
		SELECT EXISTS (
			SELECT 1 FROM speaker_profiles
			WHERE id = $1::uuid AND user_id = $2::uuid
		)
	`, in.SpeakerID, contributorID).Scan(&speakerOwned)
	if err != nil {
		return OralTraditionRecord{}, err
	}
	if !speakerOwned {
		return OralTraditionRecord{}, ErrOralTraditionNotAllowed
	}

	var dialectID any
	if strings.TrimSpace(in.DialectID) != "" {
		var dialectValid bool
		err = r.db.QueryRow(ctx, `
			SELECT EXISTS (SELECT 1 FROM dialects WHERE id = $1::uuid AND language_code = $2)
		`, in.DialectID, in.LanguageCode).Scan(&dialectValid)
		if err != nil {
			return OralTraditionRecord{}, err
		}
		if !dialectValid {
			return OralTraditionRecord{}, ErrInvalidOralTradition
		}
		dialectID = in.DialectID
	}

	var audioID any
	if strings.TrimSpace(in.AudioContributionID) != "" {
		var audioOwned bool
		err = r.db.QueryRow(ctx, `
			SELECT EXISTS (
				SELECT 1 FROM audio_contributions
				WHERE id = $1::uuid AND contributor_id = $2::uuid
					AND speaker_id = $3::uuid
					AND status NOT IN ('pending_upload', 'quarantined', 'rejected')
			)
		`, in.AudioContributionID, contributorID, in.SpeakerID).Scan(&audioOwned)
		if err != nil {
			return OralTraditionRecord{}, err
		}
		if !audioOwned {
			return OralTraditionRecord{}, ErrOralTraditionNotAllowed
		}
		audioID = in.AudioContributionID
	}

	var sourceReferenceID any
	if strings.TrimSpace(in.SourceReferenceID) != "" {
		sourceReferenceID = in.SourceReferenceID
	}

	row := r.db.QueryRow(ctx, `
		INSERT INTO oral_tradition_records (
			language_code, dialect_id, record_type, title, original_text,
			translation_text, context_note, genre, speaker_id, contributor_id,
			audio_contribution_id, source_reference_id, attribution_mode
		) VALUES (
			$1, $2::uuid, $3, $4, $5, NULLIF($6, ''), NULLIF($7, ''),
			NULLIF($8, ''), $9::uuid, $10::uuid, $11::uuid, $12::uuid, $13
		)
		RETURNING id::text, language_code, dialect_id::text, record_type,
			title, original_text, translation_text, context_note, genre,
			speaker_id::text, NULL::text, contributor_id::text,
			audio_contribution_id::text, attribution_mode, visibility,
			publication_status, created_at, updated_at, published_at
	`, in.LanguageCode, dialectID, in.RecordType, in.Title, in.OriginalText,
		in.TranslationText, in.ContextNote, in.Genre, in.SpeakerID, contributorID,
		audioID, sourceReferenceID, in.AttributionMode)
	var item OralTraditionRecord
	err = row.Scan(
		&item.ID, &item.LanguageCode, &item.DialectID, &item.RecordType,
		&item.Title, &item.OriginalText, &item.TranslationText, &item.ContextNote, &item.Genre,
		&item.SpeakerID, &item.SpeakerName, &item.ContributorID, &item.AudioContributionID,
		&item.AttributionMode, &item.Visibility, &item.PublicationStatus,
		&item.CreatedAt, &item.UpdatedAt, &item.PublishedAt,
	)
	return item, err
}

func (r *Repository) ListMyOralTraditionRecords(ctx context.Context, contributorID string, limit int) ([]OralTraditionRecord, error) {
	if limit < 1 || limit > 100 {
		limit = 50
	}
	rows, err := r.db.Query(ctx, `
		SELECT `+oralTraditionColumns+`
		FROM oral_tradition_records otr
		JOIN speaker_profiles sp ON sp.id = otr.speaker_id
		WHERE otr.contributor_id = $1::uuid
		ORDER BY otr.created_at DESC, otr.id DESC
		LIMIT $2
	`, contributorID, limit)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	items := make([]OralTraditionRecord, 0)
	for rows.Next() {
		item, err := scanOralTradition(rows)
		if err != nil {
			return nil, err
		}
		items = append(items, item)
	}
	return items, rows.Err()
}

func (r *Repository) ListPublicOralTraditionRecords(ctx context.Context, languageCode, recordType string, limit int) ([]OralTraditionRecord, error) {
	if limit < 1 || limit > 100 {
		limit = 50
	}
	query := `
		SELECT `+oralTraditionColumns+`
		FROM oral_tradition_records otr
		JOIN speaker_profiles sp ON sp.id = otr.speaker_id
		JOIN LATERAL (
			SELECT sc.status
			FROM speaker_consents sc
			WHERE sc.speaker_id = otr.speaker_id
				AND sc.purpose = 'public_distribution'
			ORDER BY sc.created_at DESC, sc.id DESC
			LIMIT 1
		) distribution_consent ON distribution_consent.status = 'granted'
		WHERE otr.publication_status = 'published' AND otr.visibility = 'public'
	`
	args := []any{}
	if languageCode = strings.TrimSpace(languageCode); languageCode != "" {
		args = append(args, languageCode)
		query += ` AND otr.language_code = $1`
	}
	if recordType = strings.TrimSpace(recordType); recordType != "" {
		if recordType != "proverb" && recordType != "song" {
			return nil, ErrInvalidOralTradition
		}
		args = append(args, recordType)
		query += ` AND otr.record_type = $`+strconv.Itoa(len(args))
	}
	args = append(args, limit)
	query += ` ORDER BY otr.created_at DESC, otr.id DESC LIMIT $`+strconv.Itoa(len(args))
	rows, err := r.db.Query(ctx, query, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	items := make([]OralTraditionRecord, 0)
	for rows.Next() {
		item, err := scanOralTradition(rows)
		if err != nil {
			return nil, err
		}
		items = append(items, item)
	}
	return items, rows.Err()
}

func (r *Repository) SubmitOralTraditionRecord(ctx context.Context, contributorID, recordID string) error {
	tag, err := r.db.Exec(ctx, `
		UPDATE oral_tradition_records
		SET publication_status = 'under_review'
		WHERE id = $1::uuid AND contributor_id = $2::uuid
			AND publication_status IN ('draft', 'rejected')
	`, recordID, contributorID)
	if err != nil {
		return err
	}
	if tag.RowsAffected() == 0 {
		return ErrOralTraditionNotAllowed
	}
	return nil
}

func (r *Repository) DecideOralTraditionRecord(ctx context.Context, reviewerID, recordID, decision, note string) error {
	if decision != "approve" && decision != "reject" {
		return ErrInvalidOralTradition
	}
	note = strings.TrimSpace(note)
	if len(note) > 2000 {
		return ErrInvalidOralTradition
	}
	status := "rejected"
	visibility := "private"
	var publishedAt any
	if decision == "approve" {
		status = "published"
		visibility = "community"
		publishedAt = time.Now().UTC()
	}
	tx, err := r.db.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx)
	tag, err := tx.Exec(ctx, `
		UPDATE oral_tradition_records
		SET publication_status = $3, visibility = $4, reviewed_by = $2::uuid,
			reviewed_at = now(), published_at = $5
		WHERE id = $1::uuid AND publication_status = 'under_review'
			AND contributor_id <> $2::uuid
	`, recordID, reviewerID, status, visibility, publishedAt)
	if err != nil {
		return err
	}
	if tag.RowsAffected() == 0 {
		return ErrOralTraditionNotAllowed
	}
	_, err = tx.Exec(ctx, `
		INSERT INTO oral_tradition_reviews (oral_tradition_id, reviewer_id, decision, note)
		VALUES ($1::uuid, $2::uuid, $3, NULLIF($4, ''))
	`, recordID, reviewerID, decision, note)
	if err != nil {
		return err
	}
	return tx.Commit(ctx)
}


func (r *Repository) SetOralTraditionVisibility(ctx context.Context, contributorID, recordID, visibility string) error {
	if visibility != "community" && visibility != "public" {
		return ErrInvalidOralTradition
	}
	if visibility == "public" {
		var consentGranted bool
		err := r.db.QueryRow(ctx, `
			SELECT EXISTS (
				SELECT 1
				FROM oral_tradition_records otr
				JOIN speaker_consents sc ON sc.speaker_id = otr.speaker_id
				WHERE otr.id = $1::uuid AND otr.contributor_id = $2::uuid
					AND sc.purpose = 'public_distribution' AND sc.status = 'granted'
					AND sc.id = (
						SELECT latest.id FROM speaker_consents latest
						WHERE latest.speaker_id = otr.speaker_id
							AND latest.purpose = 'public_distribution'
						ORDER BY latest.created_at DESC, latest.id DESC
						LIMIT 1
					)
			)
		`, recordID, contributorID).Scan(&consentGranted)
		if err != nil {
			return err
		}
		if !consentGranted {
			return ErrOralTraditionNotAllowed
		}
	}
	tag, err := r.db.Exec(ctx, `
		UPDATE oral_tradition_records
		SET visibility = $3
		WHERE id = $1::uuid AND contributor_id = $2::uuid
			AND publication_status = 'published'
	`, recordID, contributorID, visibility)
	if err != nil {
		return err
	}
	if tag.RowsAffected() == 0 {
		return ErrOralTraditionNotAllowed
	}
	return nil
}


func (r *Repository) ListOralTraditionReviewQueue(ctx context.Context, limit int) ([]OralTraditionRecord, error) {
	if limit < 1 || limit > 100 {
		limit = 50
	}
	rows, err := r.db.Query(ctx, `
		SELECT `+oralTraditionColumns+`
		FROM oral_tradition_records otr
		JOIN speaker_profiles sp ON sp.id = otr.speaker_id
		WHERE otr.publication_status = 'under_review'
		ORDER BY otr.created_at ASC, otr.id ASC
		LIMIT $1
	`, limit)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	items := make([]OralTraditionRecord, 0)
	for rows.Next() {
		item, err := scanOralTradition(rows)
		if err != nil {
			return nil, err
		}
		items = append(items, item)
	}
	return items, rows.Err()
}
