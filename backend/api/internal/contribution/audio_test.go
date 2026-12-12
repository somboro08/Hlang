package contribution

import "testing"

func TestValidateAudioTarget(t *testing.T) {
 valid := "00000000-0000-4000-8000-000000000001"
 if err := ValidateAudioTarget(valid, ""); err != nil { t.Fatalf("valid item target rejected: %v", err) }
 if err := ValidateAudioTarget("", valid); err != nil { t.Fatalf("valid translation target rejected: %v", err) }
 for _, tc := range []struct{ item, translation string }{
  {"", ""}, {valid, valid}, {"bad", ""}, {"", "bad"},
 } {
  if err := ValidateAudioTarget(tc.item, tc.translation); err == nil { t.Errorf("invalid target accepted: %+v", tc) }
 }
}
