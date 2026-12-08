"""Example tests — seeded by `repo-kit setup`.

Four tests, one per universal category (see TESTING.md in
this folder). The subject under test is a tiny stand-in
function defined below: point the tests at your real code
as it arrives, and delete the stand-in when your own tests
replace these.
"""

import subprocess
import sys

import pytest


def join_words(words):
    """The stand-in subject: join the non-blank words with
    single spaces. Replace with your project's real code."""
    return " ".join(w.strip() for w in words if w.strip())


def test_smoke_the_project_starts():
    # Smoke: the interpreter runs and this suite's subject
    # is importable and callable. Point this at your real
    # entry point (import your package, boot your app, run
    # your CLI with --help).
    out = subprocess.run(
        [sys.executable, "--version"],
        capture_output=True,
        text=True,
        check=True,
    )
    assert out.stdout.startswith("Python")
    assert callable(join_words)


def test_golden_path_known_input_known_output():
    # Golden path: one end-to-end run, known input, known
    # output — small enough to check by eye.
    assert join_words([" alpha ", "", "beta"]) == "alpha beta"


def test_empty_input_is_handled_gracefully():
    # Edge: the empty case produces a sane result, not a
    # crash.
    assert join_words([]) == ""


@pytest.mark.skip(reason="regression slot — see TESTING.md")
def test_regression_slot():
    # When you fix a bug, write its test here (or in your
    # own regression file), named for the bug:
    # test_regression_<short-name>. A fixed bug with a test
    # behind it stays fixed.
    raise AssertionError("replace with a real regression test")
