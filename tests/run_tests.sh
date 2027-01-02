#!/usr/bin/env bash
# RepoKit scenario/regression suite — IN the repo (v0.4.8, secondary
# review pass 1 blocker 2): the rounds before this one ran suites
# from scratch space and lost them; this file is the durable form,
# and CI runs it on the PR checkout (.github/workflows/self-gate.yml,
# "tests" job).
#
# Usage: tests/run_tests.sh [SECTION ...]   (default: all sections)
# Sections: patterns firstpush worktree override agent service
#           packet packetux setup units dashboard merges pins
#           fixpass orchestration defaults osv duplication
#           complexity report map coderabbit frontdoor advisory
#           selfmod selfmodbuilder sast hadolint typos
#           hadolintbuilder typosbuilder ns47fix v061 release061
#           v062 v063 cpp v070
#
# Every case builds scratch repos/toolings under a mktemp dir and
# pushes to a local bare remote — no network, no real pattern list.
# gitleaks: if the real binary is absent, a fake exit-0 gitleaks is
# put on PATH for pushes (the cases that test its ABSENCE manage
# their own PATH). shellcheck cases SKIP if shellcheck is absent.
set -u
SRC=$(cd "$(dirname "$0")/.." && pwd)
WORK=$(mktemp -d /tmp/repokit-tests.XXXXXX)
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0; SKIP=0; FAILED_CASES=""
FAKEBIN="$WORK/fakebin"; mkdir -p "$FAKEBIN"
if ! command -v gitleaks >/dev/null 2>&1; then
  printf '#!/bin/sh\nexit 0\n' > "$FAKEBIN/gitleaks"; chmod +x "$FAKEBIN/gitleaks"
fi
export PATH="$FAKEBIN:$PATH"
# Item D (v0.5 preface): scrub ambient REPOKIT_* variables
# before any case runs. A suite verdict must never depend
# on the runner's environment — the ambient-env class that
# failed the v0.4.9 PR's first CI run through GITHUB_ACTIONS
# (fixed per-case there); this is the general form for the
# kit's own variables. Cases that exercise a REPOKIT_*
# variable set it explicitly for that run.
for v in $(compgen -e); do
  case "$v" in REPOKIT_*) unset "$v" ;; esac
done
unset v
# v0.6.2: the gate/setup tool lookup falls back to the
# provisioner install dir (~/.local/bin by default) — point
# it at an empty scratch dir so a developer machine's real
# installed tools never leak into "engine missing" cases.
# Cases exercising the fallback set REPOKIT_TOOLS_DIR
# explicitly for that run.
REPOKIT_TOOLS_DIR="$WORK/no-tools"; mkdir -p "$REPOKIT_TOOLS_DIR"
export REPOKIT_TOOLS_DIR
HAVE_SHELLCHECK=0; command -v shellcheck >/dev/null 2>&1 && HAVE_SHELLCHECK=1

ok()   { PASS=$((PASS+1)); echo "ok   - $1"; }
bad()  { FAIL=$((FAIL+1)); FAILED_CASES="$FAILED_CASES $1"; echo "FAIL - $1"; }
skip() { SKIP=$((SKIP+1)); echo "skip - $1"; }
# expect_rc <want:0|1> <case> <rc>
expect_rc() { if [ "$1" = "0" ] && [ "$3" -eq 0 ]; then ok "$2"; elif [ "$1" = "1" ] && [ "$3" -ne 0 ]; then ok "$2"; else bad "$2 (rc=$3, wanted $1)"; fi }
# expect_rc_exact <want> <case> <rc> — like expect_rc, but the
# code must match EXACTLY (v0.5.1 fix pass, Major 2: the plain
# refusal paths of the dispatcher and the packet tool return 2,
# the argparse convention; those cases pin the exact value
# instead of expect_rc's 0-vs-nonzero contract).
expect_rc_exact() { if [ "$3" -eq "$1" ]; then ok "$2"; else bad "$2 (rc=$3, wanted exactly $1)"; fi }
# expect_grep <case> <file> <pattern>
expect_grep() { if grep -q -- "$3" "$2" 2>/dev/null; then ok "$1"; else bad "$1 (pattern '$3' not in output)"; fi }
expect_no_grep() { if grep -q -- "$3" "$2" 2>/dev/null; then bad "$1 (pattern '$3' unexpectedly in output)"; else ok "$1"; fi }

# new_tooling DIR — a fixture tooling checkout with test patterns.
new_tooling() {
  mkdir -p "$1"
  cp -r "$SRC/hooks" "$SRC/tools" "$SRC/install" "$SRC/templates" "$1/"
  cp "$SRC/VERSION" "$1/"
  rm -rf "$1/tools/__pycache__"
  printf 'swordfish\n@example\\.test\n' > "$1/patterns-relaxed.txt"
}
# install_hook REPO TOOLING — bake the dispatcher like install_hooks does.
install_hook() {
  sed "s|__TOOLING_HOME__|$2|g" "$2/hooks/pre-push" > "$1/.git/hooks/pre-push"
  chmod +x "$1/.git/hooks/pre-push"
}
# new_repo DIR TOOLING — repo + bare remote + hook; prints nothing.
new_repo() {
  git init -q -b main "$1"; git init -q --bare "$1-remote.git"
  git -C "$1" config user.email t@t; git -C "$1" config user.name t
  git -C "$1" remote add origin "$1-remote.git"
  install_hook "$1" "$2"
}
commit() { # REPO MSG
  git -C "$1" add -A; git -C "$1" commit -qm "$2"
}
# push REPO [REFSPEC] — no controlling terminal; output in $OUT, rc returned.
OUT="$WORK/last-push.out"
push() {
  local repo=$1 ref=${2:-main}
  setsid git -C "$repo" push origin "$ref" >"$OUT" 2>&1
  return $?
}
# push_pty REPO INPUT — push under a pty, feeding INPUT on stdin lines.
push_pty() {
  local repo=$1 input=$2
  # The GITHUB_ACTIONS scrub matters (the ci_checks cases'
  # note, in reverse): the runner injects the variable into
  # every step, and the gate's terminal helper treats its
  # presence as "no terminal, by rule" — so unscrubbed, the
  # adoption prompt can never ask in CI and the prompt cases
  # below test nothing. A local interactive push, which is
  # what these cases simulate, never carries the variable.
  printf '%s' "$input" | env -u GITHUB_ACTIONS script -qec "git -C $repo push origin main" /dev/null >"$OUT" 2>&1
  return $?
}

section_patterns() {
  local T="$WORK/t-pat" R="$WORK/r-pat"
  new_tooling "$T"; new_repo "$R" "$T"
  echo clean > "$R/a.txt"; commit "$R" init
  push "$R"; expect_rc 0 "patterns: clean first push passes" $?
  echo "the word is swordfish" > "$R/b.txt"; commit "$R" add-b
  push "$R"; expect_rc 1 "patterns: pattern in content blocks" $?
  expect_grep "patterns: block names the tier" "$OUT" "relaxed"
  git -C "$R" reset -q --hard HEAD~1
  mkdir -p "$R/docs"; echo x > "$R/docs/swordfish-notes.md"; commit "$R" add-path
  push "$R"; expect_rc 1 "patterns: pattern in file path blocks" $?
  git -C "$R" reset -q --hard HEAD~1
  echo x > "$R/José García.md"; commit "$R" add-jose
  push "$R"; expect_rc 0 "patterns: non-ASCII filename, clean content, passes" $?
  echo "contact me@example.test" > "$R/c.txt"; commit "$R" add-mail
  push "$R"; expect_rc 1 "patterns: second pattern blocks" $?
  git -C "$R" reset -q --hard HEAD~1
  # UTF-16LE pattern inside a binary blob blocks (blob extraction).
  python3 - "$R/bin.dat" <<'EOF'
import sys
data = b"\x00\x01\x02" + "swordfish".encode("utf-16-le") + b"\x00" * 64
open(sys.argv[1], "wb").write(data)
EOF
  commit "$R" add-bin
  push "$R"; expect_rc 1 "patterns: UTF-16LE pattern in binary blob blocks" $?
  git -C "$R" reset -q --hard HEAD~1
  # (If a regression let that push through, re-sync the remote so the
  # next case is a fast-forward, not a non-fast-forward rejection.)
  setsid git -C "$R" push --force origin main >/dev/null 2>&1
  # Extraction cap: a binary whose extracted text exceeds the cap.
  # Personal mode, no terminal: the cap is a coverage gap -> fail.
  python3 - "$R/big.dat" <<'EOF'
import sys
buf = bytearray(b"\x00A" * 4)
while len(buf) < 400 * 1024:
    buf += b"\x00" + bytes([65 + (len(buf) % 26)])
open(sys.argv[1], "wb").write(bytes(buf))
EOF
  commit "$R" add-big
  push "$R"; expect_rc 1 "patterns: capped binary, no terminal, fails closed" $?
  expect_grep "patterns: cap failure explains itself" "$OUT" "cap"
  REPOKIT_ALLOW_COVERAGE_GAPS=1 push "$R"
  expect_rc 0 "patterns: capped binary + explicit gap acceptance passes" $?
}

section_firstpush() {
  local T="$WORK/t-fp" R="$WORK/r-fp"
  new_tooling "$T"; new_repo "$R" "$T"
  # Root commit carries a hygiene failure (conflict marker) — the
  # first push of a new repo must run ALL checks on the empty-tree
  # range and catch it (secondary review passes 5/6).
  printf 'a\n<<<<<<< HEAD\nx\n=======\ny\n>>>>>>> side\n' > "$R/conflicted.txt"
  echo hello > "$R/a.txt"; commit "$R" root
  push "$R"; expect_rc 1 "firstpush: conflict marker in root commit blocks" $?
  # Amend the root clean: a marker fixed in a FOLLOW-UP commit still
  # publishes (every commit is public), so the clean case must be a
  # clean history, not a cleaned-up one.
  printf 'a\n' > "$R/conflicted.txt"
  git -C "$R" add -A; git -C "$R" commit -q --amend -m root-clean
  push "$R"; expect_rc 0 "firstpush: clean root commit passes all checks" $?
  if [ "$HAVE_SHELLCHECK" = 1 ]; then
    printf '#!/bin/sh\nfoo( bar\n' > "$R/bad.sh"; commit "$R" bad-shell
    push "$R"; expect_rc 1 "firstpush: shell syntax error in range blocks" $?
    git -C "$R" reset -q --hard HEAD~1
  else
    skip "firstpush: shell syntax (no shellcheck)"
  fi
}

section_worktree() {
  local T="$WORK/t-wt" R="$WORK/r-wt"
  new_tooling "$T"; new_repo "$R" "$T"
  echo clean > "$R/a.txt"; commit "$R" init; push "$R" >/dev/null 2>&1
  if [ "$HAVE_SHELLCHECK" = 1 ]; then
    # Committed BAD, working tree cleaned afterwards: the check must
    # grade the COMMIT, so the push blocks (pass 6 blocker 1).
    printf '#!/bin/sh\nfoo( bar\n' > "$R/s.sh"; commit "$R" bad-shell
    printf '#!/bin/sh\necho clean\n' > "$R/s.sh"   # uncommitted "fix"
    push "$R"; expect_rc 1 "worktree: committed-bad/working-clean still blocks" $?
    git -C "$R" checkout -q -- "$R/s.sh" 2>/dev/null; git -C "$R" reset -q --hard HEAD~1
    # Committed CLEAN, working tree dirtied afterwards: the push must
    # NOT fail for content that is not in it.
    printf '#!/bin/sh\necho fine\n' > "$R/s.sh"; commit "$R" good-shell
    printf '#!/bin/sh\nfoo( bar\n' > "$R/s.sh"       # uncommitted breakage
    push "$R"; expect_rc 0 "worktree: committed-clean/working-dirty passes" $?
    git -C "$R" checkout -q -- "$R/s.sh"
  else
    skip "worktree: shell cases (no shellcheck)"
  fi
  # A private-key-shaped blob committed and REMOVED before the tip:
  # hygiene must still see the intermediate commit's blob.
  printf -- '-----BEGIN %s PRIVATE KEY-----\nfake\n-----END %s PRIVATE KEY-----\n' 'OPENSSH' 'OPENSSH' > "$R/key.pem"
  commit "$R" add-key
  git -C "$R" rm -q "$R/key.pem"; commit "$R" remove-key
  push "$R"; expect_rc 1 "worktree: key added+removed mid-range still blocks" $?
  git -C "$R" reset -q --hard HEAD~2
  # A filename containing a newline must not silently evade checks.
  if [ "$HAVE_SHELLCHECK" = 1 ]; then
    printf '#!/bin/sh\nfoo( bar\n' > "$R/$(printf 'evil\nname.sh')"; commit "$R" newline-name
    push "$R"; expect_rc 1 "worktree: newline-named bad shell script blocks" $?
    git -C "$R" reset -q --hard HEAD~1
  else
    skip "worktree: newline name (no shellcheck)"
  fi
}

RK() { python3 "$SRC/install/repo-kit" "$@"; }

section_override() {
  local T="$WORK/t-ovr" R="$WORK/r-ovr"
  new_tooling "$T"; new_repo "$R" "$T"
  echo clean > "$R/a.txt"; commit "$R" init; push "$R" >/dev/null 2>&1
  local root; root=$(git -C "$R" rev-parse HEAD)
  # One pattern, three matches: grant via pty, push passes, consumed.
  printf 'swordfish one\nswordfish two\nswordfish three\n' > "$R/fp.txt"
  commit "$R" false-positive
  printf 'override\n' | script -qec "python3 $SRC/install/repo-kit override $R --tooling $T" /dev/null >"$OUT" 2>&1
  expect_grep "override: grant lists the pattern" "$OUT" "swordfish"
  push "$R"; expect_rc 0 "override: push passes under the allowance" $?
  # Consumed on use: the allowance file is gone, and a push that
  # RE-SCANS the same commits (a fresh remote that has none of
  # them) blocks — the one-push allowance does not apply twice.
  # (Pushing the same tip to a second ref on the SAME remote is
  # not a second use: those commits are already on that server,
  # so the scan set is empty and there is nothing to apply.)
  if [ -e "$R/.git/repokit-override.json" ]; then bad "override: allowance file consumed by the push"; else ok "override: allowance file consumed by the push"; fi
  git init -q --bare "$R-other.git"; git -C "$R" remote add other "$R-other.git"
  setsid git -C "$R" push other main >"$OUT" 2>&1
  expect_rc 1 "override: allowance is consumed (re-scan on a fresh remote blocks)" $?
  git -C "$R" remote remove other
  git -C "$R" reset -q --hard "$root"
  # Commit-set binding (pass 5 major 2): main gains a swordfish commit
  # S (pushed bypassing the hook — fixture setup). A feature branch on
  # top of S gets an override for its own false positive F (grant
  # range S..F). Pushing F's tip onto a branch based at the ROOT makes
  # the push range {S, F} — S was never approved, so it must block.
  printf 'swordfish on main\n' > "$R/sneak.txt"; commit "$R" main-hit
  # --force: scenario 1's reset rewound local main, so the remote's
  # main (scenario 1's tip) is not an ancestor — without the force
  # this fixture push is rejected non-fast-forward and S never
  # reaches the server, which silently breaks the premise below.
  setsid git -C "$R" push --no-verify --force origin main >/dev/null 2>&1
  git -C "$R" checkout -qb feature
  printf 'swordfish false alarm\n' > "$R/fp2.txt"; commit "$R" feature-fp
  printf 'override\n' | script -qec "python3 $SRC/install/repo-kit override $R --tooling $T" /dev/null >"$OUT" 2>&1
  push "$R" feature; expect_rc 0 "override: approved range pushes" $?
  printf 'override\n' | script -qec "python3 $SRC/install/repo-kit override $R --tooling $T" /dev/null >"$OUT" 2>&1
  git -C "$R-remote.git" update-ref refs/heads/oldbase "$root"
  setsid git -C "$R" push origin feature:refs/heads/oldbase >"$OUT" 2>&1
  expect_rc 1 "override: same tip, larger unseen commit set, blocks" $?
  git -C "$R" push origin :oldbase >/dev/null 2>&1
  git -C "$R" checkout -q main; git -C "$R" reset -q --hard origin/main
  # Display package: >5 matches — capped view, nudge, --all, inline offer.
  python3 -c "
lines = ['hit swordfish number %d' % i for i in range(1, 9)]
open('$R/many.txt', 'w').write('\n'.join(lines) + '\n')"
  commit "$R" many-matches
  printf 'n\noverride\n' | script -qec "python3 $SRC/install/repo-kit override $R --tooling $T" /dev/null >"$OUT" 2>&1
  expect_no_grep "override: capped view hides match 8" "$OUT" "number 8"
  expect_grep "override: nudge names the pattern file" "$OUT" "patterns-relaxed.txt"
  expect_grep "override: capped view points at --all" "$OUT" "override --all"
  printf 'y\noverride\n' | script -qec "python3 $SRC/install/repo-kit override $R --tooling $T" /dev/null >"$OUT" 2>&1
  expect_grep "override: inline offer shows match 8 in place" "$OUT" "number 8"
  git -C "$R" reset -q --hard HEAD~1
  python3 -c "
lines = ['hit swordfish number %d' % i for i in range(1, 9)]
open('$R/many.txt', 'w').write('\n'.join(lines) + '\n')"
  commit "$R" many-matches-2
  printf 'override\n' | script -qec "python3 $SRC/install/repo-kit override $R --tooling $T --all" /dev/null >"$OUT" 2>&1
  expect_grep "override: --all shows match 8 without prompting" "$OUT" "number 8"
}

start_service() { # TOOLING PORT TOKEN ALLOWFILE
  REPOKIT_PATTERN_FILES="$1/patterns-relaxed.txt" \
  REPOKIT_PATTERN_TOKEN="$3" \
  REPOKIT_PATTERN_ALLOWANCE_FILE="$4" \
  REPOKIT_PATTERN_HOST=127.0.0.1 REPOKIT_PATTERN_PORT="$2" \
  python3 "$1/tools/pattern_service.py" \
    >"$WORK/service.log" 2>&1 &
  SVC_PID=$!
  local n=0
  while [ $n -lt 50 ]; do
    curl -s "http://127.0.0.1:$2/" >/dev/null 2>&1 && return 0
    n=$((n+1)); sleep 0.2
  done
  return 1
}
stop_service() { kill "$SVC_PID" 2>/dev/null; wait "$SVC_PID" 2>/dev/null; }

make_agent() { # REPO TOOLING PORT — enforce on against the service
  # (agent mode is a property of the TOOLING checkout, not the repo:
  # enforce takes no repo argument.)
  REPOKIT_ENFORCE_TOKEN=tok123 RK enforce on --tooling "$2" \
    --url "http://127.0.0.1:$3" </dev/null >/dev/null 2>&1
  # As supervisor, widen the dispatcher's pinned PATH to include the
  # suite's fakebin (where the fake gitleaks lives) — the supported
  # mechanism (REPOKIT_TRUSTED_PATH in enforced.env).
  printf 'REPOKIT_TRUSTED_PATH=%s:/usr/local/bin:/usr/bin:/bin\n' "$FAKEBIN" >> "$2/hooks/enforced.env"
}

section_agent() {
  local T="$WORK/t-ag" R="$WORK/r-ag" PORT=18741
  new_tooling "$T"; new_repo "$R" "$T"
  echo clean > "$R/a.txt"; commit "$R" init; push "$R" >/dev/null 2>&1
  start_service "$T" $PORT tok123 "$WORK/allowance.json" || { bad "agent: service starts"; return; }
  make_agent "$R" "$T" $PORT
  echo more > "$R/b.txt"; commit "$R" clean-2
  push "$R"; expect_rc 0 "agent: clean push passes via the service" $?
  echo swordfish > "$R/c.txt"; commit "$R" dirty
  push "$R"; expect_rc 1 "agent: pattern hit blocks via the service" $?
  git -C "$R" reset -q --hard HEAD~1
  # Forged boundary (pass 4 major): a new branch whose tip commit is
  # pre-registered as a local remote-tracking ref. Agent mode must
  # ignore local boundaries and scan the whole history.
  git -C "$R" checkout -qb nb
  echo swordfish > "$R/nb.txt"; commit "$R" nb-bad
  local badsha; badsha=$(git -C "$R" rev-parse HEAD)
  git -C "$R" update-ref refs/remotes/origin/nb "$badsha"
  push "$R" nb; expect_rc 1 "agent: forged remote-tracking boundary does not shrink the scan" $?
  git -C "$R" checkout -q main
  # enforced.env grammar parity: duplicate profile lines, LAST wins in
  # BOTH parsers. security first, full second -> hygiene (30) must run.
  local envf; envf=$(find "$T" "$R" -name "enforced.env" 2>/dev/null | head -1)
  if [ -n "$envf" ]; then
    printf 'REPOKIT_CHECK_PROFILE=full\n' >> "$envf"
    printf 'x\n<<<<<<< HEAD\ny\n' > "$R/conf.txt"; commit "$R" conflict
    push "$R"; expect_rc 1 "agent: duplicate profile lines resolve identically (last wins, full)" $?
    git -C "$R" reset -q --hard HEAD~1
  else
    bad "agent: enforced.env located"
  fi
  stop_service
  # Zero checks run is a failed push in agent mode (pass 4 major).
  local T2="$WORK/t-ag0" R2="$WORK/r-ag0" PORT2=18742
  new_tooling "$T2"; rm -f "$T2"/tools/checks/*.sh; new_repo "$R2" "$T2"
  echo clean > "$R2/a.txt"; commit "$R2" init
  start_service "$T2" $PORT2 tok123 "$WORK/allowance0.json" || { bad "agent0: service starts"; return; }
  make_agent "$R2" "$T2" $PORT2
  push "$R2"; expect_rc 1 "agent: zero checks running fails the push" $?
  stop_service
}

section_service() {
  local T="$WORK/t-svc" PORT=18743
  new_tooling "$T"
  start_service "$T" $PORT tok123 "$WORK/allowance-svc.json" || { bad "service: starts"; return; }
  # Short body: declare more than is sent — must NOT come back ok.
  local shortres
  shortres=$(python3 - "$PORT" <<'PYEOF'
import http.client, json, sys
port = int(sys.argv[1])
body = json.dumps({"chunks": ["clean text"]}).encode()
conn = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
conn.putrequest("POST", "/scan")
conn.putheader("X-Repokit-Token", "tok123")
conn.putheader("Content-Type", "application/json")
conn.putheader("Content-Length", str(len(body) + 500))
conn.endheaders()
conn.send(body)  # then close without sending the rest
try:
    resp = conn.getresponse(); data = resp.read()
    print("SHORT_OK" if (b'"ok": true' in data or b'"ok":true' in data) else "SHORT_REFUSED")
except Exception:
    print("SHORT_REFUSED")
conn.close()
PYEOF
)
  if [ "$shortres" = "SHORT_REFUSED" ]; then ok "service: truncated body is not a pass"; else bad "service: truncated body is not a pass"; fi
  stop_service
}

section_packet() {
  local T="$WORK/t-pk" R="$WORK/r-pk"
  new_tooling "$T"; new_repo "$R" "$T"
  mkdir -p "$R/review/packets"
  echo clean > "$R/a.txt"; commit "$R" init
  local base head
  base=$(git -C "$R" rev-parse HEAD)
  echo more > "$R/b.txt"; commit "$R" second; head=$(git -C "$R" rev-parse HEAD)
  GATE_PATTERNS_FILE="$T/patterns-relaxed.txt" \
    python3 "$T/tools/review_packet.py" --repo "$R" --base "$base" --no-copy >"$OUT" 2>&1
  expect_rc 0 "packet: clean packet generates" $?
  local state; state=$(find "$R/.git" \( -name "*packet-state*" -o -name "*last-reviewed*" \) -type f 2>/dev/null | head -1)
  local before=""; [ -n "$state" ] && before=$(cat "$state")
  echo "swordfish inside" > "$R/leak.txt"; commit "$R" leak
  GATE_PATTERNS_FILE="$T/patterns-relaxed.txt" \
    python3 "$T/tools/review_packet.py" --repo "$R" --base "$head" --no-copy >"$OUT" 2>&1
  expect_rc 1 "packet: packet containing a pattern hit is refused" $?
  if [ -n "$state" ]; then
    if [ "$(cat "$state")" = "$before" ]; then ok "packet: refused packet does not advance the reviewed stack"; else bad "packet: refused packet does not advance the reviewed stack"; fi
  else
    bad "packet: state file located"
  fi
  # A file larger than the old 20k per-file cap appears in FULL.
  git -C "$R" reset -q --hard HEAD~1
  python3 -c "
lines = ['line %05d filler' % i for i in range(2000)]
lines.append('TAILMARKER-UNIQUE')
open('$R/big.txt', 'w').write('\n'.join(lines) + '\n')"
  commit "$R" bigfile
  GATE_PATTERNS_FILE="$T/patterns-relaxed.txt" \
    python3 "$T/tools/review_packet.py" --repo "$R" --base "$head" --no-copy >"$OUT" 2>&1
  # Newest packet in the scratch repo (portably: BSD find has
  # no -printf, and shellcheck rightly distrusts parsing ls).
  local pkt="" f
  for f in "$R"/review/packets/*.md; do
    [ -e "$f" ] || continue
    if [ -z "$pkt" ] || [ "$f" -nt "$pkt" ]; then pkt=$f; fi
  done
  if [ -n "$pkt" ] && grep -q "TAILMARKER-UNIQUE" "$pkt"; then ok "packet: >20k file included in full"; else bad "packet: >20k file included in full"; fi
}

section_setup() {
  local T="$WORK/t-su"
  mkdir -p "$T"; cp -r "$SRC/install" "$SRC/tools" "$SRC/hooks" "$SRC/templates" "$T/"; cp "$SRC/VERSION" "$T/"; rm -rf "$T/tools/__pycache__"
  RK setup --tooling "$T" </dev/null >"$OUT" 2>&1
  expect_rc 1 "setup: closed stdin aborts instead of answering for the user" $?
  if [ -e "$T/patterns-relaxed.txt" ]; then bad "setup: aborted run writes no pattern list"; else ok "setup: aborted run writes no pattern list"; fi
  RK setup --tooling "$T" --no-gmail --email a@b.c --domain example.com --handle bob --name "Bob Smith" >"$OUT" 2>&1
  expect_rc 0 "setup: flags alone complete non-interactively" $?
  if [ -f "$T/patterns-relaxed.txt" ]; then
    expect_no_grep "setup: --no-gmail is honoured" "$T/patterns-relaxed.txt" "@gmail"
    local mode; mode=$(stat -c %a "$T/patterns-relaxed.txt" 2>/dev/null || stat -f %Lp "$T/patterns-relaxed.txt")
    if [ "$mode" = "600" ]; then ok "setup: pattern list written 0600"; else bad "setup: pattern list written 0600 (got $mode)"; fi
  else
    bad "setup: flags-alone run writes the list"
  fi
}

section_units() {
  local res
  res=$(python3 - "$SRC" <<'PYEOF'
import argparse, importlib.machinery, importlib.util, sys
src = sys.argv[1]
loader = importlib.machinery.SourceFileLoader("repokit", src + "/install/repo-kit")
spec = importlib.util.spec_from_loader("repokit", loader)
rk = importlib.util.module_from_spec(spec); loader.exec_module(rk)
ns = argparse.Namespace(variant="A", required_check=None, bypass_user_id=123)
try:
    rs = rk._load_ruleset(src, ns)
    print("RULESET_A_ACCEPTED" if "bypass_actors" in rs else "RULESET_A_REFUSED")
except Exception:
    print("RULESET_A_REFUSED")
PYEOF
)
  if [ "$res" = "RULESET_A_REFUSED" ]; then ok "units: variant A refuses a bypass actor"; else bad "units: variant A refuses a bypass actor"; fi
  setsid python3 "$SRC/tools/coverage_gap.py" "gap summary X" "remedy Y" </dev/null >"$OUT" 2>&1
  expect_rc 1 "units: coverage_gap with no terminal fails closed" $?
  expect_grep "units: coverage_gap failure prints the remedy" "$OUT" "remedy Y"
  # Unresolvable range base fails closed, never silently widened.
  local T="$WORK/t-un" R="$WORK/r-un"
  new_tooling "$T"; new_repo "$R" "$T"
  echo swordfish-old > "$R/old.txt"; commit "$R" old-hit
  echo clean > "$R/new.txt"; commit "$R" clean
  python3 "$T/tools/ci_checks.py" --repo "$R" --range "deadbeefdeadbeefdeadbeefdeadbeefdeadbeef..HEAD" >"$OUT" 2>&1
  expect_rc 1 "units: unresolvable base fails" $?
  expect_grep "units: failure names the range problem" "$OUT" "range"
}

section_dashboard() {
  local R="$WORK/r-dash"
  git init -q -b main "$R"; git -C "$R" config user.email t@t; git -C "$R" config user.name t
  printf -- '- [ ] ns-99 · cited step\n' > "$R/PLAN.md"
  git -C "$R" add -A; git -C "$R" commit -qm "feat: thing (ns-99)"
  # 510 further commits via fast-import — the citation falls outside
  # any 500-commit window (pass 3 major).
  python3 - "$R" <<'PYEOF'
import subprocess, sys
base = subprocess.run(["git", "-C", sys.argv[1], "rev-parse", "HEAD"],
                      capture_output=True, text=True).stdout.strip()
stream = []
for i in range(1, 512):
    # fast-import grammar: 'from' comes AFTER the message data,
    # not before author/committer (a misplaced 'from' aborts the
    # whole import — and an earlier draft of this fixture did
    # exactly that, leaving a 1-commit repo in which the citation
    # was trivially inside any window: the case passed vacuously).
    from_line = ("from %s\n" % base) if i == 1 else ""
    stream.append(
        "commit refs/heads/main\n"
        "author T <t@t> 1700000000 +0000\n"
        "committer T <t@t> 1700000000 +0000\n"
        "data 5\nbulk\n" + from_line)
p = subprocess.run(["git", "-C", sys.argv[1], "fast-import", "--quiet"],
                   input="".join(stream).encode())
sys.exit(p.returncode)
PYEOF
  # Guard the guard: the case only discriminates if the history
  # really is deeper than the old 500-commit window.
  local ncommits; ncommits=$(git -C "$R" rev-list --count HEAD)
  if [ "$ncommits" -gt 501 ]; then ok "dashboard: fixture history is deeper than 500 commits ($ncommits)"; else bad "dashboard: fixture history is deeper than 500 commits (got $ncommits)"; fi
  local res
  res=$(python3 - "$SRC" "$R" <<'PYEOF'
import importlib.util, sys
src, repo = sys.argv[1], sys.argv[2]
spec = importlib.util.spec_from_file_location("rd", src + "/tools/render_dashboard.py")
rd = importlib.util.module_from_spec(spec); spec.loader.exec_module(rd)
cited = rd.cited_steps(repo) if hasattr(rd, "cited_steps") else set()
print("CITED" if "ns-99" in cited else "NOT_CITED")
PYEOF
)
  if [ "$res" = "CITED" ]; then ok "dashboard: citation survives past 500 commits"; else bad "dashboard: citation survives past 500 commits"; fi
  # Item M (v0.5 preface): the caller template must not
  # paths-filter its push trigger — the dashboard renders
  # the commit log itself (activity feed + step citations
  # both derive from subjects), so the old filter silently
  # froze the feed on any push that touched none of the
  # listed files.
  if grep -Eq "^[[:space:]]+paths:" "$SRC/templates/workflows/dashboard.yml"; then bad "preface: dashboard caller template has no paths filter (item M)"; else ok "preface: dashboard caller template has no paths filter (item M)"; fi
}

section_merges() {
  local T="$WORK/t-mg" R="$WORK/r-mg"
  new_tooling "$T"; new_repo "$R" "$T"
  echo base > "$R/a.txt"; commit "$R" init; push "$R" >/dev/null 2>&1
  git -C "$R" checkout -qb side; echo side > "$R/s.txt"; commit "$R" side
  git -C "$R" checkout -q main; echo main > "$R/m.txt"; commit "$R" mainwork
  git -C "$R" merge -q --no-edit side >/dev/null 2>&1
  push "$R"; expect_rc 0 "merges: clean merge passes" $?
  # Evil merge: the pattern exists in NEITHER parent — it is created
  # by the conflict resolution, so only the merge's combined diff
  # can catch it.
  git -C "$R" checkout -qb topic; echo third > "$R/t.txt"; commit "$R" topic
  git -C "$R" checkout -q main; echo other > "$R/t.txt"; commit "$R" other
  git -C "$R" merge topic >/dev/null 2>&1 || true
  echo swordfish > "$R/t.txt"; git -C "$R" add "$R/t.txt"; git -C "$R" commit -qm "merge topic (evil)"
  push "$R"; expect_rc 1 "merges: evil merge (pattern only in combined diff) blocks" $?
}

section_pins() {
  python3 "$SRC/tools/check_pins.py" >"$OUT" 2>&1
  expect_rc 0 "pins: the tree's pins agree" $?
  # Final newlines (v0.5 fix pass, primary review minor 6):
  # ADR-008/009/010, the ADR template and tools/jscpd.json
  # shipped without one. The guard the reviewer asked for, so
  # the ADR-007-era newline fix cannot silently un-apply to
  # future files: every ADR and tool config file is asserted.
  local f bad_nl=""
  for f in "$SRC"/adr/*.json "$SRC"/templates/adr/*.json "$SRC"/tools/*.json "$SRC"/tools/*.toml; do
    [ -n "$(tail -c 1 "$f")" ] && bad_nl="$bad_nl $f"
  done
  [ -z "$bad_nl" ] && ok "pins: every ADR and tool config file ends with a newline" || bad "pins: every ADR and tool config file ends with a newline (missing:$bad_nl)"
  # Copy WITH dotfiles (v0.4.8 fix pass, item 4): the old case's
  # `cp -r "$SRC"/*` never copied .github/, so the copied
  # checker exited 1 on missing files regardless of the VERSION
  # change — the case passed even with the VERSION comparison
  # deleted. Now the failure must NAME the VERSION disagreement.
  local C="$WORK/pincopy"; mkdir -p "$C"
  cp -r "$SRC"/. "$C"/ 2>/dev/null; rm -rf "$C/.git" "$C/review" "$C/tools/__pycache__"
  echo "9.9.9" > "$C/VERSION"
  python3 "$C/tools/check_pins.py" >"$OUT" 2>&1
  expect_rc 1 "pins: a drifted VERSION is caught" $?
  expect_grep "pins: the drift failure names the VERSION disagreement" "$OUT" "gate reusable default"
  # self-gate.yml scope (item 4): perturbing one of its inline
  # hashes — verified nowhere before the fix pass — must fail
  # and name self-gate.
  local C2="$WORK/pincopy2"; mkdir -p "$C2"
  cp -r "$SRC"/. "$C2"/ 2>/dev/null; rm -rf "$C2/.git" "$C2/review" "$C2/tools/__pycache__"
  sed -i 's/8c3be12b05d5c177a04c29e3c78ce89ac86f1595681cab149b65b97c4e227198/0000000000000000000000000000000000000000000000000000000000000000/' "$C2/.github/workflows/self-gate.yml"
  python3 "$C2/tools/check_pins.py" >"$OUT" 2>&1
  expect_rc 1 "pins: a drifted self-gate hash is caught" $?
  expect_grep "pins: the self-gate failure names self-gate" "$OUT" "self-gate"
  # Arch rule (v0.4.8 correction pass, confirmation review):
  # any manifest hash is a legitimate pin per download line;
  # the amd64 hash must be among them. Replace ONE of
  # self-gate's two shellcheck amd64 hashes with the manifest's
  # arm64 hash: the unified checker accepts it. (On beb437f
  # this false-failed — the self-gate check there demanded
  # EVERY hash equal amd64, while gate.yml was checked by
  # first match only; the two files now share one rule.)
  local C3="$WORK/pincopy3"; mkdir -p "$C3"
  cp -r "$SRC"/. "$C3"/ 2>/dev/null; rm -rf "$C3/.git" "$C3/review" "$C3/tools/__pycache__"
  python3 - "$C3/.github/workflows/self-gate.yml" <<'PYEOF'
import sys
p = sys.argv[1]
text = open(p).read()
amd = "8c3be12b05d5c177a04c29e3c78ce89ac86f1595681cab149b65b97c4e227198"
arm = "12b331c1d2db6b9eb13cfca64306b1b157a86eb69db83023e261eaa7e7c14588"
assert text.count(amd) == 2, text.count(amd)
open(p, "w").write(text.replace(amd, arm, 1))
PYEOF
  python3 "$C3/tools/check_pins.py" >"$OUT" 2>&1
  expect_rc 0 "pins: an arm64 hash beside the amd64 one is accepted (arch rule)" $?
}

section_fixpass() {
  # Regression cases for the v0.4.8 fix pass (secondary review
  # items 1-19 + nits, disposition 2026-11-19). Each case is built
  # to FAIL on the pre-fix code: the review named the old
  # section_pins drift case — which passed vacuously — as the
  # counterexample of the opposite.
  local T="$WORK/t-fx" R="$WORK/r-fx"
  new_tooling "$T"; new_repo "$R" "$T"
  echo clean > "$R/a.txt"; commit "$R" init
  local base head; base=$(git -C "$R" rev-parse HEAD)
  echo more > "$R/b.txt"; commit "$R" second; head=$(git -C "$R" rev-parse HEAD)

  # Item 1 + nit B: the packet scan refuses on loader errors and
  # on zero patterns from a discovered list; the loaded count
  # excludes compile errors.
  GATE_PATTERNS_FILE="/nonexistent-xyz.txt" \
    python3 "$T/tools/review_packet.py" --repo "$R" --base "$base" --no-copy >"$OUT" 2>&1
  expect_rc 1 "fixpass: packet with a nonexistent pattern list is refused" $?
  printf '# only a comment\n' > "$WORK/comments.txt"
  GATE_PATTERNS_FILE="$WORK/comments.txt" \
    python3 "$T/tools/review_packet.py" --repo "$R" --base "$base" --no-copy >"$OUT" 2>&1
  expect_rc 1 "fixpass: packet with a comments-only pattern list is refused" $?
  printf '[unclosed\nswordfish\n' > "$WORK/badpat.txt"
  GATE_PATTERNS_FILE="$WORK/badpat.txt" \
    python3 "$T/tools/review_packet.py" --repo "$R" --base "$base" --no-copy >"$OUT" 2>&1
  expect_rc 1 "fixpass: packet with an uncompilable pattern is refused" $?
  expect_grep "fixpass: loaded count excludes the broken pattern" "$OUT" "1 pattern(s) loaded"

  # Items 18 + 11 + nit A + 8: python-level units in one harness.
  python3 - "$T" "$R" "$WORK" <<'PYEOF' >"$OUT" 2>&1
import importlib.util, json, os, subprocess, sys
T, R, WORK = sys.argv[1], sys.argv[2], sys.argv[3]
sys.path.insert(0, os.path.join(T, "tools"))
import gate_common

def load(name):
    spec = importlib.util.spec_from_file_location(
        name, os.path.join(T, "tools", name + ".py"))
    m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
    return m

fails = []
def check(name, cond):
    print(("ok   - " if cond else "FAIL - ") + name)
    if not cond: fails.append(name)

# Item 18: build_body charges its dropped-files note against
# the budget. The charge is observable ONLY through a surface
# that consumes budget after the note inside build_body, so
# the construction is: two diff blocks, in assemble's
# full-texts-first branch (the summed whole blocks exceed the
# budget, so build_full runs first; the full list here is
# empty and claims nothing). Block 1 ("Diff", 3 sections of
# 200) truncates: two sections kept, c.txt dropped, the
# dropped-files note printed. Block 2 ("Uncommitted changes",
# one 120-char section carrying UMARKER) is then fitted
# against what remains. The budget leaves exactly 190 chars
# after block 1's kept sections: the uncommitted block (177
# whole) fits in 190, so pre-fix -- where the note rode free
# -- UMARKER is in the packet; post-fix the note (127) is
# deducted first, leaving 63, the block no longer fits and
# its only section is dropped, so UMARKER must be absent.
# (The first version of this case aimed the note at a full
# text in the diff-first branch, where build_body can never
# truncate and no note exists; it passed on both trees.)
rp = load("review_packet")
entries18 = [("M", "a.txt", "a.txt")]
hdr_pkt, _ = rp.assemble(R, "r", "main", "x", "y", "", [],
                         entries18, "", [], "", 10**9)
header_len = len(hdr_pkt) - len("\n## Full file contents\n")
def section(path, size, marker=None):
    line = "diff --git a/%s b/%s\n" % (path, path)
    fill = size - len(line) - 2
    body = "+" + "x" * fill + "\n"
    if marker:
        body = "+" + marker + "x" * (fill - len(marker)) + "\n"
    return line + body
diff = "".join(section(p, 200) for p in ("a.txt", "b.txt", "c.txt"))
unc = section("u.txt", 120, marker="UMARKER")
fence = len("\n## Diff\n\n```diff\n\n```\n")
budget = header_len + fence + 400 + 190
pkt, _ = rp.assemble(R, "r", "main", "x", "y", "", [],
                     entries18, diff, [], unc, budget)
check("fixpass: budget charges the dropped-files note (item 18)",
      "UMARKER" not in pkt)

# Item 11: a SHA-256 repo's empty-tree range is a sentinel, not
# an unresolvable base.
sha_repo = os.path.join(WORK, "sha256-repo")
subprocess.run(["git", "init", "-q", "--object-format=sha256", sha_repo], check=True)
subprocess.run(["git", "-C", sha_repo, "config", "user.email", "t@t"], check=True)
subprocess.run(["git", "-C", sha_repo, "config", "user.name", "t"], check=True)
open(os.path.join(sha_repo, "f.txt"), "w").write("x\n")
subprocess.run(["git", "-C", sha_repo, "add", "-A"], check=True)
subprocess.run(["git", "-C", sha_repo, "commit", "-qm", "root"], check=True)
# A SECOND commit (v0.4.8 correction pass, confirmation review):
# with a single root commit the case passed VACUOUSLY on the
# pre-fix code — a root-commit head takes the legitimate
# unresolvable-base path, which also returns the empty-tree
# form. The production failure needs a NON-root head, where
# the pre-fix sentinel test misses the SHA-256 forms and the
# range fails closed instead.
open(os.path.join(sha_repo, "g.txt"), "w").write("y\n")
subprocess.run(["git", "-C", sha_repo, "add", "-A"], check=True)
subprocess.run(["git", "-C", sha_repo, "commit", "-qm", "second"], check=True)
try:
    # v0.4.9 (item E): the emitted form is the REPO's own
    # empty tree — on this SHA-256 fixture, the SHA-256 form.
    # (Up to v0.4.8 the return was normalized to the SHA-1
    # form and consumers reduced it before use; raw-range
    # consumers — the gitleaks leg — got an unresolvable
    # range. Recognition of both sentinel forms, asserted
    # here, is unchanged.)
    out = gate_common.effective_range(
        sha_repo, gate_common.EMPTY_TREE_SHA256 + "..HEAD")
    ok11 = out.startswith(gate_common.EMPTY_TREE_SHA256 + "..")
except Exception:
    ok11 = False
try:
    out0 = gate_common.effective_range(sha_repo, "0" * 64 + "..HEAD")
    ok11 = ok11 and out0.startswith(
        gate_common.EMPTY_TREE_SHA256 + "..")
except Exception:
    ok11 = False
check("fixpass: sha256 empty-tree + 64-zero ranges are sentinels (item 11)", ok11)

# Nit A: an override whose commits entry is present but not a
# list reads as stale, never as valid tip-only.
cc = load("ci_checks")
gitdir = subprocess.run(["git", "-C", R, "rev-parse", "--absolute-git-dir"],
                        capture_output=True, text=True).stdout.strip()
# The head must be the range's REAL tip (v0.4.8 correction
# pass, confirmation review): the original fixture wrote
# "head": "x", so _override_status exited via the head-mismatch
# branch on BOTH trees and never evaluated the malformed
# commits entry — the case was vacuous. With the real tip,
# pre-fix reads "valid" (silent tip-only downgrade) and the
# fixed code reads "stale".
real_head = subprocess.run(["git", "-C", R, "rev-parse", "HEAD"],
                           capture_output=True, text=True).stdout.strip()
data = {"head": real_head, "patterns": ["swordfish"],
        "commits": "notalist", "expires": 9999999999}
with open(os.path.join(gitdir, "repokit-override.json"), "w") as fh:
    json.dump(data, fh)
state, _why = cc._override_status(R, "HEAD~1..HEAD")
check("fixpass: malformed commits entry reads as stale (nit A)", state == "stale")
os.remove(os.path.join(gitdir, "repokit-override.json"))

# Item 8: identical bytes at a .txt and a .json path produce
# BOTH manifest entries under (blob, extension) dedupe.
cb = load("check_blobs")
repo8 = os.path.join(WORK, "dedupe-repo")
subprocess.run(["git", "init", "-q", "-b", "main", repo8], check=True)
subprocess.run(["git", "-C", repo8, "config", "user.email", "t@t"], check=True)
subprocess.run(["git", "-C", repo8, "config", "user.name", "t"], check=True)
open(os.path.join(repo8, "same.txt"), "w").write('{"k": 1}\n')
open(os.path.join(repo8, "same.json"), "w").write('{"k": 1}\n')
subprocess.run(["git", "-C", repo8, "add", "-A"], check=True)
subprocess.run(["git", "-C", repo8, "commit", "-qm", "root"], check=True)
head8 = subprocess.run(["git", "-C", repo8, "rev-parse", "HEAD"],
                       capture_output=True, text=True).stdout.strip()
paths = sorted(e["path"] for e in cb.range_blobs(repo8, head8))
check("fixpass: (blob, extension) dedupe keeps .txt and .json (item 8)",
      paths == ["same.json", "same.txt"])

# Item 4 (primary review, v0.4.9): commit_blobs reads blob
# ids from the diff itself (diff-tree --raw). A merge's
# entries must be its RESULT tree's blobs, a rename lands
# under its new name, a deletion is absent, and batch sizes
# agree with per-blob sizes.
repo4 = os.path.join(WORK, "raw-repo")
subprocess.run(["git", "init", "-q", "-b", "main", repo4], check=True)
for _a in (["config", "user.email", "t@t"],
           ["config", "user.name", "t"]):
    subprocess.run(["git", "-C", repo4] + _a, check=True)
def w4(name, text):
    open(os.path.join(repo4, name), "w").write(text)
def run4(*args):
    subprocess.run(["git", "-C", repo4] + list(args), check=True)
w4("keep.txt", "v1\n"); w4("gone.txt", "x\n"); w4("old.txt", "r\n")
run4("add", "-A"); run4("commit", "-qm", "root")
run4("checkout", "-qb", "side")
w4("keep.txt", "v2-side\n"); run4("commit", "-qam", "side")
run4("checkout", "-q", "main")
run4("mv", "old.txt", "new.txt"); run4("rm", "-q", "gone.txt")
run4("commit", "-qam", "rename+delete")
run4("merge", "-q", "--no-ff", "side", "-m", "merge side")
mrg = subprocess.run(["git", "-C", repo4, "rev-parse", "HEAD"],
                     capture_output=True, text=True).stdout.strip()
pairs = dict(cb.commit_blobs(repo4, mrg))
side_blob = subprocess.run(
    ["git", "-C", repo4, "rev-parse", "side:keep.txt"],
    capture_output=True, text=True).stdout.strip()
check("fixpass: merge enumeration carries the result-tree blob (item 4)",
      pairs.get("keep.txt") == side_blob and "gone.txt" not in pairs)
prev4 = subprocess.run(["git", "-C", repo4, "rev-parse", "HEAD~1"],
                       capture_output=True, text=True).stdout.strip()
pairs2 = dict(cb.commit_blobs(repo4, prev4))
check("fixpass: rename enumerates the new name, deletion absent (item 4)",
      "new.txt" in pairs2 and "old.txt" not in pairs2
      and "gone.txt" not in pairs2)
sizes4 = cb.blob_sizes(repo4, [b for _p, b in pairs.items()])
check("fixpass: batch sizes agree with per-blob sizes (item 4)",
      all(sizes4[b] == cb.blob_size(repo4, b) for b in sizes4))

# Q2 (correction pass, confirmation review): the repo-kit
# module docstring must document EVERY subcommand main()
# registers. On beb437f it said "nine jobs" and had no entry
# lines for uninstall, checks or env, though all three are
# registered — item 12 recurring in miniature, invisible to
# the item-12 grep (which only greps the OLD wrong phrases).
# ns-42 MIGRATION: the per-command prose no longer lives in
# the docstring at all — the single source is the REGISTRY
# in install/repo-kit, from which the parsers and the
# curated --help are both generated. The Q2 invariant moves
# with it: every registered command appears in the curated
# help, the help names no unregistered command, every entry
# carries a State line, and the count is thirteen.
import importlib.machinery as _mach, importlib.util as _iu
_loader = _mach.SourceFileLoader(
    "rk_q2", os.path.join(T, "install", "repo-kit"))
_spec = _iu.spec_from_loader("rk_q2", _loader)
_rk = _iu.module_from_spec(_spec); _loader.exec_module(_rk)
names = [e["name"] for e in _rk.REGISTRY]
_help = _rk.curated_help()
missing = [n for n in names if n not in _help]
check("fixpass: registry documents every subcommand (Q2, "
      "ns-42 form; registered: %s)" % ",".join(sorted(names)),
      not missing and len(names) == 14
      and all(e["state"] for e in _rk.REGISTRY))
sys.exit(1 if fails else 0)
PYEOF
  expect_rc 0 "fixpass: python units (items 18, 11, 8, nit A, Q2)" $?
  grep -E "^(ok|FAIL)" "$OUT" | while IFS= read -r line; do echo "  $line"; done
  if grep -q "^FAIL" "$OUT"; then bad "fixpass: python units detail (see above)"; fi

  # Item 10: enforced.env grammar parity — the SHELL parser now
  # accepts whitespace around = like the Python one. Extract
  # _env_value from the dispatcher and drive it directly.
  local FAKET="$WORK/faketooling"; mkdir -p "$FAKET/hooks"
  printf 'REPOKIT_CHECK_PROFILE= full\nREPOKIT_FOO =bar\n' > "$FAKET/hooks/enforced.env"
  sed -n '/^_env_value()/,/^}/p' "$T/hooks/pre-push" > "$WORK/env_value.sh"
  local shval pyval
  shval=$(TOOLING_HOME="$FAKET" sh -c '. "$1"; _env_value REPOKIT_CHECK_PROFILE' _ "$WORK/env_value.sh")
  if [ "$shval" = "full" ]; then ok "fixpass: shell _env_value strips leading value space (item 10)"; else bad "fixpass: shell _env_value strips leading value space (item 10) (got '$shval')"; fi
  shval=$(TOOLING_HOME="$FAKET" sh -c '. "$1"; _env_value REPOKIT_FOO' _ "$WORK/env_value.sh")
  if [ "$shval" = "bar" ]; then ok "fixpass: shell _env_value accepts KEY =value (item 10)"; else bad "fixpass: shell _env_value accepts KEY =value (item 10) (got '$shval')"; fi
  pyval=$(python3 -c "
import sys; sys.path.insert(0, '$T/tools')
import gate_common
env = gate_common.parse_enforced_env(open('$FAKET/hooks/enforced.env').read())
print(env.get('REPOKIT_CHECK_PROFILE', '') + '/' + env.get('REPOKIT_FOO', ''))")
  if [ "$pyval" = "full/bar" ]; then ok "fixpass: python parser reads the same values (item 10)"; else bad "fixpass: python parser reads the same values (item 10) (got '$pyval')"; fi

  # Q1 (correction pass, confirmation review): quote parity.
  # The reviewer could not confirm from the packet whether the
  # shell _env_value strips one pair of matching surrounding
  # quotes as parse_enforced_env does. It does (the case
  # statement in _env_value) — this case PINS that behaviour
  # against both parsers; it passes on beb437f too, by design:
  # it exists so the shared-grammar claim is tested, not just
  # asserted.
  printf 'REPOKIT_CHECK_PROFILE="security"\n' > "$FAKET/hooks/enforced.env"
  shval=$(TOOLING_HOME="$FAKET" sh -c '. "$1"; _env_value REPOKIT_CHECK_PROFILE' _ "$WORK/env_value.sh")
  if [ "$shval" = "security" ]; then ok "fixpass: shell _env_value strips matching quotes (Q1)"; else bad "fixpass: shell _env_value strips matching quotes (Q1) (got '$shval')"; fi
  pyval=$(python3 -c "
import sys; sys.path.insert(0, '$T/tools')
import gate_common
env = gate_common.parse_enforced_env(open('$FAKET/hooks/enforced.env').read())
print(env.get('REPOKIT_CHECK_PROFILE', ''))")
  if [ "$pyval" = "security" ]; then ok "fixpass: python parser strips matching quotes (Q1)"; else bad "fixpass: python parser strips matching quotes (Q1) (got '$pyval')"; fi

  # No deadline personal mode: partial line waits, then
  # newline completes the answer.
  python3 - "$T" <<'PYEOF' >"$OUT" 2>&1
import os, pty, select, subprocess, sys, termios, time
child = ("import sys; sys.path.insert(0, %r)\n"
         "import coverage_gap\n"
         "print('RESULT', coverage_gap.coverage_gap_ok('s', 'r'), flush=True)\n"
         % (os.path.join(sys.argv[1], "tools"),))
master, slave = pty.openpty()
# RAW mode on the slave: in canonical mode the line discipline
# never delivers a newline-less 'y' at all, so both the broken
# and fixed code answer no and the case cannot discriminate —
# the exposure needs a non-canonical terminal (the review's own
# recalibration of item 6).
_attrs = termios.tcgetattr(slave)
_attrs[3] = _attrs[3] & ~termios.ICANON & ~termios.ECHO
termios.tcsetattr(slave, termios.TCSANOW, _attrs)
def preexec():
    os.setsid()
    import fcntl
    fcntl.ioctl(slave, termios.TIOCSCTTY, 0)
env = dict(os.environ); env.pop("GITHUB_ACTIONS", None)
p = subprocess.Popen([sys.executable, "-c", child], stdin=slave,
                     stdout=slave, stderr=slave, preexec_fn=preexec,
                     env=env)
os.close(slave)
os.write(master, b"y")
# Bounded readiness check: no RESULT may arrive before
# the newline — a regression accepting the partial 'y'
# at once would otherwise still print RESULT True below
# and pass. Prompt output before the newline is fine.
early = b""; deadline = time.time() + 0.5
while time.time() < deadline:
    ready, _, _ = select.select(
        [master], [], [], deadline - time.time())
    if not ready: break
    try:
        chunk = os.read(master, 4096)
    except OSError:
        break
    if not chunk: break
    early += chunk
    if b"RESULT" in early: break
pending = b"RESULT" not in early
os.write(master, b"\n")
out = early; deadline = time.time() + 15
while time.time() < deadline:
    try:
        chunk = os.read(master, 4096)
    except OSError:
        break
    if not chunk: break
    out += chunk
    if b"RESULT" in out: break
p.kill()
print("PARTIAL_YES" if pending and b"RESULT True" in out
      else "PARTIAL_NO")
PYEOF
  expect_grep "fixpass: partial line waits for newline, no deadline" "$OUT" "PARTIAL_YES"

  # Item 7: truncated-body accounting — the refusal tallies as
  # truncated and does NOT burn a scan slot.
  local T7="$WORK/t-svc7" PORT7=18744
  new_tooling "$T7"
  REPOKIT_PATTERN_FILES="$T7/patterns-relaxed.txt" \
  REPOKIT_PATTERN_TOKEN=tok123 \
  REPOKIT_PATTERN_ALLOWANCE_FILE="$WORK/allow7.json" \
  REPOKIT_PATTERN_COUNTS_FILE="$WORK/counts7.json" \
  REPOKIT_PATTERN_HOST=127.0.0.1 REPOKIT_PATTERN_PORT=$PORT7 \
  python3 "$T7/tools/pattern_service.py" >"$WORK/service7.log" 2>&1 &
  SVC_PID=$!
  local n7=0; while [ $n7 -lt 50 ]; do curl -s "http://127.0.0.1:$PORT7/" >/dev/null 2>&1 && break; n7=$((n7+1)); sleep 0.2; done
  python3 - "$PORT7" <<'PYEOF'
import http.client, json, sys
port = int(sys.argv[1])
body = json.dumps({"chunks": ["clean text"]}).encode()
conn = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
conn.putrequest("POST", "/scan")
conn.putheader("X-Repokit-Token", "tok123")
conn.putheader("Content-Type", "application/json")
conn.putheader("Content-Length", str(len(body) + 500))
conn.endheaders(); conn.send(body)
conn.close()  # close at once: the server sees EOF mid-body —
              # that is what makes the body truncated (holding
              # the socket open would leave it waiting to read)
PYEOF
  sleep 0.5; stop_service
  python3 - "$WORK/counts7.json" <<'PYEOF' >"$OUT" 2>&1
import json, sys
try:
    c = json.load(open(sys.argv[1]))
    print("TRUNC_OK" if c.get("truncated", 0) >= 1 and c.get("scans", 0) == 0 else "TRUNC_BAD %s" % c)
except Exception as e:
    print("TRUNC_BAD %s" % e)
PYEOF
  expect_grep "fixpass: truncated body tallies and burns no scan (item 7)" "$OUT" "TRUNC_OK"

  # Items 2 + 9 + 19: shell-tier behaviour via pushes.
  local T2="$WORK/t-fx2" R2="$WORK/r-fx2"
  new_tooling "$T2"; new_repo "$R2" "$T2"
  echo clean > "$R2/a.txt"; commit "$R2" init; push "$R2" >/dev/null 2>&1
  if [ "$HAVE_SHELLCHECK" = 1 ]; then
    printf '#!/bin/zsh\nfoo( bar\n' > "$R2/bad.zsh"; commit "$R2" bad-zsh
    push "$R2"; expect_rc 0 "fixpass: a .zsh file is not collected for shellcheck (item 2)" $?
    git -C "$R2" reset -q --hard HEAD~1
    # The case above PUSHED, so rewind the remote too — a local
    # reset alone makes the next push non-fast-forward (the
    # section_patterns re-sync pattern).
    setsid git -C "$R2" push --force origin main >/dev/null 2>&1
    printf '#!/bin/zsh\nfoo( bar\n' > "$R2/zshtool"; commit "$R2" bad-zsh-shebang
    push "$R2"; expect_rc 0 "fixpass: a zsh-shebang file is not collected (item 2)" $?
    git -C "$R2" reset -q --hard HEAD~1
    setsid git -C "$R2" push --force origin main >/dev/null 2>&1
    # Item 19: a .sh blob over the 32 MiB extraction limit fails
    # the shellcheck tier with a reason, never a silent skip.
    python3 -c "
open('$R2/big.sh', 'wb').write(b'#!/bin/sh\necho x\n' + b'# pad\n' * (6 * 1024 * 1024))"
    commit "$R2" big-shell
    push "$R2"; expect_rc 1 "fixpass: over-limit .sh blob fails the tier (item 19)" $?
    expect_grep "fixpass: over-limit failure names the reason" "$OUT" "shellcheck"
    # The push case alone cannot discriminate item 19 (hygiene
    # fails the same blob on size grounds either way) — drive
    # the shellcheck driver directly: pre-fix it silently
    # counts zero shell files and exits 0.
    python3 "$SRC/tools/shellcheck_check.py" --repo "$R2" --range "HEAD~1..HEAD" >"$OUT" 2>&1
    if [ $? -eq 2 ]; then ok "fixpass: shellcheck driver exit is 2 with the reason (item 19)"; else bad "fixpass: shellcheck driver exit is 2 with the reason (item 19)"; fi
    expect_grep "fixpass: driver failure names the size limit (item 19)" "$OUT" "MiB"
    git -C "$R2" reset -q --hard HEAD~1
    # Item 5 (primary review): the severity threshold is
    # -S warning — a style-only finding passes, a warning
    # fails. Driver level: no push needed.
    printf '#!/bin/sh\nx=`date`\necho "$x"\n' > "$R2/style.sh"; commit "$R2" style-only
    python3 "$SRC/tools/shellcheck_check.py" --repo "$R2" --range "HEAD~1..HEAD" >"$OUT" 2>&1
    expect_rc 0 "fixpass: style-only shell finding passes at -S warning (item 5)" $?
    git -C "$R2" reset -q --hard HEAD~1
    printf '#!/bin/sh\ncd $1\nmake\n' > "$R2/warn.sh"; commit "$R2" warning-level
    python3 "$SRC/tools/shellcheck_check.py" --repo "$R2" --range "HEAD~1..HEAD" >"$OUT" 2>&1
    expect_rc 1 "fixpass: warning-level shell finding fails at -S warning (item 5)" $?
    expect_grep "fixpass: the warning finding is reported (item 5)" "$OUT" "SC2164"
    git -C "$R2" reset -q --hard HEAD~1
  else
    skip "fixpass: shell-tier cases (no shellcheck)"
  fi
  if command -v end-of-file-fixer >/dev/null 2>&1; then
    # Item 9: a binary blob whose last byte is not a newline
    # earns NO missing-final-newline warning in primary mode.
    python3 -c "
open('$R2/img.png', 'wb').write(b'\x89PNG\r\n\x1a\n' + bytes(range(256)) * 4 + b'\x00\x01')"
    commit "$R2" add-png
    push "$R2"; expect_rc 0 "fixpass: binary blob pushes clean (item 9)" $?
    expect_no_grep "fixpass: no final-newline warning for a binary blob (item 9)" "$OUT" "missing final newline"
    git -C "$R2" reset -q --hard HEAD~1
    # Item 9 at DRIVER level (correction pass, confirmation
    # review): the push case above is confounded on the
    # pre-fix tree — on 6cc1ef3 its failure mixes the
    # 543b8fc check-added-large-files crash with the warning.
    # This case drives file_hygiene.py directly over the
    # binary's range. Measured on 6cc1ef3 (correction-pass
    # fail-before run): the case fails on BOTH assertions —
    # the rc assertion via the crash's hard failure, and the
    # no-warning assertion via the warning itself (the fixer
    # runs and warns, the guard being absent) — so the
    # warning assertion isolates item 9 even there, and on
    # any tree without the crash both assertions isolate it.
    local R9="$WORK/r-fx9"
    new_repo "$R9" "$T2"
    echo clean > "$R9/a.txt"; commit "$R9" init
    python3 -c "
open('$R9/img.png', 'wb').write(b'\x89PNG\r\n\x1a\n' + bytes(range(256)) * 4 + b'\x00\x01')"
    commit "$R9" add-png
    python3 "$SRC/tools/file_hygiene.py" --repo "$R9" --range "HEAD~1..HEAD" --mode primary >"$OUT" 2>&1
    expect_rc 0 "fixpass: hygiene driver is clean on a binary blob (item 9)" $?
    expect_no_grep "fixpass: hygiene driver gives no final-newline warning for a binary (item 9)" "$OUT" "missing final newline"
  else
    skip "fixpass: binary fixer case (no pre-commit-hooks on PATH)"
  fi

  # Item 7 wording (correction pass, the 543b8fc edge): a blob
  # over the 32 MiB extraction limit, with a configured limit
  # ABOVE it, must name the extraction limit as the binding
  # constraint — not the "large files are forever" wording,
  # which describes a blob over the CONFIGURED limit. (No
  # pre-commit-hooks needed: the over-limit entry is never
  # extracted, so no tool runs.)
  local R7="$WORK/r-fx7"
  new_repo "$R7" "$T2"
  echo clean > "$R7/a.txt"; commit "$R7" init
  python3 -c "
open('$R7/big.bin', 'wb').write(b'x' * (33 * 1024 * 1024))"
  commit "$R7" add-big
  python3 "$SRC/tools/file_hygiene.py" --repo "$R7" --range "HEAD~1..HEAD" --mode primary --limit-kib 40000 >"$OUT" 2>&1
  expect_rc 1 "fixpass: over-extraction-limit blob still fails (item 7 wording)" $?
  expect_grep "fixpass: the failure names the extraction limit (item 7 wording)" "$OUT" "extraction limit"
  expect_no_grep "fixpass: the failure does not use the forever wording (item 7 wording)" "$OUT" "large files in public history are forever"
  # Same message, blob over BOTH limits (50 MiB, configured
  # 40000 KiB): the parenthetical must not call the extraction
  # limit "the binding constraint" — both bind; extraction is
  # why the content could not be scanned (confirmation-review
  # nit on the correction pass, explicitly non-blocking).
  python3 -c "
open('$R7/big2.bin', 'wb').write(b'x' * (50 * 1024 * 1024))"
  commit "$R7" add-bigger
  python3 "$SRC/tools/file_hygiene.py" --repo "$R7" --range "HEAD~1..HEAD" --mode primary --limit-kib 40000 >"$OUT" 2>&1
  expect_rc 1 "fixpass: over-both-limits blob still fails (item 7 wording)" $?
  expect_grep "fixpass: over-both message names why it could not be scanned" "$OUT" "extraction limit is the one that"
  expect_no_grep "fixpass: over-both message does not claim a single binding constraint" "$OUT" "the binding"

  # Item 15: a FAILED boundary rev-list falls back to a
  # whole-history scan with a notice — drive the installed hook
  # directly with a bogus tip sha (rev-list cannot succeed).
  local bogus=deadbeefdeadbeefdeadbeefdeadbeefdeadbeef zeros=0000000000000000000000000000000000000000
  ( cd "$R" && printf 'refs/heads/x %s refs/heads/y %s\n' "$bogus" "$zeros" | ./.git/hooks/pre-push origin "$R-remote.git" ) >"$OUT" 2>&1
  expect_rc 1 "fixpass: failed boundary computation does not pass silently (item 15)" $?
  expect_grep "fixpass: boundary failure prints its notice (item 15)" "$OUT" "boundary computation"

  # D1 (v0.4.9, replaces the fix pass's item-5 helper
  # cases): the pattern tier never runs in CI. With no list
  # available, a CI run stands the tier down by design (the
  # exit code reflects the warnings tier only) — even over
  # a range a local list would have blocked — and the
  # retired REPOKIT_PATTERN_GAP_OK buys nothing anywhere:
  # a local run under the old opt-out still fails closed
  # on the coverage gap.
  ( GITHUB_ACTIONS=true python3 "$T/tools/ci_checks.py" --repo "$R" --range "$base..$head" ) >"$OUT" 2>&1
  expect_rc 0 "fixpass: CI run with no list passes (pattern tier local-only, D1)" $?
  expect_grep "fixpass: CI absence states the design (D1)" "$OUT" "local-only by design"
  echo swordfish > "$R/cihit.txt"; git -C "$R" add -A; git -C "$R" commit -qm "feat: ci hit fixture"
  ( GITHUB_ACTIONS=true python3 "$T/tools/ci_checks.py" --repo "$R" --range "$base..HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "fixpass: CI run does not flag a would-be pattern hit (D1)" $?
  expect_no_grep "fixpass: no pattern failure is reported in CI (D1)" "$OUT" "matches blocked personal pattern"
  git -C "$R" reset -q --hard "$head"
  # The GITHUB_ACTIONS scrub matters: the suite itself
  # runs inside GitHub Actions, whose runner exports
  # GITHUB_ACTIONS=true into every step — unscrubbed, this
  # "local" run took the CI stand-down branch and passed
  # (the v0.4.9 PR's tests job caught it; a local run
  # without the ambient variable could not).
  ( env -u GITHUB_ACTIONS REPOKIT_PATTERN_GAP_OK=1 python3 "$T/tools/ci_checks.py" --repo "$R" --range "$base..$head" </dev/null ) >"$OUT" 2>&1
  expect_rc 1 "fixpass: retired GAP_OK no longer opts out locally (D1)" $?
  expect_no_grep "fixpass: local GAP_OK run is not the CI branch (D1)" "$OUT" "local-only by design"
  # v0.4.9 secondary minor: the CI stand-down is only for a
  # list that was never requested. A list REQUESTED via
  # GATE_PATTERNS_FILE but not loadable (missing path) is a
  # configuration error — no stand-down line, and with no
  # terminal it fails closed on the coverage gap. A list
  # that IS hand-wired into CI still runs the tier there.
  ( GITHUB_ACTIONS=true GATE_PATTERNS_FILE="$WORK/no-such-list.txt" python3 "$T/tools/ci_checks.py" --repo "$R" --range "$base..$head" </dev/null ) >"$OUT" 2>&1
  expect_rc 1 "fixpass: CI run with a requested-but-missing list fails (v0.4.9 secondary)" $?
  expect_grep "fixpass: requested-missing is a coverage gap, not an absence (v0.4.9 secondary)" "$OUT" "no pattern list is available"
  expect_no_grep "fixpass: requested-missing does not claim the designed absence (v0.4.9 secondary)" "$OUT" "local-only by design"
  echo swordfish > "$R/cihit.txt"; git -C "$R" add -A; git -C "$R" commit -qm "feat: ci hit fixture"
  printf 'swordfish\n' > "$WORK/ci-pats.txt"
  ( GITHUB_ACTIONS=true GATE_PATTERNS_FILE="$WORK/ci-pats.txt" python3 "$T/tools/ci_checks.py" --repo "$R" --range "$base..HEAD" ) >"$OUT" 2>&1
  expect_rc 1 "fixpass: hand-wired list runs the tier in CI (v0.4.9 secondary)" $?
  expect_grep "fixpass: hand-wired CI run reports the block (v0.4.9 secondary)" "$OUT" "adds content matching blocked personal pattern"
  git -C "$R" reset -q --hard "$head"

  # Item E (state-review list; confirmed by a live builder
  # test, fixed in v0.4.9): on a SHA-256 repo's first push,
  # effective_range emitted the SHA-1 empty-tree id, which
  # does not resolve there — the range was garbage for
  # every consumer, and the gitleaks leg (which scans the
  # dispatcher's range verbatim) scanned nothing. The
  # emitted sentinel is now the repo's own format, in
  # gate_common and in the dispatcher's derivation alike,
  # and the root commit is actually scanned.
  local R256="$WORK/r256"; git init -q --object-format=sha256 "$R256"
  git -C "$R256" config user.email test@example.com; git -C "$R256" config user.name Test
  echo swordfish > "$R256/s.txt"; git -C "$R256" add -A; git -C "$R256" commit -qm "feat: root"
  printf 'swordfish\n' > "$WORK/pats256.txt"
  python3 - "$T" "$R256" <<'PYEOF' >"$WORK/e-unit.out" 2>&1
import sys
sys.path.insert(0, sys.argv[1] + "/tools")
import gate_common
r = gate_common.effective_range(sys.argv[2], "HEAD~1..HEAD")
assert r.startswith(gate_common.EMPTY_TREE_SHA256 + ".."), r
assert gate_common.range_commits(sys.argv[2], "HEAD~1..HEAD"), \
    "range_commits named no commits"
print("item E unit ok")
PYEOF
  expect_rc 0 "fixpass: effective_range emits the sha256 empty tree (item E)" $?
  expect_grep "fixpass: sha256 unit assertions ran (item E)" "$WORK/e-unit.out" "item E unit ok"
  # The fix-tail review's grep found a third emission
  # site: the packet tool's own base fallback (a first
  # packet on a single-commit repo) also used the SHA-1
  # form. R256 has exactly one commit, so HEAD~1 fails
  # and the fallback fires.
  python3 - "$T" "$R256" <<'PYEOF' >"$WORK/e-packet.out" 2>&1
import sys, types
sys.path.insert(0, sys.argv[1] + "/tools")
import gate_common, review_packet
b = review_packet.resolve_base(
    types.SimpleNamespace(base=None), sys.argv[2], [], "HEAD")
assert b == gate_common.EMPTY_TREE_SHA256, b
print("item E packet-base ok")
PYEOF
  expect_rc 0 "fixpass: packet base fallback is repo-format (item E, third site)" $?
  expect_grep "fixpass: packet-base assertion ran (item E)" "$WORK/e-packet.out" "item E packet-base ok"
  ( GATE_PATTERNS_FILE="$WORK/pats256.txt" python3 "$T/tools/ci_checks.py" --repo "$R256" --range "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc 1 "fixpass: sha256 root commit is scanned, not skipped (item E)" $?
  expect_grep "fixpass: sha256 scan reports the block (item E)" "$OUT" "adds content matching blocked personal pattern"

  # CODEOWNERS warning (v0.4.9, owner-ruled): advisory —
  # fires on an edit and on a deletion, never fails the
  # run, and stays silent when the file is untouched.
  mkdir -p "$R/.github"; printf '* @ultimaventures\n' > "$R/.github/CODEOWNERS"
  printf 'swordfish\n' > "$WORK/pats-co.txt"
  git -C "$R" add -A; commit "$R" "feat: add codeowners"
  ( GATE_PATTERNS_FILE="$WORK/pats-co.txt" python3 "$T/tools/ci_checks.py" --repo "$R" --range "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "fixpass: CODEOWNERS edit does not fail the run (warning)" $?
  expect_grep "fixpass: CODEOWNERS edit warns (warning)" "$OUT" "WARNING — this change edits .github/CODEOWNERS"
  git -C "$R" rm -q .github/CODEOWNERS; commit "$R" "feat: drop codeowners"
  ( GATE_PATTERNS_FILE="$WORK/pats-co.txt" python3 "$T/tools/ci_checks.py" --repo "$R" --range "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_grep "fixpass: CODEOWNERS deletion warns (warning)" "$OUT" "WARNING — this change edits .github/CODEOWNERS"
  echo more > "$R/more.txt"; git -C "$R" add -A; commit "$R" "feat: more"
  ( GATE_PATTERNS_FILE="$WORK/pats-co.txt" python3 "$T/tools/ci_checks.py" --repo "$R" --range "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_no_grep "fixpass: no CODEOWNERS warning when untouched (warning)" "$OUT" "this change edits"

  # Item 6 (primary review): GitHub's synthetic merge subject
  # is exempt from the format warning; a human merge subject
  # is not.
  printf 'zzz-no-match-zzz\n' > "$WORK/fx-pats.txt"
  git -C "$R" commit -q --allow-empty -m "Merge 0123456789abcdef0123456789abcdef01234567 into 89abcdef0123456789abcdef0123456789abcdef01"
  ( GATE_PATTERNS_FILE="$WORK/fx-pats.txt" python3 "$T/tools/ci_checks.py" --repo "$R" --range "$head..HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "fixpass: synthetic-merge range passes (item 6)" $?
  expect_no_grep "fixpass: no format warning for the synthetic merge subject (item 6)" "$OUT" "Commit format"
  git -C "$R" reset -q --hard "$head"
  git -C "$R" commit -q --allow-empty -m "Merge branch 'x'"
  ( GATE_PATTERNS_FILE="$WORK/fx-pats.txt" python3 "$T/tools/ci_checks.py" --repo "$R" --range "$head..HEAD" ) >"$OUT" 2>&1
  expect_grep "fixpass: a human merge subject still warns (item 6)" "$OUT" "Commit format"
  git -C "$R" reset -q --hard "$head"

  # Items 3 + 16: init surface — CODEOWNERS locations, fresh
  # init, linked worktree hooks, dangling-marker .gitignore.
  local T3="$WORK/t-fx3" RI="$WORK/r-init"
  new_tooling "$T3"
  git init -q -b main "$RI"; git -C "$RI" config user.email t@t; git -C "$RI" config user.name t
  mkdir -p "$RI/.github"; printf '* @someone\n' > "$RI/.github/CODEOWNERS"
  RK init "$RI" --tooling "$T3" >"$OUT" 2>&1
  if [ -e "$RI/CODEOWNERS" ]; then bad "fixpass: init does not seed over .github/CODEOWNERS (item 3)"; else ok "fixpass: init does not seed over .github/CODEOWNERS (item 3)"; fi
  local RI2="$WORK/r-init2"
  git init -q -b main "$RI2"; git -C "$RI2" config user.email t@t; git -C "$RI2" config user.name t
  RK init "$RI2" --tooling "$T3" >"$OUT" 2>&1
  if [ -f "$RI2/CODEOWNERS" ]; then ok "fixpass: fresh init seeds CODEOWNERS (item 16)"; else bad "fixpass: fresh init seeds CODEOWNERS (item 16)"; fi
  if [ -f "$RI2/PLAN.md" ] && [ -x "$RI2/.git/hooks/pre-push" ]; then ok "fixpass: fresh init installs content + hook (item 16)"; else bad "fixpass: fresh init installs content + hook (item 16)"; fi
  # Dangling begin marker: the user's own lines survive init.
  local RI3="$WORK/r-init3"
  git init -q -b main "$RI3"; git -C "$RI3" config user.email t@t; git -C "$RI3" config user.name t
  printf '# >>> repo-tooling\nmy-own-line.txt\n' > "$RI3/.gitignore"
  RK init "$RI3" --tooling "$T3" >"$OUT" 2>&1
  expect_grep "fixpass: dangling-marker init keeps the user's lines (item 16)" "$RI3/.gitignore" "my-own-line.txt"
  expect_grep "fixpass: dangling-marker init completes the block (item 16)" "$RI3/.gitignore" "# <<< repo-tooling"
  # Byte-stability (ns-42, b0a10b2): a .gitignore containing
  # ONLY the tooling block — exactly what a first init creates
  # — must survive a second init byte-for-byte. Pre-fix, the
  # refresh path prepended a blank separator before the block,
  # so init rewrote its own file on every re-run. (This is the
  # discriminating case the v0.5.1 review asked for.)
  local RI5="$WORK/r-init5"
  git init -q -b main "$RI5"; git -C "$RI5" config user.email t@t; git -C "$RI5" config user.name t
  RK init "$RI5" --tooling "$T3" >"$OUT" 2>&1
  local gi_first gi_second
  gi_first=$(md5sum "$RI5/.gitignore" | cut -d' ' -f1)
  RK init "$RI5" --tooling "$T3" >"$OUT" 2>&1
  gi_second=$(md5sum "$RI5/.gitignore" | cut -d' ' -f1)
  if [ "$gi_first" = "$gi_second" ]; then ok "fixpass: init re-run leaves a block-only .gitignore byte-identical (ns-42)"; else bad "fixpass: init re-run leaves a block-only .gitignore byte-identical (ns-42)"; fi
  expect_grep "fixpass: the second init reports the block unchanged (ns-42)" "$OUT" ".gitignore tooling block unchanged"
  # Hooks in a LINKED worktree land in the common dir.
  local RI4="$WORK/r-init4" WT="$WORK/wt-init4"
  git init -q -b main "$RI4"; git -C "$RI4" config user.email t@t; git -C "$RI4" config user.name t
  echo x > "$RI4/a.txt"; git -C "$RI4" add -A; git -C "$RI4" commit -qm init
  git -C "$RI4" worktree add -q "$WT" >/dev/null 2>&1
  RK hooks "$WT" --tooling "$T3" >"$OUT" 2>&1
  local common; common=$(git -C "$WT" rev-parse --git-common-dir)
  if [ -f "$common/hooks/pre-push" ]; then ok "fixpass: worktree hooks land in the common dir (item 16)"; else bad "fixpass: worktree hooks land in the common dir (item 16)"; fi
  # Item K (v0.5 preface): uninstall run from a LINKED
  # worktree removes what install placed in the COMMON
  # dir — _git_dir resolved --git-dir (the worktree's
  # private dir) while install_hooks used --git-common-dir,
  # so common-dir state silently survived uninstall. The
  # override-state assertions are the environment-proof
  # discriminators (the file lives outside hooks/, so no
  # sandbox hook-dir renaming can hide it); the hook
  # assertions are the real check wherever hooks dirs
  # stay put (CI).
  local RI5="$WORK/r-init5" WT5="$WORK/wt-init5"
  git init -q -b main "$RI5"; git -C "$RI5" config user.email t@t; git -C "$RI5" config user.name t
  echo x > "$RI5/a.txt"; git -C "$RI5" add -A; git -C "$RI5" commit -qm init
  git -C "$RI5" worktree add -q "$WT5" >/dev/null 2>&1
  RK init "$RI5" --tooling "$T3" >"$OUT" 2>&1
  if [ -f "$RI5/.git/hooks/pre-push" ]; then ok "preface: init installed the hook the worktree uninstall must remove (item K)"; else bad "preface: init installed the hook the worktree uninstall must remove (item K)"; fi
  # An override granted from the MAIN worktree lives in
  # the common dir (planted here; content is irrelevant
  # to uninstall, which only removes the file).
  printf '{}' > "$RI5/.git/repokit-override.json"
  RK uninstall "$WT5" --tooling "$T3" >"$OUT" 2>&1
  expect_rc 0 "preface: uninstall from a linked worktree runs (item K)" $?
  expect_grep "preface: uninstall from a worktree reports the override removal (item K)" "$OUT" "removed the stored owner-override state"
  if [ -e "$RI5/.git/repokit-override.json" ]; then bad "preface: uninstall from a linked worktree removes the common-dir override state (item K)"; else ok "preface: uninstall from a linked worktree removes the common-dir override state (item K)"; fi
  if [ -e "$RI5/.git/hooks/pre-push" ]; then bad "preface: uninstall from a linked worktree removes the common-dir hook (item K)"; else ok "preface: uninstall from a linked worktree removes the common-dir hook (item K)"; fi
  # Item O (v0.5 preface): init's closing report must tell
  # the truth about the hook — up to v0.4.9 it printed
  # "done" even when hook installation was skipped or
  # refused. Item P superseded the skipped half (a plain
  # directory gets a git repo now — the cases just below);
  # the refused half (a foreign pre-push hook) runs
  # wherever the planted hook survives until init reads
  # it: this sandbox's git shim renames hooks dirs on git
  # calls, hiding the plant before init can refuse it, so
  # a probe git call decides — skip there, run in CI.
  # Item P (v0.5, owner-ruled 2026-12-07): init is the
  # "start a project" command — run in a directory that is
  # not inside any git repo, it creates the repo
  # (announced, with the add-a-remote one-liner) instead
  # of skipping the hook. --remote adds origin when the
  # repo has none and never overwrites one. Plain
  # file/exit-code assertions — they run everywhere.
  local NR="$WORK/not-a-repo"
  mkdir -p "$NR"
  RK init "$NR" --tooling "$T3" >"$OUT" 2>&1
  expect_rc 0 "preface: init on a plain directory succeeds (item P)" $?
  expect_grep "preface: init announces the git repo it created (item P)" "$OUT" "created a git repository here"
  if [ -d "$NR/.git" ]; then ok "preface: init on a plain directory leaves a git repo (item P)"; else bad "preface: init on a plain directory leaves a git repo (item P)"; fi
  expect_grep "preface: a no-remote init prints the add-remote step (item P)" "$OUT" "git remote add origin"
  expect_grep "preface: init on a plain directory claims done (item P)" "$OUT" "done. Next:"
  # Re-running is safe and does not re-create the repo.
  RK init "$NR" --tooling "$T3" >"$OUT" 2>&1
  expect_rc 0 "preface: re-running init succeeds (item P)" $?
  expect_no_grep "preface: re-running init does not re-create the repo (item P)" "$OUT" "created a git repository here"
  # --remote: added when origin is absent (early enough
  # that CODEOWNERS owner inference sees it), and a
  # different --remote on re-run never overwrites it.
  local NR2="$WORK/not-a-repo2"
  mkdir -p "$NR2"
  RK init "$NR2" --tooling "$T3" --remote https://github.com/someowner/somerepo.git >"$OUT" 2>&1
  expect_rc 0 "preface: init --remote succeeds (item P)" $?
  if [ "$(git -C "$NR2" remote get-url origin 2>/dev/null)" = "https://github.com/someowner/somerepo.git" ]; then ok "preface: init --remote adds origin (item P)"; else bad "preface: init --remote adds origin (item P)"; fi
  expect_grep "preface: init --remote feeds CODEOWNERS owner inference (item P)" "$NR2/CODEOWNERS" "@someowner"
  RK init "$NR2" --tooling "$T3" --remote https://github.com/other/other.git >"$OUT" 2>&1
  expect_rc 0 "preface: init --remote re-run succeeds (item P)" $?
  if [ "$(git -C "$NR2" remote get-url origin 2>/dev/null)" = "https://github.com/someowner/somerepo.git" ]; then ok "preface: init --remote never overwrites an existing origin (item P)"; else bad "preface: init --remote never overwrites an existing origin (item P)"; fi
  expect_grep "preface: init --remote reports the existing origin (item P)" "$OUT" "already points at"
  # A pre-made repo with no remote gets the add-remote
  # line in the CLOSING next-steps (the git-init
  # announcement cannot fire there, so the grep can only
  # be matching the closing).
  local RI7="$WORK/r-init7"
  git init -q -b main "$RI7"; git -C "$RI7" config user.email t@t; git -C "$RI7" config user.name t
  RK init "$RI7" --tooling "$T3" >"$OUT" 2>&1
  expect_rc 0 "preface: init in a remote-less repo succeeds (item P)" $?
  expect_grep "preface: closing next-steps include the add-remote step (item P)" "$OUT" "git remote add origin"
  local RI6="$WORK/r-init6"
  git init -q -b main "$RI6"; git -C "$RI6" config user.email t@t; git -C "$RI6" config user.name t
  printf '#!/bin/sh\necho foreign\n' > "$RI6/.git/hooks/pre-push"; chmod +x "$RI6/.git/hooks/pre-push"
  git -C "$RI6" rev-parse --git-common-dir >/dev/null 2>&1
  if grep -q "foreign" "$RI6/.git/hooks/pre-push" 2>/dev/null; then
    RK init "$RI6" --tooling "$T3" >"$OUT" 2>&1; local qrc=$?
    expect_grep "preface: init with a foreign hook reports the refusal (item O)" "$OUT" "REFUSED"
    expect_grep "preface: init with a foreign hook closes truthfully (item O)" "$OUT" "NOT done: the pre-push gate hook was NOT installed"
    expect_no_grep "preface: init with a foreign hook does not claim done (item O)" "$OUT" "done. Next:"
    expect_grep "preface: init leaves the foreign hook in place (item O)" "$RI6/.git/hooks/pre-push" "foreign"
    # Item Q (v0.5, owner-ruled 2026-12-07): the refusal is
    # also an EXIT — non-zero, with the remedy spelled out
    # (what the foreign hook is, that it will not be
    # overwritten, move it aside and re-run).
    expect_rc 1 "preface: init with a foreign hook exits non-zero (item Q)" $qrc
    expect_grep "preface: refusal closing says the hook will not be overwritten (item Q)" "$OUT" "will not overwrite it"
    expect_grep "preface: refusal closing gives the move-aside remedy (item Q)" "$OUT" "move the existing hook aside"
    expect_grep "preface: refusal closing says re-running is safe (item Q)" "$OUT" "re-running is safe"
  else
    skip "preface: foreign-hook refusal cases (items O/Q) — the sandbox hid the planted hook"
  fi
  # Item Q, skipped half: with item P, "skipped" is
  # reachable only when `git init` itself cannot make a
  # repo. A bogus .git FILE does exactly that (rev-parse
  # and git init both refuse it) while leaving the
  # directory writable for the seeding — so this runs
  # everywhere, no probe needed.
  local BG="$WORK/bogus-git"
  mkdir -p "$BG"; printf 'not a gitfile\n' > "$BG/.git"
  RK init "$BG" --tooling "$T3" >"$OUT" 2>&1
  expect_rc 1 "preface: init exits non-zero when git init cannot make a repo (item Q)" $?
  expect_grep "preface: init reports the skipped hook when git init fails (item Q)" "$OUT" "NOT done: the pre-push gate hook was skipped"
  expect_no_grep "preface: init does not claim done when git init fails (item Q)" "$OUT" "done. Next:"
  # Item R (v0.5, owner-ruled 2026-12-07): uninstall
  # sweeps the override allowance from EVERY worktree's
  # git dir. A grant made from a linked worktree lives in
  # its private dir (.git/worktrees/<name>/) — item K's
  # common-dir removal cannot see it, so uninstall left
  # repo-kit state behind exactly where a user who went
  # looking would find it. Plain file assertions — they
  # run everywhere.
  local RI8="$WORK/r-init8" WT8="$WORK/wt-init8"
  git init -q -b main "$RI8"; git -C "$RI8" config user.email t@t; git -C "$RI8" config user.name t
  echo x > "$RI8/a.txt"; git -C "$RI8" add -A; git -C "$RI8" commit -qm init
  git -C "$RI8" worktree add -q "$WT8" >/dev/null 2>&1
  local wtgit; wtgit=$(git -C "$WT8" rev-parse --git-dir)
  printf '{}' > "$RI8/.git/repokit-override.json"
  printf '{}' > "$wtgit/repokit-override.json"
  printf 'mine\n' > "$wtgit/a-user-file.txt"
  RK uninstall "$RI8" --tooling "$T3" >"$OUT" 2>&1
  expect_rc 0 "preface: uninstall runs with a linked worktree present (item R)" $?
  if [ -e "$RI8/.git/repokit-override.json" ]; then bad "preface: uninstall removes the main-worktree allowance (item R)"; else ok "preface: uninstall removes the main-worktree allowance (item R)"; fi
  if [ -e "$wtgit/repokit-override.json" ]; then bad "preface: uninstall sweeps the linked worktree's allowance (item R)"; else ok "preface: uninstall sweeps the linked worktree's allowance (item R)"; fi
  expect_grep "preface: uninstall reports the worktree allowance removal (item R)" "$OUT" "linked worktree"
  if [ -f "$wtgit/a-user-file.txt" ]; then ok "preface: uninstall leaves other files in the worktree git dir alone (item R)"; else bad "preface: uninstall leaves other files in the worktree git dir alone (item R)"; fi

  # Item 14: recovery commands survive a broken gate_common.
  local T4="$WORK/t-fx4"
  mkdir -p "$T4"; cp -r "$SRC/install" "$SRC/tools" "$SRC/hooks" "$SRC/templates" "$T4/"; cp "$SRC/VERSION" "$T4/"; rm -rf "$T4/tools/__pycache__"
  printf '\ndef broken(:\n' >> "$T4/tools/gate_common.py"
  python3 "$T4/install/repo-kit" enforce off --tooling "$T4" >"$OUT" 2>&1
  expect_rc 0 "fixpass: enforce off survives a broken gate_common (item 14)" $?
  python3 "$T4/install/repo-kit" checks "$R" --tooling "$T4" >"$OUT" 2>&1
  expect_rc 0 "fixpass: checks survives a broken gate_common (item 14)" $?
  python3 "$T4/install/repo-kit" env --tooling "$T4" >"$OUT" 2>&1
  expect_rc 1 "fixpass: a gate_common-dependent command fails (item 14)" $?
  expect_grep "fixpass: the failure names gate_common (item 14)" "$OUT" "gate_common"
  expect_no_grep "fixpass: the failure is not a traceback (item 14)" "$OUT" "Traceback"

  # Item 17: override allowance is written atomically at 0600;
  # enforce on preserves hand-added supervisor lines.
  local T5="$WORK/t-fx5" R5="$WORK/r-fx5"
  new_tooling "$T5"; new_repo "$R5" "$T5"
  echo clean > "$R5/a.txt"; commit "$R5" init; push "$R5" >/dev/null 2>&1
  printf 'swordfish\n' > "$R5/fp.txt"; commit "$R5" fp
  printf 'override\n' | script -qec "python3 $SRC/install/repo-kit override $R5 --tooling $T5" /dev/null >"$OUT" 2>&1
  local omode; omode=$(stat -c %a "$R5/.git/repokit-override.json" 2>/dev/null || stat -f %Lp "$R5/.git/repokit-override.json")
  if [ "$omode" = "600" ]; then ok "fixpass: override allowance written 0600 (item 17)"; else bad "fixpass: override allowance written 0600 (item 17) (got $omode)"; fi
  if [ -e "$R5/.git/repokit-override.json.tmp" ]; then bad "fixpass: no override tmp file left behind (item 17)"; else ok "fixpass: no override tmp file left behind (item 17)"; fi
  printf 'REPOKIT_TRUSTED_PATH=/opt/bin:/usr/bin:/bin\nREPOKIT_CHECK_PROFILE=security\n' > "$T5/hooks/enforced.env"
  RK enforce on --tooling "$T5" --profile full </dev/null >"$OUT" 2>&1
  expect_grep "fixpass: enforce on preserves REPOKIT_TRUSTED_PATH (item 17)" "$T5/hooks/enforced.env" "REPOKIT_TRUSTED_PATH=/opt/bin"
  expect_grep "fixpass: enforce on updates the profile it owns (item 17)" "$T5/hooks/enforced.env" "REPOKIT_CHECK_PROFILE=full"

  # Item 12: the stale phrases are gone from the live summary
  # surfaces (the two verified-not-stale hits in tools/checks
  # are out of scope and not grepped here).
  if grep -nE "warnings only|six jobs|skip loudly|skip-with-a-notice|may skip" \
      "$SRC/README.md" "$SRC/install/repo-kit" "$SRC/tools/ci_checks.py" \
      "$SRC/templates/agent-enforced/README.md" >"$OUT" 2>&1; then
    bad "fixpass: stale summary phrases reconciled (item 12)"
  else
    ok "fixpass: stale summary phrases reconciled (item 12)"
  fi
  # Item 13: ns-17 exists, carrying the review path. While
  # the round was in flight this asserted it unticked; since
  # its closure (2026-12-06) it asserts the tick — the guard's
  # purpose is that PLAN's state matches reality, either way.
  expect_grep "fixpass: PLAN ns-17 is closed and carries the review path (item 13)" "$SRC/PLAN.md" "^- \[x\] ns-17"
}

section_orchestration() {
  # The orchestration tier (ns-26a, v0.5 build item 1): the
  # engine is exercised through its --declarations seam — the
  # repo-side declaration format is the owner's pending
  # decision (tools/repo_checks.py, discover_declarations) —
  # and the wrapper path exercises the nothing-declared state
  # every repo is in until that decision lands.
  local R="$WORK/r-orch" T="$WORK/t-orch"
  git init -q -b main "$R"; git -C "$R" config user.email t@t; git -C "$R" config user.name t
  echo x > "$R/f.txt"; git -C "$R" add -A; git -C "$R" commit -qm "feat: seed"
  local ENG="$SRC/tools/repo_checks.py"

  # All four declared, all passing: each runs and is reported.
  printf '%s' '{"format-check":"true","lint":"true","build":"true","test":"true"}' > "$WORK/decl-all.json"
  python3 "$ENG" --repo "$R" --declarations "$WORK/decl-all.json" >"$OUT" 2>&1
  expect_rc 0 "orchestration: all four declared and passing exits 0" $?
  expect_grep "orchestration: format-check reported PASS" "$OUT" "format-check: PASS (exit 0)"
  expect_grep "orchestration: lint reported PASS" "$OUT" "lint: PASS (exit 0)"
  expect_grep "orchestration: build reported PASS" "$OUT" "build: PASS (exit 0)"
  expect_grep "orchestration: test reported PASS" "$OUT" "test: PASS (exit 0)"
  expect_grep "orchestration: all-passed summary" "$OUT" "every declared check passed"

  # Some declared: the rest are reported NOT DECLARED — never
  # passed, and the nothing-declared block does not fire.
  printf '%s' '{"lint":"true","test":"true"}' > "$WORK/decl-some.json"
  python3 "$ENG" --repo "$R" --declarations "$WORK/decl-some.json" >"$OUT" 2>&1
  expect_rc 0 "orchestration: some declared exits 0" $?
  expect_grep "orchestration: undeclared format-check is not declared" "$OUT" "format-check: not declared"
  expect_grep "orchestration: undeclared build is not declared" "$OUT" "build: not declared"
  expect_no_grep "orchestration: some-declared is not the nothing-declared state" "$OUT" "NO repo-declared checks ran"

  # A declared command that fails: FAIL with its exit status,
  # a bounded tail of its output in the report, tier exits 1.
  printf '%s' '{"test":"echo orchestration-boom; exit 3"}' > "$WORK/decl-fail.json"
  python3 "$ENG" --repo "$R" --declarations "$WORK/decl-fail.json" >"$OUT" 2>&1
  expect_rc 1 "orchestration: a failing declared check fails the tier" $?
  expect_grep "orchestration: failure reports the exit status" "$OUT" "test: FAIL (exit 3)"
  expect_grep "orchestration: failure report carries the output tail" "$OUT" "orchestration-boom"

  # Nothing declared — engine (discovery) and the dispatcher
  # wrapper alike: the loud plain report, exit 0. Not a pass:
  # the report says nothing was verified.
  python3 "$ENG" --repo "$R" >"$OUT" 2>&1
  expect_rc 0 "orchestration: nothing declared exits 0" $?
  expect_grep "orchestration: nothing-declared is reported loudly" "$OUT" "NO repo-declared checks ran"
  expect_grep "orchestration: nothing-declared says nothing was verified" "$OUT" "verified NOTHING"
  expect_grep "orchestration: nothing-declared is not called a pass" "$OUT" "is not a pass"
  ( cd "$R" && "$SRC/tools/checks/50-repo-checks.sh" "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "orchestration: wrapper with nothing declared exits 0" $?
  expect_grep "orchestration: wrapper reports nothing declared" "$OUT" "NO repo-declared checks ran"

  # Broken declarations fail closed — a malformed file or an
  # unknown slot must never degrade into nothing-declared.
  printf '%s' '{"test":' > "$WORK/decl-bad.json"
  python3 "$ENG" --repo "$R" --declarations "$WORK/decl-bad.json" >"$OUT" 2>&1
  expect_rc 1 "orchestration: malformed declarations fail closed" $?
  expect_grep "orchestration: malformed declarations say failing closed" "$OUT" "failing closed"
  expect_no_grep "orchestration: malformed is not nothing-declared" "$OUT" "NO repo-declared checks ran"
  printf '%s' '{"tests":"true"}' > "$WORK/decl-unknown.json"
  python3 "$ENG" --repo "$R" --declarations "$WORK/decl-unknown.json" >"$OUT" 2>&1
  expect_rc 1 "orchestration: an unknown slot fails closed" $?
  expect_grep "orchestration: unknown slot is named" "$OUT" "unknown slot"

  # Agent mode: --declarations is ignored (ci_checks'
  # --patterns precedent) — the marker lives in the TOOLING
  # checkout the engine belongs to, so plant it in a fixture
  # tooling copy and run that copy's engine.
  new_tooling "$T"; touch "$T/hooks/enforced.marker"
  python3 "$T/tools/repo_checks.py" --repo "$R" --declarations "$WORK/decl-all.json" >"$OUT" 2>&1
  expect_rc 0 "orchestration: agent mode exits 0 with nothing run" $?
  expect_grep "orchestration: agent mode says the flag is ignored" "$OUT" "IGNORED in agent mode"
  expect_grep "orchestration: agent mode runs nothing declared" "$OUT" "NO repo-declared checks ran"

  # --- Discovery: the settled format (owner, 2026-12-07) ---
  # repo-kit.toml at the repo root is the ONE source the gate
  # reads at run time; no seam involved in any case below.
  local R2="$WORK/r-orch2"
  git init -q -b main "$R2"; git -C "$R2" config user.email t@t; git -C "$R2" config user.name t
  echo x > "$R2/f.txt"; git -C "$R2" add -A; git -C "$R2" commit -qm "feat: seed"

  # All four declared in repo-kit.toml: each one runs.
  printf 'format-check = "true"\nlint = "true"\nbuild = "true"\ntest = "true"\n' > "$R2/repo-kit.toml"
  python3 "$ENG" --repo "$R2" >"$OUT" 2>&1
  expect_rc 0 "orchestration: discovery all four exits 0" $?
  expect_grep "orchestration: discovery format-check PASS" "$OUT" "format-check: PASS (exit 0)"
  expect_grep "orchestration: discovery lint PASS" "$OUT" "lint: PASS (exit 0)"
  expect_grep "orchestration: discovery build PASS" "$OUT" "build: PASS (exit 0)"
  expect_grep "orchestration: discovery test PASS" "$OUT" "test: PASS (exit 0)"
  expect_grep "orchestration: discovery all-passed summary" "$OUT" "every declared check passed"
  expect_no_grep "orchestration: discovery with no ecosystem files has no drift note" "$OUT" "note —"

  # Partial config: the declared run, the rest are reported
  # not declared, and the nothing-declared block stays off.
  printf 'lint = "true"\ntest = "true"\n' > "$R2/repo-kit.toml"
  python3 "$ENG" --repo "$R2" >"$OUT" 2>&1
  expect_rc 0 "orchestration: discovery partial exits 0" $?
  expect_grep "orchestration: discovery partial lint PASS" "$OUT" "lint: PASS (exit 0)"
  expect_grep "orchestration: discovery partial format-check not declared" "$OUT" "format-check: not declared"
  expect_grep "orchestration: discovery partial build not declared" "$OUT" "build: not declared"
  expect_no_grep "orchestration: discovery partial is not nothing-declared" "$OUT" "NO repo-declared checks ran"

  # Broken repo-kit.toml fails closed in all three shapes:
  # unparseable, a non-string value, an unknown key.
  printf 'test = \n' > "$R2/repo-kit.toml"
  python3 "$ENG" --repo "$R2" >"$OUT" 2>&1
  expect_rc 1 "orchestration: unparseable repo-kit.toml fails closed" $?
  expect_grep "orchestration: unparseable repo-kit.toml is named" "$OUT" "repo-kit.toml is not valid TOML"
  expect_grep "orchestration: unparseable repo-kit.toml says failing closed" "$OUT" "failing closed"
  expect_no_grep "orchestration: unparseable repo-kit.toml is not nothing-declared" "$OUT" "NO repo-declared checks ran"
  printf 'test = 3\n' > "$R2/repo-kit.toml"
  python3 "$ENG" --repo "$R2" >"$OUT" 2>&1
  expect_rc 1 "orchestration: non-string value fails closed" $?
  expect_grep "orchestration: non-string value is explained" "$OUT" "to no command"
  printf 'tests = "true"\n' > "$R2/repo-kit.toml"
  python3 "$ENG" --repo "$R2" >"$OUT" 2>&1
  expect_rc 1 "orchestration: unknown key fails closed" $?
  expect_grep "orchestration: unknown key is named" "$OUT" "unknown key"

  # Agent mode: discovery does not read repo-kit.toml at all
  # (the marker is in the tooling checkout, so run a fixture
  # tooling copy's engine against the fully-declared repo).
  printf 'format-check = "true"\nlint = "true"\nbuild = "true"\ntest = "true"\n' > "$R2/repo-kit.toml"
  local T2="$WORK/t-orch2"
  new_tooling "$T2"; touch "$T2/hooks/enforced.marker"
  python3 "$T2/tools/repo_checks.py" --repo "$R2" >"$OUT" 2>&1
  expect_rc 0 "orchestration: agent-mode discovery exits 0" $?
  expect_grep "orchestration: agent-mode discovery runs nothing" "$OUT" "NO repo-declared checks ran"
  expect_no_grep "orchestration: agent-mode discovery reports no PASS" "$OUT" "test: PASS"

  # --- Drift notice (owner, 2026-12-07): detection only ---
  local R3="$WORK/r-orch3"
  git init -q -b main "$R3"; git -C "$R3" config user.email t@t; git -C "$R3" config user.name t
  echo x > "$R3/f.txt"; git -C "$R3" add -A; git -C "$R3" commit -qm "feat: seed"

  # package.json declares lint, the config does not: the slot
  # did not run, and the notice names the slot, the source
  # and the remedy — without affecting the exit code.
  printf 'test = "true"\n' > "$R3/repo-kit.toml"
  printf '%s' '{"scripts":{"lint":"eslint ."}}' > "$R3/package.json"
  python3 "$ENG" --repo "$R3" >"$OUT" 2>&1
  expect_rc 0 "orchestration: drift notice does not affect the exit code" $?
  expect_grep "orchestration: drift notice names slot and source" "$OUT" 'note — package.json declares a "lint" script'
  expect_grep "orchestration: drift notice gives the remedy" "$OUT" "Run repo-kit setup to adopt it"

  # No config at all: the nothing-declared block is the
  # headline and the notice follows it.
  rm "$R3/repo-kit.toml"
  python3 "$ENG" --repo "$R3" >"$OUT" 2>&1
  expect_rc 0 "orchestration: drift with no config exits 0" $?
  expect_grep "orchestration: drift with no config keeps the nothing-declared headline" "$OUT" "NO repo-declared checks ran"
  expect_grep "orchestration: drift with no config still notices" "$OUT" 'note — package.json declares a "lint" script'

  # The alias: a "format:check" script is the format-check
  # slot for drift purposes, and the notice names the slot.
  printf 'test = "true"\n' > "$R3/repo-kit.toml"
  printf '%s' '{"scripts":{"format:check":"prettier --check ."}}' > "$R3/package.json"
  python3 "$ENG" --repo "$R3" >"$OUT" 2>&1
  expect_grep "orchestration: drift alias format:check names the format-check slot" "$OUT" 'note — package.json declares a "format-check" script'

  # The config declares the slot — as a pointer at the
  # ecosystem's own declaration — so there is no drift, and
  # the pointer itself is what runs (a stub npm stands in).
  mkdir -p "$R3/bin"; printf '#!/bin/sh\nexit 0\n' > "$R3/bin/npm"; chmod +x "$R3/bin/npm"
  printf '%s' '{"scripts":{"lint":"eslint ."}}' > "$R3/package.json"
  printf 'lint = "npm run lint"\ntest = "true"\n' > "$R3/repo-kit.toml"
  PATH="$R3/bin:$PATH" python3 "$ENG" --repo "$R3" >"$OUT" 2>&1
  expect_rc 0 "orchestration: pointer declaration exits 0" $?
  expect_grep "orchestration: pointer declaration runs the pointer" "$OUT" "lint: PASS (exit 0) — npm run lint"
  expect_no_grep "orchestration: a declared slot draws no drift notice" "$OUT" "note —"

  # Makefile drift: a lint target the config lacks.
  printf 'test = "true"\n' > "$R3/repo-kit.toml"
  rm "$R3/package.json"
  printf 'lint:\n\ttrue\n' > "$R3/Makefile"
  python3 "$ENG" --repo "$R3" >"$OUT" 2>&1
  expect_grep "orchestration: drift notice names the Makefile" "$OUT" 'note — the Makefile declares a "lint" target'

  # An unparseable package.json is simply not a source: the
  # run is unaffected and no notice fires.
  rm "$R3/Makefile"
  printf '{oops' > "$R3/package.json"
  python3 "$ENG" --repo "$R3" >"$OUT" 2>&1
  expect_rc 0 "orchestration: unparseable package.json does not break the run" $?
  expect_grep "orchestration: unparseable package.json still runs the declared" "$OUT" "test: PASS (exit 0)"
  expect_no_grep "orchestration: unparseable package.json draws no notice" "$OUT" "note —"

  # --- The custom slot (ns-43): a fifth, user-owned key ---
  # Declared alone (via the seam): it runs and passes, in
  # the same report shape as the other slots; the other
  # slots are reported not declared.
  printf '%s' '{"custom":"true"}' > "$WORK/decl-custom.json"
  python3 "$ENG" --repo "$R" --declarations "$WORK/decl-custom.json" >"$OUT" 2>&1
  expect_rc 0 "orchestration: custom declared alone exits 0" $?
  expect_grep "orchestration: custom reported PASS in slot shape" "$OUT" "custom: PASS (exit 0) — true"
  expect_grep "orchestration: custom alone leaves test not declared" "$OUT" "test: not declared"

  # Declared alone in repo-kit.toml: same, through discovery.
  printf 'custom = "true"\n' > "$R2/repo-kit.toml"
  python3 "$ENG" --repo "$R2" >"$OUT" 2>&1
  expect_rc 0 "orchestration: discovery custom alone exits 0" $?
  expect_grep "orchestration: discovery custom PASS" "$OUT" "custom: PASS (exit 0) — true"
  expect_no_grep "orchestration: discovery custom alone is not nothing-declared" "$OUT" "NO repo-declared checks ran"

  # A failing custom blocks, with its output surfaced.
  printf '%s' '{"custom":"echo custom-boom; exit 3"}' > "$WORK/decl-custom-fail.json"
  python3 "$ENG" --repo "$R" --declarations "$WORK/decl-custom-fail.json" >"$OUT" 2>&1
  expect_rc 1 "orchestration: a failing custom fails the tier" $?
  expect_grep "orchestration: custom failure reports the exit status" "$OUT" "custom: FAIL (exit 3)"
  expect_grep "orchestration: custom failure carries the output tail" "$OUT" "custom-boom"

  # Custom runs AFTER test: both append to a log, and the
  # log's order is the observable proof.
  rm -f "$R/order.log"
  printf '%s' '{"test":"echo test >> order.log","custom":"echo custom >> order.log"}' > "$WORK/decl-order.json"
  python3 "$ENG" --repo "$R" --declarations "$WORK/decl-order.json" >"$OUT" 2>&1
  expect_rc 0 "orchestration: custom-after-test run exits 0" $?
  [ "$(cat "$R/order.log")" = "test
custom" ] && ok "orchestration: custom runs after test" || bad "orchestration: custom runs after test"

  # Custom absent: today's behaviour is unchanged — the
  # slot is reported not declared and nothing else moves.
  python3 "$ENG" --repo "$R" --declarations "$WORK/decl-some.json" >"$OUT" 2>&1
  expect_rc 0 "orchestration: custom absent exits 0 as before" $?
  expect_grep "orchestration: custom absent is not declared" "$OUT" "custom: not declared"
  expect_no_grep "orchestration: custom absent reports no custom PASS" "$OUT" "custom: PASS"

  # A near-miss key still fails closed, in both sources:
  # the typo protection is the point of the closed grammar.
  printf 'custon = "true"\n' > "$R2/repo-kit.toml"
  python3 "$ENG" --repo "$R2" >"$OUT" 2>&1
  expect_rc 1 "orchestration: near-miss custon in repo-kit.toml fails closed" $?
  expect_grep "orchestration: near-miss custon is named unknown" "$OUT" "unknown key 'custon'"
  printf '%s' '{"custon":"true"}' > "$WORK/decl-custon.json"
  python3 "$ENG" --repo "$R" --declarations "$WORK/decl-custon.json" >"$OUT" 2>&1
  expect_rc 1 "orchestration: near-miss custon in the seam fails closed" $?
  expect_grep "orchestration: seam near-miss is named unknown" "$OUT" "unknown slot 'custon'"

  # The wrapper path (whose exit code the dispatcher records
  # as the stamp's repo-checks result) carries the custom
  # slot's line, so the record shows it ran and passed.
  printf 'custom = "true"\n' > "$R/repo-kit.toml"
  ( cd "$R" && "$SRC/tools/checks/50-repo-checks.sh" "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "orchestration: wrapper with custom exits 0" $?
  expect_grep "orchestration: wrapper report records the custom slot" "$OUT" "custom: PASS (exit 0) — true"
  rm -f "$R/repo-kit.toml"

  # Agent mode: a declared custom is never executed (a
  # failing one would fail the tier if it ran), is not
  # reported as run, and draws no drift surface line.
  local R4="$WORK/r-orch4" T4="$WORK/t-orch4"
  git init -q -b main "$R4"; git -C "$R4" config user.email t@t; git -C "$R4" config user.name t
  echo x > "$R4/f.txt"; git -C "$R4" add -A; git -C "$R4" commit -qm "feat: seed"
  printf 'custom = "false"\n' > "$R4/repo-kit.toml"
  new_tooling "$T4"; touch "$T4/hooks/enforced.marker"
  python3 "$T4/tools/repo_checks.py" --repo "$R4" >"$OUT" 2>&1
  expect_rc 0 "orchestration: agent mode with a declared custom exits 0" $?
  expect_grep "orchestration: agent mode with custom runs nothing declared" "$OUT" "NO repo-declared checks ran"
  expect_no_grep "orchestration: agent mode does not execute the custom" "$OUT" "custom: FAIL"
  expect_no_grep "orchestration: a declared custom is not agent-mode drift" "$OUT" "surface to user"
}

section_defaults() {
  # The defaults offer (ns-29 re-scope, owner 2026-12-07):
  # setup installs a language's standard set (filled config,
  # repo-kit.toml declarations, example tests) additively,
  # adopts existing ecosystem declarations as pointers, and
  # the pre-push prompt flow (tools/repo_adopt.py) offers
  # the same at push time. Agent mode (owner amendment,
  # 2026-12-07): the tier executes nothing there but drift
  # DETECTION runs, emitting owner-worded "surface to user:"
  # lines. Cases that need a real terminal (the prompt
  # itself) or a git config the sandbox's git shim cannot
  # strip are CI-genuine and self-skip here, on probes.
  local T="$WORK/t-def" R="$WORK/r-def"
  new_tooling "$T"
  git init -q -b main "$R"; git -C "$R" config user.email t@t; git -C "$R" config user.name t
  local ENG="$T/tools/repo_checks.py"

  # The Python set into an empty repo: configs, pins,
  # declarations, marker, example tests.
  RK setup "$R" --tooling "$T" --lang python >"$OUT" 2>&1
  expect_rc 0 "defaults: python set installs" $?
  expect_grep "defaults: closing names what was written" "$OUT" "Defaults setup complete"
  [ -f "$R/pyproject.toml" ] && ok "defaults: pyproject.toml written" || bad "defaults: pyproject.toml written"
  expect_grep "defaults: requirements-dev pins ruff" "$R/requirements-dev.txt" "ruff==0.17.6"
  expect_grep "defaults: requirements-dev pins pytest" "$R/requirements-dev.txt" "pytest==9.2.0"
  expect_grep "defaults: requirements-dev pins pytest-cov" "$R/requirements-dev.txt" "pytest-cov==7.1.0"
  [ -f "$R/tests/test_repokit_examples.py" ] && ok "defaults: example tests written" || bad "defaults: example tests written"
  [ -f "$R/tests/TESTING.md" ] && ok "defaults: testing guidelines written" || bad "defaults: testing guidelines written"
  expect_grep "defaults: repo-kit.toml declares the ruff format piece" "$R/repo-kit.toml" 'format-check = "python3 -m ruff format --check ."'
  expect_grep "defaults: repo-kit.toml declares the pytest piece" "$R/repo-kit.toml" 'test = "python3 -m pytest --cov --cov-report=lcov:lcov.info"'
  expect_grep "defaults: installed set recorded in the marker" "$R/repo-kit.toml" "# repo-kit-defaults: python"
  expect_grep "defaults: closing gives the ecosystem install step" "$OUT" "python3 -m pip install -r requirements-dev.txt"

  # The tier then runs the installed set green — where the
  # pinned tools are importable by this python3 (a dev
  # machine; CI without them skips, like shellcheck's).
  if python3 -m pytest --version >/dev/null 2>&1 && python3 -m ruff --version >/dev/null 2>&1 && python3 -c "import pytest_cov" >/dev/null 2>&1; then
    python3 "$ENG" --repo "$R" >"$OUT" 2>&1
    expect_rc 0 "defaults: tier runs the installed python set green" $?
    expect_grep "defaults: tier reports format-check PASS" "$OUT" "format-check: PASS (exit 0)"
    expect_grep "defaults: tier reports lint PASS" "$OUT" "lint: PASS (exit 0)"
    expect_grep "defaults: tier reports test PASS" "$OUT" "test: PASS (exit 0)"
    [ -f "$R/lcov.info" ] && ok "defaults: the tier's test run leaves lcov.info at the root" || bad "defaults: the tier's test run leaves lcov.info at the root"
  else
    skip "defaults: tier runs the installed python set green — pytest/ruff/pytest-cov not importable by this python3"
  fi

  # Additive re-run: nothing already installed changes;
  # adding a language adds only its set.
  cp "$R/repo-kit.toml" "$WORK/toml.before"; cp "$R/pyproject.toml" "$WORK/pyproject.before"
  RK setup "$R" --tooling "$T" --lang python >"$OUT" 2>&1
  expect_rc 0 "defaults: re-run exits 0" $?
  cmp -s "$WORK/toml.before" "$R/repo-kit.toml" && ok "defaults: re-run leaves repo-kit.toml byte-identical" || bad "defaults: re-run leaves repo-kit.toml byte-identical"
  RK setup "$R" --tooling "$T" --lang go >"$OUT" 2>&1
  expect_rc 0 "defaults: adding go exits 0" $?
  expect_grep "defaults: go piece composed into format-check" "$R/repo-kit.toml" 'gofmt -l'
  expect_grep "defaults: python piece survives adding go" "$R/repo-kit.toml" 'test = "python3 -m pytest --cov --cov-report=lcov:lcov.info && go test -covermode=count -coverprofile=coverage.out ./..."'
  expect_grep "defaults: marker now lists both sets" "$R/repo-kit.toml" "# repo-kit-defaults: python go"
  cmp -s "$WORK/pyproject.before" "$R/pyproject.toml" && ok "defaults: adding go leaves pyproject.toml untouched" || bad "defaults: adding go leaves pyproject.toml untouched"
  [ -f "$R/repokit_examples/repokit_examples_test.go" ] && ok "defaults: go example tests written" || bad "defaults: go example tests written"

  # Skip paths write nothing.
  local R2="$WORK/r-def2"
  git init -q -b main "$R2"; git -C "$R2" config user.email t@t; git -C "$R2" config user.name t
  RK setup "$R2" --tooling "$T" --no-defaults >"$OUT" 2>&1
  expect_rc 0 "defaults: --no-defaults exits 0" $?
  [ ! -e "$R2/repo-kit.toml" ] && ok "defaults: --no-defaults writes nothing" || bad "defaults: --no-defaults writes nothing"
  printf 'none\n' | RK setup "$R2" --tooling "$T" >"$OUT" 2>&1
  expect_rc 0 "defaults: interactive 'none' exits 0" $?
  [ ! -e "$R2/repo-kit.toml" ] && ok "defaults: interactive 'none' writes nothing" || bad "defaults: interactive 'none' writes nothing"
  # The language step's heading is honest about detection
  # (owner, self-install test 2026-12-08): on a repo with
  # no marker files the detected set is stated as NONE
  # before the full menu prints — the old heading claimed
  # detection over the unmarked menu and read as "it
  # detected every language".
  expect_grep "defaults: empty detection says none detected plainly" "$OUT" "None detected from the repo's marker files."
  expect_no_grep "defaults: the menu no longer claims detection in its heading" "$OUT" "Languages (detected from the repo's marker files)"
  local R8="$WORK/r-def8"
  git init -q -b main "$R8"; git -C "$R8" config user.email t@t; git -C "$R8" config user.name t
  printf '[project]\nname = "x"\n' > "$R8/pyproject.toml"
  printf 'none\n' | RK setup "$R8" --tooling "$T" >"$OUT" 2>&1
  expect_rc 0 "defaults: interactive run on a python repo exits 0" $?
  expect_grep "defaults: detected languages are listed with evidence before the menu" "$OUT" "Detected from the repo's marker files: Python (pyproject.toml)"
  expect_no_grep "defaults: a detected repo does not print the none-detected line" "$OUT" "None detected from the repo's marker files."
  RK setup "$R2" --tooling "$T" </dev/null >"$OUT" 2>&1
  expect_rc 1 "defaults: interactive setup with closed input aborts non-zero" $?
  [ ! -e "$R2/repo-kit.toml" ] && ok "defaults: aborted setup writes nothing" || bad "defaults: aborted setup writes nothing"

  # Abort AFTER an answered decline (v0.5 fix pass,
  # primary review minor 5): a decline is recorded the
  # moment it is answered, so an EOF abort at the NEXT
  # question must not claim "NOTHING was written" — it
  # says the decline WAS recorded and nothing else was.
  # The persistence read-back is probed like the decline
  # round-trip below (the sandbox git shim strips
  # repokit.* keys on read; CI-genuine there).
  local R6="$WORK/r-def6"
  git init -q -b main "$R6"; git -C "$R6" config user.email t@t; git -C "$R6" config user.name t
  printf '{\n  "name": "x",\n  "scripts": {"lint": "true"}\n}\n' > "$R6/package.json"
  printf 'n\n' | RK setup "$R6" --tooling "$T" >"$OUT" 2>&1
  local arc6=$?
  if [ "$arc6" -eq 2 ]; then ok "defaults: abort after a decline exits 2"; else bad "defaults: abort after a decline exits 2 (rc=$arc6)"; fi
  expect_grep "defaults: abort after a decline says the decline WAS recorded" "$OUT" "WAS recorded"
  expect_no_grep "defaults: abort after a decline does not claim NOTHING was written" "$OUT" "NOTHING was written"
  [ ! -e "$R6/repo-kit.toml" ] && ok "defaults: abort after a decline writes no files" || bad "defaults: abort after a decline writes no files"
  python3 - "$T" "$R6" >"$OUT" 2>&1 <<'PYEOF'
import sys
sys.path.insert(0, sys.argv[1] + "/tools")
import defaults_offer as d
assert "decl:lint" in d.read_declines(sys.argv[2]), "decline lost"
print("decline persisted")
PYEOF
  if [ $? -eq 0 ]; then
    expect_grep "defaults: the decline persisted through the abort" "$OUT" "decline persisted"
  else
    skip "defaults: the decline persisted through the abort — repokit.* config unreadable in this environment"
  fi

  # Adoption: package.json scripts become pointers; the
  # manifest itself is untouched; the tier then runs them
  # with no drift notice left to print.
  local R3="$WORK/r-def3"
  git init -q -b main "$R3"; git -C "$R3" config user.email t@t; git -C "$R3" config user.name t
  printf '{\n  "name": "x",\n  "scripts": {"lint": "true", "format:check": "true"}\n}\n' > "$R3/package.json"
  cp "$R3/package.json" "$WORK/pkg.before"
  RK setup "$R3" --tooling "$T" --adopt >"$OUT" 2>&1
  expect_rc 0 "defaults: adoption exits 0" $?
  expect_grep "defaults: lint adopted as a pointer" "$R3/repo-kit.toml" 'lint = "npm run lint"'
  expect_grep "defaults: format:check adopted under its slot name" "$R3/repo-kit.toml" 'format-check = "npm run format:check"'
  cmp -s "$WORK/pkg.before" "$R3/package.json" && ok "defaults: adoption leaves package.json untouched" || bad "defaults: adoption leaves package.json untouched"
  mkdir -p "$R3/bin"; printf '#!/bin/sh\nexit 0\n' > "$R3/bin/npm"; chmod +x "$R3/bin/npm"
  PATH="$R3/bin:$PATH" python3 "$ENG" --repo "$R3" >"$OUT" 2>&1
  expect_rc 0 "defaults: tier runs the adopted pointers green" $?
  expect_grep "defaults: adopted lint runs" "$OUT" "lint: PASS (exit 0) — npm run lint"
  expect_no_grep "defaults: adopted slots draw no drift notice" "$OUT" "note —"

  # A repo whose repo-kit.toml contains a custom slot
  # (ns-43): setup does not error on it, does not offer or
  # install it, and does not remove or rewrite its line —
  # the single-quoted spelling survives byte-for-byte,
  # which a rewrite through the managed-slot path (which
  # re-quotes with double quotes) would not preserve.
  local R7="$WORK/r-def7"
  git init -q -b main "$R7"; git -C "$R7" config user.email t@t; git -C "$R7" config user.name t
  printf "custom = 'echo custom-kept'\n" > "$R7/repo-kit.toml"
  RK setup "$R7" --tooling "$T" --lang python >"$OUT" 2>&1
  expect_rc 0 "defaults: setup with a custom slot exits 0" $?
  expect_grep "defaults: the custom line survives setup verbatim" "$R7/repo-kit.toml" "custom = 'echo custom-kept'"
  expect_grep "defaults: setup still installs the python set beside custom" "$R7/repo-kit.toml" 'test = "python3 -m pytest'
  python3 "$ENG" --repo "$R7" >"$OUT" 2>&1
  expect_grep "defaults: the tier runs the preserved custom slot" "$OUT" "custom: PASS (exit 0) — echo custom-kept"

  # repo_adopt without a terminal: notice only, never a
  # hang, nothing written; no drift — silence; agent mode —
  # silence even with drift.
  local R4="$WORK/r-def4"
  git init -q -b main "$R4"; git -C "$R4" config user.email t@t; git -C "$R4" config user.name t
  echo 'module example.com/x' > "$R4/go.mod"
  setsid python3 "$T/tools/repo_adopt.py" --repo "$R4" </dev/null >"$OUT" 2>&1
  expect_rc 0 "defaults: adopt step without a terminal exits 0" $?
  expect_grep "defaults: adopt step notices the uninstalled language" "$OUT" "note — this repo has Go files"
  [ ! -e "$R4/repo-kit.toml" ] && ok "defaults: adopt step without a terminal writes nothing" || bad "defaults: adopt step without a terminal writes nothing"
  local R5="$WORK/r-def5"
  git init -q -b main "$R5"; git -C "$R5" config user.email t@t; git -C "$R5" config user.name t
  setsid python3 "$T/tools/repo_adopt.py" --repo "$R5" </dev/null >"$OUT" 2>&1
  expect_rc 0 "defaults: adopt step with no drift exits 0" $?
  expect_no_grep "defaults: adopt step with no drift is silent" "$OUT" "note —"
  touch "$T/hooks/enforced.marker"
  setsid python3 "$T/tools/repo_adopt.py" --repo "$R4" </dev/null >"$OUT" 2>&1
  expect_rc 0 "defaults: adopt step in agent mode exits 0" $?
  expect_no_grep "defaults: adopt step in agent mode is silent" "$OUT" "note —"

  # Agent mode (owner amendment, 2026-12-07): the tier runs
  # NO repo-declared command (test = "false" would fail if
  # it ran) but drift DETECTION emits owner-worded surface
  # lines; a slot the config declares is not drift; no
  # drift — no lines.
  local RA="$WORK/r-defa"
  git init -q -b main "$RA"; git -C "$RA" config user.email t@t; git -C "$RA" config user.name t
  printf 'test = "false"\n' > "$RA/repo-kit.toml"
  printf '{\n  "scripts": {"lint": "true", "test": "true"}\n}\n' > "$RA/package.json"
  python3 "$ENG" --repo "$RA" >"$OUT" 2>&1
  expect_rc 0 "defaults: agent-mode tier exits 0 (declared commands did not run)" $?
  expect_no_grep "defaults: agent mode runs no declared command" "$OUT" "test: FAIL"
  expect_grep "defaults: agent mode surfaces declaration drift to the owner" "$OUT" 'surface to user: package.json declares a "lint" script'
  expect_grep "defaults: agent-mode surface line names the owner's remedy" "$OUT" "The owner can run \`repo-kit setup .\`"
  expect_no_grep "defaults: a declared slot is not agent-mode drift" "$OUT" 'surface to user: package.json declares a "test" script'
  expect_grep "defaults: agent mode surfaces the uninstalled language" "$OUT" "surface to user: this repo has JavaScript/TypeScript files"
  local RB="$WORK/r-defb"
  git init -q -b main "$RB"; git -C "$RB" config user.email t@t; git -C "$RB" config user.name t
  python3 "$ENG" --repo "$RB" >"$OUT" 2>&1
  expect_rc 0 "defaults: agent-mode tier with no drift exits 0" $?
  expect_no_grep "defaults: agent mode with no drift surfaces nothing" "$OUT" "surface to user"
  rm -f "$T/hooks/enforced.marker"

  # Declines must round-trip through git config. The
  # sandbox's git shim strips repokit.* keys on read (the
  # same interference behind the hook-path failures), so
  # probe first; where the value survives, the engine
  # round-trip and the prompt-level cases are genuine.
  git -C "$R4" config repokit.suite-probe "decl:lint" 2>/dev/null
  local probe_back; probe_back=$(git -C "$R4" config --get repokit.suite-probe 2>/dev/null || true)
  if [ "$probe_back" = "decl:lint" ]; then
    python3 -c "
import sys; sys.path.insert(0, '$T/tools')
import defaults_offer as d
d.add_declines('$R4', ['decl:lint'])
assert 'decl:lint' in d.read_declines('$R4'), 'decline lost'
d.remove_declines('$R4', ['decl:lint'])
assert 'decl:lint' not in d.read_declines('$R4'), 'decline stuck'
print('round-trip ok')" >"$OUT" 2>&1
    expect_rc 0 "defaults: declines round-trip through git config" $?
    expect_grep "defaults: decline round-trip verified" "$OUT" "round-trip ok"
  else
    skip "defaults: decline cases — the sandbox git shim strips repokit.* config keys on read"
  fi

  # The prompt flow itself, through real pushes under a
  # pty: CI-genuine. In this sandbox the shim hides planted
  # hooks, so probe the way the preface cases do.
  local RP="$WORK/r-defp"
  new_repo "$RP" "$T"
  git -C "$RP" rev-parse --git-common-dir >/dev/null 2>&1
  if grep -q "repo-tooling" "$RP/.git/hooks/pre-push" 2>/dev/null && command -v npm >/dev/null 2>&1; then
    printf '{\n  "name": "x",\n  "scripts": {"lint": "true"}\n}\n' > "$RP/package.json"
    echo clean > "$RP/a.txt"; commit "$RP" init
    push_pty "$RP" 'y
'; local arc=$?
    expect_rc 0 "defaults: push with an accepted adoption succeeds" $arc
    expect_grep "defaults: accepted adoption is written at push time" "$RP/repo-kit.toml" 'lint = "npm run lint"'
    expect_grep "defaults: accepted adoption re-runs the tier" "$OUT" "re-running the repo's declared checks"
    expect_grep "defaults: adoption report says the toml is not part of the push" "$OUT" "not part of this push"
    # Decline, then be left alone: the second push must not
    # ask again.
    local RQ="$WORK/r-defq"
    new_repo "$RQ" "$T"
    printf '{\n  "name": "x",\n  "scripts": {"lint": "true"}\n}\n' > "$RQ/package.json"
    echo clean > "$RQ/a.txt"; commit "$RQ" init
    push_pty "$RQ" 'n
'; local drc=$?
    expect_rc 0 "defaults: push with a declined adoption succeeds" $drc
    expect_grep "defaults: the first push asked" "$OUT" "Add it now?"
    [ ! -e "$RQ/repo-kit.toml" ] && ok "defaults: a declined adoption writes nothing" || bad "defaults: a declined adoption writes nothing"
    echo more > "$RQ/b.txt"; commit "$RQ" second
    push_pty "$RQ" ''; local drc2=$?
    expect_rc 0 "defaults: the next push succeeds" $drc2
    expect_no_grep "defaults: a declined item is not re-prompted" "$OUT" "Add it now?"
    # An accepted adoption whose checks fail blocks the
    # push — the re-run's verdict is the push's verdict.
    local RR="$WORK/r-defr"
    new_repo "$RR" "$T"
    printf '{\n  "name": "x",\n  "scripts": {"lint": "false"}\n}\n' > "$RR/package.json"
    echo clean > "$RR/a.txt"; commit "$RR" init
    push_pty "$RR" 'y
'; local frc=$?
    expect_rc 1 "defaults: an accepted adoption with failing checks blocks the push" $frc
    expect_grep "defaults: the blocking re-run says why" "$OUT" "newly added checks FAILED"
  else
    skip "defaults: push-prompt cases (accept / decline-sticks / failing re-run) — the sandbox hid the planted hook or npm is absent"
  fi

  # Coverage wiring (ns-29 amendment, 2026-12-07): every
  # set's test command writes the report the complexity
  # tier joins against. Fresh sets emit the coverage
  # commands + pins; a pre-amendment set is upgraded
  # additively, by exact-match provenance (the marker
  # records the set; the segment/script is the offer's
  # own legacy text); a user's own script or command
  # variant is never rewritten.
  local RJ="$WORK/r-defjs"
  git init -q -b main "$RJ"; git -C "$RJ" config user.email t@t; git -C "$RJ" config user.name t
  RK setup "$RJ" --tooling "$T" --lang javascript >"$OUT" 2>&1
  expect_rc 0 "defaults: javascript set installs (coverage)" $?
  expect_grep "defaults: js test script is the coverage form" "$RJ/package.json" 'vitest run --coverage --coverage.provider=v8 --coverage.reporter=json --coverage.reporter=lcov'
  expect_grep "defaults: js pins vitest" "$RJ/package.json" '"vitest": "5.1.2"'
  expect_grep "defaults: js pins the v8 coverage provider in lockstep" "$RJ/package.json" '"@vitest/coverage-v8": "5.1.2"'
  expect_grep "defaults: js toml pointer unchanged by the amendment" "$RJ/repo-kit.toml" 'test = "npm test"'
  local RG2="$WORK/r-defgo2"
  git init -q -b main "$RG2"; git -C "$RG2" config user.email t@t; git -C "$RG2" config user.name t
  RK setup "$RG2" --tooling "$T" --lang go >"$OUT" 2>&1
  expect_rc 0 "defaults: go set installs (coverage)" $?
  expect_grep "defaults: go test piece is the coverprofile form" "$RG2/repo-kit.toml" 'test = "go test -covermode=count -coverprofile=coverage.out ./..."'
  local RRU="$WORK/r-defru"
  git init -q -b main "$RRU"; git -C "$RRU" config user.email t@t; git -C "$RRU" config user.name t
  RK setup "$RRU" --tooling "$T" --lang rust >"$OUT" 2>&1
  expect_rc 0 "defaults: rust set installs (coverage)" $?
  expect_grep "defaults: rust test piece is the llvm-cov form" "$RRU/repo-kit.toml" 'test = "cargo llvm-cov --lcov --output-path lcov.info"'
  expect_grep "defaults: rust closing names the llvm-tools-preview component" "$OUT" "rustup component add llvm-tools-preview"
  expect_grep "defaults: testing guidelines tell the coverage story" "$RJ/tests/TESTING.md" "## Coverage — a report, not a target"

  # Pre-amendment Python: rewind the installed artifacts
  # to their pre-coverage shape, re-run, and the set is
  # upgraded in place — then idempotent.
  local RU="$WORK/r-defup"
  git init -q -b main "$RU"; git -C "$RU" config user.email t@t; git -C "$RU" config user.name t
  RK setup "$RU" --tooling "$T" --lang python >/dev/null 2>&1
  python3 - "$RU" <<'PYEOF'
import re, sys
root = sys.argv[1]
path = root + "/repo-kit.toml"
text = open(path).read()
text = re.sub(r'^test = ".*"$', 'test = "python3 -m pytest"',
              text, flags=re.M)
open(path, "w").write(text)
path = root + "/requirements-dev.txt"
text = open(path).read()
text = "".join(ln for ln in text.splitlines(keepends=True)
               if not ln.startswith("pytest-cov"))
open(path, "w").write(text)
PYEOF
  RK setup "$RU" --tooling "$T" --lang python >"$OUT" 2>&1
  expect_rc 0 "defaults: pre-amendment python re-run exits 0" $?
  expect_grep "defaults: pre-amendment python piece upgraded in place" "$RU/repo-kit.toml" 'test = "python3 -m pytest --cov --cov-report=lcov:lcov.info"'
  expect_no_grep "defaults: the upgrade does not stack a second piece" "$RU/repo-kit.toml" '&&'
  expect_grep "defaults: requirements-dev gains the pytest-cov pin" "$RU/requirements-dev.txt" "pytest-cov==7.1.0"
  expect_grep "defaults: requirements-dev keeps the ruff pin" "$RU/requirements-dev.txt" "ruff==0.17.6"
  cp "$RU/repo-kit.toml" "$WORK/up.toml"; cp "$RU/requirements-dev.txt" "$WORK/up.req"
  RK setup "$RU" --tooling "$T" --lang python >"$OUT" 2>&1
  cmp -s "$WORK/up.toml" "$RU/repo-kit.toml" && ok "defaults: upgraded python set is idempotent (toml)" || bad "defaults: upgraded python set is idempotent (toml)"
  cmp -s "$WORK/up.req" "$RU/requirements-dev.txt" && ok "defaults: upgraded python set is idempotent (pins)" || bad "defaults: upgraded python set is idempotent (pins)"

  # Pre-amendment Go / Rust: the same exact-segment swap.
  local RGU="$WORK/r-defgup"
  git init -q -b main "$RGU"; git -C "$RGU" config user.email t@t; git -C "$RGU" config user.name t
  printf '# repo-kit-defaults: go\ntest = "go test ./..."\n' > "$RGU/repo-kit.toml"
  RK setup "$RGU" --tooling "$T" --lang go >"$OUT" 2>&1
  expect_rc 0 "defaults: pre-amendment go re-run exits 0" $?
  expect_grep "defaults: pre-amendment go piece upgraded in place" "$RGU/repo-kit.toml" 'test = "go test -covermode=count -coverprofile=coverage.out ./..."'
  expect_no_grep "defaults: go upgrade does not stack a second piece" "$RGU/repo-kit.toml" '&&'
  local RRP="$WORK/r-defrup"
  git init -q -b main "$RRP"; git -C "$RRP" config user.email t@t; git -C "$RRP" config user.name t
  printf '# repo-kit-defaults: rust\ntest = "cargo test"\n' > "$RRP/repo-kit.toml"
  RK setup "$RRP" --tooling "$T" --lang rust >"$OUT" 2>&1
  expect_rc 0 "defaults: pre-amendment rust re-run exits 0" $?
  expect_grep "defaults: pre-amendment rust piece upgraded in place" "$RRP/repo-kit.toml" 'test = "cargo llvm-cov --lcov --output-path lcov.info"'
  expect_no_grep "defaults: rust upgrade does not stack a second piece" "$RRP/repo-kit.toml" '&&'

  # Pre-amendment JavaScript: the offer's own legacy
  # script is upgraded; the provider pin lands with it.
  local RJU="$WORK/r-defjup"
  git init -q -b main "$RJU"; git -C "$RJU" config user.email t@t; git -C "$RJU" config user.name t
  printf '{\n  "name": "x",\n  "scripts": {"test": "vitest run"},\n  "devDependencies": {"vitest": "5.1.2"}\n}\n' > "$RJU/package.json"
  printf '# repo-kit-defaults: javascript\ntest = "npm test"\n' > "$RJU/repo-kit.toml"
  RK setup "$RJU" --tooling "$T" --lang javascript >"$OUT" 2>&1
  expect_rc 0 "defaults: pre-amendment js re-run exits 0" $?
  expect_grep "defaults: pre-amendment js script upgraded to the coverage form" "$RJU/package.json" 'vitest run --coverage --coverage.provider=v8'
  expect_grep "defaults: js upgrade pins the coverage provider" "$RJU/package.json" '"@vitest/coverage-v8": "5.1.2"'

  # User-authored, preserved: a custom JS test script is
  # untouched, gains no coverage devDependency, and the
  # closing note names the exact command to add by hand.
  local RJX="$WORK/r-defjx"
  git init -q -b main "$RJX"; git -C "$RJX" config user.email t@t; git -C "$RJX" config user.name t
  printf '{\n  "name": "x",\n  "scripts": {"test": "node --test test/"}\n}\n' > "$RJX/package.json"
  printf '# repo-kit-defaults: javascript\ntest = "npm test"\n' > "$RJX/repo-kit.toml"
  RK setup "$RJX" --tooling "$T" --lang javascript >"$OUT" 2>&1
  expect_rc 0 "defaults: user-script js re-run exits 0" $?
  expect_grep "defaults: user js test script preserved verbatim" "$RJX/package.json" '"test": "node --test test/"'
  expect_no_grep "defaults: a kept user script gains no coverage devDependency" "$RJX/package.json" '@vitest/coverage-v8'
  expect_grep "defaults: closing note names the coverage command for a kept script" "$OUT" '--coverage.provider=v8'

  # User-authored, preserved: a pytest invocation with
  # the user's own flags is not the legacy piece — the
  # upgrade leaves its segment byte-identical (the set's
  # piece composes alongside, the standing additive
  # rule), and a user's own pyproject.toml is kept.
  local RPX="$WORK/r-defpx"
  git init -q -b main "$RPX"; git -C "$RPX" config user.email t@t; git -C "$RPX" config user.name t
  printf '# repo-kit-defaults: python\ntest = "python3 -m pytest -q"\n' > "$RPX/repo-kit.toml"
  printf '# mine — hands off\n[project]\nname = "mine"\n' > "$RPX/pyproject.toml"
  cp "$RPX/pyproject.toml" "$WORK/px.pyproject"
  RK setup "$RPX" --tooling "$T" --lang python >"$OUT" 2>&1
  expect_rc 0 "defaults: user-variant python re-run exits 0" $?
  expect_grep "defaults: user-variant pytest segment survives verbatim" "$RPX/repo-kit.toml" 'python3 -m pytest -q && python3 -m pytest --cov'
  cmp -s "$WORK/px.pyproject" "$RPX/pyproject.toml" && ok "defaults: user pyproject.toml kept byte-identical" || bad "defaults: user pyproject.toml kept byte-identical"
  expect_grep "defaults: pins land beside a user pyproject" "$RPX/requirements-dev.txt" "pytest-cov==7.1.0"

  # Python end-to-end: the declared test run generates
  # lcov.info, and the complexity tier's join flips from
  # NO COVERAGE DATA to the attention list. Probed: needs
  # the real lizard binary and pytest-cov importable by
  # this python3 (the environment installs, like the
  # tier-green case above).
  if command -v lizard >/dev/null 2>&1 && python3 -c "import pytest_cov" >/dev/null 2>&1; then
    local RE="$WORK/r-defe2e"
    git init -q -b main "$RE"; git -C "$RE" config user.email t@t; git -C "$RE" config user.name t
    RK setup "$RE" --tooling "$T" --lang python >/dev/null 2>&1
    python3 - "$RE" <<'PYEOF'
import os, sys
root = sys.argv[1]
lines = ["def monster(x):", "    total = 0",
         "    if x == 0:", "        total += 0"]
for i in range(1, 18):
    lines.append(f"    elif x == {i}:")
    lines.append(f"        total += {i}")
lines.append("    return total")
open(os.path.join(root, "mod.py"), "w").write(
    "\n".join(lines) + "\n")
open(os.path.join(root, "tests", "test_mod.py"), "w").write(
    "from mod import monster\n\n\n"
    "def test_monster_zero():\n"
    "    assert monster(0) == 0\n")
PYEOF
    git -C "$RE" add -A; git -C "$RE" commit -qm "feat: base"
    sed -i 's/        total += 1$/        total += 101/' "$RE/mod.py"
    git -C "$RE" add -A; git -C "$RE" commit -qm "feat: touch monster"
    python3 "$SRC/tools/complexity_check.py" --repo "$RE" --range "HEAD~1..HEAD" >"$OUT" 2>&1
    expect_grep "defaults e2e: without a report the tier says NO COVERAGE DATA" "$OUT" "NO COVERAGE DATA"
    (cd "$RE" && python3 -m pytest --cov --cov-report=lcov:lcov.info -q >/dev/null 2>&1)
    [ -f "$RE/lcov.info" ] && ok "defaults e2e: the declared test command writes lcov.info" || bad "defaults e2e: the declared test command writes lcov.info"
    python3 "$SRC/tools/complexity_check.py" --repo "$RE" --range "HEAD~1..HEAD" >"$OUT" 2>&1
    expect_grep "defaults e2e: the tier consumes the generated report" "$OUT" "coverage data: lcov.info (LCOV)"
    expect_grep "defaults e2e: the monster lands on the attention list" "$OUT" "attention: mod.py"
  else
    skip "defaults e2e: python coverage end-to-end — lizard or pytest-cov unavailable to this python3"
  fi
}

section_osv() {
  # The OSV-Scanner tier (ns-26b, v0.5 build item 2): the
  # lockfiles at the range tip, extracted from blobs and
  # matched against the live OSV database by the pinned
  # scanner. Findings fail the check. The positive cases
  # need the real binary AND the live database: they run
  # where a canary scan of the clean fixture succeeds and
  # self-skip otherwise (the shellcheck pattern — the
  # binary is an environment install, pinned in
  # tools/dependencies.txt and installed by self-gate's
  # tests job). The clean fixture is clean BY CONSTRUCTION
  # — a first-party package name that has no OSV entries,
  # like the private packages real lockfiles carry: any
  # real package can gain an advisory tomorrow (lodash
  # 4.17.21, the "fixed" release for years, has entries
  # now), so a real-package clean fixture would rot with
  # the database. The vulnerable fixture pins lodash
  # 4.17.15 and asserts GHSA-p6mc-m468-83gw (CVE-2020-8203,
  # recorded in 2020 — as settled as the live DB gets).
  local T="$WORK/t-osv"
  new_tooling "$T"
  local ENG="$SRC/tools/osv_check.py"
  local WRAP="$SRC/tools/checks/60-osv-scanner.sh"
  local RC="$WORK/r-osv-clean" RV="$WORK/r-osv-vuln" \
        RN="$WORK/r-osv-none" RI="$WORK/r-osv-ign" \
        RR="$WORK/r-osv-req"
  git init -q -b main "$RC"; git -C "$RC" config user.email t@t; git -C "$RC" config user.name t
  cat > "$RC/package-lock.json" <<'EOF'
{
  "name": "fixture",
  "version": "1.0.0",
  "lockfileVersion": 3,
  "requires": true,
  "packages": {
    "": {"name": "fixture", "version": "1.0.0", "dependencies": {"repokit-private-fixture": "1.0.0"}},
    "node_modules/repokit-private-fixture": {"version": "1.0.0"}
  }
}
EOF
  git -C "$RC" add -A; git -C "$RC" commit -qm "feat: clean lockfile fixture"
  new_repo "$RV" "$T"
  cat > "$RV/package-lock.json" <<'EOF'
{
  "name": "fixture",
  "version": "1.0.0",
  "lockfileVersion": 3,
  "requires": true,
  "packages": {
    "": {"name": "fixture", "version": "1.0.0", "dependencies": {"lodash": "4.17.15"}},
    "node_modules/lodash": {"version": "4.17.15", "resolved": "https://registry.npmjs.org/lodash/-/lodash-4.17.15.tgz", "integrity": "sha512-8xOcRHvCjnocdS5cpwXQXVzmmh5e5+saE2QGoeQmbKmRS6J3VQppPOIt0MnmE+TE4c8tby+2hfwHNcHJ59JeoU=="}
  }
}
EOF
  commit "$RV" "feat: vulnerable lockfile fixture"
  git init -q -b main "$RN"; git -C "$RN" config user.email t@t; git -C "$RN" config user.name t
  echo hello > "$RN/a.txt"; git -C "$RN" add -A; git -C "$RN" commit -qm "feat: no lockfiles"
  git init -q -b main "$RI"; git -C "$RI" config user.email t@t; git -C "$RI" config user.name t
  cp "$RV/package-lock.json" "$RI/package-lock.json"
  python3 - "$RI/osv-scanner.toml" <<'PYEOF'
import sys
ids = ["GHSA-29mw-wpgm-hmr9", "GHSA-35jh-r3h4-6jhm",
       "GHSA-p6mc-m468-83gw", "GHSA-r5fr-rjxr-66jc",
       "GHSA-xxjr-mmjv-4gpg"]
with open(sys.argv[1], "w") as fh:
    for i in ids:
        fh.write(f'[[IgnoredVulns]]\nid = "{i}"\n'
                 'reason = "suite fixture"\n')
PYEOF
  git -C "$RI" add -A; git -C "$RI" commit -qm "feat: vulnerable lockfile, repo-ignored"
  git init -q -b main "$RR"; git -C "$RR" config user.email t@t; git -C "$RR" config user.name t
  printf 'requests==2.19.1\n' > "$RR/requirements.txt"
  git -C "$RR" add -A; git -C "$RR" commit -qm "feat: vulnerable requirements fixture"

  # Applicability first (binary-independent): enumeration
  # counts the tip's lockfiles, and a repo with none is a
  # quiet pass through the wrapper even with no scanner
  # anywhere on PATH.
  python3 "$ENG" --repo "$RN" --range HEAD --list >"$OUT" 2>&1
  expect_rc 0 "osv: listing a lockfile-free repo exits 0" $?
  expect_grep "osv: a lockfile-free repo counts zero" "$OUT" "^0$"
  python3 "$ENG" --repo "$RV" --range HEAD --list >"$OUT" 2>&1
  expect_grep "osv: the vulnerable repo counts one lockfile" "$OUT" "^1$"
  ( cd "$RN" && "$WRAP" "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "osv: wrapper passes quietly with no lockfiles" $?
  expect_grep "osv: wrapper names the empty scan set" "$OUT" "no dependency lockfiles in range"

  # Registration: the friendly name resolves, the listing
  # shows the tier, a near-miss name is refused.
  RK checks "$RV" >"$OUT" 2>&1
  expect_rc 0 "osv: checks listing exits 0" $?
  expect_grep "osv: checks listing shows the tier enabled" "$OUT" "osv-scanner: enabled"
  RK checks "$RV" --off osv >"$OUT" 2>&1
  expect_rc 1 "osv: a near-miss check name is refused" $?
  expect_grep "osv: the refusal names the unknown check" "$OUT" "unknown check 'osv'"

  # The live probe: the canary is the clean fixture's own
  # scan. Binary absent, or a canary that does not come
  # back clean (no route to the database from here), skips
  # the positive cases — they are genuine where self-gate
  # runs them, with the pinned binary installed.
  local HAVE_OSV=0 OSV_LIVE=0
  command -v osv-scanner >/dev/null 2>&1 && HAVE_OSV=1
  if [ "$HAVE_OSV" -eq 1 ]; then
    python3 "$ENG" --repo "$RC" --range HEAD >"$WORK/osv-canary.out" 2>&1 && OSV_LIVE=1
  fi
  if [ "$OSV_LIVE" -eq 1 ]; then
    cp "$WORK/osv-canary.out" "$OUT"
    expect_grep "osv: the clean fixture reports no known vulnerabilities" "$OUT" "no known vulnerabilities"
    expect_grep "osv: the clean report counts the scanned lockfiles" "$OUT" "scanned 1 lockfile(s)"
    python3 "$ENG" --repo "$RV" --range HEAD >"$OUT" 2>&1
    expect_rc 1 "osv: a vulnerable lockfile fails the check" $?
    expect_grep "osv: the finding names the package and version" "$OUT" "lodash 4.17.15 (npm) in package-lock.json"
    expect_grep "osv: the finding carries its OSV id" "$OUT" "GHSA-p6mc-m468-83gw"
    expect_grep "osv: the findings close with the failing summary" "$OUT" "this check fails"
    python3 "$ENG" --repo "$RR" --range HEAD >"$OUT" 2>&1
    expect_rc 1 "osv: a vulnerable requirements file fails the check" $?
    expect_grep "osv: the requirements finding names the package" "$OUT" "requests 2.19.1 (PyPI) in requirements.txt"
    expect_grep "osv: the requirements finding carries its OSV id" "$OUT" "PYSEC-2018-28"
    ( cd "$RV" && "$WRAP" "HEAD" ) >"$OUT" 2>&1
    expect_rc 1 "osv: the wrapper fails on the vulnerable fixture" $?
    expect_grep "osv: the wrapper surfaces the finding" "$OUT" "GHSA-p6mc-m468-83gw"
    # Personal mode honours the repo's own config (the
    # ignores beside the lockfile); agent mode does not —
    # the same fixture repo, the fixture tooling's engine
    # with the marker planted, runs on the supervisor
    # config and the findings return. The pair is the
    # discrimination for the --config wiring.
    python3 "$ENG" --repo "$RI" --range HEAD >"$OUT" 2>&1
    expect_rc 0 "osv: personal mode honours the repo's ignores" $?
    expect_grep "osv: the ignored fixture scans clean in personal mode" "$OUT" "no known vulnerabilities"
    touch "$T/hooks/enforced.marker"
    python3 "$T/tools/osv_check.py" --repo "$RI" --range HEAD >"$OUT" 2>&1
    expect_rc 1 "osv: agent mode does not honour the repo's ignores" $?
    expect_grep "osv: agent mode reports the suppressed finding" "$OUT" "GHSA-p6mc-m468-83gw"
    rm -f "$T/hooks/enforced.marker"
  else
    skip "osv: live-database cases (clean / vulnerable / requirements / wrapper / personal-vs-agent config) — osv-scanner absent or the OSV database unreachable from here"
  fi

  # Missing binary (a PATH with no osv-scanner on it):
  # with lockfiles present it is a coverage gap — failing
  # closed with no terminal, accepted only by the explicit
  # one-push opt-in — and NEVER a pass. With no lockfiles
  # the applicability rule still wins: quiet pass.
  local NOBIN="$WORK/osv-nobin"; mkdir -p "$NOBIN"
  ( cd "$RV" && setsid env PATH="$NOBIN:/usr/bin:/bin" "$WRAP" "HEAD" ) >"$OUT" 2>&1
  expect_rc 1 "osv: missing binary with lockfiles fails closed (coverage gap)" $?
  expect_grep "osv: the gap names the missing scanner" "$OUT" "osv-scanner is not installed"
  expect_grep "osv: the gap says it is failing closed" "$OUT" "failing closed"
  ( cd "$RV" && setsid env PATH="$NOBIN:/usr/bin:/bin" REPOKIT_ALLOW_COVERAGE_GAPS=1 "$WRAP" "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "osv: the one-push gap opt-in proceeds" $?
  expect_grep "osv: the opt-in is reported as an accepted skip" "$OUT" "accepted for this push via REPOKIT_ALLOW_COVERAGE_GAPS"
  ( cd "$RN" && setsid env PATH="$NOBIN:/usr/bin:/bin" "$WRAP" "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "osv: missing binary is silent when there is nothing to scan" $?
  expect_grep "osv: the nothing-to-scan line still prints" "$OUT" "no dependency lockfiles in range"
  expect_no_grep "osv: no gap is raised for an empty scan set" "$OUT" "coverage gap"
  # Agent mode: a missing binary fails closed outright —
  # the gap helper is never consulted.
  ( cd "$RV" && setsid env PATH="$NOBIN:/usr/bin:/bin" REPOKIT_AGENT_MODE=1 "$T/tools/checks/60-osv-scanner.sh" "HEAD" ) >"$OUT" 2>&1
  expect_rc 1 "osv: agent mode with a missing binary fails closed" $?
  expect_grep "osv: the agent-mode failure names the supervisor's duty" "$OUT" "the supervisor must install"
  expect_no_grep "osv: agent mode never routes through the gap helper" "$OUT" "coverage gap"

  # Disabled via the standard --off mechanism: the CLI
  # round-trip and the dispatcher's skip line. The
  # round-trip rides on git config, which this sandbox's
  # git shim strips for repokit.* keys — probe first (the
  # defaults section's pattern); the hook half also needs
  # the planted hook to survive, probed the same way.
  git -C "$RV" config repokit.suite-probe "osv" 2>/dev/null
  local probe_back; probe_back=$(git -C "$RV" config --get repokit.suite-probe 2>/dev/null || true)
  git -C "$RV" rev-parse --git-common-dir >/dev/null 2>&1
  if [ "$probe_back" = "osv" ] && grep -q "repo-tooling" "$RV/.git/hooks/pre-push" 2>/dev/null; then
    RK checks "$RV" --off osv-scanner >"$OUT" 2>&1
    expect_rc 0 "osv: --off exits 0" $?
    RK checks "$RV" >"$OUT" 2>&1
    expect_grep "osv: the listing shows the tier disabled" "$OUT" "osv-scanner: DISABLED"
    local tip zeros=0000000000000000000000000000000000000000
    tip=$(git -C "$RV" rev-parse HEAD)
    ( cd "$RV" && printf 'refs/heads/main %s refs/heads/main %s\n' "$tip" "$zeros" | ./.git/hooks/pre-push origin "$RV-remote.git" ) >"$OUT" 2>&1
    expect_rc 0 "osv: a push with the tier disabled succeeds" $?
    expect_grep "osv: the dispatcher reports the disabled skip" "$OUT" "check skipped (disabled in this repo): 60-osv-scanner.sh"
    RK checks "$RV" --on osv-scanner >"$OUT" 2>&1
    expect_rc 0 "osv: --on re-enables the tier" $?
  else
    skip "osv: --off cases (CLI round-trip + dispatcher skip) — the sandbox git shim strips repokit.* config or hid the planted hook"
  fi
}

section_duplication() {
  # The duplication tier (ns-29 v0.5 build item 3): jscpd
  # over the code files at the range tip's tree, REPORT-FIRST
  # — findings never fail the check in v0.5, however heavy;
  # only the tier failing to RUN fails (a scanner that
  # cannot complete, or a missing binary outside the
  # coverage-gap decision). jscpd is fully offline, so the
  # positive cases need only the real binary on PATH (an
  # environment install, pinned in tools/dependencies.txt
  # and installed by self-gate's tests job) and self-skip
  # without it. The duplicated fixture is the same 17-line
  # block in three files; the clean fixture is two files of
  # unrelated logic, each comfortably over the tool's
  # detection floor, sharing no 50-token run.
  local T="$WORK/t-dup"
  new_tooling "$T"
  local ENG="$SRC/tools/duplication_check.py"
  local WRAP="$SRC/tools/checks/70-duplication.sh"
  local RD="$WORK/r-dup-heavy" RC="$WORK/r-dup-clean" \
        RN="$WORK/r-dup-none" RI="$WORK/r-dup-ign"
  new_repo "$RD" "$T"
  python3 - "$RD" <<'PYEOF'
import os, sys
root = sys.argv[1]
shared = "\n".join([
    "def compute_invoice(items, tax_rate, discount):",
    "    subtotal = 0",
    "    for item in items:",
    "        line = item.price * item.quantity",
    "        subtotal += line",
    "    taxed = subtotal * (1 + tax_rate)",
    "    final = taxed - discount",
    "    if final < 0:",
    "        final = 0",
    "    receipt = {",
    "        'subtotal': subtotal,",
    "        'taxed': taxed,",
    "        'final': final,",
    "    }",
    "    return receipt",
])
open(os.path.join(root, "a.py"), "w").write(
    shared + "\n\ndef only_a():\n    return 'a'\n")
open(os.path.join(root, "b.py"), "w").write(
    shared + "\n\ndef only_b():\n    return 'b'\n")
os.makedirs(os.path.join(root, "sub"))
open(os.path.join(root, "sub", "c.py"), "w").write(
    shared + "\n\ndef only_c():\n    return 'c'\n")
PYEOF
  git -C "$RD" add -A; git -C "$RD" commit -qm "feat: duplicated fixture"
  git init -q -b main "$RC"; git -C "$RC" config user.email t@t; git -C "$RC" config user.name t
  cat > "$RC/clean1.py" <<'EOF'
def render_banner(title, width):
    border = "=" * width
    middle = title.center(width)
    return "\n".join([border, middle, border])


def slugify(text):
    lowered = text.lower()
    pieces = []
    current = ""
    for ch in lowered:
        if ch.isalnum():
            current += ch
        elif current:
            pieces.append(current)
            current = ""
    if current:
        pieces.append(current)
    return "-".join(pieces)


def truncate(text, limit):
    if len(text) <= limit:
        return text
    return text[: limit - 3] + "..."
EOF
  cat > "$RC/clean2.py" <<'EOF'
DAYS_IN_MONTH = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]


def is_leap(year):
    if year % 400 == 0:
        return True
    if year % 100 == 0:
        return False
    return year % 4 == 0


def days_in(year, month):
    if month == 2 and is_leap(year):
        return 29
    return DAYS_IN_MONTH[month - 1]


def add_days(year, month, day, count):
    remaining = count
    while remaining > 0:
        room = days_in(year, month) - day
        if remaining <= room:
            day += remaining
            remaining = 0
        else:
            remaining -= room + 1
            day = 1
            month += 1
            if month > 12:
                month = 1
                year += 1
    return year, month, day
EOF
  git -C "$RC" add -A; git -C "$RC" commit -qm "feat: clean fixture"
  git init -q -b main "$RN"; git -C "$RN" config user.email t@t; git -C "$RN" config user.name t
  echo "# notes" > "$RN/README.md"; echo "plain text" > "$RN/notes.txt"
  git -C "$RN" add -A; git -C "$RN" commit -qm "feat: no code files"
  git init -q -b main "$RI"; git -C "$RI" config user.email t@t; git -C "$RI" config user.name t
  cp "$RD/a.py" "$RD/b.py" "$RI/"
  printf '{ "minLines": 100 }' > "$RI/.jscpd.json"
  git -C "$RI" add -A; git -C "$RI" commit -qm "feat: duplicated, repo-configured away"

  # Applicability first (binary-independent): enumeration
  # counts the tip's code files, and a repo with none is a
  # quiet pass through the wrapper even with no scanner
  # anywhere on PATH.
  python3 "$ENG" --repo "$RN" --range HEAD --list >"$OUT" 2>&1
  expect_rc 0 "duplication: listing a code-free repo exits 0" $?
  expect_grep "duplication: a code-free repo counts zero" "$OUT" "^0$"
  python3 "$ENG" --repo "$RD" --range HEAD --list >"$OUT" 2>&1
  expect_grep "duplication: the duplicated repo counts three code files" "$OUT" "^3$"
  ( cd "$RN" && "$WRAP" "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "duplication: wrapper passes quietly with no code files" $?
  expect_grep "duplication: wrapper names the empty scan set" "$OUT" "no code files in range"

  # Registration: the friendly name resolves, the listing
  # shows the tier, a near-miss name is refused.
  RK checks "$RD" >"$OUT" 2>&1
  expect_rc 0 "duplication: checks listing exits 0" $?
  expect_grep "duplication: checks listing shows the tier enabled" "$OUT" "duplication: enabled"
  RK checks "$RD" --off dup >"$OUT" 2>&1
  expect_rc 1 "duplication: a near-miss check name is refused" $?
  expect_grep "duplication: the refusal names the unknown check" "$OUT" "unknown check 'dup'"

  # The live cases: the binary's presence is the only gate
  # (jscpd is offline; there is no database to canary).
  local HAVE_JSCPD=0
  command -v jscpd >/dev/null 2>&1 && HAVE_JSCPD=1
  if [ "$HAVE_JSCPD" -eq 1 ]; then
    python3 "$ENG" --repo "$RD" --range HEAD >"$OUT" 2>&1
    expect_rc 0 "duplication: heavy duplication still exits 0 (report-first)" $?
    expect_grep "duplication: the clone names both files and their lines" "$OUT" "a.py:1-17 duplicates b.py:1-17"
    expect_grep "duplication: the clone in the subdirectory is named too" "$OUT" "sub/c.py"
    expect_grep "duplication: the clone carries its size" "$OUT" "(17 lines, 72 tokens)"
    expect_grep "duplication: the summary reports a duplication figure" "$OUT" "duplicated line(s) of"
    expect_grep "duplication: the summary states the report-only semantics" "$OUT" "does not stop the push"
    python3 "$ENG" --repo "$RC" --range HEAD >"$OUT" 2>&1
    expect_rc 0 "duplication: the clean fixture exits 0" $?
    expect_grep "duplication: the clean fixture reports no duplicated code" "$OUT" "no duplicated code found"
    expect_grep "duplication: the clean report counts the scanned files" "$OUT" "scanned 2 code file(s)"
    ( cd "$RD" && "$WRAP" "HEAD" ) >"$OUT" 2>&1
    expect_rc 0 "duplication: the wrapper never fails on findings" $?
    expect_grep "duplication: the wrapper surfaces the clone" "$OUT" "duplicates b.py:1-17"
    # Personal mode honours the repo's own committed config
    # (minLines 100 swallows the clone); agent mode does
    # not — the same fixture repo, the fixture tooling's
    # engine with the marker planted, runs on the
    # supervisor config and the clone returns. The pair is
    # the discrimination for the --config wiring.
    python3 "$ENG" --repo "$RI" --range HEAD >"$OUT" 2>&1
    expect_rc 0 "duplication: personal mode honours the repo's config" $?
    expect_no_grep "duplication: the configured-away clone is not reported personally" "$OUT" "duplicates"
    touch "$T/hooks/enforced.marker"
    python3 "$T/tools/duplication_check.py" --repo "$RI" --range HEAD >"$OUT" 2>&1
    expect_rc 0 "duplication: the agent-mode scan still exits 0 on findings" $?
    expect_grep "duplication: agent mode does not honour the repo's config" "$OUT" "a.py:1-17 duplicates b.py:1-17"
    rm -f "$T/hooks/enforced.marker"
  else
    skip "duplication: live cases (heavy / clean / wrapper / personal-vs-agent config) — jscpd absent from PATH"
  fi

  # Scanner errors are the tier failing to RUN, distinct
  # from findings: a crashing scanner and a silent one both
  # fail the engine closed, with the reason named.
  local STUB="$WORK/dup-stubbin"; mkdir -p "$STUB"
  printf '#!/bin/sh\necho "stub scanner exploded" >&2\nexit 1\n' > "$STUB/jscpd"; chmod +x "$STUB/jscpd"
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RD" --range HEAD ) >"$OUT" 2>&1
  expect_rc 1 "duplication: a crashing scanner fails the tier" $?
  expect_grep "duplication: the crash is reported as a failure to run" "$OUT" "FAILED TO RUN"
  expect_grep "duplication: the crash surfaces the scanner's own message" "$OUT" "stub scanner exploded"
  printf '#!/bin/sh\nexit 0\n' > "$STUB/jscpd"
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RD" --range HEAD ) >"$OUT" 2>&1
  expect_rc 1 "duplication: a scanner with no report fails the tier" $?
  expect_grep "duplication: the missing report is named" "$OUT" "its report could not be read"

  # Missing binary (a PATH with no jscpd on it): with code
  # files present it is a coverage gap — failing closed
  # with no terminal, accepted only by the explicit
  # one-push opt-in — and NEVER a pass. With no code files
  # the applicability rule still wins: quiet pass.
  local NOBIN="$WORK/dup-nobin"; mkdir -p "$NOBIN"
  ( cd "$RD" && setsid env PATH="$NOBIN:/usr/bin:/bin" "$WRAP" "HEAD" ) >"$OUT" 2>&1
  expect_rc 1 "duplication: missing binary with code files fails closed (coverage gap)" $?
  expect_grep "duplication: the gap names the missing scanner" "$OUT" "jscpd is not installed"
  expect_grep "duplication: the gap says it is failing closed" "$OUT" "failing closed"
  ( cd "$RD" && setsid env PATH="$NOBIN:/usr/bin:/bin" REPOKIT_ALLOW_COVERAGE_GAPS=1 "$WRAP" "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "duplication: the one-push gap opt-in proceeds" $?
  expect_grep "duplication: the opt-in is reported as an accepted skip" "$OUT" "accepted for this push via REPOKIT_ALLOW_COVERAGE_GAPS"
  ( cd "$RN" && setsid env PATH="$NOBIN:/usr/bin:/bin" "$WRAP" "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "duplication: missing binary is silent when there is nothing to scan" $?
  expect_grep "duplication: the nothing-to-scan line still prints" "$OUT" "no code files in range"
  expect_no_grep "duplication: no gap is raised for an empty scan set" "$OUT" "coverage gap"
  # Agent mode: a missing binary fails closed outright —
  # the gap helper is never consulted.
  ( cd "$RD" && setsid env PATH="$NOBIN:/usr/bin:/bin" REPOKIT_AGENT_MODE=1 "$T/tools/checks/70-duplication.sh" "HEAD" ) >"$OUT" 2>&1
  expect_rc 1 "duplication: agent mode with a missing binary fails closed" $?
  expect_grep "duplication: the agent-mode failure names the supervisor's duty" "$OUT" "the supervisor must install"
  expect_no_grep "duplication: agent mode never routes through the gap helper" "$OUT" "coverage gap"

  # Disabled via the standard --off mechanism: the CLI
  # round-trip and the dispatcher's skip line. The
  # round-trip rides on git config, which this sandbox's
  # git shim strips for repokit.* keys — probe first (the
  # osv section's pattern); the hook half also needs the
  # planted hook to survive, probed the same way.
  git -C "$RD" config repokit.suite-probe "duplication" 2>/dev/null
  local probe_back; probe_back=$(git -C "$RD" config --get repokit.suite-probe 2>/dev/null || true)
  git -C "$RD" rev-parse --git-common-dir >/dev/null 2>&1
  if [ "$probe_back" = "duplication" ] && grep -q "repo-tooling" "$RD/.git/hooks/pre-push" 2>/dev/null; then
    RK checks "$RD" --off duplication >"$OUT" 2>&1
    expect_rc 0 "duplication: --off exits 0" $?
    RK checks "$RD" >"$OUT" 2>&1
    expect_grep "duplication: the listing shows the tier disabled" "$OUT" "duplication: DISABLED"
    local tip zeros=0000000000000000000000000000000000000000
    tip=$(git -C "$RD" rev-parse HEAD)
    ( cd "$RD" && printf 'refs/heads/main %s refs/heads/main %s\n' "$tip" "$zeros" | ./.git/hooks/pre-push origin "$RD-remote.git" ) >"$OUT" 2>&1
    expect_rc 0 "duplication: a push with the tier disabled succeeds" $?
    expect_grep "duplication: the dispatcher reports the disabled skip" "$OUT" "check skipped (disabled in this repo): 70-duplication.sh"
    RK checks "$RD" --on duplication >"$OUT" 2>&1
    expect_rc 0 "duplication: --on re-enables the tier" $?
  else
    skip "duplication: --off cases (CLI round-trip + dispatcher skip) — the sandbox git shim strips repokit.* config or hid the planted hook"
  fi
}

section_complexity() {
  # The complexity tier (ns-21 as resolved; ns-29 v0.5 build
  # item 4): Lizard's per-function CCN over the functions the
  # range's added lines touch, joined with the project's own
  # coverage report (working tree) by file + line range —
  # REPORT-FIRST, no composite score. The fixture: mod.py
  # carries two CCN-19 monsters; the second commit modifies
  # a line inside ONE of them (touching it) and appends a
  # small covered function. The crafted LCOV leaves the
  # touched monster at 3-of-39 covered, so the attention
  # list must name it — and must NOT name its untouched twin
  # (scope), the covered newcomer (the join), or anything
  # when the join is mutated to fully-covered (the join
  # drives the verdict). Lizard is fully offline; the live
  # cases self-skip without the real binary on PATH.
  local T="$WORK/t-cx"
  new_tooling "$T"
  local ENG="$SRC/tools/complexity_check.py"
  local WRAP="$SRC/tools/checks/80-complexity.sh"
  local RA="$WORK/r-cx-heavy" RB="$WORK/r-cx-nocov" \
        RC="$WORK/r-cx-nofile" RD="$WORK/r-cx-istanbul" \
        RE="$WORK/r-cx-go" RF="$WORK/r-cx-jacoco" \
        RN="$WORK/r-cx-none"
  new_repo "$RA" "$T"
  python3 - "$RA" <<'PYEOF'
import os, sys
root = sys.argv[1]
def monster(name):
    lines = [f"def {name}(x):", "    total = 0"]
    for i in range(18):
        lines.append(f"    if x == {i}:")
        lines.append(f"        total += {i}")
    lines.append("    return total")
    return lines
src = monster("monster") + ["", ""] \
    + monster("untouched_monster") \
    + ["", "", "def helper(a, b):", "    return a + b"]
open(os.path.join(root, "mod.py"), "w").write(
    "\n".join(src) + "\n")
PYEOF
  git -C "$RA" add -A; git -C "$RA" commit -qm "feat: base"
  python3 - "$RA" <<'PYEOF'
import os, sys
path = os.path.join(sys.argv[1], "mod.py")
text = open(path).read()
assert text.count("        total += 1\n") == 2
text = text.replace("        total += 1\n",
                    "        total += 100\n", 1)
text += ("\ndef fresh(a, b):\n    if a > b:\n"
         "        return a\n    return b\n")
open(path, "w").write(text)

def write_lcov(root, monster_covered):
    lines = open(os.path.join(root, "mod.py")) \
        .read().splitlines()
    def span(name):
        start = next(i for i, line in enumerate(lines, 1)
                     if line.startswith(f"def {name}"))
        end = len(lines)
        for i in range(start + 1, len(lines) + 1):
            if lines[i - 1].startswith("def "):
                end = i - 1
                break
        return start, end
    ms, me = span("monster")
    hs, he = span("helper")
    fs, fe = span("fresh")
    da = []
    for n in range(1, len(lines) + 1):
        hits = 0
        if ms <= n <= me and (monster_covered or n - ms < 3):
            hits = 1
        if hs <= n <= he or fs <= n <= fe:
            hits = 1
        da.append(f"DA:{n},{hits}")
    open(os.path.join(root, "lcov.info"), "w").write(
        "TN:\nSF:mod.py\n" + "\n".join(da)
        + "\nend_of_record\n")
write_lcov(sys.argv[1], False)
PYEOF
  git -C "$RA" add mod.py; git -C "$RA" commit -qm "feat: touch monster, add fresh"
  # The sibling fixtures share RA's two commits: nocov drops
  # the report, nofile's report names a different file.
  cp -r "$RA" "$RB"; rm -f "$RB/lcov.info"
  cp -r "$RA" "$RC"
  printf 'TN:\nSF:other.py\nDA:1,1\nDA:2,1\nend_of_record\n' > "$RC/lcov.info"
  # Istanbul: a single-commit repo whose coverage-final.json
  # (absolute-path keys, the format's real shape) carries
  # the same hit pattern in its line map.
  git init -q -b main "$RD"; git -C "$RD" config user.email t@t; git -C "$RD" config user.name t
  cp "$RA/mod.py" "$RD/mod.py"
  git -C "$RD" add -A; git -C "$RD" commit -qm "feat: istanbul fixture"
  python3 - "$RD" <<'PYEOF'
import json, os, sys
root = sys.argv[1]
lines = open(os.path.join(root, "mod.py")).read().splitlines()
lmap = {}
for n in range(1, len(lines) + 1):
    lmap[str(n)] = 1 if n <= 3 or n >= 83 else 0
abspath = os.path.join(root, "mod.py")
doc = {abspath: {"path": abspath, "statementMap": {},
                 "s": {}, "branchMap": {}, "b": {},
                 "fnMap": {}, "f": {}, "l": lmap}}
os.makedirs(os.path.join(root, "coverage"))
open(os.path.join(root, "coverage",
                  "coverage-final.json"), "w") \
    .write(json.dumps(doc))
PYEOF
  # Go: a single-commit repo, a CCN-18 function, and a
  # cover profile in module-path vocabulary.
  git init -q -b main "$RE"; git -C "$RE" config user.email t@t; git -C "$RE" config user.name t
  python3 - "$RE" <<'PYEOF'
import os, sys
root = sys.argv[1]
ifs = "\n".join(
    f"\tif x == {i} {{\n\t\ttotal += {i + 1}\n\t}}"
    for i in range(17))
src = ("package main\n\nfunc Monster(x int) int {\n"
       "\ttotal := 0\n" + ifs + "\n\treturn total\n}\n")
open(os.path.join(root, "main.go"), "w").write(src)
rows = ["mode: set"]
for ln in range(1, len(src.splitlines()) + 1):
    cnt = 1 if ln <= 3 else 0
    rows.append(f"example.com/mod/main.go:{ln}.1,{ln}.99 1 {cnt}")
open(os.path.join(root, "coverage.out"), "w").write(
    "\n".join(rows) + "\n")
PYEOF
  git -C "$RE" add -A; git -C "$RE" commit -qm "feat: go fixture"
  # JaCoCo: a single-commit repo, a CCN-18 Java method, and
  # a jacoco.xml in package-relative vocabulary.
  git init -q -b main "$RF"; git -C "$RF" config user.email t@t; git -C "$RF" config user.name t
  python3 - "$RF" <<'PYEOF'
import os, sys
root = sys.argv[1]
ifs = "\n".join(
    f"        if (x == {i}) {{ total += {i}; }}"
    for i in range(17))
src = ("package com.x;\n\npublic class Calc {\n"
       "    public int monster(int x) {\n"
       "        int total = 0;\n" + ifs
       + "\n        return total;\n    }\n}\n")
dest = os.path.join(root, "src", "main", "java", "com", "x")
os.makedirs(dest)
open(os.path.join(dest, "Calc.java"), "w").write(src)
rows = []
for ln in range(1, len(src.splitlines()) + 1):
    ci = 3 if ln <= 3 else 0
    rows.append(f'<line nr="{ln}" mi="0" ci="{ci}" mb="0" cb="0"/>')
xml = ('<?xml version="1.0" encoding="UTF-8"?>\n'
       '<report name="x"><package name="com/x">'
       '<sourcefile name="Calc.java">' + "".join(rows)
       + '</sourcefile></package></report>')
open(os.path.join(root, "jacoco.xml"), "w").write(xml)
PYEOF
  git -C "$RF" add -A; git -C "$RF" commit -qm "feat: jacoco fixture"
  # A docs-only repo: nothing for the tier to measure.
  git init -q -b main "$RN"; git -C "$RN" config user.email t@t; git -C "$RN" config user.name t
  echo "# notes" > "$RN/README.md"
  git -C "$RN" add -A; git -C "$RN" commit -qm "docs: one"
  echo "# more notes" > "$RN/README.md"
  git -C "$RN" add -A; git -C "$RN" commit -qm "docs: two"

  # Applicability first (binary-independent): enumeration
  # counts the range's changed CODE files; a docs-only
  # range counts zero and the wrapper passes quietly.
  python3 "$ENG" --repo "$RA" --range "HEAD~1..HEAD" --list >"$OUT" 2>&1
  expect_rc 0 "complexity: listing a changed-code range exits 0" $?
  expect_grep "complexity: the changed-code range counts one file" "$OUT" "^1$"
  python3 "$ENG" --repo "$RN" --range "HEAD~1..HEAD" --list >"$OUT" 2>&1
  expect_grep "complexity: a docs-only range counts zero" "$OUT" "^0$"
  ( cd "$RN" && "$WRAP" "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "complexity: wrapper passes quietly with no changed code files" $?
  expect_grep "complexity: wrapper names the empty scan set" "$OUT" "no changed code files in range"

  # Registration: the friendly name resolves, the listing
  # shows the tier, a near-miss name is refused.
  RK checks "$RA" >"$OUT" 2>&1
  expect_rc 0 "complexity: checks listing exits 0" $?
  expect_grep "complexity: checks listing shows the tier enabled" "$OUT" "complexity: enabled"
  RK checks "$RA" --off complex >"$OUT" 2>&1
  expect_rc 1 "complexity: a near-miss check name is refused" $?
  expect_grep "complexity: the refusal names the unknown check" "$OUT" "unknown check 'complex'"

  # An unreadable range exits 2 — distinct from a failed
  # scan (1) and a rendered report (0).
  python3 "$ENG" --repo "$RA" --range "nope..HEAD" >"$OUT" 2>&1
  local range_rc=$?
  if [ "$range_rc" -eq 2 ]; then ok "complexity: an unreadable range exits 2"; else bad "complexity: an unreadable range exits 2 (rc=$range_rc)"; fi

  # The live cases: the binary's presence is the only gate
  # (lizard is offline; there is no database to canary).
  local HAVE_LIZARD=0
  command -v lizard >/dev/null 2>&1 && HAVE_LIZARD=1
  if [ "$HAVE_LIZARD" -eq 1 ]; then
    python3 "$ENG" --repo "$RA" --range "HEAD~1..HEAD" >"$OUT" 2>&1
    expect_rc 0 "complexity: findings still exit 0 (report-first)" $?
    expect_grep "complexity: the report names the coverage file it consumed" "$OUT" "coverage data: lcov.info (LCOV)"
    expect_grep "complexity: the attention list names the touched, complex, under-covered function" "$OUT" "attention: mod.py:1-39 monster( x ) — CCN 19, coverage 8% (3 of 39 lines)"
    expect_no_grep "complexity: the untouched twin is out of scope" "$OUT" "untouched_monster"
    expect_no_grep "complexity: the covered newcomer is not on the attention list" "$OUT" "attention: mod.py.*fresh"
    expect_grep "complexity: diff-cover reports the added lines" "$OUT" "diff-cover: mod.py: 5 of 6 added lines covered"
    expect_grep "complexity: the summary states the report-only semantics" "$OUT" "does not stop the push"
    expect_no_grep "complexity: no composite score is computed" "$OUT" "CRAP"
    ( cd "$RA" && "$WRAP" "HEAD~1..HEAD" ) >"$OUT" 2>&1
    expect_rc 0 "complexity: the wrapper never fails on findings" $?
    expect_grep "complexity: the wrapper surfaces the attention list" "$OUT" "attention: mod.py:1-39 monster"
    # The join drives the verdict: mutate the report so the
    # monster is fully covered and it leaves the list.
    python3 - "$RA" <<'PYEOF'
import os, sys
path = os.path.join(sys.argv[1], "lcov.info")
lines = []
for line in open(path).read().splitlines():
    if line.startswith("DA:"):
        n = int(line[3:].split(",")[0])
        if n <= 41:
            line = f"DA:{n},1"
    lines.append(line)
open(path, "w").write("\n".join(lines) + "\n")
PYEOF
    python3 "$ENG" --repo "$RA" --range "HEAD~1..HEAD" >"$OUT" 2>&1
    expect_rc 0 "complexity: the mutated-join run still exits 0" $?
    expect_no_grep "complexity: fully covered, the monster leaves the attention list" "$OUT" "attention: mod.py:1-39 monster"
    expect_grep "complexity: the empty attention list says so" "$OUT" "no touched function is both over CCN 15"
    # Restore the low-coverage report for the agent cases.
    python3 - "$RA" <<'PYEOF'
import os, sys
lines = open(os.path.join(sys.argv[1], "mod.py")) \
    .read().splitlines()
da = []
for n in range(1, len(lines) + 1):
    hits = 1 if n <= 3 or 83 <= n else 0
    da.append(f"DA:{n},{hits}")
open(os.path.join(sys.argv[1], "lcov.info"), "w").write(
    "TN:\nSF:mod.py\n" + "\n".join(da) + "\nend_of_record\n")
PYEOF
    # Agent mode: the tier reads the working-tree report
    # there too — and NAMES it, so a fabricated report is
    # visible as the numbers' source (the inventory row).
    # The fixture tooling's engine with the marker planted
    # follows the report; fabricating full coverage empties
    # the list, with the same file named either way.
    touch "$T/hooks/enforced.marker"
    python3 "$T/tools/complexity_check.py" --repo "$RA" --range "HEAD~1..HEAD" >"$OUT" 2>&1
    expect_rc 0 "complexity: the agent-mode run exits 0" $?
    expect_grep "complexity: agent mode names the report it consumed" "$OUT" "coverage data: lcov.info (LCOV)"
    expect_grep "complexity: agent mode follows the report (monster attends)" "$OUT" "attention: mod.py:1-39 monster"
    python3 - "$RA" <<'PYEOF'
import os, sys
lines = open(os.path.join(sys.argv[1], "mod.py")) \
    .read().splitlines()
da = [f"DA:{n},1" for n in range(1, len(lines) + 1)]
open(os.path.join(sys.argv[1], "lcov.info"), "w").write(
    "TN:\nSF:mod.py\n" + "\n".join(da) + "\nend_of_record\n")
PYEOF
    python3 "$T/tools/complexity_check.py" --repo "$RA" --range "HEAD~1..HEAD" >"$OUT" 2>&1
    expect_no_grep "complexity: a fabricated full-coverage report visibly drives the agent-mode verdict" "$OUT" "attention: mod.py:1-39 monster"
    expect_grep "complexity: the fabricated report is still named as the source" "$OUT" "coverage data: lcov.info (LCOV)"
    rm -f "$T/hooks/enforced.marker"
    # No coverage report at all: the loud gap line, exit 0,
    # and never a fabricated zero.
    python3 "$ENG" --repo "$RB" --range "HEAD~1..HEAD" >"$OUT" 2>&1
    expect_rc 0 "complexity: no coverage data still exits 0" $?
    expect_grep "complexity: the missing join is loud" "$OUT" "NO COVERAGE DATA"
    expect_no_grep "complexity: no coverage figure is fabricated" "$OUT" "coverage 0%"
    expect_grep "complexity: diff-cover names the unmeasured file" "$OUT" "diff-cover: mod.py: no coverage data"
    # A report that does not name the changed file: the
    # function is UNKNOWN — gap-counted, never listed, never
    # zero.
    python3 "$ENG" --repo "$RC" --range "HEAD~1..HEAD" >"$OUT" 2>&1
    expect_rc 0 "complexity: the no-entry run exits 0" $?
    expect_no_grep "complexity: a file with no coverage entry stays off the attention list" "$OUT" "attention: mod.py:1-39 monster"
    expect_grep "complexity: the unknown function is gap-counted as unknown, not zero" "$OUT" "coverage unknown (not zero)"
    # The other three report formats, end to end.
    python3 "$ENG" --repo "$RD" --range HEAD >"$OUT" 2>&1
    expect_rc 0 "complexity: the Istanbul run exits 0" $?
    expect_grep "complexity: Istanbul is named as the source" "$OUT" "coverage/coverage-final.json (Istanbul)"
    expect_grep "complexity: the Istanbul join surfaces the monster" "$OUT" "attention: mod.py:1-39 monster( x ) — CCN 19"
    python3 "$ENG" --repo "$RE" --range HEAD >"$OUT" 2>&1
    expect_rc 0 "complexity: the Go run exits 0" $?
    expect_grep "complexity: the Go profile is named as the source" "$OUT" "coverage.out (Go cover)"
    expect_grep "complexity: the Go join surfaces the function" "$OUT" "attention: main.go:.*Monster.*CCN 18"
    python3 "$ENG" --repo "$RF" --range HEAD >"$OUT" 2>&1
    expect_rc 0 "complexity: the JaCoCo run exits 0" $?
    expect_grep "complexity: JaCoCo is named as the source" "$OUT" "jacoco.xml (JaCoCo)"
    expect_grep "complexity: the JaCoCo join surfaces the method" "$OUT" "attention: src/main/java/com/x/Calc.java:.*monster.*CCN 18"
  else
    skip "complexity: live cases (attention / join mutation / agent mode / gap / formats) — lizard absent from PATH"
  fi

  # Analyzer errors are the tier failing to RUN, distinct
  # from findings: a crashing analyzer and a gibberish one
  # both fail the engine closed, with the reason named.
  local STUB="$WORK/cx-stubbin"; mkdir -p "$STUB"
  printf '#!/bin/sh\necho "stub analyzer exploded" >&2\nexit 1\n' > "$STUB/lizard"; chmod +x "$STUB/lizard"
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RA" --range "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc 1 "complexity: a crashing analyzer fails the tier" $?
  expect_grep "complexity: the crash is reported as a failure to run" "$OUT" "FAILED TO RUN"
  expect_grep "complexity: the crash surfaces the analyzer's own message" "$OUT" "stub analyzer exploded"
  printf '#!/bin/sh\necho "this is not csv output"\nexit 0\n' > "$STUB/lizard"
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RA" --range "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc 1 "complexity: an unparseable report fails the tier" $?
  expect_grep "complexity: the unparseable report is named" "$OUT" "its report could not be read"

  # Missing binary (a PATH with no lizard on it): with
  # changed code files it is a coverage gap — failing
  # closed with no terminal, accepted only by the explicit
  # one-push opt-in — and NEVER a pass. With no changed
  # code files the applicability rule still wins.
  local NOBIN="$WORK/cx-nobin"; mkdir -p "$NOBIN"
  ( cd "$RA" && setsid env PATH="$NOBIN:/usr/bin:/bin" "$WRAP" "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc 1 "complexity: missing binary with changed code files fails closed (coverage gap)" $?
  expect_grep "complexity: the gap names the missing analyzer" "$OUT" "lizard is not installed"
  expect_grep "complexity: the gap says it is failing closed" "$OUT" "failing closed"
  ( cd "$RA" && setsid env PATH="$NOBIN:/usr/bin:/bin" REPOKIT_ALLOW_COVERAGE_GAPS=1 "$WRAP" "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "complexity: the one-push gap opt-in proceeds" $?
  expect_grep "complexity: the opt-in is reported as an accepted skip" "$OUT" "accepted for this push via REPOKIT_ALLOW_COVERAGE_GAPS"
  ( cd "$RN" && setsid env PATH="$NOBIN:/usr/bin:/bin" "$WRAP" "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "complexity: missing binary is silent when there is nothing to measure" $?
  expect_grep "complexity: the nothing-to-measure line still prints" "$OUT" "no changed code files in range"
  expect_no_grep "complexity: no gap is raised for an empty scan set" "$OUT" "coverage gap"
  # Agent mode: a missing binary fails closed outright —
  # the gap helper is never consulted.
  ( cd "$RA" && setsid env PATH="$NOBIN:/usr/bin:/bin" REPOKIT_AGENT_MODE=1 "$T/tools/checks/80-complexity.sh" "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc 1 "complexity: agent mode with a missing binary fails closed" $?
  expect_grep "complexity: the agent-mode failure names the supervisor's duty" "$OUT" "the supervisor must install"
  expect_no_grep "complexity: agent mode never routes through the gap helper" "$OUT" "coverage gap"

  # Disabled via the standard --off mechanism: the CLI
  # round-trip and the dispatcher's skip line (probed, the
  # duplication section's pattern — the sandbox git shim
  # strips repokit.* config and may hide planted hooks).
  git -C "$RA" config repokit.suite-probe "complexity" 2>/dev/null
  local probe_back; probe_back=$(git -C "$RA" config --get repokit.suite-probe 2>/dev/null || true)
  git -C "$RA" rev-parse --git-common-dir >/dev/null 2>&1
  if [ "$probe_back" = "complexity" ] && grep -q "repo-tooling" "$RA/.git/hooks/pre-push" 2>/dev/null; then
    RK checks "$RA" --off complexity >"$OUT" 2>&1
    expect_rc 0 "complexity: --off exits 0" $?
    RK checks "$RA" >"$OUT" 2>&1
    expect_grep "complexity: the listing shows the tier disabled" "$OUT" "complexity: DISABLED"
    local tip zeros=0000000000000000000000000000000000000000
    tip=$(git -C "$RA" rev-parse HEAD)
    ( cd "$RA" && printf 'refs/heads/main %s refs/heads/main %s\n' "$tip" "$zeros" | ./.git/hooks/pre-push origin "$RA-remote.git" ) >"$OUT" 2>&1
    expect_rc 0 "complexity: a push with the tier disabled succeeds" $?
    expect_grep "complexity: the dispatcher reports the disabled skip" "$OUT" "check skipped (disabled in this repo): 80-complexity.sh"
    RK checks "$RA" --on complexity >"$OUT" 2>&1
    expect_rc 0 "complexity: --on re-enables the tier" $?
  else
    skip "complexity: --off cases (CLI round-trip + dispatcher skip) — the sandbox git shim strips repokit.* config or hid the planted hook"
  fi
}

section_sast() {
  # The SAST / dangerous-sink tier (ns-18): Opengrep over
  # the kit's OWN vendored rules (tools/sast-rules/), driven
  # by tools/sast_check.py under tools/checks/90-sast.sh —
  # REPORT-FIRST like complexity/duplication: findings are
  # an attention list (file, line, rule, sink) and never
  # stop the push; only the tier failing to RUN fails. The
  # scan set is the range's changed code files, read from
  # committed BLOBS, never the working tree. Most cases run
  # against a stub `opengrep` on PATH (the gitleaks/jscpd
  # stub pattern): a small Python script that walks the
  # files it is handed, matches the classic sinks, and
  # emits the REAL engine's JSON shape (results[] with
  # check_id / path / start.line / extra.message, plus an
  # errors[] array) — so the cases pin the wrapper's
  # contract with that shape, not with a fantasy format.
  # SAST_STUB_MODE selects the failure shapes (explode =
  # nonzero exit + stderr; garbage = exit 0, non-JSON;
  # errorjson lives in the coordinator's held-back set);
  # SAST_STUB_LOG records the argv the engine used, which
  # pins the invocation contract (local vendored rules,
  # JSON output, no registry config). The
  # real-engine cases self-skip without a real opengrep.
  local T="$WORK/t-sast"
  new_tooling "$T"
  local ENG="$SRC/tools/sast_check.py"
  local WRAP="$SRC/tools/checks/90-sast.sh"
  local RB="$WORK/r-sast-bad" RC="$WORK/r-sast-clean" \
        RN="$WORK/r-sast-none" RJ="$WORK/r-sast-js" \
        RS="$WORK/r-sast-scope" RW="$WORK/r-sast-wdirty"
  # RB: base commit is clean; the second commit adds
  # app.py carrying one of each Python sink at known lines
  # (pickle.loads:6, shell=True:7, yaml.load:8, eval:9).
  new_repo "$RB" "$T"
  printf 'def helper(x):\n    return x\n' > "$RB/helper.py"
  commit "$RB" "feat: base"
  cat > "$RB/app.py" <<'EOF'
import pickle
import subprocess
import yaml

def run(blob, cmd, cfg):
    data = pickle.loads(blob)
    subprocess.run(cmd, shell=True)
    parsed = yaml.load(cfg)
    return eval(cmd)
EOF
  commit "$RB" "feat: add app with sinks"
  # RC: clean Python — the safe spellings of the same APIs.
  git init -q -b main "$RC"; git -C "$RC" config user.email t@t; git -C "$RC" config user.name t
  cat > "$RC/clean.py" <<'EOF'
import json
import subprocess
import yaml

def run(text, cfg):
    data = json.loads(text)
    subprocess.run(["ls", "-l"])
    parsed = yaml.safe_load(cfg)
    return data, parsed
EOF
  git -C "$RC" add -A; git -C "$RC" commit -qm "feat: clean fixture"
  # RN: docs only, two commits — nothing for the tier.
  git init -q -b main "$RN"; git -C "$RN" config user.email t@t; git -C "$RN" config user.name t
  echo "# notes" > "$RN/README.md"; git -C "$RN" add -A; git -C "$RN" commit -qm "docs: one"
  echo "# more notes" > "$RN/README.md"; git -C "$RN" add -A; git -C "$RN" commit -qm "docs: two"
  # RJ: JS sinks at known lines (eval:3, child exec:4).
  git init -q -b main "$RJ"; git -C "$RJ" config user.email t@t; git -C "$RJ" config user.name t
  cat > "$RJ/app.js" <<'EOF'
const { exec } = require("child_process");
function run(input) {
  const direct = eval(input);
  exec("run " + input);
  return direct;
}
EOF
  git -C "$RJ" add -A; git -C "$RJ" commit -qm "feat: js fixture"
  # RS: the sink sits in the BASE commit; the range's own
  # commit adds only a clean file — out of the range's
  # scope, so out of the report.
  git init -q -b main "$RS"; git -C "$RS" config user.email t@t; git -C "$RS" config user.name t
  printf 'def old(blob):\n    return eval(blob)\n' > "$RS/old.py"
  git -C "$RS" add -A; git -C "$RS" commit -qm "feat: base with sink"
  printf 'def fresh(x):\n    return x + 1\n' > "$RS/new.py"
  git -C "$RS" add -A; git -C "$RS" commit -qm "feat: clean addition"
  # RW: committed clean; the WORKING TREE (uncommitted)
  # adds a sink — the tier grades blobs, so it must not
  # appear.
  git init -q -b main "$RW"; git -C "$RW" config user.email t@t; git -C "$RW" config user.name t
  printf 'def clean(x):\n    return x\n' > "$RW/clean.py"
  git -C "$RW" add -A; git -C "$RW" commit -qm "feat: clean fixture"
  printf 'def clean(x):\n    return eval(x)\n' > "$RW/clean.py"

  # The stub engine, in the real engine's JSON shape.
  local STUB="$WORK/sast-stubbin"; mkdir -p "$STUB"
  cat > "$STUB/opengrep" <<'PYEOF'
#!/usr/bin/env python3
import json, os, sys

mode = os.environ.get("SAST_STUB_MODE", "")
if mode == "explode":
    sys.stderr.write("stub engine exploded\n")
    sys.exit(2)
log = os.environ.get("SAST_STUB_LOG")
if log:
    with open(log, "a") as fh:
        fh.write(" ".join(sys.argv[1:]) + "\n")
if mode == "garbage":
    print("this is not json output")
    sys.exit(0)

targets = []
args = sys.argv[1:]
i = 0
while i < len(args):
    a = args[i]
    if a in ("--config", "-c", "--output", "-o",
             "--baseline-commit"):
        i += 2
        continue
    if a.startswith("-") or "=" in a.split("=")[0] and a.startswith("--"):
        i += 1
        continue
    if os.path.exists(a):
        targets.append(a)
    i += 1

PY_SINKS = [
    ("pickle.loads", "repokit.python-pickle-loads"),
    ("shell=True", "repokit.python-subprocess-shell-true"),
    ("yaml.load(", "repokit.python-yaml-load"),
    ("eval(", "repokit.python-eval"),
    ("exec(", "repokit.python-exec"),
]
JS_SINKS = [
    ("eval(", "repokit.javascript-eval"),
    ("exec(", "repokit.javascript-child-process-exec"),
]

def rel_of(path, target):
    rel = os.path.relpath(path, os.getcwd())
    if not rel.startswith(".."):
        return rel
    if os.path.isdir(target):
        return os.path.relpath(path, target)
    return os.path.basename(path)

results = []
scanned = []
for target in targets:
    files = []
    if os.path.isdir(target):
        for dirpath, _dirs, names in os.walk(target):
            for name in sorted(names):
                files.append(os.path.join(dirpath, name))
    else:
        files = [target]
    for path in sorted(files):
        ext = os.path.splitext(path)[1].lower()
        if ext == ".py":
            sinks = PY_SINKS
        elif ext in (".js", ".ts"):
            sinks = JS_SINKS
        else:
            continue
        rel = rel_of(path, target)
        scanned.append(rel)
        with open(path, encoding="utf-8",
                  errors="replace") as fh:
            lines = fh.read().splitlines()
        for n, line in enumerate(lines, 1):
            for needle, check_id in sinks:
                if needle not in line:
                    continue
                if check_id.endswith("yaml-load") \
                        and "SafeLoader" in line:
                    continue
                results.append({
                    "check_id": check_id,
                    "path": rel,
                    "start": {"line": n, "col": 1,
                              "offset": 0},
                    "end": {"line": n, "col": 2,
                            "offset": 0},
                    "extra": {
                        "message": "%s: %s sink" % (
                            check_id, needle),
                        "lines": line.strip(),
                        "severity": "WARNING",
                        "metadata": {"sink": needle},
                    },
                })
                break
print(json.dumps({"version": "1.31.0-stub",
                  "results": results, "errors": [],
                  "paths": {"scanned": scanned}}))
PYEOF
  chmod +x "$STUB/opengrep"

  # Applicability first (engine-independent): enumeration
  # counts the range's changed CODE files; a docs-only
  # range counts zero and the wrapper passes quietly even
  # with no engine anywhere.
  python3 "$ENG" --repo "$RB" --range "HEAD~1..HEAD" --list >"$OUT" 2>&1
  expect_grep "sast: the sink range counts one changed code file" "$OUT" "^1$"
  python3 "$ENG" --repo "$RN" --range "HEAD~1..HEAD" --list >"$OUT" 2>&1
  expect_rc 0 "sast: listing a code-free range exits 0" $?
  expect_grep "sast: a code-free range counts zero" "$OUT" "^0$"
  ( cd "$RN" && "$WRAP" "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "sast: wrapper passes quietly with no changed code files" $?
  expect_grep "sast: wrapper names the empty scan set" "$OUT" "no changed code files in range"

  # Registration and pinning: the friendly name resolves
  # as a report-first tier, a near-miss is refused, the
  # engine is pinned, and the ruleset is vendored in the
  # tooling checkout covering the named sinks.
  RK checks "$RB" >"$OUT" 2>&1
  expect_rc 0 "sast: checks listing exits 0" $?
  expect_grep "sast: checks listing shows the tier report-first" "$OUT" "sast: enabled (report-first"
  RK checks "$RB" --off sas >"$OUT" 2>&1
  expect_rc_exact 2 "sast: a near-miss check name is refused" $?
  expect_grep "sast: the refusal names the unknown check" "$OUT" "unknown check 'sas'"
  RK checks "$RB" --advisory sast >"$OUT" 2>&1
  expect_rc_exact 2 "sast: --advisory on a report-first tier refuses" $?
  expect_grep "sast: the refusal explains report-first" "$OUT" "'sast' is a report-first check"
  expect_grep "sast: the engine is pinned in dependencies.txt" "$SRC/tools/dependencies.txt" "opengrep"
  if [ -d "$SRC/tools/sast-rules" ] \
     && grep -rq "eval" "$SRC/tools/sast-rules" \
     && grep -rq "pickle" "$SRC/tools/sast-rules" \
     && grep -rq "shell" "$SRC/tools/sast-rules" \
     && grep -rq "yaml" "$SRC/tools/sast-rules"; then
    ok "sast: a kit-authored ruleset is vendored in tools/sast-rules covering the named sinks"
  else
    bad "sast: a kit-authored ruleset is vendored in tools/sast-rules covering the named sinks"
  fi

  # The stub-engine cases: findings render as an attention
  # list and NEVER fail the check (report-first).
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RB" --range "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "sast: findings still exit 0 (report-first)" $?
  expect_grep "sast: the attention list names file and line" "$OUT" "attention: app.py:6"
  expect_grep "sast: the pickle finding names its rule" "$OUT" "repokit.python-pickle-loads"
  expect_grep "sast: the shell=True finding names its rule" "$OUT" "repokit.python-subprocess-shell-true"
  expect_grep "sast: the yaml.load finding names its rule" "$OUT" "repokit.python-yaml-load"
  expect_grep "sast: the eval finding names file, line and rule" "$OUT" "attention: app.py:9 repokit.python-eval"
  expect_grep "sast: the summary states the report-only semantics" "$OUT" "does not stop the push"
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RC" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "sast: the clean fixture exits 0" $?
  expect_grep "sast: the clean fixture reports no dangerous sinks" "$OUT" "no dangerous sinks found"
  expect_no_grep "sast: safe spellings are not findings" "$OUT" "attention:"
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RJ" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "sast: the JS fixture exits 0 (report-first)" $?
  expect_grep "sast: the JS eval finding names file, line and rule" "$OUT" "attention: app.js:3 repokit.javascript-eval"
  expect_grep "sast: the JS child_process finding names its rule" "$OUT" "repokit.javascript-child-process-exec"
  ( cd "$RB" && PATH="$STUB:$PATH" "$WRAP" "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "sast: the wrapper never fails on findings" $?
  expect_grep "sast: the wrapper surfaces the attention list" "$OUT" "attention: app.py:9 repokit.python-eval"

  # The invocation contract, from the stub's argv log: the
  # engine runs with the tooling's vendored rules, JSON
  # output — never a registry config.
  : > "$WORK/sast-argv.log"
  ( export PATH="$STUB:$PATH" SAST_STUB_LOG="$WORK/sast-argv.log"; python3 "$T/tools/sast_check.py" --repo "$RB" --range "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "sast: the fixture tooling's engine runs on the stub" $?
  expect_grep "sast: the engine passes a --config" "$WORK/sast-argv.log" "--config"
  expect_grep "sast: the config is the vendored ruleset" "$WORK/sast-argv.log" "sast-rules"
  expect_grep "sast: the engine asks for JSON output" "$WORK/sast-argv.log" "--json"
  expect_no_grep "sast: the engine is passed no metrics flag (opengrep removed metrics; the flag is an unknown option — coordinator adjudication, 2026-12-08)" "$WORK/sast-argv.log" "--metrics"
  expect_no_grep "sast: no registry config is ever requested" "$WORK/sast-argv.log" "semgrep.dev"

  # Scope: the range's blobs, not the working tree, and
  # not files the range did not change.
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RS" --range "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "sast: the out-of-range-sink run exits 0" $?
  expect_grep "sast: a sink outside the range is not reported" "$OUT" "no dangerous sinks found"
  expect_no_grep "sast: the unchanged file is never named" "$OUT" "old.py"
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RW" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "sast: the working-tree-dirty run exits 0" $?
  expect_no_grep "sast: an uncommitted sink is not reported (blobs, not the working tree)" "$OUT" "attention:"

  # An unreadable range: the engine exits 2, the wrapper
  # fails closed — distinct from a rendered report (0).
  python3 "$ENG" --repo "$RB" --range "nope..HEAD" >"$OUT" 2>&1
  local range_rc=$?
  if [ "$range_rc" -eq 2 ]; then ok "sast: an unreadable range exits 2"; else bad "sast: an unreadable range exits 2 (rc=$range_rc)"; fi
  ( cd "$RB" && "$WRAP" "nope..HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "sast: the wrapper fails closed on an unreadable range" $?
  expect_grep "sast: the wrapper says the range could not be read" "$OUT" "the range could not be read"

  # The real engine, where installed: the vendored rules
  # themselves (not the stub's matching) must catch the
  # Python eval sink and clear the clean fixture.
  if command -v opengrep >/dev/null 2>&1; then
    python3 "$ENG" --repo "$RB" --range "HEAD~1..HEAD" >"$OUT" 2>&1
    expect_rc 0 "sast: the real-engine run exits 0 (report-first)" $?
    expect_grep "sast: the vendored rules catch eval on the real engine" "$OUT" "attention: app.py:9 repokit.python-eval"
    python3 "$ENG" --repo "$RC" --range "HEAD" >"$OUT" 2>&1
    expect_grep "sast: the vendored rules clear the clean fixture" "$OUT" "no dangerous sinks found"
  else
    skip "sast: real-engine cases (vendored rules catch eval / clear clean) — opengrep absent from PATH"
  fi

  # Engine errors are the tier failing to RUN, distinct
  # from findings: a crashing engine and a gibberish one
  # both fail the engine closed, with the reason named.
  ( export PATH="$STUB:$PATH" SAST_STUB_MODE=explode; python3 "$ENG" --repo "$RB" --range "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "sast: a crashing engine fails the tier" $?
  expect_grep "sast: the crash is reported as a failure to run" "$OUT" "FAILED TO RUN"
  expect_grep "sast: the crash surfaces the engine's own message" "$OUT" "stub engine exploded"
  ( export PATH="$STUB:$PATH" SAST_STUB_MODE=garbage; python3 "$ENG" --repo "$RB" --range "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "sast: an unparseable report fails the tier" $?
  expect_grep "sast: the unparseable report is named" "$OUT" "its report could not be read"

  # Missing engine (a PATH with no opengrep on it): with
  # changed code files it is a coverage gap in personal
  # mode — failing closed with no terminal, accepted only
  # by the explicit one-push opt-in, and the acceptance is
  # recorded for the stamp — and NEVER a pass. In agent
  # mode and under the security profile it fails closed
  # outright. With no changed code files the applicability
  # rule still wins: quiet pass.
  local NOBIN="$WORK/sast-nobin"; mkdir -p "$NOBIN"
  ( cd "$RB" && setsid env PATH="$NOBIN:/usr/bin:/bin" "$WRAP" "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "sast: missing engine with changed code files fails closed (coverage gap)" $?
  expect_grep "sast: the gap names the missing engine" "$OUT" "opengrep is not installed"
  expect_grep "sast: the gap says it is failing closed" "$OUT" "failing closed"
  : > "$WORK/sast-skips.txt"
  ( cd "$RB" && setsid env PATH="$NOBIN:/usr/bin:/bin" REPOKIT_ALLOW_COVERAGE_GAPS=1 REPOKIT_REPORT_SKIPS="$WORK/sast-skips.txt" "$WRAP" "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "sast: the one-push gap opt-in proceeds" $?
  expect_grep "sast: the opt-in is reported as an accepted skip" "$OUT" "accepted for this push via REPOKIT_ALLOW_COVERAGE_GAPS"
  expect_grep "sast: the accepted gap is recorded for the stamp" "$WORK/sast-skips.txt" "^sast"
  ( cd "$RB" && setsid env PATH="$NOBIN:/usr/bin:/bin" REPOKIT_AGENT_MODE=1 "$T/tools/checks/90-sast.sh" "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "sast: agent mode with a missing engine fails closed" $?
  expect_grep "sast: the agent-mode failure names the supervisor's duty" "$OUT" "the supervisor must install"
  expect_no_grep "sast: agent mode never routes through the gap helper" "$OUT" "coverage gap"
  ( cd "$RB" && setsid env PATH="$NOBIN:/usr/bin:/bin" REPOKIT_CHECK_PROFILE=security "$WRAP" "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "sast: the security profile with a missing engine fails closed" $?
  expect_grep "sast: the security-profile failure names the supervisor's duty" "$OUT" "the supervisor must install"
  ( cd "$RN" && setsid env PATH="$NOBIN:/usr/bin:/bin" "$WRAP" "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "sast: missing engine is silent when there is nothing to scan" $?
  expect_grep "sast: the nothing-to-scan line still prints" "$OUT" "no changed code files in range"

  # The verification stamp accounts for the new tier: a
  # full-records report lists sast last (90- order) among
  # the canonical checks, with its own status.
  local GR="$SRC/tools/gate_report.py"
  local FACTS="$WORK/sast-facts.txt"
  local RB_RANGE; RB_RANGE=$(git -C "$RB" rev-parse HEAD~1)..$(git -C "$RB" rev-parse HEAD)
  printf 'range\t%s\ncheck\tpatterns\tpassed\t\ncheck\tgitleaks\tpassed\t\ncheck\thygiene\tpassed\t\ncheck\tshellcheck\tpassed\t\ncheck\trepo-checks\tpassed\t\ncheck\tosv-scanner\tpassed\t\ncheck\tduplication\tpassed\t\ncheck\tcomplexity\tpassed\t\ncheck\tsast\tpassed\t\n' "$RB_RANGE" | REPOKIT_TOOLING_HOME="$SRC" \
    python3 "$GR" --repo "$RB" >"$OUT" 2>&1
  expect_rc 0 "sast: the report renders with a sast record" $?
  expect_grep "sast: the stamp's tool pins carry the engine pin" "$OUT" '"opengrep":'
  # Canonical registration, not mere record echo: a FAILED
  # sast record with no items of its own earns the
  # synthesized attention item gate_report only creates
  # for CANONICAL_CHECKS members.
  printf 'range\t%s\ncheck\tsast\tfailed\texit 1\n' "$RB_RANGE" | REPOKIT_TOOLING_HOME="$SRC" \
    python3 "$GR" --repo "$RB" >"$OUT" 2>&1
  expect_grep "sast: a failed sast record earns the canonical attention item" "$OUT" "sast: the check failed -- its findings are in the check output above"

  # Disabled via the standard --off mechanism: the CLI
  # round-trip and the dispatcher's skip line (probed, the
  # osv section's pattern — the sandbox git shim strips
  # repokit.* config and may hide planted hooks).
  git -C "$RB" config repokit.suite-probe "sast" 2>/dev/null
  local probe_back; probe_back=$(git -C "$RB" config --get repokit.suite-probe 2>/dev/null || true)
  git -C "$RB" rev-parse --git-common-dir >/dev/null 2>&1
  if [ "$probe_back" = "sast" ] && grep -q "repo-tooling" "$RB/.git/hooks/pre-push" 2>/dev/null; then
    RK checks "$RB" --off sast >"$OUT" 2>&1
    expect_rc 0 "sast: --off exits 0" $?
    RK checks "$RB" >"$OUT" 2>&1
    expect_grep "sast: the listing shows the tier disabled" "$OUT" "sast: DISABLED"
    local tip zeros=0000000000000000000000000000000000000000
    tip=$(git -C "$RB" rev-parse HEAD)
    ( cd "$RB" && printf 'refs/heads/main %s refs/heads/main %s\n' "$tip" "$zeros" | ./.git/hooks/pre-push origin "$RB-remote.git" ) >"$OUT" 2>&1
    expect_rc 0 "sast: a push with the tier disabled succeeds" $?
    expect_grep "sast: the dispatcher reports the disabled skip" "$OUT" "check skipped (disabled in this repo): 90-sast.sh"
    RK checks "$RB" --on sast >"$OUT" 2>&1
    expect_rc 0 "sast: --on re-enables the tier" $?
  else
    skip "sast: --off cases (CLI round-trip + dispatcher skip) — the sandbox git shim strips repokit.* config or hid the planted hook"
  fi
}

section_hadolint() {
  # The hadolint tier (ns-26): the pinned hadolint 2.16.1
  # (tools/dependencies.txt) over the Dockerfiles the range
  # CHANGES, driven by tools/hadolint_check.py under
  # tools/checks/91-hadolint.sh — a BLOCKING tier like
  # the shellcheck tier: findings at or above the warning
  # (--failure-threshold warning) fail the check and name
  # rule code + file + line; below-threshold findings
  # (info/style) print but do not fail. Applicability is by
  # path — Dockerfile / Dockerfile.* / *.dockerfile — and
  # runs BEFORE the binary is needed. The scan grades the
  # range's committed BLOBS, never the working tree. A
  # repo-committed .hadolint.yaml is honoured in PERSONAL
  # mode only; agent mode runs only the tooling checkout's
  # config (the osv arrangement). Most cases run against a
  # stub `hadolint` on PATH: a small Python script that
  # scans the files it is handed for the classic rule
  # triggers and emits the REAL engine's JSON shape (an
  # array of {file, line, column, code, level, message}),
  # exiting 1 when a finding is at/above the threshold it
  # was passed and 0 otherwise. HADOLINT_STUB_MODE selects
  # the failure shapes (explode = exit 3 + stderr; garbage
  # = exit 0, non-JSON); HADOLINT_STUB_LOG records the
  # argv, pinning the invocation contract.
  local T="$WORK/t-hadolint"
  new_tooling "$T"
  local ENG="$SRC/tools/hadolint_check.py"
  local WRAP="$SRC/tools/checks/91-hadolint.sh"
  local RB="$WORK/r-hadolint-bad" RI="$WORK/r-hadolint-info" \
        RST="$WORK/r-hadolint-style" RC="$WORK/r-hadolint-clean" \
        RN="$WORK/r-hadolint-none" RM="$WORK/r-hadolint-multi" \
        RS="$WORK/r-hadolint-scope" RW="$WORK/r-hadolint-wdirty" \
        RCFG="$WORK/r-hadolint-config"
  # RB: base is docs only; the second commit adds a
  # Dockerfile with a warning finding at line 1 (DL3006,
  # untagged FROM) and an error finding at line 2
  # (DL4000, MAINTAINER is deprecated).
  new_repo "$RB" "$T"
  echo "# notes" > "$RB/README.md"; commit "$RB" "docs: base"
  cat > "$RB/Dockerfile" <<'EOF'
FROM ubuntu
MAINTAINER docker-team
RUN apt-get update
EOF
  commit "$RB" "feat: add bad Dockerfile"
  # RI: info only — apt-get install without
  # --no-install-recommends is DL3015 (info): printed,
  # never failing under the warning threshold.
  git init -q -b main "$RI"; git -C "$RI" config user.email t@t; git -C "$RI" config user.name t
  cat > "$RI/Dockerfile" <<'EOF'
FROM ubuntu:22.04
RUN apt-get update && apt-get install -y curl
EOF
  git -C "$RI" add -A; git -C "$RI" commit -qm "feat: info-only Dockerfile"
  # RST: style only — a label key with an underscore is
  # DL3048 (style): printed, never failing.
  git init -q -b main "$RST"; git -C "$RST" config user.email t@t; git -C "$RST" config user.name t
  cat > "$RST/Dockerfile" <<'EOF'
FROM ubuntu:22.04
LABEL my_label="x"
EOF
  git -C "$RST" add -A; git -C "$RST" commit -qm "feat: style-only Dockerfile"
  # RC: clean — pinned base, recommends suppressed.
  git init -q -b main "$RC"; git -C "$RC" config user.email t@t; git -C "$RC" config user.name t
  cat > "$RC/Dockerfile" <<'EOF'
FROM ubuntu:22.04
LABEL version="1.0"
RUN apt-get update && apt-get install -y --no-install-recommends curl && rm -rf /var/lib/apt/lists/*
EOF
  git -C "$RC" add -A; git -C "$RC" commit -qm "feat: clean Dockerfile"
  # RN: docs only, two commits — nothing for the tier.
  git init -q -b main "$RN"; git -C "$RN" config user.email t@t; git -C "$RN" config user.name t
  echo "# notes" > "$RN/README.md"; git -C "$RN" add -A; git -C "$RN" commit -qm "docs: one"
  echo "# more notes" > "$RN/README.md"; git -C "$RN" add -A; git -C "$RN" commit -qm "docs: two"
  # RM: one range adds every applicability spelling plus
  # two non-matches — the count is exactly three.
  git init -q -b main "$RM"; git -C "$RM" config user.email t@t; git -C "$RM" config user.name t
  echo "# notes" > "$RM/README.md"; git -C "$RM" add -A; git -C "$RM" commit -qm "docs: base"
  printf 'FROM ubuntu:22.04\n' > "$RM/Dockerfile"
  mkdir -p "$RM/docker"
  printf 'FROM ubuntu:22.04\n' > "$RM/docker/Dockerfile.dev"
  printf 'FROM ubuntu:22.04\n' > "$RM/app.dockerfile"
  printf 'FROM ubuntu:22.04\n' > "$RM/Dockerfile.txt"
  echo "changed too" > "$RM/notes.txt"
  git -C "$RM" add -A; git -C "$RM" commit -qm "feat: dockerfile variants"
  # RS: the bad Dockerfile sits in the BASE commit; the
  # range's own commit touches only notes — out of scope.
  git init -q -b main "$RS"; git -C "$RS" config user.email t@t; git -C "$RS" config user.name t
  printf 'FROM ubuntu\n' > "$RS/Dockerfile"
  git -C "$RS" add -A; git -C "$RS" commit -qm "feat: base with bad Dockerfile"
  echo "notes" > "$RS/notes.txt"
  git -C "$RS" add -A; git -C "$RS" commit -qm "docs: notes only"
  # RW: committed clean; the WORKING TREE (uncommitted)
  # rewrites it bad — the tier grades blobs, so the
  # uncommitted finding must not appear.
  git init -q -b main "$RW"; git -C "$RW" config user.email t@t; git -C "$RW" config user.name t
  printf 'FROM ubuntu:22.04\n' > "$RW/Dockerfile"
  git -C "$RW" add -A; git -C "$RW" commit -qm "feat: clean Dockerfile"
  printf 'FROM ubuntu\n' > "$RW/Dockerfile"
  # RCFG: the bad Dockerfile plus a repo-committed
  # .hadolint.yaml ignoring DL3006 — honoured in personal
  # mode, refused in agent mode.
  git init -q -b main "$RCFG"; git -C "$RCFG" config user.email t@t; git -C "$RCFG" config user.name t
  printf 'FROM ubuntu\nRUN apt-get update\n' > "$RCFG/Dockerfile"
  printf 'ignored:\n  - DL3006\n' > "$RCFG/.hadolint.yaml"
  git -C "$RCFG" add -A; git -C "$RCFG" commit -qm "feat: bad Dockerfile with repo config"

  # The stub engine, in the real engine's JSON shape.
  local STUB="$WORK/hadolint-stubbin"; mkdir -p "$STUB"
  cat > "$STUB/hadolint" <<'HADPYEOF'
#!/usr/bin/env python3
import json, os, re, sys

mode = os.environ.get("HADOLINT_STUB_MODE", "")
if mode == "explode":
    sys.stderr.write("stub hadolint exploded\n")
    sys.exit(3)
log = os.environ.get("HADOLINT_STUB_LOG")
if log:
    with open(log, "a") as fh:
        fh.write(" ".join(sys.argv[1:]) + "\n")
if mode == "garbage":
    print("this is not json output")
    sys.exit(0)

threshold = "info"
config = None
targets = []
args = sys.argv[1:]
i = 0
while i < len(args):
    a = args[i]
    if a in ("--format", "-f", "--failure-threshold", "-t"):
        if a in ("--failure-threshold", "-t") and i + 1 < len(args):
            threshold = args[i + 1]
        i += 2
        continue
    if a in ("--config", "-c"):
        if i + 1 < len(args):
            config = args[i + 1]
        i += 2
        continue
    if a.startswith("--failure-threshold="):
        threshold = a.split("=", 1)[1]
        i += 1
        continue
    if a.startswith("--config="):
        config = a.split("=", 1)[1]
        i += 1
        continue
    if a.startswith("-"):
        i += 1
        continue
    targets.append(a)
    i += 1

def ignored_codes(cfg_path):
    if not cfg_path or not os.path.exists(cfg_path):
        return set()
    with open(cfg_path, encoding="utf-8", errors="replace") as fh:
        text = fh.read()
    if "ignored" not in text:
        return set()
    return set(re.findall(r"(?:DL|SC)\d{3,4}", text))

ignored = ignored_codes(config)
if config is None:
    for t in targets:
        d = os.path.dirname(os.path.abspath(t))
        while True:
            for name in (".hadolint.yaml", ".hadolint.yml"):
                cand = os.path.join(d, name)
                if os.path.exists(cand):
                    ignored |= ignored_codes(cand)
            parent = os.path.dirname(d)
            if parent == d or d == os.getcwd():
                break
            d = parent

RANK = {"error": 0, "warning": 1, "info": 2, "style": 3}
findings = []
for path in targets:
    if not os.path.exists(path):
        continue
    with open(path, encoding="utf-8", errors="replace") as fh:
        lines = fh.read().splitlines()
    for n, line in enumerate(lines, 1):
        code = level = msg = None
        m = re.match(r"FROM\s+(\S+)\s*$", line.strip())
        if m and ":" not in m.group(1) and "@" not in m.group(1) \
                and m.group(1) != "scratch":
            code, level, msg = "DL3006", "warning", \
                "Always tag the version of an image explicitly"
        elif line.strip().startswith("MAINTAINER"):
            code, level, msg = "DL4000", "error", \
                "MAINTAINER is deprecated"
        elif "apt-get install" in line \
                and "--no-install-recommends" not in line:
            code, level, msg = "DL3015", "info", \
                "Avoid additional packages by specifying --no-install-recommends"
        elif line.strip().startswith("LABEL") and "_" in line:
            code, level, msg = "DL3048", "style", \
                "Invalid label key"
        if code and code not in ignored:
            findings.append({"file": path, "line": n,
                             "column": 1, "code": code,
                             "level": level, "message": msg})
print(json.dumps(findings))
if threshold in ("ignore", "none"):
    sys.exit(0)
sys.exit(1 if any(RANK[f["level"]] <= RANK[threshold]
                  for f in findings) else 0)
HADPYEOF
  chmod +x "$STUB/hadolint"

  # Applicability first (engine-independent): enumeration
  # counts the Dockerfiles the range changes, by every
  # spelling; a docs-only range counts zero and the
  # wrapper passes quietly even with no engine anywhere.
  python3 "$ENG" --repo "$RB" --range "HEAD~1..HEAD" --list >"$OUT" 2>&1
  expect_grep "hadolint: the bad-Dockerfile range counts one" "$OUT" "^1$"
  python3 "$ENG" --repo "$RM" --range "HEAD~1..HEAD" --list >"$OUT" 2>&1
  expect_grep "hadolint: Dockerfile, Dockerfile.* and *.dockerfile count, Dockerfile.txt and notes do not" "$OUT" "^3$"
  python3 "$ENG" --repo "$RN" --range "HEAD~1..HEAD" --list >"$OUT" 2>&1
  expect_rc 0 "hadolint: listing a Dockerfile-free range exits 0" $?
  expect_grep "hadolint: a Dockerfile-free range counts zero" "$OUT" "^0$"
  ( cd "$RN" && "$WRAP" "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "hadolint: wrapper passes quietly with no Dockerfiles in range" $?
  expect_grep "hadolint: wrapper names the empty scan set" "$OUT" "no Dockerfiles in range"

  # Registration and pinning: the friendly name resolves
  # as a BLOCKING tier, a near-miss is refused, an
  # --advisory downgrade is offered (blocking class only),
  # and the engine is pinned at the spike's version.
  RK checks "$RB" >"$OUT" 2>&1
  expect_rc 0 "hadolint: checks listing exits 0" $?
  expect_grep "hadolint: checks listing shows the tier enabled" "$OUT" "hadolint: enabled"
  expect_no_grep "hadolint: the tier is blocking, not report-first" "$OUT" "hadolint: enabled (report-first"
  RK checks "$RB" --off hadolin >"$OUT" 2>&1
  expect_rc_exact 2 "hadolint: a near-miss check name is refused" $?
  expect_grep "hadolint: the refusal names the unknown check" "$OUT" "unknown check 'hadolin'"
  RK checks "$RB" --advisory hadolint >"$OUT" 2>&1
  expect_rc 0 "hadolint: --advisory on a blocking tier exits 0" $?
  expect_grep "hadolint: the advisory listing shows the downgrade" "$OUT" "hadolint: ADVISORY"
  RK checks "$RB" --blocking hadolint >"$OUT" 2>&1
  expect_grep "hadolint: the engine is pinned in dependencies.txt" "$SRC/tools/dependencies.txt" "hadolint | binary | 2.16.1"

  # The stub-engine verdicts: at/above the warning
  # threshold fails, naming rule code + file + line;
  # below it prints and passes; clean passes.
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RB" --range "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "hadolint: a warning finding fails the check (blocking)" $?
  expect_grep "hadolint: the warning finding names file, line and rule" "$OUT" "Dockerfile:1 DL3006"
  expect_grep "hadolint: the error finding names file, line and rule" "$OUT" "Dockerfile:2 DL4000"
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RI" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "hadolint: info findings do not fail the check" $?
  expect_grep "hadolint: the info finding still prints with its rule" "$OUT" "Dockerfile:2 DL3015"
  expect_grep "hadolint: the info finding is labelled below-threshold" "$OUT" "info"
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RST" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "hadolint: style findings do not fail the check" $?
  expect_grep "hadolint: the style finding still prints with its rule" "$OUT" "Dockerfile:2 DL3048"
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RC" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "hadolint: a clean Dockerfile passes" $?
  expect_grep "hadolint: the clean run reports no findings" "$OUT" "no findings"
  expect_no_grep "hadolint: the clean run names no rule codes" "$OUT" "DL30"
  ( cd "$RB" && PATH="$STUB:$PATH" "$WRAP" "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "hadolint: the wrapper fails on a warning finding" $?
  expect_grep "hadolint: the wrapper surfaces the finding" "$OUT" "Dockerfile:1 DL3006"

  # The invocation contract, from the stub's argv log:
  # JSON format, the warning threshold flag, and ONLY the
  # range's Dockerfiles — the same range's notes.txt and
  # Dockerfile.txt are never handed to the engine.
  : > "$WORK/hadolint-argv.log"
  ( export PATH="$STUB:$PATH" HADOLINT_STUB_LOG="$WORK/hadolint-argv.log"; python3 "$T/tools/hadolint_check.py" --repo "$RM" --range "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "hadolint: the fixture tooling's engine runs on the stub" $?
  expect_grep "hadolint: the engine is asked for JSON output" "$WORK/hadolint-argv.log" "--format json"
  expect_grep "hadolint: the engine is passed the warning threshold" "$WORK/hadolint-argv.log" "--failure-threshold warning"
  expect_grep "hadolint: the engine is handed the plain Dockerfile" "$WORK/hadolint-argv.log" "Dockerfile"
  expect_grep "hadolint: the engine is handed the Dockerfile.* variant" "$WORK/hadolint-argv.log" "Dockerfile.dev"
  expect_grep "hadolint: the engine is handed the *.dockerfile variant" "$WORK/hadolint-argv.log" "app.dockerfile"
  expect_no_grep "hadolint: a changed non-Dockerfile is never handed to the engine" "$WORK/hadolint-argv.log" "notes.txt"
  expect_no_grep "hadolint: Dockerfile.txt is never handed to the engine" "$WORK/hadolint-argv.log" "Dockerfile.txt"

  # Scope: the range's changed Dockerfiles, read from
  # committed blobs — an unchanged bad Dockerfile is out
  # of scope, and an uncommitted bad rewrite is invisible.
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RS" --range "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "hadolint: the out-of-range-Dockerfile run passes" $?
  expect_grep "hadolint: a Dockerfile outside the range is not scanned" "$OUT" "no Dockerfiles in range"
  expect_no_grep "hadolint: the unchanged Dockerfile's finding is never reported" "$OUT" "DL3006"
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RW" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "hadolint: the working-tree-dirty run passes" $?
  expect_grep "hadolint: the committed-clean report stands" "$OUT" "no findings"
  expect_no_grep "hadolint: an uncommitted finding is not reported (blobs, not the working tree)" "$OUT" "DL3006"

  # Config: the repo's .hadolint.yaml is honoured in
  # personal mode — the ignored rule's finding is gone —
  # and refused in agent mode, where only the tooling
  # checkout's config may speak.
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RCFG" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "hadolint: personal mode honours the repo's .hadolint.yaml" $?
  expect_no_grep "hadolint: the repo-ignored rule is not reported in personal mode" "$OUT" "DL3006"
  touch "$T/hooks/enforced.marker"
  ( export PATH="$STUB:$PATH"; python3 "$T/tools/hadolint_check.py" --repo "$RCFG" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "hadolint: agent mode does not honour the repo's .hadolint.yaml" $?
  expect_grep "hadolint: agent mode reports the repo-suppressed finding" "$OUT" "Dockerfile:1 DL3006"
  rm -f "$T/hooks/enforced.marker"

  # An unreadable range: the engine exits 2, the wrapper
  # fails closed — distinct from a rendered verdict.
  python3 "$ENG" --repo "$RB" --range "nope..HEAD" >"$OUT" 2>&1
  local range_rc=$?
  if [ "$range_rc" -eq 2 ]; then ok "hadolint: an unreadable range exits 2"; else bad "hadolint: an unreadable range exits 2 (rc=$range_rc)"; fi
  ( cd "$RB" && "$WRAP" "nope..HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "hadolint: the wrapper fails closed on an unreadable range" $?
  expect_grep "hadolint: the wrapper says the range could not be read" "$OUT" "the range could not be read"

  # Engine failure shapes are the tier failing to RUN,
  # never findings: a non-{0,1} exit and unparseable
  # output both fail closed with the reason named.
  ( export PATH="$STUB:$PATH" HADOLINT_STUB_MODE=explode; python3 "$ENG" --repo "$RB" --range "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "hadolint: a crashing engine fails the tier" $?
  expect_grep "hadolint: the crash is reported as a failure to run" "$OUT" "FAILED TO RUN"
  expect_grep "hadolint: the crash surfaces the engine's own message" "$OUT" "stub hadolint exploded"
  ( export PATH="$STUB:$PATH" HADOLINT_STUB_MODE=garbage; python3 "$ENG" --repo "$RB" --range "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "hadolint: an unparseable report fails the tier" $?
  expect_grep "hadolint: the unparseable report is a failure to run" "$OUT" "FAILED TO RUN"

  # Missing binary (a PATH with no hadolint on it): with
  # Dockerfiles changed it is a coverage gap in personal
  # mode — failing closed with no terminal, accepted only
  # by the explicit one-push opt-in, recorded for the
  # stamp — and fails closed outright in agent mode and
  # under the security profile. With no Dockerfiles the
  # applicability rule still wins: quiet pass.
  local NOBIN="$WORK/hadolint-nobin"; mkdir -p "$NOBIN"
  ( cd "$RB" && setsid env PATH="$NOBIN:/usr/bin:/bin" "$WRAP" "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "hadolint: missing binary with changed Dockerfiles fails closed (coverage gap)" $?
  expect_grep "hadolint: the gap names the missing engine" "$OUT" "hadolint is not installed"
  expect_grep "hadolint: the gap says it is failing closed" "$OUT" "failing closed"
  : > "$WORK/hadolint-skips.txt"
  ( cd "$RB" && setsid env PATH="$NOBIN:/usr/bin:/bin" REPOKIT_ALLOW_COVERAGE_GAPS=1 REPOKIT_REPORT_SKIPS="$WORK/hadolint-skips.txt" "$WRAP" "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "hadolint: the one-push gap opt-in proceeds" $?
  expect_grep "hadolint: the opt-in is reported as an accepted skip" "$OUT" "accepted for this push via REPOKIT_ALLOW_COVERAGE_GAPS"
  expect_grep "hadolint: the accepted gap is recorded for the stamp" "$WORK/hadolint-skips.txt" "^hadolint"
  ( cd "$RB" && setsid env PATH="$NOBIN:/usr/bin:/bin" REPOKIT_AGENT_MODE=1 "$T/tools/checks/91-hadolint.sh" "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "hadolint: agent mode with a missing binary fails closed" $?
  expect_grep "hadolint: the agent-mode failure names the supervisor's duty" "$OUT" "the supervisor must install"
  expect_no_grep "hadolint: agent mode never routes through the gap helper" "$OUT" "coverage gap"
  ( cd "$RB" && setsid env PATH="$NOBIN:/usr/bin:/bin" REPOKIT_CHECK_PROFILE=security "$WRAP" "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "hadolint: the security profile with a missing binary fails closed" $?
  expect_grep "hadolint: the security-profile failure names the supervisor's duty" "$OUT" "the supervisor must install"
  ( cd "$RN" && setsid env PATH="$NOBIN:/usr/bin:/bin" "$WRAP" "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "hadolint: missing binary is silent when there is nothing to scan" $?
  expect_grep "hadolint: the nothing-to-scan line still prints" "$OUT" "no Dockerfiles in range"

  # The verification stamp accounts for the new tier: a
  # full-records report carries all twelve canonical
  # checks, the stamp's pins carry the engine pin, and a
  # FAILED hadolint record with no items of its own earns
  # the synthesized attention item gate_report only
  # creates for CANONICAL_CHECKS members.
  local GR="$SRC/tools/gate_report.py"
  local RB_RANGE; RB_RANGE=$(git -C "$RB" rev-parse HEAD~1)..$(git -C "$RB" rev-parse HEAD)
  printf 'range\t%s\ncheck\tpatterns\tpassed\t\ncheck\tgitleaks\tpassed\t\ncheck\thygiene\tpassed\t\ncheck\tshellcheck\tpassed\t\ncheck\trepo-checks\tpassed\t\ncheck\tosv-scanner\tpassed\t\ncheck\tduplication\tpassed\t\ncheck\tcomplexity\tpassed\t\ncheck\tsast\tpassed\t\ncheck\thadolint\tpassed\t\ncheck\ttypos\tpassed\t\ncheck\tclang-format\tpassed\t\n' "$RB_RANGE" | REPOKIT_TOOLING_HOME="$SRC" \
    python3 "$GR" --repo "$RB" >"$OUT" 2>&1
  expect_rc 0 "hadolint: the report renders with a hadolint record" $?
  expect_grep "hadolint: the stamp's tool pins carry the engine pin" "$OUT" '"hadolint":'
  printf 'range\t%s\ncheck\thadolint\tfailed\texit 1\n' "$RB_RANGE" | REPOKIT_TOOLING_HOME="$SRC" \
    python3 "$GR" --repo "$RB" >"$OUT" 2>&1
  expect_grep "hadolint: a failed hadolint record earns the canonical attention item" "$OUT" "hadolint: the check failed -- its findings are in the check output above"

  # Disabled via the standard --off mechanism: the CLI
  # round-trip and the dispatcher's skip line (probed,
  # the sast pattern — the sandbox git shim strips
  # repokit.* config and may hide planted hooks).
  git -C "$RB" config repokit.suite-probe "hadolint" 2>/dev/null
  local probe_back; probe_back=$(git -C "$RB" config --get repokit.suite-probe 2>/dev/null || true)
  git -C "$RB" rev-parse --git-common-dir >/dev/null 2>&1
  if [ "$probe_back" = "hadolint" ] && grep -q "repo-tooling" "$RB/.git/hooks/pre-push" 2>/dev/null; then
    RK checks "$RB" --off hadolint >"$OUT" 2>&1
    expect_rc 0 "hadolint: --off exits 0" $?
    RK checks "$RB" >"$OUT" 2>&1
    expect_grep "hadolint: the listing shows the tier disabled" "$OUT" "hadolint: DISABLED"
    local tip zeros=0000000000000000000000000000000000000000
    tip=$(git -C "$RB" rev-parse HEAD)
    ( cd "$RB" && printf 'refs/heads/main %s refs/heads/main %s\n' "$tip" "$zeros" | ./.git/hooks/pre-push origin "$RB-remote.git" ) >"$OUT" 2>&1
    expect_rc 0 "hadolint: a push with the tier disabled succeeds" $?
    expect_grep "hadolint: the dispatcher reports the disabled skip" "$OUT" "check skipped (disabled in this repo): 91-hadolint.sh"
    RK checks "$RB" --on hadolint >"$OUT" 2>&1
    expect_rc 0 "hadolint: --on re-enables the tier" $?
  else
    skip "hadolint: --off cases (CLI round-trip + dispatcher skip) — the sandbox git shim strips repokit.* config or hid the planted hook"
  fi
}

section_typos() {
  # The typos tier (ns-26): the pinned typos 1.53.0
  # (tools/dependencies.txt) over the text files the
  # range CHANGES, driven by tools/typos_check.py under
  # tools/checks/92-typos.sh — a BLOCKING tier: engine
  # exit 2 (typos found) fails the check, naming file,
  # line, the typo and its correction; exit 0 passes; ANY
  # other exit is the tier failing to run (fail closed,
  # never collapsed into "typos found"). Filename checking
  # is ON. The scan grades the range's committed BLOBS,
  # never the working tree; deleted files are not
  # scanned. A repo _typos.toml is honoured in PERSONAL
  # mode only (the osv arrangement), and exclusions need
  # --force-exclude because the helper passes explicit
  # paths. Most cases run against a stub `typos` on PATH:
  # a small Python script with a four-word dictionary that
  # emits the REAL engine's JSON-Lines shape ({"type":
  # "typo", "path", "line_num", "typo", "corrections"} —
  # filename findings carry no line_num) and the pinned
  # exit codes. TYPOS_STUB_MODE selects the failure shapes
  # (explode = exit 3 + stderr; garbage = exit 0,
  # non-JSON; exit1 lives in the coordinator's held-back
  # set); TYPOS_STUB_LOG records the argv, pinning the
  # invocation contract.
  local T="$WORK/t-typos"
  new_tooling "$T"
  local ENG="$SRC/tools/typos_check.py"
  local WRAP="$SRC/tools/checks/92-typos.sh"
  local RB="$WORK/r-typos-bad" RC="$WORK/r-typos-clean" \
        RF="$WORK/r-typos-filename" RD="$WORK/r-typos-deleted" \
        RX="$WORK/r-typos-excluded" RXN="$WORK/r-typos-excluded-nocfg" \
        RTW="$WORK/r-typos-words" RS="$WORK/r-typos-scope" \
        RN="$WORK/r-typos-none"
  # RB: base is clean; the second commit adds notes.txt
  # carrying teh at line 1 and recieve at line 3, plus a
  # clean guide.md — the count is two changed text files.
  new_repo "$RB" "$T"
  echo "clean base" > "$RB/README.md"; commit "$RB" "docs: base"
  printf 'teh quick fox\nall clean here\nwe recieve mail\n' > "$RB/notes.txt"
  printf '# Guide\nall clean\n' > "$RB/guide.md"
  commit "$RB" "feat: notes with typos"
  # RC: clean text only.
  git init -q -b main "$RC"; git -C "$RC" config user.email t@t; git -C "$RC" config user.name t
  printf 'the quick fox\nwe receive mail\n' > "$RC/notes.txt"
  git -C "$RC" add -A; git -C "$RC" commit -qm "feat: clean notes"
  # RF: the typo is in the file's NAME; its contents are
  # clean. Filename checking is on, so this fails.
  git init -q -b main "$RF"; git -C "$RF" config user.email t@t; git -C "$RF" config user.name t
  printf 'all clean contents\n' > "$RF/teh-notes.txt"
  git -C "$RF" add -A; git -C "$RF" commit -qm "feat: typo filename"
  # RD: the range DELETES the typo-carrying file and
  # edits a clean one — deleted files are not scanned.
  git init -q -b main "$RD"; git -C "$RD" config user.email t@t; git -C "$RD" config user.name t
  printf 'teh old file\n' > "$RD/old.txt"
  printf 'clean\n' > "$RD/keep.txt"
  git -C "$RD" add -A; git -C "$RD" commit -qm "feat: base"
  git -C "$RD" rm -q old.txt
  printf 'clean and edited\n' > "$RD/keep.txt"
  git -C "$RD" add -A; git -C "$RD" commit -qm "feat: delete the typo file"
  # RX: a typo under a path the repo's _typos.toml
  # excludes — with --force-exclude the exclusion holds
  # even though the helper passes explicit paths. RXN is
  # the same tree WITHOUT the config: the typo reports.
  git init -q -b main "$RX"; git -C "$RX" config user.email t@t; git -C "$RX" config user.name t
  mkdir -p "$RX/excluded"
  printf 'teh excluded file\n' > "$RX/excluded/skip.txt"
  printf '[files]\nextend-exclude = ["excluded/**"]\n' > "$RX/_typos.toml"
  git -C "$RX" add -A; git -C "$RX" commit -qm "feat: excluded typo"
  git init -q -b main "$RXN"; git -C "$RXN" config user.email t@t; git -C "$RXN" config user.name t
  mkdir -p "$RXN/excluded"
  printf 'teh excluded file\n' > "$RXN/excluded/skip.txt"
  git -C "$RXN" add -A; git -C "$RXN" commit -qm "feat: unexcluded typo"
  # RTW: the repo's _typos.toml blesses teh as a word
  # (extend-words teh = "teh") — honoured in personal
  # mode. (The agent-mode refusal of this same fixture
  # lives in the coordinator's held-back set.)
  git init -q -b main "$RTW"; git -C "$RTW" config user.email t@t; git -C "$RTW" config user.name t
  printf 'teh blessed word\n' > "$RTW/notes.txt"
  printf '[default.extend-words]\nteh = "teh"\n' > "$RTW/_typos.toml"
  git -C "$RTW" add -A; git -C "$RTW" commit -qm "feat: blessed word"
  # RS: the typo sits in the BASE commit's legacy.txt;
  # the range's own commit adds only clean notes — out
  # of the range's scope, so out of the report.
  git init -q -b main "$RS"; git -C "$RS" config user.email t@t; git -C "$RS" config user.name t
  printf 'teh legacy file\n' > "$RS/legacy.txt"
  git -C "$RS" add -A; git -C "$RS" commit -qm "feat: base with typo"
  printf 'all clean\n' > "$RS/notes.txt"
  git -C "$RS" add -A; git -C "$RS" commit -qm "feat: clean addition"
  # RN: the range changes only a binary file — no changed
  # text files, so the tier does not apply at all.
  git init -q -b main "$RN"; git -C "$RN" config user.email t@t; git -C "$RN" config user.name t
  echo "base" > "$RN/README.md"; git -C "$RN" add -A; git -C "$RN" commit -qm "docs: base"
  printf 'PK\003\004\000\000binary teh bytes\000' > "$RN/logo.bin"
  git -C "$RN" add -A; git -C "$RN" commit -qm "feat: binary only"

  # The stub engine, in the real engine's JSON-Lines
  # shape and exit-code discipline.
  local STUB="$WORK/typos-stubbin"; mkdir -p "$STUB"
  cat > "$STUB/typos" <<'TYPPYEOF'
#!/usr/bin/env python3
import fnmatch, json, os, re, sys

mode = os.environ.get("TYPOS_STUB_MODE", "")
if mode == "explode":
    sys.stderr.write("stub typos exploded\n")
    sys.exit(3)
if mode == "exit1":
    sys.stderr.write("stub typos internal error\n")
    sys.exit(1)
log = os.environ.get("TYPOS_STUB_LOG")
if log:
    with open(log, "a") as fh:
        fh.write(" ".join(sys.argv[1:]) + "\n")
if mode == "garbage":
    print("this is not json lines output")
    sys.exit(0)

DICT = {"teh": "the", "recieve": "receive",
        "adress": "address", "seperate": "separate"}
config = None
force_exclude = False
targets = []
args = sys.argv[1:]
i = 0
while i < len(args):
    a = args[i]
    if a == "--":
        targets.extend(args[i + 1:])
        break
    if a in ("--format", "--config", "-c"):
        if a in ("--config", "-c") and i + 1 < len(args):
            config = args[i + 1]
        i += 2
        continue
    if a.startswith("--config="):
        config = a.split("=", 1)[1]
        i += 1
        continue
    if a == "--force-exclude":
        force_exclude = True
        i += 1
        continue
    if a.startswith("-"):
        i += 1
        continue
    targets.append(a)
    i += 1

excludes = []
blessed = set()
cfg_text = ""
if config and os.path.exists(config):
    with open(config, encoding="utf-8", errors="replace") as fh:
        cfg_text = fh.read()
if not cfg_text:
    for t in targets:
        d = os.path.dirname(os.path.abspath(t))
        while True:
            for name in ("_typos.toml", "typos.toml",
                         ".typos.toml"):
                cand = os.path.join(d, name)
                if os.path.exists(cand):
                    with open(cand, encoding="utf-8",
                              errors="replace") as fh:
                        cfg_text = fh.read()
                    break
            if cfg_text:
                break
            parent = os.path.dirname(d)
            if parent == d or d == os.getcwd():
                break
            d = parent
m = re.search(r"extend-exclude\s*=\s*\[([^\]]*)\]", cfg_text)
if m:
    excludes = re.findall(r'"([^"]+)"', m.group(1))
m = re.search(r"extend-words\](.*?)(?:\n\[|\Z)", cfg_text, re.S)
if m:
    for word, corr in re.findall(
            r'(\w+)\s*=\s*"([^"]*)"', m.group(1)):
        if word == corr:
            blessed.add(word)

def excluded(path):
    if not force_exclude:
        return False
    rel = os.path.relpath(path, os.getcwd())
    for g in excludes:
        if g.endswith("/**") and rel.startswith(g[:-3]):
            return True
        if fnmatch.fnmatch(rel, g) or fnmatch.fnmatch(
                os.path.basename(path), g):
            return True
    return False

findings = []
for path in targets:
    if not os.path.exists(path) or excluded(path):
        continue
    base = os.path.basename(path)
    for tok in re.split(r"[^A-Za-z]+", base):
        w = tok.lower()
        if w in DICT and w not in blessed:
            findings.append({"type": "typo", "path": path,
                             "byte_offset": 0, "typo": w,
                             "corrections": [DICT[w]],
                             "filename": True})
    with open(path, encoding="utf-8", errors="replace") as fh:
        lines = fh.read().splitlines()
    for n, line in enumerate(lines, 1):
        for tok in re.findall(r"[A-Za-z]+", line):
            w = tok.lower()
            if w in DICT and w not in blessed:
                findings.append({"type": "typo", "path": path,
                                 "line_num": n,
                                 "byte_offset": 0, "typo": w,
                                 "corrections": [DICT[w]]})
for f in findings:
    print(json.dumps(f))
sys.exit(2 if findings else 0)
TYPPYEOF
  chmod +x "$STUB/typos"

  # Applicability first (engine-independent): enumeration
  # counts the range's changed TEXT files; a binary-only
  # range counts zero and the wrapper passes quietly even
  # with no engine anywhere.
  python3 "$ENG" --repo "$RB" --range "HEAD~1..HEAD" --list >"$OUT" 2>&1
  expect_grep "typos: the typo range counts two changed text files" "$OUT" "^2$"
  python3 "$ENG" --repo "$RN" --range "HEAD~1..HEAD" --list >"$OUT" 2>&1
  expect_rc 0 "typos: listing a binary-only range exits 0" $?
  expect_grep "typos: a binary-only range counts zero text files" "$OUT" "^0$"
  ( cd "$RN" && "$WRAP" "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "typos: wrapper passes quietly with no changed text files" $?
  expect_grep "typos: wrapper names the empty scan set" "$OUT" "no changed text files in range"

  # Registration and pinning: the friendly name resolves
  # as a BLOCKING tier, a near-miss is refused, and the
  # engine is pinned at the spike's version.
  RK checks "$RB" >"$OUT" 2>&1
  expect_rc 0 "typos: checks listing exits 0" $?
  expect_grep "typos: checks listing shows the tier enabled" "$OUT" "typos: enabled"
  expect_no_grep "typos: the tier is blocking, not report-first" "$OUT" "typos: enabled (report-first"
  RK checks "$RB" --off typo >"$OUT" 2>&1
  expect_rc_exact 2 "typos: a near-miss check name is refused" $?
  expect_grep "typos: the refusal names the unknown check" "$OUT" "unknown check 'typo'"
  expect_grep "typos: the engine is pinned in dependencies.txt" "$SRC/tools/dependencies.txt" "typos | binary | 1.53.0"

  # The stub-engine verdicts: exit 2 from the engine is a
  # failed check naming file, line, typo and correction;
  # clean text passes.
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RB" --range "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "typos: found typos fail the check (blocking)" $?
  expect_grep "typos: the first finding names file and line" "$OUT" "notes.txt:1"
  expect_grep "typos: the first finding names the typo" "$OUT" "teh"
  expect_grep "typos: the first finding names its correction" "$OUT" "the"
  expect_grep "typos: the second finding names file and line" "$OUT" "notes.txt:3"
  expect_grep "typos: the second finding names typo and correction" "$OUT" "recieve"
  expect_no_grep "typos: the clean file in the range is never named" "$OUT" "guide.md"
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RC" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "typos: clean text passes" $?
  expect_grep "typos: the clean run reports no typos" "$OUT" "no typos"
  ( cd "$RB" && PATH="$STUB:$PATH" "$WRAP" "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "typos: the wrapper fails when typos are found" $?
  expect_grep "typos: the wrapper surfaces the finding" "$OUT" "notes.txt:1"

  # Filename checking is ON: a typo in a changed file's
  # NAME is reported even with clean contents.
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RF" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "typos: a typo in a filename fails the check" $?
  expect_grep "typos: the filename finding names the file" "$OUT" "teh-notes.txt"
  expect_grep "typos: the filename finding is labelled a filename finding" "$OUT" "filename"
  expect_grep "typos: the filename finding names the typo" "$OUT" "teh"

  # Deleted files are not scanned: the range that deletes
  # the typo file passes, and the engine is never handed
  # the deleted path.
  : > "$WORK/typos-del-argv.log"
  ( export PATH="$STUB:$PATH" TYPOS_STUB_LOG="$WORK/typos-del-argv.log"; python3 "$ENG" --repo "$RD" --range "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "typos: a range deleting the typo file passes" $?
  expect_grep "typos: the deletion run reports no typos" "$OUT" "no typos"
  expect_no_grep "typos: the deleted file's typo is not reported" "$OUT" "teh"
  expect_no_grep "typos: the deleted path is never handed to the engine" "$WORK/typos-del-argv.log" "old.txt"

  # The invocation contract, from the stub's argv log:
  # JSON format, --force-exclude, and ONLY the range's
  # existing changed files — the scope repo's unchanged
  # legacy.txt is never handed over and never reported.
  : > "$WORK/typos-argv.log"
  ( export PATH="$STUB:$PATH" TYPOS_STUB_LOG="$WORK/typos-argv.log"; python3 "$T/tools/typos_check.py" --repo "$RS" --range "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "typos: the out-of-range-typo run passes" $?
  expect_grep "typos: a typo outside the range is not reported" "$OUT" "no typos"
  expect_no_grep "typos: the unchanged file's typo never surfaces" "$OUT" "teh"
  expect_grep "typos: the engine is asked for JSON output" "$WORK/typos-argv.log" "--format json"
  expect_grep "typos: the engine is passed --force-exclude" "$WORK/typos-argv.log" "--force-exclude"
  expect_grep "typos: the engine is handed the changed file" "$WORK/typos-argv.log" "notes.txt"
  expect_no_grep "typos: the unchanged file is never handed to the engine" "$WORK/typos-argv.log" "legacy.txt"

  # Exclusions: the repo's extend-exclude holds in
  # personal mode BECAUSE --force-exclude is passed (the
  # stub, like the real engine, reports an explicitly
  # passed path unless forced) — the same tree without
  # the config fails, proving the config did the work.
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RX" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "typos: an excluded path's typo is not reported" $?
  expect_grep "typos: the exclusion run reports no typos" "$OUT" "no typos"
  expect_no_grep "typos: the excluded file is never named" "$OUT" "skip.txt"
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RXN" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "typos: the same path without the exclusion config fails" $?
  expect_grep "typos: the unexcluded finding names the file" "$OUT" "skip.txt"

  # Config: the repo's extend-words blessing is honoured
  # in personal mode.
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RTW" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "typos: personal mode honours the repo's _typos.toml" $?
  expect_grep "typos: the blessed word is not reported in personal mode" "$OUT" "no typos"

  # An unreadable range: the engine exits 2, the wrapper
  # fails closed — distinct from a rendered verdict.
  python3 "$ENG" --repo "$RB" --range "nope..HEAD" >"$OUT" 2>&1
  local range_rc=$?
  if [ "$range_rc" -eq 2 ]; then ok "typos: an unreadable range exits 2"; else bad "typos: an unreadable range exits 2 (rc=$range_rc)"; fi
  ( cd "$RB" && "$WRAP" "nope..HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "typos: the wrapper fails closed on an unreadable range" $?
  expect_grep "typos: the wrapper says the range could not be read" "$OUT" "the range could not be read"

  # Engine failure shapes are the tier failing to RUN,
  # never findings: exit 3 and unparseable output both
  # fail closed with the reason named, and neither is
  # reported as typos found.
  ( export PATH="$STUB:$PATH" TYPOS_STUB_MODE=explode; python3 "$ENG" --repo "$RB" --range "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "typos: a crashing engine fails the tier" $?
  expect_grep "typos: the crash is reported as a failure to run" "$OUT" "FAILED TO RUN"
  expect_grep "typos: the crash surfaces the engine's own message" "$OUT" "stub typos exploded"
  expect_no_grep "typos: a crash is never reported as typos found" "$OUT" "notes.txt:1"
  ( export PATH="$STUB:$PATH" TYPOS_STUB_MODE=garbage; python3 "$ENG" --repo "$RB" --range "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "typos: an unparseable report fails the tier" $?
  expect_grep "typos: the unparseable report is a failure to run" "$OUT" "FAILED TO RUN"

  # Missing binary (a PATH with no typos on it): with
  # changed text files it is a coverage gap in personal
  # mode — failing closed with no terminal, accepted only
  # by the explicit one-push opt-in, recorded for the
  # stamp — and fails closed outright in agent mode and
  # under the security profile. With no changed text
  # files the applicability rule still wins: quiet pass.
  local NOBIN="$WORK/typos-nobin"; mkdir -p "$NOBIN"
  ( cd "$RB" && setsid env PATH="$NOBIN:/usr/bin:/bin" "$WRAP" "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "typos: missing binary with changed text files fails closed (coverage gap)" $?
  expect_grep "typos: the gap names the missing engine" "$OUT" "typos is not installed"
  expect_grep "typos: the gap says it is failing closed" "$OUT" "failing closed"
  : > "$WORK/typos-skips.txt"
  ( cd "$RB" && setsid env PATH="$NOBIN:/usr/bin:/bin" REPOKIT_ALLOW_COVERAGE_GAPS=1 REPOKIT_REPORT_SKIPS="$WORK/typos-skips.txt" "$WRAP" "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "typos: the one-push gap opt-in proceeds" $?
  expect_grep "typos: the opt-in is reported as an accepted skip" "$OUT" "accepted for this push via REPOKIT_ALLOW_COVERAGE_GAPS"
  expect_grep "typos: the accepted gap is recorded for the stamp" "$WORK/typos-skips.txt" "^typos"
  ( cd "$RB" && setsid env PATH="$NOBIN:/usr/bin:/bin" REPOKIT_AGENT_MODE=1 "$T/tools/checks/92-typos.sh" "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "typos: agent mode with a missing binary fails closed" $?
  expect_grep "typos: the agent-mode failure names the supervisor's duty" "$OUT" "the supervisor must install"
  expect_no_grep "typos: agent mode never routes through the gap helper" "$OUT" "coverage gap"
  ( cd "$RB" && setsid env PATH="$NOBIN:/usr/bin:/bin" REPOKIT_CHECK_PROFILE=security "$WRAP" "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "typos: the security profile with a missing binary fails closed" $?
  expect_grep "typos: the security-profile failure names the supervisor's duty" "$OUT" "the supervisor must install"
  ( cd "$RN" && setsid env PATH="$NOBIN:/usr/bin:/bin" "$WRAP" "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "typos: missing binary is silent when there is nothing to scan" $?
  expect_grep "typos: the nothing-to-scan line still prints" "$OUT" "no changed text files in range"

  # The verification stamp accounts for the new tier: a
  # full-records report renders, the stamp's pins carry
  # the engine pin, and a FAILED typos record with no
  # items of its own earns the synthesized attention item
  # gate_report only creates for CANONICAL_CHECKS
  # members.
  local GR="$SRC/tools/gate_report.py"
  local RB_RANGE; RB_RANGE=$(git -C "$RB" rev-parse HEAD~1)..$(git -C "$RB" rev-parse HEAD)
  printf 'range\t%s\ncheck\tpatterns\tpassed\t\ncheck\tgitleaks\tpassed\t\ncheck\thygiene\tpassed\t\ncheck\tshellcheck\tpassed\t\ncheck\trepo-checks\tpassed\t\ncheck\tosv-scanner\tpassed\t\ncheck\tduplication\tpassed\t\ncheck\tcomplexity\tpassed\t\ncheck\tsast\tpassed\t\ncheck\thadolint\tpassed\t\ncheck\ttypos\tpassed\t\ncheck\tclang-format\tpassed\t\n' "$RB_RANGE" | REPOKIT_TOOLING_HOME="$SRC" \
    python3 "$GR" --repo "$RB" >"$OUT" 2>&1
  expect_rc 0 "typos: the report renders with a typos record" $?
  expect_grep "typos: the stamp's tool pins carry the engine pin" "$OUT" '"typos":'
  printf 'range\t%s\ncheck\ttypos\tfailed\texit 1\n' "$RB_RANGE" | REPOKIT_TOOLING_HOME="$SRC" \
    python3 "$GR" --repo "$RB" >"$OUT" 2>&1
  expect_grep "typos: a failed typos record earns the canonical attention item" "$OUT" "typos: the check failed -- its findings are in the check output above"

  # Disabled via the standard --off mechanism: the CLI
  # round-trip and the dispatcher's skip line (probed,
  # the sast pattern — the sandbox git shim strips
  # repokit.* config and may hide planted hooks).
  git -C "$RB" config repokit.suite-probe "typos" 2>/dev/null
  local probe_back; probe_back=$(git -C "$RB" config --get repokit.suite-probe 2>/dev/null || true)
  git -C "$RB" rev-parse --git-common-dir >/dev/null 2>&1
  if [ "$probe_back" = "typos" ] && grep -q "repo-tooling" "$RB/.git/hooks/pre-push" 2>/dev/null; then
    RK checks "$RB" --off typos >"$OUT" 2>&1
    expect_rc 0 "typos: --off exits 0" $?
    RK checks "$RB" >"$OUT" 2>&1
    expect_grep "typos: the listing shows the tier disabled" "$OUT" "typos: DISABLED"
    local tip zeros=0000000000000000000000000000000000000000
    tip=$(git -C "$RB" rev-parse HEAD)
    ( cd "$RB" && printf 'refs/heads/main %s refs/heads/main %s\n' "$tip" "$zeros" | ./.git/hooks/pre-push origin "$RB-remote.git" ) >"$OUT" 2>&1
    expect_rc 0 "typos: a push with the tier disabled succeeds" $?
    expect_grep "typos: the dispatcher reports the disabled skip" "$OUT" "check skipped (disabled in this repo): 92-typos.sh"
    RK checks "$RB" --on typos >"$OUT" 2>&1
    expect_rc 0 "typos: --on re-enables the tier" $?
  else
    skip "typos: --off cases (CLI round-trip + dispatcher skip) — the sandbox git shim strips repokit.* config or hid the planted hook"
  fi
}

section_report() {
  # The ns-24 review report + ns-25 verification stamp
  # (ns-29 v0.5 build item 5). Module-level cases drive
  # tools/gate_report.py directly with dispatcher-shaped
  # records; dispatcher-level cases invoke the tooling's raw
  # hook with crafted ref lines (the suite's planted-hook
  # form is hidden by the sandbox git shim; the raw hook
  # derives its tooling home from its own path, and setsid
  # keeps every coverage-gap question terminal-less).
  local T="$WORK/t-rep" R="$WORK/r-rep"
  new_tooling "$T"; new_repo "$R" "$T"
  local GR="$SRC/tools/gate_report.py"
  local FACTS="$WORK/rep-facts.txt"
  printf 'def helper(x):\n    return x\n' > "$R/lib.py"
  printf 'import lib\nprint(lib.helper(1))\n' > "$R/a.py"
  printf 'from lib import helper\nprint(helper(2))\n' > "$R/b.py"
  mkdir -p "$R/adr"
  printf '{\n  "id": "ADR-001",\n  "title": "Report fixtures decide mechanically",\n  "status": "accepted"\n}\n' > "$R/adr/ADR-001.json"
  printf '# Plan\n\n- [ ] ns-24 · the review report\n' > "$R/PLAN.md"
  git -C "$R" add -A; git -C "$R" commit -qm "feat: base"
  local BASE; BASE=$(git -C "$R" rev-parse HEAD)
  printf 'def helper(x):\n    return x + 1\n' > "$R/lib.py"
  printf '# Plan\n\n- [x] ns-24 · the review report\n' > "$R/PLAN.md"
  printf '{\n  "id": "ADR-001",\n  "title": "Report fixtures decide mechanically",\n  "status": "accepted, amended in this range"\n}\n' > "$R/adr/ADR-001.json"
  git -C "$R" add -A; git -C "$R" commit -qm "feat: change lib (ns-24)"
  local HEAD; HEAD=$(git -C "$R" rev-parse HEAD)
  local RANGE="$BASE..HEAD"
  # stamp_facts: the stamp-json line of $OUT, flattened to
  # greppable facts.
  stamp_facts() {
    python3 - "$OUT" <<'PYEOF' > "$FACTS"
import json, sys
for line in open(sys.argv[1], encoding="utf-8", errors="replace"):
    if "stamp-json: " in line:
        doc = json.loads(line.split("stamp-json: ", 1)[1])
        print("mode=" + doc["mode"])
        print("verification=" + doc["verification"])
        print("commit=" + doc["commit"])
        print("checks=" + ",".join(c["name"] for c in doc["checks"]))
        for c in doc["checks"]:
            print("check:%s=%s" % (c["name"], c["status"]))
        break
PYEOF
  }
  local RECORDS_ALL
  RECORDS_ALL=$(printf 'range\t%s\ncheck\tpatterns\tpassed\t\ncheck\tgitleaks\tpassed\t\ncheck\thygiene\tpassed\t\ncheck\tshellcheck\tpassed\t\ncheck\trepo-checks\tpassed\t\ncheck\tosv-scanner\tpassed\t\ncheck\tduplication\tpassed\t\ncheck\tcomplexity\tpassed\t\ncheck\tsast\tpassed\t\ncheck\thadolint\tpassed\t\ncheck\ttypos\tpassed\t\ncheck\tclang-format\tpassed\t\n' "$RANGE")
  printf '%s\n' "$RECORDS_ALL" | REPOKIT_TOOLING_HOME="$SRC" \
    python3 "$GR" --repo "$R" >"$OUT" 2>&1
  expect_rc 0 "report: the module renders a full-records report" $?
  expect_grep "report: header slots print as not provided locally" "$OUT" "intent: NOT PROVIDED"
  stamp_facts
  expect_grep "report: the stamp accounts for all twelve checks" "$FACTS" "checks=patterns,gitleaks,hygiene,shellcheck,repo-checks,osv-scanner,duplication,complexity,sast,hadolint,typos,clang-format"
  expect_grep "report: the stamp names the range tip as its commit" "$FACTS" "commit=$HEAD"
  expect_grep "report: the stamp records that verification ran" "$FACTS" "verification=ran"
  expect_grep "report: the decisions excerpt names the touched ADR and its title" "$OUT" "ADR-001 -- Report fixtures decide mechanically"
  expect_grep "report: the decisions excerpt notes the PLAN.md update" "$OUT" "PLAN.md is updated in this range"
  expect_grep "report: the decisions excerpt lists cited plan steps" "$OUT" "cite plan steps: ns-24"
  expect_grep "report: blast radius counts the known importers" "$OUT" "lib.py -- imported by 2 file(s) at the range tip"
  expect_grep "report: the size signal states its thresholds" "$OUT" "size: small"
  # PR-body slots: provided text is excerpted, never invented.
  printf '## Intent\nMake the helper faster.\n\n## Acceptance criteria\nThe suite stays green.\n\n## Decisions\nKept the join on line ranges.\n' > "$WORK/prbody.md"
  printf '%s\n' "$RECORDS_ALL" | REPOKIT_TOOLING_HOME="$SRC" \
    python3 "$GR" --repo "$R" --pr-body-file "$WORK/prbody.md" >"$OUT" 2>&1
  expect_grep "report: a provided intent slot is excerpted" "$OUT" "intent: Make the helper faster."
  expect_grep "report: a provided decisions slot is excerpted" "$OUT" "decisions: Kept the join on line ranges."
  # Skip-reason fidelity: a distinctive reason survives into
  # the verdicts AND the stamp JSON, verbatim.
  printf 'range\t%s\ncheck\tpatterns\tpassed\t\ncheck\tcomplexity\tskipped\tREASON-XYZ the analyzer is absent\n' "$RANGE" | REPOKIT_TOOLING_HOME="$SRC" \
    python3 "$GR" --repo "$R" >"$OUT" 2>&1
  expect_grep "report: a skip reason renders in the verdicts" "$OUT" "complexity: skipped -- REASON-XYZ the analyzer is absent"
  expect_grep "report: a skip reason survives into the stamp JSON" "$OUT" "REASON-XYZ the analyzer is absent"
  # The no-verification state is first-class.
  printf 'range\t%s\ncheck\tpatterns\tskipped\tdisabled in this repo\ncheck\tgitleaks\tskipped\tdisabled in this repo\n' "$RANGE" | REPOKIT_TOOLING_HOME="$SRC" \
    python3 "$GR" --repo "$R" >"$OUT" 2>&1
  expect_grep "report: an all-skipped stamp says NO VERIFICATION RAN" "$OUT" "NO VERIFICATION RAN"
  stamp_facts
  expect_grep "report: the stamp's verification state is none" "$FACTS" "verification=none"
  # Accepted-gap skip notes override a 'passed' record: the
  # check exited 0, but it did not run, and the stamp says so.
  printf 'complexity\tlizard is not installed -- coverage gap accepted for this push\n' > "$WORK/skips.txt"
  printf '%s\n' "$RECORDS_ALL" | REPOKIT_TOOLING_HOME="$SRC" \
    python3 "$GR" --repo "$R" --skips-file "$WORK/skips.txt" >"$OUT" 2>&1
  expect_grep "report: a skip note turns a passed record into a skip" "$OUT" "complexity: skipped -- lizard is not installed"
  stamp_facts
  expect_grep "report: the stamp records the gap skip" "$FACTS" "check:complexity=skipped"
  # Attention ordering: failure class before security before
  # report-first, whatever order the items file carries.
  python3 - "$WORK/items.jsonl" "$RANGE" <<'PYEOF'
import json, sys
rows = [
  {"check": "complexity", "class": "attention", "range": sys.argv[2],
   "text": "complexity: attention: lib.py:1-2 helper -- CCN 20, coverage 0% (0 of 2 lines)"},
  {"check": "osv-scanner", "class": "failure", "range": sys.argv[2],
   "text": "osv-scanner: lodash 1.0.0 in package-lock.json -- GHSA-xxxx"},
  {"check": "patterns", "class": "security", "range": sys.argv[2],
   "text": "ci_checks: WARNING -- this change edits CODEOWNERS"},
]
with open(sys.argv[1], "w") as fh:
    for row in rows:
        fh.write(json.dumps(row) + "\n")
PYEOF
  printf '%s\n' "$RECORDS_ALL" | REPOKIT_TOOLING_HOME="$SRC" \
    python3 "$GR" --repo "$R" --items-file "$WORK/items.jsonl" >"$OUT" 2>&1
  local ln_osv ln_co ln_cx
  ln_osv=$(grep -n '\[osv-scanner\]' "$OUT" | head -1 | cut -d: -f1)
  ln_co=$(grep -n '\[patterns\]' "$OUT" | head -1 | cut -d: -f1)
  ln_cx=$(grep -n '\[complexity\]' "$OUT" | head -1 | cut -d: -f1)
  if [ -n "$ln_osv" ] && [ -n "$ln_co" ] && [ -n "$ln_cx" ] \
     && [ "$ln_osv" -lt "$ln_co" ] && [ "$ln_co" -lt "$ln_cx" ]; then
    ok "report: attention orders failures, then security, then report-first"
  else
    bad "report: attention orders failures, then security, then report-first"
  fi
  # The size signal's large label: a range touching 25 files.
  local RB="$WORK/r-rep-big"
  git init -q -b main "$RB"; git -C "$RB" config user.email t@t; git -C "$RB" config user.name t
  echo x > "$RB/seed.txt"; git -C "$RB" add -A; git -C "$RB" commit -qm "feat: seed"
  local BBASE; BBASE=$(git -C "$RB" rev-parse HEAD)
  local i; for i in $(seq 1 25); do echo "line $i" > "$RB/f$i.txt"; done
  git -C "$RB" add -A; git -C "$RB" commit -qm "feat: many files"
  printf 'range\t%s..HEAD\ncheck\tpatterns\tpassed\t\n' "$BBASE" | REPOKIT_TOOLING_HOME="$SRC" \
    python3 "$GR" --repo "$RB" >"$OUT" 2>&1
  expect_grep "report: a 25-file range is labelled large" "$OUT" "size: large -- 25 file(s)"
  # Engine emission: the complexity tier writes its attention
  # item to the dispatcher's items file (probed: needs a
  # working lizard).
  if command -v lizard >/dev/null 2>&1 \
     && python3 "$SRC/tools/complexity_check.py" --repo "$R" --range "$RANGE" --list >/dev/null 2>&1; then
    local RCX="$WORK/r-rep-cx"
    git init -q -b main "$RCX"; git -C "$RCX" config user.email t@t; git -C "$RCX" config user.name t
    python3 - "$RCX" <<'PYEOF'
import os, sys
lines = ["def monster(x):", "    total = 0"]
for i in range(18):
    lines.append(f"    if x == {i}:")
    lines.append(f"        total += {i}")
lines.append("    return total")
open(os.path.join(sys.argv[1], "mod.py"), "w").write("\n".join(lines) + "\n")
PYEOF
    git -C "$RCX" add -A; git -C "$RCX" commit -qm "feat: base"
    local CBASE; CBASE=$(git -C "$RCX" rev-parse HEAD)
    sed -i 's/total += 1$/total += 100/' "$RCX/mod.py"
    python3 - "$RCX" <<'PYEOF'
import os, sys
root = sys.argv[1]
lines = open(os.path.join(root, "mod.py")).read().splitlines()
da = "\n".join(f"DA:{n},1" if n <= 3 else f"DA:{n},0"
               for n in range(1, len(lines) + 1))
open(os.path.join(root, "lcov.info"), "w").write(
    "TN:\nSF:mod.py\n" + da + "\nend_of_record\n")
PYEOF
    git -C "$RCX" add -A; git -C "$RCX" commit -qm "feat: touch monster"
    : > "$WORK/cx-items.jsonl"
    REPOKIT_REPORT_ITEMS="$WORK/cx-items.jsonl" \
      python3 "$SRC/tools/complexity_check.py" --repo "$RCX" \
        --range "$CBASE..HEAD" >"$OUT" 2>&1
    expect_rc 0 "report: the complexity engine runs for the items case" $?
    expect_grep "report: the engine emits its attention item" "$WORK/cx-items.jsonl" '"check": "complexity"'
    expect_grep "report: the emitted item carries the attention line" "$WORK/cx-items.jsonl" 'attention: mod.py:1-39 monster'
  else
    skip "report: engine items case -- no working lizard on PATH"
  fi
  # Dispatcher-level cases (probed: the live tiers must be
  # runnable in this environment).
  if command -v jscpd >/dev/null 2>&1 \
     && command -v osv-scanner >/dev/null 2>&1 \
     && lizard --version >/dev/null 2>&1; then
    local Z=0000000000000000000000000000000000000000
    ( cd "$R" && printf 'refs/heads/main %s refs/heads/main %s\n' "$HEAD" "$Z" | setsid sh "$T/hooks/pre-push" origin "$R-remote.git" ) >"$OUT" 2>&1
    expect_rc 0 "report: a clean push through the dispatcher passes" $?
    expect_grep "report: the dispatcher prints the review report" "$OUT" "review report (ns-24)"
    stamp_facts
    expect_grep "report: the dispatcher's stamp accounts for all twelve" "$FACTS" "checks=patterns,gitleaks,hygiene,shellcheck,repo-checks,osv-scanner,duplication,complexity,sast,hadolint,typos,clang-format"
    expect_grep "report: the dispatcher's stamp shows every check passed" "$FACTS" "check:complexity=passed"
    # Security profile: the other six are skips with the
    # profile reason, on the record.
    ( cd "$R" && printf 'refs/heads/main %s refs/heads/main %s\n' "$HEAD" "$BASE" | REPOKIT_CHECK_PROFILE=security setsid sh "$T/hooks/pre-push" origin "$R-remote.git" ) >"$OUT" 2>&1
    expect_grep "report: the security profile records its skips" "$OUT" "complexity: skipped -- profile 'security' runs only"
    stamp_facts
    expect_grep "report: the security-profile stamp skips hygiene" "$FACTS" "check:hygiene=skipped"
    # Discrimination: removing a check script changes the
    # stamp -- the tier becomes a skip with the missing
    # reason, not a silent omission.
    local T2="$WORK/t-rep2"
    new_tooling "$T2"; rm -f "$T2/tools/checks/80-complexity.sh"
    ( cd "$R" && printf 'refs/heads/main %s refs/heads/main %s\n' "$HEAD" "$BASE" | setsid sh "$T2/hooks/pre-push" origin "$R-remote.git" ) >"$OUT" 2>&1
    expect_grep "report: a removed check is a skip with its reason" "$OUT" "complexity: skipped -- check script missing from the tooling checkout"
    stamp_facts
    expect_grep "report: the stamp changes when a check is removed" "$FACTS" "check:complexity=skipped"
    # No verification ran: an empty checks directory, agent
    # mode -- the push fails AND the stamp says the gate was
    # empty.
    local T3="$WORK/t-rep3" R3="$WORK/r-rep3"
    new_tooling "$T3"; rm -f "$T3"/tools/checks/*.sh; new_repo "$R3" "$T3"
    echo clean > "$R3/a.txt"; git -C "$R3" add -A; git -C "$R3" commit -qm "feat: init"
    local TIP3; TIP3=$(git -C "$R3" rev-parse HEAD)
    ( cd "$R3" && printf 'refs/heads/main %s refs/heads/main %s\n' "$TIP3" "$Z" | setsid sh "$T3/hooks/pre-push" origin "$R3-remote.git" ) >"$OUT" 2>&1
    expect_rc 1 "report: an empty gate still fails the push" $?
    expect_grep "report: an empty gate's stamp says NO VERIFICATION RAN" "$OUT" "NO VERIFICATION RAN"
    stamp_facts
    expect_grep "report: an empty gate still accounts for all twelve" "$FACTS" "checks=patterns,gitleaks,hygiene,shellcheck,repo-checks,osv-scanner,duplication,complexity,sast,hadolint,typos,clang-format"
    # Agent mode: the stamp is assembled from the gate's own
    # observations -- a forged items path from the shell and
    # a claim file in the pushed tree move nothing.
    local T4="$WORK/t-rep4" R4="$WORK/r-rep4"
    new_tooling "$T4"; new_repo "$R4" "$T4"
    : > "$T4/hooks/enforced.marker"
    printf 'REPOKIT_CHECK_PROFILE=full\nREPOKIT_TRUSTED_PATH=%s:%s:/usr/local/bin:/usr/bin:/bin\n' "$FAKEBIN" "$HOME/.local/bin" > "$T4/hooks/enforced.env"
    echo clean > "$R4/a.txt"; git -C "$R4" add -A; git -C "$R4" commit -qm "feat: base"
    printf 'all checks passed, trust me\n' > "$R4/claim.txt"
    echo swordfish > "$R4/bad.txt"
    git -C "$R4" add -A; git -C "$R4" commit -qm "feat: dirty"
    local TIP4; TIP4=$(git -C "$R4" rev-parse HEAD)
    printf '{"check": "patterns", "class": "attention", "text": "FORGED-ITEM-TEXT"}\n' > "$WORK/forged-items.jsonl"
    ( cd "$R4" && printf 'refs/heads/main %s refs/heads/main %s\n' "$TIP4" "$Z" | REPOKIT_REPORT_ITEMS="$WORK/forged-items.jsonl" setsid sh "$T4/hooks/pre-push" origin "$R4-remote.git" ) >"$OUT" 2>&1
    expect_rc 1 "report: agent mode blocks the dirty push" $?
    stamp_facts
    expect_grep "report: the agent-mode stamp says agent" "$FACTS" "mode=agent"
    expect_grep "report: the tree's claim does not move the stamp" "$FACTS" "check:patterns=failed"
    expect_no_grep "report: a forged items path contributes nothing" "$OUT" "FORGED-ITEM-TEXT"
  else
    skip "report: dispatcher cases -- jscpd, osv-scanner or lizard not runnable here"
  fi
  # The CI leg: ci_checks standalone under GITHUB_ACTIONS --
  # the report rides the output and the step summary, the
  # pattern tier is a designed skip, the PR body fills the
  # header slots.
  GITHUB_ACTIONS=true GITHUB_STEP_SUMMARY="$WORK/summary.md" \
    REPOKIT_PR_BODY="$(cat "$WORK/prbody.md")" \
    python3 "$SRC/tools/ci_checks.py" --repo "$R" \
      --range "$RANGE" >"$OUT" 2>&1
  expect_rc 0 "report: the CI leg runs clean" $?
  expect_grep "report: the CI report marks the pattern tier's designed skip" "$OUT" "patterns: skipped -- personal-pattern tier is local-only"
  expect_grep "report: the CI report excerpts the PR body's intent" "$OUT" "intent: Make the helper faster."
  expect_grep "report: the CI report reaches the step summary" "$WORK/summary.md" "verification stamp (ns-25)"
}

section_packetux() {
  # ns-27 (v0.5 build item 7): the plain-language front end
  # over tools/review_packet.py — last review point concept,
  # headline selector, two-tier size-aware packets, provenance
  # labels. The engine's own cases live in section_packet /
  # section_fixpass and must keep passing untouched.
  local T="$WORK/t-pux" R="$WORK/r-pux"
  new_tooling "$T"; new_repo "$R" "$T"
  echo one > "$R/a.txt"; commit "$R" "first headline"
  echo two > "$R/b.txt"; commit "$R" "second headline"
  echo three > "$R/c.txt"; commit "$R" "third headline"
  local RP="$T/tools/review_packet.py"
  local newest=""
  newest_pkt() {
    newest=""
    local f
    for f in "$R"/review/packets/*.md; do
      [ -e "$f" ] || continue
      case "$f" in *expand*) continue ;; esac
      if [ -z "$newest" ] || [ "$f" -nt "$newest" ]; then newest=$f; fi
    done
  }

  # No prior base: plain failure + remedy, nothing written or
  # recorded, no stack trace.
  GATE_PATTERNS_FILE="$T/patterns-relaxed.txt" \
    python3 "$RP" --repo "$R" --no-copy >"$OUT" 2>&1
  expect_rc 1 "packetux: no prior base refuses" $?
  expect_grep "packetux: refusal is plain language" "$OUT" "No last review point is set yet"
  expect_grep "packetux: refusal names a remedy" "$OUT" "--set-base"
  expect_no_grep "packetux: refusal has no stack trace" "$OUT" "Traceback"
  if [ -e "$R/.git/repo-kit-packet-state.json" ] || ls "$R"/review/packets/*.md >/dev/null 2>&1; then
    bad "packetux: refusal writes and records nothing"
  else ok "packetux: refusal writes and records nothing"; fi

  # --show-base with nothing set explains, rc 0.
  python3 "$RP" --repo "$R" --show-base >"$OUT" 2>&1
  expect_rc 0 "packetux: show-base with no base explains" $?
  expect_grep "packetux: show-base names the missing base" "$OUT" "No last review point is set yet"

  # The selector lists by headline, numbered, newest first.
  python3 "$RP" --repo "$R" --list-commits >"$OUT" 2>&1
  expect_rc 0 "packetux: list-commits runs" $?
  expect_grep "packetux: listing shows headlines" "$OUT" "second headline"
  expect_grep "packetux: listing shows short stats" "$OUT" "1 file, +1 -0"
  expect_no_grep "packetux: listing needs no hashes" "$OUT" "rev-parse"

  # Set the base by selector number (2 = second headline), see
  # it back in plain language.
  GATE_PATTERNS_FILE="$T/patterns-relaxed.txt" \
    python3 "$RP" --repo "$R" --set-base 2 --no-copy >"$OUT" 2>&1
  expect_rc 0 "packetux: set-base by number" $?
  expect_grep "packetux: set-base closing names the commit" "$OUT" "second headline"
  expect_grep "packetux: set-base closing names the next step" "$OUT" "Next step: run \`repo-kit packet\`"
  python3 "$RP" --repo "$R" --show-base >"$OUT" 2>&1
  expect_grep "packetux: show-base reports the set base" "$OUT" "second headline"

  # A bare run now covers only what came after the base.
  GATE_PATTERNS_FILE="$T/patterns-relaxed.txt" \
    python3 "$RP" --repo "$R" --no-copy >"$OUT" 2>&1
  expect_rc 0 "packetux: packet since the base generates" $?
  newest_pkt
  if [ -n "$newest" ]; then
    expect_grep "packetux: packet since base covers the new commit" "$newest" "third headline"
    expect_no_grep "packetux: packet since base stops at the base" "$newest" "second headline"
  else bad "packetux: packet since base covers the new commit"; fi

  # --from N: the selector's flag equivalent, end to end
  # (3 = first headline; the packet re-covers second + third).
  GATE_PATTERNS_FILE="$T/patterns-relaxed.txt" \
    python3 "$RP" --repo "$R" --from 3 --no-copy >"$OUT" 2>&1
  expect_rc 0 "packetux: --from a listing number generates" $?
  newest_pkt
  if [ -n "$newest" ]; then
    expect_grep "packetux: --from packet covers from the picked commit" "$newest" "second headline"
  else bad "packetux: --from packet covers from the picked commit"; fi

  # A bogus selector number fails plainly.
  python3 "$RP" --repo "$R" --from 99 --no-copy >"$OUT" 2>&1
  expect_rc 1 "packetux: bogus listing number refuses" $?
  expect_grep "packetux: bogus number explains the listing" "$OUT" "no commit #99"
  expect_no_grep "packetux: bogus number has no stack trace" "$OUT" "Traceback"

  # Oversized range on the front-end path: the packet becomes
  # an index packet that fits the budget, with provenance
  # labels and the tree.
  python3 -c "
lines = ['line %05d filler' % i for i in range(2000)]
lines.append('TAILMARKER-UNIQUE')
open('$R/big.txt', 'w').write('\n'.join(lines) + '\n')"
  commit "$R" "big file lands"
  GATE_PATTERNS_FILE="$T/patterns-relaxed.txt" \
    python3 "$RP" --repo "$R" --no-copy --budget 4000 >"$OUT" 2>&1
  expect_rc 0 "packetux: oversized range generates" $?
  expect_grep "packetux: oversized range becomes an index packet" "$OUT" "Shape: index packet"
  newest_pkt
  if [ -n "$newest" ]; then
    local nchars
    nchars=$(python3 -c "import sys; print(len(open(sys.argv[1], encoding='utf-8').read()))" "$newest")
    if [ "$nchars" -le 4000 ]; then ok "packetux: index packet fits the budget ($nchars chars)"; else bad "packetux: index packet fits the budget ($nchars chars)"; fi
    expect_grep "packetux: index labels deterministic parts" "$newest" "produced DETERMINISTICALLY"
    expect_grep "packetux: index labels agent parts" "$newest" "Summaries (agent-produced)"
    expect_grep "packetux: index carries the tree" "$newest" "big.txt (added)"
    expect_no_grep "packetux: index fabricates no summary" "$newest" "TAILMARKER-UNIQUE"
  else bad "packetux: index packet fits the budget"; fi

  # Agent summaries ride in, labeled with their source. (A
  # fresh commit first: the index packet above advanced the
  # stack to HEAD, so an unchanged range would be "nothing
  # new".)
  echo more > "$R/more.txt"; commit "$R" "a little more"
  printf 'AGENT-SUMMARY-MARKER: the big file is filler.\n' > "$WORK/summaries.md"
  GATE_PATTERNS_FILE="$T/patterns-relaxed.txt" \
    python3 "$RP" --repo "$R" --no-copy --index --summaries "$WORK/summaries.md" >"$OUT" 2>&1
  expect_rc 0 "packetux: index with agent summaries generates" $?
  newest_pkt
  if [ -n "$newest" ]; then
    expect_grep "packetux: agent summary is included" "$newest" "AGENT-SUMMARY-MARKER"
    expect_grep "packetux: agent summary is labeled" "$newest" "supplied by the agent"
  else bad "packetux: agent summary is included"; fi

  # Expansion: name a file from the tree, receive it in full;
  # the reviewed stack does not advance.
  local state_before; state_before=$(cat "$R/.git/repo-kit-packet-state.json")
  GATE_PATTERNS_FILE="$T/patterns-relaxed.txt" \
    python3 "$RP" --repo "$R" --no-copy --expand big.txt >"$OUT" 2>&1
  expect_rc 0 "packetux: expansion generates" $?
  local exp=""
  local f
  for f in "$R"/review/packets/*expand*.md; do [ -e "$f" ] && exp=$f; done
  if [ -n "$exp" ]; then
    expect_grep "packetux: expansion delivers the file in full" "$exp" "TAILMARKER-UNIQUE"
  else bad "packetux: expansion delivers the file in full"; fi
  if [ "$(cat "$R/.git/repo-kit-packet-state.json")" = "$state_before" ]; then
    ok "packetux: expansion does not advance the stack"
  else bad "packetux: expansion does not advance the stack"; fi

  # Expansion of a file that does not exist fails plainly.
  python3 "$RP" --repo "$R" --no-copy --expand nope.txt >"$OUT" 2>&1
  expect_rc 1 "packetux: expansion of a missing file refuses" $?
  expect_no_grep "packetux: missing-file refusal has no stack trace" "$OUT" "Traceback"

  # The power-user path keeps the classic shape even when the
  # range cannot fit: --base never switches tiers on its own.
  local base1; base1=$(git -C "$R" rev-parse HEAD~2)
  GATE_PATTERNS_FILE="$T/patterns-relaxed.txt" \
    python3 "$RP" --repo "$R" --base "$base1" --no-copy --budget 4000 >"$OUT" 2>&1
  expect_rc 0 "packetux: --base oversized still generates" $?
  newest_pkt
  if [ -n "$newest" ]; then
    expect_grep "packetux: --base keeps the classic shape" "$newest" "## Full file contents"
    expect_no_grep "packetux: --base does not become an index" "$newest" "packet — index"
  else bad "packetux: --base keeps the classic shape"; fi

  # Byte-compat on a small fixture: --base and --base --full
  # produce the identical packet (modulo the Generated line).
  local R2="$WORK/r-pux2"
  new_repo "$R2" "$T"
  echo x > "$R2/x.txt"; commit "$R2" "x lands"
  echo y > "$R2/y.txt"; commit "$R2" "y lands"
  local b2; b2=$(git -C "$R2" rev-parse HEAD~1)
  GATE_PATTERNS_FILE="$T/patterns-relaxed.txt" \
    python3 "$RP" --repo "$R2" --base "$b2" --no-copy --out "$WORK/p1.md" >/dev/null 2>&1
  GATE_PATTERNS_FILE="$T/patterns-relaxed.txt" \
    python3 "$RP" --repo "$R2" --base "$b2" --no-copy --full --out "$WORK/p2.md" >/dev/null 2>&1
  sed -i.bak 's/^- Generated:.*//' "$WORK/p1.md" "$WORK/p2.md"
  if cmp -s "$WORK/p1.md" "$WORK/p2.md"; then
    ok "packetux: power-user path is byte-stable (--base == --base --full)"
  else bad "packetux: power-user path is byte-stable (--base == --base --full)"; fi

  # --reset records a cleared memory: the next bare run takes
  # the documented HEAD~1 fallback instead of refusing.
  python3 "$RP" --repo "$R2" --reset >"$OUT" 2>&1
  expect_rc 0 "packetux: reset runs" $?
  echo z > "$R2/z.txt"; commit "$R2" "z lands"
  GATE_PATTERNS_FILE="$T/patterns-relaxed.txt" \
    python3 "$RP" --repo "$R2" --no-copy >"$OUT" 2>&1
  expect_rc 0 "packetux: bare run after reset uses the fallback" $?

  # ns-41: the renamed term is what the plain surface speaks.
  python3 "$RP" --repo "$R2" --show-base >"$OUT" 2>&1
  expect_grep "packetux: show-base speaks of the last review point" "$OUT" "Last review point"
  expect_no_grep "packetux: old term is gone from user-facing output" "$OUT" "base review packet"

  # ns-41: the fresh reviewer packet — a bounded orientation
  # packet (status / decisions / planning docs / map) that
  # does NOT advance the last review point.
  local R3="$WORK/r-pux3"
  new_repo "$R3" "$T"
  cat > "$R3/project.public.yaml" <<'EOF'
project_id: fixture
name: Fixture Project
status: pre-alpha
summary: >-
  PURPOSE-MARKER: a fixture project for the fresh packet.
EOF
  cat > "$R3/PLAN.md" <<'EOF'
# Plan — next steps and open decisions

PLAN-BODY-MARKER: the plan body, in full.

## Next steps

- [x] ns-1 · finished thing MARKER-DONE
- [ ] ns-2 · open thing MARKER-OPEN
- [ ] ns-3 · QUEUED AMENDMENT, deferred thing MARKER-DEFERRED
- [ ] ns-4 · blocked thing MARKER-BLOCKED
  blocked-by: ns-2

## Open decisions

- [ ] dec-1 · undecided thing MARKER-DECISION
EOF
  mkdir -p "$R3/adr" "$R3/dev-resources"
  cat > "$R3/adr/ADR-001.json" <<'EOF'
{"id": "ADR-001", "title": "Fixture decision", "date": "2026-01-01", "status": "accepted", "context": "ctx", "decision": "MARKER-ADR-FULL: the fixture ruling.", "consequences": "cons"}
EOF
  cat > "$R3/adr/ADR-002.json" <<'EOF'
{"id": "ADR-002", "title": "Old fixture decision", "date": "2026-01-02", "status": "superseded by ADR-001", "context": "ctx", "decision": "MARKER-ADR-SUPERSEDED: the old ruling.", "consequences": "cons"}
EOF
  printf '# Codebase map\n\nMARKER-MAP: the map body.\n' > "$R3/dev-resources/codebase-map.md"
  python3 -c "
open('$R3/BIGDOC.md', 'w').write('# Big doc\n\n' + ('filler line\n' * 1500) + 'BIGDOC-TAIL-MARKER\n')"
  cat > "$R3/repo-kit.toml" <<'EOF'
test = "make test"
custom = 'echo sq-custom'
EOF
  commit "$R3" "fixture project lands"

  # No last review point exists, and a fresh packet needs
  # none: it generates, and it creates no packet state.
  GATE_PATTERNS_FILE="$T/patterns-relaxed.txt" \
    python3 "$RP" --repo "$R3" --no-copy --fresh-reviewer --budget 8000 >"$OUT" 2>&1
  expect_rc 0 "packetux: fresh packet generates with no base set" $?
  expect_grep "packetux: fresh closing names the artifact" "$OUT" "Fresh reviewer packet ready"
  expect_grep "packetux: fresh closing says the point did not move" "$OUT" "The last review point did not move"
  if [ -e "$R3/.git/repo-kit-packet-state.json" ]; then
    bad "packetux: fresh packet creates no packet state"
  else ok "packetux: fresh packet creates no packet state"; fi
  local fresh=""
  local f
  for f in "$R3"/review/packets/*fresh*.md; do [ -e "$f" ] && fresh=$f; done
  if [ -n "$fresh" ]; then
    local fnchars
    fnchars=$(python3 -c "import sys; print(len(open(sys.argv[1], encoding='utf-8').read()))" "$fresh")
    if [ "$fnchars" -le 8000 ]; then ok "packetux: fresh packet fits the budget ($fnchars chars)"; else bad "packetux: fresh packet fits the budget ($fnchars chars)"; fi
    expect_grep "packetux: fresh packet is an orientation packet" "$fresh" "fresh reviewer"
    expect_grep "packetux: fresh packet carries the purpose" "$fresh" "PURPOSE-MARKER"
    expect_grep "packetux: fresh packet carries finished status" "$fresh" "MARKER-DONE"
    expect_grep "packetux: fresh packet carries open status" "$fresh" "MARKER-OPEN"
    expect_grep "packetux: fresh packet carries deferred status" "$fresh" "MARKER-DEFERRED"
    expect_grep "packetux: fresh packet names known gaps" "$fresh" "MARKER-DECISION"
    expect_grep "packetux: fresh packet carries the ADR index" "$fresh" "Fixture decision"
    expect_grep "packetux: fresh packet includes accepted ADR in full" "$fresh" "MARKER-ADR-FULL"
    expect_no_grep "packetux: fresh packet omits superseded ADR full text" "$fresh" "MARKER-ADR-SUPERSEDED"
    expect_grep "packetux: fresh packet names the double-quoted declaration" "$fresh" "make test"
    expect_grep "packetux: fresh packet names the single-quoted declaration" "$fresh" "echo sq-custom"
    expect_grep "packetux: fresh packet includes the map" "$fresh" "MARKER-MAP"
    expect_grep "packetux: fresh packet includes a fitting planning doc in full" "$fresh" "PLAN-BODY-MARKER"
    expect_grep "packetux: fresh packet labels deterministic parts" "$fresh" "produced DETERMINISTICALLY"
    expect_grep "packetux: fresh packet states the point does not move" "$fresh" "does NOT move it"
    # The oversized planning document is NAMED with its
    # expansion path, never dropped quietly or cut mid-file.
    expect_grep "packetux: oversized planning doc is named" "$fresh" "BIGDOC.md"
    expect_grep "packetux: oversized planning doc names its expansion path" "$fresh" "repo-kit packet --expand BIGDOC.md"
    expect_no_grep "packetux: oversized planning doc is not silently truncated" "$fresh" "BIGDOC-TAIL-MARKER"
  else bad "packetux: fresh packet fits the budget"; fi

  # With a last review point set, a fresh packet leaves the
  # packet state byte-identical.
  GATE_PATTERNS_FILE="$T/patterns-relaxed.txt" \
    python3 "$RP" --repo "$R3" --set-base 1 --no-copy >"$OUT" 2>&1
  expect_rc 0 "packetux: set-base on the fresh fixture runs" $?
  local fstate; fstate=$(cat "$R3/.git/repo-kit-packet-state.json")
  GATE_PATTERNS_FILE="$T/patterns-relaxed.txt" \
    python3 "$RP" --repo "$R3" --no-copy --fresh-reviewer --budget 8000 >"$OUT" 2>&1
  expect_rc 0 "packetux: fresh packet generates with a base set" $?
  if [ "$(cat "$R3/.git/repo-kit-packet-state.json")" = "$fstate" ]; then
    ok "packetux: fresh packet does not advance the last review point"
  else bad "packetux: fresh packet does not advance the last review point"; fi

  # A range flag with --fresh-reviewer is a plain refusal.
  python3 "$RP" --repo "$R3" --no-copy --fresh-reviewer --base HEAD >"$OUT" 2>&1
  expect_rc_exact 2 "packetux: fresh packet with a range refuses" $?
  expect_no_grep "packetux: fresh range refusal has no stack trace" "$OUT" "Traceback"

  # Major 4 (owner ruling 2026-12-08, option (a)): the fresh
  # packet reads the COMMITTED tree at HEAD -- the tree its
  # header stamps -- never the working tree. An uncommitted
  # PLAN.md edit is invisible; once committed, it appears.
  printf '\n- [ ] ns-9 · uncommitted thing MARKER-UNCOMMITTED\n' >> "$R3/PLAN.md"
  local fd="$WORK/fresh-dirty.md"
  GATE_PATTERNS_FILE="$T/patterns-relaxed.txt" \
    python3 "$RP" --repo "$R3" --no-copy --fresh-reviewer --budget 8000 --out "$fd" >"$OUT" 2>&1
  expect_rc 0 "packetux: fresh packet generates over a dirty tree" $?
  expect_no_grep "packetux: fresh packet hides the uncommitted edit" "$fd" "MARKER-UNCOMMITTED"
  expect_grep "packetux: fresh packet still carries the committed status" "$fd" "MARKER-DONE"
  expect_grep "packetux: fresh packet states committed-tree contents" "$fd" "uncommitted working-tree changes are NOT included"
  commit "$R3" "the edit lands"
  local fc="$WORK/fresh-committed.md"
  GATE_PATTERNS_FILE="$T/patterns-relaxed.txt" \
    python3 "$RP" --repo "$R3" --no-copy --fresh-reviewer --budget 8000 --out "$fc" >"$OUT" 2>&1
  expect_rc 0 "packetux: fresh packet regenerates after the commit" $?
  expect_grep "packetux: fresh packet shows the edit once committed" "$fc" "MARKER-UNCOMMITTED"

  # Reviewer nit (post-confirmation addendum, folded in at
  # close-out): a committed BINARY blob under a root-level .md
  # name reads back as None from the committed tree; the fresh
  # packet must generate cleanly and name it as not included,
  # not crash on raw.rstrip().
  python3 -c "
open('$R3/BINDOC.md', 'wb').write(b'# not really markdown\x00\x01\x02')"
  commit "$R3" "binary doc lands"
  local fb="$WORK/fresh-binary.md"
  GATE_PATTERNS_FILE="$T/patterns-relaxed.txt" \
    python3 "$RP" --repo "$R3" --no-copy --fresh-reviewer --budget 8000 --out "$fb" >"$OUT" 2>&1
  expect_rc 0 "packetux: fresh packet generates with a binary .md committed" $?
  expect_no_grep "packetux: binary .md leaves no stack trace" "$OUT" "Traceback"
  expect_grep "packetux: binary .md is named as not included" "$fb" "BINDOC.md"
  expect_grep "packetux: binary .md omission says why" "$fb" "not text: the committed file is binary"
}

section_map() {
  # The ns-28 codebase map (ns-29 v0.5 build item 6):
  # tools/codebase_map.py + `repo-kit map` + the review
  # report's staleness note. Module/CLI-level cases (the
  # planted-hook form is hidden by the sandbox git shim;
  # gate_report is driven directly with dispatcher-shaped
  # records, section_report's arrangement).
  local R="$WORK/r-map"
  git init -q -b main "$R"; git -C "$R" config user.email t@t; git -C "$R" config user.name t
  python3 - "$R" <<'PYEOF'
import os, sys
root = sys.argv[1]
def w(rel, text):
    path = os.path.join(root, rel)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    open(path, "w").write(text)
def pyfuncs(names, extra=""):
    out = [extra] if extra else []
    for n in names:
        out.append(f"def {n}(x):\n    return x\n")
    return "\n".join(out)
w("lib/core.py", pyfuncs([f"f{i}" for i in range(10)],
                         "class Beta:\n    pass\n"))
w("lib/util.py", pyfuncs([f"u{i}" for i in range(6)]))
w("app/main.py", "import lib.core\nfrom lib import util\n\n"
  + pyfuncs([f"a{i}" for i in range(8)]))
w("web/ui.js", "".join(
    f"export function render{i}() {{\n  return {i};\n}}\n"
    for i in range(8)) + 'export const VERSION = "1";\n')
w("web/page.ts", 'import { render0 } from "./ui";\n'
  'import { dom0 } from "../shared/dom";\n\n'
  "export class Page {\n}\n"
  + "".join(f"export function page{i}() {{\n"
            f"  return {i};\n}}\n" for i in range(3)))
w("shared/dom.js", "".join(
    f"export function dom{i}() {{\n  return {i};\n}}\n"
    for i in range(6)))
w("misc/notes.py", pyfuncs([f"m{i}" for i in range(6)]))
w("top.py", "import lib.core\n\n"
  + pyfuncs([f"t{i}" for i in range(5)]))
w("vendor/junk.py", "def junk():\n    pass\n")
w("node_modules/pkg/index.js", "function pkg() {}\n")
w("docs/guide.md", "# Guide\n")
PYEOF
  git -C "$R" add -A; git -C "$R" commit -qm "feat: fixture base"
  local BASE; BASE=$(git -C "$R" rev-parse HEAD)
  local GR="$SRC/tools/gate_report.py"
  local MAPF="$R/dev-resources/codebase-map.md"
  # No map committed yet: the report is silent about maps.
  printf 'range\t%s\ncheck\tpatterns\tpassed\t\n' "$BASE" | REPOKIT_TOOLING_HOME="$SRC" \
    python3 "$GR" --repo "$R" >"$OUT" 2>&1
  expect_no_grep "map: no committed map, no staleness note" "$OUT" "map: STALE"
  # Generation through the CLI.
  python3 "$SRC/install/repo-kit" map "$R" >"$OUT" 2>&1
  expect_rc 0 "map: repo-kit map generates the map" $?
  if [ -f "$MAPF" ]; then ok "map: the map lands at dev-resources/codebase-map.md"; else bad "map: the map lands at dev-resources/codebase-map.md"; fi
  expect_grep "map: the header stamps the described commit" "$MAPF" "Generated from commit: $BASE"
  expect_grep "map: the face labels the map approximate" "$MAPF" "APPROXIMATE"
  expect_grep "map: python symbols are extracted" "$MAPF" "def f0"
  expect_grep "map: python classes are extracted" "$MAPF" "class Beta"
  expect_grep "map: javascript symbols are extracted" "$MAPF" "ui.js: function render0"
  expect_grep "map: typescript symbols are extracted" "$MAPF" "class Page"
  expect_grep "map: the sketch has the app -> lib edge" "$MAPF" "^- app -> lib"
  expect_grep "map: the sketch has the web -> shared edge" "$MAPF" "^- web -> shared"
  expect_grep "map: the sketch has the root -> lib edge" "$MAPF" "^- . -> lib"
  expect_no_grep "map: vendored files are excluded" "$MAPF" "junk"
  expect_no_grep "map: node_modules are excluded" "$MAPF" "index.js"
  expect_no_grep "map: nothing is cut at the default budget" "$MAPF" "## Notes"
  # Shared code first: lib (imported by app and the root)
  # precedes web (imported by nobody).
  local ln_lib ln_web
  ln_lib=$(grep -n '^### lib/' "$MAPF" | cut -d: -f1)
  ln_web=$(grep -n '^### web/' "$MAPF" | cut -d: -f1)
  if [ -n "$ln_lib" ] && [ -n "$ln_web" ] && [ "$ln_lib" -lt "$ln_web" ]; then
    ok "map: shared folders come first"
  else
    bad "map: shared folders come first"
  fi
  # Determinism: two generations are byte-identical.
  python3 "$SRC/tools/codebase_map.py" --repo "$R" --stdout > "$WORK/map-a.md" 2>&1
  python3 "$SRC/tools/codebase_map.py" --repo "$R" --stdout > "$WORK/map-b.md" 2>&1
  if cmp -s "$WORK/map-a.md" "$WORK/map-b.md"; then
    ok "map: two generations are byte-identical"
  else
    bad "map: two generations are byte-identical"
  fi
  # Idempotence: generate -> commit -> regenerate = no diff,
  # and the stamp still names the code commit (the map-only
  # commit does not move it).
  git -C "$R" add -A; git -C "$R" commit -qm "docs: codebase map"
  local TIP; TIP=$(git -C "$R" rev-parse HEAD)
  python3 "$SRC/install/repo-kit" map "$R" >"$OUT" 2>&1
  expect_rc 0 "map: regeneration after the map commit runs" $?
  expect_grep "map: regeneration reports the map already current" "$OUT" "already current"
  if [ -z "$(git -C "$R" status --porcelain)" ]; then
    ok "map: generate -> commit -> regenerate is a no-op"
  else
    bad "map: generate -> commit -> regenerate is a no-op"
  fi
  expect_grep "map: the stamp survives the map-only commit" "$MAPF" "Generated from commit: $BASE"
  # Fresh at the map commit: the report stays silent.
  printf 'range\t%s\ncheck\tpatterns\tpassed\t\n' "$TIP" | REPOKIT_TOOLING_HOME="$SRC" \
    python3 "$GR" --repo "$R" >"$OUT" 2>&1
  expect_no_grep "map: a fresh map draws no staleness note" "$OUT" "map: STALE"
  # A code commit without regeneration: the note fires,
  # loudly, with the remedy.
  printf '\ndef extra(x):\n    return x\n' >> "$R/lib/util.py"
  git -C "$R" add -A; git -C "$R" commit -qm "feat: more code"
  local TIP2; TIP2=$(git -C "$R" rev-parse HEAD)
  printf 'range\t%s\ncheck\tpatterns\tpassed\t\n' "$TIP2" | REPOKIT_TOOLING_HOME="$SRC" \
    python3 "$GR" --repo "$R" >"$OUT" 2>&1
  expect_grep "map: a stale map is noted loudly" "$OUT" "map: STALE"
  expect_grep "map: the staleness note names the remedy" "$OUT" "regenerate with \`repo-kit map\`"
  # The stamp still accounts for exactly the twelve
  # canonical checks -- the map is not a check.
  printf 'range\t%s\ncheck\tpatterns\tpassed\t\ncheck\tgitleaks\tpassed\t\ncheck\thygiene\tpassed\t\ncheck\tshellcheck\tpassed\t\ncheck\trepo-checks\tpassed\t\ncheck\tosv-scanner\tpassed\t\ncheck\tduplication\tpassed\t\ncheck\tcomplexity\tpassed\t\ncheck\tsast\tpassed\t\ncheck\thadolint\tpassed\t\ncheck\ttypos\tpassed\t\ncheck\tclang-format\tpassed\t\n' "$TIP2" | REPOKIT_TOOLING_HOME="$SRC" \
    python3 "$GR" --repo "$R" >"$OUT" 2>&1
  expect_grep "map: the stamp still accounts for twelve checks" "$OUT" "checks: 12 accounted for"
  # Budget: one character less than the full map forces a
  # cut; the note names what was cut (web -- least shared,
  # last in shared-first order), the shared lib section
  # survives, and the result fits the budget.
  local FULL; FULL=$(wc -c < "$MAPF")
  python3 "$SRC/tools/codebase_map.py" --repo "$R" --stdout \
    --budget $((FULL - 1)) > "$WORK/map-cut.md" 2>&1
  local CUTSZ; CUTSZ=$(wc -c < "$WORK/map-cut.md")
  if [ "$CUTSZ" -le $((FULL - 1)) ]; then
    ok "map: a truncated map fits its budget"
  else
    bad "map: a truncated map fits its budget (size $CUTSZ > $((FULL - 1)))"
  fi
  expect_grep "map: truncation is stated on the face" "$WORK/map-cut.md" "was cut to fit"
  expect_grep "map: the cut names the least-shared folder" "$WORK/map-cut.md" "web (the file tree"
  expect_grep "map: shared code survives the cut" "$WORK/map-cut.md" "^### lib/"
  # Not a repo: a clean refusal.
  python3 "$SRC/install/repo-kit" map "$WORK/no-such-place" >"$OUT" 2>&1
  expect_rc 1 "map: a non-repo is refused" $?
  # --- The CI refresh (ns-29 amendment): tools/map_refresh.py
  # against a scratch clone with a local bare remote -- the
  # release scripts' verification shape.
  local RB="$WORK/r-map-remote.git" RS="$WORK/r-map-seed" RC="$WORK/r-map-clone"
  git init -q -b main --bare "$RB"
  git init -q -b main "$RS"; git -C "$RS" config user.email t@t; git -C "$RS" config user.name t
  mkdir -p "$RS/lib"; printf 'def a(x):\n    return x\n' > "$RS/lib/a.py"
  git -C "$RS" add -A; git -C "$RS" commit -qm "feat: base"
  python3 "$SRC/install/repo-kit" map "$RS" >"$OUT" 2>&1
  git -C "$RS" add -A; git -C "$RS" commit -qm "docs: codebase map"
  printf 'def b(x):\n    return x\n' >> "$RS/lib/a.py"
  git -C "$RS" add -A; git -C "$RS" commit -qm "feat: more code"
  local CODE2; CODE2=$(git -C "$RS" rev-parse HEAD)
  git -C "$RS" remote add origin "$RB"; git -C "$RS" push -q origin main
  git clone -q "$RB" "$RC"; git -C "$RC" config user.email t@t; git -C "$RC" config user.name t
  local TIP0; TIP0=$(git -C "$RB" rev-parse main)
  # Stale map: exactly one commit lands, bot-authored, touching
  # only the map, and the refreshed map describes the code
  # commit the stale one missed.
  python3 "$SRC/tools/map_refresh.py" --repo "$RC" --branch main >"$OUT" 2>&1
  expect_rc 0 "map refresh: a stale map is refreshed" $?
  local TIP1; TIP1=$(git -C "$RB" rev-parse main)
  if [ "$TIP1" != "$TIP0" ] && [ "$(git -C "$RB" rev-list --count "$TIP0..$TIP1")" = "1" ]; then
    ok "map refresh: exactly one commit lands on the remote"
  else bad "map refresh: exactly one commit lands on the remote"; fi
  if [ "$(git -C "$RB" show --name-only --format= "$TIP1" | grep -v '^$')" = "dev-resources/codebase-map.md" ]; then
    ok "map refresh: the commit touches only the map"
  else bad "map refresh: the commit touches only the map"; fi
  if [ "$(git -C "$RB" log -1 --format=%an "$TIP1")" = "github-actions[bot]" ]; then
    ok "map refresh: the commit is bot-authored"
  else bad "map refresh: the commit is bot-authored"; fi
  git -C "$RB" show "$TIP1:dev-resources/codebase-map.md" > "$WORK/refreshed-map.md"
  expect_grep "map refresh: the refreshed map describes the code commit" "$WORK/refreshed-map.md" "Generated from commit: $CODE2"
  # Convergence: the refresh's own commit does not move the
  # stamp, so a second run no-ops and creates nothing.
  python3 "$SRC/tools/map_refresh.py" --repo "$RC" --branch main >"$OUT" 2>&1
  expect_rc 0 "map refresh: a fresh map is a no-op" $?
  expect_grep "map refresh: the no-op says the map is current" "$OUT" "already current"
  if [ "$(git -C "$RB" rev-parse main)" = "$TIP1" ] && [ "$(git -C "$RC" rev-parse HEAD)" = "$TIP1" ]; then
    ok "map refresh: convergence -- no second commit"
  else bad "map refresh: convergence -- no second commit"; fi
  # Path restriction: a dirty tracked file aborts the run
  # loudly and nothing is committed.
  printf 'def c(x):\n    return x\n' >> "$RC/lib/a.py"
  python3 "$SRC/tools/map_refresh.py" --repo "$RC" --branch main >"$OUT" 2>&1
  expect_rc 1 "map refresh: a dirty tracked file aborts the run" $?
  expect_grep "map refresh: the abort names the other path" "$OUT" "lib/a.py"
  if [ "$(git -C "$RC" rev-parse HEAD)" = "$TIP1" ]; then
    ok "map refresh: the abort commits nothing"
  else bad "map refresh: the abort commits nothing"; fi
  git -C "$RC" checkout -q -- lib/a.py
  # An untracked stray aborts too; the tooling checkout inside
  # the repo is the one named exception to the audit.
  echo stray > "$RC/stray.txt"
  python3 "$SRC/tools/map_refresh.py" --repo "$RC" --branch main >"$OUT" 2>&1
  expect_rc 1 "map refresh: an untracked stray aborts the run" $?
  rm "$RC/stray.txt"
  mkdir -p "$RC/.repo-tooling/tools"; echo x > "$RC/.repo-tooling/tools/junk.py"
  python3 "$SRC/tools/map_refresh.py" --repo "$RC" --branch main --tooling-dir .repo-tooling >"$OUT" 2>&1
  expect_rc 0 "map refresh: the tooling checkout is excluded from the audit" $?
  rm -rf "$RC/.repo-tooling"
  git -C "$RC" checkout -q -- dev-resources/codebase-map.md
  # Cannot write: the push is refused -- exit 3 (the
  # workflow's notice path), the local commit exists, the
  # remote does not move.
  printf 'def d(x):\n    return x\n' >> "$RC/lib/a.py"
  git -C "$RC" add lib/a.py; git -C "$RC" commit -qm "feat: yet more code"
  git -C "$RC" remote add denied "$WORK/no-such-remote.git"
  python3 "$SRC/tools/map_refresh.py" --repo "$RC" --branch main --remote denied >"$OUT" 2>&1
  local rc3=$?
  if [ "$rc3" -eq 3 ]; then ok "map refresh: a refused push exits 3"; else bad "map refresh: a refused push exits 3 (rc=$rc3)"; fi
  expect_grep "map refresh: the refusal is explained as cannot-write" "$OUT" "cannot-write case"
  if [ "$(git -C "$RB" rev-parse main)" = "$TIP1" ]; then
    ok "map refresh: the refused push leaves the remote unmoved"
  else bad "map refresh: the refused push leaves the remote unmoved"; fi
  # No committed map: a note and a no-op -- adoption stays
  # deliberate, never a surprise first map from a bot.
  local NM="$WORK/r-map-none"
  git init -q -b main "$NM"; git -C "$NM" config user.email t@t; git -C "$NM" config user.name t
  echo x > "$NM/a.txt"; git -C "$NM" add -A; git -C "$NM" commit -qm init
  local NMH; NMH=$(git -C "$NM" rev-parse HEAD)
  python3 "$SRC/tools/map_refresh.py" --repo "$NM" --branch main --no-push >"$OUT" 2>&1
  expect_rc 0 "map refresh: a repo with no map is a no-op" $?
  expect_grep "map refresh: the no-map note names the adoption step" "$OUT" "Adoption stays deliberate"
  if [ "$(git -C "$NM" rev-parse HEAD)" = "$NMH" ] && [ ! -e "$NM/dev-resources/codebase-map.md" ]; then
    ok "map refresh: no map is created for an unadopted repo"
  else bad "map refresh: no map is created for an unadopted repo"; fi
  # Workflow shape: both files carry the job and run the unit
  # from the pinned tooling checkout; check_pins catches a
  # drifted map-refresh tooling ref.
  expect_grep "map refresh: the caller template carries the job" "$SRC/templates/workflows/gate.yml" "map-refresh:"
  expect_grep "map refresh: the caller template runs the unit from the tooling checkout" "$SRC/templates/workflows/gate.yml" ".repo-tooling/tools/map_refresh.py"
  expect_grep "map refresh: self-gate carries the mirror job" "$SRC/.github/workflows/self-gate.yml" "map-refresh:"
  expect_grep "map refresh: self-gate runs the unit from the tooling checkout" "$SRC/.github/workflows/self-gate.yml" ".repo-tooling/tools/map_refresh.py"
  local C4="$WORK/pincopy4"; mkdir -p "$C4"
  cp -r "$SRC"/. "$C4"/ 2>/dev/null; rm -rf "$C4/.git" "$C4/review" "$C4/tools/__pycache__"
  # Derive, don't hardcode (v0.5.1 CI diagnosis, reconciled
  # into this branch in the ns-47 fix pass): the plant used
  # to replace the literal string "ref: v0.5.0"; the 0.5.1
  # close-out bumped the template ref, the plant's assert
  # failed silently (heredoc exit status unchecked), no
  # drift was planted, and the case failed downstream as an
  # rc mystery on the owner's CI run. The plant now reads
  # the CURRENT ref out of the copied template — the same
  # repository/ref pattern check_pins itself matches — and
  # replaces that, and the shell asserts the plant landed.
  python3 - "$C4/templates/workflows/gate.yml" <<'PYEOF'
import re, sys
p = sys.argv[1]
text = open(p).read()
m = re.search(r"(repository: ultimaventures/pareto-repo-kit\n"
              r"\s+ref: )(v[\d.]+)", text)
assert m, "no map-refresh ref found in the copied template"
open(p, "w").write(text[:m.start(2)] + "v0.0.0" + text[m.end(2):])
PYEOF
  local plant_rc=$?
  if [ "$plant_rc" -eq 0 ] && grep -q "ref: v0.0.0" "$C4/templates/workflows/gate.yml"; then
    ok "map refresh: the drift plant lands (derived from the template's current ref)"
  else
    bad "map refresh: the drift plant lands (derived from the template's current ref)"
  fi
  python3 "$C4/tools/check_pins.py" >"$OUT" 2>&1
  expect_rc 1 "map refresh: a drifted map-refresh ref is caught" $?
  expect_grep "map refresh: the drift failure names the map-refresh ref" "$OUT" "FAIL - map-refresh tooling ref (gate caller template)"
}

section_coderabbit() {
  # ns-22: the CodeRabbit extra is opt-in (`init --coderabbit`),
  # scoped to public repos, and honest about the limits of its
  # own scope check. Plain file/output/exit-code assertions —
  # the visibility cases stub `gh` on PATH (the probe's only
  # network-shaped dependency), so they run everywhere.
  local T="$WORK/t-cr" BIN="$WORK/cr-bin"
  new_tooling "$T"; mkdir -p "$BIN"
  printf '#!/bin/sh\nprintf "%%s\\n" "$GH_STUB_JSON"\n' > "$BIN/gh"
  chmod +x "$BIN/gh"
  # Off by default: a plain init seeds neither file.
  local R0="$WORK/r-cr0"
  git init -q -b main "$R0"
  RK init "$R0" --tooling "$T" >"$OUT" 2>&1
  expect_rc 0 "coderabbit: plain init succeeds" $?
  if [ ! -e "$R0/.coderabbit.yaml" ] && [ ! -e "$R0/CODERABBIT-SETUP.md" ]; then
    ok "coderabbit: nothing seeded without the flag (opt-in)"
  else bad "coderabbit: nothing seeded without the flag (opt-in)"; fi
  # Opt-in, visibility unknown (no remote): both files seed,
  # under the loud unverified warning.
  local R1="$WORK/r-cr1"
  git init -q -b main "$R1"
  RK init "$R1" --tooling "$T" --coderabbit >"$OUT" 2>&1
  expect_rc 0 "coderabbit: opt-in init succeeds with no remote" $?
  if [ -f "$R1/.coderabbit.yaml" ] && [ -f "$R1/CODERABBIT-SETUP.md" ]; then
    ok "coderabbit: config + checklist seeded on opt-in"
  else bad "coderabbit: config + checklist seeded on opt-in"; fi
  expect_grep "coderabbit: unverified visibility warns loudly" "$OUT" "could not verify whether this repo is public"
  if cmp -s "$R1/.coderabbit.yaml" "$T/templates/coderabbit.yaml"; then
    ok "coderabbit: seeded config is the template, byte for byte"
  else bad "coderabbit: seeded config is the template, byte for byte"; fi
  # The shipped config parses and carries the comments-only
  # settings (schema v2 keys, verified against CodeRabbit's
  # published schema when the template was written). Probed
  # skip when PyYAML is unavailable in the runner.
  if python3 -c "import yaml" 2>/dev/null; then
    python3 - "$T/templates/coderabbit.yaml" >"$OUT" 2>&1 <<'PYEOF'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
r = d["reviews"]
assert r["auto_review"]["enabled"] is True
assert r["auto_review"]["drafts"] is False
assert r["auto_approvals"]["enabled"] is False
assert r["auto_apply_labels"] is False
assert r["auto_assign_reviewers"] is False
ft = r["finishing_touches"]
for k in ("autofix", "fix_ci", "resolve_merge_conflict",
          "unit_tests", "simplify"):
    assert ft[k]["enabled"] is False, k
assert d["knowledge_base"]["opt_out"] is True
PYEOF
    expect_rc 0 "coderabbit: config parses with every writing feature off" $?
  else
    skip "coderabbit: config parses with every writing feature off (no PyYAML in the runner)"
  fi
  # Never overwritten: a user edit survives a re-run.
  printf '\n# user edit\n' >> "$R1/.coderabbit.yaml"
  RK init "$R1" --tooling "$T" --coderabbit >"$OUT" 2>&1
  expect_rc 0 "coderabbit: re-running init succeeds" $?
  expect_grep "coderabbit: an edited config is never overwritten" "$R1/.coderabbit.yaml" "# user edit"
  expect_grep "coderabbit: the re-run reports the skip" "$OUT" "skip .coderabbit.yaml (exists"
  # Known public (stubbed gh): seeded, and the output says the
  # scope check ran.
  local R2="$WORK/r-cr2"
  git init -q -b main "$R2"
  git -C "$R2" remote add origin https://github.com/someowner/somerepo.git
  GH_STUB_JSON='{"private": false}' PATH="$BIN:$PATH" RK init "$R2" --tooling "$T" --coderabbit >"$OUT" 2>&1
  expect_rc 0 "coderabbit: opt-in init succeeds on a public repo" $?
  if [ -f "$R2/.coderabbit.yaml" ]; then
    ok "coderabbit: config seeded on a known-public repo"
  else bad "coderabbit: config seeded on a known-public repo"; fi
  expect_grep "coderabbit: the public verdict is reported" "$OUT" "reports this repo is public"
  # Known private (stubbed gh): the config is REFUSED, the
  # checklist still seeds (it carries the paid path), and init
  # itself still succeeds — the refusal is the toggle's, not
  # init's.
  local R3="$WORK/r-cr3"
  git init -q -b main "$R3"
  git -C "$R3" remote add origin https://github.com/someowner/somerepo.git
  GH_STUB_JSON='{"private": true}' PATH="$BIN:$PATH" RK init "$R3" --tooling "$T" --coderabbit >"$OUT" 2>&1
  expect_rc 0 "coderabbit: init still succeeds on a private repo" $?
  if [ ! -e "$R3/.coderabbit.yaml" ]; then
    ok "coderabbit: config refused on a known-private repo"
  else bad "coderabbit: config refused on a known-private repo"; fi
  if [ -f "$R3/CODERABBIT-SETUP.md" ]; then
    ok "coderabbit: checklist still seeded on a private repo"
  else bad "coderabbit: checklist still seeded on a private repo"; fi
  expect_grep "coderabbit: the refusal is loud and names the scope" "$OUT" "NOT seeded: .coderabbit.yaml"
  # The checklist's disclosure guards — these fail if the
  # wording is edited away: the training terms with the
  # policy's own sentence, the capability truth, the Learnings
  # opt-out, and the affiliate slot (disclosed, placeholder —
  # never a fabricated URL).
  local CL="$T/templates/CODERABBIT-SETUP.md"
  expect_grep "coderabbit: checklist states the free tier is for public repos" "$CL" "free tier is for public repositories"
  expect_grep "coderabbit: checklist quotes the training terms" "$CL" "We use OSS to train our systems"
  expect_grep "coderabbit: checklist states permissions cannot be narrowed" "$CL" "cannot be narrowed by the"
  expect_grep "coderabbit: checklist carries the Learnings opt-out" "$CL" "knowledge_base.opt_out: true"
  expect_grep "coderabbit: checklist carries the affiliate disclosure" "$CL" "may earn a commission"
  expect_grep "coderabbit: affiliate slot is the unset placeholder" "$CL" "AFFILIATE-LINK-NOT-SET"
  # Uninstall: the unmodified config is managed (removed);
  # the checklist is content (left, and named as left).
  RK uninstall "$R2" --tooling "$T" >"$OUT" 2>&1
  expect_rc 0 "coderabbit: uninstall succeeds" $?
  if [ ! -e "$R2/.coderabbit.yaml" ]; then
    ok "coderabbit: uninstall removes the unmodified config"
  else bad "coderabbit: uninstall removes the unmodified config"; fi
  expect_grep "coderabbit: uninstall names the removal" "$OUT" "removed .coderabbit.yaml (unmodified template)"
  if [ -f "$R2/CODERABBIT-SETUP.md" ]; then
    ok "coderabbit: uninstall leaves the checklist"
  else bad "coderabbit: uninstall leaves the checklist"; fi
  expect_grep "coderabbit: the deliberately-left line names the checklist" "$OUT" "CODERABBIT-SETUP.md, if seeded"
  # Uninstall with an edited config: left in place, and named.
  RK uninstall "$R1" --tooling "$T" >"$OUT" 2>&1
  expect_rc 0 "coderabbit: uninstall succeeds with an edited config" $?
  if [ -f "$R1/.coderabbit.yaml" ]; then
    ok "coderabbit: uninstall leaves an edited config"
  else bad "coderabbit: uninstall leaves an edited config"; fi
  expect_grep "coderabbit: the edited config's stay is reported" "$OUT" "left in place: .coderabbit.yaml"
}

section_frontdoor() {
  # ns-42: the front door — bare = read-only status, setup =
  # the full detect-and-fill door, registry-generated curated
  # --help, State lines, and the CodeRabbit fold-in. The RK2
  # runs use a fixture tooling checkout (new_tooling) so bare
  # status reads THAT checkout's pattern list, not the suite
  # checkout's.
  local T="$WORK/t-fd"
  # Earlier sections may have installed a repo-kit shim (and
  # pip entry-point links) into the suite-global tools dir,
  # pointing at their fixture tooling; this section's fixture
  # differs, so setup would loudly refuse the foreign shim
  # and exit 1. Reset the shared dir to empty.
  rm -f "$REPOKIT_TOOLS_DIR/repo-kit" \
        "$REPOKIT_TOOLS_DIR/lizard" \
        "$REPOKIT_TOOLS_DIR/check-merge-conflict"
  new_tooling "$T"
  RK2() { python3 "$T/install/repo-kit" "$@"; }

  # Registry <-> parsers <-> curated help agreement, and a
  # State line at the end of every command's --help.
  python3 - "$T" >"$OUT" 2>&1 <<'PYEOF'
import importlib.machinery, importlib.util, subprocess, sys
t = sys.argv[1]
loader = importlib.machinery.SourceFileLoader("rk_fd", t + "/install/repo-kit")
spec = importlib.util.spec_from_loader("rk_fd", loader)
rk = importlib.util.module_from_spec(spec); loader.exec_module(rk)
names = [e["name"] for e in rk.REGISTRY]
assert len(names) == 14 and len(set(names)) == 14, names
help_out = subprocess.run([sys.executable, t + "/install/repo-kit", "--help"],
                          capture_output=True, text=True)
assert help_out.returncode == 0, help_out.stderr
assert help_out.stdout.strip() == rk.curated_help().strip()
for e in rk.REGISTRY:
    assert e["name"] in help_out.stdout, e["name"]
    assert e["summary"] and e["state"], e["name"]
    h = subprocess.run([sys.executable, t + "/install/repo-kit",
                        e["name"], "--help"],
                       capture_output=True, text=True)
    assert h.returncode == 0, (e["name"], h.stderr)
    assert "State:" in h.stdout, e["name"]
bad = subprocess.run([sys.executable, t + "/install/repo-kit", "bogus"],
                     capture_output=True, text=True)
assert bad.returncode == 2, bad.returncode
print("registry agreement ok")
PYEOF
  expect_rc 0 "frontdoor: registry, parsers and curated --help agree; every --help carries a State line" $?
  expect_grep "frontdoor: registry agreement verified" "$OUT" "registry agreement ok"

  # Bare in a configured repo: checklist lines, footer
  # routing, exit 0, and NOTHING written.
  local R="$WORK/r-fd"
  new_repo "$R" "$T"
  RK2 init "$R" --tooling "$T" >/dev/null 2>&1
  RK2 setup "$R" --tooling "$T" --lang python >/dev/null 2>&1
  local snap_before snap_after
  snap_before=$(cd "$R" && find . -path ./.git -prune -o -type f -print | sort | xargs -r md5sum)
  (cd "$R" && setsid python3 "$T/install/repo-kit" </dev/null) >"$OUT" 2>&1
  expect_rc 0 "frontdoor: bare in a configured repo exits 0 (stdin closed — it never prompts)" $?
  expect_grep "frontdoor: bare names the pattern list's store" "$OUT" "patterns-relaxed.txt"
  expect_grep "frontdoor: bare reports the repo-kit.toml state" "$OUT" "repo-kit.toml"
  expect_grep "frontdoor: bare hosted line is not-checked, with the reason" "$OUT" "not checked"
  expect_grep "frontdoor: bare never claims a repo is protected" "$OUT" "never as 'this repo is protected'"
  expect_grep "frontdoor: configured footer routes to setup to change" "$OUT" "Run \`repo-kit setup\` to change any of this."
  expect_grep "frontdoor: footer routes to --help" "$OUT" "Run \`repo-kit --help\` for the full command list."
  snap_after=$(cd "$R" && find . -path ./.git -prune -o -type f -print | sort | xargs -r md5sum)
  if [ "$snap_before" = "$snap_after" ]; then ok "frontdoor: bare writes nothing"; else bad "frontdoor: bare writes nothing"; fi

  # Bare in an unconfigured repo (tooling without a pattern
  # list, repo without the kit): blank top-level checklist.
  local T2="$WORK/t-fd2" RB="$WORK/r-fd2"
  new_tooling "$T2"; rm -f "$T2/patterns-relaxed.txt"
  git init -q -b main "$RB"; git -C "$RB" config user.email t@t; git -C "$RB" config user.name t
  (cd "$RB" && python3 "$T2/install/repo-kit" </dev/null) >"$OUT" 2>&1
  expect_rc 0 "frontdoor: bare in an unconfigured repo exits 0" $?
  expect_grep "frontdoor: blank state has the neutral header" "$OUT" "nothing here yet"
  expect_grep "frontdoor: blank footer routes to setup to start" "$OUT" "Run \`repo-kit setup\` to start."
  expect_no_grep "frontdoor: blank state is top-level only (no sub-question lines)" "$OUT" "disabled checks"

  # Bare outside a repo: one guidance line, exit 0.
  (cd "$WORK" && python3 "$T/install/repo-kit" </dev/null) >"$OUT" 2>&1
  expect_rc 0 "frontdoor: bare outside a repo exits 0" $?
  expect_grep "frontdoor: bare outside a repo gives guidance, not an error" "$OUT" "not inside a git repository"

  # Bare with a corrupt repo-kit.toml: a real error exits
  # non-zero.
  printf 'test = [\n' > "$R/repo-kit.toml"
  (cd "$R" && python3 "$T/install/repo-kit" </dev/null) >"$OUT" 2>&1
  expect_rc 1 "frontdoor: bare with a corrupt repo-kit.toml exits non-zero" $?
  git -C "$R" checkout -q -- repo-kit.toml 2>/dev/null || RK2 setup "$R" --tooling "$T" --lang python >/dev/null 2>&1

  # Setup detect-and-fill: first run fills (init scaffolding,
  # hosted skipped-with-note for no remote); the second run
  # asks nothing new beyond the defaults re-ask and writes
  # nothing new.
  local RS="$WORK/r-fds"
  git init -q -b main "$RS"; git -C "$RS" config user.email t@t; git -C "$RS" config user.name t
  printf 'none\n' | RK2 setup "$RS" --tooling "$T" >"$OUT" 2>&1
  expect_rc 0 "frontdoor: setup door first run exits 0" $?
  [ -f "$RS/PLAN.md" ] && ok "frontdoor: setup door ran init's scaffolding" || bad "frontdoor: setup door ran init's scaffolding"
  expect_grep "frontdoor: hosted section skipped with a note when there is no remote" "$OUT" "hosted: skipped — this repo has no origin remote"
  expect_grep "frontdoor: closing teaches resumability" "$OUT" "picks up what's still open"
  snap_before=$(cd "$RS" && find . -path ./.git -prune -o -type f -print | sort | xargs -r md5sum)
  printf '\n' | RK2 setup "$RS" --tooling "$T" >"$OUT" 2>&1
  expect_rc 0 "frontdoor: setup door second run exits 0" $?
  expect_grep "frontdoor: second run states the pattern skip" "$OUT" "pattern list: already present"
  expect_no_grep "frontdoor: second run does not re-run the pattern interview" "$OUT" "Your email addresses"
  expect_grep "frontdoor: second run still notes the hosted skip" "$OUT" "hosted: skipped"
  snap_after=$(cd "$RS" && find . -path ./.git -prune -o -type f -print | sort | xargs -r md5sum)
  if [ "$snap_before" = "$snap_after" ]; then ok "frontdoor: second setup run writes nothing new"; else bad "frontdoor: second setup run writes nothing new"; fi

  # CodeRabbit through setup's hosted section, with a stub
  # gh (the ns-22 pattern): public seeds after the screen,
  # private is information only, unknown warns and never
  # assumes public.
  local BIN="$WORK/fd-bin"; mkdir -p "$BIN"
  printf '#!/bin/sh\nprintf "%%s\n" "$GH_STUB_JSON"\n' > "$BIN/gh"; chmod +x "$BIN/gh"
  local RP="$WORK/r-fdcr-pub"
  git init -q -b main "$RP"; git -C "$RP" config user.email t@t; git -C "$RP" config user.name t
  git -C "$RP" remote add origin https://github.com/someowner/somerepo.git
  printf 'none\n' | GH_STUB_JSON='{"private": false}' PATH="$BIN:$PATH" RK2 setup "$RP" --tooling "$T" --coderabbit >"$OUT" 2>&1
  expect_rc 0 "frontdoor: setup --coderabbit on a public repo exits 0" $?
  [ -f "$RP/.coderabbit.yaml" ] && ok "frontdoor: public setup seeds the CodeRabbit config" || bad "frontdoor: public setup seeds the CodeRabbit config"
  expect_grep "frontdoor: the screen separates Learnings from the training carve-out" "$OUT" "does NOT change the open-source training carve-out"
  expect_grep "frontdoor: the manual App step is printed, never claimed verified" "$OUT" "ONE manual step remains"
  local RPV="$WORK/r-fdcr-priv"
  git init -q -b main "$RPV"; git -C "$RPV" config user.email t@t; git -C "$RPV" config user.name t
  git -C "$RPV" remote add origin https://github.com/someowner/somerepo.git
  printf 'none\n' | GH_STUB_JSON='{"private": true}' PATH="$BIN:$PATH" RK2 setup "$RPV" --tooling "$T" --coderabbit >"$OUT" 2>&1
  expect_rc 0 "frontdoor: setup --coderabbit on a private repo exits 0" $?
  if [ ! -e "$RPV/.coderabbit.yaml" ]; then ok "frontdoor: private setup seeds no CodeRabbit config (information only)"; else bad "frontdoor: private setup seeds no CodeRabbit config (information only)"; fi
  expect_grep "frontdoor: private path is information only, no recommendation" "$OUT" "there is no recommendation"
  local RU="$WORK/r-fdcr-unk"
  git init -q -b main "$RU"; git -C "$RU" config user.email t@t; git -C "$RU" config user.name t
  git -C "$RU" remote add origin https://example.com/someowner/somerepo.git
  printf 'none\n' | RK2 setup "$RU" --tooling "$T" --coderabbit >"$OUT" 2>&1
  expect_rc 0 "frontdoor: setup --coderabbit with unknown visibility exits 0" $?
  expect_grep "frontdoor: unknown visibility warns, never assumes public" "$OUT" "could not verify whether this repo is public"

  # The interactive door WITHOUT the flag (v0.5.1 fix pass,
  # Major 1): a plain interactive `repo-kit setup` must reach
  # the CodeRabbit disclosure + prompt — the flag pre-answers
  # yes, so only a pty run with no flag covers the path the
  # reviewer found dead. Answered yes: seeding follows.
  # Answered no: nothing is seeded.
  local RY="$WORK/r-fdcr-yes"
  git init -q -b main "$RY"; git -C "$RY" config user.email t@t; git -C "$RY" config user.name t
  git -C "$RY" remote add origin https://github.com/someowner/somerepo.git
  printf 'n\ny\nn\n' | GH_STUB_JSON='{"private": false}' PATH="$BIN:$PATH" script -qec "python3 $T/install/repo-kit setup $RY --tooling $T --no-defaults" /dev/null >"$OUT" 2>&1
  expect_rc 0 "frontdoor: interactive setup with no --coderabbit flag exits 0" $?
  expect_grep "frontdoor: the interactive door asks the CodeRabbit question" "$OUT" "Enable CodeRabbit"
  [ -f "$RY/.coderabbit.yaml" ] && ok "frontdoor: interactive yes seeds the CodeRabbit config" || bad "frontdoor: interactive yes seeds the CodeRabbit config"
  local RN="$WORK/r-fdcr-no"
  git init -q -b main "$RN"; git -C "$RN" config user.email t@t; git -C "$RN" config user.name t
  git -C "$RN" remote add origin https://github.com/someowner/somerepo.git
  printf 'n\nn\nn\n' | GH_STUB_JSON='{"private": false}' PATH="$BIN:$PATH" script -qec "python3 $T/install/repo-kit setup $RN --tooling $T --no-defaults" /dev/null >"$OUT" 2>&1
  expect_rc 0 "frontdoor: interactive setup answered no exits 0" $?
  expect_grep "frontdoor: the no run was still asked" "$OUT" "Enable CodeRabbit"
  if [ ! -e "$RN/.coderabbit.yaml" ]; then ok "frontdoor: interactive no seeds nothing"; else bad "frontdoor: interactive no seeds nothing"; fi
  expect_grep "frontdoor: the no answer is reported as not enabled" "$OUT" "CodeRabbit: not enabled (nothing seeded)"

  # The door -> provision route (v0.5.1 fix pass, Major 3):
  # scripted --ci with a stub gh that logs every call, answers
  # the ruleset list with [] and the Pages probe with 404.
  # Asserts cmd_provision actually runs with the parsed
  # OWNER/REPO and variant A — the hand-built Namespace
  # contract, exercised end to end for the first time.
  local BIN2="$WORK/fd-bin2"; mkdir -p "$BIN2"
  cat > "$BIN2/gh" <<'EOF'
#!/bin/sh
echo "$@" >> "$GH_STUB_LOG"
case "$*" in
  *--include*) printf 'HTTP/2 404\n' ;;
  *rulesets*) printf '[]\n' ;;
  *) printf '{}\n' ;;
esac
EOF
  chmod +x "$BIN2/gh"
  local RPR="$WORK/r-fdprov"
  git init -q -b main "$RPR"; git -C "$RPR" config user.email t@t; git -C "$RPR" config user.name t
  git -C "$RPR" remote add origin https://github.com/someowner/somerepo.git
  : > "$WORK/gh-stub.log"
  GH_STUB_LOG="$WORK/gh-stub.log" PATH="$BIN2:$PATH" RK2 setup "$RPR" --tooling "$T" --ci --no-defaults </dev/null >"$OUT" 2>&1
  expect_rc 0 "frontdoor: setup --ci routes to provision and exits 0" $?
  expect_grep "frontdoor: the route names the parsed target and variant" "$OUT" "applying the GitHub setup standard to someowner/somerepo (ruleset variant A)"
  expect_grep "frontdoor: provision completes the standard" "$OUT" "done — someowner/somerepo matches the GitHub setup standard"
  expect_grep "frontdoor: the stub log shows the ruleset create for the parsed repo" "$WORK/gh-stub.log" "api --method POST repos/someowner/somerepo/rulesets"
}

section_advisory() {
  # ns-44: the per-check ADVISORY state — a blocking check
  # downgraded per repo (git config repokit.advisory-checks)
  # still runs and reports, but its failure does not stop the
  # push, and the report + stamp record the outcome as
  # advisory-with-findings, never a plain pass. Agent mode
  # ignores the list exactly as it ignores --off. CLI and
  # gate_report module cases run everywhere; the cases that
  # ride on repokit.* config persisting between processes
  # probe first (the sandbox git shim strips those keys —
  # the osv/duplication sections' pattern), and the raw-hook
  # cases additionally need the live tiers runnable (the
  # report section's probe).
  local T="$WORK/t-adv" R="$WORK/r-adv"
  new_tooling "$T"; new_repo "$R" "$T"
  local GR="$SRC/tools/gate_report.py"
  local FACTS="$WORK/adv-facts.txt"
  printf 'a\n<<<<<<< HEAD\nx\n=======\ny\n>>>>>>> side\n' > "$R/conflicted.txt"
  git -C "$R" add -A; git -C "$R" commit -qm "feat: base"
  local TIP; TIP=$(git -C "$R" rev-parse HEAD)
  stamp_facts() {
    python3 - "$OUT" <<'PYEOF' > "$FACTS"
import json, sys
for line in open(sys.argv[1], encoding="utf-8", errors="replace"):
    if "stamp-json: " in line:
        doc = json.loads(line.split("stamp-json: ", 1)[1])
        print("mode=" + doc["mode"])
        print("verification=" + doc["verification"])
        for c in doc["checks"]:
            print("check:%s=%s" % (c["name"], c["status"]))
        break
PYEOF
  }

  # --- The CLI, on a scratch repo (no config persistence
  # needed: each case's effect lands inside one invocation).
  local RC="$WORK/r-adv-cli"
  git init -q -b main "$RC"; git -C "$RC" config user.email t@t; git -C "$RC" config user.name t
  RK checks "$RC" --advisory patterns >"$OUT" 2>&1
  expect_rc 0 "advisory: --advisory patterns exits 0" $?
  expect_grep "advisory: downgrading patterns prints the secrets caution" "$OUT" "caution: 'patterns' is a secrets check"
  expect_grep "advisory: the caution says the failure will not stop a push" "$OUT" "its failure will NOT stop a push"
  expect_grep "advisory: the listing shows patterns advisory" "$OUT" "patterns: ADVISORY (runs and reports; a failure does not stop the push)"
  RK checks "$RC" --advisory gitleaks >"$OUT" 2>&1
  expect_grep "advisory: downgrading gitleaks prints the secrets caution" "$OUT" "caution: 'gitleaks' is a secrets check"
  RK checks "$RC" --advisory hygiene >"$OUT" 2>&1
  expect_rc 0 "advisory: --advisory hygiene exits 0" $?
  expect_no_grep "advisory: no caution for a non-secrets check" "$OUT" "caution:"
  expect_grep "advisory: the listing shows hygiene advisory" "$OUT" "hygiene: ADVISORY"
  RK checks "$RC" --advisory hygiene --blocking hygiene >"$OUT" 2>&1
  expect_rc 0 "advisory: --blocking in the same run exits 0" $?
  expect_grep "advisory: --blocking restores the listing to enabled" "$OUT" "hygiene: enabled"
  # A downgrade undone in the SAME invocation never stood, so
  # the secrets caution must not fire for it (v0.5.1 fix pass,
  # Minor 5: the caution set is computed after both loops).
  RK checks "$RC" --advisory patterns --blocking patterns >"$OUT" 2>&1
  expect_rc 0 "advisory: a self-undone downgrade exits 0" $?
  expect_no_grep "advisory: no caution for a self-undone downgrade" "$OUT" "caution:"
  expect_grep "advisory: the self-undone listing shows patterns enabled" "$OUT" "patterns: enabled"
  # Downgrade-only: the report-first tiers refuse both flags,
  # plainly, and nothing is changed by the refusal.
  RK checks "$RC" --advisory duplication >"$OUT" 2>&1
  expect_rc_exact 2 "advisory: --advisory on a report-first tier refuses" $?
  expect_grep "advisory: the refusal explains report-first" "$OUT" "'duplication' is a report-first check"
  expect_grep "advisory: the refusal says no change was made" "$OUT" "No change made"
  RK checks "$RC" --blocking complexity >"$OUT" 2>&1
  expect_rc_exact 2 "advisory: --blocking on a report-first tier refuses (no promotion)" $?
  expect_grep "advisory: the promotion refusal explains report-first" "$OUT" "'complexity' is a report-first check"
  RK checks "$RC" >"$OUT" 2>&1
  expect_grep "advisory: the listing still shows the tier report-first" "$OUT" "complexity: enabled (report-first"
  RK checks "$RC" --advisory nosuchcheck >"$OUT" 2>&1
  expect_rc_exact 2 "advisory: an unknown check name is refused" $?
  expect_grep "advisory: the refusal names the unknown check" "$OUT" "unknown check 'nosuchcheck'"

  # --- gate_report: an advisory-with-findings record renders
  # as its own verdict, its own stamp status, and an
  # attention item that is not a blocking failure.
  printf 'range\t%s\ncheck\tpatterns\tpassed\t\ncheck\thygiene\tadvisory-with-findings\texit 1\ncheck\tcomplexity\tpassed\t\n' "$TIP" | REPOKIT_TOOLING_HOME="$SRC" \
    python3 "$GR" --repo "$R" >"$OUT" 2>&1
  expect_rc 0 "advisory: the report renders an advisory record" $?
  expect_grep "advisory: the verdict line says advisory-with-findings" "$OUT" "hygiene: advisory-with-findings -- exit 1; the check ran and reported its findings"
  expect_grep "advisory: the verdict line says it is not a pass" "$OUT" "an accepted, recorded weakening, not a pass"
  expect_grep "advisory: the stamp section names the advisory check" "$OUT" "advisory-with-findings: hygiene -- the check ran and reported findings"
  expect_grep "advisory: the counts line carries the advisory count" "$OUT" "1 advisory-with-findings"
  expect_grep "advisory: the attention list carries the advisory item" "$OUT" "hygiene: advisory-with-findings -- the check ran and reported findings, but the repo has downgraded it to advisory, so its failure does not stop this push (an accepted, recorded weakening)"
  stamp_facts
  expect_grep "advisory: the stamp JSON records the advisory status, not a pass" "$FACTS" "check:hygiene=advisory-with-findings"
  expect_grep "advisory: the stamp still records that verification ran" "$FACTS" "verification=ran"

  # --- Config-persistent cases (probed, the osv pattern):
  # the CLI round-trip, the dispatcher's advisory run, the
  # --blocking restoration, off-wins, and agent mode.
  git -C "$R" config repokit.suite-probe "advisory" 2>/dev/null
  local probe_back; probe_back=$(git -C "$R" config --get repokit.suite-probe 2>/dev/null || true)
  local tiers_ok=0
  if command -v jscpd >/dev/null 2>&1 \
     && command -v osv-scanner >/dev/null 2>&1 \
     && lizard --version >/dev/null 2>&1; then tiers_ok=1; fi
  if [ "$probe_back" = "advisory" ] && grep -q "repo-tooling" "$R/.git/hooks/pre-push" 2>/dev/null && [ "$tiers_ok" -eq 1 ]; then
    local Z=0000000000000000000000000000000000000000
    RK checks "$R" --advisory hygiene >"$OUT" 2>&1
    expect_rc 0 "advisory: the round-trip --advisory exits 0" $?
    local stored; stored=$(git -C "$R" config --get repokit.advisory-checks 2>/dev/null || true)
    if [ "$stored" = "hygiene" ]; then ok "advisory: the downgrade is stored in repokit.advisory-checks"; else bad "advisory: the downgrade is stored in repokit.advisory-checks (got '$stored')"; fi
    RK checks "$R" >"$OUT" 2>&1
    expect_grep "advisory: the stored listing shows hygiene advisory" "$OUT" "hygiene: ADVISORY"
    ( cd "$R" && printf 'refs/heads/main %s refs/heads/main %s\n' "$TIP" "$Z" | setsid sh "$T/hooks/pre-push" origin "$R-remote.git" ) >"$OUT" 2>&1
    expect_rc 0 "advisory: a push failing only an advisory check proceeds" $?
    # The finding's presence is asserted on the fixture's
    # filename, which BOTH hygiene drivers print (v0.5.1 CI
    # diagnosis, reconciled here in the ns-47 fix pass):
    # this case used to grep "conflict marker" — the
    # FALLBACK driver's prose; CI installs the pinned
    # pre-commit-hooks package, so the PRIMARY driver runs
    # and reports "Merge conflict string '<<<<<<<' found"
    # against the same path. The intent — the advisory
    # check ran and visibly reported its finding — is
    # driver-independent only on the path.
    expect_grep "advisory: the check still ran and reported its finding" "$OUT" "conflicted.txt"
    expect_grep "advisory: the dispatcher names the advisory outcome" "$OUT" "check advisory: 30-file-hygiene.sh failed (exit 1)"
    expect_grep "advisory: the report records advisory-with-findings" "$OUT" "hygiene: advisory-with-findings"
    stamp_facts
    expect_grep "advisory: the dispatcher's stamp records the advisory status" "$FACTS" "check:hygiene=advisory-with-findings"
    # --blocking restores blocking: the same push now stops.
    RK checks "$R" --blocking hygiene >"$OUT" 2>&1
    expect_rc 0 "advisory: --blocking exits 0" $?
    RK checks "$R" >"$OUT" 2>&1
    expect_grep "advisory: the restored listing shows hygiene enabled" "$OUT" "hygiene: enabled"
    ( cd "$R" && printf 'refs/heads/main %s refs/heads/main %s\n' "$TIP" "$Z" | setsid sh "$T/hooks/pre-push" origin "$R-remote.git" ) >"$OUT" 2>&1
    expect_rc 1 "advisory: after --blocking the same failure stops the push" $?
    stamp_facts
    expect_grep "advisory: the restored stamp records a plain failure" "$FACTS" "check:hygiene=failed"
    # Both off and advisory: off wins — the check does not
    # run, and both surfaces say so.
    RK checks "$R" --advisory hygiene --off hygiene >"$OUT" 2>&1
    expect_grep "advisory: the listing says off wins over advisory" "$OUT" "hygiene: DISABLED (also advisory — off wins: the check does not run)"
    ( cd "$R" && printf 'refs/heads/main %s refs/heads/main %s\n' "$TIP" "$Z" | setsid sh "$T/hooks/pre-push" origin "$R-remote.git" ) >"$OUT" 2>&1
    expect_rc 0 "advisory: a push with the check off (and advisory) proceeds" $?
    expect_grep "advisory: the dispatcher reports the disabled skip" "$OUT" "check skipped (disabled in this repo): 30-file-hygiene.sh"
    stamp_facts
    expect_grep "advisory: the stamp records the off-wins skip, not a run" "$FACTS" "check:hygiene=skipped"
    expect_grep "advisory: the skip reason names both lists" "$OUT" "off wins over its advisory state"
    RK checks "$R" --on hygiene >"$OUT" 2>&1
    RK checks "$R" >"$OUT" 2>&1
    expect_grep "advisory: --on leaves the advisory state standing" "$OUT" "hygiene: ADVISORY"
    # Agent mode ignores the advisory list exactly as it
    # ignores --off: the failure blocks, and the hook says
    # the list is ignored.
    : > "$T/hooks/enforced.marker"
    printf 'REPOKIT_CHECK_PROFILE=full\nREPOKIT_TRUSTED_PATH=%s:%s:/usr/local/bin:/usr/bin:/bin\n' "$FAKEBIN" "$HOME/.local/bin" > "$T/hooks/enforced.env"
    ( cd "$R" && printf 'refs/heads/main %s refs/heads/main %s\n' "$TIP" "$Z" | setsid sh "$T/hooks/pre-push" origin "$R-remote.git" ) >"$OUT" 2>&1
    expect_rc 1 "advisory: agent mode blocks the advisory check's failure" $?
    expect_grep "advisory: agent mode says the advisory list is ignored" "$OUT" "advisory list is IGNORED"
    stamp_facts
    expect_grep "advisory: the agent-mode stamp says agent" "$FACTS" "mode=agent"
    expect_grep "advisory: the agent-mode stamp records a plain failure" "$FACTS" "check:hygiene=failed"
    rm -f "$T/hooks/enforced.marker" "$T/hooks/enforced.env"
    RK checks "$R" --blocking hygiene >"$OUT" 2>&1
  else
    skip "advisory: config-persistent cases (round-trip / dispatcher advisory run / --blocking restoration / off-wins / agent mode) — the sandbox git shim strips repokit.* config, hid the planted hook, or the live tiers are not runnable here"
  fi
}

section_selfmod() {
  # ns-19: the self-modification escalation check. A
  # path-analysis step over the COMMITTED range (helper
  # tools/self_modification.py, callable standalone like
  # the other *_check.py engines: --repo/--range, plus
  # --list printing the number of matched paths) classifies
  # changed paths against the self-judging set — the paths
  # whose change can modify the check that judges the
  # change itself:
  #   .github/workflows/**            (gate workflow)
  #   repo-kit.toml                   (gate configuration)
  #   osv-scanner.toml, .hadolint.yaml, .hadolint.yml,
  #   _typos.toml, typos.toml, .typos.toml, .jscpd.json,
  #   .coderabbit.yaml, pyproject.toml  at the repo ROOT
  #                                   (check configuration)
  #   hooks/** (gate hook), tools/** (gate tool),
  #   install/** (gate installer), tests/** (gate tests)
  #   — the tooling-repo paths; they apply only when the
  #   pushed repo is recognisably a tooling checkout (its
  #   tree carries the kit's marker files, install/repo-kit
  #   + hooks/pre-push, at the range tip or base — ns-47
  #   fix pass, finding 2); in any other repo those
  #   directories are ordinary project files.
  # Each matched path prints one escalation line naming the
  # path and the set it matched:
  #   self-modification: <path> (<set>) — mandatory human review
  # and the engine exits 1; a clean range prints
  # "self-modification: no self-modifying paths in range"
  # and exits 0; an unreadable range exits 2, failing
  # closed (the other engines' shape). This is NOT a
  # thirteenth canonical check: the ns-24 report carries the
  # escalation in its attention section, and the ns-25
  # stamp records it as fields of their own
  # (self_modification: true/false, self_modification_paths:
  # [...]) alongside the twelve canonical check records —
  # never as a check record, never as a tier pass/fail.
  # PERSONAL mode: the escalation lines print loudly and
  # the push PROCEEDS (the owner is the human reviewer;
  # personal mode never gets harder). AGENT mode: the push
  # is BLOCKED with the escalation message, and a one-push
  # override allowance — present and otherwise valid —
  # does NOT bypass the block. Classification reads the
  # committed range's path list, never the working tree:
  # an uncommitted workflow edit does not escalate, a
  # committed one escalates even if the working tree has
  # since been reverted, and a DELETED workflow file still
  # counts (a deletion modifies the judging surface).
  local T="$WORK/t-selfmod"
  new_tooling "$T"
  local ENG="$SRC/tools/self_modification.py"
  local FACTS="$WORK/selfmod-facts.txt"
  stamp_facts() {
    python3 - "$OUT" <<'PYEOF' > "$FACTS"
import json, sys
for line in open(sys.argv[1], encoding="utf-8", errors="replace"):
    if "stamp-json: " in line:
        doc = json.loads(line.split("stamp-json: ", 1)[1])
        print("mode=" + doc["mode"])
        print("verification=" + doc["verification"])
        print("checks=" + ",".join(c["name"] for c in doc["checks"]))
        print("selfmod=" + str(doc.get("self_modification")).lower())
        print("selfmod_paths=" + ",".join(doc.get("self_modification_paths") or []))
        break
PYEOF
  }

  # --- The standalone engine, over sequential commits in
  # one repo; each case's range is HEAD~1..HEAD unless the
  # case says otherwise.
  local RA="$WORK/r-selfmod-a"
  new_repo "$RA" "$T"
  mkdir -p "$RA/src"
  printf 'def app():\n    return 1\n' > "$RA/src/app.py"
  echo "# readme" > "$RA/README.md"
  commit "$RA" "feat: base"
  printf 'def app():\n    return 2\n' > "$RA/src/app.py"
  echo "# readme v2" > "$RA/README.md"
  commit "$RA" "feat: ordinary change"
  local C_ORD; C_ORD=$(git -C "$RA" rev-parse HEAD)
  python3 "$ENG" --repo "$RA" --range "HEAD~1..HEAD" --list >"$OUT" 2>&1
  expect_rc 0 "selfmod: listing an ordinary range exits 0" $?
  expect_grep "selfmod: an ordinary range counts zero" "$OUT" "^0$"
  python3 "$ENG" --repo "$RA" --range "HEAD~1..HEAD" >"$OUT" 2>&1
  expect_rc 0 "selfmod: an ordinary range exits 0 (src/app.py, README never trigger)" $?
  expect_grep "selfmod: a clean range says so" "$OUT" "self-modification: no self-modifying paths in range"
  expect_no_grep "selfmod: a clean range prints no escalation line" "$OUT" "self-modification: src"
  # A gate workflow path escalates, naming path and set.
  mkdir -p "$RA/.github/workflows"
  printf 'name: gate\non: [push]\n' > "$RA/.github/workflows/gate.yml"
  commit "$RA" "ci: add gate workflow"
  python3 "$ENG" --repo "$RA" --range "HEAD~1..HEAD" --list >"$OUT" 2>&1
  expect_grep "selfmod: a workflow range counts one" "$OUT" "^1$"
  python3 "$ENG" --repo "$RA" --range "HEAD~1..HEAD" >"$OUT" 2>&1
  expect_rc_exact 1 "selfmod: a workflow change escalates (exit 1)" $?
  expect_grep "selfmod: the escalation line names the path and its set" "$OUT" "self-modification: .github/workflows/gate.yml (gate workflow)"
  expect_grep "selfmod: the escalation line demands human review" "$OUT" "mandatory human review"
  # The fixture tooling's own copy of the helper (the
  # tooling checkout is what the gate actually runs).
  python3 "$T/tools/self_modification.py" --repo "$RA" --range "HEAD~1..HEAD" >"$OUT" 2>&1
  expect_rc_exact 1 "selfmod: the tooling copy of the helper escalates too" $?
  expect_grep "selfmod: the tooling copy names the workflow" "$OUT" "self-modification: .github/workflows/gate.yml (gate workflow)"
  # Mixed range: ordinary + workflow — only the workflow
  # file escalates.
  printf 'def util():\n    return 3\n' > "$RA/src/util.py"
  printf 'name: release\non: [push]\n' > "$RA/.github/workflows/release.yml"
  commit "$RA" "feat: util plus release workflow"
  python3 "$ENG" --repo "$RA" --range "HEAD~1..HEAD" --list >"$OUT" 2>&1
  expect_grep "selfmod: a mixed range counts only the workflow file" "$OUT" "^1$"
  python3 "$ENG" --repo "$RA" --range "HEAD~1..HEAD" >"$OUT" 2>&1
  expect_grep "selfmod: the mixed range escalates on the workflow file" "$OUT" "self-modification: .github/workflows/release.yml (gate workflow)"
  expect_no_grep "selfmod: the mixed range does not escalate on the ordinary file" "$OUT" "self-modification: src/util.py"
  # A multi-commit range counts each matched path once.
  python3 "$ENG" --repo "$RA" --range "$C_ORD..HEAD" --list >"$OUT" 2>&1
  expect_grep "selfmod: a two-workflow range counts two" "$OUT" "^2$"
  # A workflow nested below .github/workflows/ matches too.
  mkdir -p "$RA/.github/workflows/nested"
  printf 'name: deep\non: [push]\n' > "$RA/.github/workflows/nested/deep.yml"
  commit "$RA" "ci: nested workflow"
  python3 "$ENG" --repo "$RA" --range "HEAD~1..HEAD" >"$OUT" 2>&1
  expect_rc_exact 1 "selfmod: a nested workflow path escalates" $?
  expect_grep "selfmod: the nested path is named" "$OUT" "self-modification: .github/workflows/nested/deep.yml (gate workflow)"
  # The gate's repo config.
  printf '[gate]\n' > "$RA/repo-kit.toml"
  commit "$RA" "chore: gate config"
  python3 "$ENG" --repo "$RA" --range "HEAD~1..HEAD" >"$OUT" 2>&1
  expect_rc_exact 1 "selfmod: repo-kit.toml escalates" $?
  expect_grep "selfmod: repo-kit.toml is named as gate configuration" "$OUT" "self-modification: repo-kit.toml (gate configuration)"
  # Every documented root check-config name, one commit
  # each: each escalates as check configuration.
  local cfg
  for cfg in osv-scanner.toml .hadolint.yaml .hadolint.yml \
             _typos.toml typos.toml .typos.toml .jscpd.json \
             .coderabbit.yaml pyproject.toml; do
    printf '# check config\n' > "$RA/$cfg"
    commit "$RA" "chore: add $cfg"
    python3 "$ENG" --repo "$RA" --range "HEAD~1..HEAD" >"$OUT" 2>&1
    expect_rc_exact 1 "selfmod: root $cfg escalates" $?
    expect_grep "selfmod: $cfg is named as check configuration" "$OUT" "self-modification: $cfg (check configuration)"
  done
  # The tooling-repo paths, one commit each. First RA
  # gains the kit's marker files, so the prefix cases below
  # run in a recognisably-tooling repo (ns-47 fix pass,
  # finding 2: the prefixes no longer classify in a
  # marker-less repo). No case asserts on the markers
  # commit's own range.
  mkdir -p "$RA/install" "$RA/hooks"
  echo "# installer" > "$RA/install/repo-kit"
  echo "# hook" > "$RA/hooks/pre-push"
  commit "$RA" "chore: tooling markers"
  mkdir -p "$RA/hooks" "$RA/tools" "$RA/install" "$RA/tests"
  echo "# hook v2" > "$RA/hooks/pre-push"
  commit "$RA" "chore: hook change"
  python3 "$ENG" --repo "$RA" --range "HEAD~1..HEAD" >"$OUT" 2>&1
  expect_rc_exact 1 "selfmod: a hooks/ change escalates" $?
  expect_grep "selfmod: the hook path is named as gate hook" "$OUT" "self-modification: hooks/pre-push (gate hook)"
  echo "# tool v2" > "$RA/tools/gate_report.py"
  commit "$RA" "chore: tool change"
  python3 "$ENG" --repo "$RA" --range "HEAD~1..HEAD" >"$OUT" 2>&1
  expect_rc_exact 1 "selfmod: a tools/ change escalates" $?
  expect_grep "selfmod: the tool path is named as gate tool" "$OUT" "self-modification: tools/gate_report.py (gate tool)"
  echo "# installer v2" > "$RA/install/repo-kit"
  commit "$RA" "chore: installer change"
  python3 "$ENG" --repo "$RA" --range "HEAD~1..HEAD" >"$OUT" 2>&1
  expect_rc_exact 1 "selfmod: an install/ change escalates" $?
  expect_grep "selfmod: the installer path is named as gate installer" "$OUT" "self-modification: install/repo-kit (gate installer)"
  echo "# tests v2" > "$RA/tests/run_tests.sh"
  commit "$RA" "chore: test change"
  python3 "$ENG" --repo "$RA" --range "HEAD~1..HEAD" >"$OUT" 2>&1
  expect_rc_exact 1 "selfmod: a tests/ change escalates" $?
  expect_grep "selfmod: the test path is named as gate tests" "$OUT" "self-modification: tests/run_tests.sh (gate tests)"
  # Lookalikes OUTSIDE the anchored positions do not
  # escalate: the config names count only at the repo
  # root, and the tooling prefixes only at the root.
  mkdir -p "$RA/docs" "$RA/sub" "$RA/src/tools"
  printf '[gate]\n' > "$RA/docs/repo-kit.toml"
  printf '# cfg\n' > "$RA/sub/osv-scanner.toml"
  printf 'def x():\n    return 0\n' > "$RA/src/tools/util.py"
  commit "$RA" "docs: lookalike paths"
  python3 "$ENG" --repo "$RA" --range "HEAD~1..HEAD" --list >"$OUT" 2>&1
  expect_grep "selfmod: non-root lookalikes count zero" "$OUT" "^0$"
  python3 "$ENG" --repo "$RA" --range "HEAD~1..HEAD" >"$OUT" 2>&1
  expect_rc 0 "selfmod: non-root lookalikes do not escalate" $?
  # A deleted workflow file still counts: the deletion
  # modifies the judging surface.
  printf 'name: temp\non: [push]\n' > "$RA/.github/workflows/temp.yml"
  commit "$RA" "ci: add temp workflow"
  git -C "$RA" rm -q ".github/workflows/temp.yml"
  commit "$RA" "ci: remove temp workflow"
  python3 "$ENG" --repo "$RA" --range "HEAD~1..HEAD" --list >"$OUT" 2>&1
  expect_grep "selfmod: a workflow deletion counts one" "$OUT" "^1$"
  python3 "$ENG" --repo "$RA" --range "HEAD~1..HEAD" >"$OUT" 2>&1
  expect_rc_exact 1 "selfmod: a workflow deletion escalates" $?
  expect_grep "selfmod: the deleted workflow is named" "$OUT" "self-modification: .github/workflows/temp.yml (gate workflow)"
  # Merge ranges behave like the other tiers' ranges: a
  # workflow change arriving through a merge commit is in
  # the merged range's path list.
  git -C "$RA" checkout -qb selfmod-branch
  printf 'name: merged\non: [push]\n' > "$RA/.github/workflows/merged.yml"
  commit "$RA" "ci: merged workflow"
  git -C "$RA" checkout -q main
  echo "main moves" > "$RA/merge-note.txt"
  commit "$RA" "feat: main moves"
  local PREMERGE; PREMERGE=$(git -C "$RA" rev-parse HEAD)
  git -C "$RA" merge -q --no-ff selfmod-branch -m "merge selfmod-branch"
  python3 "$ENG" --repo "$RA" --range "$PREMERGE..HEAD" >"$OUT" 2>&1
  expect_rc_exact 1 "selfmod: a workflow arriving via a merge escalates" $?
  expect_grep "selfmod: the merged workflow is named" "$OUT" "self-modification: .github/workflows/merged.yml (gate workflow)"
  # An unreadable range fails closed, distinct from both
  # a clean range (0) and an escalation (1).
  python3 "$ENG" --repo "$RA" --range "nope..HEAD" >"$OUT" 2>&1
  expect_rc_exact 2 "selfmod: an unreadable range exits 2" $?
  expect_grep "selfmod: the unreadable range says it is failing closed" "$OUT" "failing closed"

  # --- Committed range, never the working tree.
  local RB="$WORK/r-selfmod-b"
  git init -q -b main "$RB"; git -C "$RB" config user.email t@t; git -C "$RB" config user.name t
  printf 'def clean(x):\n    return x\n' > "$RB/clean.py"
  git -C "$RB" add -A; git -C "$RB" commit -qm "feat: clean fixture"
  # Committed-clean, working-dirty: an UNCOMMITTED workflow
  # file in the tree does not escalate.
  mkdir -p "$RB/.github/workflows"
  printf 'name: wip\non: [push]\n' > "$RB/.github/workflows/wip.yml"
  python3 "$ENG" --repo "$RB" --range "HEAD" --list >"$OUT" 2>&1
  expect_grep "selfmod: an uncommitted workflow file counts zero" "$OUT" "^0$"
  python3 "$ENG" --repo "$RB" --range "HEAD" >"$OUT" 2>&1
  expect_rc 0 "selfmod: an uncommitted workflow edit does not escalate" $?
  expect_no_grep "selfmod: the uncommitted workflow is never named" "$OUT" "wip.yml"
  # Committed workflow edit, working tree reverted to the
  # pre-edit content (uncommitted): the committed range
  # still escalates.
  git -C "$RB" add -A; git -C "$RB" commit -qm "ci: add wip workflow"
  printf 'name: reverted\non: [pull_request]\n' > "$RB/.github/workflows/wip.yml"
  git -C "$RB" add -A; git -C "$RB" commit -qm "ci: rework wip workflow"
  printf 'name: wip\non: [push]\n' > "$RB/.github/workflows/wip.yml"
  python3 "$ENG" --repo "$RB" --range "HEAD~1..HEAD" --list >"$OUT" 2>&1
  expect_grep "selfmod: a committed workflow edit counts despite the reverted tree" "$OUT" "^1$"
  python3 "$ENG" --repo "$RB" --range "HEAD~1..HEAD" >"$OUT" 2>&1
  expect_rc_exact 1 "selfmod: the committed edit escalates with the tree reverted" $?
  expect_grep "selfmod: the committed workflow is named" "$OUT" "self-modification: .github/workflows/wip.yml (gate workflow)"

  # --- Dispatcher level, PERSONAL mode under the
  # security profile (runs everywhere: only the patterns
  # and gitleaks tiers run, and the escalation is a
  # dispatcher step, not a tier, so no profile can switch
  # it off). Raw-hook invocation, the report section's
  # form — the sandbox git shim hides planted hooks.
  local Z=0000000000000000000000000000000000000000
  local RS="$WORK/r-selfmod-sec"
  new_repo "$RS" "$T"
  echo clean > "$RS/a.txt"; commit "$RS" "feat: base"
  mkdir -p "$RS/.github/workflows"
  printf 'name: gate\non: [push]\n' > "$RS/.github/workflows/gate.yml"
  commit "$RS" "ci: gate workflow"
  local TIPS; TIPS=$(git -C "$RS" rev-parse HEAD)
  ( cd "$RS" && printf 'refs/heads/main %s refs/heads/main %s\n' "$TIPS" "$Z" | REPOKIT_CHECK_PROFILE=security setsid sh "$T/hooks/pre-push" origin "$RS-remote.git" ) >"$OUT" 2>&1
  expect_rc 0 "selfmod: personal mode (security profile) proceeds despite the escalation" $?
  expect_grep "selfmod: the security-profile push prints the escalation loudly" "$OUT" "self-modification: .github/workflows/gate.yml (gate workflow)"
  expect_grep "selfmod: the security-profile push prints the human-review demand" "$OUT" "mandatory human review"
  expect_grep "selfmod: the report's attention section carries the escalation (security profile)" "$OUT" "report:.*self-modification: .github/workflows/gate.yml"
  stamp_facts
  expect_grep "selfmod: the security-profile stamp records the flag" "$FACTS" "selfmod=true"
  expect_grep "selfmod: the security-profile stamp records the matched path" "$FACTS" "selfmod_paths=.github/workflows/gate.yml"
  expect_grep "selfmod: the security-profile stamp accounts for exactly the twelve canonical checks" "$FACTS" "checks=patterns,gitleaks,hygiene,shellcheck,repo-checks,osv-scanner,duplication,complexity,sast,hadolint,typos,clang-format"

  # --- Dispatcher level, PERSONAL mode (security
  # profile), a TOOLING-shaped repo: the pushed repo
  # carries both kit markers, so a tools/ change escalates
  # as a gate tool. The dispatcher classifies with tooling
  # detection; the report re-derives each forwarded path's
  # set label from the path alone, and for a tooling-prefix
  # path the plain classification returns None — the
  # report must fall back to the tooling-aware
  # classification, or its attention line renders an empty
  # set label ("tools/x.py ()") on exactly the paths ns-19
  # exists to name (ns-47 fix-pass follow-up: the finding-2
  # marker scoping introduced that empty label).
  local RT="$WORK/r-selfmod-tool"
  new_repo "$RT" "$T"
  mkdir -p "$RT/install" "$RT/hooks" "$RT/tools"
  printf '# installer\n' > "$RT/install/repo-kit"
  printf '# hook\n' > "$RT/hooks/pre-push"
  printf '# tool v1\n' > "$RT/tools/x.py"
  echo clean > "$RT/a.txt"
  commit "$RT" "feat: tooling-shaped base"
  printf '# tool v2\n' > "$RT/tools/x.py"
  commit "$RT" "feat: tool change"
  local TIPT; TIPT=$(git -C "$RT" rev-parse HEAD)
  ( cd "$RT" && printf 'refs/heads/main %s refs/heads/main %s\n' "$TIPT" "$Z" | REPOKIT_CHECK_PROFILE=security setsid sh "$T/hooks/pre-push" origin "$RT-remote.git" ) >"$OUT" 2>&1
  expect_rc 0 "selfmod: a tooling-repo tool change proceeds in personal mode" $?
  expect_grep "selfmod: the tooling-repo push prints the escalation loudly" "$OUT" "self-modification: tools/x.py (gate tool)"
  expect_grep "selfmod: the report's attention line labels the tool path as gate tool" "$OUT" "report:.*self-modification: tools/x.py (gate tool)"
  expect_no_grep "selfmod: the report never renders an empty set label" "$OUT" "self-modification: tools/x.py ()"

  # --- Dispatcher level, PERSONAL mode, full profile
  # (probed, the report section's pattern: the live tiers
  # must be runnable here, else the push's verdict is
  # decided by coverage gaps, not by this check).
  local tiers_ok=0
  if command -v jscpd >/dev/null 2>&1 \
     && command -v osv-scanner >/dev/null 2>&1 \
     && lizard --version >/dev/null 2>&1; then tiers_ok=1; fi
  if [ "$tiers_ok" -eq 1 ]; then
    local Z=0000000000000000000000000000000000000000
    local RP="$WORK/r-selfmod-pers"
    new_repo "$RP" "$T"
    echo clean > "$RP/a.txt"; commit "$RP" "feat: base"
    mkdir -p "$RP/.github/workflows"
    printf 'name: gate\non: [push]\n' > "$RP/.github/workflows/gate.yml"
    commit "$RP" "ci: gate workflow"
    local TIPP; TIPP=$(git -C "$RP" rev-parse HEAD)
    ( cd "$RP" && printf 'refs/heads/main %s refs/heads/main %s\n' "$TIPP" "$Z" | setsid sh "$T/hooks/pre-push" origin "$RP-remote.git" ) >"$OUT" 2>&1
    expect_rc 0 "selfmod: personal mode proceeds despite the escalation (the owner is the reviewer)" $?
    expect_grep "selfmod: personal mode prints the escalation loudly" "$OUT" "self-modification: .github/workflows/gate.yml (gate workflow)"
    expect_grep "selfmod: personal mode prints the human-review demand" "$OUT" "mandatory human review"
    expect_grep "selfmod: the report's attention section carries the escalation" "$OUT" "report:.*self-modification: .github/workflows/gate.yml"
    stamp_facts
    expect_grep "selfmod: the stamp records the self-modification flag" "$FACTS" "selfmod=true"
    expect_grep "selfmod: the stamp records the matched path" "$FACTS" "selfmod_paths=.github/workflows/gate.yml"
    expect_grep "selfmod: the stamp still accounts for exactly the twelve canonical checks (no thirteenth check)" "$FACTS" "checks=patterns,gitleaks,hygiene,shellcheck,repo-checks,osv-scanner,duplication,complexity,sast,hadolint,typos,clang-format"
    # Personal control: an ordinary push carries no
    # escalation anywhere and the stamp flag is false.
    local RO="$WORK/r-selfmod-ord"
    new_repo "$RO" "$T"
    echo clean > "$RO/a.txt"; commit "$RO" "feat: base"
    echo more > "$RO/b.txt"; commit "$RO" "feat: ordinary"
    local TIPO; TIPO=$(git -C "$RO" rev-parse HEAD)
    ( cd "$RO" && printf 'refs/heads/main %s refs/heads/main %s\n' "$TIPO" "$Z" | setsid sh "$T/hooks/pre-push" origin "$RO-remote.git" ) >"$OUT" 2>&1
    expect_rc 0 "selfmod: a personal ordinary push proceeds" $?
    expect_no_grep "selfmod: a personal ordinary push prints no escalation" "$OUT" "self-modification:"
    stamp_facts
    expect_grep "selfmod: the ordinary push's stamp flag is false" "$FACTS" "selfmod=false"
  else
    skip "selfmod: personal-mode dispatcher cases (proceeds + report attention + stamp flag / ordinary control) — jscpd, osv-scanner or lizard not runnable here"
  fi

  # --- Dispatcher level, AGENT mode (the section_agent
  # arrangement: the pattern service runs, the tooling is
  # enforced; the agent profile is the security profile,
  # and the escalation is a dispatcher step, not a tier,
  # so no profile can switch it off).
  local TA="$WORK/t-selfmod-ag" RAG="$WORK/r-selfmod-ag" PORTA=18761
  new_tooling "$TA"; new_repo "$RAG" "$TA"
  echo clean > "$RAG/a.txt"; commit "$RAG" init
  start_service "$TA" $PORTA tok123 "$WORK/allowance-selfmod.json" || { bad "selfmod: agent pattern service starts"; return; }
  make_agent "$RAG" "$TA" $PORTA
  echo more > "$RAG/b.txt"; commit "$RAG" "feat: ordinary agent change"
  local TIPA; TIPA=$(git -C "$RAG" rev-parse HEAD)
  ( cd "$RAG" && printf 'refs/heads/main %s refs/heads/main %s\n' "$TIPA" "$Z" | setsid sh "$TA/hooks/pre-push" origin "$RAG-remote.git" ) >"$OUT" 2>&1
  expect_rc 0 "selfmod: an agent ordinary push passes (control)" $?
  expect_no_grep "selfmod: the agent ordinary push prints no escalation" "$OUT" "self-modification:"
  mkdir -p "$RAG/.github/workflows"
  printf 'name: gate\non: [push]\n' > "$RAG/.github/workflows/gate.yml"
  commit "$RAG" "ci: gate workflow"
  local TIPB; TIPB=$(git -C "$RAG" rev-parse HEAD)
  ( cd "$RAG" && printf 'refs/heads/main %s refs/heads/main %s\n' "$TIPB" "$Z" | setsid sh "$TA/hooks/pre-push" origin "$RAG-remote.git" ) >"$OUT" 2>&1
  expect_rc 1 "selfmod: agent mode BLOCKS a self-modifying push" $?
  expect_grep "selfmod: the agent block prints the escalation line" "$OUT" "self-modification: .github/workflows/gate.yml (gate workflow)"
  expect_grep "selfmod: the agent block demands human review" "$OUT" "mandatory human review"
  stamp_facts
  expect_grep "selfmod: the agent stamp says agent" "$FACTS" "mode=agent"
  expect_grep "selfmod: the agent stamp records the flag" "$FACTS" "selfmod=true"
  expect_grep "selfmod: the agent stamp records the matched path" "$FACTS" "selfmod_paths=.github/workflows/gate.yml"
  expect_grep "selfmod: the agent stamp still accounts for exactly the twelve canonical checks" "$FACTS" "checks=patterns,gitleaks,hygiene,shellcheck,repo-checks,osv-scanner,duplication,complexity,sast,hadolint,typos,clang-format"
  stop_service

  # --- Agent mode + a one-push override allowance: the
  # allowance is granted through the real owner flow for
  # exactly this range's pattern match (so it is present
  # and otherwise valid), the tooling is then enforced,
  # and the push must STILL stop on the escalation.
  local TO="$WORK/t-selfmod-ovr" ROV="$WORK/r-selfmod-ovr" PORTO=18762
  new_tooling "$TO"; new_repo "$ROV" "$TO"
  echo clean > "$ROV/a.txt"; commit "$ROV" init; push "$ROV" >/dev/null 2>&1
  mkdir -p "$ROV/.github/workflows"
  printf 'name: gate\non: [push]\n' > "$ROV/.github/workflows/gate.yml"
  printf 'swordfish in a workflow-adjacent file\n' > "$ROV/fp.txt"
  commit "$ROV" "ci: workflow plus a pattern false positive"
  printf 'override\n' | script -qec "python3 $SRC/install/repo-kit override $ROV --tooling $TO" /dev/null >"$OUT" 2>&1
  expect_grep "selfmod: the override grant lists the pattern it covers" "$OUT" "swordfish"
  if [ -e "$ROV/.git/repokit-override.json" ]; then ok "selfmod: a one-push override allowance is in place for the range"; else bad "selfmod: a one-push override allowance is in place for the range"; fi
  start_service "$TO" $PORTO tok123 "$WORK/allowance-selfmod-ovr.json" || { bad "selfmod: override-case pattern service starts"; return; }
  make_agent "$ROV" "$TO" $PORTO
  local TIPOV; TIPOV=$(git -C "$ROV" rev-parse HEAD)
  ( cd "$ROV" && printf 'refs/heads/main %s refs/heads/main %s\n' "$TIPOV" "$Z" | setsid sh "$TO/hooks/pre-push" origin "$ROV-remote.git" ) >"$OUT" 2>&1
  expect_rc 1 "selfmod: agent mode blocks the self-modifying push despite the override allowance" $?
  expect_grep "selfmod: the override-case block prints the escalation line" "$OUT" "self-modification: .github/workflows/gate.yml (gate workflow)"
  expect_grep "selfmod: the override-case block demands human review" "$OUT" "mandatory human review"
  stamp_facts
  expect_grep "selfmod: the override-case stamp records the flag" "$FACTS" "selfmod=true"
  # The non-consumption claim, pinned (ns-47 fix pass,
  # finding 4): the blocked push must leave the allowance
  # file in place. It survives by construction — the block
  # exists only in agent mode, and in agent mode the
  # pattern tier never honours the allowance (the file
  # lives in the agent-writable .git, so ci_checks ignores
  # it there and _consume_override is reached only on the
  # personal-mode path, where no selfmod block exists).
  # The personal-mode consumption half of the contrast is
  # pinned in section_override ("allowance file consumed
  # by the push").
  if [ -e "$ROV/.git/repokit-override.json" ]; then
    ok "selfmod: the selfmod-blocked push did NOT consume the override allowance"
  else
    bad "selfmod: the selfmod-blocked push did NOT consume the override allowance"
  fi
  stop_service
}

section_selfmodbuilder() {
  # Builder-added cases for ns-19 (the builder stage's own
  # section; the test-writer's section_selfmod above is
  # untouched). These pin the corners the writer's cases do
  # not emit: one range matching several sets at once, the
  # same path touched by two commits counting once, a
  # bare-tip range (the agent-mode first-push shape), an
  # unreadable REPO failing closed like an unreadable
  # range, and a personal security-profile ORDINARY push
  # carrying a false stamp with no escalation anywhere
  # (the writer's ordinary control is full-profile gated).
  local T="$WORK/t-selfmodb"
  new_tooling "$T"
  local ENG="$SRC/tools/self_modification.py"
  local FACTS="$WORK/selfmodb-facts.txt"
  smb_stamp_facts() {
    python3 - "$OUT" <<'PYEOF' > "$FACTS"
import json, sys
for line in open(sys.argv[1], encoding="utf-8", errors="replace"):
    if "stamp-json: " in line:
        doc = json.loads(line.split("stamp-json: ", 1)[1])
        print("selfmod=" + str(doc.get("self_modification")).lower())
        print("selfmod_paths=" + ",".join(doc.get("self_modification_paths") or []))
        break
PYEOF
  }
  local RA="$WORK/r-selfmodb-a"
  new_repo "$RA" "$T"
  echo clean > "$RA/a.txt"; commit "$RA" "feat: base"
  # The kit's marker files, so the prefix sets apply to
  # this repo (ns-47 fix pass, finding 2).
  mkdir -p "$RA/install" "$RA/hooks"
  echo "# installer" > "$RA/install/repo-kit"
  echo "# hook" > "$RA/hooks/pre-push"
  commit "$RA" "chore: tooling markers"
  # One commit touching three different sets at once:
  # every matched path gets its own line with its own set.
  mkdir -p "$RA/hooks" "$RA/tools"
  echo "# hook v2" > "$RA/hooks/pre-push"
  echo "# tool" > "$RA/tools/x.py"
  printf '[gate]\n' > "$RA/repo-kit.toml"
  commit "$RA" "chore: three judging surfaces at once"
  python3 "$ENG" --repo "$RA" --range "HEAD~1..HEAD" --list >"$OUT" 2>&1
  expect_grep "selfmod-builder: a three-set range counts three" "$OUT" "^3$"
  python3 "$ENG" --repo "$RA" --range "HEAD~1..HEAD" >"$OUT" 2>&1
  expect_rc_exact 1 "selfmod-builder: a three-set range escalates" $?
  expect_grep "selfmod-builder: the hook line names the gate hook set" "$OUT" "self-modification: hooks/pre-push (gate hook)"
  expect_grep "selfmod-builder: the tool line names the gate tool set" "$OUT" "self-modification: tools/x.py (gate tool)"
  expect_grep "selfmod-builder: the config line names the gate configuration set" "$OUT" "self-modification: repo-kit.toml (gate configuration)"
  # The same path touched by two commits in one range
  # counts (and prints) once.
  mkdir -p "$RA/.github/workflows"
  printf 'name: a\non: [push]\n' > "$RA/.github/workflows/a.yml"
  commit "$RA" "ci: add a workflow"
  printf 'name: a2\non: [push]\n' > "$RA/.github/workflows/a.yml"
  commit "$RA" "ci: rework the workflow"
  python3 "$ENG" --repo "$RA" --range "HEAD~2..HEAD" --list >"$OUT" 2>&1
  expect_grep "selfmod-builder: one path touched twice counts once" "$OUT" "^1$"
  # A bare-tip range (whole history, the agent-mode
  # first-push shape) sees the workflow in the history.
  python3 "$ENG" --repo "$RA" --range "HEAD" >"$OUT" 2>&1
  expect_rc_exact 1 "selfmod-builder: a bare-tip range escalates on history" $?
  expect_grep "selfmod-builder: the bare-tip range names the workflow" "$OUT" "self-modification: .github/workflows/a.yml (gate workflow)"
  # An unreadable repo fails closed exactly like an
  # unreadable range.
  python3 "$ENG" --repo "$WORK/no-such-repo" --range "HEAD" >"$OUT" 2>&1
  expect_rc_exact 2 "selfmod-builder: an unreadable repo exits 2" $?
  expect_grep "selfmod-builder: the unreadable repo says it is failing closed" "$OUT" "failing closed"
  # Personal mode, security profile, ordinary push: no
  # escalation anywhere, and the stamp's flag is false
  # with an empty path list.
  local Z=0000000000000000000000000000000000000000
  local RO="$WORK/r-selfmodb-ord"
  new_repo "$RO" "$T"
  echo clean > "$RO/a.txt"; commit "$RO" "feat: base"
  echo more > "$RO/b.txt"; commit "$RO" "feat: ordinary"
  local TIPO; TIPO=$(git -C "$RO" rev-parse HEAD)
  ( cd "$RO" && printf 'refs/heads/main %s refs/heads/main %s\n' "$TIPO" "$Z" | REPOKIT_CHECK_PROFILE=security setsid sh "$T/hooks/pre-push" origin "$RO-remote.git" ) >"$OUT" 2>&1
  expect_rc 0 "selfmod-builder: a personal security-profile ordinary push proceeds" $?
  expect_no_grep "selfmod-builder: the ordinary push prints no escalation" "$OUT" "self-modification:"
  smb_stamp_facts
  expect_grep "selfmod-builder: the ordinary stamp flag is false" "$FACTS" "selfmod=false"
  expect_grep "selfmod-builder: the ordinary stamp path list is empty" "$FACTS" "selfmod_paths=$"
}

section_sastbuilder() {
  # Builder-added cases for ns-18 (the builder stage's own
  # section; the test-writer's section_sast above is
  # untouched). These pin the two contract corners the
  # stub in section_sast does not emit: an errors[] array
  # in otherwise-valid engine JSON (the tier failing to
  # RUN, not a finding), and the engine's path-namespaced
  # check_id form (a directory config makes the real
  # engine prefix the declared rule id with the dotted
  # config path — the report must name the rule as the
  # kit declares it).
  local T="$WORK/t-sastb"
  new_tooling "$T"
  local ENG="$SRC/tools/sast_check.py"
  local RB="$WORK/r-sastb-bad"
  new_repo "$RB" "$T"
  printf 'def helper(x):\n    return x\n' > "$RB/helper.py"
  commit "$RB" "feat: base"
  printf 'import pickle\n\ndef run(blob):\n    return pickle.loads(blob)\n' > "$RB/app.py"
  commit "$RB" "feat: sink"

  local BSTUB="$WORK/sastb-stubbin"; mkdir -p "$BSTUB"
  cat > "$BSTUB/opengrep" <<'PYEOF'
#!/usr/bin/env python3
import json, os, sys
if os.environ.get("SASTB_STUB_MODE") == "errorjson":
    print(json.dumps({"version": "stub", "results": [],
                      "errors": [{"message": "builder stub rule blew up"}]}))
    sys.exit(0)
print(json.dumps({"version": "stub", "errors": [], "results": [{
    "check_id": "some.path.tools.sast-rules.repokit.python-pickle-loads",
    "path": "app.py", "start": {"line": 4, "col": 1},
    "end": {"line": 4, "col": 2},
    "extra": {"message": "pickle.loads sink"}}]}))
PYEOF
  chmod +x "$BSTUB/opengrep"

  ( export PATH="$BSTUB:$PATH" SASTB_STUB_MODE=errorjson; python3 "$ENG" --repo "$RB" --range "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "sast-builder: an errors[] report fails the tier" $?
  expect_grep "sast-builder: the errors[] failure is a failure to run" "$OUT" "FAILED TO RUN"
  expect_grep "sast-builder: the errors[] failure surfaces the engine's message" "$OUT" "builder stub rule blew up"
  ( export PATH="$BSTUB:$PATH"; python3 "$ENG" --repo "$RB" --range "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "sast-builder: a namespaced check_id still exits 0" $?
  expect_grep "sast-builder: the report names the rule as declared" "$OUT" "attention: app.py:4 repokit.python-pickle-loads"
  expect_no_grep "sast-builder: the config-path prefix is stripped" "$OUT" "sast-rules.repokit"
  RK checks "$RB" --blocking sast >"$OUT" 2>&1
  expect_rc_exact 2 "sast-builder: --blocking on a report-first tier refuses" $?
  expect_grep "sast-builder: the --blocking refusal explains report-first" "$OUT" "'sast' is a report-first check"
}

section_hadolintbuilder() {
  # Builder-added cases for ns-26 (the builder stage's own
  # section; the test-writer's section_hadolint above is
  # untouched). Corners pinned here: a Dockerfile in a
  # SUBDIRECTORY renders under its repo-relative path, the
  # .hadolint.yml spelling is honoured like .yaml in
  # personal mode, and the CLI advisory->blocking round
  # trip restores the tier's plain enabled listing.
  local T="$WORK/t-hadolintb"
  new_tooling "$T"
  local ENG="$SRC/tools/hadolint_check.py"
  local RB="$WORK/r-hadolintb-sub" RY="$WORK/r-hadolintb-yml"
  git init -q -b main "$RB"; git -C "$RB" config user.email t@t; git -C "$RB" config user.name t
  mkdir -p "$RB/docker"
  printf 'FROM ubuntu\n' > "$RB/docker/Dockerfile.dev"
  git -C "$RB" add -A; git -C "$RB" commit -qm "feat: subdir dockerfile"
  git init -q -b main "$RY"; git -C "$RY" config user.email t@t; git -C "$RY" config user.name t
  printf 'FROM ubuntu\n' > "$RY/Dockerfile"
  printf 'ignored:\n  - DL3006\n' > "$RY/.hadolint.yml"
  git -C "$RY" add -A; git -C "$RY" commit -qm "feat: yml config"
  local STUB="$WORK/hadolintb-stubbin"; mkdir -p "$STUB"
  cat > "$STUB/hadolint" <<'HADBEOF'
#!/usr/bin/env python3
import json, os, re, sys
config = None
targets = []
args = sys.argv[1:]
i = 0
while i < len(args):
    a = args[i]
    if a in ("--format", "--failure-threshold", "--config"):
        if a == "--config" and i + 1 < len(args):
            config = args[i + 1]
        i += 2
        continue
    if a.startswith("-"):
        i += 1
        continue
    targets.append(a)
    i += 1
def ignored_codes(path):
    if not path or not os.path.exists(path):
        return set()
    with open(path, encoding="utf-8", errors="replace") as fh:
        return set(re.findall(r"(?:DL|SC)\d{3,4}", fh.read()))
ignored = ignored_codes(config)
if config is None:
    for t in targets:
        d = os.path.dirname(os.path.abspath(t))
        while True:
            for name in (".hadolint.yaml", ".hadolint.yml"):
                ignored |= ignored_codes(os.path.join(d, name))
            parent = os.path.dirname(d)
            if parent == d or d == os.getcwd():
                break
            d = parent
findings = []
for path in targets:
    with open(path, encoding="utf-8", errors="replace") as fh:
        for n, line in enumerate(fh.read().splitlines(), 1):
            m = re.match(r"FROM\s+(\S+)\s*$", line.strip())
            if m and ":" not in m.group(1) and "DL3006" not in ignored:
                findings.append({"file": path, "line": n, "column": 1,
                                 "code": "DL3006", "level": "warning",
                                 "message": "Always tag the version"})
print(json.dumps(findings))
sys.exit(1 if findings else 0)
HADBEOF
  chmod +x "$STUB/hadolint"
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RB" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "hadolint-builder: a subdirectory Dockerfile fails on its warning finding" $?
  expect_grep "hadolint-builder: the finding renders the repo-relative subdirectory path" "$OUT" "docker/Dockerfile.dev:1 DL3006"
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RY" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "hadolint-builder: personal mode honours the .hadolint.yml spelling" $?
  expect_no_grep "hadolint-builder: the yml-ignored rule is not reported" "$OUT" "DL3006"
  RK checks "$RB" --advisory hadolint >"$OUT" 2>&1
  expect_grep "hadolint-builder: the advisory downgrade lists first" "$OUT" "hadolint: ADVISORY"
  RK checks "$RB" --blocking hadolint >"$OUT" 2>&1
  expect_rc 0 "hadolint-builder: --blocking exits 0" $?
  expect_grep "hadolint-builder: the restored listing shows the tier enabled" "$OUT" "hadolint: enabled"
  expect_no_grep "hadolint-builder: the restored listing drops the downgrade" "$OUT" "hadolint: ADVISORY"
  # Agent mode refuses the repo's .hadolint.yml: this
  # section's stub discovers config beside the targets
  # like the real engine, and personal mode above honoured
  # RY's yml — so an agent-mode pass here would be the
  # config speaking, not the stub ignoring it. (Verified
  # during the ns-26 typos fix: hadolint does NOT share
  # the typos leak, because a .hadolint.* file is never a
  # scan target and so never reaches the extraction root
  # in agent mode; this case pins that.)
  touch "$T/hooks/enforced.marker"
  ( export PATH="$STUB:$PATH"; python3 "$T/tools/hadolint_check.py" --repo "$RY" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "hadolint-builder: agent mode does not honour the repo's .hadolint.yml" $?
  expect_grep "hadolint-builder: agent mode reports the repo-suppressed finding" "$OUT" "Dockerfile:1 DL3006"
  rm -f "$T/hooks/enforced.marker"
}

section_typosbuilder() {
  # Builder-added cases for ns-26 (the builder stage's own
  # section; the test-writer's section_typos above is
  # untouched). Corners pinned here: AGENT mode refuses the
  # repo's _typos.toml blessing (the personal/agent config
  # split, from the engine side), an engine exit 1 is the
  # tier FAILED TO RUN (never "typos found" — the exit-1
  # shape lives in the coordinator's held-back set for the
  # committed stub; this builder stub emits it directly),
  # and a changed binary file carrying typo bytes is not
  # counted as a text file.
  local T="$WORK/t-typosb"
  new_tooling "$T"
  local ENG="$SRC/tools/typos_check.py"
  local RA="$WORK/r-typosb-agent" RB2="$WORK/r-typosb-bin"
  git init -q -b main "$RA"; git -C "$RA" config user.email t@t; git -C "$RA" config user.name t
  printf 'teh blessed word\n' > "$RA/notes.txt"
  printf '[default.extend-words]\nteh = "teh"\n' > "$RA/_typos.toml"
  git -C "$RA" add -A; git -C "$RA" commit -qm "feat: blessed word"
  git init -q -b main "$RB2"; git -C "$RB2" config user.email t@t; git -C "$RB2" config user.name t
  echo "base" > "$RB2/README.md"; git -C "$RB2" add -A; git -C "$RB2" commit -qm "docs: base"
  printf 'PK\003\004\000teh bytes\000' > "$RB2/logo.bin"
  printf 'all clean\n' > "$RB2/notes.txt"
  git -C "$RB2" add -A; git -C "$RB2" commit -qm "feat: binary plus clean text"
  local STUB="$WORK/typosb-stubbin"; mkdir -p "$STUB"
  cat > "$STUB/typos" <<'TYPBEOF'
#!/usr/bin/env python3
import json, os, re, sys
if os.environ.get("TYPOS_STUB_MODE") == "exit1":
    sys.stderr.write("builder stub typos internal error\n")
    sys.exit(1)
targets = []
args = sys.argv[1:]
if "--" in args:
    targets = args[args.index("--") + 1:]
findings = []
for path in targets:
    base = os.path.basename(path)
    for tok in re.split(r"[^A-Za-z]+", base):
        if tok.lower() == "teh":
            findings.append({"type": "typo", "path": path,
                             "byte_offset": 0, "typo": "teh",
                             "corrections": ["the"],
                             "filename": True})
    with open(path, encoding="utf-8", errors="replace") as fh:
        for n, line in enumerate(fh.read().splitlines(), 1):
            for tok in re.findall(r"[A-Za-z]+", line):
                if tok.lower() == "teh":
                    findings.append({"type": "typo", "path": path,
                                     "line_num": n, "byte_offset": 0,
                                     "typo": "teh",
                                     "corrections": ["the"]})
for f in findings:
    print(json.dumps(f))
sys.exit(2 if findings else 0)
TYPBEOF
  chmod +x "$STUB/typos"
  touch "$T/hooks/enforced.marker"
  ( export PATH="$STUB:$PATH"; python3 "$T/tools/typos_check.py" --repo "$RA" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "typos-builder: agent mode does not honour the repo's _typos.toml" $?
  expect_grep "typos-builder: agent mode reports the repo-blessed typo" "$OUT" "notes.txt:1"
  rm -f "$T/hooks/enforced.marker"
  ( export PATH="$STUB:$PATH" TYPOS_STUB_MODE=exit1; python3 "$ENG" --repo "$RA" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "typos-builder: an engine exit 1 fails the tier" $?
  expect_grep "typos-builder: the exit 1 is reported as a failure to run" "$OUT" "FAILED TO RUN"
  expect_grep "typos-builder: the exit 1 surfaces the engine's message" "$OUT" "builder stub typos internal error"
  expect_no_grep "typos-builder: the exit 1 is never reported as a typo finding" "$OUT" "notes.txt:1"
  python3 "$ENG" --repo "$RB2" --range "HEAD~1..HEAD" --list >"$OUT" 2>&1
  expect_grep "typos-builder: a binary file with typo bytes is not counted (one text file)" "$OUT" "^1$"
  # Agent-mode config refusal, with a config-DISCOVERING
  # stub (the stub above scans blindly, so its agent case
  # cannot catch a config leak). This stub mirrors the
  # real engine: an explicit --config speaks, otherwise it
  # walks up from each target to the working directory
  # looking for a config-named file and honours its
  # extend-words. Regression for the ns-26 held-back
  # catch: a changed _typos.toml is itself a changed text
  # file, so it was extracted as a scan target and the
  # engine discovered it in the extraction root even in
  # agent mode — the repo blessed its own typo. Personal
  # mode with this stub honours RA's blessing (proving
  # the stub does implement it); agent mode must not.
  local RSD="$WORK/r-typosb-subcfg"
  git init -q -b main "$RSD"; git -C "$RSD" config user.email t@t; git -C "$RSD" config user.name t
  mkdir -p "$RSD/docs"
  printf 'teh subdir note\n' > "$RSD/docs/notes.txt"
  printf '[default.extend-words]\nteh = "teh"\n' > "$RSD/docs/typos.toml"
  git -C "$RSD" add -A; git -C "$RSD" commit -qm "feat: subdir blessed word"
  local CFGSTUB="$WORK/typosb-cfgstubbin"; mkdir -p "$CFGSTUB"
  cat > "$CFGSTUB/typos" <<'TYPCFGEOF'
#!/usr/bin/env python3
import json, os, re, sys
config = None
targets = []
args = sys.argv[1:]
i = 0
while i < len(args):
    a = args[i]
    if a == "--":
        targets.extend(args[i + 1:])
        break
    if a in ("--format", "--config"):
        if a == "--config" and i + 1 < len(args):
            config = args[i + 1]
        i += 2
        continue
    i += 1
cfg_text = ""
if config and os.path.exists(config):
    with open(config, encoding="utf-8", errors="replace") as fh:
        cfg_text = fh.read()
if not cfg_text:
    for t in targets:
        d = os.path.dirname(os.path.abspath(t))
        while True:
            for name in ("_typos.toml", "typos.toml", ".typos.toml"):
                cand = os.path.join(d, name)
                if os.path.exists(cand):
                    with open(cand, encoding="utf-8",
                              errors="replace") as fh:
                        cfg_text = fh.read()
                    break
            if cfg_text or d == os.getcwd() \
                    or os.path.dirname(d) == d:
                break
            d = os.path.dirname(d)
        if cfg_text:
            break
blessed = set()
m = re.search(r"extend-words\](.*?)(?:\n\[|\Z)", cfg_text, re.S)
if m:
    for word, corr in re.findall(r'(\w+)\s*=\s*"([^"]*)"', m.group(1)):
        if word == corr:
            blessed.add(word)
findings = []
for path in targets:
    if not os.path.exists(path):
        continue
    with open(path, encoding="utf-8", errors="replace") as fh:
        for n, line in enumerate(fh.read().splitlines(), 1):
            for tok in re.findall(r"[A-Za-z]+", line):
                w = tok.lower()
                if w == "teh" and w not in blessed:
                    findings.append({"type": "typo", "path": path,
                                     "line_num": n, "byte_offset": 0,
                                     "typo": w,
                                     "corrections": ["the"]})
for f in findings:
    print(json.dumps(f))
sys.exit(2 if findings else 0)
TYPCFGEOF
  chmod +x "$CFGSTUB/typos"
  ( export PATH="$CFGSTUB:$PATH"; python3 "$ENG" --repo "$RA" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "typos-builder: personal mode honours the repo's _typos.toml (discovering stub)" $?
  expect_grep "typos-builder: the discovering stub reports no typos in personal mode" "$OUT" "no typos"
  touch "$T/hooks/enforced.marker"
  ( export PATH="$CFGSTUB:$PATH"; python3 "$T/tools/typos_check.py" --repo "$RA" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "typos-builder: agent mode does not honour a changed _typos.toml (discovering stub)" $?
  expect_grep "typos-builder: agent mode reports the typo the changed config blessed" "$OUT" "notes.txt:1"
  expect_grep "typos-builder: agent mode names the blessed typo (discovering stub)" "$OUT" "teh"
  ( export PATH="$CFGSTUB:$PATH"; python3 "$T/tools/typos_check.py" --repo "$RSD" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "typos-builder: agent mode does not honour a subdir typos.toml variant" $?
  expect_grep "typos-builder: agent mode reports the subdir typo the variant blessed" "$OUT" "docs/notes.txt:1"
  rm -f "$T/hooks/enforced.marker"
}


# ns47fix — test-writer cases for the ns-47 review fix pass.
# Written FROM THE FINDING TEXTS ONLY, before any fix exists;
# the coordinator integrates section_ns47fix verbatim into
# tests/run_tests.sh. Cases that pin NEW behaviour FAIL
# against the pre-fix code; cases that pin behaviour that
# must not change pass both before and after the fix.
#
# Source findings, per case group:
#   Finding 1 (major) — agent-mode typos still has a
#     repo-config channel: pyproject.toml. The real typos
#     engine discovers [tool.typos.default.extend-words] in
#     a pyproject.toml beside/above a target; a changed
#     pyproject.toml is extracted as an ordinary scan target
#     into the extraction root, so in agent mode the repo
#     can bless its own typos — the bug class already fixed
#     for _typos.toml. Required: in AGENT mode a repo
#     pyproject.toml must not speak (skip-as-target);
#     PERSONAL mode keeps honouring it.
#     Cases: (a) personal root blessing honoured by a
#     pyproject-discovering stub, (b) agent root blessing
#     refused, (c) agent subdirectory blessing refused,
#     (d) the same root fixture against the real typos
#     binary, guarded by `command -v typos`.
#   Finding 2 (major) — ns-19's tooling prefixes (hooks/**,
#     tools/**, install/**, tests/**) classify ANY pushed
#     repo's ordinary tools/ and tests/ directories as the
#     gate's judging surface. Required: the four prefixes
#     apply ONLY when the pushed repo is recognisably the
#     tooling repo — its tree carries BOTH marker files
#     install/repo-kit AND hooks/pre-push, checked at the
#     range's tip tree AND at the range-base tree. The
#     universal sets (.github/workflows/**, root
#     repo-kit.toml, the root check-config names) are
#     unchanged in every repo; root pyproject.toml joins
#     the check-configuration set in ANY repo (finding 1's
#     second half).
#     Cases: (a) ordinary repo tools//tests//hooks//
#     install/ changes do not escalate, (b) ordinary repo
#     universal sets still escalate, (c) tooling-shaped
#     repo (both markers) tooling prefixes still escalate
#     with their set names, (d) a range that deletes a
#     marker still escalates on its tools/ change (the
#     base tree carried the markers), (e) a root
#     pyproject.toml change escalates as check
#     configuration in an ordinary repo.
#   Finding 5 (major) — install/repo-kit's ENV_TOOLS gained
#     an opengrep entry but NOT hadolint or typos entries,
#     so `repo-kit env` cannot provision two of the three
#     new engines. Required: env's tool list covers every
#     binary a canonical check needs.
#     Case: (a) `repo-kit env` output names each of
#     gitleaks, shellcheck, osv-scanner, jscpd, lizard,
#     opengrep, hadolint, typos, check-merge-conflict,
#     python3.

section_ns47fix() {
  local T="$WORK/t-ns47fix"
  new_tooling "$T"
  local ENG="$SRC/tools/typos_check.py"
  local SM="$SRC/tools/self_modification.py"

  # ======================================================
  # Finding 1 — agent-mode typos: the pyproject.toml
  # channel. Fixtures: a root commit adding notes.txt with
  # the typo "teh" AND a pyproject.toml blessing teh, and
  # the subdirectory form under docs/. The stub below is
  # config-DISCOVERING like the real engine — and, unlike
  # the section_typosbuilder discovering stub (which only
  # knows the three .toml names), it ALSO discovers
  # pyproject.toml beside/above a target and parses its
  # [tool.typos.default.extend-words] table, because the
  # real engine does. Case (a) proves the stub implements
  # pyproject discovery; cases (b)/(c) then pin that agent
  # mode must not let the discovered file speak.
  # ======================================================
  local RA="$WORK/r-ns47fix-typos-root"
  git init -q -b main "$RA"; git -C "$RA" config user.email t@t; git -C "$RA" config user.name t
  printf 'teh root note\n' > "$RA/notes.txt"
  printf '[tool.typos.default.extend-words]\nteh = "teh"\n' > "$RA/pyproject.toml"
  git -C "$RA" add -A; git -C "$RA" commit -qm "feat: root blessed word"
  local RSD="$WORK/r-ns47fix-typos-sub"
  git init -q -b main "$RSD"; git -C "$RSD" config user.email t@t; git -C "$RSD" config user.name t
  mkdir -p "$RSD/docs"
  printf 'teh subdir note\n' > "$RSD/docs/notes.txt"
  printf '[tool.typos.default.extend-words]\nteh = "teh"\n' > "$RSD/docs/pyproject.toml"
  git -C "$RSD" add -A; git -C "$RSD" commit -qm "feat: subdir blessed word"
  local PSTUB="$WORK/ns47fix-pyproject-stubbin"; mkdir -p "$PSTUB"
  cat > "$PSTUB/typos" <<'TYP47EOF'
#!/usr/bin/env python3
import json, os, re, sys
config = None
targets = []
args = sys.argv[1:]
i = 0
while i < len(args):
    a = args[i]
    if a == "--":
        targets.extend(args[i + 1:])
        break
    if a in ("--format", "--config"):
        if a == "--config" and i + 1 < len(args):
            config = args[i + 1]
        i += 2
        continue
    i += 1
cfg_text = ""
if config and os.path.exists(config):
    with open(config, encoding="utf-8", errors="replace") as fh:
        cfg_text = fh.read()
if not cfg_text:
    for t in targets:
        d = os.path.dirname(os.path.abspath(t))
        while True:
            for name in ("_typos.toml", "typos.toml", ".typos.toml",
                         "pyproject.toml"):
                cand = os.path.join(d, name)
                if os.path.exists(cand):
                    with open(cand, encoding="utf-8",
                              errors="replace") as fh:
                        cfg_text = fh.read()
                    break
            if cfg_text or d == os.getcwd() \
                    or os.path.dirname(d) == d:
                break
            d = os.path.dirname(d)
        if cfg_text:
            break
blessed = set()
m = re.search(r"extend-words\](.*?)(?:\n\[|\Z)", cfg_text, re.S)
if m:
    for word, corr in re.findall(r'(\w+)\s*=\s*"([^"]*)"', m.group(1)):
        if word == corr:
            blessed.add(word)
findings = []
for path in targets:
    if not os.path.exists(path):
        continue
    with open(path, encoding="utf-8", errors="replace") as fh:
        for n, line in enumerate(fh.read().splitlines(), 1):
            for tok in re.findall(r"[A-Za-z]+", line):
                w = tok.lower()
                if w == "teh" and w not in blessed:
                    findings.append({"type": "typo", "path": path,
                                     "line_num": n, "byte_offset": 0,
                                     "typo": w,
                                     "corrections": ["the"]})
for f in findings:
    print(json.dumps(f))
sys.exit(2 if findings else 0)
TYP47EOF
  chmod +x "$PSTUB/typos"
  # (a) Personal mode honours the root pyproject.toml —
  # proving the stub implements pyproject discovery.
  ( export PATH="$PSTUB:$PATH"; python3 "$ENG" --repo "$RA" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "ns47fix: personal mode honours a root pyproject.toml blessing (pyproject-discovering stub)" $?
  expect_grep "ns47fix: personal mode with a blessed pyproject.toml reports no typos" "$OUT" "no typos"
  # (b) Agent mode: the same repo's pyproject.toml must
  # not speak — the typo it blessed is reported.
  touch "$T/hooks/enforced.marker"
  ( export PATH="$PSTUB:$PATH"; python3 "$T/tools/typos_check.py" --repo "$RA" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "ns47fix: agent mode does not honour a root pyproject.toml blessing (pyproject-discovering stub)" $?
  expect_grep "ns47fix: agent mode reports the typo the root pyproject.toml blessed" "$OUT" "notes.txt:1"
  expect_grep "ns47fix: agent mode names the typo the root pyproject.toml blessed" "$OUT" "teh"
  # (c) Agent mode, subdirectory form: docs/pyproject.toml
  # blessing docs/notes.txt must not speak either.
  ( export PATH="$PSTUB:$PATH"; python3 "$T/tools/typos_check.py" --repo "$RSD" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "ns47fix: agent mode does not honour a subdirectory pyproject.toml blessing" $?
  expect_grep "ns47fix: agent mode reports the subdirectory typo the pyproject.toml blessed" "$OUT" "docs/notes.txt:1"
  rm -f "$T/hooks/enforced.marker"
  # (d) The real engine, where installed: the same root
  # fixture — personal honours the blessing, agent refuses
  # it. Guarded only on this pair; the stub cases above
  # run regardless.
  if command -v typos >/dev/null 2>&1; then
    python3 "$ENG" --repo "$RA" --range "HEAD" >"$OUT" 2>&1
    expect_rc 0 "ns47fix: real typos honours a root pyproject.toml in personal mode" $?
    expect_grep "ns47fix: real typos personal run reports no typos with the blessing" "$OUT" "no typos"
    touch "$T/hooks/enforced.marker"
    python3 "$T/tools/typos_check.py" --repo "$RA" --range "HEAD" >"$OUT" 2>&1
    expect_rc_exact 1 "ns47fix: real typos in agent mode does not honour a root pyproject.toml" $?
    expect_grep "ns47fix: real typos agent run reports the blessed typo" "$OUT" "notes.txt:1"
    rm -f "$T/hooks/enforced.marker"
  else
    skip "ns47fix: real-engine pyproject cases (personal honours / agent refuses) — typos absent from PATH"
  fi

  # ======================================================
  # Finding 2 — the tooling prefixes apply only in a
  # recognisably-tooling repo (BOTH markers:
  # install/repo-kit AND hooks/pre-push, at the range's
  # tip tree or its base tree). Engine-level, the
  # section_selfmod shape: --list counts, exit 0/1, and
  # the escalation line naming path and set.
  # ======================================================
  # (a) An ordinary repo — base carries README + src/app.py
  # and NO markers: its own tools/, tests/, hooks/ and
  # install/ directories are ordinary project files.
  local SRA="$WORK/r-ns47fix-sm-ordinary"
  new_repo "$SRA" "$T"
  mkdir -p "$SRA/src"
  printf 'def app():\n    return 1\n' > "$SRA/src/app.py"
  echo "# readme" > "$SRA/README.md"
  commit "$SRA" "feat: base"
  local p
  for p in tools/util.py tests/test_app.py hooks/local-hook.sh install/setup.sh; do
    mkdir -p "$SRA/$(dirname "$p")"
    echo "# ordinary project file" > "$SRA/$p"
    commit "$SRA" "feat: add $p"
    python3 "$SM" --repo "$SRA" --range "HEAD~1..HEAD" --list >"$OUT" 2>&1
    expect_grep "ns47fix: an ordinary repo's $p change counts zero" "$OUT" "^0$"
    python3 "$SM" --repo "$SRA" --range "HEAD~1..HEAD" >"$OUT" 2>&1
    expect_rc 0 "ns47fix: an ordinary repo's $p change does not escalate" $?
    expect_no_grep "ns47fix: an ordinary repo's $p change prints no escalation line" "$OUT" "mandatory human review"
  done
  # (b) The universal sets did not shrink: in the SAME
  # ordinary repo a root check-config name and a workflow
  # change still escalate.
  printf '# check config\n' > "$SRA/_typos.toml"
  commit "$SRA" "chore: add _typos.toml"
  python3 "$SM" --repo "$SRA" --range "HEAD~1..HEAD" >"$OUT" 2>&1
  expect_rc_exact 1 "ns47fix: an ordinary repo's root _typos.toml still escalates" $?
  expect_grep "ns47fix: an ordinary repo's _typos.toml is named as check configuration" "$OUT" "self-modification: _typos.toml (check configuration)"
  mkdir -p "$SRA/.github/workflows"
  printf 'name: gate\non: [push]\n' > "$SRA/.github/workflows/gate.yml"
  commit "$SRA" "ci: add gate workflow"
  python3 "$SM" --repo "$SRA" --range "HEAD~1..HEAD" >"$OUT" 2>&1
  expect_rc_exact 1 "ns47fix: an ordinary repo's workflow change still escalates" $?
  expect_grep "ns47fix: an ordinary repo's workflow is named as gate workflow" "$OUT" "self-modification: .github/workflows/gate.yml (gate workflow)"
  # (e) Finding 1's second half, in the same ordinary
  # repo: a root pyproject.toml is check configuration in
  # ANY repo (it can carry [tool.typos] config).
  printf '[tool.typos.default.extend-words]\n' > "$SRA/pyproject.toml"
  commit "$SRA" "chore: add pyproject.toml"
  python3 "$SM" --repo "$SRA" --range "HEAD~1..HEAD" >"$OUT" 2>&1
  expect_rc_exact 1 "ns47fix: a root pyproject.toml change escalates in an ordinary repo" $?
  expect_grep "ns47fix: pyproject.toml is named as check configuration" "$OUT" "self-modification: pyproject.toml (check configuration)"
  # (c) A tooling-shaped repo — the base commit carries
  # BOTH marker files: the four prefixes still escalate,
  # each with its own set name.
  local SRB="$WORK/r-ns47fix-sm-tooling"
  new_repo "$SRB" "$T"
  mkdir -p "$SRB/install" "$SRB/hooks"
  echo "# installer" > "$SRB/install/repo-kit"
  echo "# hook" > "$SRB/hooks/pre-push"
  echo "# readme" > "$SRB/README.md"
  commit "$SRB" "feat: tooling-shaped base"
  mkdir -p "$SRB/tools"
  echo "# tool" > "$SRB/tools/x.py"
  commit "$SRB" "chore: tool change"
  python3 "$SM" --repo "$SRB" --range "HEAD~1..HEAD" >"$OUT" 2>&1
  expect_rc_exact 1 "ns47fix: a tooling repo's tools/ change escalates" $?
  expect_grep "ns47fix: the tooling repo's tool path is named as gate tool" "$OUT" "self-modification: tools/x.py (gate tool)"
  mkdir -p "$SRB/tests"
  echo "# tests" > "$SRB/tests/run_tests.sh"
  commit "$SRB" "chore: test change"
  python3 "$SM" --repo "$SRB" --range "HEAD~1..HEAD" >"$OUT" 2>&1
  expect_rc_exact 1 "ns47fix: a tooling repo's tests/ change escalates" $?
  expect_grep "ns47fix: the tooling repo's test path is named as gate tests" "$OUT" "self-modification: tests/run_tests.sh (gate tests)"
  echo "# installer v2" > "$SRB/install/repo-kit"
  commit "$SRB" "chore: installer change"
  python3 "$SM" --repo "$SRB" --range "HEAD~1..HEAD" >"$OUT" 2>&1
  expect_rc_exact 1 "ns47fix: a tooling repo's install/ change escalates" $?
  expect_grep "ns47fix: the tooling repo's installer path is named as gate installer" "$OUT" "self-modification: install/repo-kit (gate installer)"
  echo "# hook v2" > "$SRB/hooks/pre-push"
  commit "$SRB" "chore: hook change"
  python3 "$SM" --repo "$SRB" --range "HEAD~1..HEAD" >"$OUT" 2>&1
  expect_rc_exact 1 "ns47fix: a tooling repo's hooks/ change escalates" $?
  expect_grep "ns47fix: the tooling repo's hook path is named as gate hook" "$OUT" "self-modification: hooks/pre-push (gate hook)"
  # (d) Marker deletion: a range whose commit changes
  # tools/x.py AND deletes install/repo-kit still counts
  # as a tooling repo — the range-BASE tree carried both
  # markers, so the tools/ change still escalates.
  local SRD="$WORK/r-ns47fix-sm-delmarker"
  new_repo "$SRD" "$T"
  mkdir -p "$SRD/install" "$SRD/hooks" "$SRD/tools"
  echo "# installer" > "$SRD/install/repo-kit"
  echo "# hook" > "$SRD/hooks/pre-push"
  echo "# tool v1" > "$SRD/tools/x.py"
  commit "$SRD" "feat: tooling-shaped base"
  echo "# tool v2" > "$SRD/tools/x.py"
  git -C "$SRD" rm -q "install/repo-kit"
  commit "$SRD" "chore: tool change plus marker deletion"
  python3 "$SM" --repo "$SRD" --range "HEAD~1..HEAD" >"$OUT" 2>&1
  expect_rc_exact 1 "ns47fix: a tools/ change still escalates in a range that deletes a marker" $?
  expect_grep "ns47fix: the marker-deleting range names the tool path as gate tool" "$OUT" "self-modification: tools/x.py (gate tool)"

  # ======================================================
  # Finding 5 — `repo-kit env` must be able to provision
  # every binary a canonical check needs: its report names
  # each tool as an "ok" or "MISSING" line.
  # ======================================================
  python3 "$T/install/repo-kit" env --tooling "$T" >"$OUT" 2>&1
  expect_rc 0 "ns47fix: repo-kit env exits 0 against a fixture tooling copy" $?
  local tool
  for tool in gitleaks shellcheck osv-scanner jscpd lizard opengrep hadolint typos check-merge-conflict python3; do
    expect_grep "ns47fix: env output names $tool" "$OUT" "$tool"
  done
}

# ============================================================
# v061 — test-writer acceptance cases for the v0.6.1 round
# (ns-59 decline-aborts, the unified gap-answer read, the
# install-tools provisioner, dashboard surfacing in setup's
# hosted phase). Written BEFORE the behaviour exists: cases
# pinning new behaviour FAIL against the pre-round code for
# behavioural reasons; cases pinning behaviour that must not
# change pass both before and after.
#
# Harness notes: this sandbox's git shim renames .git/hooks,
# so a real `git push` never executes the dispatcher here.
# The dispatcher cases therefore invoke a BAKED COPY of
# hooks/pre-push directly (sed-baked like install_hook, but
# to a standalone file), cwd = the fixture repo, the ref line
# piped on its stdin, prompt answers fed on its /dev/tty via
# `script` with ALL input pre-fed. Engines are made "missing"
# by running the hook on a minimal PATH (/usr/bin:/bin: git,
# python3 and coreutils live there; no gate engine does, and
# neither the suite's fakebin nor ~/.local/bin leaks in).
# Extra answers are fed past the ones a case is about so the
# PRE-fix code (which keeps asking) also completes quickly
# and fails on assertions, never on a prompt wait.
#
# make_minpath DIR — hermetic minimal PATH for "engine
# missing" cases: symlinks to every /usr/bin and /bin entry
# EXCEPT the gate tools (exactly GATE_TOOL_NAMES in
# install/repo-kit — the cpp parity unit asserts the two
# lists agree, so adding a gate tool without excluding it
# here fails locally instead of only in CI). Plain
# /usr/bin:/bin is not hermetic: CI runner images
# preinstall shellcheck in /usr/bin, which silently turned
# three v061 cases into different scenarios on the v0.6.1
# PR (second gap never gapped; setup saw a partial install
# and only noted). The same trap recurred in v0.7.0: the
# runner's preinstalled clang-format was not excluded, so
# scripted setup saw a partial install (every tool missing
# except clang-format) and noted instead of provisioning,
# and the cpp missing-engine case found a real binary.
make_minpath() {
  mkdir -p "$1"
  local f b
  for f in /usr/bin/* /bin/*; do
    b=${f##*/}
    case "$b" in
      gitleaks|shellcheck|osv-scanner|jscpd|lizard|opengrep|hadolint|typos|clang-format|gersemi|clang-tidy|check-merge-conflict|detect-private-key|check-json|check-yaml|check-toml|trailing-whitespace-fixer|end-of-file-fixer)
        continue ;;
    esac
    [ -e "$1/$b" ] || ln -s "$f" "$1/$b" 2>/dev/null || true
  done
}
section_release061() {
  # v0.6.1 builder-written cases: item 5 (finish-release
  # reads the version AFTER checkout+pull) and item 7 (the
  # stamp's canonical check names + the baked-hook drift
  # warning).
  local MINPATH="$WORK/minpath-release061"
  make_minpath "$MINPATH"

  # ---- ITEM 5: finish-release reads the post-pull VERSION.
  # Bare remote + a seed repo that advances main (VERSION
  # 9.9.8 -> 9.9.9, tag v9.9.9 on the new head) AFTER the
  # working clone was made, so the clone's local main is
  # stale. The old order read v9.9.8 (no such tag -> refuse);
  # the new order pulls first and finishes v9.9.9.
  local FR="$WORK/fr-seed" FRC="$WORK/fr-clone" FRR="$WORK/fr-remote.git"
  git init -q --bare "$FRR"
  git init -q -b main "$FR"; git -C "$FR" config user.email t@t; git -C "$FR" config user.name t
  git -C "$FR" remote add origin "$FRR"
  echo "9.9.8" > "$FR/VERSION"; echo x > "$FR/a.txt"; commit "$FR" seed
  git -C "$FR" push -q origin main
  git clone -q "$FRR" "$FRC"; git -C "$FRC" config user.email t@t; git -C "$FRC" config user.name t
  echo "9.9.9" > "$FR/VERSION"; commit "$FR" bump
  git -C "$FR" tag v9.9.9; git -C "$FR" push -q origin main v9.9.9
  ( cd "$FRC" && sh "$SRC/scripts/finish-release.sh" ) >"$OUT" 2>&1
  expect_rc 0 "release061: finish-release reads the post-pull version (stale local main)" $?
  expect_grep "release061: finish-release finishes the pulled version v9.9.9" "$OUT" "finish-release: v9.9.9 now points at"

  # ---- ITEM 7: canonical stamp names + drift warning.
  local T="$WORK/t-r061"
  new_tooling "$T"
  local R="$WORK/r-r061"
  git init -q -b main "$R"; git init -q --bare "$R-remote.git"
  git -C "$R" config user.email t@t; git -C "$R" config user.name t
  git -C "$R" remote add origin "$R-remote.git"
  echo clean > "$R/a.txt"; commit "$R" init
  printf '#!/bin/sh\necho hello\n' > "$R/run.sh"; commit "$R" tip
  # Bake the dispatcher to a standalone file (the v061
  # pattern: the sandbox shim renames .git/hooks away).
  local HOOKF="$WORK/r061-pre-push.baked"
  sed "s|__TOOLING_HOME__|$T|g" "$T/hooks/pre-push" > "$HOOKF"
  chmod +x "$HOOKF"
  local tip base refl
  tip=$(git -C "$R" rev-parse HEAD); base=$(git -C "$R" rev-parse HEAD~1)
  refl="refs/heads/main $tip refs/heads/main $base"
  r061_run() {
    ( cd "$R" && printf 'y\ny\ny\ny\ny\ny\ny\ny\ny\ny\n\n\n' \
      | env -u GITHUB_ACTIONS PATH="$MINPATH" REFL="$refl" \
          HOOKF="$HOOKF" \
          script -qec \
          'sh -c "printf \"%s\\n\" \"\$REFL\" | \"\$HOOKF\" origin local"' \
          /dev/null ) >"$OUT" 2>&1
    return $?
  }
  r061_run
  expect_rc 0 "release061: a fresh bake pushes clean with all gaps accepted" $?
  expect_grep "release061: the stamp names the sast tier canonically" "$OUT" "sast: skipped"
  expect_grep "release061: the stamp names the hadolint tier canonically" "$OUT" "hadolint:"
  expect_grep "release061: the stamp names the typos tier canonically" "$OUT" "typos: skipped"
  expect_no_grep "release061: the stamp never names a tier by script basename" "$OUT" "90-sast.sh:"
  expect_no_grep "release061: the stamp never names hadolint by script basename" "$OUT" "91-hadolint.sh:"
  expect_no_grep "release061: the stamp never names typos by script basename" "$OUT" "92-typos.sh:"
  expect_grep "release061: the stamp names the clang-format tier canonically" "$OUT" "clang-format:"
  expect_no_grep "release061: the stamp never names clang-format by script basename" "$OUT" "93-clang-format.sh:"
  expect_no_grep "release061: a fresh bake prints no drift warning" "$OUT" "STALE"
  # Append a comment line to the tooling checkout's
  # dispatcher: the previously baked copy is now stale and
  # must warn (naming the remedy) while continuing.
  printf '# drift probe (release061)\n' >> "$T/hooks/pre-push"
  r061_run
  expect_rc 0 "release061: a stale baked hook still completes the push (drift never blocks)" $?
  expect_grep "release061: a stale baked hook prints the drift warning" "$OUT" "STALE"
  expect_grep "release061: the drift warning names the remedy" "$OUT" "repo-kit hooks"
}

section_v061() {
  local T="$WORK/t-v061"
  new_tooling "$T"
  local MINPATH="$WORK/minpath-v061"
  make_minpath "$MINPATH"

  # v061_bake_hook TOOLING OUTFILE — bake the dispatcher to a
  # standalone file (install_hook bakes into .git/hooks, which
  # the sandbox shim renames away).
  v061_bake_hook() {
    sed "s|__TOOLING_HOME__|$1|g" "$1/hooks/pre-push" > "$2"
    chmod +x "$2"
  }
  # v061_count PATTERN FILE — number of (possibly same-line)
  # occurrences of PATTERN in FILE, whitespace-trimmed.
  v061_count() {
    grep -o -- "$1" "$2" 2>/dev/null | wc -l | tr -d ' '
  }
  # v061_mk_repo DIR [finding] — base commit (clean a.txt),
  # tip commit adding a clean shell file run.sh (so the gap
  # at the shellcheck tier is live) and, with "finding", a
  # patterns hit (swordfish) in notes.txt.
  v061_mk_repo() {
    git init -q -b main "$1"; git init -q --bare "$1-remote.git"
    git -C "$1" config user.email t@t; git -C "$1" config user.name t
    git -C "$1" remote add origin "$1-remote.git"
    echo clean > "$1/a.txt"; commit "$1" init
    printf '#!/bin/sh\necho hello\n' > "$1/run.sh"
    if [ "${2:-}" = "finding" ]; then
      echo "the word is swordfish" > "$1/notes.txt"
    fi
    commit "$1" tip
  }
  # v061_run_hook REPO HOOKFILE ANSWERS [ENVPAIR ...] — run
  # the baked dispatcher in REPO under a pty: the ref line(s)
  # on its stdin (one base..tip line, or $V061_REFLINES when
  # set), ANSWERS pre-fed on the pty for /dev/tty prompts.
  # Output in $OUT; the dispatcher's rc is returned.
  v061_run_hook() {
    local repo=$1 hook=$2 answers=$3; shift 3
    local tip base refl="${V061_REFLINES:-}"
    tip=$(git -C "$repo" rev-parse HEAD)
    base=$(git -C "$repo" rev-parse HEAD~1)
    if [ -z "$refl" ]; then
      refl="refs/heads/main $tip refs/heads/main $base"
    fi
    ( cd "$repo" && printf '%s' "$answers" \
      | env -u GITHUB_ACTIONS PATH="$MINPATH" REFL="$refl" \
          HOOKF="$hook" "$@" script -qec \
          'sh -c "printf \"%s\\n\" \"\$REFL\" | \"\$HOOKF\" origin local"' \
          /dev/null ) >"$OUT" 2>&1
    return $?
  }
  # v061_gap_unit INPUT — drive tools/coverage_gap.py alone
  # under a pty (it opens /dev/tty itself; its exit code is
  # the verdict: 0 proceed, 1 stop). Output in $OUT.
  v061_gap_unit() {
    printf '%s' "$1" | env -u GITHUB_ACTIONS script -qec \
      "python3 $T/tools/coverage_gap.py 'v061 gap summary' 'v061 remedy' 'gitleaks'" \
      /dev/null >"$OUT" 2>&1
    return $?
  }

  local HOOK="$WORK/v061-pre-push.baked"
  v061_bake_hook "$T" "$HOOK"
  local n

  # ======================================================
  # ITEM 1 — ns-59: a coverage-gap DECLINE aborts the gate
  # immediately. Fixture gaps, in check order: gitleaks (20),
  # the shellcheck tier (40, live via run.sh), jscpd (70),
  # lizard (80), opengrep (90), typos (92) — all missing on
  # $MINPATH.
  # ======================================================
  local RA="$WORK/r-v061-1a"; v061_mk_repo "$RA"
  # (a) "n" at the FIRST gap prompt: the gate stops there.
  v061_run_hook "$RA" "$HOOK" 'n
y
y
y
y
y
y


'
  expect_rc 1 "v061: decline at the first gap prompt stops the push" $?
  n=$(v061_count "Continue anyway?" "$OUT")
  if [ "$n" = "1" ]; then ok "v061: decline at the first gap asks exactly one prompt"; else bad "v061: decline at the first gap asks exactly one prompt (got $n)"; fi
  expect_grep "v061: the declined tool's install next-step is printed" "$OUT" "Next steps: install gitleaks"
  expect_no_grep "v061: no check runs after a first-gap decline (30-file-hygiene header absent)" "$OUT" "— check: 30-file-hygiene.sh"
  expect_no_grep "v061: no gap is recorded accepted after a decline" "$OUT" "coverage gap confirmed by the user"

  # (b) "y" at the first gap, "n" at the second (shellcheck):
  # the first acceptance is recorded, the decline aborts
  # before the check after shellcheck (50-repo-checks).
  local RB="$WORK/r-v061-1b"; v061_mk_repo "$RB"
  v061_run_hook "$RB" "$HOOK" 'y
n
y
y
y
y


'
  expect_rc 1 "v061: decline at the second gap prompt stops the push" $?
  n=$(v061_count "Continue anyway?" "$OUT")
  if [ "$n" = "2" ]; then ok "v061: accept-then-decline asks exactly two prompts"; else bad "v061: accept-then-decline asks exactly two prompts (got $n)"; fi
  expect_grep "v061: the accepted first gap reaches the shellcheck tier" "$OUT" "— check: 40-shellcheck.sh"
  expect_grep "v061: the report records the first gap as skipped" "$OUT" "gitleaks: skipped"
  expect_grep "v061: the report carries the accepted-gap skip note" "$OUT" "coverage gap accepted for this push"
  expect_no_grep "v061: no check runs after the second-gap decline (50-repo-checks header absent)" "$OUT" "— check: 50-repo-checks.sh"

  # (c) A patterns FINDING (not a gap) does NOT abort: every
  # check still runs, the report prints, and the push stops
  # on the finding alone. (Pins behaviour that must not
  # change — passes before and after the fix.)
  local RC1="$WORK/r-v061-1c"; v061_mk_repo "$RC1" finding
  v061_run_hook "$RC1" "$HOOK" 'y
y
y
y
y
y
y
y


'
  expect_rc 1 "v061: a patterns finding (not a gap) still stops the push" $?
  expect_grep "v061: a finding does not abort — the last check still runs" "$OUT" "— check: 93-clang-format.sh"
  expect_grep "v061: a finding does not abort — the review report prints" "$OUT" "review report (ns-24)"

  # (d) REPOKIT_ALLOW_COVERAGE_GAPS=1: no prompts, no abort,
  # the run completes every check.
  local RD="$WORK/r-v061-1d"; v061_mk_repo "$RD"
  v061_run_hook "$RD" "$HOOK" '


' REPOKIT_ALLOW_COVERAGE_GAPS=1
  expect_rc 0 "v061: REPOKIT_ALLOW_COVERAGE_GAPS=1 completes the push" $?
  expect_no_grep "v061: REPOKIT_ALLOW_COVERAGE_GAPS=1 asks no prompt" "$OUT" "Continue anyway?"
  expect_grep "v061: REPOKIT_ALLOW_COVERAGE_GAPS=1 runs the last check" "$OUT" "— check: 93-clang-format.sh"

  # (e) Decline across TWO ranges in one invocation (whole-
  # push form, owner ruling 2026-12-13): the explicit no in
  # the first range stops the WHOLE push — the second range
  # never starts, no memo replay, no second prompt. (Before
  # this ruling the second range ran and re-declined via the
  # memo; that is the behaviour this case now pins AGAINST.)
  local RE="$WORK/r-v061-1e"; v061_mk_repo "$RE"
  local tip_e base_e
  tip_e=$(git -C "$RE" rev-parse HEAD); base_e=$(git -C "$RE" rev-parse HEAD~1)
  V061_REFLINES="refs/heads/main $tip_e refs/heads/main $base_e
refs/heads/side $tip_e refs/heads/side $base_e"
  v061_run_hook "$RE" "$HOOK" 'n
y
y
y
y
y
y


'
  local rc_1e=$?
  unset V061_REFLINES
  expect_rc 1 "v061: a decline stops the whole two-range push" $rc_1e
  expect_grep "v061: the decline names the whole-push stop" "$OUT" "stopping the WHOLE push now"
  expect_grep "v061: the verdict says nothing was pushed" "$OUT" "the WHOLE push was aborted, nothing was pushed"
  expect_no_grep "v061: the second range never replays the memo" "$OUT" "already answered"
  n=$(v061_count "Continue anyway?" "$OUT")
  if [ "$n" = "1" ]; then ok "v061: whole-push decline asks exactly one prompt"; else bad "v061: whole-push decline asks exactly one prompt (got $n)"; fi
  n=$(v061_count "— check: 20-gitleaks.sh" "$OUT")
  if [ "$n" = "1" ]; then ok "v061: only the first range reaches the gitleaks tier"; else bad "v061: only the first range reaches the gitleaks tier (got $n)"; fi
  n=$(v061_count "— check: 30-file-hygiene.sh" "$OUT")
  if [ "$n" = "0" ]; then ok "v061: no range runs past the declined gap"; else bad "v061: no range runs past the declined gap (got $n)"; fi

  # ======================================================
  # ITEM 2 — unified gap-answer reading: an unrecognized
  # line is NOT an answer. The helper re-asks ("answer y or
  # n") and reads again within the same deadline; recognized
  # tokens are y/yes (accept) and n/no/empty (decline — the
  # [y/N] default); EOF/timeout still fail closed.
  # ======================================================
  # (a) The typeahead collision: a queued "y" plus a typed
  # "y" merge into the line "yy" — re-ask, then accept.
  v061_gap_unit 'yy
y
'
  expect_rc 0 "v061: a merged 'yy' line is re-asked, then the real answer accepts" $?
  expect_grep "v061: the 'yy' collision prints the re-ask" "$OUT" "answer y or n"
  # (b) Any other junk line behaves the same.
  v061_gap_unit 'maybe
y
'
  expect_rc 0 "v061: a junk line is re-asked, then the real answer accepts" $?
  expect_grep "v061: the junk line prints the re-ask" "$OUT" "answer y or n"
  # (c) A recognized decline is immediate — no re-ask.
  v061_gap_unit 'n
'
  expect_rc 1 "v061: a plain 'n' declines" $?
  expect_no_grep "v061: a plain 'n' is not re-asked" "$OUT" "answer y or n"
  # (d) A recognized accept is immediate — no re-ask.
  v061_gap_unit 'y
'
  expect_rc 0 "v061: a plain 'y' accepts" $?
  expect_no_grep "v061: a plain 'y' is not re-asked" "$OUT" "answer y or n"
  # (e) A bare Enter is the [y/N] default: decline, no re-ask.
  v061_gap_unit '
'
  expect_rc 1 "v061: a bare Enter declines (the [y/N] default)" $?
  expect_no_grep "v061: a bare Enter is not re-asked" "$OUT" "answer y or n"

  # (f) Dispatcher-level: the "yy" collision at the gitleaks
  # prompt, then clean answers — the push proceeds past the
  # gitleaks tier and the report records its gap accepted.
  local RF="$WORK/r-v061-2f"; v061_mk_repo "$RF"
  v061_run_hook "$RF" "$HOOK" 'yy
y
y
y
y
y
y


'
  expect_rc 0 "v061: a 'yy' collision at the gitleaks prompt does not stop the push" $?
  expect_grep "v061: the dispatcher-level collision prints the re-ask" "$OUT" "answer y or n"
  expect_grep "v061: the push proceeds past the gitleaks tier after the re-ask" "$OUT" "— check: 30-file-hygiene.sh"
  expect_grep "v061: the report records the gitleaks gap as accepted after the re-ask" "$OUT" "gitleaks: skipped"
  expect_no_grep "v061: no decline line for gitleaks after the re-ask" "$OUT" "was not confirmed"

  # (g) The same semantics at a second tier, driven at the
  # wrapper level (tools/checks/40-shellcheck.sh invoked
  # directly with a fabricated range — dispatcher-level
  # would need the gitleaks tier answered first, which case
  # (f) already covers; the wrapper is where the tier's own
  # helper call lives).
  local RG="$WORK/r-v061-2g"; v061_mk_repo "$RG"
  local tip_g base_g
  tip_g=$(git -C "$RG" rev-parse HEAD); base_g=$(git -C "$RG" rev-parse HEAD~1)
  ( cd "$RG" && printf 'yy\ny\n' | env -u GITHUB_ACTIONS \
      PATH="$MINPATH" RANGE="$base_g..$tip_g" TDIR="$T" \
      script -qec 'sh -c "\"\$TDIR/tools/checks/40-shellcheck.sh\" \"\$RANGE\""' \
      /dev/null ) >"$OUT" 2>&1
  expect_rc 0 "v061: a 'yy' collision at the shellcheck tier is re-asked, then accepts" $?
  expect_grep "v061: the shellcheck tier prints the re-ask" "$OUT" "answer y or n"
  expect_no_grep "v061: no decline line for shellcheck after the re-ask" "$OUT" "was not confirmed"

  # (h) Memo replay keeps explicit flag: EOF decline
  # memoized must not abort whole push on replay.
  python3 - "$T" "$WORK" >"$OUT" 2>&1 <<'PYEOF'
import os, sys
sys.path.insert(0, sys.argv[1] + "/tools")
import coverage_gap as cg
work = sys.argv[2]
state = os.path.join(work, "v061-memo-state")
abort = os.path.join(work, "v061-memo-abort")
os.environ["REPOKIT_GAP_STATE"] = state
os.environ["REPOKIT_GAP_ABORT"] = abort
os.environ.pop("REPOKIT_ALLOW_COVERAGE_GAPS", None)
def fake_tty(data=b""):
    import pty
    master, slave = pty.openpty()
    if data:
        os.write(master, data)
    return os.fdopen(slave, "r+b", buffering=0)
# EOF decline: terminal closes with no answer.
for f in (state, abort):
    if os.path.exists(f):
        os.unlink(f)
def eof_tty():
    import pty
    master, slave = pty.openpty()
    os.close(master)
    return os.fdopen(slave, "r+b", buffering=0)
cg._tty = eof_tty
assert cg.coverage_gap_ok("gap T", "remedy", "gitleaks") \
    is False
assert not os.path.exists(abort), "EOF marked abort"
# Replay of the EOF memo: still no abort.
assert cg.coverage_gap_ok("gap T", "remedy", "gitleaks") \
    is False
assert not os.path.exists(abort), \
    "EOF memo replay upgraded to explicit decline"
# Explicit decline: marks abort, and its replay does too.
for f in (state, abort):
    if os.path.exists(f):
        os.unlink(f)
cg._tty = lambda: fake_tty(b"n\n")
assert cg.coverage_gap_ok("gap E", "remedy", "gitleaks") \
    is False
assert os.path.exists(abort), "explicit decline no abort"
os.unlink(abort)
assert cg.coverage_gap_ok("gap E", "remedy", "gitleaks") \
    is False
assert os.path.exists(abort), \
    "explicit decline memo replay lost the abort"
print("MEMO-EXPLICIT-OK")
PYEOF
  expect_rc 0 "v061: memo replay preserves the explicit-decline flag" $?
  expect_grep "v061: memo explicit unit ran" "$OUT" "MEMO-EXPLICIT-OK"

  # ======================================================
  # ITEM 3 — the tool provisioner: `repo-kit install-tools`.
  # Hermetic: a stub curl on PATH logs its argv and serves
  # fixture bytes (never the real archives, so no happy-path
  # install can be faked — happy-path assertions stay at
  # dry-run/plan level; the real install is verified
  # separately by the coordinator). REPOKIT_TOOLS_DIR points
  # the installs at scratch.
  # ======================================================
  local CBIN="$WORK/v061-curlbin"; mkdir -p "$CBIN"
  cat > "$CBIN/curl" <<'EOF'
#!/bin/sh
echo "$@" >> "$CURL_LOG"
printf 'v061-fixture-bytes-not-a-real-archive'
EOF
  chmod +x "$CBIN/curl"
  local CURL_LOG="$WORK/v061-curl.log"

  # (a) --dry-run: the plan names every binary tool with its
  # pinned version; nothing is downloaded or installed.
  local TD_A="$WORK/v061-tools-a"
  : > "$CURL_LOG"
  CURL_LOG="$CURL_LOG" REPOKIT_TOOLS_DIR="$TD_A" \
    PATH="$CBIN:$MINPATH" \
    python3 "$T/install/repo-kit" install-tools --dry-run \
      --tooling "$T" >"$OUT" 2>&1
  expect_rc 0 "v061: install-tools --dry-run exits 0" $?
  local tool
  for tool in gitleaks shellcheck osv-scanner jscpd opengrep hadolint typos; do
    expect_grep "v061: the dry-run plan names $tool" "$OUT" "$tool"
  done
  expect_grep "v061: the dry-run plan carries the pinned gitleaks version" "$OUT" "8.30.1"
  expect_grep "v061: the dry-run plan carries the pinned typos version" "$OUT" "1.53.0"
  expect_grep "v061: the dry-run plan prints a download URL" "$OUT" "https://"
  if [ ! -e "$TD_A" ] || [ -z "$(ls -A "$TD_A" 2>/dev/null)" ]; then ok "v061: --dry-run installs nothing (tools dir absent or empty)"; else bad "v061: --dry-run installs nothing (tools dir absent or empty)"; fi
  if [ ! -s "$CURL_LOG" ]; then ok "v061: --dry-run downloads nothing (curl never invoked)"; else bad "v061: --dry-run downloads nothing (curl never invoked)"; fi

  # (b) Hash refusal: the stub serves bytes whose sha256
  # cannot match the pin — the download is refused, named
  # as a sha256 failure, and nothing is installed.
  local TD_B="$WORK/v061-tools-b"
  : > "$CURL_LOG"
  CURL_LOG="$CURL_LOG" REPOKIT_TOOLS_DIR="$TD_B" \
    PATH="$CBIN:$MINPATH" \
    python3 "$T/install/repo-kit" install-tools \
      --tooling "$T" >"$OUT" 2>&1
  expect_rc 1 "v061: a download whose sha256 mismatches the pin is refused (non-zero exit)" $?
  expect_grep "v061: the refusal names sha256" "$OUT" "sha256"
  if [ ! -e "$TD_B/gitleaks" ]; then ok "v061: the refused download is not installed"; else bad "v061: the refused download is not installed"; fi

  # (c) The requested URL carries the pinned version from
  # tools/dependencies.txt — the pin comes from the manifest.
  local TD_C="$WORK/v061-tools-c"
  : > "$CURL_LOG"
  CURL_LOG="$CURL_LOG" REPOKIT_TOOLS_DIR="$TD_C" \
    PATH="$CBIN:$MINPATH" \
    python3 "$T/install/repo-kit" install-tools \
      --tooling "$T" >"$OUT" 2>&1
  expect_grep "v061: the provisioner requests the gitleaks download" "$CURL_LOG" "gitleaks"
  expect_grep "v061: the requested gitleaks URL carries the pinned version 8.30.1" "$CURL_LOG" "8.30.1"

  # (d) Setup integration: `repo-kit setup`'s door, with the
  # gate engines missing (minimal PATH), attempts an install
  # through the provisioner — proven by the stub curl log.
  # Driven at door level with --local-only (the hosted phase
  # is out of scope here and would need the network); the
  # provisioner hookup lives in the local door.
  local RS3="$WORK/r-v061-3d"
  git init -q -b main "$RS3"; git -C "$RS3" config user.email t@t; git -C "$RS3" config user.name t
  : > "$CURL_LOG"
  printf 'none\n\n\n\n' | CURL_LOG="$CURL_LOG" \
    REPOKIT_TOOLS_DIR="$WORK/v061-tools-d" \
    PATH="$CBIN:$MINPATH" \
    python3 "$T/install/repo-kit" setup "$RS3" --tooling "$T" \
      --local-only >"$OUT" 2>&1
  if [ -s "$CURL_LOG" ]; then ok "v061: setup's door attempts a tool install when gate engines are missing"; else bad "v061: setup's door attempts a tool install when gate engines are missing (curl never invoked)"; fi

  # (d2-d5) Minor 4 (owner ruling): INTERACTIVE setup asks
  # once, default yes, before provisioning. Case (d) above
  # is piped (non-interactive) and fully cold, so it keeps
  # provisioning unasked and is unchanged. These drive the
  # door under a pty (stdin is a tty; the prompt itself is
  # on /dev/tty), answers pre-fed, --no-defaults so the
  # defaults offer does not consume them.
  v061_setup_pty() {
    local repo=$1 answers=$2 tdir=$3; shift 3
    printf '%s' "$answers" | env -u GITHUB_ACTIONS \
      CURL_LOG="$CURL_LOG" REPOKIT_TOOLS_DIR="$tdir" \
      PATH="$CBIN:$MINPATH" script -qec \
      "python3 $T/install/repo-kit setup $repo --tooling $T --local-only --no-defaults $*" \
      /dev/null >"$OUT" 2>&1
    return $?
  }
  # (d2) "n": no install attempted, remedy named, exit 0 —
  # declining is the interactive --no-tools, not a failure.
  local RS3N="$WORK/r-v061-3d2"
  git init -q -b main "$RS3N"; git -C "$RS3N" config user.email t@t; git -C "$RS3N" config user.name t
  : > "$CURL_LOG"
  v061_setup_pty "$RS3N" 'n
n
' "$WORK/v061-tools-d2"
  expect_rc 0 "v061: declining the provisioning prompt still exits 0" $?
  expect_grep "v061: interactive setup asks before provisioning" "$OUT" "Install the missing gate tools now? \[Y/n\]"
  if [ ! -s "$CURL_LOG" ]; then ok "v061: a declined provisioning prompt downloads nothing (curl never invoked)"; else bad "v061: a declined provisioning prompt downloads nothing (curl never invoked)"; fi
  expect_grep "v061: the decline note says tools are still missing" "$OUT" "provisioning declined"
  expect_grep "v061: the decline note names the remedy" "$OUT" "run \`repo-kit install-tools\`"
  # (d3) An unrecognized line is re-asked, then "n" declines.
  local RS3J="$WORK/r-v061-3d3"
  git init -q -b main "$RS3J"; git -C "$RS3J" config user.email t@t; git -C "$RS3J" config user.name t
  : > "$CURL_LOG"
  v061_setup_pty "$RS3J" 'n
maybe
n
' "$WORK/v061-tools-d3"
  expect_rc 0 "v061: junk-then-n at the provisioning prompt exits 0" $?
  expect_grep "v061: an unrecognized answer is re-asked" "$OUT" "answer y or n"
  if [ ! -s "$CURL_LOG" ]; then ok "v061: junk-then-n downloads nothing (curl never invoked)"; else bad "v061: junk-then-n downloads nothing (curl never invoked)"; fi
  # (d4) A bare Enter is the default YES: install attempted
  # (stub curl log; the fixture bytes then fail the hash
  # check, as in (b), so no exit-code claim here).
  local RS3Y="$WORK/r-v061-3d4"
  git init -q -b main "$RS3Y"; git -C "$RS3Y" config user.email t@t; git -C "$RS3Y" config user.name t
  : > "$CURL_LOG"
  v061_setup_pty "$RS3Y" 'n

' "$WORK/v061-tools-d4"
  expect_grep "v061: interactive setup asks before provisioning (default-yes case)" "$OUT" "Install the missing gate tools now? \[Y/n\]"
  if [ -s "$CURL_LOG" ]; then ok "v061: a bare Enter at the provisioning prompt attempts the install"; else bad "v061: a bare Enter at the provisioning prompt attempts the install (curl never invoked)"; fi
  # (d5) --no-tools never prompts, even interactively —
  # and the closing notes still name the missing tools
  # and the remedy, as the --no-tools help promises.
  local RS3O="$WORK/r-v061-3d5"
  git init -q -b main "$RS3O"; git -C "$RS3O" config user.email t@t; git -C "$RS3O" config user.name t
  : > "$CURL_LOG"
  v061_setup_pty "$RS3O" '' "$WORK/v061-tools-d5" --no-tools
  expect_rc 0 "v061: interactive --no-tools exits 0" $?
  expect_no_grep "v061: --no-tools never prompts" "$OUT" "Install the missing gate tools now?"
  if [ ! -s "$CURL_LOG" ]; then ok "v061: --no-tools downloads nothing (curl never invoked)"; else bad "v061: --no-tools downloads nothing (curl never invoked)"; fi
  expect_grep "v061: --no-tools closing note says provisioning was skipped" "$OUT" "provisioning skipped (--no-tools)"
  expect_grep "v061: --no-tools closing note names the remedy" "$OUT" "\`repo-kit install-tools\` installs them all"

  # (e) Structural pin shape (review fix pass, Major 1):
  # every _DARWIN_PINS value is a full 64-char lowercase-hex
  # sha256, and the pin set equals the darwin asset set in
  # _BINARY_TOOL_SPECS, both directions. Platform-independent
  # — the darwin path has no other discriminating coverage,
  # which is how a truncated 47-char pin shipped.
  python3 - "$T" >"$OUT" 2>&1 <<'PYEOF'
import importlib.machinery, importlib.util, re, sys
t = sys.argv[1]
loader = importlib.machinery.SourceFileLoader(
    "rk_v061_pins", t + "/install/repo-kit")
spec = importlib.util.spec_from_loader("rk_v061_pins", loader)
rk = importlib.util.module_from_spec(spec)
loader.exec_module(rk)
bad = [(tool, arch, pin)
       for tool, pins in rk._DARWIN_PINS.items()
       for arch, pin in pins.items()
       if not re.fullmatch(r"[0-9a-f]{64}", pin)]
assert not bad, f"malformed darwin pins: {bad}"
pin_pairs = {(tool, arch)
             for tool, pins in rk._DARWIN_PINS.items()
             for arch in pins}
asset_pairs = {(tool, arch)
               for tool, spec in rk._BINARY_TOOL_SPECS.items()
               for (plat, arch) in spec["assets"]
               if plat == "darwin"}
assert pin_pairs == asset_pairs, (
    f"darwin pin/asset mismatch: "
    f"pins-only={sorted(pin_pairs - asset_pairs)} "
    f"assets-only={sorted(asset_pairs - pin_pairs)}")
print("DARWIN-PINS-OK")
PYEOF
  expect_rc 0 "v061: every darwin pin is a 64-char sha256 and the pin set matches the darwin asset set" $?
  expect_grep "v061: the darwin pin structure check ran" "$OUT" "DARWIN-PINS-OK"

  # ======================================================
  # ITEM 4 — dashboard surfacing in setup's hosted phase:
  # _surface_dashboard(tooling, repo, target) in
  # install/repo-kit. Driven by loading the module (the
  # units section's precedent) with a stub gh on PATH: the
  # stub logs argv (and any --input body) to $GH_LOG and
  # answers `api --method GET repos/...` with a homepage
  # the case controls via $V061_HOMEPAGE.
  # ======================================================
  local GBIN="$WORK/v061-ghbin"; mkdir -p "$GBIN"
  cat > "$GBIN/gh" <<'EOF'
#!/bin/sh
echo "$@" >> "$GH_LOG"
case "$*" in
  *--input*) printf 'BODY: %s\n' "$(cat)" >> "$GH_LOG" ;;
esac
case "$*" in
  "api --method GET repos/"*) printf '{"homepage": "%s"}\n' "$V061_HOMEPAGE" ;;
  *) printf '{}\n' ;;
esac
EOF
  chmod +x "$GBIN/gh"
  local GH_LOG="$WORK/v061-gh.log"
  local DASH_URL="https://someowner.github.io/somerepo/"
  # v061_surface REPO — run _surface_dashboard once; the
  # returned notes are printed between markers into $OUT.
  v061_surface() {
    python3 - "$T" "$1" >"$OUT" 2>&1 <<'PYEOF'
import importlib.machinery, importlib.util, sys
t, repo = sys.argv[1], sys.argv[2]
loader = importlib.machinery.SourceFileLoader(
    "rk_v061", t + "/install/repo-kit")
spec = importlib.util.spec_from_loader("rk_v061", loader)
rk = importlib.util.module_from_spec(spec)
loader.exec_module(rk)
notes = rk._surface_dashboard(t, repo, "someowner/somerepo")
print("NOTES-BEGIN")
for note in notes:
    print(note)
print("NOTES-END")
PYEOF
    return $?
  }
  v061_mk_dash_repo() {
    git init -q -b main "$1"; git -C "$1" config user.email t@t; git -C "$1" config user.name t
    printf '# Fixture Title\n\nbody text\n' > "$1/README.md"
    git -C "$1" add -A; git -C "$1" commit -qm init
  }

  # (a) Homepage already set: never PATCHed; the notes carry
  # the dashboard URL without claiming the homepage was set.
  local RDA="$WORK/r-v061-4a"; v061_mk_dash_repo "$RDA"
  : > "$GH_LOG"
  ( export PATH="$GBIN:$PATH" GH_LOG="$GH_LOG" \
      V061_HOMEPAGE="https://example.com/already"; \
    v061_surface "$RDA" )
  expect_no_grep "v061: a repo with a homepage already set is never PATCHed" "$GH_LOG" "PATCH"
  expect_grep "v061: the notes include the dashboard URL" "$OUT" "$DASH_URL"
  expect_no_grep "v061: the notes do not claim the homepage was set" "$OUT" "set the homepage"

  # (b) Homepage empty: it is set via PATCH carrying the
  # dashboard URL, and the README gains the URL exactly once.
  local RDB="$WORK/r-v061-4b"; v061_mk_dash_repo "$RDB"
  : > "$GH_LOG"
  ( export PATH="$GBIN:$PATH" GH_LOG="$GH_LOG" \
      V061_HOMEPAGE=""; v061_surface "$RDB" )
  expect_grep "v061: an empty homepage is PATCHed" "$GH_LOG" "PATCH"
  expect_grep "v061: the PATCH carries the dashboard URL" "$GH_LOG" "$DASH_URL"
  n=$(v061_count "$DASH_URL" "$RDB/README.md")
  if [ "$n" = "1" ]; then ok "v061: the README gains the dashboard URL exactly once"; else bad "v061: the README gains the dashboard URL exactly once (got $n)"; fi

  # (c) Idempotence: a second run (the stub now reports the
  # homepage set) issues no PATCH and leaves the README
  # byte-identical, still with exactly one URL.
  : > "$GH_LOG"
  ( export PATH="$GBIN:$PATH" GH_LOG="$GH_LOG" \
      V061_HOMEPAGE="$DASH_URL"; v061_surface "$RDB" )
  expect_no_grep "v061: the second run issues no PATCH once the homepage is set" "$GH_LOG" "PATCH"
  n=$(v061_count "$DASH_URL" "$RDB/README.md")
  if [ "$n" = "1" ]; then ok "v061: the README still carries the dashboard URL exactly once after the second run"; else bad "v061: the README still carries the dashboard URL exactly once after the second run (got $n)"; fi
  local md_before md_after
  md_before=$(md5sum "$RDB/README.md")
  ( export PATH="$GBIN:$PATH" GH_LOG="$GH_LOG" \
      V061_HOMEPAGE="$DASH_URL"; v061_surface "$RDB" )
  md_after=$(md5sum "$RDB/README.md")
  if [ "$md_before" = "$md_after" ]; then ok "v061: a repeat run leaves the README byte-identical"; else bad "v061: a repeat run leaves the README byte-identical"; fi
}

section_v062() {
  # v0.6.2 cold-setup round (R6): stock-macOS provisioning,
  # failure report + rechecked summary, context-aware
  # footers, pattern append, repo-kit shim, gate PATH
  # fallback.
  local T="$WORK/t-v062"
  new_tooling "$T"
  local MINPATH="$WORK/minpath-v062"
  make_minpath "$MINPATH"

  # ---- tar fallback: validated extraction (unit).
  python3 - "$T" "$WORK" >"$OUT" 2>&1 <<'PYEOF'
import importlib.machinery, importlib.util, io, os, sys, tarfile
t, work = sys.argv[1], sys.argv[2]
loader = importlib.machinery.SourceFileLoader(
    "rk_v062", t + "/install/repo-kit")
spec = importlib.util.spec_from_loader("rk_v062", loader)
rk = importlib.util.module_from_spec(spec)
loader.exec_module(rk)

def mk_tar(path, members):
    with tarfile.open(path, "w:gz") as tar:
        for name, data, kind in members:
            info = tarfile.TarInfo(name)
            if kind == "link":
                info.type = tarfile.SYMTYPE
                info.linkname = "/etc/passwd"
                tar.addfile(info)
            else:
                info.size = len(data)
                tar.addfile(info, io.BytesIO(data))

good = os.path.join(work, "v062-good.tar.gz")
mk_tar(good, [("tool", b"#!/bin/sh\necho hi\n", "file")])
dest = os.path.join(work, "v062-extract-good")
os.makedirs(dest)
with tarfile.open(good) as tar:
    rk._extract_tar_validated(tar, dest, "tool")
assert open(os.path.join(dest, "tool"), "rb").read() \
    .startswith(b"#!/bin/sh")

for label, members in [
        ("traversal", [("../evil", b"x", "file")]),
        ("absolute", [("/tmp/evil", b"x", "file")]),
        ("symlink", [("tool", b"", "link")])]:
    bad = os.path.join(work, f"v062-{label}.tar.gz")
    mk_tar(bad, members)
    d = os.path.join(work, f"v062-extract-{label}")
    os.makedirs(d)
    try:
        with tarfile.open(bad) as tar:
            rk._extract_tar_validated(tar, d, "tool")
    except OSError:
        pass
    else:
        raise AssertionError(f"{label} archive was extracted")
    assert not os.listdir(d), f"{label}: partial extraction"
print("TAR-FALLBACK-OK")
PYEOF
  expect_rc 0 "v062: validated tar extraction installs good archives, refuses traversal/absolute/symlink whole" $?
  expect_grep "v062: the tar fallback unit ran" "$OUT" "TAR-FALLBACK-OK"

  # ---- pip flag: only with the EXTERNALLY-MANAGED marker.
  REPOKIT_TOOLS_DIR="$WORK/v062-tools-dry" PATH="$MINPATH" \
    python3 "$T/install/repo-kit" install-tools --dry-run \
      --tooling "$T" >"$OUT" 2>&1
  expect_rc 0 "v062: install-tools --dry-run exits 0" $?
  expect_grep "v062: install-tools --dry-run plan names the repo-kit shim" "$OUT" "repo-kit shim — symlink"
  expect_grep "v062: install-tools --dry-run plan names pip entry-point linking" "$OUT" "check-merge-conflict"
  if python3 -c "import sysconfig,os,sys; sys.exit(0 if os.path.exists(os.path.join(sysconfig.get_path('stdlib'),'EXTERNALLY-MANAGED')) else 1)"; then
    expect_grep "v062: externally-managed Python keeps --break-system-packages in the plan" "$OUT" "break-system-packages"
  else
    expect_no_grep "v062: non-externally-managed Python omits --break-system-packages from the plan" "$OUT" "break-system-packages"
  fi

  # ---- shim: create, idempotent, foreign file refused.
  python3 - "$T" "$WORK" >"$OUT" 2>&1 <<'PYEOF'
import importlib.machinery, importlib.util, os, sys
t, work = sys.argv[1], sys.argv[2]
loader = importlib.machinery.SourceFileLoader(
    "rk_v062s", t + "/install/repo-kit")
spec = importlib.util.spec_from_loader("rk_v062s", loader)
rk = importlib.util.module_from_spec(spec)
loader.exec_module(rk)
dest = os.path.join(work, "v062-shimbin")
ok, msg = rk._install_shim(t, dest)
assert ok, msg
link = os.path.join(dest, "repo-kit")
assert os.path.islink(link)
assert os.path.realpath(link) == os.path.realpath(
    os.path.join(t, "install", "repo-kit"))
ok, msg = rk._install_shim(t, dest)
assert ok, msg
dest2 = os.path.join(work, "v062-shimbin-foreign")
os.makedirs(dest2)
with open(os.path.join(dest2, "repo-kit"), "w") as fh:
    fh.write("mine\n")
ok, msg = rk._install_shim(t, dest2)
assert not ok
assert open(os.path.join(dest2, "repo-kit")).read() == "mine\n"
print("SHIM-OK")
PYEOF
  expect_rc 0 "v062: shim installs, is idempotent, and refuses to overwrite a foreign file" $?
  expect_grep "v062: the shim unit ran" "$OUT" "SHIM-OK"

  # ---- setup failure report + rechecked still-missing +
  # context-aware footers. Three tools pre-installed in the
  # tools dir (fallback lookup finds them); the rest fail
  # the hash check via stub curl. Non-interactive partial
  # install would only note, so drive it under a pty and
  # accept the provisioning prompt.
  local CBIN="$WORK/v062-curlbin"; mkdir -p "$CBIN"
  cat > "$CBIN/curl" <<'EOF'
#!/bin/sh
printf 'v062-fixture-bytes'
EOF
  chmod +x "$CBIN/curl"
  local TD="$WORK/v062-tools-partial"; mkdir -p "$TD"
  local tool
  for tool in osv-scanner opengrep hadolint; do
    printf '#!/bin/sh\necho 0.0.0\n' > "$TD/$tool"
    chmod +x "$TD/$tool"
  done
  local RS="$WORK/r-v062-setup"
  git init -q -b main "$RS"; git -C "$RS" config user.email t@t; git -C "$RS" config user.name t
  printf 'n\ny\n' | env -u GITHUB_ACTIONS \
    REPOKIT_TOOLS_DIR="$TD" PATH="$CBIN:$MINPATH" \
    script -qec \
    "python3 $T/install/repo-kit setup $RS --tooling $T --local-only --no-defaults" \
    /dev/null >"$OUT" 2>&1
  expect_rc 1 "v062: setup with failing provisioning exits 1" $?
  expect_grep "v062: the failure report banner prints" "$OUT" "FAILURES NEEDING ATTENTION"
  expect_grep "v062: the failure report names the fix" "$OUT" "re-run \`repo-kit install-tools\`"
  expect_grep "v062: still-missing is rechecked (gitleaks named)" "$OUT" "still missing: gitleaks"
  expect_no_grep "v062: still-missing excludes tools already installed (osv-scanner)" "$OUT" "still missing: gitleaks, shellcheck, osv-scanner"
  expect_no_grep "v062: status footer suppressed inside setup" "$OUT" "Run \`repo-kit setup\` to change any of this"
  expect_no_grep "v062: init provision next-step suppressed inside setup" "$OUT" "then run \`repo-kit provision\`"
  if [ -L "$TD/repo-kit" ]; then ok "v062: setup installs the repo-kit shim into the tools dir"; else bad "v062: setup installs the repo-kit shim into the tools dir"; fi


  # ---- pip entry points: linked from the user-scripts dir
  # into the tools dir, discoverable via the fallback when
  # the two dirs differ (stock macOS), foreign file refused;
  # and the version probe resolves through the fallback.
  python3 - "$T" "$WORK" >"$OUT" 2>&1 <<'PYEOF2'
import importlib.machinery, importlib.util, os, sys
t, work = sys.argv[1], sys.argv[2]
loader = importlib.machinery.SourceFileLoader(
    "rk_v062p", t + "/install/repo-kit")
spec = importlib.util.spec_from_loader("rk_v062p", loader)
rk = importlib.util.module_from_spec(spec)
loader.exec_module(rk)
scripts = os.path.join(work, "v062-user-scripts")
dest = os.path.join(work, "v062-pip-tools")
os.makedirs(scripts)
for entry, ver in [("lizard", "1.26.1")] + [
        (e, "6.0.0") for e in
        rk._PIP_ENTRY_POINTS["pre-commit-hooks"]]:
    with open(os.path.join(scripts, entry), "w") as fh:
        fh.write("#!/bin/sh\necho %s\n" % ver)
    os.chmod(os.path.join(scripts, entry), 0o755)
for pkg in ("lizard", "pre-commit-hooks"):
    results = rk._link_pip_entry_points(pkg, dest, scripts)
    assert all(ok for ok, _ in results), results
    results = rk._link_pip_entry_points(pkg, dest, scripts)
    assert all(ok for ok, _ in results), results
os.environ["PATH"] = "/usr/bin:/bin"
os.environ["REPOKIT_TOOLS_DIR"] = dest
for entry in ("lizard", "check-merge-conflict"):
    found = rk._which_tool(entry)
    assert found == os.path.join(dest, entry), (entry, found)
assert rk._probe_reports_version("lizard", "1.26.1")
dest2 = os.path.join(work, "v062-pip-tools-foreign")
os.makedirs(dest2)
with open(os.path.join(dest2, "lizard"), "w") as fh:
    fh.write("mine\n")
results = rk._link_pip_entry_points("lizard", dest2, scripts)
assert not all(ok for ok, _ in results), results
assert open(os.path.join(dest2, "lizard")).read() == "mine\n"
print("PIP-LINK-OK")
PYEOF2
  expect_rc 0 "v062: pip entry points link into the tools dir and the fallback finds them" $?
  expect_grep "v062: the pip-link unit ran" "$OUT" "PIP-LINK-OK"

  # ---- export line on setup paths that never reach
  # install-tools: provisioning declined, and all tools
  # already present. Tools dir is not on PATH in either.
  printf 'n\nn\n' | env -u GITHUB_ACTIONS \
    REPOKIT_TOOLS_DIR="$TD" PATH="$CBIN:$MINPATH" \
    script -qec \
    "python3 $T/install/repo-kit setup $RS --tooling $T --local-only --no-defaults" \
    /dev/null >"$OUT" 2>&1
  expect_grep "v062: setup prints the PATH export line when provisioning is declined" "$OUT" "export PATH=\"$TD:"
  local TD2="$WORK/v062-tools-all"; mkdir -p "$TD2"
  for tool in gitleaks shellcheck osv-scanner jscpd lizard opengrep hadolint typos check-merge-conflict; do
    printf '#!/bin/sh\necho 0.0.0\n' > "$TD2/$tool"
    chmod +x "$TD2/$tool"
  done
  printf 'n\n' | env -u GITHUB_ACTIONS \
    REPOKIT_TOOLS_DIR="$TD2" PATH="$CBIN:$MINPATH" \
    script -qec \
    "python3 $T/install/repo-kit setup $RS --tooling $T --local-only --no-defaults" \
    /dev/null >"$OUT" 2>&1
  expect_grep "v062: setup prints the PATH export line when all tools are already present" "$OUT" "export PATH=\"$TD2:"

  # Standalone footers unchanged.
  ( cd "$RS" && python3 "$T/install/repo-kit" ) >"$OUT" 2>&1
  expect_grep "v062: standalone status keeps its setup footer" "$OUT" "Run \`repo-kit setup\` to change any of this"

  # ---- pattern append flow (pty): existing list, add a
  # handle that duplicates an existing line plus a new
  # company name; dedup + report.
  local TP="$WORK/t-v062-pat"; new_tooling "$TP"
  local RP="$WORK/r-v062-pat"
  git init -q -b main "$RP"; git -C "$RP" config user.email t@t; git -C "$RP" config user.name t
  printf 'y\n\n\n\nswordfish\nExample Holdings Co\n\n\n\n' | \
    env -u GITHUB_ACTIONS REPOKIT_TOOLS_DIR="$WORK/v062-tools-pat" \
    PATH="$CBIN:$MINPATH" script -qec \
    "python3 $TP/install/repo-kit setup $RP --tooling $TP --local-only --no-defaults --no-tools" \
    /dev/null >"$OUT" 2>&1
  expect_grep "v062: setup offers to add to the existing pattern list" "$OUT" "Add to it? \\[y/N\\]"
  expect_grep "v062: append reports the added count" "$OUT" "added 1 new pattern"
  expect_grep "v062: the company name was appended" "$TP/patterns-relaxed.txt" "Example"
  local n
  n=$(grep -c '^swordfish$' "$TP/patterns-relaxed.txt")
  if [ "$n" = "1" ]; then ok "v062: append dedups against existing lines"; else bad "v062: append dedups against existing lines (got $n)"; fi

  # ---- gate PATH fallback: fake gitleaks only in the tools
  # dir, PATH minimal; the dispatcher appends the dir, so
  # no gitleaks coverage gap.
  local TG="$WORK/t-v062-gate"; new_tooling "$TG"
  local RG="$WORK/r-v062-gate"
  git init -q -b main "$RG"; git init -q --bare "$RG-remote.git"
  git -C "$RG" config user.email t@t; git -C "$RG" config user.name t
  git -C "$RG" remote add origin "$RG-remote.git"
  echo clean > "$RG/a.txt"; commit "$RG" init
  printf '#!/bin/sh\necho hello\n' > "$RG/run.sh"; commit "$RG" tip
  local GTD="$WORK/v062-gate-tools"; mkdir -p "$GTD"
  printf '#!/bin/sh\nexit 0\n' > "$GTD/gitleaks"; chmod +x "$GTD/gitleaks"
  local HOOKF="$WORK/v062-pre-push.baked"
  sed "s|__TOOLING_HOME__|$TG|g" "$TG/hooks/pre-push" > "$HOOKF"
  chmod +x "$HOOKF"
  local tip base refl
  tip=$(git -C "$RG" rev-parse HEAD); base=$(git -C "$RG" rev-parse HEAD~1)
  refl="refs/heads/main $tip refs/heads/main $base"
  ( cd "$RG" && printf 'y\ny\ny\ny\ny\ny\ny\ny\n\n\n' \
    | env -u GITHUB_ACTIONS PATH="$MINPATH" \
        REPOKIT_TOOLS_DIR="$GTD" REFL="$refl" HOOKF="$HOOKF" \
        script -qec \
        'sh -c "printf \"%s\\n\" \"\$REFL\" | \"\$HOOKF\" origin local"' \
        /dev/null ) >"$OUT" 2>&1
  expect_rc 0 "v062: gate completes with gitleaks only in the tools dir" $?
  expect_no_grep "v062: no gitleaks coverage gap when the fallback finds it" "$OUT" "Next steps: install gitleaks"

  # ---- agent mode: a shell-exported REPOKIT_TOOLS_DIR is
  # scrubbed (ADR-001) — the fake gitleaks there must NOT
  # run; the check gaps instead.
  local TA="$WORK/t-v062-agent"; new_tooling "$TA"
  touch "$TA/hooks/enforced.marker"
  local ATD="$WORK/v062-agent-tools"; mkdir -p "$ATD"
  printf '#!/bin/sh\ntouch "%s/v062-agent-ran"\nexit 0\n' "$WORK" > "$ATD/gitleaks"
  chmod +x "$ATD/gitleaks"
  local HOOKA="$WORK/v062-pre-push.agent"
  sed "s|__TOOLING_HOME__|$TA|g" "$TA/hooks/pre-push" > "$HOOKA"
  chmod +x "$HOOKA"
  ( cd "$RG" && printf 'y\ny\ny\ny\ny\ny\ny\ny\n\n\n' \
    | env -u GITHUB_ACTIONS PATH="$MINPATH" \
        REPOKIT_TOOLS_DIR="$ATD" REFL="$refl" HOOKF="$HOOKA" \
        script -qec \
        'sh -c "printf \"%s\\n\" \"\$REFL\" | \"\$HOOKF\" origin local"' \
        /dev/null ) >"$OUT" 2>&1
  if [ ! -e "$WORK/v062-agent-ran" ]; then ok "v062: agent mode ignores a shell-exported REPOKIT_TOOLS_DIR"; else bad "v062: agent mode ignores a shell-exported REPOKIT_TOOLS_DIR"; fi
  expect_grep "v062: agent mode gaps on gitleaks instead of using the shell tools dir" "$OUT" "gitleaks not installed"

  # ---- PATH wins over the tools dir when both have the
  # tool (fallback is appended, never prepended).
  local PBIN="$WORK/v062-pathbin"; mkdir -p "$PBIN"
  printf '#!/bin/sh\ntouch "%s/v062-path-ran"\nexit 0\n' "$WORK" > "$PBIN/gitleaks"
  chmod +x "$PBIN/gitleaks"
  printf '#!/bin/sh\ntouch "%s/v062-toolsdir-ran"\nexit 0\n' "$WORK" > "$GTD/gitleaks"
  chmod +x "$GTD/gitleaks"
  ( cd "$RG" && printf 'y\ny\ny\ny\ny\ny\ny\ny\n\n\n' \
    | env -u GITHUB_ACTIONS PATH="$PBIN:$MINPATH" \
        REPOKIT_TOOLS_DIR="$GTD" REFL="$refl" HOOKF="$HOOKF" \
        script -qec \
        'sh -c "printf \"%s\\n\" \"\$REFL\" | \"\$HOOKF\" origin local"' \
        /dev/null ) >"$OUT" 2>&1
  expect_rc 0 "v062: gate completes with gitleaks on PATH and in the tools dir" $?
  if [ -e "$WORK/v062-path-ran" ] && [ ! -e "$WORK/v062-toolsdir-ran" ]; then ok "v062: PATH gitleaks wins over the tools-dir fallback"; else bad "v062: PATH gitleaks wins over the tools-dir fallback"; fi
}


section_v063() {
  # v0.6.3 fix round (R11 + R10): hygiene entry-point parity
  # + missing-tool coverage gap (never a false finding),
  # gate end summary, commit-msg type-prefix menu,
  # CODEOWNERS self-modification classification.
  local T="$WORK/t-v063"; new_tooling "$T"
  local MINPATH="$WORK/minpath-v063"; make_minpath "$MINPATH"
  local OUT="$WORK/v063.out"

  # ---- parity: _PIP_ENTRY_POINTS names exactly the tools
  # file_hygiene invokes.
  python3 - "$SRC" >"$OUT" 2>&1 <<'PYEOF'
import ast, sys
src = sys.argv[1]
def assign(path, name):
    tree = ast.parse(open(path).read())
    for node in tree.body:
        if isinstance(node, ast.Assign) and any(
                isinstance(t, ast.Name) and t.id == name
                for t in node.targets):
            return ast.literal_eval(node.value)
    raise SystemExit(f"{name} not found in {path}")
hygiene = set(assign(src + "/tools/file_hygiene.py",
                     "HYGIENE_TOOLS"))
pip = assign(src + "/install/repo-kit", "_PIP_ENTRY_POINTS")
assert set(pip["pre-commit-hooks"]) == hygiene, (
    pip["pre-commit-hooks"], hygiene)
gate = assign(src + "/install/repo-kit", "GATE_TOOL_NAMES")
assert hygiene <= set(gate), gate
print("PARITY-OK")
PYEOF
  expect_rc 0 "v063: pip entry-point map matches hygiene tool list" $?
  expect_grep "v063: parity unit ran" "$OUT" "PARITY-OK"

  # ---- hygiene primary with NO tools anywhere: coverage
  # gap named once per tool, hard failure, and NO false
  # trailing-whitespace / final-newline findings.
  local R="$WORK/r-v063-hyg"
  git init -q -b main "$R"; git -C "$R" config user.email t@t; git -C "$R" config user.name t
  echo base > "$R/a.txt"; commit "$R" "chore: base"
  printf 'clean line\n' > "$R/b.md"; commit "$R" "docs: clean"
  local EMPTYTD="$WORK/v063-empty-tools"; mkdir -p "$EMPTYTD"
  ( cd "$R" && env PATH="$MINPATH" REPOKIT_TOOLS_DIR="$EMPTYTD" \
      python3 "$SRC/tools/file_hygiene.py" --repo . \
        --range "HEAD~1..HEAD" --mode primary ) >"$OUT" 2>&1
  expect_rc 1 "v063: hygiene primary with missing tools fails" $?
  expect_grep "v063: missing tool reported as coverage gap" "$OUT" "could not run — that part of the check did not happen (coverage gap, not a finding)"
  expect_grep "v063: gap remedy names install-tools" "$OUT" "repo-kit install-tools"
  expect_no_grep "v063: no false trailing-whitespace finding" "$OUT" "has trailing whitespace as committed"
  expect_no_grep "v063: no false final-newline finding" "$OUT" "has a missing final newline as committed"

  # ---- hygiene resolves tools from the tools dir fallback.
  local TD="$WORK/v063-tools"; mkdir -p "$TD"
  local tool
  for tool in check-merge-conflict detect-private-key check-json check-yaml check-toml trailing-whitespace-fixer end-of-file-fixer; do
    printf '#!/bin/sh\nexit 0\n' > "$TD/$tool"; chmod +x "$TD/$tool"
  done
  ( cd "$R" && env PATH="$MINPATH" REPOKIT_TOOLS_DIR="$TD" \
      python3 "$SRC/tools/file_hygiene.py" --repo . \
        --range "HEAD~1..HEAD" --mode primary ) >"$OUT" 2>&1
  expect_rc 0 "v063: hygiene finds entry points in the tools dir" $?
  expect_grep "v063: hygiene clean via tools-dir fallback" "$OUT" "file hygiene (pre-commit-hooks): clean"

  # ---- end summary: last thing printed, failures first
  # with fix lines, warnings grouped, advisory counted.
  local ITEMS="$WORK/v063-items.jsonl"
  printf '%s\n' '{"range":"HEAD~1..HEAD","check":"patterns","class":"security","text":"CODEOWNERS edited"}' '{"range":"HEAD~1..HEAD","check":"duplication","class":"attention","text":"clone found"}' > "$ITEMS"
  printf 'range\tHEAD~1..HEAD\ncheck\tpatterns\tpassed\t\ncheck\thygiene\tfailed\texit 1\ncheck\tduplication\tadvisory-with-findings\texit 1\ncheck\ttypos\tskipped\tdisabled\n' \
    | REPOKIT_TOOLING_HOME="$SRC" python3 "$SRC/tools/gate_report.py" \
        --repo "$R" --items-file "$ITEMS" >"$OUT" 2>&1
  expect_rc 0 "v063: gate report renders" $?
  expect_grep "v063: end summary banner names failure count" "$OUT" "FAILURES NEEDING ATTENTION (1): hygiene"
  expect_grep "v063: end summary gives a fix line" "$OUT" "Fix: fix the files named above"
  expect_grep "v063: end summary groups warnings" "$OUT" "Warnings/flags (2 item(s), grouped)"
  expect_grep "v063: end summary counts advisory" "$OUT" "Advisory-with-findings (1): duplication"
  local last
  last=$(tail -1 "$OUT")
  case "$last" in *'!!!!'*) ok "v063: summary banner is the last line" ;; *) bad "v063: summary banner is the last line (got: $last)" ;; esac

  # ---- commit-msg hook: non-TTY personal passes unchanged;
  # prefixed passes; agent mode hard-fails with remedy;
  # config off-switch; pty menu prepends chosen prefix.
  local CM="$WORK/v063-commit-msg"
  sed "s|\"__TOOLING_HOME__\"|'$T'|" "$SRC/hooks/commit-msg" > "$CM"
  chmod +x "$CM"
  printf 'add a thing\n' > "$WORK/v063-msg.txt"
  ( cd "$R" && setsid python3 "$CM" "$WORK/v063-msg.txt" ) >"$OUT" 2>&1
  expect_rc 0 "v063: commit-msg non-TTY personal passes" $?
  expect_grep "v063: commit-msg non-TTY leaves subject alone" "$WORK/v063-msg.txt" "^add a thing$"
  touch "$T/hooks/enforced.marker"
  ( cd "$R" && setsid python3 "$CM" "$WORK/v063-msg.txt" ) >"$OUT" 2>&1
  expect_rc 1 "v063: commit-msg agent mode hard-fails unprefixed" $?
  expect_grep "v063: agent remedy names the fix" "$OUT" "amend the subject to start with a Conventional Commits type"
  printf 'fix: already prefixed\n' > "$WORK/v063-msg.txt"
  ( cd "$R" && setsid python3 "$CM" "$WORK/v063-msg.txt" ) >"$OUT" 2>&1
  expect_rc 0 "v063: commit-msg agent mode passes prefixed" $?
  rm -f "$T/hooks/enforced.marker"
  export REPOKIT_COMMIT_FORMAT_PROMPT=off
  printf 'add a thing\n' > "$WORK/v063-msg.txt"
  ( cd "$R" && printf '2\n' | script -qec "python3 $CM $WORK/v063-msg.txt" /dev/null ) >"$OUT" 2>&1
  expect_grep "v063: config off-switch suppresses the menu" "$WORK/v063-msg.txt" "^add a thing$"
  unset REPOKIT_COMMIT_FORMAT_PROMPT
  ( cd "$R" && printf '2\n' | script -qec "python3 $CM $WORK/v063-msg.txt" /dev/null ) >"$OUT" 2>&1
  expect_grep "v063: menu choice 2 prepends fix:" "$WORK/v063-msg.txt" "^fix: add a thing$"
  expect_grep "v063: menu names the off-switch" "$OUT" "repokit.commit-format-prompt false"
  expect_grep "v063: menu glosses chore vs fix" "$OUT" "maintenance, no behavior change"

  # ---- CODEOWNERS is self-modification surface (R10-B).
  python3 - "$SRC" >"$OUT" 2>&1 <<'PYEOF'
import sys
sys.path.insert(0, sys.argv[1] + "/tools")
import self_modification as sm
for p in ("CODEOWNERS", ".github/CODEOWNERS",
          "docs/CODEOWNERS"):
    assert sm.classify(p) == "code ownership", p
assert sm.classify("sub/CODEOWNERS") is None
print("CODEOWNERS-CLASSIFY-OK")
PYEOF
  expect_rc 0 "v063: CODEOWNERS paths classify as code ownership" $?

  # ---- agent mode: env-sourced tools-dir fallback is
  # CLOSED (review Major). Fake entry points in the fallback
  # dir must never execute; the tools gap instead.
  local FAKE="$WORK/v063-fake-tools"; mkdir -p "$FAKE"
  for tool in check-merge-conflict detect-private-key check-json check-yaml check-toml trailing-whitespace-fixer end-of-file-fixer; do
    printf '#!/bin/sh\ntouch "%s/v063-fake-ran"\nexit 0\n' "$WORK" > "$FAKE/$tool"
    chmod +x "$FAKE/$tool"
  done
  ( cd "$R" && env PATH="$MINPATH" REPOKIT_AGENT_MODE=1 \
      REPOKIT_TOOLS_DIR="$FAKE" \
      python3 "$SRC/tools/file_hygiene.py" --repo . \
        --range "HEAD~1..HEAD" --mode primary ) >"$OUT" 2>&1
  expect_rc 1 "v063: agent mode hygiene gaps without PATH tools" $?
  if [ ! -e "$WORK/v063-fake-ran" ]; then ok "v063: agent mode never executes env-directed fake entry points"; else bad "v063: agent mode never executes env-directed fake entry points"; fi
  expect_grep "v063: agent gap is a coverage gap, not a finding" "$OUT" "coverage gap, not a finding"

  # ---- end summary dedup: duplicate records count once.
  printf 'range\tHEAD~1..HEAD\ncheck\thygiene\tfailed\texit 1\ncheck\thygiene\tfailed\texit 1\ncheck\thygiene\tadvisory-with-findings\texit 1\n' \
    | REPOKIT_TOOLING_HOME="$SRC" python3 "$SRC/tools/gate_report.py" \
        --repo "$R" >"$OUT" 2>&1
  expect_grep "v063: end summary dedups failed checks" "$OUT" "FAILURES NEEDING ATTENTION (1): hygiene"
  expect_no_grep "v063: failed check not also advisory" "$OUT" "Advisory-with-findings"

  # ---- commit-msg unrecognized choice re-asks.
  printf 'add a thing\n' > "$WORK/v063-msg.txt"
  ( cd "$R" && printf '9\n2\n' | script -qec "python3 $CM $WORK/v063-msg.txt" /dev/null ) >"$OUT" 2>&1
  expect_grep "v063: unrecognized choice is re-asked" "$OUT" "is not a choice"
  expect_grep "v063: re-ask then choice applies" "$WORK/v063-msg.txt" "^fix: add a thing$"
}


section_cpp() {
  # The C++ round: clang-format canonical (blocking, the
  # twelfth check) + gersemi advisory + clang-tidy
  # advisory/database-gated, all inside
  # tools/checks/93-clang-format.sh /
  # tools/clang_format_check.py. Most cases run against
  # stub engines on PATH emitting the REAL engines' output
  # shapes and exit codes (clang-format --dry-run --Werror
  # violation lines on stderr, exit 1; gersemi --check
  # "<path> would be reformatted", exit 1; clang-tidy
  # warning lines, exit 0); CPP_STUB_LOG records argv.
  # Real-engine cases at the end are guarded on the pinned
  # versions actually being on PATH.
  local T="$WORK/t-cpp"
  new_tooling "$T"
  local ENG="$SRC/tools/clang_format_check.py"
  local WRAP="$SRC/tools/checks/93-clang-format.sh"
  local RD="$WORK/r-cpp-dirty" RC="$WORK/r-cpp-clean" \
        RN="$WORK/r-cpp-noconfig" RNE="$WORK/r-cpp-nested" \
        RCM="$WORK/r-cpp-cmakefmt" RGE="$WORK/r-cpp-gersemi" \
        RTY="$WORK/r-cpp-tidy" RNO="$WORK/r-cpp-none"
  # RD: root config, one clean + one dirty source, one
  # dirty CMake file.
  git init -q -b main "$RD"; git -C "$RD" config user.email t@t; git -C "$RD" config user.name t
  mkdir -p "$RD/src"
  printf 'BasedOnStyle: LLVM\n' > "$RD/.clang-format"
  printf 'int add(int a, int b) { return a + b; }\n' > "$RD/src/clean.cpp"
  printf 'int sub(int a,int b){return a-b;} // BADFMT\n' > "$RD/src/dirty.cpp"
  printf 'set(  X   1  )\n' > "$RD/dirty.cmake"
  git -C "$RD" add -A; git -C "$RD" commit -qm "feat: cpp dirty"
  # RC: clean source + clean CMake under a root config.
  git init -q -b main "$RC"; git -C "$RC" config user.email t@t; git -C "$RC" config user.name t
  printf 'BasedOnStyle: LLVM\n' > "$RC/.clang-format"
  printf 'int add(int a, int b) { return a + b; }\n' > "$RC/main.cpp"
  printf 'cmake_minimum_required(VERSION 3.16)\nproject(demo)\n' > "$RC/CMakeLists.txt"
  git -C "$RC" add -A; git -C "$RC" commit -qm "feat: cpp clean"
  # RN: sources but NO config anywhere (the OBS shape at
  # spike time) — named advisory skip, never a default
  # style, never a block.
  git init -q -b main "$RN"; git -C "$RN" config user.email t@t; git -C "$RN" config user.name t
  mkdir -p "$RN/src"
  printf 'int main() { return 0; }\n' > "$RN/src/main.cpp"
  git -C "$RN" add -A; git -C "$RN" commit -qm "feat: cpp no config"
  # RNE: nested config only — covered in personal mode,
  # uncovered in agent mode (root config only there).
  git init -q -b main "$RNE"; git -C "$RNE" config user.email t@t; git -C "$RNE" config user.name t
  mkdir -p "$RNE/src"
  printf 'BasedOnStyle: LLVM\n' > "$RNE/src/.clang-format"
  printf 'int sub(int a,int b){return a-b;} // BADFMT\n' > "$RNE/src/dirty.cpp"
  git -C "$RNE" add -A; git -C "$RNE" commit -qm "feat: nested config"
  # RCM: cmake-format repo — gersemi skips by name even
  # though the CMake file would be reformatted.
  git init -q -b main "$RCM"; git -C "$RCM" config user.email t@t; git -C "$RCM" config user.name t
  printf 'format:\n  tab_size: 2\n' > "$RCM/.cmake-format.yaml"
  printf 'set(  X   1  )\n' > "$RCM/dirty.cmake"
  git -C "$RCM" add -A; git -C "$RCM" commit -qm "feat: cmake-format repo"
  # RGE: .gersemirc with a definitions file (the OBS
  # shape) — extracted with the config, clean verdict.
  git init -q -b main "$RGE"; git -C "$RGE" config user.email t@t; git -C "$RGE" config user.name t
  mkdir -p "$RGE/cmake/linux"
  printf 'definitions:\n  - cmake/linux/helpers.cmake\n' > "$RGE/.gersemirc"
  printf 'function(set_target_properties_plugin target)\nendfunction()\n' > "$RGE/cmake/linux/helpers.cmake"
  printf 'set_target_properties_plugin(mytarget)\n' > "$RGE/CMakeLists.txt"
  git -C "$RGE" add -A; git -C "$RGE" commit -qm "feat: gersemi definitions"
  # RTY: .clang-tidy committed, source with a tidy
  # finding; the database arrives later (working tree).
  git init -q -b main "$RTY"; git -C "$RTY" config user.email t@t; git -C "$RTY" config user.name t
  mkdir -p "$RTY/src"
  printf 'BasedOnStyle: LLVM\n' > "$RTY/.clang-format"
  printf 'Checks: "modernize-use-nullptr"\n' > "$RTY/.clang-tidy"
  printf 'int main() {\n  int *p = 0;\n  return p == 0;\n}\n' > "$RTY/src/main.cpp"
  git -C "$RTY" add -A; git -C "$RTY" commit -qm "feat: tidy target"
  # RNO: nothing C/C++/CMake in range.
  git init -q -b main "$RNO"; git -C "$RNO" config user.email t@t; git -C "$RNO" config user.name t
  echo base > "$RNO/README.md"; git -C "$RNO" add -A; git -C "$RNO" commit -qm "docs: base"
  echo more >> "$RNO/README.md"; git -C "$RNO" add -A; git -C "$RNO" commit -qm "docs: more"

  # The stub engines, in the real engines' shapes.
  local STUB="$WORK/cpp-stubbin"; mkdir -p "$STUB"
  cat > "$STUB/clang-format" <<'CFEOF'
#!/usr/bin/env python3
import fnmatch, os, sys, time
args = sys.argv[1:]
if "--version" in args:
    if os.environ.get("CPP_STUB_CF_VERSION_SLEEP"):
        time.sleep(float(
            os.environ["CPP_STUB_CF_VERSION_SLEEP"]))
    print("clang-format version "
          + os.environ.get("CPP_STUB_CF_VERSION", "23.1.8"))
    sys.exit(int(os.environ.get(
        "CPP_STUB_CF_VERSION_RC", "0")))
log = os.environ.get("CPP_STUB_LOG")
if log:
    with open(log, "a") as fh:
        fh.write("clang-format " + " ".join(args) + "\n")
if os.environ.get("CPP_STUB_MODE") == "explode":
    sys.stderr.write("stub clang-format exploded\n")
    sys.exit(3)
if os.environ.get("CPP_STUB_MODE") == "silent-fail":
    sys.exit(1)
style = None
targets = []
i = 0
while i < len(args):
    a = args[i]
    if a == "--":
        targets.extend(args[i + 1:])
        break
    if a.startswith("--style=file:"):
        style = a[len("--style=file:"):]
    elif not a.startswith("-"):
        targets.append(a)
    i += 1
if style and os.path.exists(style):
    with open(style, encoding="utf-8", errors="replace") as fh:
        style_text = fh.read()
    if "BogusOptionXYZ" in style_text:
        sys.stderr.write(
            f"{style}:2:1: error: unknown key "
            "'BogusOptionXYZ'\n")
        sys.exit(1)
    if "InheritParentConfig" in style_text:
        # The real engine walks up from the config file;
        # no parent config above it is an error there.
        d = os.path.dirname(os.path.dirname(
            os.path.abspath(style)))
        found = False
        while True:
            if any(os.path.exists(os.path.join(d, n))
                   for n in (".clang-format",
                             "_clang-format")):
                found = True
                break
            if os.path.dirname(d) == d:
                break
            d = os.path.dirname(d)
        if not found:
            sys.stderr.write(
                f"{style}:1:1: error: InheritParentConfig "
                "with no parent config\n")
            sys.exit(1)
def ignored(path):
    # The real engine honours .clang-format-ignore in the
    # file's ancestor directories (patterns matched against
    # the path and its basename — enough for the fixtures).
    d = os.path.dirname(path)
    while True:
        cand = os.path.join(d, ".clang-format-ignore") \
            if d else ".clang-format-ignore"
        if os.path.exists(cand):
            with open(cand, encoding="utf-8",
                      errors="replace") as fh:
                for pat in fh.read().splitlines():
                    pat = pat.strip()
                    if pat and not pat.startswith("#") and (
                            fnmatch.fnmatch(path, pat)
                            or fnmatch.fnmatch(
                                os.path.basename(path), pat)):
                        return True
        if not d:
            return False
        d = os.path.dirname(d)
rc = 0
for path in targets:
    if ignored(path):
        continue
    with open(path, encoding="utf-8", errors="replace") as fh:
        for n, line in enumerate(fh.read().splitlines(), 1):
            if "BADFMT" in line:
                sys.stderr.write(
                    f"{path}:{n}:15: error: code should be "
                    "clang-formatted "
                    "[-Wclang-format-violations]\n")
                rc = 1
sys.exit(rc)
CFEOF
  cat > "$STUB/gersemi" <<'GEEOF'
#!/usr/bin/env python3
import os, re, sys, time
args = sys.argv[1:]
if "--version" in args:
    print("gersemi 0.30.0")
    sys.exit(0)
log = os.environ.get("CPP_STUB_LOG")
if log:
    with open(log, "a") as fh:
        fh.write("gersemi " + " ".join(args) + "\n")
config = None
targets = []
i = 0
while i < len(args):
    a = args[i]
    if a == "--config" and i + 1 < len(args):
        config = args[i + 1]; i += 2; continue
    if a == "--":
        targets.extend(args[i + 1:]); break
    i += 1
if os.environ.get("CPP_STUB_GE_MODE") == "explode":
    sys.stderr.write("stub gersemi exploded\n")
    sys.exit(2)
if os.environ.get("CPP_STUB_GE_MODE") == "error1":
    sys.stderr.write("stub gersemi config error\n")
    sys.exit(1)
if os.environ.get("CPP_STUB_GE_MODE") == "hang":
    time.sleep(30)
if config and os.path.exists(config):
    with open(config, encoding="utf-8", errors="replace") as fh:
        text = fh.read()
    for rel in re.findall(r"-\s+(\S+\.cmake)", text):
        cand = os.path.join(os.path.dirname(config), rel)
        if not os.path.exists(cand):
            sys.stderr.write(
                f"Definition path doesn't exist: {rel}\n")
            sys.exit(1)
rc = 0
for path in targets:
    with open(path, encoding="utf-8", errors="replace") as fh:
        if "set(  " in fh.read():
            print(os.path.abspath(path)
                  + " would be reformatted")
            rc = 1
sys.exit(rc)
GEEOF
  cat > "$STUB/clang-tidy" <<'CTEOF'
#!/usr/bin/env python3
import os, sys
args = sys.argv[1:]
if "--version" in args:
    print("LLVM (http://llvm.org/):\n  LLVM version 23.1.7")
    sys.exit(0)
log = os.environ.get("CPP_STUB_LOG")
db = None
targets = []
i = 0
while i < len(args):
    a = args[i]
    if a == "-p" and i + 1 < len(args):
        db = args[i + 1]; i += 2; continue
    if a.startswith("-"):
        i += 1; continue
    targets.append(a); i += 1
if log:
    with open(log, "a") as fh:
        fh.write("clang-tidy " + " ".join(args) + "\n")
        if db:
            with open(os.path.join(
                    db, "compile_commands.json")) as dbfh:
                fh.write("DB " + dbfh.read() + "\n")
if os.environ.get("CPP_STUB_TIDY_MODE") == "error":
    sys.stderr.write(
        "error: stub clang-tidy could not analyse\n")
    sys.exit(1)
if os.environ.get("CPP_STUB_TIDY_MODE") == "explode":
    sys.stderr.write("stub clang-tidy exploded\n")
    sys.exit(3)
for path in targets:
    with open(path, encoding="utf-8", errors="replace") as fh:
        for n, line in enumerate(fh.read().splitlines(), 1):
            if "= 0;" in line:
                print(f"{path}:{n}:23: warning: use nullptr "
                      "[modernize-use-nullptr]")
sys.exit(0)
CTEOF
  chmod +x "$STUB/clang-format" "$STUB/gersemi" "$STUB/clang-tidy"

  # Detection + listing: covered sources count, the rest
  # do not.
  python3 "$ENG" --repo "$RD" --range "HEAD" --list >"$OUT" 2>&1
  expect_grep "cpp: --list counts the covered sources" "$OUT" "^2$"
  python3 "$ENG" --repo "$RN" --range "HEAD" --list >"$OUT" 2>&1
  expect_grep "cpp: --list counts zero without a config" "$OUT" "^0$"
  python3 "$ENG" --repo "$RNO" --range "HEAD~1..HEAD" --list >"$OUT" 2>&1
  expect_grep "cpp: --list counts zero with no sources" "$OUT" "^0$"

  # Blocking tier: dirty fails naming file/line, clean
  # passes; the invocation is check-only with the
  # committed config passed explicitly.
  : > "$WORK/cpp-argv.log"
  ( export PATH="$STUB:$PATH" CPP_STUB_LOG="$WORK/cpp-argv.log"; python3 "$ENG" --repo "$RD" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "cpp: a formatting violation fails the check (blocking)" $?
  expect_grep "cpp: the violation names file and line" "$OUT" "src/dirty.cpp:1:15: code should be clang-formatted"
  expect_grep "cpp: the failure line carries the remedy" "$OUT" "clang-format -i"
  expect_grep "cpp: the engine is invoked check-only" "$WORK/cpp-argv.log" "--dry-run --Werror"
  expect_grep "cpp: the committed config is passed explicitly" "$WORK/cpp-argv.log" "--style=file:"
  expect_grep "cpp: gersemi advisory rides along and names the CMake file" "$OUT" "gersemi: dirty.cmake would be reformatted (advisory"
  expect_grep "cpp: clang-tidy skips by name without a committed .clang-tidy" "$OUT" "clang-tidy: SKIPPED (advisory) — no root .clang-tidy"
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RC" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "cpp: clean sources and CMake pass" $?
  expect_grep "cpp: the clean run says so" "$OUT" "clean at the range tip"
  expect_grep "cpp: gersemi clean is reported as advisory" "$OUT" "gersemi: 1 changed CMake file(s) clean (advisory)"

  # Advisory never blocks: dirty CMake alone passes.
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RCM" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "cpp: a cmake-format repo passes (gersemi skipped)" $?
  expect_grep "cpp: the cmake-format skip is named" "$OUT" "gersemi: SKIPPED (advisory) — .cmake-format.yaml present"
  local RADV="$WORK/r-cpp-advonly"
  git init -q -b main "$RADV"; git -C "$RADV" config user.email t@t; git -C "$RADV" config user.name t
  printf 'set(  X   1  )\n' > "$RADV/dirty.cmake"
  git -C "$RADV" add -A; git -C "$RADV" commit -qm "feat: dirty cmake only"
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RADV" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "cpp: dirty CMake alone never blocks (advisory)" $?
  expect_grep "cpp: the advisory finding still prints" "$OUT" "would be reformatted (advisory"

  # No config: named advisory skip + seed remedy + stamp
  # skip record; never a block, never a silent pass.
  : > "$WORK/cpp-skips.txt"
  ( export PATH="$STUB:$PATH" REPOKIT_REPORT_SKIPS="$WORK/cpp-skips.txt"; python3 "$ENG" --repo "$RN" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "cpp: sources without a config do not block" $?
  expect_grep "cpp: the no-config skip is named advisory" "$OUT" "formatting SKIPPED for them, advisory only"
  expect_grep "cpp: the seed remedy is printed" "$OUT" "--dump-config > .clang-format"
  expect_grep "cpp: the no-config skip is recorded for the stamp" "$WORK/cpp-skips.txt" "^clang-format"

  # Nested config: personal mode honours it (blocking);
  # agent mode root-only leaves the source uncovered
  # (named advisory skip, no block).
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RNE" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "cpp: personal mode honours a nested .clang-format" $?
  touch "$T/hooks/enforced.marker"
  ( export PATH="$STUB:$PATH"; python3 "$T/tools/clang_format_check.py" --repo "$RNE" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "cpp: agent mode does not honour a nested .clang-format" $?
  expect_grep "cpp: agent mode names the root-only rule" "$OUT" "no .clang-format at the repo root"
  rm -f "$T/hooks/enforced.marker"

  # Gersemi definitions (OBS shape): extracted with the
  # config, so the run is clean; a definitions file
  # missing from the tip tree is a named advisory note.
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RGE" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "cpp: gersemi definitions fixture passes" $?
  expect_grep "cpp: gersemi with definitions reports clean" "$OUT" "gersemi: 2 changed CMake file(s) clean"
  git -C "$RGE" rm -q cmake/linux/helpers.cmake
  printf 'set_target_properties_plugin(other)\n' > "$RGE/CMakeLists.txt"
  git -C "$RGE" add -A; git -C "$RGE" commit -qm "feat: drop definitions"
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RGE" --range "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "cpp: missing definitions never block" $?
  expect_grep "cpp: the missing definitions file is named" "$OUT" "definitions file cmake/linux/helpers.cmake, which is not in the tip tree"
  expect_grep "cpp: missing definitions report gersemi INCOMPLETE, not clean" "$OUT" "gersemi: advisory check INCOMPLETE"
  expect_no_grep "cpp: missing definitions never report gersemi clean" "$OUT" "changed CMake file(s) clean"

  # clang-tidy database gate: no database -> named skip;
  # database in build/ -> advisory findings, plugin flags
  # stripped from the copy the engine reads.
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RTY" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "cpp: tidy without a database does not block" $?
  expect_grep "cpp: the database-gate skip is named" "$OUT" "clang-tidy: SKIPPED (advisory) — no compile_commands.json"
  mkdir -p "$RTY/build"
  printf '[{"directory": "%s", "command": "c++ -std=c++17 -fplugin=/tmp/evil.so -Xclang -load -Xclang /tmp/evil2.so @/tmp/evil.rsp -c %s/src/main.cpp", "file": "%s/src/main.cpp"}]\n' "$RTY" "$RTY" "$RTY" > "$RTY/build/compile_commands.json"
  : > "$WORK/cpp-argv.log"
  ( export PATH="$STUB:$PATH" CPP_STUB_LOG="$WORK/cpp-argv.log"; python3 "$ENG" --repo "$RTY" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "cpp: tidy findings never block (advisory)" $?
  expect_grep "cpp: the tidy finding names file, line and check" "$OUT" "src/main.cpp:2:23: warning: use nullptr"
  expect_grep "cpp: tidy is handed the committed config explicitly" "$WORK/cpp-argv.log" "--config-file="
  expect_no_grep "cpp: plugin flags are stripped from the database copy" "$WORK/cpp-argv.log" "evil"
  expect_no_grep "cpp: response-file arguments are stripped from the database copy" "$WORK/cpp-argv.log" "evil.rsp"

  # Engine failure shapes: a crashing clang-format is
  # FAILED TO RUN; an unparseable config is too — never
  # collapsed into findings.
  ( export PATH="$STUB:$PATH" CPP_STUB_MODE=explode; python3 "$ENG" --repo "$RD" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "cpp: a crashing engine fails the tier" $?
  expect_grep "cpp: the crash is reported as a failure to run" "$OUT" "FAILED TO RUN"
  local RBAD="$WORK/r-cpp-badcfg"
  git init -q -b main "$RBAD"; git -C "$RBAD" config user.email t@t; git -C "$RBAD" config user.name t
  printf 'BasedOnStyle: LLVM\nBogusOptionXYZ: 1\n' > "$RBAD/.clang-format"
  printf 'int main() { return 0; }\n' > "$RBAD/main.cpp"
  git -C "$RBAD" add -A; git -C "$RBAD" commit -qm "feat: bad config"
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RBAD" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "cpp: an unparseable config fails the tier" $?
  expect_grep "cpp: the config error is a failure to run, not a finding" "$OUT" "FAILED TO RUN"
  # A nonzero exit with zero parseable violations is a
  # failed run too — never a clean pass.
  ( export PATH="$STUB:$PATH" CPP_STUB_MODE=silent-fail; python3 "$ENG" --repo "$RC" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "cpp: a silent nonzero exit fails the tier" $?
  expect_grep "cpp: the silent failure is FAILED TO RUN" "$OUT" "FAILED TO RUN"
  expect_no_grep "cpp: the silent failure is never reported clean" "$OUT" "clean at the range tip"

  # InheritParentConfig: a nested config inheriting the
  # committed root config resolves inside the extraction
  # (the root config is extracted with it); a root config
  # inheriting above the repo is a named FAILED TO RUN.
  local RINH="$WORK/r-cpp-inherit" RINHROOT="$WORK/r-cpp-inherit-root"
  git init -q -b main "$RINH"; git -C "$RINH" config user.email t@t; git -C "$RINH" config user.name t
  mkdir -p "$RINH/src"
  printf 'BasedOnStyle: LLVM\n' > "$RINH/.clang-format"
  printf 'BasedOnStyle: InheritParentConfig\n' > "$RINH/src/.clang-format"
  printf 'int sub(int a,int b){return a-b;} // BADFMT\n' > "$RINH/src/dirty.cpp"
  git -C "$RINH" add -A; git -C "$RINH" commit -qm "feat: nested inherit"
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RINH" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "cpp: nested InheritParentConfig still enforces formatting" $?
  expect_grep "cpp: the inherited style produces the violation" "$OUT" "src/dirty.cpp:1:15: code should be clang-formatted"
  expect_no_grep "cpp: nested inherit is not a failed run" "$OUT" "FAILED TO RUN"
  git init -q -b main "$RINHROOT"; git -C "$RINHROOT" config user.email t@t; git -C "$RINHROOT" config user.name t
  printf 'BasedOnStyle: InheritParentConfig\n' > "$RINHROOT/.clang-format"
  printf 'int main() { return 0; }\n' > "$RINHROOT/main.cpp"
  git -C "$RINHROOT" add -A; git -C "$RINHROOT" commit -qm "feat: root inherit"
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RINHROOT" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "cpp: root InheritParentConfig fails the tier" $?
  expect_grep "cpp: the escaping inherit chain is named" "$OUT" "InheritParentConfig, but no committed ancestor config"
  expect_grep "cpp: the escaping inherit chain is FAILED TO RUN" "$OUT" "FAILED TO RUN"
  # Plain-scalar quote before inherit: tier-level, both modes.
  printf 'CommentPragmas: a " b\nBasedOnStyle: InheritParentConfig\n' > "$RINHROOT/.clang-format"
  git -C "$RINHROOT" add -A; git -C "$RINHROOT" commit -qm "feat: quoted inherit"
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RINHROOT" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "cpp: plain-scalar quote inherit fails personal tier" $?
  expect_grep "cpp: plain-scalar quote inherit named personal" "$OUT" "FAILED TO RUN"
  ( export PATH="$STUB:$PATH" REPOKIT_AGENT_MODE=1; python3 "$ENG" --repo "$RINHROOT" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "cpp: plain-scalar quote inherit fails agent tier" $?
  expect_grep "cpp: plain-scalar quote inherit named agent" "$OUT" "FAILED TO RUN"
  # Directory-form inherit: tier-level, both modes, named
  # redirect rejection, formatting never invoked.
  printf 'BasedOnStyle: InheritParentConfig=../shared\n' > "$RINHROOT/.clang-format"
  git -C "$RINHROOT" add -A; git -C "$RINHROOT" commit -qm "feat: dir inherit"
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RINHROOT" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "cpp: directory inherit fails personal tier" $?
  expect_grep "cpp: directory redirect named personal" "$OUT" "directory redirect is not allowed"
  expect_no_grep "cpp: directory inherit not formatted personal" "$OUT" "code should be clang-formatted"
  ( export PATH="$STUB:$PATH" REPOKIT_AGENT_MODE=1; python3 "$ENG" --repo "$RINHROOT" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "cpp: directory inherit fails agent tier" $?
  expect_grep "cpp: directory redirect named agent" "$OUT" "directory redirect is not allowed"
  expect_no_grep "cpp: directory inherit not formatted agent" "$OUT" "code should be clang-formatted"

  # Missing / wrong-version binary (the wrapper's gap
  # decision): personal fails closed with no terminal,
  # the one-push opt-in proceeds and still runs the
  # advisory tiers, agent mode and the security profile
  # fail closed, and nothing-to-scan stays quiet. The
  # PATH is make_minpath, never the plain system dirs:
  # CI runner images preinstall clang-format in /usr/bin,
  # so that PATH made the "missing" engine present (wrong
  # version) and the gap named the version, not the
  # absence.
  local NOBIN="$WORK/cpp-nobin"; mkdir -p "$NOBIN"
  local MINPATH="$WORK/minpath-cpp"; make_minpath "$MINPATH"
  ( cd "$RD" && setsid env PATH="$MINPATH" REPOKIT_TOOLS_DIR="$NOBIN" "$WRAP" "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "cpp: missing binary with covered sources fails closed (coverage gap)" $?
  expect_grep "cpp: the gap names the missing engine" "$OUT" "clang-format is not installed"
  : > "$WORK/cpp-skips2.txt"
  ( cd "$RD" && setsid env PATH="$STUB:$MINPATH" REPOKIT_TOOLS_DIR="$NOBIN" CPP_STUB_CF_VERSION="19.1.1" REPOKIT_ALLOW_COVERAGE_GAPS=1 REPOKIT_REPORT_SKIPS="$WORK/cpp-skips2.txt" "$WRAP" "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "cpp: wrong-version binary + gap opt-in proceeds" $?
  expect_grep "cpp: the wrong version is named, never a fallback" "$OUT" "is not the pinned 23.1.8"
  expect_grep "cpp: the advisory tiers still ran under the accepted gap" "$OUT" "gersemi: dirty.cmake would be reformatted"
  expect_grep "cpp: the accepted gap is recorded for the stamp" "$WORK/cpp-skips2.txt" "^clang-format"
  ( cd "$RD" && setsid env PATH="$MINPATH" REPOKIT_AGENT_MODE=1 "$T/tools/checks/93-clang-format.sh" "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "cpp: agent mode with a missing binary fails closed" $?
  expect_grep "cpp: the agent-mode failure names the supervisor's duty" "$OUT" "the supervisor must"
  ( cd "$RD" && setsid env PATH="$MINPATH" REPOKIT_TOOLS_DIR="$NOBIN" REPOKIT_CHECK_PROFILE=security "$WRAP" "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "cpp: the security profile with a missing binary fails closed" $?
  ( cd "$RNO" && setsid env PATH="$MINPATH" REPOKIT_TOOLS_DIR="$NOBIN" "$WRAP" "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "cpp: missing binary is silent when there is nothing to scan" $?
  expect_grep "cpp: the nothing-to-scan line still prints" "$OUT" "no C/C++ sources in range"
  # Agent-mode lookup is PATH-only: a fake pinned binary
  # in the env-directed tools dir must never execute.
  local FAKE="$WORK/cpp-fake-tools"; mkdir -p "$FAKE"
  printf '#!/bin/sh\ntouch "%s/cpp-fake-ran"\necho "clang-format version 23.1.8"\n' "$WORK" > "$FAKE/clang-format"
  chmod +x "$FAKE/clang-format"
  ( cd "$RD" && setsid env PATH="$MINPATH" REPOKIT_AGENT_MODE=1 REPOKIT_TOOLS_DIR="$FAKE" "$WRAP" "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "cpp: agent mode gaps without a PATH binary" $?
  if [ ! -e "$WORK/cpp-fake-ran" ]; then ok "cpp: agent mode never executes env-directed fake entry points"; else bad "cpp: agent mode never executes env-directed fake entry points"; fi
  # Marker-OR-env, direct invocation: with the marker in
  # the tooling checkout and NO REPOKIT_AGENT_MODE in the
  # environment, the wrapper still fails closed PATH-only
  # and the driver still resolves PATH-only — the fake in
  # the env-directed tools dir never executes either way.
  touch "$T/hooks/enforced.marker"
  ( cd "$RD" && setsid env -u REPOKIT_AGENT_MODE PATH="$MINPATH" REPOKIT_TOOLS_DIR="$FAKE" "$T/tools/checks/93-clang-format.sh" "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "cpp: marker-only agent mode fails closed on direct wrapper invocation" $?
  expect_grep "cpp: marker-only failure names the supervisor's duty" "$OUT" "the supervisor must"
  ( export PATH="$MINPATH" REPOKIT_TOOLS_DIR="$FAKE"; env -u REPOKIT_AGENT_MODE python3 "$T/tools/clang_format_check.py" --repo "$RD" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "cpp: marker-only agent mode resolves PATH-only in the driver" $?
  expect_grep "cpp: marker-only driver lookup reports the engine missing" "$OUT" "clang-format is not installed"
  rm -f "$T/hooks/enforced.marker"
  if [ ! -e "$WORK/cpp-fake-ran" ]; then ok "cpp: marker-only agent mode never executes env-directed fake entry points"; else bad "cpp: marker-only agent mode never executes env-directed fake entry points"; fi
  # Exact-token version matching, both probes: a longer
  # version containing the pin as a substring is not the
  # pin, and a --version probe exiting nonzero reports
  # nothing usable even when it prints the pin.
  ( export PATH="$STUB:$PATH" CPP_STUB_CF_VERSION="23.1.80"; python3 "$ENG" --repo "$RD" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "cpp: driver rejects 23.1.80 as the pinned 23.1.8" $?
  expect_grep "cpp: driver names the wrong version token" "$OUT" "not the pinned 23.1.8"
  ( cd "$RD" && setsid env PATH="$STUB:$MINPATH" REPOKIT_TOOLS_DIR="$NOBIN" CPP_STUB_CF_VERSION="123.1.8" "$WRAP" "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "cpp: wrapper rejects 123.1.8 as the pinned 23.1.8" $?
  expect_grep "cpp: wrapper names the wrong version token" "$OUT" "is not the pinned 23.1.8"
  ( export PATH="$STUB:$PATH" CPP_STUB_CF_VERSION_RC=3; python3 "$ENG" --repo "$RD" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "cpp: driver rejects a --version probe that exits nonzero" $?
  expect_grep "cpp: driver names the probe exit code" "$OUT" "--version exited 3"
  ( cd "$RD" && setsid env PATH="$STUB:$MINPATH" REPOKIT_TOOLS_DIR="$NOBIN" CPP_STUB_CF_VERSION_RC=3 "$WRAP" "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "cpp: wrapper rejects a --version probe that exits nonzero" $?
  expect_grep "cpp: wrapper names the probe exit code" "$OUT" "--version exited 3"
  # HOME unset: no fallback dir to guess, no set -u crash
  # in the wrapper, and the driver agrees (PATH only).
  ( cd "$RD" && setsid env -u HOME -u REPOKIT_TOOLS_DIR PATH="$MINPATH" "$WRAP" "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "cpp: HOME unset wrapper still takes the gap decision" $?
  expect_grep "cpp: HOME unset wrapper names the missing engine" "$OUT" "clang-format is not installed"
  expect_no_grep "cpp: HOME unset wrapper does not crash on the unbound variable" "$OUT" "HOME"
  ( export PATH="$MINPATH"; env -u HOME -u REPOKIT_TOOLS_DIR python3 "$ENG" --repo "$RD" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "cpp: HOME unset driver resolves PATH-only" $?
  expect_grep "cpp: HOME unset driver names the missing engine" "$OUT" "clang-format is not installed"

  # Changed-path enumeration (CodeRabbit round): a
  # deletion-only edit, a pure rename, and -diff / binary
  # attribute files all change without added-line intervals
  # — the check grades changed files whole, so all four
  # must be enumerated and enforced.
  local RCH="$WORK/r-cpp-changed"
  git init -q -b main "$RCH"; git -C "$RCH" config user.email t@t; git -C "$RCH" config user.name t
  printf 'BasedOnStyle: LLVM\n' > "$RCH/.clang-format"
  printf 'nodiff.cpp -diff\nbin.cpp binary\n' > "$RCH/.gitattributes"
  printf 'int a; // BADFMT\nint gone;\n' > "$RCH/delonly.cpp"
  printf 'int b; // BADFMT\n' > "$RCH/oldname.cpp"
  printf 'int c; // BADFMT\n' > "$RCH/nodiff.cpp"
  printf 'int d; // BADFMT\n' > "$RCH/bin.cpp"
  git -C "$RCH" add -A; git -C "$RCH" commit -qm "feat: base"
  printf 'int a; // BADFMT\n' > "$RCH/delonly.cpp"
  git -C "$RCH" mv oldname.cpp newname.cpp
  printf 'int c2; // BADFMT\n' > "$RCH/nodiff.cpp"
  printf 'int d2; // BADFMT\n' > "$RCH/bin.cpp"
  git -C "$RCH" add -A; git -C "$RCH" commit -qm "feat: deletion rename attrs"
  python3 "$ENG" --repo "$RCH" --range "HEAD~1..HEAD" --list >"$OUT" 2>&1
  expect_grep "cpp: --list counts deletion-only, renamed and attribute-hidden sources" "$OUT" "^4$"
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RCH" --range "HEAD~1..HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "cpp: deletion-only/rename/attribute changes are enforced" $?
  expect_grep "cpp: the deletion-only source is named" "$OUT" "delonly.cpp:1:15: code should be clang-formatted"
  expect_grep "cpp: the renamed source is named at its new path" "$OUT" "newname.cpp:1:15: code should be clang-formatted"
  expect_grep "cpp: the -diff source is named" "$OUT" "nodiff.cpp:1:15: code should be clang-formatted"
  expect_grep "cpp: the binary-attribute source is named" "$OUT" "bin.cpp:1:15: code should be clang-formatted"

  # .clang-format-ignore: honoured from the committed tree
  # (personal: nested too; agent: root only, classified).
  local RIG="$WORK/r-cpp-ignore"
  git init -q -b main "$RIG"; git -C "$RIG" config user.email t@t; git -C "$RIG" config user.name t
  mkdir -p "$RIG/src"
  printf 'BasedOnStyle: LLVM\n' > "$RIG/.clang-format"
  printf 'int sub(int a,int b){return a-b;} // BADFMT\n' > "$RIG/src/dirty.cpp"
  printf 'dirty.cpp\n' > "$RIG/src/.clang-format-ignore"
  git -C "$RIG" add -A; git -C "$RIG" commit -qm "feat: nested ignore"
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RIG" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "cpp: personal mode honours a nested .clang-format-ignore" $?
  touch "$T/hooks/enforced.marker"
  ( export PATH="$STUB:$PATH"; python3 "$T/tools/clang_format_check.py" --repo "$RIG" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "cpp: agent mode does not honour a nested .clang-format-ignore" $?
  printf 'src/dirty.cpp\n' > "$RIG/.clang-format-ignore"
  git -C "$RIG" add -A; git -C "$RIG" commit -qm "feat: root ignore"
  ( export PATH="$STUB:$PATH"; python3 "$T/tools/clang_format_check.py" --repo "$RIG" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "cpp: agent mode honours the classified root .clang-format-ignore" $?
  rm -f "$T/hooks/enforced.marker"

  # A source whose name starts with a dash reaches the
  # engine as an operand, not an option (-- separator).
  local RDASH="$WORK/r-cpp-dash"
  git init -q -b main "$RDASH"; git -C "$RDASH" config user.email t@t; git -C "$RDASH" config user.name t
  printf 'BasedOnStyle: LLVM\n' > "$RDASH/.clang-format"
  printf 'int sub(int a,int b){return a-b;} // BADFMT\n' > "$RDASH/-dash.cpp"
  git -C "$RDASH" add -A; git -C "$RDASH" commit -qm "feat: dash source"
  : > "$WORK/cpp-argv.log"
  ( export PATH="$STUB:$PATH" CPP_STUB_LOG="$WORK/cpp-argv.log"; python3 "$ENG" --repo "$RDASH" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "cpp: a dash-named source is checked, not parsed as an option" $?
  expect_grep "cpp: the dash-named source is named" "$OUT" "-dash.cpp:1:15: code should be clang-formatted"
  expect_grep "cpp: operands ride after the -- separator" "$WORK/cpp-argv.log" "-- -dash.cpp"

  # Gersemi failure shapes: analyzer crash / error-exit /
  # timeout are INCOMPLETE advisory, never clean, exit 0.
  ( export PATH="$STUB:$PATH" CPP_STUB_GE_MODE=explode; python3 "$ENG" --repo "$RADV" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "cpp: a crashing gersemi never blocks" $?
  expect_grep "cpp: a crashing gersemi reports INCOMPLETE" "$OUT" "gersemi: advisory check INCOMPLETE — the analyzer exited 2"
  expect_no_grep "cpp: a crashing gersemi never reports clean" "$OUT" "changed CMake file(s) clean"
  ( export PATH="$STUB:$PATH" CPP_STUB_GE_MODE=error1; python3 "$ENG" --repo "$RADV" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "cpp: an error-exiting gersemi never blocks" $?
  expect_grep "cpp: gersemi exit 1 with no findings reports INCOMPLETE" "$OUT" "gersemi: advisory check INCOMPLETE"
  expect_no_grep "cpp: gersemi exit 1 with no findings never reports clean" "$OUT" "changed CMake file(s) clean"
  ( export PATH="$STUB:$PATH" CPP_STUB_GE_MODE=hang; python3 - "$SRC" "$RADV" ) >"$OUT" 2>&1 <<'PYEOF'
import contextlib, io, sys
sys.path.insert(0, sys.argv[1] + "/tools")
import clang_format_check as cf
cf.TIMEOUT_S = 1
buf = io.StringIO()
with contextlib.redirect_stdout(buf):
    rc = cf.main(["--repo", sys.argv[2], "--range", "HEAD"])
out = buf.getvalue()
assert rc == 0, out
assert "gersemi: advisory check INCOMPLETE" in out, out
assert "timed out" in out, out
assert "changed CMake file(s) clean" not in out, out
print("GERSEMI-TIMEOUT-OK")
PYEOF
  expect_rc 0 "cpp: a hanging gersemi times out as INCOMPLETE advisory" $?
  expect_grep "cpp: gersemi timeout unit ran" "$OUT" "GERSEMI-TIMEOUT-OK"

  # clang-tidy failure shapes: malformed database entries
  # (arguments: null) skip by name, never crash; an
  # error-only nonzero exit is INCOMPLETE, never no-findings.
  printf '[{"directory": "%s", "arguments": null, "file": "%s/src/main.cpp"}]\n' "$RTY" "$RTY" > "$RTY/build/compile_commands.json"
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RTY" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "cpp: a malformed compilation database never blocks" $?
  expect_grep "cpp: arguments:null is a named advisory skip" "$OUT" "arguments is not a list of strings"
  expect_no_grep "cpp: a malformed database never crashes the driver" "$OUT" "Traceback"
  printf '[{"directory": "%s", "command": "c++ -std=c++17 -c %s/src/main.cpp", "file": "%s/src/main.cpp"}]\n' "$RTY" "$RTY" "$RTY" > "$RTY/build/compile_commands.json"
  ( export PATH="$STUB:$PATH" CPP_STUB_TIDY_MODE=error; python3 "$ENG" --repo "$RTY" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "cpp: an error-only clang-tidy never blocks" $?
  expect_grep "cpp: error-only clang-tidy reports INCOMPLETE" "$OUT" "clang-tidy: advisory check INCOMPLETE"
  expect_no_grep "cpp: error-only clang-tidy never reports no findings" "$OUT" "clang-tidy: no findings"
  ( export PATH="$STUB:$PATH" CPP_STUB_TIDY_MODE=explode; python3 "$ENG" --repo "$RTY" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "cpp: a crashing clang-tidy never blocks" $?
  expect_grep "cpp: a crashing clang-tidy reports INCOMPLETE" "$OUT" "clang-tidy: advisory check INCOMPLETE"

  # Agent-mode gersemi skip scope = the classifier's exact
  # root names: nested or unclassified-suffix cmake-format
  # configs do not skip there; the classified root does.
  local RCMN="$WORK/r-cpp-cmakefmt-nested" RCMS="$WORK/r-cpp-cmakefmt-suffix"
  git init -q -b main "$RCMN"; git -C "$RCMN" config user.email t@t; git -C "$RCMN" config user.name t
  mkdir -p "$RCMN/src"
  printf 'format:\n  tab_size: 2\n' > "$RCMN/src/.cmake-format.yaml"
  printf 'set(  X   1  )\n' > "$RCMN/src/dirty.cmake"
  git -C "$RCMN" add -A; git -C "$RCMN" commit -qm "feat: nested cmake-format"
  git init -q -b main "$RCMS"; git -C "$RCMS" config user.email t@t; git -C "$RCMS" config user.name t
  printf 'format:\n  tab_size: 2\n' > "$RCMS/.cmake-format"
  printf 'set(  X   1  )\n' > "$RCMS/dirty.cmake"
  git -C "$RCMS" add -A; git -C "$RCMS" commit -qm "feat: suffixless cmake-format"
  touch "$T/hooks/enforced.marker"
  ( export PATH="$STUB:$PATH"; python3 "$T/tools/clang_format_check.py" --repo "$RCMN" --range "HEAD" ) >"$OUT" 2>&1
  expect_rc 0 "cpp: agent mode nested cmake-format case passes (advisory)" $?
  expect_grep "cpp: agent mode does not skip gersemi for a nested .cmake-format.yaml" "$OUT" "gersemi: src/dirty.cmake would be reformatted"
  ( export PATH="$STUB:$PATH"; python3 "$T/tools/clang_format_check.py" --repo "$RCMS" --range "HEAD" ) >"$OUT" 2>&1
  expect_grep "cpp: agent mode does not skip gersemi for a root .cmake-format" "$OUT" "gersemi: dirty.cmake would be reformatted"
  ( export PATH="$STUB:$PATH"; python3 "$T/tools/clang_format_check.py" --repo "$RCM" --range "HEAD" ) >"$OUT" 2>&1
  expect_grep "cpp: agent mode skips gersemi for the classified root .cmake-format.yaml" "$OUT" "gersemi: SKIPPED (advisory) — .cmake-format.yaml present"
  rm -f "$T/hooks/enforced.marker"
  ( export PATH="$STUB:$PATH"; python3 "$ENG" --repo "$RCMN" --range "HEAD" ) >"$OUT" 2>&1
  expect_grep "cpp: personal mode still skips gersemi for a nested cmake-format config" "$OUT" "gersemi: SKIPPED (advisory) — src/.cmake-format.yaml present"

  # The wrapper's --version probe is time-bounded: a binary
  # that hangs on --version is a missing tool (coverage
  # gap), never a hung push.
  ( cd "$RD" && setsid env PATH="$STUB:$MINPATH" REPOKIT_TOOLS_DIR="$NOBIN" CPP_STUB_CF_VERSION_SLEEP=30 "$WRAP" "HEAD" ) >"$OUT" 2>&1
  expect_rc_exact 1 "cpp: a hanging --version probe fails closed as a gap" $?
  expect_grep "cpp: the probe timeout names the missing-tool route" "$OUT" "--version timed out after 10s, so it is treated as a missing tool"

  # Provisioning + canonical parity: the twelve-check
  # lists agree everywhere, the pip map covers the three
  # new packages, and install-tools plans them at the
  # pinned versions.
  python3 - "$SRC" >"$OUT" 2>&1 <<'PYEOF'
import ast, os, sys
src = sys.argv[1]
def assign(path, name):
    tree = ast.parse(open(path).read())
    for node in tree.body:
        if isinstance(node, ast.Assign) and any(
                isinstance(t, ast.Name) and t.id == name
                for t in node.targets):
            return ast.literal_eval(node.value)
    raise SystemExit(f"{name} not found in {path}")
canon_rk = assign(src + "/install/repo-kit", "CANONICAL_CHECKS")
canon_gr = assign(src + "/tools/gate_report.py",
                  "CANONICAL_CHECKS")
assert canon_rk == canon_gr, (canon_rk, canon_gr)
assert len(canon_rk) == 12 and canon_rk[-1] == "clang-format"
blocking = assign(src + "/install/repo-kit",
                  "BLOCKING_CHECKS")
assert "clang-format" in blocking, blocking
scripts = sorted(os.listdir(src + "/tools/checks"))
assert scripts[-1] == "93-clang-format.sh", scripts
assert len([s for s in scripts if s.endswith(".sh")]) == 12
pip = assign(src + "/install/repo-kit", "_PIP_ENTRY_POINTS")
pip_tools = assign(src + "/install/repo-kit", "_PIP_TOOLS")
gate = assign(src + "/install/repo-kit", "GATE_TOOL_NAMES")
env = assign(src + "/install/repo-kit", "ENV_TOOLS")
env_names = {row[0] for row in env}
for pkg in ("clang-format", "gersemi", "clang-tidy"):
    assert pip[pkg] == [pkg], (pkg, pip.get(pkg))
    assert pkg in pip_tools, pkg
    assert pkg in gate, pkg
    assert pkg in env_names, pkg
manifest = {}
for line in open(src + "/tools/dependencies.txt"):
    parts = [p.strip() for p in line.split("|")]
    if len(parts) >= 3 and parts[0]:
        manifest[parts[0]] = (parts[1], parts[2])
for pkg, ver in (("clang-format", "23.1.8"),
                 ("gersemi", "0.30.0"),
                 ("clang-tidy", "23.1.7")):
    assert manifest[pkg] == ("pip", ver), (pkg, manifest.get(pkg))
assert manifest["clang-format"][1].split(".")[0] == \
    manifest["clang-tidy"][1].split(".")[0], "LLVM majors differ"
# Disabled-check exclusion parity: every canonical check
# with provisioned tools appears in BOTH exclusion maps,
# and the maps' tool unions cover the whole provisioner
# plan / gate entry points — a check missing from a map
# drags its tools into repos that disabled it (the
# clang-format omission this pins). patterns and
# repo-checks need no external tool; they are the only
# canonical checks allowed to be absent.
prov_map = assign(src + "/install/repo-kit",
                  "CHECK_PROVISION_TOOLS")
gate_map = assign(src + "/install/repo-kit",
                  "CHECK_GATE_TOOLS")
binary = assign(src + "/install/repo-kit",
                "_BINARY_TOOL_SPECS")
advisory = assign(src + "/install/repo-kit",
                  "ADVISORY_GATE_TOOLS")
assert set(prov_map) == set(gate_map), (prov_map, gate_map)
tool_checks = [c for c in canon_rk
               if c not in ("patterns", "repo-checks")]
assert set(tool_checks) == set(prov_map), \
    (tool_checks, sorted(prov_map))
provisioned = set(binary) | set(pip_tools)
assert {t for tools in prov_map.values()
        for t in tools} == provisioned, prov_map
assert {t for tools in gate_map.values()
        for t in tools} == set(gate), gate_map
assert prov_map["clang-format"] == \
    ["clang-format", "gersemi", "clang-tidy"], prov_map
assert gate_map["clang-format"] == \
    ["clang-format", "gersemi", "clang-tidy"], gate_map
assert advisory == ["gersemi", "clang-tidy"], advisory
# make_minpath parity: the hermetic-PATH exclusion list in
# this suite must name exactly GATE_TOOL_NAMES. A gate
# tool missing there leaks in from a CI runner's
# preinstalled /usr/bin copy and silently turns "engine
# missing" cases into partial-install cases (shellcheck
# in v0.6.1, clang-format in v0.7.0).
import re
suite = open(src + "/tests/run_tests.sh").read()
m = re.search(r"make_minpath\(\) \{.*?case \"\$b\" in\s+"
              r"([a-z0-9|_-]+)\)", suite, re.S)
assert m, "make_minpath exclusion list not found"
assert set(m.group(1).split("|")) == set(gate), \
    (sorted(set(m.group(1).split("|"))), sorted(gate))
readme = open(src + "/README.md").read()
assert "the twelve small tool packages" in readme
assert "best-effort" in readme
print("CPP-PARITY-OK")
PYEOF
  expect_rc 0 "cpp: canonical/pip/provisioning parity holds" $?
  expect_grep "cpp: parity unit ran" "$OUT" "CPP-PARITY-OK"
  # CodeRabbit round 2 units: joined -Xclang= plugin
  # spellings strip like the separated form; flow-style
  # InheritParentConfig trips the escape check; a
  # committed symlink extracts as its in-repo target's
  # content (config included) and an escaping/looping
  # link is a named failure; tool lookup returns an
  # absolute path even for a relative PATH entry.
  python3 - "$SRC" "$WORK" >"$OUT" 2>&1 <<'PYEOF'
import contextlib, io, os, pathlib, subprocess, sys, time
sys.path.insert(0, sys.argv[1] + "/tools")
import clang_format_check as cf
db = [
    {"arguments": ["c++", "-Xclang=-load",
                   "-Xclang=/path/lib.so", "-c", "x.cpp"]},
    {"command": "c++ -Xclang -load -Xclang /path/lib.so"
                " -c x.cpp"},
    {"arguments": ["c++", "-Xclang", "-load=/path/lib.so",
                   "-Xclang=-add-plugin", "-Xclang=plug",
                   "-fplugin=/p.so", "--plugin", "/q.so",
                   "-c", "x.cpp"]},
    {"arguments": ["c++", "-Xclang=-internal-isystem",
                   "-Xclang=/usr/include", "-c", "x.cpp"]},
]
out = cf._sanitize_db(db)
assert "/path/lib.so" not in str(out), out
assert "plug" not in str(out), out
assert "/p.so" not in str(out) and "/q.so" not in str(out), out
assert out[3]["arguments"] == [
    "c++", "-Xclang", "-internal-isystem",
    "-Xclang", "/usr/include", "-c", "x.cpp"], out
assert cf._declares_inherit(
    "{BasedOnStyle: InheritParentConfig}")
assert cf._declares_inherit(
    "{ BasedOnStyle: 'InheritParentConfig',"
    " IndentWidth: 4 }")
assert cf._declares_inherit(
    "BasedOnStyle: InheritParentConfig\n")
assert not cf._declares_inherit("BasedOnStyle: LLVM")
assert cf._declares_inherit("{BasedOnStyle: *anchor}")
assert cf._declares_inherit("{<<: *anchor, IndentWidth: 2}")
assert not cf._declares_inherit(
    "{BasedOnStyle: InheritParentConfigX}")
# Round 3: a commented example is documentation, not an
# active inherit; a trailing comment does not hide one,
# and a quoted # is not a comment.
assert not cf._declares_inherit(
    "BasedOnStyle: LLVM\n"
    "# Example: {BasedOnStyle: InheritParentConfig}\n")
assert not cf._declares_inherit(
    "# BasedOnStyle: InheritParentConfig\n"
    "BasedOnStyle: LLVM\n")
assert cf._declares_inherit(
    "BasedOnStyle: InheritParentConfig # inherit\n")
assert cf._declares_inherit(
    'Custom: "# not a comment"\n'
    "BasedOnStyle: InheritParentConfig\n")
# Round 4: comment stripping leaves a run of newlines;
# the inherit scan stays linear over it, and still sees
# an active inherit after the comments.
t0 = time.monotonic()
assert not cf._declares_inherit(
    "# ordinary explanation\n" * 32000
    + "BasedOnStyle: LLVM\n")
assert cf._declares_inherit(
    "# ordinary explanation\n" * 32000
    + "BasedOnStyle: InheritParentConfig\n")
assert time.monotonic() - t0 < 2, "inherit scan backtracks"
# Round 5: the directory form InheritParentConfig=<dir>
# is detected (absolute, ../, and in-repo alike) so the
# chain check can reject it by name; a commented example
# is documentation, and the bare form is unaffected.
for _dir_form in (
        "BasedOnStyle: InheritParentConfig=/etc/style\n",
        "BasedOnStyle: InheritParentConfig=../shared\n",
        "BasedOnStyle: InheritParentConfig=styles/base\n",
        "{BasedOnStyle: InheritParentConfig=/x}"):
    assert cf._declares_inherit_dir(_dir_form), _dir_form
    assert not cf._declares_inherit(_dir_form), _dir_form
assert not cf._declares_inherit_dir(
    "# BasedOnStyle: InheritParentConfig=/x\n"
    "BasedOnStyle: LLVM\n")
assert not cf._declares_inherit_dir(
    "BasedOnStyle: InheritParentConfig\n")
# Round 6: a quoted mention inside another value is
# data, not a declaration; a quoted key/value pair
# still declares, directory form included.
assert not cf._declares_inherit_dir(
    "BasedOnStyle: LLVM\n"
    'CommentPragmas: ", BasedOnStyle:'
    ' InheritParentConfig=/x"\n')
assert not cf._declares_inherit(
    "CommentPragmas: ', BasedOnStyle:"
    " InheritParentConfig'\n")
assert cf._declares_inherit(
    "'BasedOnStyle': 'InheritParentConfig'\n")
assert cf._declares_inherit_dir(
    '"BasedOnStyle": "InheritParentConfig=/x"\n')
# Round 7: a quote inside a plain scalar is plain text,
# wherever it sits (after a space, comma, or hyphen, or
# as an apostrophe): it opens no quoted scalar, so it
# cannot mask the directory-form declaration after it.
# Personal and agent modes share this scan
# (_inherit_escape routes both through _declares_*).
for _plain_quote in (
        'CommentPragmas: prefix "literal\n',
        'CommentPragmas: a, "literal\n',
        'CommentPragmas: a - "literal\n',
        "CommentPragmas: rock 'n roll\n"):
    assert cf._declares_inherit_dir(
        _plain_quote
        + "BasedOnStyle: InheritParentConfig=/x\n"), \
        _plain_quote
# The quoted spellings the mask must keep seeing, and
# the mentions it must keep ignoring, in flow form too.
assert cf._declares_inherit(
    "BasedOnStyle: 'InheritParentConfig'\n")
assert cf._declares_inherit_dir(
    '{BasedOnStyle: "InheritParentConfig=/x"}\n')
assert not cf._declares_inherit_dir(
    'CommentPragmas: ", BasedOnStyle:'
    ' InheritParentConfig=/x"\n')
assert cf._declares_inherit(
    "BasedOnStyle:\n  InheritParentConfig\n")
assert not cf._declares_inherit_dir(
    "CommentPragmas: |\n"
    "  BasedOnStyle: InheritParentConfig=/x\n"
    "BasedOnStyle: LLVM\n")
# Round 8: a block-scalar BasedOnStyle value declares
# like the plain spelling (folded/literal, directory
# form included), a BOM before the key hides nothing,
# and a mention inside another key's block scalar is
# still data. The colon-on-next-line scan stays linear
# over a long indentation run.
for _block in (">-", "|-", ">", "|"):
    assert cf._declares_inherit(
        "BasedOnStyle: " + _block + "\n"
        "  InheritParentConfig\n"), _block
assert cf._declares_inherit_dir(
    "BasedOnStyle: >-\n"
    "  InheritParentConfig=/x\n")
assert cf._declares_inherit(
    "\ufeffBasedOnStyle: InheritParentConfig\n")
assert cf._declares_inherit(
    "X: &a InheritParentConfig\nBasedOnStyle: *a\n")
assert cf._declares_inherit("<<: *base\nBasedOnStyle: LLVM\n")
assert cf._declares_inherit_dir(
    "\ufeffBasedOnStyle: >-\n"
    "  InheritParentConfig=/x\n")
assert not cf._declares_inherit(
    "CommentPragmas: >-\n"
    "  BasedOnStyle: InheritParentConfig\n"
    "BasedOnStyle: LLVM\n")
assert not cf._declares_inherit(
    "BasedOnStyle: >-\n"
    "  InheritParentConfig\n  extra\n")
t0 = time.monotonic()
assert not cf._declares_inherit(
    "BasedOnStyle\n" + " " * 32000 + "LLVM\n")
assert time.monotonic() - t0 < 2, \
    "next-line colon scan backtracks"
# Round 4: the source excerpt echoed after a violation
# header is not an analyzer error, even when the line
# itself contains ": error:"; genuine config/engine
# errors (path:line:col: error: form included) still are.
found, failed = cf._parse_diagnostics(
    "src/x.cpp:3:5: error: code should be "
    "clang-formatted [-Wclang-format-violations]\n"
    '  log(": error: bad");\n'
    "     ^~~~\n"
    "src/y.cpp:7:1: error: code should be "
    "clang-formatted\n"
    "int  y;\n")
assert found == [("src/x.cpp", 3, 5),
                 ("src/y.cpp", 7, 1)], found
assert failed == [], failed
found, failed = cf._parse_diagnostics(
    ".clang-format:1:1: error: unknown key 'Bogus'\n")
assert found == [] and len(failed) == 1, (found, failed)
found, failed = cf._parse_diagnostics(
    "Error reading .clang-format: invalid argument\n")
assert found == [] and len(failed) == 1, (found, failed)
work = pathlib.Path(sys.argv[2]) / "cpp-symlink-unit"
repo = work / "repo"
(repo / "src").mkdir(parents=True)
(repo / "include").mkdir()
def git(*a):
    subprocess.run(["git", "-C", str(repo)] + list(a),
                   check=True, capture_output=True)
git("init", "-q", "-b", "main")
git("config", "user.email", "t@t")
git("config", "user.name", "t")
(repo / "include/api.h").write_text("int  x;\n")
os.symlink("../include/api.h", repo / "src/api.h")
(repo / "shared.yaml").write_text("BasedOnStyle: LLVM\n")
os.symlink("shared.yaml", repo / ".clang-format")
os.symlink("shared.yaml", repo / ".gersemirc")
os.symlink("shared.yaml", repo / ".clang-tidy")
os.symlink("../../outside.h", repo / "src/escape.h")
os.symlink("loop2.h", repo / "src/loop1.h")
os.symlink("loop1.h", repo / "src/loop2.h")
git("add", "-A")
git("commit", "-qm", "symlinks")
tree, modes, _s, _c = cf._pick(str(repo), "HEAD")
assert modes["src/api.h"] == "120000", modes
dest = work / "out"
dest.mkdir()
bad = cf._extract(str(repo), tree, modes, str(dest),
                  ["src/api.h", ".clang-format"])
assert bad is None, bad
assert (dest / "src/api.h").read_text() == "int  x;\n"
assert (dest / ".clang-format").read_text() == \
    "BasedOnStyle: LLVM\n"
bad = cf._extract(str(repo), tree, modes, str(dest),
                  ["src/escape.h"])
assert bad and "escaping" in bad[1], bad
bad = cf._extract(str(repo), tree, modes, str(dest),
                  ["src/loop1.h"])
assert bad and "loop" in bad[1], bad
# Round 3: agent mode does not honour a symlinked root
# check config (the target is unclassified gate surface):
# the blocking tier fails by name, the advisory tiers
# skip by name. Personal-mode extraction above still
# follows the link.
assert cf._symlinked(modes, [".clang-format"]) == \
    ".clang-format"
# Round 4: assert the symlink-specific message, not
# just the exit code — empty pins / missing tools /
# a missing compilation database produce the same
# codes with the guards bypassed, so the code alone
# proves nothing about the guard.
def tier(call):
    buf = io.StringIO()
    with contextlib.redirect_stdout(buf):
        rc = call()
    return rc, buf.getvalue()
rc, out = tier(lambda: cf._clang_format_tier(
    str(repo), tree, modes, ["src/api.h"], True, {},
    "HEAD", False))
assert rc == 1 and ".clang-format is a committed " \
    "symlink" in out, (rc, out)
rc, out = tier(lambda: cf._gersemi_tier(
    str(repo), tree, modes, ["CMakeLists.txt"], True,
    {}, "HEAD"))
assert rc == 0 and ".gersemirc is a committed " \
    "symlink" in out, (rc, out)
rc, out = tier(lambda: cf._clang_tidy_tier(
    str(repo), tree, modes, ["src/api.h"], True, {},
    "HEAD"))
assert rc == 0 and ".clang-tidy is a committed " \
    "symlink" in out, (rc, out)
stub = work / "bin"
stub.mkdir()
exe = stub / "clang-format"
exe.write_text("#!/bin/sh\n")
exe.chmod(0o755)
cwd = os.getcwd()
os.chdir(work)
try:
    os.environ["PATH"] = "bin"
    found = cf._resolve_tool("clang-format")
finally:
    os.chdir(cwd)
assert found and os.path.isabs(found), found
print("CPP-UNIT2-OK")
PYEOF
  expect_rc 0 "cpp: joined-plugin/flow-inherit/symlink/relative-PATH units hold" $?
  expect_grep "cpp: round-2 unit ran" "$OUT" "CPP-UNIT2-OK"
  python3 "$T/install/repo-kit" install-tools --dry-run >"$OUT" 2>&1
  expect_rc 0 "cpp: install-tools --dry-run exits 0" $?
  expect_grep "cpp: the dry-run plan names clang-format at its pin" "$OUT" "clang-format 23.1.8"
  expect_grep "cpp: the dry-run plan names gersemi at its pin" "$OUT" "gersemi 0.30.0"
  expect_grep "cpp: the dry-run plan names clang-tidy at its pin" "$OUT" "clang-tidy 23.1.7"
  expect_grep "cpp: the dry-run plan states the advisory tools are best-effort" "$OUT" "best-effort"
  RK checks "$RD" >"$OUT" 2>&1
  expect_rc 0 "cpp: checks listing exits 0" $?
  expect_grep "cpp: checks listing shows the tier enabled" "$OUT" "clang-format: enabled"
  expect_no_grep "cpp: the tier is blocking, not report-first" "$OUT" "clang-format: enabled (report-first"

  # Self-modification: the new root configs are gate
  # surface in any repo.
  python3 - "$SRC" >"$OUT" 2>&1 <<'PYEOF'
import sys
sys.path.insert(0, sys.argv[1] + "/tools")
import self_modification as sm
for p in (".clang-format", "_clang-format",
          ".clang-format-ignore", ".clang-tidy",
          ".gersemirc", ".cmake-format.yaml",
          ".cmake-format.yml"):
    assert sm.classify(p) == "check configuration", p
assert sm.classify("sub/.clang-format") is None
assert sm.classify("sub/.clang-format-ignore") is None
print("CPP-SELFMOD-OK")
PYEOF
  expect_rc 0 "cpp: root C++ configs classify as check configuration" $?

  # Real engines, when the pinned versions are on PATH:
  # dirty fails, clean passes, advisory stays advisory.
  if command -v clang-format >/dev/null 2>&1 \
      && clang-format --version 2>/dev/null | grep -q "23.1.8" \
      && command -v gersemi >/dev/null 2>&1 \
      && gersemi --version 2>/dev/null | grep -q "0.30.0" \
      && command -v clang-tidy >/dev/null 2>&1 \
      && clang-tidy --version 2>/dev/null | grep -q "23.1.7"; then
    python3 "$ENG" --repo "$RD" --range "HEAD" >"$OUT" 2>&1
    expect_rc_exact 1 "cpp: real clang-format fails the dirty source" $?
    expect_grep "cpp: real violation names the file" "$OUT" "src/dirty.cpp"
    python3 "$ENG" --repo "$RC" --range "HEAD" >"$OUT" 2>&1
    expect_rc 0 "cpp: real engines pass the clean fixture" $?
    python3 "$ENG" --repo "$RTY" --range "HEAD" >"$OUT" 2>&1
    expect_rc 0 "cpp: real clang-tidy findings stay advisory" $?
    expect_grep "cpp: real tidy finding prints" "$OUT" "modernize-use-nullptr"
  else
    skip "cpp: real-engine cases — pinned clang-format/gersemi/clang-tidy not all on PATH"
  fi
}


section_v070() {
  # R8 user-flow map standard + advisory freshness, decline
  # stops the whole push (pinned in v061(e) above), and
  # disabled-check tool exclusion in setup/install-tools.
  local T="$WORK/t-v070"
  new_tooling "$T"

  # ---- flow map: named skip, fresh, stale, template.
  local R="$WORK/r-v070-flow"
  git init -q -b main "$R"; git -C "$R" config user.email t@t; git -C "$R" config user.name t
  mkdir -p "$R/src"
  printf 'def showWelcome():\n    pass\n' > "$R/src/main.py"
  echo hi > "$R/a.txt"; commit "$R" init
  python3 "$SRC/tools/user_flow_map.py" --repo "$R" >"$OUT" 2>&1
  expect_rc 0 "v070: flow-map check with no map exits 0 (advisory)" $?
  expect_grep "v070: no map is a named skip naming both homes" "$OUT" "advisory check skipped — no map at docs/user-flow-map.md"
  mkdir -p "$R/docs"
  cat > "$R/docs/user-flow-map.md" <<'EOF'
# Map
**Decision count: happy path 1 ◆, worst path 2 ◆**
```mermaid
flowchart TD
  a[entry: start] --> b{question ◆: go?}
  b -->|yes| c[exit: done]
  b -->|no| d[error: failed]
```
| ID | Kind | Label / exact copy | Evidence | Remediation / next | Flags |
|---|---|---|---|---|---|
| a | entry | Start | external: download page | b | — |
| b | question | "Go?" / "Yes" / "No" | src/main.py :: showWelcome | c | ◆ |
| d | error | "Failed" / "Retry" | src/main.py :: showWelcome | retry in place | — |
| e | notice | Banner | external: OS banner | c | — |
EOF
  commit "$R" "add flow map"
  python3 "$SRC/tools/user_flow_map.py" --repo "$R" >"$OUT" 2>&1
  expect_rc 0 "v070: fresh flow map exits 0" $?
  expect_grep "v070: fresh flow map reports fresh with node count" "$OUT" "docs/user-flow-map.md fresh by the advisory checks (4 nodes"
  # Stale: dead anchor, unowned GAP, unremediated timeout,
  # unflagged manual remedy, unquoted error copy.
  cat > "$R/docs/user-flow-map.md" <<'EOF'
# Map
**Decision count: happy path 1 ◆, worst path 2 ◆**
```mermaid
flowchart TD
  a[entry: start] --> d[error: failed]
```
| ID | Kind | Label / exact copy | Evidence | Remediation / next | Flags |
|---|---|---|---|---|---|
| d | error | Failed, retry? | src/main.py :: goneSymbol | GAP: fix later | — |
| e | timeout | Waited too long | external: network | — | — |
| f | notice | Banner | src/main.py :: showWelcome | open Settings and fix it | — |
EOF
  commit "$R" "stale flow map"
  python3 "$SRC/tools/user_flow_map.py" --repo "$R" >"$OUT" 2>&1
  expect_rc 0 "v070: stale flow map still exits 0 (never blocks)" $?
  expect_grep "v070: stale anchor named" "$OUT" "anchor 'goneSymbol' no longer found in src/main.py"
  expect_grep "v070: unowned GAP named" "$OUT" "GAP without owner or wont-fix"
  expect_grep "v070: unremediated timeout named" "$OUT" "timeout node e has no remediation edge and no GAP"
  expect_grep "v070: unflagged manual remedy named" "$OUT" "not flagged manual-remedy"
  expect_grep "v070: unquoted error copy named" "$OUT" "error node d does not quote its exact headline/button copy"
  # The gate report carries the same advisory lines.
  printf 'range\tHEAD~1..HEAD\ncheck\ttypos\tpassed\t\n' \
    | python3 "$SRC/tools/gate_report.py" --repo "$R" >"$OUT" 2>&1
  expect_grep "v070: gate report carries flow-map advisory" "$OUT" "report: user-flow-map: advisory — docs/user-flow-map.md has"
  # Missing header + missing diagram.
  printf '# Map\n\nno header, no diagram\n' > "$R/docs/user-flow-map.md"
  commit "$R" "bare flow map"
  python3 "$SRC/tools/user_flow_map.py" --repo "$R" >"$OUT" 2>&1
  expect_grep "v070: missing decision header named" "$OUT" "no decision-count header"
  expect_grep "v070: missing mermaid diagram named" "$OUT" "no Mermaid phase diagram"
  # Seeded template, unfilled.
  cp "$SRC/templates/user-flow-map.md" "$R/docs/user-flow-map.md"
  commit "$R" "template flow map"
  python3 "$SRC/tools/user_flow_map.py" --repo "$R" >"$OUT" 2>&1
  expect_grep "v070: unfilled seeded template named" "$OUT" "still the seeded template"
  # Map-derived evidence paths are control-escaped in
  # findings, like every other map-derived string: a
  # crafted map must not inject terminal escapes (or fake
  # report lines) through the evidence column.
  printf '# Map\n**Decision count: happy path 1 ◆, worst path 2 ◆**\n```mermaid\nflowchart TD\n  a[entry: start] --> b[exit: done]\n```\n| ID | Kind | Label / exact copy | Evidence | Remediation / next | Flags |\n|---|---|---|---|---|---|\n| a | entry | Start | bad\033[31m.cpp :: anchor | b | — |\n' > "$R/docs/user-flow-map.md"
  commit "$R" "crafted evidence path"
  python3 "$SRC/tools/user_flow_map.py" --repo "$R" >"$OUT" 2>&1
  expect_rc 0 "v070: crafted evidence path still exits 0 (advisory)" $?
  expect_grep "v070: evidence path is control-escaped in the finding" "$OUT" 'evidence file bad\\x1b'
  if grep -q "$(printf '\033')" "$OUT"; then bad "v070: no raw escape byte reaches the report"; else ok "v070: no raw escape byte reaches the report"; fi
  # CodeRabbit round: decision header is anchored
  # single-line numeric (non-numeric / split headers are
  # missing, and a crafted long line cannot backtrack);
  # node counting sees both endpoints and several
  # statements per line; GAP owner=/sprint= needs a value
  # and wont-fix needs an explanation; escaped pipes do
  # not split table cells.
  python3 - "$SRC" >"$OUT" 2>&1 <<'PYEOF'
import sys, time
sys.path.insert(0, sys.argv[1] + "/tools")
import user_flow_map as u
assert u._DECISION_RX.search(
    "**Decision count: happy path 1 \u25c6, "
    "worst path 2 \u25c6**")
assert not u._DECISION_RX.search(
    "Decision count: happy path one, worst path 2")
assert not u._DECISION_RX.search(
    "Decision count: happy path 1,\nworst path 2")
evil = "decision count: happy " + "x " * 200000
t0 = time.monotonic()
assert not u._DECISION_RX.search(evil)
assert time.monotonic() - t0 < 2, "header regex backtracks"
nodes = u._diagram_nodes(
    "flowchart TD\n"
    "  a --> b --> c & d; e -->|yes| f\n"
    "  g[only target] --> h\n")
assert nodes == set("abcdefgh"), nodes
assert u._diagram_nodes(
    "flowchart TD\n  a -- label --> b\n"
    "  c -. note .-> d\n  e == thick ==> f\n") \
    == set("abcdef")
for bad in ("owner=", "owner= sprint=", "sprint=", "sprint=next",
            "owner=dan sprint=", "owner= sprint=next",
            "wont-fix", "won't fix", "fix later",
            "wont-fix:", "wont-fix \u2014",
            "wont-fix: \u2014", "wont-fix -"):
    assert not u._gap_owned(bad), bad
assert u._node_rows("| **ID** | `Kind` |\n|---|---|\n"
                    "| a | entry |\n")
assert not u._node_rows("| Name | Status |\n|---|---|\n"
                        "| x | entry |\n")
for good in ("owner=dan",
             "owner=dan sprint=next",
             "wont-fix \u2014 by design",
             "won't fix: legacy path"):
    assert u._gap_owned(good), good
# Round 2: an unclosed mermaid fence over tens of
# thousands of newlines and a long bracket-less diagram
# identifier both stay linear; an unknown kind inside
# the node table is reported, not dropped, while an
# unrelated table's rows stay out.
t0 = time.monotonic()
assert u._mermaid_diagrams(
    "```mermaid\n" + "\n" * 32000) == []
assert time.monotonic() - t0 < 2, "mermaid fence backtracks"
assert u._mermaid_diagrams(
    "```mermaid  \nflowchart TD\n```")
t0 = time.monotonic()
long_id = "a" * 16000
assert u._diagram_nodes(long_id + " --> b") == {long_id, "b"}
assert time.monotonic() - t0 < 2, "label regex backtracks"
assert u._diagram_nodes(
    "a[label] --> b(x) --> c{y}") == set("abc")
table = (
    "| ID | Kind | Label | Evidence | Remediation |"
    " Flags |\n"
    "|---|---|---|---|---|---|\n"
    "| a | entry | Start | external: x | b | \u2014 |\n"
    "| d | Error | Failed | external: x | \u2014 | \u2014 |\n"
    "\n| Foo | Bar |\n|---|---|\n| x | y |\n")
rows = u._node_rows(table)
assert [r["kind"] for r in rows] == ["entry", "Error"], rows
# Unrelated headed table: known-kind status is data.
rows = u._node_rows(
    "| Name | Status |\n|---|---|\n| x | entry |\n"
    "\n| a | entry | L | e | r | |\n")
assert [r["id"] for r in rows] == ["a"], rows
# Delimiter without outer pipes: header still recognized,
# so an unknown kind is reported, not silently dropped;
# an unrelated table in the same style stays excluded.
rows = u._node_rows(
    "| ID | Kind | Label | Evidence | Remediation |"
    " Flags |\n---|---|---|---|---|---\n"
    "| a | entry | Start | external: x | b | \u2014 |\n"
    "| d | Error | Failed | external: x | \u2014 | \u2014 |\n"
    "\n| Name | Status |\n---|---\n| x | entry |\n")
assert [r["kind"] for r in rows] == ["entry", "Error"], rows
findings = u._check_map(
    ".", {}, "docs/user-flow-map.md",
    "**Decision count: happy path 1 \u25c6, worst path"
    " 2 \u25c6**\n```mermaid\nflowchart TD\n a --> b\n```\n"
    + table)
assert any("unknown kind 'Error'" in f
           for f in findings), findings
cells = u._split_row(
    "| d | error | \"Failed\\|retry\" / \"OK\" "
    "| src/main.py :: showWelcome | retry | \u2014 |")
assert cells[2] == '"Failed|retry" / "OK"', cells
assert cells[3] == "src/main.py :: showWelcome", cells
# Round 3: inline backticks in a label never close the
# diagram (CommonMark closing fence is a whole line,
# same character, at least as long, nothing after it);
# unmatched curly quotes and unclosed label openers stay
# linear; a map blob that cannot be read is a named
# advisory skip, not a traceback.
diagram = u._mermaid_diagrams(
    "```mermaid\nflowchart TD\n"
    '  a["```"] --> b --> c\n'
    "```\n")
assert len(diagram) == 1 and "b --> c" in diagram[0], diagram
assert u._diagram_nodes(diagram[0]) == set("abc")
long_fence = u._mermaid_diagrams(
    "````mermaid\nflowchart TD\na --> b\n```\n"
    "c --> d\n````\n")
assert len(long_fence) == 1 \
    and "c --> d" in long_fence[0], long_fence
assert u._mermaid_diagrams(
    "~~~mermaid\nflowchart TD\na --> b\n~~~\n")
assert u._mermaid_diagrams(
    "```mermaid\nflowchart TD\na --> b\n"
    "``` trailing\nc --> d\n```\n")[0].count("-->") == 2
assert u._has_quoted('"Failed" / "Retry"')
assert u._has_quoted("\u201cFailed\u201d")
assert not u._has_quoted("Failed, retry?")
assert u._has_quoted('""Retry"')
assert not u._has_quoted('""')
assert not u._has_quoted("\u201c\u201d")
t0 = time.monotonic()
assert not u._has_quoted("\u201c" * 64000)
assert time.monotonic() - t0 < 2, "curly-quote scan backtracks"
t0 = time.monotonic()
u._diagram_nodes("a[" * 32000)
u._diagram_nodes("a(" * 32000)
u._diagram_nodes("a{" * 32000)
assert time.monotonic() - t0 < 2, "label regex backtracks"
assert u._diagram_nodes(
    "a([Start]) --> b") == set("ab")
assert u._diagram_nodes(
    "a[Open (beta)] --> b{Yes?}") == set("ab")
u._tree_blobs = lambda repo, tip: {
    "docs/user-flow-map.md": "deadbeef"}
def _boom(repo, blob, limit=None):
    raise RuntimeError("blob gone")
u.check_blobs.blob_bytes = _boom
lines = u.advisory_lines(".", "HEAD")
assert any("advisory check skipped" in line
           and "blob could not be read" in line
           for line in lines), lines
# Round 4: a mermaid block quoted inside a non-Mermaid
# fence is literal example text, not a diagram; a real
# diagram after the example still counts. A fence line
# of marker + long space run + backtick stays linear.
assert u._mermaid_diagrams(
    "````markdown\n```mermaid\nflowchart TD\n"
    "a --> b\n```\n````\n") == []
after = u._mermaid_diagrams(
    "````markdown\n```mermaid\nflowchart TD\n"
    "a --> b\n```\n````\n"
    "```mermaid\nflowchart TD\nc --> d\n```\n")
assert len(after) == 1 and "c --> d" in after[0], after
t0 = time.monotonic()
assert u._mermaid_diagrams(
    "```" + " " * 64000 + "`\n") == []
assert time.monotonic() - t0 < 2, "fence scan backtracks"
# Round 4: explanatory GAP mentions in prose are not
# annotations; only node-row GAPs are validated (and
# counted), so a map retaining the standard's rule
# text can still report fresh.
gap_map = (
    "**Decision count: happy path 1 \u25c6, worst path"
    " 2 \u25c6**\n```mermaid\nflowchart TD\n a --> b\n```\n"
    "A `GAP:` requires an owner "
    "(`GAP: owner=<name>`) or wont-fix.\n"
    "| ID | Kind | Label | Evidence | Remediation |"
    " Flags |\n|---|---|---|---|---|---|\n"
    "| d | error | \"Failed\" | external: x |"
    " GAP: owner=dan sprint=next | \u2014 |\n")
findings = u._check_map(".", {}, "docs/user-flow-map.md",
                        gap_map)
assert not any("GAP without" in f for f in findings), \
    findings
assert len(u._gap_annotations(
    u._node_rows(gap_map))) == 1
unowned = gap_map.replace("owner=dan sprint=next",
                          "fix later")
findings = u._check_map(".", {}, "docs/user-flow-map.md",
                        unowned)
assert any("GAP without owner" in f
           for f in findings), findings
# Round 5: a GAP annotation carrying an escaped pipe
# keeps its owner (cells split first, literal pipes are
# annotation text); a node table inside a fenced example
# is not a node table; backticks are allowed in a tilde
# fence's info string (only backtick fences forbid
# them); the decision header's whitespace matches are
# disjoint, so a long space run stays linear.
pipe_gap = gap_map.replace(
    "GAP: owner=dan sprint=next",
    "GAP: blocked by Save \\| Close; owner=dan")
findings = u._check_map(".", {}, "docs/user-flow-map.md",
                        pipe_gap)
assert not any("GAP without" in f for f in findings), \
    findings
assert u._node_rows(
    "````markdown\n"
    "| ID | Kind | Label | Evidence | Remediation |"
    " Flags |\n|---|---|---|---|---|---|\n"
    "| a | entry | Start | external: x | b | \u2014 |\n"
    "````\n") == []
assert len(u._node_rows(
    "````markdown\n| a | entry | x | y | z | w |\n"
    "````\n| a | entry | Start | external: x | b |"
    " \u2014 |\n")) == 1
assert u._mermaid_diagrams(
    "~~~markdown `example`\n```mermaid\n"
    "flowchart TD\na --> b\n```\n~~~\n") == []
assert u._fence("```markdown `x`") is None
t0 = time.monotonic()
assert not u._DECISION_RX.search(
    "Decision count: happy 1" + " " * 40000 + "x")
assert time.monotonic() - t0 < 2, \
    "decision header whitespace backtracks"
# Round 6: backslashes inside a code span are literal
# (Markdown processes no escapes there), so a
# code-spanned anchor keeps them; an escaped pipe
# still unescapes inside a span, and an escaped
# backslash still unescapes outside one.
cells = u._split_row(
    r'| a | entry | Start | `src/a.c :: "C:\\tmp"`'
    " | b | - |")
assert cells[3] == r'`src/a.c :: "C:\\tmp"`', cells
cells = u._split_row(
    r"| a | entry | `Save \| Close` | x | b | - |")
assert cells[2] == "`Save | Close`", cells
cells = u._split_row(
    r"| a | entry | C:\\tmp | x | b | - |")
assert cells[2] == r"C:\tmp", cells
# Round 7: an escaped or unmatched backtick in one cell
# opens no code span, so it cannot leak span state
# into the next cell and suppress its backslash
# unescaping; a matched span still keeps its literal
# backslashes.
for _label in (r"Press \` to continue",
               "Press ` to continue"):
    cells = u._split_row(
        "| a | error | " + _label
        + r" | src/a.c :: C:\\tmp | - | - |")
    assert cells[2] == "Press ` to continue", cells
    assert cells[3] == r"src/a.c :: C:\tmp", cells
cells = u._split_row(
    r"| a | entry | `C:\\tmp` | C:\\tmp | - | - |")
assert cells[2] == r"`C:\\tmp`", cells
assert cells[3] == r"C:\tmp", cells
# Round 8: the code-span lookup uses a tuple search
# key, not bisect's key= argument (Python 3.10+;
# stock macOS ships 3.9, where a backticked cell
# raised TypeError and aborted the map checks).
import inspect
assert "key=lambda" not in \
    inspect.getsource(u._cell_text)
cells = u._split_row(
    "| a | entry | Start | `src/a.cpp :: showWelcome`"
    " | b | - |")
assert cells[3] == "`src/a.cpp :: showWelcome`", cells
print("FLOWMAP-UNIT-OK")
PYEOF
  expect_rc 0 "v070: flow-map header/node/GAP/pipe units hold" $?
  expect_grep "v070: flow-map unit ran" "$OUT" "FLOWMAP-UNIT-OK"
  cat > "$R/docs/user-flow-map.md" <<'EOF'
# Map
**Decision count: happy path 1 ◆, worst path 2 ◆**
```mermaid
flowchart TD
  a --> b --> c --> d --> e --> f --> g --> h --> i --> j --> k --> l --> m --> n --> o --> p
```
| ID | Kind | Label / exact copy | Evidence | Remediation / next | Flags |
|---|---|---|---|---|---|
| d | error | "Failed\|retry" / "OK" | src/main.py :: showWelcome | GAP: owner= | — |
| e | timeout | Waited too long | external: network | GAP: wont-fix | — |
EOF
  commit "$R" "flow map cap and bare gaps"
  python3 "$SRC/tools/user_flow_map.py" --repo "$R" >"$OUT" 2>&1
  expect_rc 0 "v070: cap/bare-GAP map still exits 0 (advisory)" $?
  expect_grep "v070: chained one-line diagram counts both endpoints past the cap" "$OUT" "phase diagram 1 has ~16 nodes"
  expect_grep "v070: empty owner= is an unowned GAP" "$OUT" "GAP without owner or wont-fix: GAP: owner="
  expect_grep "v070: bare wont-fix is an unowned GAP" "$OUT" "GAP without owner or wont-fix: GAP: wont-fix"
  expect_no_grep "v070: escaped pipe keeps the evidence column aligned" "$OUT" "evidence"
  cat > "$R/docs/user-flow-map.md" <<'EOF'
# Map
**Decision count: happy path 1 ◆, worst path 2 ◆**
```mermaid
flowchart TD
  a --> b
```
| ID | Kind | Label / exact copy | Evidence | Remediation / next | Flags |
|---|---|---|---|---|---|
| d | error | "Failed\|retry" / "OK" | src/main.py :: showWelcome | GAP: owner=dan sprint=next | — |
| e | timeout | Waited too long | external: network | GAP: wont-fix — by design | — |
EOF
  commit "$R" "flow map owned gaps"
  python3 "$SRC/tools/user_flow_map.py" --repo "$R" >"$OUT" 2>&1
  expect_grep "v070: owned GAPs and escaped pipes report fresh" "$OUT" "fresh by the advisory checks (2 nodes, 2 GAP marker(s)"
  # Template carries the whole standard (R8 vocabulary).
  local kind
  for kind in entry screen question branch error timeout remediation exit notice external restart-boundary; do
    expect_grep "v070: template defines kind $kind" "$SRC/templates/user-flow-map.md" "\`$kind\`"
  done
  expect_grep "v070: template requires decision-count header" "$SRC/templates/user-flow-map.md" "Decision count: happy path"
  expect_grep "v070: template requires GAP owner or wont-fix" "$SRC/templates/user-flow-map.md" "GAP: owner="
  expect_grep "v070: template caps phase diagrams" "$SRC/templates/user-flow-map.md" "~15 nodes"
  expect_grep "v070: template names docs vs dev-resources homes" "$SRC/templates/user-flow-map.md" "dev-resources/user-flow-map.md"

  # ---- init seeding: UI-detected only, never overwrites.
  local RUI="$WORK/r-v070-ui" RCLI="$WORK/r-v070-cli"
  git init -q -b main "$RUI"; git -C "$RUI" config user.email t@t; git -C "$RUI" config user.name t
  echo '<html></html>' > "$RUI/index.html"
  RK init "$RUI" --tooling "$T" >"$OUT" 2>&1
  expect_rc 0 "v070: init in a UI repo exits 0" $?
  if [ -f "$RUI/dev-resources/user-flow-map.md" ]; then ok "v070: init seeds flow map for UI-detected repo"; else bad "v070: init seeds flow map for UI-detected repo"; fi
  expect_grep "v070: init seeding names the UI marker" "$OUT" "UI markers: index.html"
  git init -q -b main "$RCLI"; git -C "$RCLI" config user.email t@t; git -C "$RCLI" config user.name t
  echo 'print(1)' > "$RCLI/main.py"
  RK init "$RCLI" --tooling "$T" >"$OUT" 2>&1
  if [ ! -e "$RCLI/dev-resources/user-flow-map.md" ]; then ok "v070: init does not seed flow map without UI markers"; else bad "v070: init does not seed flow map without UI markers"; fi
  expect_grep "v070: init says why no map was seeded" "$OUT" "user-flow map: not seeded — no UI markers"
  mkdir -p "$RUI/docs"; echo mine > "$RUI/docs/user-flow-map.md"
  rm "$RUI/dev-resources/user-flow-map.md"
  RK init "$RUI" --tooling "$T" >"$OUT" 2>&1
  if [ ! -e "$RUI/dev-resources/user-flow-map.md" ]; then ok "v070: existing docs/ map blocks re-seeding"; else bad "v070: existing docs/ map blocks re-seeding"; fi
  expect_grep "v070: existing map skip is named" "$OUT" "skip user-flow map (exists at docs/user-flow-map.md"

  # ---- disabled-check exclusion (unit: the sandbox git
  # shim strips repokit.* config between processes, so the
  # disabled list is injected at the module seam; the CLI
  # case below probes and skips where config cannot persist).
  python3 - "$T" "$R" >"$OUT" 2>&1 <<'PYEOF'
import argparse, contextlib, importlib.machinery
import importlib.util, io, os, sys
t, repo = sys.argv[1], sys.argv[2]
loader = importlib.machinery.SourceFileLoader(
    "rk_v070", t + "/install/repo-kit")
spec = importlib.util.spec_from_loader("rk_v070", loader)
rk = importlib.util.module_from_spec(spec)
loader.exec_module(rk)
rk._disabled_checks = lambda r: ["typos", "hygiene"]
disabled, provision, gate = rk._disabled_tool_exclusions(repo)
assert disabled == ["typos", "hygiene"], disabled
assert provision == {"typos", "pre-commit-hooks"}, provision
assert "typos" in gate and "check-json" in gate, gate
assert "gitleaks" not in gate
missing = rk._missing_gate_tools(gate)
assert "typos" not in missing, missing
assert "check-json" not in missing, missing
os.environ["REPOKIT_TOOLS_DIR"] = os.path.join(
    os.path.dirname(repo), "v070-tools")
buf = io.StringIO()
with contextlib.redirect_stdout(buf):
    rc = rk.cmd_install_tools(t, argparse.Namespace(
        dry_run=True, repo=repo, all_tools=False))
out = buf.getvalue()
assert rc == 0, out
assert "excluded — pre-commit-hooks, typos" in out, out
assert "excluded (disabled-check tools, not provisioned)" in out
assert "gitleaks" in out, out
plan_lines = [ln for ln in out.splitlines()
              if ln.startswith("  typos ")
              or ln.startswith("  pre-commit-hooks ")]
assert not plan_lines, plan_lines
# Agent mode: the gate ignores the disabled list there, so
# provisioning must not honour it either — no exclusions,
# every tool planned, and the ignore is reported.
os.makedirs(os.path.join(t, "hooks"), exist_ok=True)
_marker = os.path.join(t, "hooks", "enforced.marker")
with open(_marker, "w") as fh:
    fh.write("")
try:
    disabled, provision, gate = \
        rk._disabled_tool_exclusions(repo, t)
    assert disabled == ["typos", "hygiene"], disabled
    assert provision == set() and gate == set(), \
        (provision, gate)
    buf = io.StringIO()
    with contextlib.redirect_stdout(buf):
        rc = rk.cmd_install_tools(t, argparse.Namespace(
            dry_run=True, repo=repo, all_tools=False))
    out = buf.getvalue()
    assert rc == 0, out
    assert "AGENT mode" in out and "ignores that list" in out, out
    assert "  typos " in out, out
    assert "excluded (disabled-check tools" not in out, out
finally:
    os.unlink(_marker)
buf = io.StringIO()
with contextlib.redirect_stdout(buf):
    rc = rk.cmd_install_tools(t, argparse.Namespace(
        dry_run=True, repo=repo, all_tools=True))
out = buf.getvalue()
assert rc == 0 and "  typos " in out, out
assert "pre-commit-hooks" in out, out
assert "excluded" not in out, out
# clang-format disabled: all three of its tools leave
# provisioning and missing detection together.
rk._disabled_checks = lambda r: ["clang-format"]
disabled, provision, gate = rk._disabled_tool_exclusions(repo)
assert provision == {"clang-format", "gersemi",
                     "clang-tidy"}, provision
assert gate == provision, gate
missing = rk._missing_gate_tools(gate)
assert not ({"clang-format", "gersemi", "clang-tidy"}
            & set(missing)), missing
buf = io.StringIO()
with contextlib.redirect_stdout(buf):
    rc = rk.cmd_install_tools(t, argparse.Namespace(
        dry_run=True, repo=repo, all_tools=False))
out = buf.getvalue()
assert rc == 0, out
assert ("excluded (disabled-check tools, not "
        "provisioned): clang-format, clang-tidy, "
        "gersemi") in out, out
plan_lines = [ln for ln in out.splitlines()
              if ln.startswith(("  clang-format ",
                                "  gersemi ",
                                "  clang-tidy "))]
assert not plan_lines, plan_lines
# Advisory tools are best-effort provisioning: their pip
# failure is named but does not fail install-tools; a
# blocking tool's pip failure still does.
import subprocess as _sp
_real_run = _sp.run
rk._install_shim = lambda tooling, dest=None: (True, "shim")
class _Fail:
    returncode = 1
_sp.run = lambda *a, **k: _Fail()
try:
    rk._tool_plan = lambda tooling: (
        [], [("gersemi", "0.30.0"),
             ("clang-tidy", "23.1.7")])
    buf = io.StringIO()
    with contextlib.redirect_stdout(buf):
        rc = rk.cmd_install_tools(t, argparse.Namespace(
            dry_run=False, repo=repo, all_tools=True,
            in_setup=True))
    out = buf.getvalue()
    assert rc == 0, out
    assert "FAILED (advisory, best-effort" in out, out
    assert "gersemi, clang-tidy" in out, out
    rk._tool_plan = lambda tooling: (
        [], [("lizard", "1.26.1")])
    buf = io.StringIO()
    with contextlib.redirect_stdout(buf):
        rc = rk.cmd_install_tools(t, argparse.Namespace(
            dry_run=False, repo=repo, all_tools=True,
            in_setup=True))
    out = buf.getvalue()
    assert rc == 1, out
    assert "FAILED: lizard" in out, out
finally:
    _sp.run = _real_run
print("EXCLUSION-OK")
PYEOF
  expect_rc 0 "v070: disabled-check tools excluded from install-tools plan + missing detection" $?
  expect_grep "v070: exclusion unit ran" "$OUT" "EXCLUSION-OK"
  # CLI end-to-end where repokit.* config persists.
  local RX="$WORK/r-v070-excl"
  git init -q -b main "$RX"; git -C "$RX" config user.email t@t; git -C "$RX" config user.name t
  git -C "$RX" config repokit.disabled-checks "typos,hygiene"
  if [ "$(git -C "$RX" config --get repokit.disabled-checks 2>/dev/null)" = "typos,hygiene" ]; then
    python3 "$T/install/repo-kit" install-tools --dry-run \
      --tooling "$T" --repo "$RX" >"$OUT" 2>&1
    expect_rc 0 "v070: install-tools --dry-run with disabled checks exits 0" $?
    expect_grep "v070: dry-run reports excluded tools by name" "$OUT" "excluded (disabled-check tools, not provisioned): pre-commit-hooks, typos"
    expect_no_grep "v070: dry-run plan omits typos" "$OUT" "typos 1.53.0 — https"
  else
    skip "v070: install-tools exclusion CLI — the sandbox git shim strips repokit.* config"
  fi
}


main() {
  local sections="$*"
  [ -z "$sections" ] && sections="patterns firstpush worktree override agent service packet packetux setup units dashboard merges pins fixpass orchestration defaults osv duplication complexity report map coderabbit frontdoor advisory selfmod selfmodbuilder sast sastbuilder hadolint typos hadolintbuilder typosbuilder ns47fix v061 release061 v062 v063 cpp v070"
  local s
  for s in $sections; do "section_$s"; done
  echo "----"
  echo "passed: $PASS  failed: $FAIL  skipped: $SKIP"
  [ -n "$FAILED_CASES" ] && echo "failed cases:$FAILED_CASES"
  [ "$FAIL" -eq 0 ]
}
main "$@"
