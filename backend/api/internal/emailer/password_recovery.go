package emailer

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/mail"
	"strings"
	"time"
)

const (
	defaultSupabaseTimeout = 8 * time.Second
	defaultResendTimeout = 8 * time.Second
)

type PasswordRecovery interface {
	SendRecoveryCode(context.Context, string) error
}

type ResendPasswordRecovery struct {
	supabaseURL string
	serviceRoleKey string
	resendAPIKey string
	from string
	client *http.Client
}

func NewResendPasswordRecovery(supabaseURL, serviceRoleKey, resendAPIKey, from string, client *http.Client) (*ResendPasswordRecovery, error) {
	supabaseURL = strings.TrimRight(strings.TrimSpace(supabaseURL), "/")
	serviceRoleKey = strings.TrimSpace(serviceRoleKey)
	resendAPIKey = strings.TrimSpace(resendAPIKey)
	from = strings.TrimSpace(from)
	if !strings.HasPrefix(supabaseURL, "https://") || serviceRoleKey == "" || resendAPIKey == "" || from == "" {
		return nil, errors.New("password recovery email configuration is incomplete")
	}
	if _, err := mail.ParseAddress(from); err != nil {
		return nil, errors.New("HLANG_EMAIL_FROM must be a valid email address or display-name address")
	}
	if client == nil {
		client = &http.Client{Timeout: defaultSupabaseTimeout + defaultResendTimeout}
	}
	return &ResendPasswordRecovery{
		supabaseURL: supabaseURL,
		serviceRoleKey: serviceRoleKey,
		resendAPIKey: resendAPIKey,
		from: from,
		client: client,
	}, nil
}

func (s *ResendPasswordRecovery) SendRecoveryCode(ctx context.Context, email string) error {
	address, err := mail.ParseAddress(strings.TrimSpace(email))
	if err != nil || address.Address != strings.TrimSpace(email) {
		return errors.New("invalid recipient email")
	}
	otp, err := s.generateRecoveryCode(ctx, address.Address)
	if err != nil {
		return err
	}
	return s.sendEmail(ctx, address.Address, otp)
}

func (s *ResendPasswordRecovery) generateRecoveryCode(ctx context.Context, email string) (string, error) {
	payload, err := json.Marshal(map[string]string{"type": "recovery", "email": email})
	if err != nil { return "", err }
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, s.supabaseURL+"/auth/v1/admin/generate_link", bytes.NewReader(payload))
	if err != nil { return "", err }
	req.Header.Set("apikey", s.serviceRoleKey)
	req.Header.Set("Authorization", "Bearer "+s.serviceRoleKey)
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Accept", "application/json")

	response, err := s.client.Do(req)
	if err != nil { return "", fmt.Errorf("generate recovery code: %w", err) }
	defer response.Body.Close()
	body, err := io.ReadAll(io.LimitReader(response.Body, 1<<20))
	if err != nil { return "", fmt.Errorf("read recovery response: %w", err) }
	if response.StatusCode < 200 || response.StatusCode >= 300 {
		return "", fmt.Errorf("Supabase recovery link generation returned HTTP %d", response.StatusCode)
	}
	var decoded struct {
		EmailOTP string `json:"email_otp"`
		Properties struct { EmailOTP string `json:"email_otp"` } `json:"properties"`
	}
	if err := json.Unmarshal(body, &decoded); err != nil { return "", fmt.Errorf("decode recovery response: %w", err) }
	otp := strings.TrimSpace(decoded.EmailOTP)
	if otp == "" { otp = strings.TrimSpace(decoded.Properties.EmailOTP) }
	if len(otp) < 6 || len(otp) > 12 {
		return "", errors.New("Supabase did not return a valid recovery code")
	}
	return otp, nil
}

func (s *ResendPasswordRecovery) sendEmail(ctx context.Context, recipient, otp string) error {
	payload, err := json.Marshal(map[string]any{
		"from": s.from,
		"to": []string{recipient},
		"subject": "Réinitialisation de ton mot de passe Hlang",
		"text": "Voici ton code de réinitialisation Hlang : "+otp+"\n\nCe code est à usage unique. Si tu n'as pas demandé cette réinitialisation, ignore cet e-mail.",
		"html": "<div style=\"font-family:Arial,sans-serif;max-width:520px;margin:auto;color:#172554\"><h2>Réinitialiser ton mot de passe Hlang</h2><p>Utilise ce code à usage unique dans l’application :</p><p style=\"font-size:30px;font-weight:700;letter-spacing:8px\">"+otp+"</p><p>Si tu n’as pas demandé cette réinitialisation, ignore cet e-mail.</p></div>",
	})
	if err != nil { return err }
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, "https://api.resend.com/emails", bytes.NewReader(payload))
	if err != nil { return err }
	req.Header.Set("Authorization", "Bearer "+s.resendAPIKey)
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Accept", "application/json")
	response, err := s.client.Do(req)
	if err != nil { return fmt.Errorf("send recovery email: %w", err) }
	defer response.Body.Close()
	if response.StatusCode < 200 || response.StatusCode >= 300 {
		_, _ = io.Copy(io.Discard, io.LimitReader(response.Body, 4096))
		return fmt.Errorf("Resend email delivery returned HTTP %d", response.StatusCode)
	}
	return nil
}
