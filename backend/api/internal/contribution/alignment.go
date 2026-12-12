package contribution

import (
	"context"
	"errors"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
)

var (
	ErrInvalidAudioAlignment = errors.New("invalid audio alignment")
	ErrAudioAlignmentNotAllowed = errors.New("audio alignment not allowed")
)

type AudioSegmentInput struct {
	SegmentIndex int
	StartMS int
	EndMS int
	Text string
	LanguageCode string
	ItemID string
}

type AudioSegment struct {
	ID string `json:"id"`
	SegmentIndex int `json:"segment_index"`
	StartMS int `json:"start_ms"`
	EndMS int `json:"end_ms"`
	Text string `json:"text"`
	LanguageCode string `json:"language_code"`
	ItemID *string `json:"item_id,omitempty"`
	AlignmentStatus string `json:"alignment_status"`
	CreatedAt time.Time `json:"created_at"`
}

func validAudioSegments(segments []AudioSegmentInput, durationMS int, languageCode string) bool {
	if len(segments) == 0 || len(segments) > 300 || durationMS < 1 ||
		len(languageCode) < 2 || len(languageCode) > 16 {
		return false
	}
	for _, char := range languageCode {
		if !((char >= 'a' && char <= 'z') || (char >= '0' && char <= '9') || char == '-') {
			return false
		}
	}
	lastEnd := 0
	for i := range segments {
		segment := &segments[i]
		segment.Text = strings.TrimSpace(segment.Text)
		if segment.SegmentIndex != i || segment.StartMS < 0 ||
			segment.EndMS <= segment.StartMS || segment.EndMS > durationMS ||
			(i > 0 && segment.StartMS < lastEnd) ||
			segment.Text == "" || len(segment.Text) > 1000 ||
			segment.LanguageCode != languageCode {
			return false
		}
		lastEnd = segment.EndMS
	}
	return true
}

func (r *Repository) ListAudioSegments(ctx context.Context, contributorID, audioID string) ([]AudioSegment, error) {
	var ownerID string
	err := r.db.QueryRow(ctx, `
		SELECT contributor_id::text FROM audio_contributions
		WHERE id = $1::uuid
	`, audioID).Scan(&ownerID)
	if errors.Is(err, pgx.ErrNoRows) { return nil, ErrAudioAlignmentNotAllowed }
	if err != nil { return nil, err }
	if ownerID != contributorID { return nil, ErrAudioAlignmentNotAllowed }

	rows, err := r.db.Query(ctx, `
		SELECT id::text, segment_index, start_ms, end_ms, COALESCE(text, ''),
			COALESCE(language_code, ''), COALESCE(item_id::text, ''), alignment_status, created_at
		FROM audio_segments
		WHERE audio_contribution_id = $1::uuid
		ORDER BY segment_index ASC
	`, audioID)
	if err != nil { return nil, err }
	defer rows.Close()
	result := make([]AudioSegment, 0, 16)
	for rows.Next() {
		var item AudioSegment
		var itemID string
		if err := rows.Scan(&item.ID, &item.SegmentIndex, &item.StartMS, &item.EndMS,
			&item.Text, &item.LanguageCode, &itemID, &item.AlignmentStatus, &item.CreatedAt); err != nil {
			return nil, err
		}
		if itemID != "" { item.ItemID = &itemID }
		result = append(result, item)
	}
	return result, rows.Err()
}

// ReplaceAudioSegments replaces the complete alignment atomically. The author
// can edit only their own community-verified recording; segment order, bounds,
// language and text are validated before any previous alignment is removed.
func (r *Repository) ReplaceAudioSegments(ctx context.Context, contributorID, audioID string, segments []AudioSegmentInput) ([]AudioSegment, error) {
	if len(segments) == 0 || len(segments) > 300 {
		return nil, ErrInvalidAudioAlignment
	}
	tx, err := r.db.BeginTx(ctx, pgx.TxOptions{})
	if err != nil { return nil, err }
	defer tx.Rollback(ctx)

	var ownerID, status, languageCode string
	var durationMS int
	err = tx.QueryRow(ctx, `
		SELECT contributor_id::text, status, COALESCE(language_code, ''), duration_ms
		FROM audio_contributions WHERE id = $1::uuid FOR UPDATE
	`, audioID).Scan(&ownerID, &status, &languageCode, &durationMS)
	if errors.Is(err, pgx.ErrNoRows) { return nil, ErrAudioAlignmentNotAllowed }
	if err != nil { return nil, err }
	if ownerID != contributorID || (status != "community_verified" && status != "alignment_pending" && status != "text_aligned") {
		return nil, ErrAudioAlignmentNotAllowed
	}
	for i := range segments {
		segments[i].Text = strings.TrimSpace(segments[i].Text)
	}
	if !validAudioSegments(segments, durationMS, languageCode) {
		return nil, ErrInvalidAudioAlignment
	}

	for _, segment := range segments {
		if segment.ItemID == "" { continue }
		var matches bool
		err = tx.QueryRow(ctx, `
			SELECT EXISTS(SELECT 1 FROM linguistic_items WHERE id = $1::uuid AND language_code = $2)
		`, segment.ItemID, languageCode).Scan(&matches)
		if err != nil { return nil, err }
		if !matches { return nil, ErrInvalidAudioAlignment }
	}

	if _, err = tx.Exec(ctx, `DELETE FROM audio_segments WHERE audio_contribution_id = $1::uuid`, audioID); err != nil {
		return nil, err
	}
	result := make([]AudioSegment, 0, len(segments))
	for _, segment := range segments {
		var item AudioSegment
		var itemID string
		err = tx.QueryRow(ctx, `
			INSERT INTO audio_segments (
				audio_contribution_id, item_id, segment_index, start_ms, end_ms,
				text, language_code, alignment_status
			) VALUES ($1::uuid, NULLIF($2, '')::uuid, $3, $4, $5, $6, $7, 'aligned')
			RETURNING id::text, segment_index, start_ms, end_ms, COALESCE(text, ''),
				COALESCE(language_code, ''), COALESCE(item_id::text, ''), alignment_status, created_at
		`, audioID, segment.ItemID, segment.SegmentIndex, segment.StartMS,
			segment.EndMS, segment.Text, segment.LanguageCode).Scan(
			&item.ID, &item.SegmentIndex, &item.StartMS, &item.EndMS, &item.Text,
			&item.LanguageCode, &itemID, &item.AlignmentStatus, &item.CreatedAt,
		)
		if err != nil { return nil, err }
		if itemID != "" { item.ItemID = &itemID }
		result = append(result, item)
	}
	if _, err = tx.Exec(ctx, `
		UPDATE audio_contributions SET status = 'text_aligned', updated_at = now()
		WHERE id = $1::uuid
	`, audioID); err != nil { return nil, err }
	if _, err = tx.Exec(ctx, `
		INSERT INTO contribution_events (entity_type, entity_id, actor_id, event_type, next_state, metadata)
		VALUES ('audio', $1::uuid, $2::uuid, 'alignment_replaced',
			jsonb_build_object('status', 'text_aligned'),
			jsonb_build_object('segment_count', $3))
	`, audioID, contributorID, len(segments)); err != nil { return nil, err }

	if err := tx.Commit(ctx); err != nil { return nil, err }
	return result, nil
}
