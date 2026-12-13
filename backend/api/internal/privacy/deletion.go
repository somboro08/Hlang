package privacy

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"net/url"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

type AudioStorage interface {
	DeleteAudioObject(context.Context, string) error
}

type ImageStorage interface {
	DeleteImageObject(context.Context, string) error
}

type AuthAdmin interface {
	DeleteUser(context.Context, string) error
}

type DeletionWorker struct {
	db *pgxpool.Pool
	auth AuthAdmin
	audio AudioStorage
	images ImageStorage
	audioBucket string
	imageBucket string
	logger *slog.Logger
}

type deletionJob struct {
	requestID string
	accountID string
	authUserID string
}

func NewDeletionWorker(db *pgxpool.Pool, projectURL, serviceRoleKey, audioBucket, imageBucket string, audio AudioStorage, images ImageStorage, logger *slog.Logger) (*DeletionWorker, error) {
	if db == nil {
		return nil, errors.New("privacy deletion worker requires a database")
	}
	admin, err := newAuthAdmin(projectURL, serviceRoleKey, nil)
	if err != nil {
		return nil, err
	}
	if audio == nil || images == nil || strings.TrimSpace(audioBucket) == "" || strings.TrimSpace(imageBucket) == "" {
		return nil, errors.New("privacy deletion worker requires audio and image Storage")
	}
	if logger == nil {
		logger = slog.Default()
	}
	return &DeletionWorker{
		db: db,
		auth: admin,
		audio: audio,
		images: images,
		audioBucket: audioBucket,
		imageBucket: imageBucket,
		logger: logger,
	}, nil
}

type authAdminClient struct {
	baseURL string
	serviceKey string
	client *http.Client
}

func newAuthAdmin(projectURL, serviceRoleKey string, client *http.Client) (*authAdminClient, error) {
	baseURL := strings.TrimRight(strings.TrimSpace(projectURL), "/")
	if !strings.HasPrefix(baseURL, "https://") || strings.TrimSpace(serviceRoleKey) == "" {
		return nil, errors.New("Supabase Auth Admin requires an HTTPS project URL and server-only service role key")
	}
	if client == nil {
		client = &http.Client{Timeout: 15 * time.Second}
	}
	return &authAdminClient{baseURL: baseURL, serviceKey: serviceRoleKey, client: client}, nil
}

func (c *authAdminClient) DeleteUser(ctx context.Context, userID string) error {
	if !validUUID(userID) {
		return errors.New("Supabase Auth user id is invalid")
	}
	body, _ := json.Marshal(map[string]bool{"should_soft_delete": false})
	endpoint := c.baseURL + "/auth/v1/admin/users/" + url.PathEscape(userID)
	req, err := http.NewRequestWithContext(ctx, http.MethodDelete, endpoint, bytes.NewReader(body))
	if err != nil {
		return err
	}
	req.Header.Set("apikey", c.serviceKey)
	req.Header.Set("Authorization", "Bearer "+c.serviceKey)
	req.Header.Set("Content-Type", "application/json")
	resp, err := c.client.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode == http.StatusNotFound {
		// The Auth user may already have been removed by a previous attempt.
		return nil
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 2048))
		return fmt.Errorf("Supabase Auth user deletion failed (status %d)", resp.StatusCode)
	}
	return nil
}

// Run polls confirmed deletion requests. It is safe to run on multiple API
// instances: jobs are claimed with row locks and a fifteen-minute processing lease.
func (w *DeletionWorker) Run(ctx context.Context) {
	ticker := time.NewTicker(30 * time.Second)
	defer ticker.Stop()
	for {
		if err := w.processPending(ctx); err != nil && !errors.Is(err, context.Canceled) {
			w.logger.Error("privacy deletion worker cycle failed", "error", err)
		}
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
		}
	}
}

func (w *DeletionWorker) processPending(ctx context.Context) error {
	for {
		job, err := w.claimNext(ctx)
		if err != nil {
			return err
		}
		if job == nil {
			return nil
		}
		if err := w.processJob(ctx, *job); err != nil {
			w.logger.Error("privacy deletion job failed", "request_id", job.requestID, "error", err)
			if recordErr := w.recordFailure(ctx, job.requestID); recordErr != nil {
				w.logger.Error("could not record privacy deletion failure", "request_id", job.requestID, "error", recordErr)
			}
		}
	}
}

func (w *DeletionWorker) claimNext(ctx context.Context) (*deletionJob, error) {
	tx, err := w.db.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return nil, err
	}
	defer tx.Rollback(ctx)

	var job deletionJob
	err = tx.QueryRow(ctx, `
		SELECT pr.id::text, pr.user_id::text, ui.subject
		FROM privacy_requests pr
		JOIN user_identities ui ON ui.user_id = pr.user_id
		WHERE pr.request_type = 'deletion'
			AND pr.status = 'processing'
			AND (
				pr.processing_started_at IS NULL
				OR pr.processing_started_at < now() - interval '15 minutes'
			)
		ORDER BY pr.requested_at, pr.id
		LIMIT 1
		FOR UPDATE OF pr SKIP LOCKED
	`).Scan(&job.requestID, &job.accountID, &job.authUserID)
	if errors.Is(err, pgx.ErrNoRows) {
		if commitErr := tx.Commit(ctx); commitErr != nil {
			return nil, commitErr
		}
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	if !validUUID(job.authUserID) {
		return nil, errors.New("stored Supabase subject is not a UUID")
	}
	_, err = tx.Exec(ctx, `
		UPDATE privacy_requests
		SET processing_started_at = now(),
			attempt_count = attempt_count + 1,
			last_error = NULL
		WHERE id = $1::uuid
	`, job.requestID)
	if err != nil {
		return nil, err
	}
	if err := tx.Commit(ctx); err != nil {
		return nil, err
	}
	return &job, nil
}

