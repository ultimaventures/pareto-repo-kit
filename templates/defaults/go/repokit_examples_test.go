package repokit_examples

import "testing"

// Smoke: the package builds and its subject runs. Point
// this at your real entry point (start your server, run
// your CLI with --help).
func TestSmokeTheProjectStarts(t *testing.T) {
	_ = JoinWords([]string{"ok"})
}

// Golden path: one end-to-end run, known input, known
// output — small enough to check by eye.
func TestGoldenPathKnownInputKnownOutput(t *testing.T) {
	got := JoinWords([]string{" alpha ", "", "beta"})
	if got != "alpha beta" {
		t.Fatalf("JoinWords = %q, want %q", got, "alpha beta")
	}
}

// Edge: the empty case produces a sane result, not a
// crash.
func TestEmptyInputIsHandledGracefully(t *testing.T) {
	if got := JoinWords(nil); got != "" {
		t.Fatalf("JoinWords(nil) = %q, want empty", got)
	}
}

// Regression slot — see TESTING.md. When you fix a bug,
// write its test here, named for the bug, and remove the
// Skip. A fixed bug with a test behind it stays fixed.
func TestRegressionSlot(t *testing.T) {
	t.Skip("regression slot: replace with a real regression test")
}
