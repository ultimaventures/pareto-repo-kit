// Package repokit_examples holds the example tests seeded
// by `repo-kit setup` (the defaults offer): one test per
// universal category (see the TESTING.md in the tests
// folder — the four categories are the same in every
// language). The subject under test is a tiny stand-in
// function: point the tests at your real code as it
// arrives, and delete the stand-in when your own tests
// replace these.
package repokit_examples

import "strings"

// JoinWords is the stand-in subject: it joins the
// non-blank words with single spaces. Replace with your
// project's real code.
func JoinWords(words []string) string {
	kept := make([]string, 0, len(words))
	for _, w := range words {
		if w = strings.TrimSpace(w); w != "" {
			kept = append(kept, w)
		}
	}
	return strings.Join(kept, " ")
}
