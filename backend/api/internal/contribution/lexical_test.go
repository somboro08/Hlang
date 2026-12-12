package contribution

import (
	"strings"
	"testing"
)

func validLexicalInput() LexicalContributionInput {
	return LexicalContributionInput{
		RequestID: "550e8400-e29b-41d4-a716-446655440000",
		SourceLanguageCode: "fr",
		TargetLanguageCode: "bba",
		SourceText: "eau",
		TargetText: "kɔ",
	}
}

func TestValidLexicalContribution(t *testing.T) {
	if !validLexicalContribution(validLexicalInput()) {
		t.Fatal("expected valid lexical contribution")
	}
}

func TestValidLexicalContributionRejectsInvalidFields(t *testing.T) {
	tests := map[string]func(*LexicalContributionInput){
		"missing request id": func(in *LexicalContributionInput) { in.RequestID = "" },
		"same languages": func(in *LexicalContributionInput) { in.TargetLanguageCode = in.SourceLanguageCode },
		"uppercase language code": func(in *LexicalContributionInput) { in.TargetLanguageCode = "BBA" },
		"empty source": func(in *LexicalContributionInput) { in.SourceText = "  " },
		"oversized target": func(in *LexicalContributionInput) { in.TargetText = strings.Repeat("x", 1001) },
		"one-sided example": func(in *LexicalContributionInput) { in.ExampleSource = "Bonjour" },
		"oversized context": func(in *LexicalContributionInput) { in.ContextNote = strings.Repeat("x", 1001) },
	}
	for name, mutate := range tests {
		t.Run(name, func(t *testing.T) {
			input := validLexicalInput()
			mutate(&input)
			if validLexicalContribution(input) {
				t.Fatal("expected invalid lexical contribution to be rejected")
			}
		})
	}
}
