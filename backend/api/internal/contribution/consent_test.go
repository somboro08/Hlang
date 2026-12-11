package contribution

import "testing"

func TestValidConsent(t *testing.T) {
	tests := []struct {
		name, purpose, status, version string
		want bool
	}{
		{"community grant", "community_playback", "granted", "v1", true},
		{"research withdrawal", "research", "withdrawn", "2026-12", true},
		{"unknown purpose", "commercial_sale", "granted", "v1", false},
		{"invalid status", "research", "pending", "v1", false},
		{"missing version", "research", "granted", " ", false},
		{"version too long", "research", "granted", string(make([]byte, 65)), false},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if got := validConsent(tt.purpose, tt.status, tt.version); got != tt.want {
				t.Fatalf("validConsent() = %v, want %v", got, tt.want)
			}
		})
	}
}
