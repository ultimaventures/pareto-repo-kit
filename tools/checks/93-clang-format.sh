#!/bin/sh
# Check: clang-format over the C/C++ sources the range
# changes — the twelfth canonical check, a BLOCKING tier
# like hadolint/typos, carrying two advisory sub-tiers
# (gersemi for CMake, clang-tidy when a compilation
# database already exists) that print and never block.
# Delegates to tools/clang_format_check.py; this script
# owns the missing-binary decision.
#
# APPLICABILITY FIRST (the shellcheck / hadolint
# arrangement): the enumeration runs BEFORE the binary is
# needed, so a push that changes no config-covered C/C++
# sources never hears about clang-format's absence — the
# driver still runs, to print the named no-config
# advisory skip and the advisory tiers. When covered
# sources changed and the pinned binary does not resolve
# (absent, or present at the wrong version — output drift
# between versions is the tool's standing complaint, so a
# system clang-format is never a fallback): in AGENT
# MODE, or under the security profile, the environment is
# supervisor-built and guarantees the binary, so its
# absence fails closed. In PERSONAL mode it is a COVERAGE
# GAP: the shared helper (tools/coverage_gap.py) asks on
# the terminal, and with no terminal the check fails with
# the remedy in the message — install the pinned wheel,
# accept the gap for one push with
# REPOKIT_ALLOW_COVERAGE_GAPS=1, or disable the check for
# this repo with `repo-kit checks --off clang-format`.
# An accepted gap still runs the advisory tiers
# (--gap-accepted); only the blocking tier stands down,
# and the stamp records the skip.
#
# Lookup matches file_hygiene._resolve_tool: PATH first,
# the provisioner install dir ($REPOKIT_TOOLS_DIR or
# ~/.local/bin) as fallback in personal mode, PATH only
# in agent mode. Agent mode is marker-OR-env
# (hooks/enforced.marker in the tooling checkout, or
# REPOKIT_AGENT_MODE=1 from the dispatcher) — the same
# test the driver makes, so invoking this wrapper
# directly cannot split lookup from config discovery.
# The pinned version must appear as an exact token in a
# successful --version probe: 23.1.80 is not the pin, and
# a probe that exits nonzero reports nothing usable. The
# probe is time-bounded (10s, via python3 — no timeout(1)
# on stock macOS): a binary that hangs on --version is a
# missing tool for coverage-gap purposes, never a hung
# push.
set -u
HERE=$(dirname "$0")
RANGE="${1:-HEAD~1..HEAD}"
PIN="23.1.8"
_AGENT=0
if [ "${REPOKIT_AGENT_MODE:-0}" = "1" ] || \
   [ -f "$HERE/../../hooks/enforced.marker" ]; then
  _AGENT=1
fi
_COUNT=$(python3 -E -s "$HERE/../clang_format_check.py" \
  --repo . --range "$RANGE" --list) || {
  echo "clang-format: the range could not be read — failing closed"
  exit 1
}
if [ "$_COUNT" = "0" ]; then
  exec python3 -E -s "$HERE/../clang_format_check.py" \
    --repo . --range "$RANGE"
fi
_EXE=$(command -v clang-format 2>/dev/null || true)
if [ -z "$_EXE" ] && [ "$_AGENT" != "1" ]; then
  # HOME may be unset (set -u would kill the script on
  # $HOME): with neither REPOKIT_TOOLS_DIR nor HOME there
  # is no fallback dir, matching the driver's lookup.
  _TD="${REPOKIT_TOOLS_DIR:-}"
  if [ -z "$_TD" ] && [ -n "${HOME:-}" ]; then
    _TD="$HOME/.local/bin"
  fi
  if [ -n "$_TD" ] && [ -x "$_TD/clang-format" ]; then
    _EXE="$_TD/clang-format"
  fi
fi
_PROBLEM=""
if [ -z "$_EXE" ]; then
  _PROBLEM="clang-format is not installed"
else
  _VER=$(python3 -E -s - "$_EXE" <<'PYEOF'
import subprocess, sys
try:
    proc = subprocess.run([sys.argv[1], "--version"],
                          capture_output=True, timeout=10)
except subprocess.TimeoutExpired:
    sys.exit(124)
except OSError:
    sys.exit(127)
sys.stdout.write(proc.stdout.decode("utf-8", "replace"))
sys.exit(proc.returncode)
PYEOF
)
  _VRC=$?
  _PIN_RE=$(printf '%s' "$PIN" | sed 's/\./\\./g')
  if [ "$_VRC" -eq 124 ]; then
    _PROBLEM="clang-format at $_EXE --version timed out after 10s, so it is treated as a missing tool"
  elif [ "$_VRC" -ne 0 ]; then
    _PROBLEM="clang-format at $_EXE --version exited $_VRC, so it does not report the pinned $PIN"
  elif ! printf '%s\n' "$_VER" | grep -Eq \
      "(^|[^0-9A-Za-z.+-])$_PIN_RE([^0-9A-Za-z.+-]|\$)"; then
    _PROBLEM="clang-format at $_EXE is not the pinned $PIN"
  fi
fi
if [ -n "$_PROBLEM" ]; then
  if [ "$_AGENT" = "1" ] || \
     [ "${REPOKIT_CHECK_PROFILE:-}" = "security" ]; then
    echo "$_PROBLEM — C/C++ format check CANNOT" >&2
    echo "run, and agent mode or the security profile is in" >&2
    echo "use: this environment is expected to provide the" >&2
    echo "pinned binary. Failing closed; the supervisor must" >&2
    echo "install clang-format $PIN (tools/dependencies.txt)" >&2
    echo "here. A system clang-format of another version is" >&2
    echo "never a fallback — its output drifts by version." >&2
    exit 1
  fi
  if [ "${REPOKIT_ALLOW_COVERAGE_GAPS:-}" = "1" ]; then
    echo "$_PROBLEM — C/C++ format check SKIPPED," \
         "accepted for this push via REPOKIT_ALLOW_COVERAGE_GAPS."
    # The ns-25 stamp must still record the skip (report
    # plumbing only — see 20-gitleaks.sh).
    if [ -n "${REPOKIT_REPORT_SKIPS:-}" ]; then
      printf 'clang-format\t%s — coverage gap accepted for this push via REPOKIT_ALLOW_COVERAGE_GAPS\n' \
        "$_PROBLEM" >> "$REPOKIT_REPORT_SKIPS" || true
    fi
    exec python3 -E -s "$HERE/../clang_format_check.py" \
      --repo . --range "$RANGE" --gap-accepted
  fi
  if python3 "$HERE/../coverage_gap.py" \
      "$_PROBLEM — the C/C++ format check cannot run." \
      "Next steps: run repo-kit install-tools (installs the pinned clang-format $PIN wheel from tools/dependencies.txt), or pip install \"clang-format==$PIN\" and put its directory on PATH. A system clang-format of another version is never used — its output drifts by version. To skip this check permanently for THIS repo: repo-kit checks --off clang-format. To proceed despite the gap for one push: REPOKIT_ALLOW_COVERAGE_GAPS=1 git push …" \
      "clang-format"; then
    exec python3 -E -s "$HERE/../clang_format_check.py" \
      --repo . --range "$RANGE" --gap-accepted
  fi
  exit 1
fi
exec python3 -E -s "$HERE/../clang_format_check.py" --repo . \
  --range "$RANGE"
