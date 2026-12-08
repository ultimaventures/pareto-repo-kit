#!/bin/sh
# Check: the orchestration tier (ns-26(a)) — run the checks the
# repo itself declares (its format-check, lint, build, test
# and custom commands) and report each result. Delegates to
# tools/repo_checks.py — its exit code IS the tier decision
# (1 = a declared check failed or the declarations are broken,
# 0 = every declared check passed, or none are declared).
#
# A repo declaring NOTHING is reported loudly and plainly by
# the engine and does NOT fail: nothing-declared is not a
# coverage gap (that class is for checks that cannot run —
# a missing binary or list), and it is never a silent pass
# either. Under the dispatcher's "security" profile this check
# does not run at all (the dispatcher runs only
# 10-pattern-and-format.sh and 20-gitleaks.sh there).
#
# Declaration discovery (settled by the owner, 2026-12-07):
# the engine reads repo-kit.toml at the repo root — the one
# source the gate believes at run time — and its report
# carries a drift notice when package.json or the Makefile
# declare a check the config lacks (detection only; adoption
# happens in repo-kit setup, or at the prompt the dispatcher
# offers after the checks — tools/repo_adopt.py). In agent
# mode the engine does not read repo-declared commands at
# all — but it still detects drift there and reports it in
# owner-worded "surface to user:" lines (owner amendment,
# 2026-12-07).
set -u
HERE=$(dirname "$0")
RANGE="${1:-HEAD~1..HEAD}"
exec python3 -E -s "$HERE/../repo_checks.py" --repo . --range "$RANGE"
