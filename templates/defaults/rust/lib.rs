//! A minimal crate, seeded by `repo-kit setup` (the
//! defaults offer) so the Rust set has something real to
//! build and test. Rename the package in Cargo.toml and
//! grow from here. The example tests at the bottom are one
//! per universal category (see the TESTING.md in the tests
//! folder): the subject under test is a tiny stand-in
//! function — point the tests at your real code as it
//! arrives, and delete the stand-in when your own tests
//! replace these.

/// The stand-in subject: join the non-blank words with
/// single spaces. Replace with your project's real code.
pub fn join_words(words: &[&str]) -> String {
    words
        .iter()
        .map(|w| w.trim())
        .filter(|w| !w.is_empty())
        .collect::<Vec<_>>()
        .join(" ")
}

#[cfg(test)]
mod tests {
    use super::*;

    // Smoke: the crate builds and its subject runs. Point
    // this at your real entry point.
    #[test]
    fn smoke_the_project_starts() {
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

    // Regression slot — see TESTING.md. When you fix a
    // bug, write its test here, named for the bug, and
    // remove the #[ignore]. A fixed bug with a test behind
    // it stays fixed.
    #[test]
    #[ignore = "regression slot: replace with a real regression test"]
    fn regression_slot() {
        panic!("replace with a real regression test");
    }
}
