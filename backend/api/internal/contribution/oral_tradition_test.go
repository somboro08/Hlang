package contribution

import "testing"

func TestValidOralTraditionInput(t *testing.T) {
	valid := OralTraditionInput{
		LanguageCode: "bba",
		RecordType: "proverb",
		Title: "Proverbe de la communauté",
		OriginalText: "Texte fourni par un locuteur validé",
		SpeakerID: "123e4567-e89b-42d3-a456-426614174000",
		AttributionMode: "anonymous",
	}
	if !validOralTraditionInput(valid) {
		t.Fatal("valid oral tradition input was rejected")
	}

	tests := []struct {
		name string
		edit func(*OralTraditionInput)
	}{
		{"unsupported record type", func(in *OralTraditionInput) { in.RecordType = "legend" }},
		{"missing speaker", func(in *OralTraditionInput) { in.SpeakerID = "" }},
		{"invalid audio id", func(in *OralTraditionInput) { in.AudioContributionID = "not-a-uuid" }},
		{"oversized original text", func(in *OralTraditionInput) { in.OriginalText = string(make([]byte, 12001)) }},
		{"invalid attribution", func(in *OralTraditionInput) { in.AttributionMode = "forced-public" }},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			input := valid
			tt.edit(&input)
			if validOralTraditionInput(input) {
				t.Fatal("invalid oral tradition input was accepted")
			}
		})
	}
}