func (w *DeletionWorker) processJob(ctx context.Context, job deletionJob) error {
	audioKeys, err := w.audioKeys(ctx, job.accountID, job.authUserID)
	if err != nil {
		return fmt.Errorf("load account audio objects: %w", err)
	}
	imageKeys, err := w.imageKeys(ctx, job.accountID, job.authUserID)
	if err != nil {
		return fmt.Errorf("load account image objects: %w", err)
	}
	for _, key := range audioKeys {
		if err := w.audio.DeleteAudioObject(ctx, key); err != nil {
			return fmt.Errorf("delete account audio object: %w", err)
		}
	}
	for _, key := range imageKeys {
		if err := w.images.DeleteImageObject(ctx, key); err != nil {
			return fmt.Errorf("delete account image object: %w", err)
		}
	}
	if err := w.eraseApplicationData(ctx, job.accountID); err != nil {
		return fmt.Errorf("erase account application data: %w", err)
	}
	if err := w.auth.DeleteUser(ctx, job.authUserID); err != nil {
		return fmt.Errorf("delete Supabase Auth user: %w", err)
	}
	if err := w.finalize(ctx, job); err != nil {
		return fmt.Errorf("finalize account deletion: %w", err)
	}
	w.logger.Info("privacy deletion completed", "request_id", job.requestID)
	return nil
}

