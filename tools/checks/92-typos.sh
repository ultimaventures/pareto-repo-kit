#!/bin/sh
# Check: typos over the text files the range changes
# (ns-26) — the pinned typos spell checker, filename
# checking ON: typos found FAIL this check (a BLOCKING
# tier), naming file, line, typo and correction. Delegates
# to tools/typos_check.py, which extracts the changed text
# files from the range's blobs; this script owns the
# missing-binary decision.
#
# APPLICABILITY FIRST (round 6 item 2, the shellcheck /
# osv arrangement): the enumeration runs BEFORE the binary
# is needed, so a push that changes no text files never
# hears about typos at all. When text files changed and
# the binary does not: in AGENT MODE, or under the
# security profile, the environment is supervisor-built
# and guarantees the binary, so its absence fails closed.
# In PERSONAL mode a missing binary is a COVERAGE GAP: the
# shared helper (tools/coverage_gap.py) asks on the
# terminal, and with no terminal the check fails with the
# remedy in the message — install the binary, accept the
# gap for one push with REPOKIT_ALLOW_COVERAGE_GAPS=1, or
# disable the check for this repo with
# `repo-kit checks --off typos`.
set -u
HERE=$(dirname "$0")
RANGE="${1:-HEAD~1..HEAD}"
_COUNT=$(python3 -E -s "$HERE/../typos_check.py" \
  --repo . --range "$RANGE" --list) || {
  echo "typos: the range could not be read — failing closed"
  exit 1
}
if [ "$_COUNT" = "0" ]; then
  echo "typos: no changed text files in range"
  exit 0
fi
if ! command -v typos >/dev/null 2>&1; then
  if [ "${REPOKIT_AGENT_MODE:-0}" = "1" ] || \
     [ "${REPOKIT_CHECK_PROFILE:-}" = "security" ]; then
    echo "typos is not installed — spell check CANNOT" >&2
    echo "run, and agent mode or the security profile is in" >&2
    echo "use: this environment is expected to provide the" >&2
    echo "binary. Failing closed; the supervisor must install" >&2
    echo "typos 1.53.0 (tools/dependencies.txt) here." >&2
    exit 1
  fi
  if [ "${REPOKIT_ALLOW_COVERAGE_GAPS:-}" = "1" ]; then
    echo "typos is not installed — spell check SKIPPED," \
         "accepted for this push via REPOKIT_ALLOW_COVERAGE_GAPS."
    # The ns-25 stamp must still record the skip (report
    # plumbing only — see 20-gitleaks.sh).
    if [ -n "${REPOKIT_REPORT_SKIPS:-}" ]; then
      printf 'typos\ttypos is not installed — coverage gap accepted for this push via REPOKIT_ALLOW_COVERAGE_GAPS\n' \
        >> "$REPOKIT_REPORT_SKIPS" || true
    fi
    exit 0
  fi
  if python3 "$HERE/../coverage_gap.py" \
      "typos is not installed — the spell check cannot run." \
      "Next steps: install typos 1.53.0 (https://github.com/crate-ci/typos/releases — the version pinned in tools/dependencies.txt), or if it is installed, put its directory on PATH. To skip this check permanently for THIS repo: repo-kit checks --off typos. To proceed despite the gap for one push: REPOKIT_ALLOW_COVERAGE_GAPS=1 git push …" \
      "typos"; then
    exit 0
  fi
  exit 1
fi
exec python3 -E -s "$HERE/../typos_check.py" --repo . \
  --range "$RANGE"
