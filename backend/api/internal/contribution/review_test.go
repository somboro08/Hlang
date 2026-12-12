package contribution

import "testing"

func TestValidReviewDecisionRequiresRevisionFeedback(t *testing.T) {
	tests := []struct {
		name string
		decision string
		comment string
		valid bool
	}{
		{name: "approve without comment", decision: "approve", valid: true},
		{name: "reject without comment", decision: "reject", valid: true},
		{name: "revision with actionable comment", decision: "needs_revision", comment: "Préciser le dialecte utilisé.", valid: true},
		{name: "revision without comment", decision: "needs_revision", valid: false},
		{name: "revision with blank comment", decision: "needs_revision", comment: "   ", valid: false},
		{name: "unknown decision", decision: "defer", comment: "reason", valid: false},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if got := validReviewDecision(tt.decision, tt.comment); got != tt.valid {
				t.Fatalf("validReviewDecision(%q, %q) = %v, want %v", tt.decision, tt.comment, got, tt.valid)
			}
		})
	}
}