func (w *DeletionWorker) audioKeys(ctx context.Context, accountID, authUserID string) ([]string, error) {
	rows, err := w.db.Query(ctx, `
		SELECT object_key
		FROM audio_contributions
		WHERE contributor_id = $1::uuid
			OR speaker_id IN (SELECT id FROM speaker_profiles WHERE user_id = $1::uuid)
		UNION
		SELECT name
		FROM storage.objects
		WHERE bucket_id = $2
			AND (
				owner = $3::uuid
				OR owner_id = $3
				OR name LIKE $1 || '/%'
				OR name LIKE $3 || '/%'
			)
		ORDER BY 1
	`, accountID, w.audioBucket, authUserID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	keys := make([]string, 0)
	for rows.Next() {
		var key string
		if err := rows.Scan(&key); err != nil {
			return nil, err
		}
		keys = append(keys, key)
	}
	return keys, rows.Err()
}

func (w *DeletionWorker) imageKeys(ctx context.Context, accountID, authUserID string) ([]string, error) {
	rows, err := w.db.Query(ctx, `
		SELECT object_key
		FROM media_assets
		WHERE owner_id = $1::uuid
			OR speaker_id IN (SELECT id FROM speaker_profiles WHERE user_id = $1::uuid)
		UNION
		SELECT name
		FROM storage.objects
		WHERE bucket_id = $2
			AND (
				owner = $3::uuid
				OR owner_id = $3
				OR name LIKE $1 || '/%'
				OR name LIKE $3 || '/%'
			)
		ORDER BY 1
	`, accountID, w.imageBucket, authUserID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	keys := make([]string, 0)
	for rows.Next() {
		var key string
		if err := rows.Scan(&key); err != nil {
			return nil, err
		}
		keys = append(keys, key)
	}
	return keys, rows.Err()
}

func (w *DeletionWorker) eraseApplicationData(ctx context.Context, accountID string) error {
	tx, err := w.db.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx)

	if _, err := tx.Exec(ctx, "SET LOCAL hlang.privacy_deletion = 'on'"); err != nil {
		return err
	}
	statements := []string{
		`DELETE FROM contribution_events
			WHERE actor_id = $1::uuid
				OR (entity_type = 'audio' AND entity_id IN (
					SELECT id FROM audio_contributions
					WHERE contributor_id = $1::uuid
						OR speaker_id IN (SELECT id FROM speaker_profiles WHERE user_id = $1::uuid)
				))
				OR (entity_type = 'translation' AND entity_id IN (
					SELECT id FROM translations WHERE contributor_id = $1::uuid
				))
				OR (entity_type = 'oral_tradition' AND entity_id IN (
					SELECT id FROM oral_tradition_records
					WHERE speaker_id IN (SELECT id FROM speaker_profiles WHERE user_id = $1::uuid)
				))
				OR (entity_type = 'media_asset' AND entity_id IN (
					SELECT id FROM media_assets
					WHERE owner_id = $1::uuid
						OR speaker_id IN (SELECT id FROM speaker_profiles WHERE user_id = $1::uuid)
				))
				OR (entity_type = 'linguistic_relation_proposal' AND entity_id IN (
					SELECT id FROM linguistic_relation_proposals WHERE created_by = $1::uuid
				))
				OR (entity_type = 'linguistic_relation' AND entity_id IN (
					SELECT id FROM linguistic_relations WHERE created_by = $1::uuid
				))`,
		`DELETE FROM language_learning_reviews WHERE reviewer_id = $1::uuid`,
		`DELETE FROM review_votes WHERE reviewer_id = $1::uuid`,
		`DELETE FROM review_tasks WHERE contributor_id = $1::uuid`,
		`DELETE FROM audio_contributions
			WHERE contributor_id = $1::uuid
				OR speaker_id IN (SELECT id FROM speaker_profiles WHERE user_id = $1::uuid)`,
		`DELETE FROM oral_tradition_records
			WHERE speaker_id IN (SELECT id FROM speaker_profiles WHERE user_id = $1::uuid)`,
		`DELETE FROM media_assets
			WHERE owner_id = $1::uuid
				OR speaker_id IN (SELECT id FROM speaker_profiles WHERE user_id = $1::uuid)`,
		`DELETE FROM translations WHERE contributor_id = $1::uuid`,
		`DELETE FROM linguistic_examples WHERE contributor_id = $1::uuid`,
		`DELETE FROM linguistic_senses WHERE created_by = $1::uuid`,
		`DELETE FROM linguistic_variants WHERE contributor_id = $1::uuid`,
		`DELETE FROM linguistic_relations WHERE created_by = $1::uuid`,
		`DELETE FROM linguistic_relation_proposals WHERE created_by = $1::uuid`,
		`UPDATE linguistic_relation_proposals SET reviewer_id = NULL WHERE reviewer_id = $1::uuid`,
		`UPDATE linguistic_items SET created_by = NULL WHERE created_by = $1::uuid`,
		`UPDATE language_learning_units
			SET created_by = NULL, reviewed_by = NULL
			WHERE created_by = $1::uuid OR reviewed_by = $1::uuid`,
		`UPDATE oral_tradition_records
			SET contributor_id = NULL, reviewed_by = NULL
			WHERE contributor_id = $1::uuid OR reviewed_by = $1::uuid`,
		`UPDATE oral_tradition_reviews SET reviewer_id = NULL WHERE reviewer_id = $1::uuid`,
		`UPDATE media_asset_reviews SET reviewer_id = NULL WHERE reviewer_id = $1::uuid`,
		`DELETE FROM speaker_consents WHERE speaker_id IN (SELECT id FROM speaker_profiles WHERE user_id = $1::uuid)`,
		`DELETE FROM speaker_profiles WHERE user_id = $1::uuid`,
		`UPDATE user_accounts SET status = 'deleted', updated_at = now() WHERE id = $1::uuid`,
	}
	for _, statement := range statements {
		if _, err := tx.Exec(ctx, statement, accountID); err != nil {
			return err
		}
	}
	return tx.Commit(ctx)
}

func (w *DeletionWorker) finalize(ctx context.Context, job deletionJob) error {
	tx, err := w.db.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx)
	// Keep a minimal, non-email identity tombstone with status=deleted.
	// Supabase access JWTs remain valid until exp; retaining issuer+subject
	// prevents a still-valid token from recreating a fresh Hlang account.
	if _, err := tx.Exec(ctx, `DELETE FROM user_profiles WHERE user_id = $1::uuid`, job.accountID); err != nil {
		return err
	}
	if _, err := tx.Exec(ctx, `
		UPDATE user_identities
		SET email = NULL, email_verified = false, last_authenticated_at = NULL
		WHERE user_id = $1::uuid
	`, job.accountID); err != nil {
		return err
	}
	if _, err := tx.Exec(ctx, `UPDATE privacy_requests SET user_id = NULL WHERE id = $1::uuid`, job.requestID); err != nil {
		return err
	}
	if _, err := tx.Exec(ctx, `
		UPDATE privacy_requests
		SET status = 'completed',
			completed_at = now(),
			processing_started_at = NULL,
			last_error = NULL,
			completion_note = 'Compte Auth et données personnelles supprimés. Les entrées lexicales partagées ont été anonymisées.'
		WHERE id = $1::uuid
	`, job.requestID); err != nil {
		return err
	}
	return tx.Commit(ctx)
}

func (w *DeletionWorker) recordFailure(ctx context.Context, requestID string) error {
	_, err := w.db.Exec(ctx, `
		UPDATE privacy_requests
		SET processing_started_at = now(),
			last_error = 'processing_failed'
		WHERE id = $1::uuid AND status = 'processing'
	`, requestID)
	return err
}

func validUUID(value string) bool {
	if len(value) != 36 {
		return false
	}
	for index, char := range value {
		if index == 8 || index == 13 || index == 18 || index == 23 {
			if char != '-' {
				return false
			}
			continue
		}
		if !((char >= '0' && char <= '9') || (char >= 'a' && char <= 'f') || (char >= 'A' && char <= 'F')) {
			return false
		}
	}
	return true
}
