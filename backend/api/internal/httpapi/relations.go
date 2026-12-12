package httpapi

import (
	"context"
	"errors"
	"net/http"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"hlang/backend/api/internal/auth"
	"hlang/backend/api/internal/profile"
)

type relationProposalPayload struct {
	FromItemID string `json:"from_item_id"`
	ToItemID string `json:"to_item_id"`
	RelationKind string `json:"relation_kind"`
	Note string `json:"note"`
}

type relationDecisionPayload struct {
	Decision string `json:"decision"`
	Note string `json:"note"`
}

type relationProposal struct {
	ID string `json:"id"`
	FromItemID string `json:"from_item_id"`
	FromText string `json:"from_text"`
	ToItemID string `json:"to_item_id"`
	ToText string `json:"to_text"`
	LanguageCode string `json:"language_code"`
	RelationKind string `json:"relation_kind"`
	Note *string `json:"note,omitempty"`
	Status string `json:"status"`
	CreatedAt time.Time `json:"created_at"`
	ReviewNote *string `json:"review_note,omitempty"`
}

func validRelationKind(kind string) bool {
	switch kind {
	case "refers_to", "part_of", "synonym_of", "antonym_of", "derived_from", "related_to", "used_in", "variant_of":
		return true
	default:
		return false
	}
}

func (r *Router) relationProfile(req *http.Request) (profile.Profile, error) {
	identity, ok := auth.IdentityFromContext(req.Context())
	if !ok { return profile.Profile{}, errors.New("authentication_required") }
	ctx, cancel := context.WithTimeout(req.Context(), 5*time.Second)
	defer cancel()
	return r.profiles.ResolveOrCreate(ctx, identity)
}

