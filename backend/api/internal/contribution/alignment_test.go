package contribution

import (
	"strings"
	"testing"
)

func validSegments() []AudioSegmentInput {
	return []AudioSegmentInput{
		{SegmentIndex: 0, StartMS: 0, EndMS: 1200, Text: "Bonjour", LanguageCode: "bba"},
		{SegmentIndex: 1, StartMS: 1300, EndMS: 2400, Text: "Comment vas-tu ?", LanguageCode: "bba"},
	}
}

func TestValidAudioSegments(t *testing.T) {
	if !validAudioSegments(validSegments(), 3000, "bba") {
		t.Fatal("expected valid ordered segments")
	}
}

func TestValidAudioSegmentsRejectsInvalidTimelines(t *testing.T) {
	tests := map[string]func([]AudioSegmentInput){
		"non sequential index": func(s []AudioSegmentInput) { s[1].SegmentIndex = 3 },
		"overlap": func(s []AudioSegmentInput) { s[1].StartMS = 1100 },
		"end after audio duration": func(s []AudioSegmentInput) { s[1].EndMS = 3001 },
		"empty text": func(s []AudioSegmentInput) { s[0].Text = "  " },
		"language mismatch": func(s []AudioSegmentInput) { s[1].LanguageCode = "fr" },
		"invalid language code": func(s []AudioSegmentInput) { s[0].LanguageCode = "BBA" },
	}
	for name, mutate := range tests {
		t.Run(name, func(t *testing.T) {
			segments := validSegments()
			mutate(segments)
			if validAudioSegments(segments, 3000, "bba") {
				t.Fatal("expected invalid timeline to be rejected")
			}
		})
	}
}

func TestValidAudioSegmentsRejectsExcessiveCount(t *testing.T) {
	segments := make([]AudioSegmentInput, 301)
	for i := range segments {
		segments[i] = AudioSegmentInput{
			SegmentIndex: i, StartMS: i * 10, EndMS: i*10 + 5,
			Text: strings.Repeat("a", 1), LanguageCode: "bba",
		}
	}
	if validAudioSegments(segments, 4000, "bba") {
		t.Fatal("expected more than 300 segments to be rejected")
	}
}
