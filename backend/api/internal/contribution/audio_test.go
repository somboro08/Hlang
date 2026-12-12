package contribution

import (
	"strings"
	"testing"
)

func TestValidAudioUpload(t *testing.T) {
	valid := AudioUploadInput{
		UploadID: "00000000-0000-4000-8000-000000000001",
		LanguageCode: "bba",
		SourceText: "eau",
		TargetText: "mot Bariba",
		MimeType: "audio/wav",
		FileSizeBytes: 16044,
		DurationMS: 500,
		SampleRateHz: 16000,
		Channels: 1,
		ChecksumSHA256: strings.Repeat("a", 64),
	}
	if !validAudioUpload(valid) { t.Fatal("valid WAV metadata should be accepted") }
	tests := []struct {
		name string
		mutate func(*AudioUploadInput)
	}{
		{"invalid MIME", func(v *AudioUploadInput) { v.MimeType = "audio/mpeg" }},
		{"oversized file", func(v *AudioUploadInput) { v.FileSizeBytes = 20*1024*1024 + 1 }},
		{"short duration", func(v *AudioUploadInput) { v.DurationMS = 499 }},
		{"wrong sample rate", func(v *AudioUploadInput) { v.SampleRateHz = 44100 }},
		{"stereo", func(v *AudioUploadInput) { v.Channels = 2 }},
		{"invalid checksum", func(v *AudioUploadInput) { v.ChecksumSHA256 = "bad" }},
		{"no prompt", func(v *AudioUploadInput) { v.SourceText = ""; v.TargetText = "" }},
		{"invalid language", func(v *AudioUploadInput) { v.LanguageCode = "BBA" }},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			value := valid
			tt.mutate(&value)
			if validAudioUpload(value) { t.Fatal("invalid metadata was accepted") }
		})
	}
}
