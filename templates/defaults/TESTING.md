# Testing — the four tests every project starts with

Seeded by `repo-kit setup` (the defaults offer) alongside a working example of
each kind. They are templates, not commandments: adapt the examples to your
project's real code, and delete the stand-in parts as your own tests replace
them. The four kinds:

1. **Smoke / startup** — the project starts at all: the package imports, the
   app boots, the CLI answers. This is the test that catches "it doesn't even
   run" — broken installs, syntax errors, missing dependencies — the most
   common failure a young project has.
2. **Golden path** — one end-to-end run over a tiny known input with a known
   expected output. Every project has a main verb; this is the test for it.
   Keep the fixture small enough to check by eye.
3. **Empty / edge input** — the empty file, the missing argument, zero rows:
   the program fails politely, with a clear message, not a crash. Every
   program that takes input has this case whether its author thinks about it
   or not.
4. **Regression slot** — not a test but a habit with a named place: every bug
   you fix leaves a test behind, named for the bug, in the regression section
   of the example file (or your own regression file). It is the highest-value
   testing habit there is, and it costs nothing to start on day one.

## Coverage — a report, not a target

The test command the defaults offer installs also writes a coverage report
(`lcov.info` at the project root, the `coverage/` folder, or `coverage.out`,
depending on the language). It exists so repo-kit's complexity tier can join
it against the functions a change touches and point at the ones that are both
complex and untested — the attention list in the gate's report. Run the tests
the way the set declares them and the report is simply there; a function with
no coverage data is reported as unknown, never as zero.

A report is not a target. No percentage is seeded, chased, or gated on: what
the report gives you is a map of what your tests never touch. What you do
with that map is yours.

Deliberately not seeded: coverage targets (an opinion, and a gameable one),
tests of logic only you know, and fuzz/property setups (real machinery, wrong
default).
