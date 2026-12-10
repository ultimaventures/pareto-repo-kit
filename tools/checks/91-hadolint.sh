#!/bin/sh
# Check: Hadolint over the Dockerfiles the range changes
# (ns-26) — the pinned Hadolint at the kit's warning failure
# threshold: error/warning findings FAIL this check (a
# BLOCKING tier, like shellcheck); info/style findings
# print but pass. Delegates to tools/hadolint_check.py,
# which extracts the changed Dockerfiles from the range's
# blobs; this script owns the missing-binary decision.
#
# APPLICABILITY FIRST (round 6 item 2, the shellcheck /
# osv arrangement): the enumeration runs BEFORE the binary
# is needed, so a push that changes no Dockerfiles never
# hears about Hadolint at all. When Dockerfiles changed
# and the binary does not: in AGENT MODE, or under the
# security profile, the environment is supervisor-built
# and guarantees the binary, so its absence fails closed.
# In PERSONAL mode a missing binary is a COVERAGE GAP: the
# shared helper (tools/coverage_gap.py) asks on the
# terminal, and with no terminal the check fails with the
# remedy in the message — install the binary, accept the
# gap for one push with REPOKIT_ALLOW_COVERAGE_GAPS=1, or
# disable the check for this repo with
# `repo-kit checks --off hadolint`.
set -u
HERE=$(dirname "$0")
RANGE="${1:-HEAD~1..HEAD}"
_COUNT=$(python3 -E -s "$HERE/../hadolint_check.py" \
  --repo . --range "$RANGE" --list) || {
  echo "hadolint: the range could not be read — failing closed"
  exit 1
}
if [ "$_COUNT" = "0" ]; then
  echo "hadolint: no Dockerfiles in range"
  exit 0
fi
if ! command -v hadolint >/dev/null 2>&1; then
  if [ "${REPOKIT_AGENT_MODE:-0}" = "1" ] || \
     [ "${REPOKIT_CHECK_PROFILE:-}" = "security" ]; then
    echo "hadolint is not installed — Dockerfile lint CANNOT" >&2
    echo "run, and agent mode or the security profile is in" >&2
    echo "use: this environment is expected to provide the" >&2
    echo "binary. Failing closed; the supervisor must install" >&2
    echo "hadolint 2.16.1 (tools/dependencies.txt) here." >&2
    exit 1
  fi
  if [ "${REPOKIT_ALLOW_COVERAGE_GAPS:-}" = "1" ]; then
    echo "hadolint is not installed — Dockerfile lint SKIPPED," \
         "accepted for this push via REPOKIT_ALLOW_COVERAGE_GAPS."
    # The ns-25 stamp must still record the skip (report
    # plumbing only — see 20-gitleaks.sh).
    if [ -n "${REPOKIT_REPORT_SKIPS:-}" ]; then
      printf 'hadolint\thadolint is not installed — coverage gap accepted for this push via REPOKIT_ALLOW_COVERAGE_GAPS\n' \
        >> "$REPOKIT_REPORT_SKIPS" || true
    fi
    exit 0
  fi
  if python3 "$HERE/../coverage_gap.py" \
      "hadolint is not installed — the Dockerfile lint cannot run." \
      "Next steps: install hadolint 2.16.1 (https://github.com/hadolint/hadolint/releases — the version pinned in tools/dependencies.txt), or if it is installed, put its directory on PATH. To skip this check permanently for THIS repo: repo-kit checks --off hadolint. To proceed despite the gap for one push: REPOKIT_ALLOW_COVERAGE_GAPS=1 git push …" \
      "hadolint"; then
    exit 0
  fi
  exit 1
fi
exec python3 -E -s "$HERE/../hadolint_check.py" --repo . \
  --range "$RANGE"
