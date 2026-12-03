package main

import (
	"slices"
	"testing"
)

func TestNormalizeOrderID(t *testing.T) {
	for raw, want := range map[string]string{
		"ORD-1001": "ORD-1001", "ord-1002": "ORD-1002", " ORD 1003 ": "ORD-1003", "ORD1004": "ORD-1004",
		"#1005": "ORD-1005", "1006": "ORD-1006", "order 1007": "ORD-1007", "ABC-1": "ABC-1",
	} {
		if got := normalizeOrderID(raw); got != want {
			t.Errorf("normalizeOrderID(%q) = %q, want %q", raw, got, want)
		}
	}
}

func TestMentionedOrders(t *testing.T) {
	cases := map[string][]string{
		"What's the tracking number for ORD-1002?": {"ORD-1002"},
		"hey, ord-1005 was supposed to be here":    {"ORD-1005", "ord-1005"},
		"my order number is 1007":                  {"ORD-1007", "order number is 1007"},
		"order #1008 please":                       {"ORD-1008", "order #1008", "#1008"},
		"We were charged $288 twice for 12 seats":  nil,
	}
	for text, want := range cases {
		got := mentionedOrders(text)
		for _, w := range want {
			if !slices.Contains(got, w) {
				t.Errorf("mentionedOrders(%q) = %v, missing %q", text, got, w)
			}
		}
		if want == nil && len(got) > 0 {
			t.Errorf("mentionedOrders(%q) = %v, want none", text, got)
		}
	}
}
