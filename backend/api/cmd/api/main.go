package main

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"hlang/backend/api/internal/auth"
	"hlang/backend/api/internal/config"
	"hlang/backend/api/internal/emailer"
	"hlang/backend/api/internal/httpapi"
	"hlang/backend/api/internal/privacy"
	"hlang/backend/api/internal/storage"
)

func main() {
	logger := slog.New(slog.NewJSONHandler(os.Stdout, nil))
	cfg, err := config.Load()
	if err != nil { logger.Error("invalid configuration", "error", err); os.Exit(1) }

	var pool *pgxpool.Pool
	if cfg.DatabaseURL != "" {
		ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		poolConfig, parseErr := pgxpool.ParseConfig(cfg.DatabaseURL)
		if parseErr != nil {
			err = parseErr
		} else {
			// Supabase poolers may reuse PostgreSQL server connections across
			// client connections. Simple protocol avoids pgx named prepared
			// statement cache collisions (SQLSTATE 42P05) through PgBouncer.
			poolConfig.ConnConfig.DefaultQueryExecMode = pgx.QueryExecModeSimpleProtocol
			pool, err = pgxpool.NewWithConfig(ctx, poolConfig)
		}
		if err == nil { err = pool.Ping(ctx) }
		if err == nil {
			var bypassRLS bool
			err = pool.QueryRow(ctx, `SELECT rolbypassrls FROM pg_roles WHERE rolname = current_user`).Scan(&bypassRLS)
			if err == nil && !bypassRLS {
				err = errors.New("DATABASE_URL role must have BYPASSRLS because Hlang public tables enforce RLS")
			}
		}
		cancel()
		if err != nil { logger.Error("database connection or role verification failed", "error", err); os.Exit(1) }
		defer pool.Close()
	}
	var verifier auth.TokenVerifier
	if cfg.OIDCIssuer != "" {
		ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
		verifier, err = auth.NewOIDCVerifier(ctx, cfg.OIDCIssuer, cfg.OIDCAudience)
		cancel()
		if err != nil { logger.Error("OIDC provider initialization failed", "error", err); os.Exit(1) }
		if pool == nil { logger.Error("OIDC requires DATABASE_URL"); os.Exit(1) }
	}
	var passwordRecovery emailer.PasswordRecovery
	if cfg.ResendAPIKey != "" {
		passwordRecovery, err = emailer.NewResendPasswordRecovery(cfg.SupabaseURL, cfg.SupabaseServiceRoleKey, cfg.ResendAPIKey, cfg.EmailFrom, nil)
		if err != nil { logger.Error("password recovery email initialization failed", "error", err); os.Exit(1) }
	}
	var audioStorage httpapi.AudioStorage
	var imageStorage httpapi.ImageStorage
	if cfg.SupabaseURL != "" {
		audioStorage, err = storage.NewSupabase(cfg.SupabaseURL, cfg.SupabaseServiceRoleKey, cfg.AudioBucket)
		if err != nil { logger.Error("Supabase audio Storage initialization failed", "error", err); os.Exit(1) }
		imageStorage, err = storage.NewSupabase(cfg.SupabaseURL, cfg.SupabaseServiceRoleKey, cfg.ImageBucket)
		if err != nil { logger.Error("Supabase image Storage initialization failed", "error", err); os.Exit(1) }
	}
	handler := httpapi.NewRouter(httpapi.Dependencies{Logger:logger, DB:pool, AuthVerifier:verifier, AudioStorage:audioStorage, ImageStorage:imageStorage, PasswordRecovery:passwordRecovery})
	server := &http.Server{Addr:":"+cfg.Port, Handler:handler, ReadHeaderTimeout:5*time.Second, ReadTimeout:15*time.Second, WriteTimeout:30*time.Second, IdleTimeout:60*time.Second}
	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer stop()
	if pool != nil && cfg.SupabaseURL != "" {
		deletionWorker, workerErr := privacy.NewDeletionWorker(pool, cfg.SupabaseURL, cfg.SupabaseServiceRoleKey, cfg.AudioBucket, cfg.ImageBucket, audioStorage, imageStorage, logger)
		if workerErr != nil {
			logger.Error("privacy deletion worker initialization failed", "error", workerErr)
			os.Exit(1)
		}
		go deletionWorker.Run(ctx)
	}
	go func() {
		logger.Info("Hlang API listening", "port", cfg.Port, "environment", cfg.Environment)
		if err := server.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) { logger.Error("HTTP server failed", "error", err); stop() }
	}()
	<-ctx.Done()
	shutdownCtx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	if err := server.Shutdown(shutdownCtx); err != nil { logger.Error("graceful shutdown failed", "error", err) }
}
