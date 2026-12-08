#!/bin/sh
# Check: duplication measurement over the code files at the
# range tip's tree (ns-29 v0.5 build item 3) — how much of
# what the push publishes is copy-pasted clones of itself,
# measured by the pinned jscpd. REPORT-FIRST: findings are
# information and NEVER fail this check in v0.5; the engine
# reports them and exits 0. What fails here is the tier
# failing to RUN (the engine's own fail-closed verdict on a
# scanner that cannot complete). Delegates to
# tools/duplication_check.py, which extracts the tip's code
# files from blobs and renders the report; this script owns
# the missing-binary decision.
#
# APPLICABILITY FIRST (round 6 item 2, the shellcheck /
# osv arrangement): the enumeration runs BEFORE the binary
# is needed, so a repo with no code files never hears about
# the scanner at all. When code files exist and the binary
# does not: in AGENT MODE, or under the security profile,
# the environment is supervisor-built and guarantees the
# scanner, so its absence fails closed. In PERSONAL mode a
# missing scanner is a COVERAGE GAP: the shared helper
# (tools/coverage_gap.py) asks on the terminal, and with no
# terminal the check fails with the remedy in the message —
# install the scanner, accept the gap for one push with
# REPOKIT_ALLOW_COVERAGE_GAPS=1, or disable the check for
# this repo with `repo-kit checks --off duplication`.
#
# AGENT MODE: the scan runs ONLY on the supervisor's
# configuration — the engine passes --config naming the
# tooling's tools/jscpd.json and a neutral working
# directory, so the scanned repo's own .jscpd.json is never
# extracted and never discovered (verified on the pinned
# 5.4.3: config discovery is from the working directory,
# and an explicit --config replaces it). The supervisor
# blesses settings in the supervisor config, never by the
# scanned repo's say-so (the gitleaks / osv-scanner
# arrangement). In personal mode the repo author's own
# committed .jscpd.json applies, as theirs to use.
set -u
HERE=$(dirname "$0")
RANGE="${1:-HEAD~1..HEAD}"
_COUNT=$(python3 -E -s "$HERE/../duplication_check.py" \
  --repo . --range "$RANGE" --list) || {
  echo "duplication: the range could not be read — failing closed"
  exit 1
}
if [ "$_COUNT" = "0" ]; then
  echo "duplication: no code files in range"
  exit 0
fi
if ! command -v jscpd >/dev/null 2>&1; then
  if [ "${REPOKIT_AGENT_MODE:-0}" = "1" ] || \
     [ "${REPOKIT_CHECK_PROFILE:-}" = "security" ]; then
    echo "jscpd not installed — duplication scan CANNOT" >&2
    echo "run, and agent mode or the security profile is in" >&2
    echo "use: this environment is expected to provide the" >&2
    echo "scanner. Failing closed; the supervisor must install" >&2
    echo "jscpd 5.4.3 (tools/dependencies.txt) here." >&2
    exit 1
  fi
  if [ "${REPOKIT_ALLOW_COVERAGE_GAPS:-}" = "1" ]; then
    echo "jscpd not installed — duplication scan SKIPPED," \
         "accepted for this push via REPOKIT_ALLOW_COVERAGE_GAPS."
    # The ns-25 stamp must still record the skip (report
    # plumbing only — see 20-gitleaks.sh).
    if [ -n "${REPOKIT_REPORT_SKIPS:-}" ]; then
      printf 'duplication\tjscpd is not installed — coverage gap accepted for this push via REPOKIT_ALLOW_COVERAGE_GAPS\n' \
        >> "$REPOKIT_REPORT_SKIPS" || true
    fi
    exit 0
  fi
  if python3 "$HERE/../coverage_gap.py" \
      "jscpd is not installed — the duplication scan cannot run." \
      "Next steps: install jscpd 5.4.3 (https://github.com/kucherenko/jscpd/releases — the version pinned in tools/dependencies.txt), or if it is installed, put its directory on PATH. To skip this check permanently for THIS repo: repo-kit checks --off duplication. To proceed despite the gap for one push: REPOKIT_ALLOW_COVERAGE_GAPS=1 git push …" \
      "duplication"; then
    exit 0
  fi
  exit 1
fi
exec python3 -E -s "$HERE/../duplication_check.py" --repo . \
  --range "$RANGE"
