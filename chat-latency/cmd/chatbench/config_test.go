package main

import "testing"

func TestQuestionPassed(t *testing.T) {
	var q Question
	q.Expect.MustContain = []string{"5-10 business days"}
	q.Expect.MustContainAny = []string{"couldn't find", "not found"}

	for _, tc := range []struct {
		name  string
		reply string
		want  bool
	}{
		{"hyphen", "I couldn't find it. Refunds take 5-10 business days.", true},
		{"en dash", "I couldn't find it. Refunds take 5–10 business days.", true},
		{"em dash", "I couldn't find it. Refunds take 5—10 business days.", true},
		{"curly apostrophe", "I couldn’t find it. Refunds take 5–10 business days.", true},
		{"no-break space", "Not found. Refunds take 5–10 business\u00a0days.", true},
		{"other range", "I couldn't find it. Refunds take 5-12 business days.", false},
		{"missing any", "Refunds take 5–10 business days.", false},
	} {
		if got := q.passed(tc.reply); got != tc.want {
			t.Errorf("%s: passed(%q) = %v, want %v", tc.name, tc.reply, got, tc.want)
		}
	}
}