func (r *Router) createRelationProposal(w http.ResponseWriter, req *http.Request) {
	var body relationProposalPayload
	if !decodeEditorialBody(w, req, 4096, &body) { return }
	body.FromItemID = strings.TrimSpace(body.FromItemID)
	body.ToItemID = strings.TrimSpace(body.ToItemID)
	body.RelationKind = strings.TrimSpace(body.RelationKind)
	body.Note = strings.TrimSpace(body.Note)
	if !validUUID(body.FromItemID) || !validUUID(body.ToItemID) ||
		body.FromItemID == body.ToItemID || !validRelationKind(body.RelationKind) || len(body.Note) > 1000 {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_relation_proposal"})
		return
	}
	p, err := r.relationProfile(req)
	if errors.Is(err, profile.ErrAccountUnavailable) { writeJSON(w, http.StatusForbidden, map[string]string{"error":"account_unavailable"}); return }
	if err != nil { writeJSON(w, http.StatusUnauthorized, map[string]string{"error":"authentication_required"}); return }

	ctx, cancel := context.WithTimeout(req.Context(), 7*time.Second)
	defer cancel()
	var itemID string
	err = r.db.QueryRow(ctx, `
		INSERT INTO linguistic_relation_proposals
			(from_item_id, to_item_id, relation_kind, note, created_by)
		SELECT source.id, target.id, $3, NULLIF($4, ''), $5::uuid
		FROM linguistic_items source
		JOIN linguistic_items target ON target.id = $2::uuid
		WHERE source.id = $1::uuid
		  AND source.visibility = 'public'
		  AND target.visibility = 'public'
		  AND (
		    $3 IN ('refers_to', 'related_to')
		    OR source.language_code = target.language_code
		  )
		ON CONFLICT (from_item_id, to_item_id, relation_kind) WHERE status = 'pending'
		DO NOTHING
		RETURNING id::text
	`, body.FromItemID, body.ToItemID, body.RelationKind, body.Note, p.ID).Scan(&itemID)
	if errors.Is(err, pgx.ErrNoRows) {
		writeJSON(w, http.StatusConflict, map[string]string{"error":"items_not_public_or_proposal_already_pending"})
		return
	}
	if err != nil {
		r.logger.Error("create linguistic relation proposal failed", "error", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_create_relation_proposal"})
		return
	}
	writeJSON(w, http.StatusCreated, map[string]string{"id":itemID, "status":"pending"})
}

func (r *Router) listMyRelationProposals(w http.ResponseWriter, req *http.Request) {
	p, err := r.relationProfile(req)
	if errors.Is(err, profile.ErrAccountUnavailable) { writeJSON(w, http.StatusForbidden, map[string]string{"error":"account_unavailable"}); return }
	if err != nil { writeJSON(w, http.StatusUnauthorized, map[string]string{"error":"authentication_required"}); return }
	ctx, cancel := context.WithTimeout(req.Context(), 6*time.Second)
	defer cancel()
	rows, err := r.db.Query(ctx, `
		SELECT p.id::text, p.from_item_id::text, source.text, p.to_item_id::text,
		       target.text, source.language_code, p.relation_kind, p.note,
		       p.status, p.created_at, p.review_note
		FROM linguistic_relation_proposals p
		JOIN linguistic_items source ON source.id = p.from_item_id
		JOIN linguistic_items target ON target.id = p.to_item_id
		WHERE p.created_by = $1::uuid
		ORDER BY p.created_at DESC, p.id DESC
		LIMIT 100
	`, p.ID)
	if err != nil { r.logger.Error("list own relation proposals failed", "error", err); writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_list_relation_proposals"}); return }
	defer rows.Close()
	items := make([]relationProposal, 0)
	for rows.Next() {
		var item relationProposal
		if err := rows.Scan(&item.ID, &item.FromItemID, &item.FromText, &item.ToItemID, &item.ToText, &item.LanguageCode, &item.RelationKind, &item.Note, &item.Status, &item.CreatedAt, &item.ReviewNote); err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_list_relation_proposals"}); return
		}
		items = append(items, item)
	}
	if err := rows.Err(); err != nil { writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_list_relation_proposals"}); return }
	writeJSON(w, http.StatusOK, map[string]any{"proposals":items})
}

func (r *Router) listRelationReviewQueue(w http.ResponseWriter, req *http.Request) {
	p, err := r.relationProfile(req)
	if errors.Is(err, profile.ErrAccountUnavailable) { writeJSON(w, http.StatusForbidden, map[string]string{"error":"account_unavailable"}); return }
	if err != nil { writeJSON(w, http.StatusUnauthorized, map[string]string{"error":"authentication_required"}); return }
	ctx, cancel := context.WithTimeout(req.Context(), 6*time.Second)
	defer cancel()
	rows, err := r.db.Query(ctx, `
		SELECT p.id::text, p.from_item_id::text, source.text, p.to_item_id::text,
		       target.text, source.language_code, p.relation_kind, p.note,
		       p.status, p.created_at, p.review_note
		FROM linguistic_relation_proposals p
		JOIN linguistic_items source ON source.id = p.from_item_id
		JOIN linguistic_items target ON target.id = p.to_item_id
		WHERE p.status = 'pending' AND p.created_by <> $1::uuid
		ORDER BY p.created_at ASC, p.id ASC
		LIMIT 100
	`, p.ID)
	if err != nil { r.logger.Error("list relation review queue failed", "error", err); writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_load_relation_review_queue"}); return }
	defer rows.Close()
	items := make([]relationProposal, 0)
	for rows.Next() {
		var item relationProposal
		if err := rows.Scan(&item.ID, &item.FromItemID, &item.FromText, &item.ToItemID, &item.ToText, &item.LanguageCode, &item.RelationKind, &item.Note, &item.Status, &item.CreatedAt, &item.ReviewNote); err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_load_relation_review_queue"}); return
		}
		items = append(items, item)
	}
	if err := rows.Err(); err != nil { writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_load_relation_review_queue"}); return }
	writeJSON(w, http.StatusOK, map[string]any{"proposals":items})
}

func (r *Router) decideRelationProposal(w http.ResponseWriter, req *http.Request) {
	id := strings.TrimSpace(req.PathValue("id"))
	if !validUUID(id) { writeJSON(w, http.StatusBadRequest, map[string]string{"error":"valid_relation_proposal_id_required"}); return }
	var body relationDecisionPayload
	if !decodeEditorialBody(w, req, 4096, &body) { return }
	body.Decision = strings.TrimSpace(body.Decision)
	body.Note = strings.TrimSpace(body.Note)
	if (body.Decision != "approve" && body.Decision != "reject") || len(body.Note) > 2000 || (body.Decision == "reject" && body.Note == "") {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error":"invalid_relation_review_decision"})
		return
	}
	p, err := r.relationProfile(req)
	if errors.Is(err, profile.ErrAccountUnavailable) { writeJSON(w, http.StatusForbidden, map[string]string{"error":"account_unavailable"}); return }
	if err != nil { writeJSON(w, http.StatusUnauthorized, map[string]string{"error":"authentication_required"}); return }
	ctx, cancel := context.WithTimeout(req.Context(), 8*time.Second)
	defer cancel()
	tx, err := r.db.Begin(ctx)
	if err != nil { writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_record_relation_review"}); return }
	defer tx.Rollback(ctx)
	var fromID, toID, kind, authorID string
	err = tx.QueryRow(ctx, `
		SELECT from_item_id::text, to_item_id::text, relation_kind, created_by::text
		FROM linguistic_relation_proposals
		WHERE id = $1::uuid AND status = 'pending'
		FOR UPDATE
	`, id).Scan(&fromID, &toID, &kind, &authorID)
	if errors.Is(err, pgx.ErrNoRows) { writeJSON(w, http.StatusConflict, map[string]string{"error":"relation_proposal_not_pending"}); return }
	if err != nil { r.logger.Error("load relation proposal for review failed", "error", err); writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_record_relation_review"}); return }
	if authorID == p.ID { writeJSON(w, http.StatusForbidden, map[string]string{"error":"self_review_not_allowed"}); return }
	if body.Decision == "approve" {
		_, err = tx.Exec(ctx, `
			INSERT INTO linguistic_relations (from_item_id, to_item_id, relation_kind, note, created_by)
			VALUES ($1::uuid, $2::uuid, $3, NULLIF($4, ''), $5::uuid)
			ON CONFLICT (from_item_id, to_item_id, relation_kind) DO NOTHING
		`, fromID, toID, kind, body.Note, authorID)
		if err != nil { r.logger.Error("publish linguistic relation failed", "error", err); writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_publish_relation"}); return }
	}
	_, err = tx.Exec(ctx, `
		UPDATE linguistic_relation_proposals
		SET status = $2, reviewer_id = $3::uuid, review_note = NULLIF($4, ''), reviewed_at = now()
		WHERE id = $1::uuid AND status = 'pending'
	`, id, map[bool]string{true:"approved", false:"rejected"}[body.Decision=="approve"], p.ID, body.Note)
	if err != nil { r.logger.Error("update relation proposal review failed", "error", err); writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_record_relation_review"}); return }
	if err := tx.Commit(ctx); err != nil { r.logger.Error("commit relation proposal review failed", "error", err); writeJSON(w, http.StatusInternalServerError, map[string]string{"error":"could_not_record_relation_review"}); return }
	status := "rejected"
	if body.Decision == "approve" { status = "approved" }
	writeJSON(w, http.StatusOK, map[string]string{"status":status})
}
