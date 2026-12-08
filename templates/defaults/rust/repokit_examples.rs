//! Example tests — seeded by `repo-kit setup` (the
//! defaults offer): one test per universal category (see
//! the TESTING.md in the tests folder). The subject under
//! test is a tiny stand-in function defined in this file:
//! when your crate grows a library, point the tests at it
//! and delete the stand-in.

/// The stand-in subject: join the non-blank words with
/// single spaces. Replace with your project's real code.
fn join_words(words: &[&str]) -> String {
    words
        .iter()
        .map(|w| w.trim())
        .filter(|w| !w.is_empty())
        .collect::<Vec<_>>()
        .join(" ")
}

// Smoke: the crate builds and the test harness runs.
// Point this at your real entry point.
#[test]
fn smoke_the_project_starts() {
    assert!(!env!("CARGO_PKG_NAME").is_empty());
    assert_eq!(join_words(&["ok"]), "ok");
}

// Golden path: one end-to-end run, known input, known
// output — small enough to check by eye.
#[test]
fn golden_path_known_input_known_output() {
    assert_eq!(join_words(&[" alpha ", "", "beta"]), "alpha beta");
}

// Edge: the empty case produces a sane result, not a
// crash.
#[test]
fn empty_input_is_handled_gracefully() {
    assert_eq!(join_words(&[]), "");
}

// Regression slot — see TESTING.md. When you fix a bug,
// write its test here, named for the bug, and remove the
// #[ignore]. A fixed bug with a test behind it stays
// fixed.
#[test]
#[ignore = "regression slot: replace with a real regression test"]
fn regression_slot() {
    panic!("replace with a real regression test");
}
