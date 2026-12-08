#!/bin/sh
# Check: complexity + coverage attention report over the
# functions the range touches (ns-21 as resolved; ns-29
# v0.5 build item 4) — Lizard's per-function complexity
# joined with the project's own coverage report, by file +
# line range, into an attention list (complex, under-tested
# functions this change touched, worst first) plus a
# diff-cover leg. NO composite score is computed.
# REPORT-FIRST: findings are information and NEVER fail
# this check in v0.5; the engine reports them and exits 0.
# What fails here is the tier failing to RUN (the engine's
# own fail-closed verdict on an analyzer that cannot
# complete). Delegates to tools/complexity_check.py, which
# extracts the changed files from the tip's blobs and reads
# the coverage report from the working tree (the tier's
# one working-tree input, named on the report's face); this
# script owns the missing-analyzer decision.
#
# APPLICABILITY FIRST (round 6 item 2, the shellcheck /
# osv / duplication arrangement): the enumeration runs
# BEFORE the analyzer is needed, so a push that changes no
# code files never hears about Lizard at all. When code
# files changed and the analyzer does not: in AGENT MODE,
# or under the security profile, the environment is
# supervisor-built and guarantees the analyzer, so its
# absence fails closed. In PERSONAL mode a missing
# analyzer is a COVERAGE GAP: the shared helper
# (tools/coverage_gap.py) asks on the terminal, and with
# no terminal the check fails with the remedy in the
# message — install the analyzer, accept the gap for one
# push with REPOKIT_ALLOW_COVERAGE_GAPS=1, or disable the
# check for this repo with `repo-kit checks --off
# complexity`.
set -u
HERE=$(dirname "$0")
RANGE="${1:-HEAD~1..HEAD}"
_COUNT=$(python3 -E -s "$HERE/../complexity_check.py" \
  --repo . --range "$RANGE" --list) || {
  echo "complexity: the range could not be read — failing closed"
  exit 1
}
if [ "$_COUNT" = "0" ]; then
  echo "complexity: no changed code files in range"
  exit 0
fi
if ! command -v lizard >/dev/null 2>&1; then
  if [ "${REPOKIT_AGENT_MODE:-0}" = "1" ] || \
     [ "${REPOKIT_CHECK_PROFILE:-}" = "security" ]; then
    echo "lizard not installed — complexity scan CANNOT" >&2
    echo "run, and agent mode or the security profile is in" >&2
    echo "use: this environment is expected to provide the" >&2
    echo "analyzer. Failing closed; the supervisor must install" >&2
    echo "lizard 1.26.1 (tools/dependencies.txt) here." >&2
    exit 1
  fi
  if [ "${REPOKIT_ALLOW_COVERAGE_GAPS:-}" = "1" ]; then
    echo "lizard not installed — complexity scan SKIPPED," \
         "accepted for this push via REPOKIT_ALLOW_COVERAGE_GAPS."
    # The ns-25 stamp must still record the skip (report
    # plumbing only — see 20-gitleaks.sh).
    if [ -n "${REPOKIT_REPORT_SKIPS:-}" ]; then
      printf 'complexity\tlizard is not installed — coverage gap accepted for this push via REPOKIT_ALLOW_COVERAGE_GAPS\n' \
        >> "$REPOKIT_REPORT_SKIPS" || true
    fi
    exit 0
  fi
  if python3 "$HERE/../coverage_gap.py" \
      "lizard is not installed — the complexity scan cannot run." \
      "Next steps: install lizard 1.26.1 (pip install \"lizard==1.26.1\" — the version pinned in tools/dependencies.txt), or if it is installed, put its directory on PATH. To skip this check permanently for THIS repo: repo-kit checks --off complexity. To proceed despite the gap for one push: REPOKIT_ALLOW_COVERAGE_GAPS=1 git push …" \
      "complexity"; then
    exit 0
  fi
  exit 1
fi
exec python3 -E -s "$HERE/../complexity_check.py" --repo . \
  --range "$RANGE"
