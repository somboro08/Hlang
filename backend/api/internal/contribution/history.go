package contribution

import (
	"context"
	"time"
)

type MyContribution struct {
	ID string `json:"id"`
	Kind string `json:"kind"`
	SourceText string `json:"source_text"`
	ProposedText string `json:"proposed_text"`
	Status string `json:"status"`
	ReviewStatus string `json:"review_status"`
	ApproveVotes int16 `json:"approve_votes"`
	RejectVotes int16 `json:"reject_votes"`
	NeedsRevisionVotes int16 `json:"needs_revision_votes"`
	ReviewFeedback string `json:"review_feedback"`
	LanguageCode string `json:"language_code"`
	DurationMS int `json:"duration_ms"`
	CreatedAt time.Time `json:"created_at"`
}

func (r *Repository) ListMyContributions(ctx context.Context, contributorID string, limit int) ([]MyContribution, error) {
	rows, err := r.db.Query(ctx, `
		WITH own_contributions AS (
			SELECT tr.id, 'translation'::text AS kind, li.text AS source_text,
				tr.text AS proposed_text, tr.status, tr.language_code, 0::integer AS duration_ms, tr.created_at
			FROM translations tr
			JOIN linguistic_items li ON li.id = tr.item_id
			WHERE tr.contributor_id = $1::uuid
			UNION ALL
			SELECT ac.id, 'audio'::text AS kind,
				COALESCE(ac.source_text, li.text, '') AS source_text,
				COALESCE(ac.target_text, '') AS proposed_text,
				ac.status, COALESCE(ac.language_code, ''), ac.duration_ms, ac.created_at
			FROM audio_contributions ac
			LEFT JOIN linguistic_items li ON li.id = ac.item_id
			WHERE ac.contributor_id = $1::uuid
		)
		SELECT own.id::text, own.kind, own.source_text, own.proposed_text,
			own.status, COALESCE(rt.status, own.status), own.language_code, own.duration_ms,
			COALESCE(v.approve_votes, 0)::smallint,
			COALESCE(v.reject_votes, 0)::smallint,
			COALESCE(v.revision_votes, 0)::smallint,
			COALESCE(v.revision_feedback, ''),
			own.created_at
		FROM own_contributions own
		LEFT JOIN LATERAL (
			SELECT id, status FROM review_tasks
			WHERE (translation_id = own.id AND own.kind = 'translation')
				OR (audio_contribution_id = own.id AND own.kind = 'audio')
			ORDER BY created_at DESC, id DESC LIMIT 1
		) rt ON true
		LEFT JOIN LATERAL (
			SELECT count(*) FILTER (WHERE decision = 'approve') AS approve_votes,
				count(*) FILTER (WHERE decision = 'reject') AS reject_votes,
				count(*) FILTER (WHERE decision = 'needs_revision') AS revision_votes,
				string_agg(comment, E'\n' ORDER BY created_at) FILTER (WHERE decision = 'needs_revision' AND NULLIF(btrim(comment), '') IS NOT NULL) AS revision_feedback
			FROM review_votes rv WHERE rv.task_id = rt.id
		) v ON true
		ORDER BY own.created_at DESC, own.id DESC
		LIMIT $2
	`, contributorID, limit)
	if err != nil { return nil, err }
	defer rows.Close()
	result := make([]MyContribution, 0, limit)
	for rows.Next() {
		var item MyContribution
		if err := rows.Scan(&item.ID, &item.Kind, &item.SourceText, &item.ProposedText,
			&item.Status, &item.ReviewStatus, &item.LanguageCode, &item.DurationMS,
			&item.ApproveVotes, &item.RejectVotes, &item.NeedsRevisionVotes,
			&item.ReviewFeedback, &item.CreatedAt); err != nil { return nil, err }
		result = append(result, item)
	}
	return result, rows.Err()
}
