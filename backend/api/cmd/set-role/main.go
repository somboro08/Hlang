package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"net/http"
	"net/mail"
	"net/url"
	"os"
	"strings"
	"time"
)

const pageSize = 100

type adminUser struct {
	ID              string         `json:"id"`
	Email           string         `json:"email"`
	EmailConfirmedAt *string       `json:"email_confirmed_at"`
	AppMetadata     map[string]any `json:"app_metadata"`
}

type listUsersResponse struct {
	Users []adminUser `json:"users"`
}

type adminClient struct {
	baseURL string
	apiKey  string
	http    *http.Client
}

func main() {
	email := flag.String("email", "", "email address of an existing, confirmed Supabase user")
	role := flag.String("role", "", "role to assign: language_author or language_reviewer")
	apply := flag.Bool("apply", false, "apply the role change; without this flag the command is a dry run")
	flag.Parse()

	if err := run(context.Background(), strings.TrimSpace(*email), strings.TrimSpace(*role), *apply); err != nil {
		fmt.Fprintln(os.Stderr, "role provisioning failed:", err)
		os.Exit(1)
	}
}

func run(ctx context.Context, email, role string, apply bool) error {
	if _, err := mail.ParseAddress(email); err != nil || strings.ContainsAny(email, " <>\r\n") {
		return errors.New("a valid exact email address is required")
	}
	email = strings.ToLower(email)
	if role != "language_author" && role != "language_reviewer" {
		return errors.New("role must be language_author or language_reviewer")
	}
	baseURL := strings.TrimRight(strings.TrimSpace(os.Getenv("SUPABASE_URL")), "/")
	apiKey := strings.TrimSpace(os.Getenv("SUPABASE_SERVICE_ROLE_KEY"))
	if !strings.HasPrefix(baseURL, "https://") || apiKey == "" {
		return errors.New("SUPABASE_URL (HTTPS) and SUPABASE_SERVICE_ROLE_KEY are required")
	}

	client := &adminClient{
		baseURL: baseURL,
		apiKey:  apiKey,
		http:    &http.Client{Timeout: 20 * time.Second},
	}
	user, err := client.findUser(ctx, email)
	if err != nil {
		return err
	}
	if user.EmailConfirmedAt == nil || strings.TrimSpace(*user.EmailConfirmedAt) == "" {
		return errors.New("the Supabase account exists but its email is not confirmed; confirm it before assigning a role")
	}
	metadata := mergeRole(user.AppMetadata, role)
	if !apply {
		fmt.Printf("Dry run: %s (%s) will receive %s. Re-run with --apply to write app_metadata.\n", user.Email, user.ID, role)
		return nil
	}
	if err := client.updateAppMetadata(ctx, user.ID, metadata); err != nil {
		return err
	}
	fmt.Printf("Assigned %s to %s. The user must refresh the Supabase session (sign out/in) to receive the updated JWT claims.\n", role, user.Email)
	return nil
}

func mergeRole(existing map[string]any, role string) map[string]any {
	metadata := make(map[string]any, len(existing)+2)
	for key, value := range existing {
		metadata[key] = value
	}
	roles := make([]string, 0, 4)
	appendRole := func(candidate string) {
		candidate = strings.TrimSpace(candidate)
		if candidate == "" {
			return
		}
		for _, current := range roles {
			if current == candidate {
				return
			}
		}
		roles = append(roles, candidate)
	}
	if primary, ok := metadata["role"].(string); ok {
		appendRole(primary)
	} else if primary, ok := metadata["role"].(fmt.Stringer); ok {
		appendRole(primary.String())
	}
	switch values := metadata["roles"].(type) {
	case []any:
		for _, value := range values {
			if text, ok := value.(string); ok {
				appendRole(text)
			}
		}
	case []string:
		for _, value := range values {
			appendRole(value)
		}
	}
	appendRole(role)
	if _, exists := metadata["role"]; !exists || strings.TrimSpace(fmt.Sprint(metadata["role"])) == "" {
		metadata["role"] = role
	}
	metadata["roles"] = roles
	return metadata
}

func (c *adminClient) findUser(ctx context.Context, email string) (adminUser, error) {
	for page := 1; page <= 100; page++ {
		query := url.Values{}
		query.Set("page", fmt.Sprint(page))
		query.Set("per_page", fmt.Sprint(pageSize))
		var response listUsersResponse
		if err := c.requestJSON(ctx, http.MethodGet, "/auth/v1/admin/users?"+query.Encode(), nil, &response); err != nil {
			return adminUser{}, fmt.Errorf("list Supabase Auth users (page %d): %w", page, err)
		}
		for _, user := range response.Users {
			if strings.EqualFold(strings.TrimSpace(user.Email), email) {
				if user.ID == "" {
					return adminUser{}, errors.New("Supabase returned a matching user without an id")
				}
				return user, nil
			}
		}
		if len(response.Users) < pageSize {
			break
		}
	}
	return adminUser{}, fmt.Errorf("no Supabase Auth user found for %s; the account must sign up first", email)
}

func (c *adminClient) updateAppMetadata(ctx context.Context, userID string, metadata map[string]any) error {
	payload := map[string]any{"app_metadata": metadata}
	if err := c.requestJSON(ctx, http.MethodPut, "/auth/v1/admin/users/"+url.PathEscape(userID), payload, nil); err != nil {
		return fmt.Errorf("update trusted app_metadata: %w", err)
	}
	return nil
}

func (c *adminClient) requestJSON(ctx context.Context, method, path string, body any, output any) error {
	var reader io.Reader
	if body != nil {
		encoded, err := json.Marshal(body)
		if err != nil {
			return err
		}
		reader = bytes.NewReader(encoded)
	}
	request, err := http.NewRequestWithContext(ctx, method, c.baseURL+path, reader)
	if err != nil {
		return err
	}
	request.Header.Set("apikey", c.apiKey)
	request.Header.Set("Authorization", "Bearer "+c.apiKey)
	request.Header.Set("Accept", "application/json")
	if body != nil {
		request.Header.Set("Content-Type", "application/json")
	}
	response, err := c.http.Do(request)
	if err != nil {
		return err
	}
	defer response.Body.Close()
	if response.StatusCode < 200 || response.StatusCode >= 300 {
		message, _ := io.ReadAll(io.LimitReader(response.Body, 4096))
		return fmt.Errorf("Supabase Auth returned HTTP %d: %s", response.StatusCode, strings.TrimSpace(string(message)))
	}
	if output == nil {
		_, _ = io.Copy(io.Discard, io.LimitReader(response.Body, 1<<20))
		return nil
	}
	decoder := json.NewDecoder(io.LimitReader(response.Body, 1<<20))
	if err := decoder.Decode(output); err != nil {
		return fmt.Errorf("decode Supabase Auth response: %w", err)
	}
	return nil
}
