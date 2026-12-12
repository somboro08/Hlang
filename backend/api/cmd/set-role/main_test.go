package main

import (
	"testing"
)

func TestMergeRolePreservesExistingAppMetadata(t *testing.T) {
	existing := map[string]any{
		"provider": "email",
		"role": "language_reviewer",
		"roles": []any{"language_reviewer", "language_author"},
		"team": "research",
	}
	merged := mergeRole(existing, "language_author")
	if merged["provider"] != "email" || merged["team"] != "research" {
		t.Fatalf("unrelated metadata was not preserved: %#v", merged)
	}
	if merged["role"] != "language_reviewer" {
		t.Fatalf("primary role changed: %#v", merged["role"])
	}
	roles, ok := merged["roles"].([]string)
	if !ok || len(roles) != 2 || roles[0] != "language_reviewer" || roles[1] != "language_author" {
		t.Fatalf("roles were not deduplicated/preserved: %#v", merged["roles"])
	}
}

func TestMergeRoleAddsNewRoleWithoutOverwritingPrimary(t *testing.T) {
	merged := mergeRole(map[string]any{"role": "language_author"}, "language_reviewer")
	if merged["role"] != "language_author" {
		t.Fatalf("primary role was overwritten: %#v", merged["role"])
	}
	roles := merged["roles"].([]string)
	if len(roles) != 2 || roles[1] != "language_reviewer" {
		t.Fatalf("reviewer role was not added: %#v", roles)
	}
}

func TestMergeRoleSetsPrimaryWhenMissing(t *testing.T) {
	merged := mergeRole(nil, "language_author")
	if merged["role"] != "language_author" {
		t.Fatalf("primary role missing: %#v", merged)
	}
}
