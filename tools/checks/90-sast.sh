#!/bin/sh
# Check: SAST / dangerous-sink report over the code files
# the range changes (ns-18) — the pinned Opengrep over the
# kit's OWN vendored ruleset (tools/sast-rules/), naming
# the dangerous sinks a change opens (eval, unsafe
# deserialization, shell=True, yaml.load) as an attention
# list of file, line and rule. REPORT-FIRST: findings are
# information and NEVER fail this check; the engine reports
# them and exits 0. What fails here is the tier failing to
# RUN (the engine's own fail-closed verdict on a scan that
# cannot complete, including errors the engine reports in
# its own output). Delegates to tools/sast_check.py, which
# extracts the changed files from the tip's blobs; this
# script owns the missing-engine decision.
#
# APPLICABILITY FIRST (round 6 item 2, the shellcheck /
# osv / duplication / complexity arrangement): the
# enumeration runs BEFORE the engine is needed, so a push
# that changes no code files never hears about Opengrep at
# all. When code files changed and the engine does not:
# in AGENT MODE, or under the security profile, the
# environment is supervisor-built and guarantees the
# engine, so its absence fails closed. In PERSONAL mode a
# missing engine is a COVERAGE GAP: the shared helper
# (tools/coverage_gap.py) asks on the terminal, and with
# no terminal the check fails with the remedy in the
# message — install the engine, accept the gap for one
# push with REPOKIT_ALLOW_COVERAGE_GAPS=1, or disable the
# check for this repo with `repo-kit checks --off sast`.
set -u
HERE=$(dirname "$0")
RANGE="${1:-HEAD~1..HEAD}"
_COUNT=$(python3 -E -s "$HERE/../sast_check.py" \
  --repo . --range "$RANGE" --list) || {
  echo "sast: the range could not be read — failing closed"
  exit 1
}
if [ "$_COUNT" = "0" ]; then
  echo "sast: no changed code files in range"
  exit 0
fi
if ! command -v opengrep >/dev/null 2>&1; then
  if [ "${REPOKIT_AGENT_MODE:-0}" = "1" ] || \
     [ "${REPOKIT_CHECK_PROFILE:-}" = "security" ]; then
    echo "opengrep is not installed — sast scan CANNOT" >&2
    echo "run, and agent mode or the security profile is in" >&2
    echo "use: this environment is expected to provide the" >&2
    echo "engine. Failing closed; the supervisor must install" >&2
    echo "opengrep 1.33.1 (tools/dependencies.txt) here." >&2
    exit 1
  fi
  if [ "${REPOKIT_ALLOW_COVERAGE_GAPS:-}" = "1" ]; then
    echo "opengrep is not installed — sast scan SKIPPED," \
         "accepted for this push via REPOKIT_ALLOW_COVERAGE_GAPS."
    # The ns-25 stamp must still record the skip (report
    # plumbing only — see 20-gitleaks.sh).
    if [ -n "${REPOKIT_REPORT_SKIPS:-}" ]; then
      printf 'sast\topengrep is not installed — coverage gap accepted for this push via REPOKIT_ALLOW_COVERAGE_GAPS\n' \
        >> "$REPOKIT_REPORT_SKIPS" || true
    fi
    exit 0
  fi
  if python3 "$HERE/../coverage_gap.py" \
      "opengrep is not installed — the sast scan cannot run." \
      "Next steps: install opengrep 1.33.1 (https://github.com/opengrep/opengrep/releases — the version pinned in tools/dependencies.txt), or if it is installed, put its directory on PATH. To skip this check permanently for THIS repo: repo-kit checks --off sast. To proceed despite the gap for one push: REPOKIT_ALLOW_COVERAGE_GAPS=1 git push …" \
      "sast"; then
    exit 0
  fi
  exit 1
fi
exec python3 -E -s "$HERE/../sast_check.py" --repo . \
  --range "$RANGE"
