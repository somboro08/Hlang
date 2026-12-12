package contribution

import "testing"

func TestValidTranslationInput(t *testing.T) {
	tests := []struct {
		name string
		input TranslationInput
		want bool
	}{
		{"valid text", TranslationInput{LanguageCode:"bba", Text:"Kpɛ̀"}, true},
		{"empty text", TranslationInput{LanguageCode:"bba", Text:"  "}, false},
		{"oversized text", TranslationInput{LanguageCode:"bba", Text:string(make([]byte, 1001))}, false},
		{"invalid language code", TranslationInput{LanguageCode:"BBA", Text:"word"}, false},
		{"oversized confidence note", TranslationInput{LanguageCode:"bba", Text:"word", ConfidenceNote:string(make([]byte, 501))}, false},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if got := validTranslationInput(tt.input); got != tt.want {
				t.Fatalf("validTranslationInput() = %v, want %v", got, tt.want)
			}
		})
	}
}
