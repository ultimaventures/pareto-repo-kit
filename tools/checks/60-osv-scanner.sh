#!/bin/sh
# Check: OSV-Scanner dependency-vulnerability scan over the
# lockfiles at the range's tip (ns-26(b)) — the dependency
# state the push publishes, matched against the live OSV
# database. Findings FAIL the check (the hard-tier precedent
# for security findings: a known-vulnerable dependency is
# not advice; ci_checks' warnings are the kit's only
# advisory tier). Delegates to tools/osv_check.py, which
# extracts the tip's lockfiles from blobs and reports per
# finding; this script owns the missing-binary decision.
#
# APPLICABILITY FIRST (round 6 item 2, the shellcheck
# arrangement): the enumeration runs BEFORE the binary is
# needed, so a repo with no dependency lockfiles never hears
# about the scanner at all. When lockfiles exist and the
# binary does not: in AGENT MODE, or under the security
# profile, the environment is supervisor-built and
# guarantees the scanner, so its absence fails closed. In
# PERSONAL mode a missing scanner is a COVERAGE GAP: the
# shared helper (tools/coverage_gap.py) asks on the
# terminal, and with no terminal the check fails with the
# remedy in the message — install the scanner, accept the
# gap for one push with REPOKIT_ALLOW_COVERAGE_GAPS=1, or
# disable the check for this repo with
# `repo-kit checks --off osv-scanner`.
#
# AGENT MODE: the scan runs ONLY on the supervisor's
# configuration — the engine passes --config naming the
# tooling's tools/osv-scanner.toml, which replaces the
# scanned repo's own osv-scanner.toml files (verified on
# the pinned 2.7.1), and no repo config is extracted. The
# supervisor blesses suppressions in the supervisor config,
# never by the scanned repo's say-so (the gitleaks
# arrangement, v0.4.4). In personal mode the repo's own
# configs apply, as its author's to use.
set -u
HERE=$(dirname "$0")
RANGE="${1:-HEAD~1..HEAD}"
_COUNT=$(python3 -E -s "$HERE/../osv_check.py" --repo . \
  --range "$RANGE" --list) || {
  echo "osv-scanner: the range could not be read — failing closed"
  exit 1
}
if [ "$_COUNT" = "0" ]; then
  echo "osv-scanner: no dependency lockfiles in range"
  exit 0
fi
if ! command -v osv-scanner >/dev/null 2>&1; then
  if [ "${REPOKIT_AGENT_MODE:-0}" = "1" ] || \
     [ "${REPOKIT_CHECK_PROFILE:-}" = "security" ]; then
    echo "osv-scanner not installed — dependency scan CANNOT" >&2
    echo "run, and agent mode or the security profile is in" >&2
    echo "use: this environment is expected to provide the" >&2
    echo "scanner. Failing closed; the supervisor must install" >&2
    echo "osv-scanner 2.7.1 (tools/dependencies.txt) here." >&2
    exit 1
  fi
  if [ "${REPOKIT_ALLOW_COVERAGE_GAPS:-}" = "1" ]; then
    echo "osv-scanner not installed — dependency scan SKIPPED," \
         "accepted for this push via REPOKIT_ALLOW_COVERAGE_GAPS."
    # The ns-25 stamp must still record the skip (report
    # plumbing only — see 20-gitleaks.sh).
    if [ -n "${REPOKIT_REPORT_SKIPS:-}" ]; then
      printf 'osv-scanner\tosv-scanner is not installed — coverage gap accepted for this push via REPOKIT_ALLOW_COVERAGE_GAPS\n' \
        >> "$REPOKIT_REPORT_SKIPS" || true
    fi
    exit 0
  fi
  if python3 "$HERE/../coverage_gap.py" \
      "osv-scanner is not installed — the dependency-vulnerability scan cannot run." \
      "Next steps: install osv-scanner 2.7.1 (https://github.com/google/osv-scanner/releases — the version pinned in tools/dependencies.txt), or if it is installed, put its directory on PATH. To skip this check permanently for THIS repo: repo-kit checks --off osv-scanner. To proceed despite the gap for one push: REPOKIT_ALLOW_COVERAGE_GAPS=1 git push …" \
      "osv-scanner"; then
    exit 0
  fi
  exit 1
fi
exec python3 -E -s "$HERE/../osv_check.py" --repo . \
  --range "$RANGE"
