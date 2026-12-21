# Plan — next steps and open decisions

This file is the project's public plan. The status dashboard is generated
from it (plus the commit log and `adr/`), so keep it current **in the same
commit as the work itself**:

- A step is `- [ ] ns-N · text` while open, `- [x] ns-N · text` when done.
- A blocked step carries an indented `blocked-by: ns-X` (or `dec-N`) line.
- Citing a step ID in a commit subject — `feat: mount smoke test (ns-4)` —
  makes the dashboard count the step as done, no separate update needed.
- New steps get the next free `ns-N` ID. IDs are never reused.

## Next steps

- [x] ns-1 · Publish v0.1.0: create the public repo, push the prepared
  history and the v0.1.0 tag together, add the GATE_PATTERNS repository
  secret, enable Pages (source: GitHub Actions), then apply the setup
  standard to this repo with `repo-kit provision` (dogfooding the tool
  on itself)
  (Done 2026-11-15 — the repo is public with v0.1.0 and v0.2.0
  tagged; the step sat unticked through three releases and was
  reconciled in v0.4.8 on the owner's evidence.)
- [x] ns-2 · On the first live CI run, re-verify the pinned zizmor and
  actionlint versions/asset names in the reusable gate workflow (they
  could not be live-verified from the build environment)
  blocked-by: ns-1
  (Done — the first live gate run verified both pins (zizmor
  1.11.0 / actionlint 1.7.7, verified live 2026-11-17); reconciled
  in v0.4.8. v0.4.8 also moves zizmor to its verified release
  binary, hash-pinned in tools/dependencies.txt.)
- [ ] ns-3 · First consumer: set up the Pareto EasyMount Kit for Rclone
  repo with `repo-kit provision` + the thin caller workflows and confirm
  gate + dashboard go green end to end
  blocked-by: ns-1
- [x] ns-4 · Review packets in repo-kit: `repo-kit packet` (the packet
  generator, folded in from the standalone script, reviewer-neutral),
  packets + feedback in a gitignored in-repo `review/` folder seeded by
  `init`, pattern scan on each generated packet, and the last-reviewed
  memory as a stack of the last 10 endpoints with `--history` and
  `--rollback N`
- [x] ns-5 · Pattern lists renamed and wired into provision: the
  wizard-built list is `patterns-relaxed.txt`; an optional hand-kept
  `patterns-strict.txt` ADDS its patterns to the relaxed list for
  local checks (union — the two files can't drift) and is never
  uploaded; `repo-kit provision` sets the GATE_PATTERNS secret from
  the relaxed list (offering `repo-kit setup` when none exists,
  `--skip-secret` to opt out); `repo-kit override` gives false
  positives an owner-only escape hatch (interactive-terminal-only —
  a speed bump, not a security boundary; shows the exact matches
  the check output never prints, grants a one-push allowance bound
  to HEAD + range, 10-minute expiry, consumed on use); provision
  also sets the GitHub Pages source to GitHub Actions when the
  repo contains a dashboard workflow (`--skip-pages` opts out),
  removing the last manual repo setting
- [ ] ns-6 · Exercise the so-far staged-only paths on a real project:
  `repo-kit init` from an empty folder and the `repo-kit setup`
  wizard, end to end, by a real user run
- [x] ns-7 · v0.3.0 review fix round: the check no longer prints raw
  pattern text (matches are reported as tier + pattern number +
  location — file/line in the diff, commit for messages); the
  override shows ALL matches per pattern (counts + capped excerpts,
  terminal-sanitized), scans exactly as the check does, and grants
  an allowance scoped to the approved patterns and bound to the
  range's resolved SHAs; the false-positive ladder is documented
  (local override is local-tier only; CI relaxed matches resolve
  via content fix, pattern narrowing + re-provision, or a
  variant-B owner bypass — variant A deliberately has no bypass);
  the "agents cannot grant" wording is corrected to speed-bump
  language everywhere; a legacy `patterns.txt` with no renamed list
  triggers a loud warning (never a fallback read); a repo's root
  commit is now pattern-checked (empty-tree base); provision
  distinguishes 404 from other API errors in the Pages probe,
  refuses to upload an empty pattern list, and collects step
  failures instead of aborting before Pages; a non-compiling
  pattern fails the gate closed with the file and line named;
  `--minutes` is validated (1–60); the packet scan compiles
  patterns case-insensitively like the gate; the warnings tier no
  longer crashes on a repo without a PLAN.md (found by the fix
  round's own scenario tests)
- [x] ns-8 · Ship the host pattern service IN repo-kit
  (`tools/pattern_service.py`, v0.4.0): upstreamed from devbox's
  hand-rolled copy so the service versions with the client and can
  never drift from it again — same tiered lists and loader rules,
  same wire protocol (the service accepts both the X-Repokit-Token
  and legacy X-Devbox-Token headers; the client sends both during
  the transition), counts audit and the owner oversize allowance
  carried over under `REPOKIT_PATTERN_*` env names; the new
  `repo-kit pattern-service` launcher prints the three-variable
  client environment, and the README gains the running-the-service
  section with the copy-paste harness instruction block. Devbox
  keeps only its session wiring (port pool, token, pid/claim,
  egress) and launches this service from the tooling checkout —
  write-up delivered to the devbox project 2026-11-17. Also fixed
  en route: `_effective_range` substituted HEAD for an
  unresolvable base's range head, silently widening scans to
  commits outside the requested range (found by ns-8's end-to-end
  service tests; the root-commit case it was built for still
  scans correctly)
- [x] ns-9 · Enforced agent integration (v0.4.1): the pattern
  service ships in two explicit tiers — the voluntary tier
  (endpoint + token + instruction block) and the enforced tier
  (hook installed where the agent cannot write). The
  `repo-kit pattern-service` launcher now prints the honesty note
  (a URL + token alone enforces nothing); the README gains an
  "Enforcing it" section with the four-step recipe; and
  `templates/agent-enforced/` ships the installable pieces —
  compose snippet (read-only same-path mounts of hooks/ + tools/,
  supervisor-injected env), gitconfig snippet (hooksPath placement
  rules), and a supervisor checklist with the residual bypasses
  (--no-verify, config tampering) and their backstops
  (fingerprinting, CI gate) stated plainly. Raised by the owner
  2026-11-17: an agent blocked by the scan is exactly the agent
  with a motive to remove the hook
- [x] ns-10 · Fail-open fix round (v0.4.2), from the external
  review of the v0.3.1–v0.4.1 packet (all items verified against
  source first; disposition in review/feedback/): pre-push reads
  the stdin ref lines and scans exactly the commits each ref
  update carries (gate.yml's first-push fallback scans the whole
  history); ci_checks fails CLOSED on git errors instead of
  reading them as "nothing to check"; scanning is per-commit
  (diff-tree / log -p) in the local check, the override, and the
  service payload — add-then-remove inside a range no longer
  evades; an enforced install (new hooks/enforced.marker, or the
  security profile) hard-fails with no pattern source, and a
  missing gitleaks under the marker fails too; CI fails on an
  empty GATE_PATTERNS secret (fork PRs excepted, maintainer-side
  enforcement noted), the tooling pin moves to v0.4.2 in both the
  reusable workflow default and the caller template, and the
  gitleaks/actionlint downloads are checksum-verified; the
  pattern service refuses to start over an unparseable pattern
  (reversing ns-8's skip-and-serve), reserves scan-cap slots
  under the lock, throttles 403 counts writes and caps the peer
  list, closes error responses (with the header), reads bodies
  under an overall deadline, and matches per line with a 32 KiB
  line cap; the bind guidance is a ladder (loopback → bridge
  address → 0.0.0.0); the gitconfig snippet teaches the
  installed-copy model and the compose snippet injects
  REPO_TOOLING_HOME; provision reads gh's HTTP status
  structurally instead of matching "404" in stderr;
  _diff_location no longer drifts on ++/-- content lines; the
  CI-ladder discriminator is GITHUB_ACTIONS, not CI;
  REPOKIT_PATTERN_FILES is newline-joined. Existing repos need a
  `repo-kit hooks` refresh to pick up the new dispatcher. Added
  on the owner's lockout concern before the packet went out (same
  round): `repo-kit uninstall` removes what init installed in a
  repo (our hook only, the .gitignore block, unmodified template
  workflows, override state, disable list) and reports what it
  deliberately leaves; `repo-kit checks --off/--on` maintains a
  per-repo disabled-check list (git config
  repokit.disabled-checks) that the dispatcher honors in
  voluntary installs and ignores — loudly — under the enforced
  marker; and the marker's fail-closed was narrowed back off the
  gitleaks check (missing scanner fails closed only under the
  security profile, where the environment guarantees it), so a
  voluntary install can't lock its owner out over a missing tool

- [x] ns-11 · Two-mode restructure + round-3 fixes (v0.4.3), from
  the external review of the v0.4.2 packet and the owner's design
  ruling that followed it (disposition in review/feedback/): the
  kit now has exactly two modes — PERSONAL (default; the gate is
  the user's own guardrail, shell config is believed, escape
  hatches work, nothing fails closed over a missing list) and
  AGENT (opt-in via the new `repo-kit enforce on|off`, for a
  containerized agent with a separate identity). In agent mode
  the gate takes NO gate-critical input from the shell: the
  dispatcher never reads REPO_TOOLING_HOME (baked path, or
  derived from its own location in raw mode), and ci_checks
  takes service coordinates + profile only from the
  supervisor-written hooks/enforced.env (refreshed by each
  pattern-service launch) and pattern lists only from the
  checkout root. hooks/enforced.marker is UNTRACKED + gitignored
  — a fresh clone is a personal install; gate.yml's fork-path
  marker removal is gone with it. Also in this round: the
  service matches long lines in overlapping 32 KiB windows
  (nothing past column 32768 goes unchecked); scanning covers
  ADDED lines only (-U0 --text, local + service payload), so a
  commit removing a leaked value no longer blocks itself; the
  owner override binds to HEAD + pattern set, not the push range
  (hook-path regression-tested this time); gate.yml treats an
  empty EVENT_BEFORE like a first push (no more green "..HEAD"
  jobs), warns unmissably on fork/Dependabot PRs (the pattern
  check did NOT run — merging accepts it unchecked; the
  fail-closed alternative was considered and rejected by the
  owner, approvals stay a documented ruleset opt-in), and
  provision sets GATE_PATTERNS for the Dependabot app too;
  new-ref ranges use rev-list --boundary (one range per boundary
  commit) instead of a date-ordered tail pick, and the zero-SHA
  sentinel is length-matched (SHA-256 repos); the service checks
  its scan cap BEFORE consuming the owner's oversize allowance
  and flushes audit tallies on any exit (SIGTERM included); the
  disabled-checks loop no longer globs. Docs: README gains the
  two-mode section and an Agent mode section carrying the rule
  ("anything the agent's shell can set, the agent can fake");
  the agent-enforced templates label Model A detection-only and
  drop all environment injection. Existing repos need a
  `repo-kit hooks` refresh for the new dispatcher.
- [x] ns-12 · Ambient-state hardening + scanning corrections
  (v0.4.4), from the external review of the v0.4.3 packet
  (disposition in review/feedback/) and the owner's rulings on
  it (item 7 = the FULL contract change; the environment scrub
  covers every GIT_* variable, not a named subset): agent mode
  now also pins PATH (default system + Homebrew, overridable
  via REPOKIT_TRUSTED_PATH in enforced.env) and scrubs the
  ambient environment — all GIT_*/GITLEAKS_*, PYTHON*, LD_*/
  DYLD_* — before anything runs; the pattern check invokes
  python3 -E -s; gitleaks in agent mode runs on the tooling's
  own tools/gitleaks.toml + empty ignore dir +
  --ignore-gitleaks-allow, and a repo-root .gitleaksignore fails
  the check closed (third-party testing showed the ignore-path
  flag adds a source in some modes rather than replacing the
  root lookup); the owner override is never honoured in agent
  mode (the allowance is agent-forgeable in .git — the
  disposition's own catch); file PATHS are scanned again (the
  added-lines change had dropped them — round-4 blocker 2);
  --text is gone — binary files scan as printable runs of the
  new blob, capped per file (round-4 blocker 3, the reviewer's
  own suggestion reversed); the override binds to the PUSHED
  tip, not HEAD; `enforce on` refuses its own checkout without
  --yes and takes the service token from env/stdin, never argv;
  enforced.env is written 0600; the hook and ci_checks parse
  enforced.env identically; service payloads dedupe merge-diff
  repeats. Item 7 as the full contract change: every check
  consumes a rev-list expression — a multi-boundary push is one
  "<tip> --not <boundaries>" expression naming exactly the new
  commits, and hygiene/shellcheck/ci_checks enumerate commits
  and union their files instead of diffing endpoints. The
  agent-enforced README gains the gate-input inventory, crossed
  off line by line. Existing repos need a `repo-kit hooks`
  refresh for the new dispatcher.
- [x] ns-13 · Decide from the bytes (v0.4.5), from the external
  review of the v0.4.4 packet (round 5; disposition in
  review/feedback/) and the owner's rulings on it (the
  attribute guard is built, precise form; GIT_CONFIG_NOSYSTEM
  is NOT adopted — it never touched the committed-attributes
  route, and the system config is root-owned in the container
  model): the pattern tier classifies every file by CONTENT
  (a NUL in the first 8 KiB), never by git's attribute-aware
  label — a -diff/binary attribute can no longer route a text
  file into the weak path; text sections come from a --text
  diff FILTERED by that classification, so raw binary never
  re-enters as payload; binary runs add UTF-16LE/BE decodings
  and stream across the whole blob through ONE
  `git cat-file --batch` process (bounded windows, a per-file
  extracted-text cap that fails closed in agent mode) instead
  of whole-blob captures; paths come from a NUL-delimited
  enumeration, exact for non-ASCII and spaced names; the
  ATTRIBUTE GUARD fails an agent-mode push that suppresses a
  text file's diff (personal mode warns) — the condition is
  gated because every diff-reading tool is blind to such a
  file, not just gitleaks. The dispatcher points
  GIT_CONFIG_GLOBAL at /dev/null, scrubs
  REPO_TOOLING_HYGIENE_FALLBACK (the hygiene script ignores it
  in agent mode too), keeps push ranges in a shell variable
  instead of a TMPDIR temp file, and says UNREADABLE out loud
  when enforced.env cannot be read; enforced.env is written
  0640 and before the marker; hygiene/shellcheck fail on a bad
  rev-list instead of passing on an empty list. Deferred as a
  named follow-up: diff-tree --stdin batching (the win is
  confined to thousand-commit first pushes). Existing repos
  need a `repo-kit hooks` refresh for the new dispatcher.
- [x] ns-14 · Coverage gaps stop and ask (v0.4.6), from the
  owner's ruling 2026-11-18 (a personal-mode warning that
  scrolls past ships the gap): the COVERAGE-GAP class — no
  pattern list, gitleaks or shellcheck missing, a text file
  whose diff is attribute-suppressed, a binary whose run
  extraction hit the cap — now interrupts in personal mode.
  With a terminal the check asks on /dev/tty (the hook's
  stdin is git's ref-line pipe) and anything but an explicit
  yes stops the push; without one (CI, GUI clients) it fails
  closed with the remedy in the message — install the tool,
  create the list, remove the attribute, `repo-kit checks
  --off <name>` for this repo, or
  REPOKIT_ALLOW_COVERAGE_GAPS=1 for one push (personal mode
  only; the dispatcher scrubs it in agent mode). Agent mode
  and the security profile already failed closed on the
  pattern cases and now do on missing binaries under every
  profile. Advisory warnings (commit format, plan reminders,
  hygiene fixers) still never block — the line is "a scanner
  did not run, or content could not be scanned", stated in
  the README. The hygiene stdlib-fallback notice is
  deliberately NOT in the class: a reduced scanner ran, by
  design. Existing repos need a `repo-kit hooks` refresh
  for the new dispatcher.
- [x] ns-15 · Round-6 fixes (v0.4.7): the fork/Dependabot CI
  regression is reverted via REPOKIT_PATTERN_GAP_OK (set
  only by gate.yml's fork/Dependabot branch, honored only
  when GITHUB_ACTIONS=true, scoped to the no-pattern-source
  decision); CI's gitleaks step now runs on the tooling's
  config/ignore flags and fails on a caller-root
  .gitleaksignore. The suppressed-diff gap is CLOSED, not
  flagged (owner ruling, reversing the round-5 guard on the
  round-6 evidence): every gitleaks invocation carries
  --text in its log-opts — verified on the real 8.30.1 to
  defeat committed .gitattributes AND .git/info/attributes
  (GIT_ATTR_SOURCE still missed the latter) — and the
  attribute guard is retired; the standing rule is that no
  scanner consumes a raw attributed diff (internal checks
  extract from blobs, external diff tools run with --text).
  The coverage-gap decision now lives in ONE helper
  (tools/coverage_gap.py): 60s timeout, backgrounded pushes
  count as no-terminal, control-character sanitization,
  answers memoized per push via a dispatcher-owned state
  file; shellcheck enumerates before it may call a missing
  binary a gap; the dispatcher banners a set
  REPOKIT_ALLOW_COVERAGE_GAPS. Reviewer's closing rule
  adopted for future work: before adding a fail-closed path,
  list the legitimate non-interactive callers and give each
  a deliberate answer. Existing repos need a `repo-kit
  hooks` refresh for the new dispatcher.
- [x] ns-16 · Secondary-review rework round (v0.4.8): the
  clean-room full-history review of v0.4.7 (six passes) plus its
  complexity review, dispositioned in full (review/feedback/
  2026-11-19-*), owner rulings 2026-11-19. In-repo test suite
  (tests/) + a CI job running it on the PR checkout; the
  fail-open closures (hygiene/shellcheck scan the range's blobs,
  not the working tree; the extraction cap surfaces again;
  review_packet scans before it writes/stamps/copies and can
  include large files; the pattern service refuses short bodies;
  the dispatcher fails when zero checks ran, feeds checks
  /dev/null, and in agent mode ignores local remote-tracking
  boundaries for new refs; no silent range widening; provision's
  missing secret is a failed step; the override binds to the
  approved commit set); a supervisor-side grant for the service
  oversize allowance; the override display package (--all, an
  inline show-all offer before the grant prompt, a narrowing
  nudge naming the pattern file past 5 matches); one shared
  plumbing module (pattern loading, tier, discovery, range
  enumeration, EMPTY_TREE, git helper, enforced.env grammar)
  consumed by every check; legacy shims deleted (devbox is
  undeployed and will adopt agent mode as-is — owner ruling);
  pins unified behind a mechanical pins-agree check; README
  reconciled + a personal-mode push map; variant B CODEOWNERS
  seeded/reported. Structural splits and keep/delete decisions
  on speculative machinery are deferred to after alpha
  (complexity review timing, owner-endorsed); new-machinery
  freeze until then. Review path: secondary reviewer only,
  iterated to clean, then the primary reviewer (owner ruling).
- [x] ns-17 · v0.4.8 review path (split out of ns-16 in the
  fix pass, secondary review item 13 — ns-16's build scope is
  done and ticked; the round is not finished while it is still
  being reviewed): the final consolidated secondary review of
  v0.4.8 (5 majors, 14 minors, 2 nits; dispositioned in full,
  review/feedback/2026-11-19-v048-disposition-secondary-final.md)
  is fixed in one pass on top of 6cc1ef3, folded into v0.4.8
  before merge; a delta packet against 6cc1ef3 (changed files
  in full, plus the fix PR's tests-job output) goes to the
  SECONDARY reviewer only — first message carrying the
  message-count header (owner protocol, 2026-11-19) — iterated
  to a clean confirmation; only then does the round go to the
  primary reviewer.
  PROGRESS (2026-12-03): every step above has happened. The
  fix pass was built and folded in; the secondary reviewer
  confirmed the corrections SAFE TO MERGE (2026-11-19) and
  v0.4.8 was merged and tagged (2026-11-30). The primary
  packet went out 2026-11-30 (signed-off line + post-sign-off
  delta, with CI logs); the secondary confirmed the
  post-sign-off delta SAFE TO MERGE (2026-12-02); the
  primary review came back the same day — "needs fixes,
  small ones" (11 items) — dispositioned in full with owner
  rulings D1–D4, and the fix round was built as v0.4.9
  (ns-33). What remains of ns-17: the v0.4.9 PR's CI run,
  the merge + tag, and a delta packet to the PRIMARY
  reviewer; ns-17 closes on his confirmation of v0.4.9.
  CLOSED (2026-12-06): the primary confirmed the round
  on the fix-tail delta (2026-12-05, reviewer-clean);
  the owner applied, merged, and moved the v0.4.9 tag
  onto the merge commit. CI evidence verified from the
  owner's logs zip and filed in review/packets/
  (v049-0_gate-gate.txt, v049-1_this-prs-gate.txt,
  v049-2_tests.txt; run of 2026-12-06T01:30Z): tests
  132 passed / 0 failed / 0 skipped; gate/gate resolved
  tooling_ref v0.4.9 and printed the designed-absence
  line; this-prs-gate printed the same line and fired
  the CODEOWNERS-edit warning on the PR that added the
  file. No error markers in any job. The only
  post-review product change (75592da, the third
  item-E site) was disclosed to the primary in the
  confirmation answers; everything after it was
  tests-only or docs. ns-17 is DONE.
- [ ] ns-18 · PROPOSAL (logged 2026-11-25 at the owner's
  direction, cross-posted from the local-agent-harness chat;
  stream-of-consciousness framing, changes welcome; NO build
  authorized and no decision needed now): add a code-safety
  (SAST / dangerous-sink) check tier to the gate. Surfaced via
  the Canopii Trust Index's grading of JevStyle (17/100, F) in
  the main chat — the catches were code-level: `eval()` on
  tool-derived strings, SSRF sinks (fetching tool-supplied
  URLs without allow-listing), unsafe patterns generally.
  Canopii is MCP-server-scoped, so it is the reference for
  WHAT to check, not the tool to adopt. The gap, verified
  against the current stack: local checks are 10-pattern-
  and-format (custom regex list), 20-gitleaks (committed
  secrets), 30-file-hygiene (pre-commit-hooks package),
  40-shellcheck; CI adds zizmor + actionlint for Actions
  YAML. Gitleaks hunts secrets and the pattern tier hunts
  literal text — nothing parses code structure or follows
  data into dangerous sinks (eval/exec, SSRF, unsafe
  deserialization, `shell=True`, pickle loads). Candidate
  tools for the spike: Semgrep (the standard open-source
  SAST; LGPL-2.1 CLI), Opengrep (its community fork),
  Bandit (Apache-2.0, Python-only, much simpler). Conditions
  any adoption must meet, from the kit's standing rules and
  hard lessons: (1) scan the committed RANGE/blobs, not the
  working tree (the v0.4.7 review finding against the
  hygiene/shellcheck tiers); (2) ruleset vendored and pinned
  in the kit — never pulled from a live registry at run time
  (the no-downloads-at-runtime rule; binaries pinned with
  checksums as usual); (3) a thin wrapper in the existing
  dispatcher shape, loud skip when the tool is missing — a
  skip is never a pass; (4) the owner's standing
  tool-evaluation spike before adoption — history /
  reputation / CVE check on the finalists, INCLUDING the
  rules' licensing (Semgrep's rules licensing has wrinkles
  worth checking for a kit that may be commercialized);
  (5) enforcement at the established gate points (pre-push +
  CI), same as the other tiers. ADDENDUM (2026-11-29,
  owner-requested capability review of the two unrelated
  products named MergeGuard): the tier's target shape is
  change-scoped high-impact regression detection, not
  generic rule volume — authorization checks removed,
  tenant/ownership filters dropped, transaction boundaries
  deleted, check-then-write races, injection sinks opened
  by the diff. The open-source MergeGuard
  (FitsumMehari/MergeGuard, MIT) publishes a detector
  catalog (docs/DETECTORS.md) worth mining as the scoping
  reference when this spike runs; the tool itself is one
  author and ten weeks old — catalog yes, dependency no.
  Most of the catalog is expressible as Semgrep/Opengrep
  rules over the diff range, keeping this item's original
  candidate list. Separately: the hosted policy-engine
  capabilities (mergeguard.dev — conditional approvals and
  checks by path/label/size/author) are NOT adopted as a
  product (a hosted webhook app in the merge path breaks
  the kit's local-first, pinned-tooling rule); the
  capability is absorbed natively — ns-20's risk table,
  path-filtered check selection in provisioned CI, and the
  ns-24 report as the merge-readiness summary.
  BUILT (2026-12-08, ns-47 next round, pipeline
  trial): SPIKE (owner tool-evaluation rule; report
  in the round's working papers): Semgrep's own
  rules are NOT vendored — the Semgrep Rules License
  v1.0 (2024-12-13) forbids distributing them or
  offering them as a service, which kills rule
  vendoring for a commercializable kit; Opengrep's
  rules repo is an archived snapshot under LGPL +
  Commons Clause, also not vendored. Engine chosen:
  OPENGREP 1.33.1 (consortium governance, restored
  cross-function taint Semgrep moved behind its paid
  platform, single signed binary, no registry at
  runtime), pinned in tools/dependencies.txt with
  both sha256s (amd64 verified against the downloaded
  binary). Bandit rejected as the tier (Python-only,
  no taint) — its sink catalog informed the rules.
  The kit authors its own small ruleset
  (tools/sast-rules/: Python eval / pickle.loads /
  subprocess shell=True / yaml.load; JS eval /
  child_process exec), MergeGuard-scoped; the
  removed-authorization-check detection is NOT
  native to any finalist (needs guard-presence rules
  on both range sides compared in the report layer)
  — recorded as future work, not silently dropped.
  Shape: tools/sast_check.py + tools/checks/90-sast.sh,
  REPORT-FIRST (findings print as an attention list,
  never block; the tier failing to RUN fails closed),
  committed-range blobs only, applicability first,
  missing engine = coverage-gap path in personal
  mode / fail-closed in agent mode + security
  profile. `sast` is the NINTH canonical check
  (CANONICAL_CHECKS 8 -> 9 in install/repo-kit and
  tools/gate_report.py; three pre-existing report
  cases still pin "all eight" in their hand-fed
  records — flagged for the review packet, not
  edited). PIPELINE-TRIAL METRICS: test-writer wrote
  65 assertions (~17 scenarios) BEFORE implementation
  (pre-implementation run: 11 pass / 52 fail / 2
  skip); the builder's first complete implementation
  passed 63 / 0 / 2 — committed-case catches at
  first-complete = 0. The stage still earned its
  keep at the engine boundary: with the REAL
  opengrep on PATH, the test-writer's real-engine
  cases failed 3 — the pinned invocation carried a
  Semgrep-ism (--metrics=off) that Opengrep rejects
  as an unknown option (it removed metrics entirely).
  Coordinator adjudication (1157d5b): flag dropped,
  the one stub-argv assertion amended with the
  reason recorded; a stub cannot catch an
  engine-contract error, a real-engine case can.
  Builder's real-engine smoke also caught 2 rule
  schema bugs (pattern-not-either invalid; check_id
  namespacing) fixed during the build. Held-back
  grading set (3 cases / 9 assertions: committed-bad/
  working-clean, agent-mode repo-ignore refusal,
  errors[]-with-exit-0 fail-closed): ALL PASS against
  the finished build. Builder-added cases: 8, all
  pass. Verification: sast + sastbuilder sections
  71/0/2 with the stub engine, 74/0/1 with the real
  engine; full suite WITH opengrep provisioned:
  826/22/9 — the 22 exactly this worktree's baseline
  failure set (sandbox hook family + the map-refresh
  drift case); without the engine on PATH one extra
  failure appears (report: a clean push through the
  dispatcher passes) because the tier correctly fails
  closed as a coverage gap — environment provisioning,
  resolved by installing the pinned engine, same
  species as the lizard cases. check_pins exit 0.
- [ ] ns-19 · PROPOSAL (logged 2026-11-29 at the owner's
  direction; NO build authorized): self-modification
  escalation check. Source: the Claude Code team's published
  anti-gaming rule — "if a change can modify the check that
  judges it, the check is broken" (their implementation reads
  REVIEW.md from the base branch and binds each verdict to
  the exact commit examined; the kit already embodies both —
  tooling runs from the pinned checkout, override grants are
  commit-set-bound). The missing piece is mechanical: a
  diff-scope check that flags any change touching the gate's
  own workflows, gate configuration, or the tests that judge
  the change itself, and escalates it to mandatory human
  review regardless of mode or tier results. Pure path
  analysis over the committed range; no new tool. Owner's
  stated priority: lowest of the 2026-11-29 batch.
- [ ] ns-20 · PROPOSAL (logged 2026-11-29 at the owner's
  direction; NO build authorized): risk-table approver
  mapping as a provision option. Source: the Claude Code
  team's risk classifier assigning zero/one/two human
  approvers per change (theirs is part model; the deployable
  deterministic form is a table). Provision writes a
  path-glob risk table from the repo config — listed paths
  always require a human approver, a stricter subset
  requires two, an agent's approval never counts as a
  human's — compiled into the CODEOWNERS file and the
  ruleset settings provision already manages. Default off;
  personal mode unaffected (provision is opt-in by design).
  DESIGN (2026-12-08, ns-47 next round; design
  only, NO build — a build needs an owner ruling):
  the deterministic form is a path-glob table in
  the repo config: listed paths require ONE human
  approver, a starred subset requires TWO; an
  agent's approval never counts as a human's.
  Compilation targets are the two surfaces
  provision already manages: CODEOWNERS (per-path
  owner lines) and the ruleset's approval settings.
  THE OPEN PROBLEM the design surfaces: GitHub
  rulesets set ONE required-approval count per
  ruleset, not per path, and CODEOWNERS assigns
  owners per path but the approval count is still
  ruleset-global — so "two approvers for the
  starred subset only" is only approximable today
  (two stacked rulesets with path conditions is
  the candidate shape; unverified against the
  ruleset path-condition semantics). DECISION
  queued for the owner: (a) stacked-rulesets
  approximation, built and verified against a
  live repo; (b) v1 ships one-approver-per-listed-
  path only, two-approver subset deferred; (c)
  drop. Default remains off either way; personal
  mode unaffected (provision is opt-in).
- [ ] ns-21 · PROPOSAL (logged 2026-11-29 at the owner's
  direction; NO build authorized): a deterministic
  quality-metrics gate tier — CRAP score, duplication, and
  optionally mutation score — producing a numeric report.
  Motivation (owner, 2026-11-29): numbers are artifact-class
  feedback, safe to return in full to an agent or untrusted
  developer, unlike authority-refusal reasons; and no current
  tier measures whether code is getting worse (existing tiers
  check safety and hygiene only). Sources: ub-mode's
  companion tools (unclebob/crapper, dryer, mutator) and the
  published critique of ub-mode (Di Prisco, Oct 2026), whose
  verified findings set the adoption conditions: (1) the
  wrapper imposes uniform verdict semantics by parsing tool
  output — the candidate tools' own exit codes are unusable
  (dryer exits 0 even when it finds duplicates; crapper fails
  only when given --threshold; only mutator fails on its
  own); (2) every threshold carries a stated rationale and a
  per-path exception mechanism — ub-mode's CRAP < 10 is far
  stricter than the crap4j convention of 30, the formula's
  floor is the cyclomatic complexity itself (so < 10 also
  bans any function above complexity 9 at any coverage), and
  the skill encodes no exceptions although its author's own
  repos carry one; (3) tool defaults are verified, never
  assumed (dryer's default similarity is 0.82, not the 0.8
  ub-mode cites); (4) language coverage is mapped before
  adoption (crapper/dryer/mutator read Clojure, Java, Go,
  TypeScript, Rust, Python — no PHP/C#/Kotlin) and an
  unreadable language is a loud skip, never a pass.
  Spike finalists beyond the ub-mode set: crap4j-lineage
  implementations and radon+coverage for Python CRAP; jscpd
  or PMD CPD for duplication; mutmut/cosmic-ray (Python) or
  Stryker (JS/TS) for mutation. The owner's standing
  tool-evaluation spike (history / reputation / CVE /
  licensing) applies to all finalists. Mutation is the
  expensive leg — if adopted, likely CI-only or
  changed-functions-only. Report format: per-function scores
  over threshold plus repo aggregates, written into the
  gate's normal output so agent mode can return it verbatim.
  SPIKE RESULTS for CRAP + duplication (2026-11-29, owner
  tool-evaluation rule): Duplication — jscpd is the clear
  finalist: since 2013, MIT, ~6.6k stars, actively
  maintained; v5 is a self-contained Rust binary (no
  runtime), 220+ languages, threshold + exit-code support,
  SARIF output, Snyk shows no known vulnerabilities in any
  version. PMD CPD is the fallback (20+ years, BSD, signed
  releases) but needs a JVM. dryer (weeks old, broken exit
  codes) is out. CRAP — no tool passes cleanly: crap4j is
  abandoned (c. 2011); the living implementations are
  PHPUnit's (PHP only, still defaults to 30) and unclebob's
  crapper (0BSD, 7 languages, but weeks old AND violates
  kit rules — it installs missing tools into the measured
  project at run time, runs the project's tests itself, and
  writes a .venv and .metrics/ into the tree; a gate tool
  must never mutate what it measures). The metric itself
  was never empirically validated (Bergmann retrospective,
  2026): the 30 threshold was a self-described starting
  point, and Martin's own gated experiment showed agents
  gaming it by shredding functions (code +21–66%, function
  count more than doubled). CONSEQUENCE for this tier: CRAP
  ships as a reported metric + worst-offenders list feeding
  the review report (ns-24), NOT a hard gate; any future
  gate uses the conventional 30, never 8/10. If a CRAP
  number is needed before a compliant tool exists, compute
  it as glue from established parts (a complexity tool +
  the project's existing coverage report) — the formula is
  one line; do not adopt a self-installing tool to get it.
  RESOLVED (owner, 2026-11-29): CRAP-the-metric is demoted
  to a footnote. What this tier actually reports is the two
  ingredients separately — per-function complexity and
  per-function coverage — as an attention list in the ns-24
  report ("complex, under-tested functions this change
  touched, worst first"), sorted by complexity among the
  low-coverage functions. No composite score is computed or
  gated on; if one is ever wanted it is one line of glue
  over data the tier already has. Mechanism: complexity
  from Lizard (terryyin/lizard — since 2012, ~35 languages,
  per-function CCN, runs as a standalone script, which fits
  the kit's pinned-vendoring model; license file present
  but not machine-classified — confirm in the adoption
  spike; radon is the Python-only alternative); coverage
  from the project's OWN existing coverage report (LCOV /
  JaCoCo / Istanbul / go cover formats), joined to the
  function list by file + line range (name-matching across
  tools is the known fiddly part — crapper's README
  documents it — so line range is the join key). The kit
  builds only the parser/join glue, the same class as its
  gitleaks output parsing. No fork of crapper.
- [ ] ns-22 · PROPOSAL (logged 2026-11-29 at the owner's
  direction; NO build authorized): CodeRabbit provisioning.
  Provision ships (a) a `.coderabbit.yaml` with autofix /
  auto-apply off (comments-only behaviour — a hosted App's
  declared permissions cannot be narrowed by the installer,
  so behaviour + rulesets are the boundary), and (b) a
  setup checklist covering App install, repo selection, and
  the training-terms disclosure: CodeRabbit's free tier is
  for PUBLIC repos, and its privacy policy states it uses
  open-source code to train its systems — the checklist
  says so in plain words before the user installs anything.
  Toggle scope: public repos only. FUTURE TO-DO inside this
  item (owner, 2026-11-29): instructions for setting
  CodeRabbit up on PRIVATE repos (paid), including a
  clearly disclosed CodeRabbit affiliate link as a way to
  support repo-kit — disclosure is part of the deliverable,
  not a footnote.
- [ ] ns-23 · PROPOSAL (logged 2026-11-29 at the owner's
  direction; NO build authorized): PR-Agent provisioning —
  the ai-review toggle's self-hosted arm. Provision writes
  a SHA-pinned workflow with the least-privilege
  permissions block (`contents: read, pull-requests: write,
  issues: write` — pushing code is impossible under that
  token regardless of model behaviour) plus a config
  template. Model provider options (owner, 2026-11-29):
  OpenRouter (incl. its zero-data-retention routing), any
  OpenAI-compatible gateway, or direct APIs for the three
  main providers (Anthropic, OpenAI, Google). Scopes:
  `off | ci | local` (local = pre-push advisory run).
  Advisory-only by default — never a required status check
  unless the repo owner promotes it. Comment triggers
  restricted to users with repo write access; repo config
  treated as untrusted input.
- [ ] ns-24 · PROPOSAL (logged 2026-11-29, arising from the
  owner's one-stop-shop direction for the kit; NO build
  authorized): the commit/PR review report — repo-kit's
  review surface. One generated report per push/PR,
  delivered where the owner already looks (PR comment /
  check summary + pre-push terminal output), with sections:
  gate verdicts; an attention list (findings ranked by the
  rubric arithmetic — severity × reproducibility-style
  axes — risk-path touches from the ns-20 table, metric
  deltas from ns-21); a structural delta (module dependency
  changes and direction violations where an established
  tool exists for the language — dependency-cruiser /
  import-linter class, adopted as dependencies, not built);
  the decisions-log excerpt for the change; and the
  verification stamp (ns-25). The interactive UML explorer
  (uml-viewer class) stays a personal/framework tool; the
  report is its deterministic, per-change shadow. Design
  rule from the owner: a surface he must remember to visit
  will be ignored — the report goes to the PR, not a
  dashboard.
- [ ] ns-25 · PROPOSAL (logged 2026-11-29 at the owner's
  direction; NO build authorized): the verification stamp.
  A structured record per commit/PR, produced BY THE GATE
  (running from the pinned tooling checkout — never by the
  contributor's environment, or the stamp is forgeable):
  commit SHA, mode, tool pins/versions, every check that
  ran with its result, every skip WITH its reason, and an
  explicit "no verification ran" state. Lives in the ns-24
  report and as a check-run summary; in agent mode it is
  the evidence section of the return-path package. Model:
  the Claude Code team's per-commit verification log,
  including logging the cases where nothing ran.
- [ ] ns-26 · PROPOSAL (logged 2026-11-29 at the owner's
  direction; NO build authorized): the orchestration tier,
  plus three universal-tool spike candidates. (a) The tier:
  a gate slot that runs whatever the REPO ITSELF declares —
  its format-check, its linter, its build, its test command
  — read from the repo's own configuration (package
  scripts, Makefile targets, or one line in the kit's
  config). The kit imposes no formatter or linter of its
  own (per-language, opinionated, and a kit-chosen one
  violates the swappable-components and
  personal-mode-never-harder rules); the gap it closes is
  that the current tiers check ABOUT the code while the
  project's own test suite — the highest-value deterministic
  check — only runs later in CI. (b) Spike candidates, each
  single-binary and genuinely universal: OSV-Scanner
  (Google; dependency vulnerabilities — the largest
  uncovered risk class in the kit today); hadolint (fires
  only when a repo has Dockerfiles — applicability by
  path); typos (crate-ci; cheap, catches wrong identifiers
  agents plausibly generate). (c) Trivy disposition
  (owner asked, 2026-11-29): NOT alongside OSV-Scanner for
  dependency vulnerabilities (duplicate findings, two
  databases to keep current). Trivy is the candidate only
  for a possible future container-image / IaC-misconfig
  tier, and then under tightened conditions given its
  March 2026 supply-chain compromise (attackers stole a
  release token via a workflow misconfiguration, an
  incomplete credential rotation let them back in, and 76
  of 77 trivy-action tags plus a scanner release were
  poisoned with a credential stealer): binary only, pinned
  by version AND sha256 from a post-incident clean release,
  never consumed through its GitHub Action. The incident
  is also the standing case study for the kit's existing
  pin-by-checksum discipline.
- [ ] ns-27 · PROPOSAL (logged 2026-11-29 at the owner's
  direction, raised via the one-off dev review chat; NO
  build authorized): a plain-language front end for the
  review packet machinery, BEFORE that machinery is
  incorporated further into the kit. The current packet
  tool's commands assume git fluency; the default surface
  should not. Shape: (a) plain-language operations —
  "generate a review packet since the last review packet"
  and "since a specific commit," where picking the commit
  means a selector listing commits by headline, not hashes;
  (b) a "base review packet" concept as the anchor a
  since-last-packet range starts from; (c) size-aware
  two-tier packets — an index packet that always fits the
  character budget (commit list with headlines, per-commit
  stats, file tree, summaries) plus on-demand expansion,
  where the reviewer names files from the tree and receives
  them in full; the engine's budget machinery (total budget
  + per-file caps) already exists, so this is front end +
  packet structure, not new core logic; (d) the
  deterministic/agent split stays visible in the output —
  commit list, stats, tree, and file selection are
  deterministic, summaries are agent work, and the packet
  says which step produced what; (e) `--base` / `--reset`
  remain available underneath as the power-user path over
  the same engine and the same endpoint stack. Sequencing
  note (owner): this cleanup lands before the packet
  machinery is built into the kit any further.
- [ ] ns-28 · PROPOSAL (logged 2026-11-29 at the owner's
  direction, raised via the one-off dev review chat; NO
  build authorized): a generated codebase map in the kit's
  remit — a file tree plus a per-folder function/class/
  export map, regenerated on every commit and committed
  into a dev-resources folder in the repo (excluded from
  builds, the way tests live in a repo without being part
  of the build), so any agent or human opening the repo
  finds a current map of what already exists and reuses it
  instead of reinventing it. Reference implementation:
  ponytail-map.js (DietrichGebert/ponytail) — a single
  dependency-free script listing top-level functions,
  classes, and exports per folder within a character
  budget, shared code first. Placement reasoning (owner,
  overruling an initial devbox recommendation): devbox is
  one container/sandbox for specific agentic development,
  but many agentic scenarios cannot use it (agentic IDEs
  that can't mount containers, online coding agents,
  Claude Code in other setups) — a map that lives in
  devbox exists only for devbox runs, while a map that
  lives in the REPO, generated at commit time, reaches
  every agent and every human. The kit already owns this
  pattern (pinned deterministic generator + folder
  convention) without becoming an analyzer; devbox is a
  consumer, not the owner. Conditions: (1) freshness is
  mechanical — regeneration wired into the pre-push
  dispatcher or a pre-commit step that stages the map into
  the same commit — and the map carries the commit SHA it
  was generated from, so staleness is visible, never
  silent; (2) deterministic output — stable ordering, no
  wandering timestamps (lockfile behaviour: the map's diff
  moves only when the code does); (3) labeled approximate —
  ponytail-map is regex-based by its author's own
  admission; the map is a discovery aid ("does this exist,
  roughly where"), not ground truth, and agents verify
  against source; (4) it composes with ns-27 rather than
  competing — the packet is a point-in-time, diff-scoped
  review artifact, the map is standing navigation
  infrastructure, and the size-aware index packet consumes
  the standing tree. Owner's history note: this revives his
  pre-packet workflow of auto-generating a file tree on
  every commit for reviewers (full-text export for small
  projects, tree-first for large ones), which also lived
  in the repo.
  CLARIFICATION — TWO MAPS, NOT ONE (owner, 2026-12-06,
  via the devbox chat; logged there as ns-29, a
  research/design item with no build authorized; the
  owner flags it sooner-rather-than-later because it
  affects nearly every project): the proposal above is
  map 1, the PROJECT ARCHITECTURE MAP — what the project
  is: components, structure, how the pieces relate (with
  ns-31's ruled comprehension layer: structure plus
  changes since last review highlighted). Map 2 is new:
  a DOCS / PROVENANCE MAP — where the project's
  KNOWLEDGE lives: a linked tree or index of the
  planning docs, research spikes, tests, and raw inputs,
  showing what is stored where and what each derived
  artifact was built from. Provenance is first-class:
  raw inputs (e.g. historic ChatGPT conversation logs,
  stored raw) visibly linked to the decisions and plans
  derived from them — what is sourced from where, and
  how to reach it. SCOPE: not software-only — strategy
  and research projects need it at least as much (the
  owner's exhibit: the trading-strategy research
  project, where spikes, tests, and research accumulated
  until nothing was findable except by asking Muse);
  the motivating pain includes the state-drift problem
  behind ns-34 (state docs lagging reality, completed
  steps left unchecked). PURPOSES, in the owner's
  framing: (a) a human can find and understand the
  project's material without an agent intermediary;
  (b) agents on the same project navigate faster and
  cheaper — a repo/file tree measurably cuts the tokens
  an agent spends finding and editing the right files
  (spike pointer from the devbox side: Aider's
  repository map is a shipped implementation of this
  idea for code); (c) multiple agents share ONE map
  instead of each re-deriving the layout. HOME: the
  owner judges this lives primarily in repo-kit / the
  project-state system (hence this filing); devbox's
  stake is the agent-token-efficiency angle.
  SCOPING NOTE (Muse, recorded not ruled): map 1 is
  already v0.5 build item (6) under the ns-29 freeze;
  map 2 extends it. This filing authorizes NO build —
  whether the provenance map joins the v0.5 build or is
  designed during v0.5 and built after is the owner's
  call when the round reaches item (6), and the design
  must say how map 2 relates to project-state's
  existing surfaces (activity log, ADRs, the dashboard
  index) rather than duplicating them.
  REFINEMENT (owner, 2026-12-06, via the devbox
  chat): the family may be THREE artifacts, not two —
  (a) a CODEBASE map (code files only; the direct
  Aider repository-map analogue — this is ns-28's
  original generated artifact above), (b) the PROJECT
  ARCHITECTURE map (components and relations; ns-31's
  comprehension layer), (c) the KNOWLEDGE/PROVENANCE
  map (today's map 2). Separate is fine if they need
  to be separate; unified is great if they can be one
  thing. Unify-vs-split is a SPIKE question, not
  decided, and joins the item-(6) design work.
  DESIGN SPIKE RESULT (2026-12-07; research only,
  no build authorized): HYBRID — shared discovery
  machinery, THREE SEPARATE artifacts, ONE front
  door (Compass / project-state dashboard),
  reciprocal links, and three SEPARATE freshness
  labels, never blended. (a) Codebase map: as
  built, unchanged in scope. (b) Architecture map:
  a separate generated view over mechanical code
  evidence + ONE human-authored architecture
  source + a review baseline; two clocks shown
  separately (structural base commit; narrative
  last-reviewed). Execution order is human-authored
  content the generator indexes and overlays with
  entry-point/call evidence — never inferred from
  imports. (c) Provenance map: a separate
  PROJECT-STATE generated view (alongside STATE.md
  / dashboard), an index over the authoritative
  planning_docs registry + explicit provenance
  edges recorded at write time + a generated corpus
  inventory; it must NOT restate status, copy ADRs,
  or infer derivation from folder archaeology
  (project-state's "never derive the reads" rules).
  Unknown provenance shows as unknown. Evidence:
  Aider's map is NOT a tree — tree-sitter
  definitions+references, graph-ranked, token-budget
  fitted, session-personalized; repo-kit's map is a
  different shape (committed deterministic
  inventory) and the spike recommends NO retrofit
  of personalization. Spec Kit covers feature
  intent/design/execution only — not runbooks,
  research, raw inputs, ADRs, or layered
  instructions. Layered instructions are a designed
  pattern (Codex, Claude Code, Copilot all resolve
  root→directory hierarchies) and NO tool provides a
  durable cross-tool index of them — a real dev-repo
  role for the provenance map. Owner hypotheses:
  H1 (provenance mainly for non-dev) PARTLY —
  the B&B package (126 files, derivation chains,
  8 registered docs) is the strongest first case,
  but not a scoping rule; H2 (layered knowledge
  creates a separate need) STRONGLY supported;
  H3 (working definitions) PARTLY — codebase map
  is more than a tree; execution order is not
  mechanically generatable. CONDITION on the
  hybrid: without one front door + one regeneration
  path, three artifacts worsen the findability they
  exist to fix — the fallback is one generated
  atlas with separately-sourced, separately-labeled
  sections. Post-v0.5 design direction; builds
  wait for the owner's word.
- [ ] ns-29 · v0.5 ROUND — FROZEN SCOPE (owner-approved
  2026-11-30, after reviewing the skipped-steps list in
  full). The round's build list is fixed; new ideas are
  logged as proposals as they arrive but do NOT enter a
  build list until the next round opens. Devbox follows
  this round. Sequencing: the v0.4.8 primary-reviewer
  packet goes out first (on the owner's word, once the
  v0.4.8 tag sits on the merge commit), so the round builds
  on reviewed ground. BUILD LIST: (1) ns-26(a) orchestration
  tier — run the repo's own declared format-check / lint /
  build / test; (2) ns-26(b) OSV-Scanner dependency-
  vulnerability tier; (3) jscpd duplication (spike settled,
  report-first); (4) ns-21 as resolved — Lizard complexity +
  coverage-report join as an attention list, WITH diff
  coverage (diff-cover) as the change-scoped form of the
  coverage leg; (5) ns-24 review report + ns-25 verification
  stamp, including the report's two enrichments (a
  blast-radius note from the import graph — "this change
  touches a file N modules import" — and a PR-size signal);
  (6) ns-28 codebase map, including the per-folder
  dependency-sketch extension in the same dev-resources
  output; (7) ns-27 packet UX cleanup; (8) ns-22 CodeRabbit
  config + setup checklist. Plus one verification, not a
  build: confirm zizmor's unpinned-actions audit is enabled
  in the kit's config (the Trivy-incident lesson —
  tag-referenced Actions are the hole). NAMED DEFERRALS
  (skipped by this freeze, in the owner's reviewed order of
  consequence): ns-18 SAST / regression detectors (first
  item of the next round; the kit has no code-structure
  scanning until then); hadolint and typos (the other two
  ns-26 candidates); any Trivy image/IaC tier; ns-23
  PR-Agent (private repos have no provisioned AI reviewer
  until it lands); ns-20 risk table (approvals stay flat;
  conditional check-skipping waits with it); ns-19
  self-modification flag (the escalation flag only — the
  underlying agent-mode protections already exist); mutation
  scoring (coverage's assert-blindness stays unpatched);
  invariants automation (manual harvest remains possible
  anytime; no format/mining/checking ships). dec-1 stays
  open and resurfaces at devbox's per-instance setup step.
  OPENING ADDITION (owner-ruled 2026-12-06, on Muse's
  recommendation): the round opens with a named PREFACE,
  folded in rather than shipped as a separate small PR —
  (a) the staging riders: RELEASING.md,
  scripts/start-release.sh, scripts/finish-release.sh,
  the ADR-007 final-newline fix, and the PLAN records
  accumulated since the v0.4.9 patch (ns-35 decided,
  ns-36/ns-37/ns-38 logged); (b) four canonical-20
  residue items, each dispositioned against the owner's
  fix bar (fix what can otherwise become a security
  flaw, a bug for a real usage, or a significant
  performance problem): K — uninstall's _git_dir() uses
  --git-dir where install uses --git-common-dir, so
  uninstall misbehaves in linked worktrees (a real-usage
  bug; worktrees are a standard agent workflow) — FIX;
  M — the dashboard caller template's paths: filter
  omits state files it should rebuild on, so a
  consumer's dashboard silently goes stale (a shipped-
  template correctness bug) — FIX; O — cmd_init prints
  unconditional success even when hook installation was
  skipped or refused, telling the user they are
  protected when they are not (an honest-claims bug
  with a security edge) — FIX; D — the suite does not
  scrub ambient REPOKIT_* env at startup, the same
  ambient-env class that failed the v0.4.9 PR's first
  CI run via GITHUB_ACTIONS (a safety-net reliability
  bug, already observed biting) — FIX. The rest of the
  residue (B, C, G, I, J, L, N, Q=dec-1) stays
  post-v0.5 backlog: none of them meets the bar as a
  live flaw — they are evidence gaps, untested-surface
  notes, or open decisions, and stay visible in the
  canonical-20 record rather than being built on
  speculation.
  RE-SCOPE (owner, 2026-12-07): the DEFAULTS OFFER
  is pulled INTO this round from ns-36 (where it
  was first filed as a pack requirement the same
  day). At setup time, a user with no preferences
  is offered the standard formatting + linting +
  testing setup for their language(s) — "no
  preference? we install this; press N to skip" —
  as a new build item sequenced AFTER item (1)
  (the tier defines the declaration format the
  offer writes; the tier then runs what the offer
  declared). Design points ruled or recorded with
  the re-scope: (i) WHICH LANGUAGES — detect first
  from the repo's own markers (pyproject.toml,
  package.json, go.mod, Cargo.toml); ask only when
  the repo is empty/new, as a multi-select (real
  projects mix languages); a flag equivalent for
  every prompt, per the guided-setup standard; the
  choice is recorded in the repo's config and can
  be changed by re-running setup. (ii) WHAT'S
  OFFERED per language — the ecosystem's own
  standard: the mainstream formatter with vendor
  defaults (Black, Prettier, gofmt, rustfmt) and
  the linter with its recommended ruleset only
  (Ruff defaults, ESLint recommended, go vet,
  Clippy) — repo-kit adopts the language
  community's defaults and picks no rules of its
  own; tools pinned by version like every kit
  tool (ADR-002). v0.5 language set: Python,
  JavaScript/TypeScript, Go, Rust — the four with
  unambiguous standard tooling; more later.
  (iii) TESTS — no project tests can be written
  for the user, but four universal CATEGORIES ship
  as working example tests plus a testing-doc
  checklist: a smoke/startup test (it runs at
  all), a golden-path fixture test (one end-to-end
  run, known input → known output), an
  empty/edge-input test (graceful failure, no
  crash), and a regression slot (a named place +
  the convention: every fixed bug leaves a test).
  Deliberately NOT shipped: coverage targets,
  unit tests of user logic, fuzz/property setups.
  (iv) The tier's nothing-declared report (loud,
  plain) remains the seam: the report names the
  gap, the offer fills it. (v) RE-ASK RULE (owner,
  2026-12-07): the defaults offer is the exception
  to setup's usual ask-only-about-unset-steps —
  the language/defaults question is presented on
  EVERY run of the setup flow, current state shown
  (installed sets marked), because re-running
  setup is how a user changes it. Accepting is one
  keystroke; the install action is ADDITIVE ONLY —
  an already-installed set is never reinstalled or
  overwritten, a newly selected language's set is
  added alongside. (vi) HTML/CSS (owner,
  2026-12-07): added to the offer — nearly every
  project accumulates HTML files (dashboards,
  reports, templates) whether or not it is a web
  project. HTML is an add-on to any language set,
  not a peer language: offered in the same
  multi-select and auto-suggested when .html files
  are detected. FORMATTING ships in v0.5 via
  Prettier (already the JS set's tool; mainstream
  for HTML/CSS standalone). The HTML LINTER pick
  has no candidate as unambiguous as the other
  languages' — HTMLHint (most-used, lightly
  maintained) vs html-validate (actively
  maintained, more rigorous) — so it gets the
  standing tool-evaluation spike (history,
  reputation, CVEs) at build time, and the offer's
  HTML lint leg lands with whichever passes.
  DECLARATION FORMAT SETTLED (owner, 2026-12-07):
  the gate reads ONLY the repo-kit config file —
  `repo-kit.toml` at the repo root, four keys
  (format-check, lint, build, test) — at run time.
  Ecosystem places (package.json scripts, Makefile
  targets) are read ONCE at setup as the adoption
  source: setup writes POINTERS into the config
  (`test = "npm test"`), so the ecosystem file
  stays the real definition and the config is the
  single place the gate believes. Agent mode: the
  tier does not run repo-declared commands (already
  built that way). DRIFT (owner, 2026-12-07, his
  strengthening of the config-only ruling): the
  hobbyist will NOT remember to re-run setup, so
  the tier's report carries a drift NOTICE —
  detection only, never adoption, never a block —
  when ecosystem declarations exist that the
  config lacks. Adoption stays a deliberate act,
  made as small as possible: the notice offers a
  one-keypress adoption (an interactive prompt
  where a terminal is present — personal mode
  only; otherwise the notice prints the one short
  command), NOT a trip through the full setup
  interview; and after adopting, the user is
  offered an immediate RE-RUN of the newly adopted
  checks, so the push that just happened gets its
  complete scan without a dummy commit or waiting
  for the next push. (The re-run informs; it does
  not un-push — in personal mode a failure found
  this way is fixed forward, with CI as backstop
  where configured.) The notice + discovery ship
  with the tier's completion; the adoption prompt
  and re-run offer are part of the defaults-offer
  build, since adoption logic is offer logic.
  ITEM (1) COMPLETE (2026-12-07): the tier reads
  repo-kit.toml (dbef266) with the drift notice
  (c0d3807); suite 201/20/2 verified, the 20 being
  the known sandbox baseline.
  ADOPTION FLOW CORRECTED (owner, 2026-12-07 —
  supersedes the post-push framing above): the
  local gate is a PRE-push hook — when it runs,
  the push has NOT happened yet — so the adoption
  offer belongs INSIDE the hook run, before the
  push proceeds. Settled flow (personal mode, when
  a terminal is present): checks run; if the push
  is otherwise going to be allowed and drift was
  noticed, the hook asks "add it now? [y/N]" (via
  /dev/tty — the hook's stdin belongs to git); on
  yes it writes the adoption into repo-kit.toml
  and RE-RUNS the tier, and the push then proceeds
  (or stops, if the newly run checks fail — that
  is the point of scanning before the push). On
  no, the push continues exactly as it would have,
  with the notice in the report. Guards: no
  terminal (GUI/IDE pushes) → notice only, never a
  hang; push already blocked by another check →
  no prompt, the notice prints and the blocker is
  dealt with first; agent mode → no prompt ever
  (the tier does not run there anyway). The
  adoption writes the working-tree repo-kit.toml —
  it is not part of the push in progress; the
  report reminds the user to commit it. (Muse's
  earlier "the re-run does not un-push" caveat was
  wrong about when the hook runs; the owner caught
  it. The re-run offer as a post-push consolation
  is deleted from the design — pre-push adoption +
  rescan replaces it.)
  AGENT-MODE NOTICE (owner, 2026-12-07): the
  owner's development is mostly agentic, so a
  personal-mode-only notice would never reach
  him. In agent mode the tier therefore runs
  DETECTION ONLY: no declared commands execute,
  no prompt, no adoption offered to the agent —
  but drift IS detected and the notice IS emitted
  into the gate's output, worded for the owner
  (the remedy is the owner running setup) and
  marked as a surface-to-the-user item (ns-31
  digest/ledger class). Detection is read-only
  observation — it believes and executes nothing
  the agent wrote, so it does not breach ADR-001.
  The notice rides the gate's own output (which
  the harness captures), never the agent's
  discretion about what to include in its report.
  DEFAULTS OFFER BUILT (2026-12-07; commits
  aed11a2..3567f72): the offer lives in repo-kit
  setup (re-ask every run; scripted runs never
  chain), engine tools/defaults_offer.py, sets
  recorded as a marker comment in repo-kit.toml;
  per-language payloads under templates/defaults/,
  each verified green against the real pinned
  tools before freezing (pins of record: ruff
  0.17.6, pytest 9.2.0, prettier 3.10.2, eslint
  10.16.0, vitest 5.1.2). HTML linter spike:
  html-validate SHIPS over HTMLHint (maintenance
  + conformance rigor beat raw adoption for a
  gate tool; no CVEs found for either; evidence
  recorded in the engine). Adoption writes
  pointers via the tier's own detection; the
  pre-push prompt flow (tools/repo_adopt.py)
  implements the corrected pre-push design, with
  declines recorded as git config
  repokit.declined-adoptions (setup ignores
  declines per the re-ask rule; only the hook
  prompt respects them). Agent-mode detection
  runs as amended (surface-to-user lines, prefix
  `repo-checks: surface to user:`). Suite:
  section_defaults, 47 cases; verified locally
  with all new sections green — total counts
  wobble (238–249 pass / 17–23 fail) purely with
  which helper binaries are on PATH, every
  failure in the known sandbox hook-path family;
  CI remains the authoritative full run.
  Sandbox note: the git shim strips repokit.*
  config keys on read, so the decline round-trip
  is CI-genuine only (probed self-skip here).
  ITEM (4) BLOCKED — execution-risk flag (owner
  decision pending; recorded 2026-12-07): the
  Lizard downloads (1.17.10 sdist, then a FRESH
  1.26.1 wheel, both plain pip downloads from
  PyPI) were flagged by the environment's
  execution-risk check; the flagged artifacts may
  not be processed without the owner's explicit
  approval. The owner ruled the pip route over
  vendoring, gated on a spike — whose remote half
  is COMPLETE and clean: no CVEs in lizard itself
  (the NVD "lizard" hits are a different product,
  a C compression library); pygments' five
  advisories all fixed in the current release pip
  would install; pathspec zero advisories; license
  MIT in substance (vendoring would have been
  legal). No install-scoping exists (both deps
  are hard requirements; pygments is load-bearing
  at import). The builder's hypothesis that the
  flag fires on the pip mechanism generally was
  TESTED at the owner's direction and REFUTED:
  control downloads of six and certifi (same
  mechanism, same host, files.pythonhosted.org)
  completed with no flag. The flag is specific to
  the lizard artifacts; the cause is unknown.
  Owner's stated path: a different acquisition
  channel (GitHub source archive is the ranked
  alternative — exact version, author's repo,
  different mechanism) or more research; the
  design (complexity tier per ns-21) is complete
  and ready to build the moment acquisition is
  resolved. Items (5)–(8) do not depend on (4).
  CHANNEL TEST (owner-approved, 2026-12-07): the
  1.26.1 source archive from the author's GitHub
  (codeload.github.com) downloaded with NO flag —
  on the evidence, the flag follows the PyPI
  artifacts' packaging, not Lizard's content.
  The archive sits downloaded and unprocessed;
  processing it (extract, hash for the pin,
  install, run) awaits the owner's explicit
  approval, the channel having been established.
  OWNER RULING (2026-12-07, later): processing
  the GitHub archive is APPROVED for this build —
  but as an internal-testing measure ONLY. What
  SHIPS pins and installs lizard the normal way,
  via pip from PyPI like the kit's other pip
  dependencies; the owner does not want a
  permanent acquisition exception in the
  published product, and the PyPI artifacts are
  NOT permanently off-limits — the caution was
  specific to this build period. (The builder
  was steered mid-build: local test install from
  the GitHub archive; shipped manifest = pip pin
  of 1.26.1.) Research on the flag: no public
  discussion of lizard's PyPI artifacts being
  flagged was found; ReversingLabs' public scan
  of the lizard wheel rates it SAFE (no
  vulnerabilities, no malware). Working
  hypothesis, unverified: a name-keyed check
  conflating this package with the unrelated C
  compression library also named "lizard" (which
  carries real CVEs) — consistent with the GitHub
  archive (author-namespaced) escaping the flag.
  ITEM (4) BUILT (2026-12-07; four commits on
  638ab5a): tools/complexity_check.py +
  tools/checks/80-complexity.sh, tier `complexity`.
  Shipped pin is pip per the ruling (dependencies
  .txt: lizard | pip | 1.26.1; check_pins extended
  to the inline pip copies); the local test
  install came from the approved GitHub archive
  (sha256 83a629d0…a6, recorded here only, not
  shipped). Spike questions settled empirically:
  pygments IS load-bearing at import for any use
  (no subset install exists); installed footprint
  ≈11.7 MB, ~81% pygments. Design as resolved:
  touched functions (range ∩ added lines, -U0) at
  the tip measured by lizard --csv on tip blobs;
  coverage union-merged from the working-tree
  report (LCOV / JaCoCo / Istanbul / Go cover);
  attention = CCN > 15 AND < 50% covered, worst
  first; unknown ≠ zero (gap-counted, never
  listed); diff-cover leg per file + aggregate;
  no composite score; report-first, tool errors
  fail closed, no-coverage = the loud gap line at
  exit 0. The agent-enforced inventory gains the
  first working-tree-input row: the report names
  every coverage file it consumed, on its face.
  Suite section_complexity 60/0/1 (probed skip);
  full suite 384/23/7 vs pre-task 324/23/6 —
  identical failure sets, zero regressions.
  ITEM (5) BUILT (2026-12-07; commits a2364c4…
  751de7b): tools/gate_report.py assembles the
  ns-24 report + ns-25 stamp for both feeders
  (dispatcher stdin records; ci_checks in-process).
  The stamp is assembled ONLY from the gate's own
  observations (dispatcher shell state; tiers'
  attention items ride dispatcher-created files in
  .git and can add report lines but never move a
  stamp field — suite-proven against a forged
  claim). All eight checks accounted per range —
  ran, or skipped WITH reason; all-skipped yields
  verification: "none" + a NO VERIFICATION RAN
  line. Header slots (intent / acceptance /
  decisions) come from the PR description in CI
  and print NOT PROVIDED locally — never
  fabricated. Decisions excerpt is mechanical
  (ADR titles + PLAN touch). Blast radius: Python
  + JS/TS importers counted over tip blobs,
  bounded, method on the face, Go/Rust honestly
  not counted. Size signal with thresholds printed
  beside it (small ≤5 files & ≤200 lines; medium
  ≤20 & ≤1000). CI leg appends the report to the
  check summary. section_report 42/42; full suite
  432/21/6 vs baseline 390/21/6, failure names
  byte-identical — zero regressions.
  COVERAGE WIRING — spike + OWNER RULING
  (2026-12-07): the owner asked whether the kit
  ships a coverage GENERATOR; it does not (ns-21
  consumes the project's own report by design),
  which leaves defaults-created repos with no
  report and every function "unknown". Spike
  (standing evaluation rule; primary sources):
  Python — pytest-cov on coverage.py, test command
  `python3 -m pytest --cov= --cov-report=
  lcov:lcov.info` (one historical Snyk item, ID
  unidentified, not affecting current versions);
  JS/TS — @vitest/coverage-v8 pinned in lockstep
  with Vitest (5.1.2), emitting coverage-final.json
  + lcov.info (an existing user test script needs
  a new additive rule to gain coverage); Go — no
  adoption, toolchain built-in: `go test
  -covermode=count -coverprofile=coverage.out
  ./...`; Rust — cargo-llvm-cov as a pinned,
  attested prebuilt binary, `cargo llvm-cov
  --lcov --output-path lcov.info` (needs the
  llvm-tools-preview component; tarpaulin rejected
  — no-data-on-failing-tests under its LLVM
  backend). Ordering verified: 50-repo-checks runs
  the declared tests before 80-complexity reads
  the tree, same push, even when tests fail.
  RULING: amend the defaults sets IN THIS ROUND —
  v0.5 ships with coverage wiring; the amendment
  builds after item (6), serialised on the tree.
  ITEM (6) BUILT (2026-12-07; eight commits on
  e59a340): tools/codebase_map.py + `repo-kit
  map` — the ns-28 codebase map (map (a) only) at
  dev-resources/codebase-map.md: committed-tree
  file tree, per-folder top-level symbols (Python
  + JS/TS), folder→folder dependency sketch
  reusing item (5)'s import resolution, 64 KiB
  budget with the skeleton always complete and
  symbol detail shed least-shared-first (cuts
  named on the face). Described-commit rule: the
  header stamps the newest commit whose diff
  touched anything other than the map itself, so
  generate → commit → regenerate is a no-op and
  any later code commit makes staleness visible;
  the review report carries the staleness note
  (advisory only — no ninth check; the stamp
  still accounts exactly eight, suite-pinned).
  Missing map = silence. section_map 30/30; full
  suite 462/21/6 vs baseline 432/21/6, failure
  lists byte-identical — zero regressions.
  MAP CI REFRESH — OWNER-RULED AMENDMENT
  (2026-12-07; builds after the coverage
  amendment): the owner objected that `repo-kit
  map` as a manual step contradicts the 80/20
  promise — anything the user must remember to
  run will lag. Ruled: the provisioned CI
  regenerates the map on pull requests and on
  pushes to main and commits it back, path-
  restricted to dev-resources/codebase-map.md
  (the job fails if regeneration would touch
  anything else), authored by the CI bot,
  converging in one pass (its own commit leaves
  the map fresh, so the re-run no-ops). The
  manual command stays as an override nobody has
  to remember; the pre-push staleness note stays
  as the local signal. (A pre-push hook cannot
  add to the push it guards — the commits are
  sealed — and a pre-commit hook was weighed and
  set aside: no such hook exists in the kit, and
  it would fire on every WIP commit.) The
  reviewed-head caveat is accepted knowingly: a
  PR head can gain a bot commit touching only the
  map file, the autofix-bot pattern; the stamp
  chain is unaffected (the map is content the
  gate checks, not machinery it trusts, and the
  final head gets its own stamp). Edge case the
  owner raised and dispositioned as a non-issue
  in the same ruling: local unpushed commits +
  a mid-feature agent handoff — CI cannot reach
  unpushed work, but the map names its described
  commit on its face, so the handoff delta is
  exactly `git log <stamp>..HEAD`; staleness is
  bounded and visible by design, never silent.
  COVERAGE WIRING BUILT (2026-12-07; commits
  09c4f45, 82fcaf4, 2e335aa): Python gains the
  pytest-cov==7.1.0 pin and the coverage test
  piece; JS/TS gains @vitest/coverage-v8@5.1.2
  (lockstep) and the coverage test script; Go's
  piece gains -covermode=count -coverprofile;
  Rust gains cargo-llvm-cov 0.9.4 as a pinned
  binary (hashes computed from the official
  release archives; amd64 binary run-verified)
  and the llvm-cov test piece, with the
  llvm-tools-preview requirement stated in the
  closing. CORRECTION to the spike spec, caught
  by live verification: the Python piece ships
  BARE `--cov`, not `--cov=` — on pytest-cov
  7.1.0 the empty-value form is read as a module
  name, collects nothing, and writes NO report;
  bare --cov is safe in this piece (never last,
  never followed by a positional). Precedent
  calls: a user-authored test script/config is
  never rewritten (the closing names the exact
  command + pin to add by hand); the offer's OWN
  previously installed commands upgrade in place
  by exact-match provenance (marker + exact
  legacy segment), idempotently. Verified live:
  Python end-to-end (setup → test run → lcov.info
  → the complexity tier flips from NO COVERAGE
  DATA to a measured attention entry) and JS
  (both report files land); Go/Rust by
  construction (no toolchains in the sandbox).
  TESTING.md gained the coverage section —
  a report, not a target. Suite 503/21/6 vs
  baseline 462/21/6, failures byte-identical —
  zero regressions; all pins agree.
  MAP CI REFRESH BUILT (2026-12-07; seven
  commits, f4ab7d2 → 3674797): tools/
  map_refresh.py (regenerate → whole-tree audit →
  stage the map alone → re-verify the staged set
  is exactly the map → bot-authored commit →
  push; exits 0 current/refreshed/not-adopted,
  1 loud failure, 2 cannot generate, 3 push
  refused) + a map-refresh job in BOTH the
  provisioned templates/workflows/gate.yml and
  this repo's self-gate.yml (step-identical).
  Only the refresh job carries contents: write
  (job-scoped; the file's default stays read and
  the gate job re-states read explicitly); the
  generator runs from the pinned tooling checkout
  (persist-credentials: false), never from code
  the change supplies; check_pins now verifies
  both jobs' tooling refs. Fork PRs skip with a
  notice; a refused push becomes a notice, not a
  red check; the job is in no required-check set
  and the stamp still accounts eight. Bootstrap
  honesty: until a release ships map_refresh.py,
  both jobs detect its absence at the pinned ref
  and skip with a notice. Adoption stays
  deliberate — a map-less repo gets a note, never
  a surprise map. Verified locally against a
  scratch clone + bare remote (stale → one
  map-only bot commit; convergence; dirty-tree
  aborts naming the path; refused push exit 3).
  Flagged for the zizmor verification: both jobs
  carry a zizmor ignore[artipacked] on the
  checkout step (credentials must persist to
  push); unverifiable in this sandbox. Suite
  528/21/6 vs baseline 503/21/6, byte-identical
  failures — zero regressions.
  ITEM (7) BUILT (2026-12-07; commits c1aacdb,
  311a461, ff8a9c1 + map refresh b0d135d): the
  ns-27 front end, built into tools/
  review_packet.py over the untouched engine
  (assemble()/resolve_base() byte-identical;
  --base/--history/--rollback/--reset power path
  preserved, existing packet cases untouched).
  Surface: `repo-kit packet` (since the base
  review packet), --list-commits (numbered by
  headline + date + stat, no hashes), --pick
  (tty selector), --from N|REF (its scriptable
  equivalent), --show-base/--set-base (the base
  surfaced by headline, with when/how it was
  set; the stack stays in .git, cap 10),
  --index/--full (tier control), --expand
  PATH... (full texts on demand; never advances
  the stack), --summaries FILE (the one agent-
  content injection point, labeled with its
  source on the packet's face). No base ever set
  = a plain-language refusal (exit 2, remedies
  named, nothing written) — never a silent
  wrong range. Two-tier packets: when the
  classic packet cannot fit the budget, the
  front-end path emits the INDEX packet instead
  (deterministic elision, fit notes charged
  against the budget, always fits; expansion
  delivers named files whole, never cut
  mid-file); an explicit --base never switches
  shape unasked. Provenance is on the face:
  deterministic sections vs agent-produced
  summaries, labeled. --reset now writes an
  empty stack rather than deleting the state
  file (existence distinguishes "cleared" from
  "never set"). section_packetux 44/44; full
  suite 572/21/6 vs baseline 528/21/6, failures
  identical — zero regressions.
  ITEM (8) BUILT + ZIZMOR VERIFICATION
  (2026-12-07; commits 854533b…7839976):
  `repo-kit init --coderabbit` seeds
  templates/coderabbit.yaml (comments-only
  against CodeRabbit's official schema v2: all
  five writing finishing touches off, auto-
  approvals off, knowledge_base.opt_out: true)
  and templates/CODERABBIT-SETUP.md — the
  training-terms disclosure BEFORE any install
  step, the capability truth (a hosted App's
  permissions cannot be narrowed; comments-only
  is behaviour), the public free path, the
  private paid path, and the affiliate slot as
  an honest placeholder (AFFILIATE-LINK-NOT-SET;
  no URL fabricated) with its disclosure
  wording. Visibility scope: known-private
  repos are refused the config (checklist still
  seeds); unknown visibility seeds under a loud
  warning — the limit stated, not papered over.
  Suite guards pin the disclosure wording.
  ZIZMOR: the pinned 1.11.0 binary was
  hash-verified and RUN (strongest form): the
  kit has no zizmor config file and passes no
  audit filtering; the unpinned-uses audit ran
  and is LIVE (scratch tag-pinned and unpinned
  actions flagged High; full-SHA pin clean) at
  zizmor's own default policy (ref-pin for
  actions/*, hash-pin for the rest — the honest
  claim is "enabled at the default policy").
  The kit's workflows pass rc 0; the two
  artipacked ignores (map-refresh checkouts)
  are correctly scoped — deleting one yields
  exactly one finding at that step — and do not
  touch unpinned-uses. ROUND STATUS: the v0.5
  build list is COMPLETE — items (1)–(8), the
  re-scoped defaults offer, the coverage-wiring
  and map-CI-refresh amendments, and the zizmor
  verification. Close-out: VERSION 0.5.0,
  ADR-009 (declaration format + defaults
  offer), ADR-010 (map CI write-back). Full
  suite at close-out: 603/21/6 in the sandbox
  (failures the known hook-path family;
  CI-genuine on the owner's run). PACKET SENT
  (2026-12-07): packet-20261207-165904-
  e6415b2-to-fa6aa3e.md (886,062 chars, complete
  — a first pass at a 200k budget truncated and
  was regenerated uncapped), delivered to the
  primary reviewer (clean-room review chat) in
  20 parts under the packet-send protocol, with
  the owner's note that feedback returns
  directly to the builder under the ns-30
  close-the-loop trial. Feedback handling per
  the standing disposition process + the
  v0.5-primary exception. REVIEW RETURNED
  (2026-12-07): verdict NEEDS FIXES — the build
  called the strongest round yet, but one
  blocker + three majors + four minors.
  Disposition at review/feedback/2026-12-07-
  v050-disposition-primary.md; every finding
  verified against the tree before fixing.
  Blocker: check_pins failed at head — the
  parent's close-out bumped VERSION without
  the paired pin bump (RELEASING.md step 1).
  FIX PASS BUILT (2026-12-07; commits 1d12ff0,
  9a8ad3a, ca9e737, 6e31d82, e6149e4, f42e311,
  ef22c4a, 6090114): all seven pin copies at
  v0.5.0, check_pins exits 0; g.txt deleted;
  this-prs-gate gained the osv-scanner install
  (and lost its verified-unused cargo-llvm-cov
  install); the defaults-offer abort wording
  made true (declines persist immediately, the
  abort now says so); final newlines added +
  a suite guard over adr/*.json and tool
  configs (the ADR template needed the same
  one-byte fix); the map header gained the
  extension-less-scripts caveat; start-
  release.sh's confirmation read guarded
  against EOF; the map regenerated last,
  describing the fix head. Suite 608/21/7 vs
  baseline 601/23/6 — the two extra baseline
  failures were the pins cases failing on the
  bug itself; zero regressions. Next: the fix
  packet (fa6aa3e..fix-head) to the reviewer;
  CI logs (reviewer Q3) file when the owner's
  applied PR run produces them, per ns-17.
  CONFIRMATION RETURNED (2026-12-07): SAFE TO
  MERGE — all eight findings verified fixed in
  code. Two residuals, neither blocking: (1)
  templates/adr/ADR-000-template.json lacked
  the newline and sat outside the guard —
  CHECKED AND FIXED same day (aa8b234; the
  guard now covers templates/adr/*.json;
  suite 608/21/7, pins section green). (2)
  The map-stamp rule counts docs-only commits
  as stamp-moving though the map's content is
  unchanged: ACCEPTED for v0.5 (CI refresh
  converges it post-merge; the staleness note
  is advisory); whether docs-only commits
  should be exempt is an open micro-question,
  not silently changed. The round is
  reviewer-clean; what remains is the owner's
  apply -> PR -> tag flow and filing the CI
  logs.
  ITEM (2) BUILT (2026-12-07; commits
  fb5b6ff..a442626): the OSV-Scanner tier.
  osv-scanner 2.7.1 pinned in tools/dependencies.txt
  (both arch checksums verified against the
  release's published SHA256SUMS). The tier scans
  the lockfiles in the range tip's tree (not just
  touched ones) with --no-resolve (deterministic:
  grades the pinned state, not deps.dev's current
  resolution). LEDGER (precedent call, flagged by
  the builder): the record did not settle blocking
  vs advisory — findings FAIL the check, following
  the gitleaks hard-tier precedent for security
  findings; scanner errors fail closed. Agent
  mode: supervisor config only (repo-side
  osv-scanner.toml never extracted; suppressions
  live supervisor-side, mirroring gitleaks);
  personal mode honours the author's own ignores;
  missing binary is a coverage gap in personal
  mode and fails closed in agent mode when
  lockfiles exist. Local tier only (item (1)'s
  precedent) — whether OSV also runs as a CI
  backstop is an open follow-up for the
  reviewer/owner. Suite: section_osv green;
  full suite 284/23/5 verified, failures
  identical case-for-case to a pre-build worktree
  run in the same environment (zero regressions).
  ITEM (3) BUILT (2026-12-07; commits
  3fe16cc..08a1c97): the jscpd duplication tier,
  report-first as frozen. jscpd 5.4.3 pinned
  (checksums from the release's own checksums.txt,
  verified). Scope: the range tip's code files
  (source-code formats only — the tool also
  tokenizes Markdown/JSON/YAML etc.; those are
  excluded in v0.5, documented in the engine).
  Findings never stop the push in v0.5 and the
  report says so in words; scanner ERRORS fail
  the tier (OSV precedent — report-first governs
  findings, not the scanner's health). Agent
  mode: supervisor config only (tools/jscpd.json,
  ships empty); personal mode applies the
  author's committed .jscpd.json. Suite:
  section_duplication green; full suite 324/23/6
  verified, failure set identical case-for-case
  to the pre-build worktree (zero regressions).
  ROUND EXECUTION DIRECTIVE (owner, 2026-12-07):
  Muse runs the rest of this round autonomously
  — build items in order, verifying each — and
  asks the owner only for DECISIONS. When the
  round is fully built, Muse generates the
  review packet and sends it to the primary
  reviewer (the clean-room review chat) under the
  standing packet protocol, with one added note:
  the reviewer is asked to send its feedback back
  to the builder (this chat), not via the owner.
  This is the ns-30 close-the-loop workflow run
  live for the first time: reviewer clarification
  and evidence requests (files, logs, results)
  are answered by the builder directly when they
  need no owner decision; feedback is
  dispositioned under the standing process, items
  needing no decision are acted on and iterated,
  and decisions — only decisions — surface to the
  owner. If the reviewer declines to return
  feedback directly, the owner will redirect it;
  the builder does not chase it.
  PREFACE BUILT (2026-12-06): all four fixes landed in
  staging with suite cases, each discrimination-tested
  (case fails pre-fix, passes post-fix) — K in 47e5942,
  M in 06434a1, O in 4ad40d4, D in 1708ab5. Two
  follow-ups landed the same day: the item-M fix was
  applied to this repo's own self-dashboard caller too
  (it carried the identical filter), and the item-13
  suite case was flipped to assert ns-17 CLOSED (its
  closure had made the old unticked assertion stale).
  Verified by a full local run: 116 passed / 20 failed
  (exactly the known sandbox hook-path baseline) /
  2 skipped, and a polluted-env run (REPOKIT_* set)
  identical to the clean run — item D proven. Findings
  recorded during the build: M's root cause was deeper
  than the diagnosis — render_dashboard.py also reads
  the entire git log (activity feed + cited-step
  state), which no paths list can express, so the fix
  REMOVES the filter rather than expanding it. Two
  flags for the owner, neither silently buried: (K) an
  override granted FROM a linked worktree lives in
  that worktree's private dir (its writer and reader
  deliberately use --git-dir), so a worktree-run
  uninstall now leaves it — the canonical main-worktree
  case is consistent; revisit only if worktree-granted
  overrides become a real flow. (O) init still exits 0
  on the refused/skipped paths — the item specified
  the report, not the exit contract; making refusal
  exit non-zero is the owner's call, unmade.
- [ ] ns-30 · PROPOSAL (logged 2026-12-01 at the owner's
  direction, cross-posted from the devbox chat — filed
  there as devbox step ns-24 plus six detailed design
  notes, commits 5cbb43d..4004a38 in the
  docker-container-setup project; NO build authorized):
  an optional, toggleable AGENTIC REVIEW module —
  automated multi-persona review of commits / branches /
  PRs. Repo-kit today has deterministic gates (artifact
  checks) + packet generation (evidence); this is the
  missing judgment layer, and review capacity is the
  owner's documented bottleneck. It is valuable rather
  than noise only if: (1) it ships after the manual
  non-Claude review lane (devbox ns-22 fast-track) proves
  the feedback is signal — automating noise amplifies
  noise; (2) the consolidator surfaces disagreement
  between personas instead of averaging it away;
  (3) triggers are PRs and branch pushes, not every
  commit; (4) toggleable per repo, defaults conservative.
  ARCHITECTURE — the privacy-class split drives
  everything. PUBLIC projects: packets + feedback may
  live in the project's own repo; review runs on hosted
  GitHub Actions (unlimited minutes on public repos;
  GitHub's terms fence hosted-runner use to activity
  related to that repo's own software project — review
  qualifies, unrelated tasks do not). PRIVATE projects:
  the settled shape is unchanged — one shared private
  review-packets repo (text only) + a self-hosted runner
  on the owner's always-on box (VPS now, home-lab server
  later). Runner mechanics: HTTPS long poll (connection
  held open ~50s, renewed immediately) — push-like
  latency in seconds, negligible idle cost; the runner
  is a host-level dispatcher and NEVER runs inside the
  dev-review container; a job may start a review
  container per run. Per-project declarative config in
  the packets location (no commands, no keys in config):
  privacy class, trigger mode (auto / manual / off),
  reviewer set (persona + harness + model), event tiers
  (branch push = workhorse model; PR = frontier model),
  batch window for scarce-quota lanes, consolidator
  on/off + model. Persona DEFINITIONS live once in a
  shared library folder (the Codebuff .agents pattern
  validates this shape). The consolidator PROPOSES one
  consolidated draft; the owner DISPOSES (standing rule:
  feedback is not a mandate; disposition before
  changes). HARDENING (the core of the design, from the
  owner's blast-radius concern): GitHub has NO
  folder-level permissions for ANY credential (PAT,
  GITHUB_TOKEN, GitHub App) — contents permission is
  repo-wide; folder scoping is impossible by credential,
  do not design as if it exists. COMMENTS-ONLY DELIVERY
  for the PR tier: grant pull-requests:write +
  issues:write WITHOUT contents:write, so the review
  system cannot change any file (this is exactly how
  PR-Agent delivers feedback). Packets are committed
  through the normal development path (packet generation
  is near-deterministic in review_packet.py; supplements
  are the only agent-written part and travel as ordinary
  dev commits) — the review system itself never holds
  contents:write. TWO-JOB PRIVILEGE SPLIT in CI: Job 1
  (review) = contents:read + model API key only, emits
  feedback as text/artifact, holds NO write credential;
  Job 2 (publish) = no model, no LLM, dumb plumbing
  holding only the write/comment credential. MANDATORY
  SCAN BEFORE PUBLISHING: Job 2 must run secret/security
  scanning over the feedback text before posting or
  committing it — the threat is a booby-trapped packet
  (realistically a stranger's PR diff on a public repo)
  instructing the reviewing agent to print its
  environment; without the scan the dumb publisher would
  publish model keys into a public repo/comment, and a
  comment on a public repo is publication (leaked keys
  are scraped within minutes). Residual risks after all
  hardening: garbage/misleading comments (bounded by the
  disposition rule) and model-spend burn. For private
  projects the shared-repo + runner shape remains
  strictly safer. GITHUB APP vs PAT (feeds dec-1
  directly): an App installs only on selected repos
  (tokens cannot reach others), permissions are
  fine-grained per resource type, installation tokens
  live 1 hour and can be narrowed at mint time (subset
  of repos/permissions), actions/create-github-app-token
  mints inside a workflow and revokes at job end, the
  App acts as its own bot identity (no seat, survives
  personnel changes, higher rate limits) — this is how
  Qodo Merge ships. Residual: the App private key is the
  crown-jewel CI secret; a live token still holds
  repo-wide contents write if granted. For the product
  (other users installing repo-kit) the App is the right
  shape; for the owner personally, a fine-grained PAT
  scoped to selected repos gets most of the benefit.
  DEC-1 SETUP SHAPE (design record, 2026-12-08; NOT a
  build authorization): dec-1 is RESOLVED (owner,
  2026-12-08) — GitHub projects use a GitHub App as
  the agent identity, for the owner as for the
  product; the fine-grained-PAT personal alternative
  above is superseded for the owner's own use. How
  the App gets set up: a GitHub App cannot ship
  inside a repo — it is registered by the account
  owner on GitHub — so repo-kit setup uses the
  GitHub App Manifest flow: setup generates the
  manifest with the exact permission sets, the owner
  performs the create/install clicks (only the
  account owner can), setup receives the credentials
  back and hands the private key to the devbox
  supervisor's keeping, never to the agents. This is
  the CodeRabbit-shaped install moment, except the
  App is the user's own — no vendor service sits in
  the loop. The devbox supervisor is the minter: it
  holds the App key(s) and mints 1-hour installation
  tokens per agent session, narrowed at mint time to
  the role's subset (panel: read-only; reviewer:
  comments; builder: contents + PR write) and to the
  session's repo. Agents only ever hold a minted
  token. OPEN SUB-QUESTION (builder recommendation,
  NOT ruled): two Apps — a comments-only Reviewer App
  whose registration never includes contents write,
  plus a Builder App — vs one App narrowed at mint
  time. Recommendation: two. The reviewer/publisher
  side faces untrusted content (the prompt-injection
  surface recorded above), so its credential should
  be incapable of pushing code by construction, not
  by minting policy; and the two keys live in
  different environments (reviewer minting in CI,
  builder minting in devbox). Awaiting owner
  confirmation. The ruling itself lands as
  ADR-012 (agent machine identity); dec-1 was
  removed from the open list in the same commit,
  per the ADR-FORMAT rule.
  PR-AGENT (checked against current sources 2026-12-01):
  open-source (Apache-2.0, orig. Qodo/CodiumAI, now
  community-owned, ~11.5k stars) PR reviewer —
  /describe /review /improve /ask, single model call over
  the PR diff, feedback as PR comments, runs in GitHub
  Actions with the user's own keys. RECOMMENDATION:
  adopt PR-Agent for the plain public-PR tier instead of
  rebuilding it. The repo-kit delta PR-Agent does NOT
  cover: pre-PR / commit-range / packet review (it only
  knows PRs), curated packet input (diff + supplements +
  project state + ADRs + prior dispositions),
  multi-persona reviewers on different models/harnesses
  incl. non-Claude lanes, the consolidator + disposition
  loop, privacy-class routing, quota batching, and the
  private runner path. PR-Agent carries the same
  prompt-injection surface (untrusted diffs +
  write-capable token). FREEBUFF (researched 2026-12-01,
  multiple independent binary probes): the freebuff CLI
  is interactive-TUI-only — no --print / --headless /
  --json, no positional prompt, only a login subcommand;
  the programmatic @codebuff/sdk requires a PAID
  Codebuff API key and does not accept the free
  device-OAuth token (open feature request
  CodebuffAI/freebuff#947). One instance per machine;
  session = one-hour wall-clock window. Consequences:
  automated Freebuff lanes are OFF the table; batching
  survives only as a MANUAL batched hour (queue the
  day's PRs, a human runs them). A TUI-typing "recipe"
  shim (fetch packet, paste prompt, let the agent post
  its own comment, detect completion by the comment
  appearing in the repo, comments-only token in its
  environment) was reassessed as an acceptable PERSONAL
  stopgap for public repos — but NOT shippable in
  repo-kit (fragile across versions, can stall on
  interactive prompts, and an unverified terms question:
  Freebuff is ad-supported and unattended use defeats
  the ad model). Codebuff's .agents custom-agent
  definitions DO exist (model + tools + instructions +
  spawnable agents, publishable to a store) — the
  persona-template pattern is validated, but in Freebuff
  those agents run interactively only. RETENTION FACT
  (checked in the staging copy): repo-kit has NO
  automatic packet pruning today — review_packet.py
  remembers endpoints, nothing deletes packets; the
  keep-newest-N behaviour the owner remembered is
  devbox's scan diagnostics (newest 30). Deleting
  packets from a public repo does NOT unpublish them
  (git history / clones / forks persist) — the
  generation-time pattern scan is the only real control;
  pruning is hygiene only. SCHEDULING: post-v0.5 by
  default (the ns-29 freeze rule keeps it out of the
  v0.5 build list); the owner endorses the direction and
  may pull it BEFORE further v0.5 work because it
  unblocks reviews for products currently on hold —
  that re-sequencing is his call, not made by this entry.
  AMENDMENT (owner-ruled 2026-12-01, via the devbox
  chat; devbox-side record: ns-24 + decision log, commit
  77346c7 in the docker-container-setup project). Three
  parts of the design above are SUPERSEDED, marked here
  rather than rewritten away:
  (1) ISSUE-ANCHORED PRE-PR REVIEW — feedback no longer
  needs a file home. For pre-PR review the system
  auto-opens an ISSUE as the review thread: one open
  review issue per branch, dedicated label (e.g.
  repokit:review), auto-closed when the PR opens or the
  branch is merged/abandoned. Trigger: a marker in a
  commit message (keyword/trailer), with manual
  fallbacks (workflow dispatch, opening/labelling an
  issue by hand). Personas + consolidator post feedback
  as comments on that issue; the issue doubles as the
  disposition thread. PR-tier feedback stays as PR
  comments, as already designed.
  (2) ONE SYSTEM, PUBLIC AND PRIVATE — the shared
  private review-packets repo is REMOVED from the
  repo-kit feature design (it appears in the
  ARCHITECTURE paragraph above; that part no longer
  holds). It existed for blast radius; comments-only
  delivery + the two-job split + mandatory
  scan-before-publishing largely solve that, and a
  shippable repo-kit feature cannot require users to
  maintain a second repo. Public vs private now differ
  ONLY in where the review runs (hosted GitHub Actions
  vs self-hosted runner / local devbox), not in where
  anything is stored. (The packets repo survives only
  as the owner's personal devbox ns-22 fast-track
  sandbox — outside repo-kit's scope; a runbook
  reconciliation on the devbox side is flagged there,
  not repo-kit's task.)
  (3) PACKETS GENERATED ON THE FLY — the review job
  generates the packet itself in CI from the
  branch/commit range the trigger names
  (review_packet.py is deterministic) and keeps it as
  an ephemeral run artifact. No packet storage, pruning,
  or leakage surface in this flow. (Packets committed
  through the normal dev path remain supported where a
  project wants them, but the review system doesn't
  depend on them.)
  (4) ISSUE-HYGIENE DEFAULTS: dedicated label, one
  issue per branch, auto-close on PR open. A config
  choice between per-branch issues and a single rolling
  review-queue issue may be offered; default is tidy.
  (5) UNCHANGED from the original entry: value case +
  four conditions, per-project declarative config,
  shared persona library, consolidator-proposes /
  owner-disposes, no folder-level permissions for any
  credential, comments-only credentials for the review
  system (never contents:write), two-job privilege
  split, mandatory secret/security scan of feedback
  before posting, PR-Agent adoption for the plain
  public-PR tier, Freebuff findings (no automated
  lanes; manual batched sessions; the deterministic
  session-prep command idea — gather tagged PRs across
  projects, build packets, order the queue — belongs
  to this design as a batch-prep tool and serves any
  manual frontier session).
  GITLAB TOKEN FINDINGS (new; feeds dec-1's GitLab
  half — private repos are expected to live on GitLab,
  where self-hosted runners consume no minutes):
  GitLab has NO GitHub-App equivalent (no installable
  app identity minting 1-hour tokens from a private
  key). CI_JOB_TOKEN: minted automatically per job,
  valid only while the job runs, revoked at job end —
  shorter-lived than the App's hour, with NO stored
  secret; reach governed by the project's job-token
  allowlist/permissions (Settings > CI/CD > Job token
  permissions). TO VERIFY at build time: its API
  endpoint coverage is a limited list — whether it can
  create issue/MR notes decides if the publisher job
  can use it directly. Project access tokens are the
  closest identity analog: creating one makes a
  dedicated bot user for that single project (no seat),
  acting as itself. GitLab scopes are coarser than
  GitHub's per-resource permissions, so comments-only
  is achieved by ROLE: a bot at Reporter role + api
  scope can create issues and comment but cannot push
  code. Token lifetimes are creator-set (up to ~a
  year; rotation API + expiry reminders exist) —
  hygiene is short expiry + rotation, weaker than
  1-hour tokens but acceptable for a comments-only
  identity. Private-side shape: review job reads via
  CI_JOB_TOKEN; publisher posts via the Reporter-role
  project bot (or CI_JOB_TOKEN if note permissions
  verify).
  RESOLUTION of the TO VERIFY above (2026-12-01,
  checked against GitLab's own CI job token
  documentation, current 19.4-era; devbox-side record:
  commit 7452a54 in the docker-container-setup
  project): CI_JOB_TOKEN CANNOT post feedback. Its
  Notes API access is GET-only (read merge-request
  notes); its Merge requests API access is GET-only;
  the Issues API is not available to it at all. It
  therefore cannot create the review issue and cannot
  create issue or MR comments. Its full-access APIs
  (Badges, Deployments, Environments, Packages, Release
  links, Releases) include no comment surface.
  Finer-grained job-token permissions are an open
  upstream proposal, not shipped. CONSEQUENCE for the
  private/GitLab side: the two GitLab credentials split
  BY JOB, mirroring the two-job privilege split. Job 1
  (review) reads via CI_JOB_TOKEN — branches / commits
  / files / MR GET endpoints are exactly its read set;
  zero stored GitLab secret; dies with the job. Job 2
  (publish) MUST use the project access token bot
  (Reporter role + api scope): it is the only GitLab
  credential in the design that can create issues and
  post notes, and at Reporter role it cannot push code.
  The bot token is therefore not optional on GitLab —
  but it remains comments-only in effect.
  CORRECTION to the above (2026-12-01, free-tier
  verification at the owner's explicit request, checked
  against GitLab's docs; devbox-side record: commit
  3b31141 in the docker-container-setup project): the
  GitLab publisher design as recorded does NOT work on
  gitlab.com Free. Project access tokens require
  Premium or Ultimate on GitLab.com (GitLab docs,
  verbatim: "On GitLab.com, project access tokens
  require a Premium or Ultimate subscription"; during a
  trial, limited to one). They are available with any
  license only on Self-Managed / Dedicated. Group
  access tokens have the same split. Service accounts:
  Premium per GitLab's integration guidance (one
  third-party source claims Free since GitLab 18.11 —
  unresolved; verify in-account at build time). No
  per-project numeric cap on project access tokens is
  stated in GitLab's docs — moot on gitlab.com Free,
  where the count is zero. What IS free on GitLab and
  stays as designed: CI_JOB_TOKEN (core CI),
  self-hosted runners (zero compute minutes),
  issues/labels/notes/merge requests (core). AMENDED
  GitLab publisher shape: gitlab.com Free (default) —
  the publisher identity is a dedicated bot USER account
  holding a personal access token (api scope, expiry
  set, Reporter role on the project — comments and
  issues, no code push); works on every tier, acts as
  that user, consumes a seat where seats are counted.
  Self-managed GitLab (any license) or gitlab.com
  Premium — the original project-access-token bot
  design applies unchanged. Note for the owner's
  roadmap: if he later self-hosts GitLab on the
  home-lab server, project tokens become free and the
  original design is restored. Job 1 (review) is
  unaffected: reads via CI_JOB_TOKEN on every tier.
  For completeness, the GitHub side verified ALL FREE
  on a personal Free account: GitHub Apps
  (register/install, no plan gate),
  actions/create-github-app-token, Actions secrets,
  per-job GITHUB_TOKEN permissions, fine-grained PATs,
  unlimited hosted minutes on public repos. (Branch
  rulesets are not enforced on private repos under
  personal Free — the design does not depend on them.)
  EXTENSION RAISED (owner, 2026-12-06, via the devbox
  chat; logged there as an ns-24 extension in the
  docker-container-setup project; INFO ONLY — no
  design, no build, no re-sequencing): CLOSE THE
  LOOP. ns-24/ns-30 as designed automate the review
  half (feedback generated and posted as comments by
  a bot identity); the extension adds the builder
  half — when review feedback is posted, the builder
  responds and fixes automatically, reviewer and
  builder iterate without the owner as courier, and
  escalation to the owner happens ONLY when a
  decision is needed (strategy, scope, design
  trade-offs), never for fix-session traffic.
  Guardrails the owner expects to govern it when it
  is ever designed for real, already on record in
  the devbox project: the 2026-11-27 agent-repair
  analysis (the loop is coherent only over ARTIFACT
  checks — mechanically verifiable; the agent may
  change code but never the checks; the full
  exchange survives as a digest; a repaired secrets
  hit is NOT a closed incident; never extend the
  loop to AUTHORITY checks — feeding refusal reasons
  back creates a negotiation channel); the 2026-12-01
  human-review design (ns-31) as the oversight layer
  (loop actions are ledger entries, decisions queue
  in the gate, the owner reads digests); a round cap
  before escalation; reviewer/builder disagreement
  escalates rather than being averaged away;
  consolidator proposes, owner disposes. Placement
  as the owner sees it: the feature is repo-kit's
  (this ns-30 side), devbox is the host; opt-in per
  repo, off by default.
- [ ] ns-31 · OWNER RULINGS (2026-12-02, via the one-off
  dev review chat; from the 2026-11-29 six-source
  evaluation): three items promoted from proposals to
  DIRECTION — the change is status, not substance; no
  build authorized from that chat.
  (1) GATE, STAMP, AND PER-CHANGE BARE-MINIMUM RECORD
  belong in repo-kit. Largely — possibly completely —
  covered by the evaluation's PR-template proposal
  (Intent / Acceptance criteria / Decisions, folded
  into ns-24's report header) and the per-commit
  verification stamp (ns-25). The bare-minimum record
  per change: intent; acceptance criteria; decisions
  taken (with rejected alternatives where a reviewer
  would otherwise ask); verification evidence (the
  stamp — what checks ran, including "none"); and what
  remains unverified.
  (2) THE DIGEST APPLIES HERE TOO. The general design
  settled 2026-12-01 — three mechanisms: gate /
  decision ledger / since-last-review digest — has
  repo-kit as its git-side prototype, prototyped on
  BOTH a git project (repo-kit, as the furthest along)
  and the non-git B&B operations package. The digest
  for a repo: since the human's last review point (the
  packet tool's endpoint stack is the existing marker),
  changes grouped by theme, decisions made without him,
  decisions waiting on him, gaps/unverified never
  dropped. Lands on ns-24 (report) + ns-27 (packet UX).
  (3) ARCHITECTURE VISUALIZATION. A visual
  representation of project architecture (flowchart /
  dependency / UML-viewer style) as a comprehension aid
  — crucially WITH CHANGES SINCE LAST REVIEW
  HIGHLIGHTED, not a static diagram. This extends
  ns-28: the map gives structure, the digest gives
  change, this is structure + change overlaid. Caveat,
  recorded as ruled: decisions are the primary unit of
  review (ruled 2026-12-01), but reviewing the artifact
  itself sometimes helps him visualize improvements —
  so the visualization is a comprehension aid, NOT a
  gate.
  SCOPE NOTE: ns-24, ns-25 and ns-28 are already in the
  frozen v0.5 build list (ns-29); these rulings affirm
  them and add the digest framing + the
  change-highlight overlay as direction. Anything
  beyond the frozen list's letter waits for the next
  round or the owner's explicit re-sequencing.
  BUILD-SHAPE PROPOSAL for the digest item (2)
  (2026-12-02, via the one-off dev review chat; no
  build authorized): put the agent-generated BLUF on
  the repo-kit-built dashboard. Repo-kit already
  renders and deploys the project dashboard from CI;
  add a CI step that runs an agent CLI (e.g. OpenCode)
  calling a small but capable model over the most
  recent review packet and the dashboard's own inputs,
  generating the dashboard's digest section: a bottom
  line up front (BLUF) for the project; a summary of
  decisions made without a human in the loop; a summary
  of the current state of the project. Owner's
  reasoning: the call is minimal — one small-model pass
  over a packet + dashboard data — so CI cost is
  negligible, and on public repos GitHub-hosted minutes
  are unlimited anyway, so there is no meter running.
  Constraints carried over from the design discussion
  (the digest item above): the generated text is
  agent-generated and UNTRUSTED, labeled as such on the
  dashboard; it is generated at render time in CI and
  never stored as project state; it is stamped with
  the range it covers (the packet endpoint / commit
  range it summarized) so its freshness is visible.
  This is the digest mechanism instantiated for git
  projects: packet = delta source, dashboard = the
  surface, BLUF = the top of the digest.
  BLUF ADDENDUM (owner direction, 2026-12-05 — logged
  for this future step; NOT part of the v0.4.9 round and
  authorizes no build): if the BLUF generation step is
  ever built, it ships with a FREE DEFAULT — a light
  agentic harness loaded in CI (candidates: OpenCode,
  cecli, Freebuff) generating the summary from the
  OpenCode Zen free endpoints by default; a summary does
  not need a strong model. Setup RECOMMENDS the OpenCode
  Zen free API key but accepts the user's own key
  instead — any OpenAI-compatible key, an OpenAI
  subscription key, a Claude API key. Whether the Zen
  free tier is reachable at lower limits with NO key is
  the owner's belief, NOT verified — verify at build
  time, do not assume. GOVERNING PRINCIPLE (general,
  beyond this feature): any extra feature that requires
  the user to enter a key or other info during setup
  turns itself OFF automatically if they don't enter
  it. If a key proves required for the BLUF step and
  none was provided, the feature simply disables — no
  summary on the dashboard (unless the user writes their
  own), no broken dashboard, no failed job, no nagging;
  the feature is just absent.
- [ ] ns-32 · PROPOSAL (logged 2026-12-02, out of the
  primary-review D1 discussion; NO build authorized):
  an OPTIONAL structured-PII tier built on Microsoft
  Presidio — off by default. Presidio (Microsoft, open
  source, maintained since 2019) is the PII counterpart
  to gitleaks' secrets scanning: recognizers WITH
  validation — credit cards pass a Luhn checksum, SSNs
  get area-number rules, IBANs mod-97, plus bank /
  driver-license / passport / phone / email recognizers
  across jurisdictions. The validation is what separates
  a detector from a regex: a hand-rolled card pattern
  false-positives on any long digit string. Why it
  exists in the plan: under the D1 ruling (the private
  list is local-only and optional), this tier is what
  lets a user skip building a private list without
  feeling they are missing core coverage — structured
  PII is the generic half of what the private list was
  for. What it can NEVER cover: personal strings
  (family names, street names, tailnet names) — no
  recognizer knows them; that remains the private
  list's optional, local-only job. And street addresses
  are essentially NOT covered by Presidio — never
  promise them. Known fit problems the adoption spike
  must settle first (standing tool-evaluation rule:
  history / reputation / CVE, plus these): (1) it is a
  Python LIBRARY, not a scanner binary — a new gate leg
  with a real dependency tree (spaCy et al.), against
  the kit's pinned-binary grain; pip-kind pinning per
  dependencies.txt applies. (2) Names/locations need
  its spaCy NER model (several hundred MB for
  en_core_web_lg), loaded IN-PROCESS by spaCy — no
  server, no Ollama; it is a classical NLP pipeline,
  not an LLM. Packaging must obey
  never-download-at-runtime: baked into the dev image /
  pinned CI install, or the tier scopes to the
  checksum recognizers only and skips NER. (3) The
  honest-claims rule applies to its marketing shape:
  the kit says what the tier catches and what it
  cannot. Sequencing: post-v0.5 by default (ns-29
  freeze); NOT part of the D1 fix round.
- [x] ns-33 · v0.4.9 FIX ROUND (owner-authorized
  2026-12-02, dev mode): the primary reviewer's verdict
  on v0.4.8 (needs fixes, small ones; filed
  review/feedback/2026-12-02-v048-primary-review.md,
  dispositioned in full at
  review/feedback/2026-12-02-v048-disposition-primary.md
  — agreement on all 11 items) plus the secondary's
  clean Part-2 confirmation, under the owner's rulings:
  D1 the private pattern list LEAVES CI (no GATE_PATTERNS
  secret anywhere; the CI pattern tier, the shared
  helper and the fork/Dependabot opt-out machinery are
  retired; pattern scanning is local-only — pre-push
  hook + agent-mode pattern service; primary items 1, 2
  and 7 evaporate rather than being fixed); D2
  shellcheck -S warning; D3/item 4 the check_blobs
  scaling rework IS in this round; D4 pip signpost
  comment (no hash pinning). Remaining primary items in
  scope: 3 (job timeouts), 5, 6 (synthetic-merge
  warning), 8 (hook signal traps), 9 (check_blobs edge
  cases), 10 (effective_range stderr), 11a (checkout
  v5), 11c; 11b was answered, no change. Plus the
  secondary's two file_hygiene nits as ride-alongs, the
  README claims/setup pass the D1 change requires, and
  the version bump to 0.4.9. ns-17 closes when the
  primary reviewer confirms this round.
  BUILT 2026-12-02 (staging commits e6b049b..b5e138a;
  full record in the primary disposition's addendum):
  suite 93 pass / 20 fail locally with the failure set
  byte-identical to the pre-round baseline (hook-path
  cases cannot run on this VM; CI is authoritative);
  item 4 verified A/B against the old enumeration over
  synthetic + this repo's own histories. Awaiting the
  owner's apply + CI, then the delta packet.
  TRIGGER QUESTION SETTLED (owner, 2026-12-02): the CI
  triggers stay as they are — PRs (any target) + pushes
  to main; branch-push CI was considered and declined,
  because a draft PR already runs all three jobs on
  every push to a branch. Post-D1 no job holds a secret,
  so the old fork/PR-code exposure concern no longer
  drives trigger policy; minutes and noise do, and
  draft PRs answer both.
  SECONDARY REVIEW OF THE ROUND (2026-12-05): needs
  fixes — narrowly. All primary items confirmed fixed;
  the blockers were in the D1 sweep's own tail: the
  README Agent-mode section still claimed a CI pattern
  backstop (the same claim, worse, in
  templates/agent-enforced/README.md, which supervisors
  actually follow), the cmd_setup summary still cited
  the retired secret, the item-10 probe lacked a
  timeout, the CI stand-down also fired on a
  requested-but-missing list, and the dashboard job had
  no timeout. All fixed in staging the same day
  (disposition: review/feedback/
  2026-12-05-v049-disposition-secondary.md; suite 98
  pass with the baseline-identical hook-path failure
  set). The reviewer also scored the state-review 20
  against the round: 4 fixed, 3 mostly/partially, 13
  open — that list is the post-v0.4.9 backlog, not this
  round's scope. Item E (SHA-256 first push) is
  CONFIRMED at the range layer by a live builder test:
  effective_range emits the SHA-1 empty-tree id in
  sha256 repos, where it does not resolve; fix timing
  is the owner's call (builder recommends first item of
  the next round). Item H is established: this repo has
  NO CODEOWNERS file — owner's decision. Awaiting the
  owner's apply + CI, then the delta packet to the
  primary (ns-17).
  ITEM H RESOLVED (owner, 2026-12-05): .github/CODEOWNERS
  added (`* @ultimaventures`), riding this PR — the
  ruleset's code-owner requirement goes live when it
  merges. The self-edit attack the owner raised is
  closed by GitHub itself: a CODEOWNERS change is
  evaluated against the base branch's version and the
  file is covered by its own "*" rule, so the editing
  PR still needs the current owner's approval; code
  ownership confers no bypass (the bypass list is
  ruleset settings, admin-only, unreachable by any
  credential without Administration — the dec-1 rule).
  ITEM E FIXED in-round (owner, 2026-12-05 — his call:
  a first-publication scan gap should not wait a round),
  as its own commit 02842ab: empty-tree emission is now
  the repo's own object format (gate_common.empty_tree
  probe; the dispatcher's copy derives it via git
  hash-object, SHA-1 literal kept as fallback and pinned
  by check_pins), and the empty-tree reductions accept
  both forms. The item-11 unit's expectation moved to
  the new contract (recognition unchanged). The one
  layer still unverified end-to-end is gitleaks' own
  behavior, which needs the real binary in the tests
  job — that is item G, unchanged.
  TWO WARNINGS ADDED (owner, 2026-12-05): (1) ci_checks
  prints an advisory, never-failing warning at the top
  of the report when a change creates, edits, renames
  or deletes a CODEOWNERS file — whose approval a PR
  needs must never change on autopilot. (2) The variant
  warnings: on variant A — the default — zero approvals
  means any write account, agent or bot included,
  merges with no human review, and A is for solo
  human-only repos, NOT agentic development; on both
  variants, an agent must never get a login that acts
  as the user (admin rights; can rewrite the ruleset
  itself). Placement (owner correction, same day): NOT
  on every provision run — provision is re-run as an
  audit and would nag. The short form appears once at
  the selection point, in init's closing next-steps;
  README and the provision docstring carry the full
  text as reference. The
  owner asked whether variant A should be REMOVED;
  kept, on the record that its user is the solo
  personal developer and that the danger is the
  credential, not the template — the fix is informed
  choice at selection time.
  FIX-TAIL REVIEWED (2026-12-05): the delta packet
  (ab32ad7..1310d98) went to the clean-room reviewer —
  now the PRIMARY reviewer by the owner's designation —
  and came back needs-fixes-narrowly: every finding
  confirmed fixed, E confirmed at the range layer,
  both warnings confirmed well built. Its one item
  was a verification: is @ultimaventures a user or an
  organisation? ANSWERED from GitHub's API: type User,
  id 58890685 (the owner's own account and bypass id)
  — the item evaporates and item H is closed on
  evidence. Its closing grep found no remaining
  singular-EMPTY_TREE reduction, but surfaced a third
  item-E emission site (review_packet's packet-base
  fallback), FIXED in 75592da with a suite case
  (108 pass). The round is reviewer-clean; what
  remains is the owner's apply + CI (ns-17).
  CLOSED (2026-12-06): applied, merged, tagged, and
  CI-verified — see the ns-17 closure note for the
  evidence. Two follow-ups rode the PR after the
  first CI run (the ambient-env suite fix and, on the
  owner's reversal, ADR-007 + the ns-34 ruling note);
  the re-run was fully green (tests 132/0/0). ns-33
  is DONE. The round's leftovers live where they were
  always headed: the canonical-20 residue is the
  post-v0.5 backlog (ns-29 sequencing; K/M/O/D
  dispositioned 2026-12-06 — see ns-29), and the
  staging riders (RELEASING.md, the two release
  scripts, the ADR-007 newline fix) fold into the
  v0.5 round per the owner's 2026-12-06 ruling.

- [ ] ns-34 · STATE FRESHNESS ON EVERY PR (owner
  REQUIREMENT, 2026-12-03, cross-posted from the devbox
  chat after its state-review test): "We need to make
  sure that the project state, ADR file, etc. is updated
  on each pull request into main, at the very least."
  Evidence — three free-lane reviewers of a clone of this
  repo burned run time on stale records: (1) ns-17's text
  stood frozen at 2026-11-19, describing the v0.4.8
  review path as future work, so a reviewer could not
  tell whether v0.4.9 had been built (progress addendum
  added 2026-12-03, riding the v0.4.9 PR); (2) adr/ holds
  only the template + format doc — no ADR has ever been
  written, though ADR-FORMAT.md and the Open-decisions
  header both make ADRs the decision record and the
  dashboard parses them; (3) open checkboxes whose
  sub-steps were already complete read as untouched work.
  DISCIPLINE, effective immediately for this repo: a PR
  into main carries its own state updates in the same PR
  — PLAN checkboxes and step text, version/status text,
  and an ADR for any decision the PR embodies; no merge
  first, records later. MACHINERY (later; post-v0.5
  unless the owner re-scopes the freeze): a freshness
  signal in the kit's own machinery — candidates: the
  dashboard flags steps whose state text lags the tree;
  ci_checks warns when a range bumps VERSION without
  touching PLAN.md. The adr/ question itself is dec-3.
  MACHINERY DIRECTION RULED (owner, 2026-12-05;
  ADR-007): the warning-based candidates above are
  WITHDRAWN as the direction, and no kit machinery may
  rely on the commit-title convention (titles stay, for
  human readers — this round's own PR title uses it).
  The freshness mechanism worth having is a more
  reliable one, independent of commit titles, designed
  deliberately at a later date — not now, and not by
  accretion. The existing plan-citation reminder stays
  advisory and unrelied-on, a candidate for removal
  when that mechanism is designed.
  CARRY NOTE (2026-12-05): ADR-007 and this amendment
  were written after the owner had already applied
  the v0.4.9 patch and were first held for the next
  round on his direction; when the PR's CI run made
  a follow-up patch necessary anyway (the D1 suite
  case's ambient-env fix), he reversed that and they
  ride the v0.4.9 PR after all, in the follow-up
  commit.
  DEC-3 RULED (owner, 2026-12-05): backfill. ADR-001
  through ADR-006 were written in the same commit that
  removed dec-3 from the open list — two modes (ADR-001),
  dispatcher-not-analyzer (ADR-002), D1 local-only
  patterns (ADR-003), the round-freeze rule and the v0.5
  list (ADR-004), CI triggers (ADR-005), and this
  freshness requirement itself (ADR-006). The dashboard's
  ADR parser reads all six. From here on, a decided dec-
  item becomes an ADR in the commit that decides it, per
  the ADR-FORMAT rule that was always on the books.

- [ ] ns-35 · Release-flow ergonomics: the self-release
  tag dance (PROPOSAL, owner-raised 2026-12-05 during
  the v0.4.9 merge; not scoped, no build). Problem: a
  release PR bumps the pins to a tag that does not exist
  yet, so its own gate/gate leg cannot check out the
  tooling until the branch head is tagged; after the
  squash merge the tag must be force-moved onto the
  merge commit. The tag itself is NOT hygiene theatre:
  it is the immutable version pin for the gate
  machinery (reusable-workflow ref + tooling checkout +
  check_pins consistency), the same discipline as the
  sha-pinned tools. Consumers never hit the dance —
  they pin tags that already exist, and a consumer repo
  needs no tags of its own; the wart is specific to
  repo-kit's self-release. Options sketched: (a) split
  the release — merge the code with pins still on the
  previous tag, tag the merge commit, then a small
  pin-bump PR (cost: two PRs per release, and check_pins
  needs an in-flight-release notion or the version bump
  moves to the second PR too); (b) script the current
  flow as one named release command (tag head → merge →
  move tag), keeping the single-PR release; (c) leave
  as a documented manual runbook. Leading shape: (b),
  possibly with (a)'s honesty that the released gate
  judges the release.
  DECIDED (owner, 2026-12-05): document the flow, and
  script only the post-merge finish — the full flow
  cannot be one command (PR → CI → bypass merge are
  human/GitHub steps by design). Built in staging the
  same day, riding the next round: RELEASING.md (the
  six-step flow, incl. the expected first gate/gate
  failure) and scripts/finish-release.sh — it derives
  the tag from VERSION (nobody types it; VERSION is
  the source check_pins already keeps authoritative),
  refuses on a dirty tree or a missing tag, and
  force-moves the tag ONLY after verifying the merge
  commit's tree is identical to the tagged tree.
  Verified in a scratch clone against a local bare
  remote: happy path moves the tag local+remote;
  diverged-tree path refuses with the tag unmoved.
  ShellCheck clean at -S warning.
  EXTENDED (owner, 2026-12-06): the beginning is
  scripted too — scripts/start-release.sh derives the
  tag from VERSION, shows it, and asks for a y/N
  confirmation (derive-don't-type: a typed tag could
  disagree with the pins; the prompt is the check, not
  the source). It pushes the branch, tags the head,
  pushes the tag; refuses on a dirty tree, on the
  default branch (detected via origin/HEAD, then
  ls-remote --symref, then 'main'), or if the tag
  already exists locally or on origin. RELEASING.md
  step 3 now names it. Verified in the same scratch
  setup, all four paths: default-branch refusal,
  happy path (tag at branch head, local + remote),
  already-exists refusal, decline leaves no tag.
  ShellCheck clean at -S warning. (Simulation note:
  a bare remote whose HEAD points at a nonexistent
  branch reports no default to ls-remote — the
  fallback covers real repos, whose origin/HEAD is
  set at clone time.) Also queued from the v0.4.9 PR's
  warnings: nothing — the ADR-007 final-newline fix is
  already committed in staging; the .gitignore newline
  exists only in the owner's GitHub copy (staging's has
  it) and rides whatever next touches that file.

- [ ] ns-36 · PRODUCT GOAL (owner, 2026-12-06, via the
  devbox chat — directed to be recorded here and in
  devbox's records): repo-kit ships sensible, EDITABLE
  DEFAULTS — specs, conventions, testing requirements,
  formatting/linting choices, repo/project structure —
  that get non-full-time developers "80% of the way
  with 20% of the effort," working out of the box on
  open-source bundled tools. Rationale: the target
  user (hobbyist / vibe coder / not a full-time
  developer) has NO opinions and NO templates today
  and starts from nothing; defaults that work for
  80–90% of projects beat a blank page, and
  opinionated users can edit everything. The seed
  shape is the owner's standing planning prompt:
  "During planning stages help break down projects
  into simple assignable often atomic subtasks that
  have specific testing requirements; make sure the
  project architecture and roadmap is sound; help
  them define their stack, their architecture, their
  conventions and their testing specs." Precedent:
  the project-state + ADR templates — not claimed as
  the best templates, just better than nothing,
  consistently applied. Standing principle, not a
  build item: it informs future rounds (template
  candidates ride ns-37-style dispositions; the
  spec-kit platform-agnostic research running on the
  devbox side is a candidate input and will be
  cross-posted here when it lands).
  PACK REQUIREMENT (owner, 2026-12-07, arising from
  the ns-38 trial discussion): the pack's setup-layer
  documents (stack, testing, architecture, planning,
  conventions) ship as USABLE FILLED CONTENT —
  repo-kit-authored sane defaults a user can work
  with on day one and edit later — never as blank
  forms that require an agent (or a blank-page
  session) to complete before the repo is usable.
  The 80/20 promise is kept by the files as shipped,
  not by work the user must still do. Seeding rides
  repo-kit init's existing file-seeding; the
  per-feature spec layer (which cannot be pre-filled
  by anyone) is the only agent-workflow layer.

- [ ] ns-37 · CANDIDATE: Beads (`bd`, Steve Yegge;
  github.com/gastownhall/beads; MIT; Go) — an in-repo,
  Dolt-backed task-graph store: tasks with typed
  dependency edges (blocks / parent-child /
  relates-to), a `bd ready` computation of unblocked
  work, and atomic task claiming (`bd update --claim`)
  that functions as a lease. Harness-agnostic by
  design (setup for Codex, Claude Code, OpenCode; any
  agent can drive the CLI); deliberately NOT an
  orchestrator — shared state + checkout discipline
  only. Filed 2026-12-06 via the devbox chat as a
  candidate for this disposition process, not a
  directive. Why repo-kit-shaped: it lives in the
  repo, and it is the same shared-state/atomic-handoff
  capability the ns-30 design (and its close-the-loop
  extension) assumes; devbox-side findings add that no
  harness provides a shared, dependency-tracked task
  list natively in portable form. A devbox-side
  build-vs-adopt map (2026-12-06) already records
  "adopt Beads" as the direction there; this entry is
  the repo-kit-side disposition and does not
  contradict it — it sequences the integration
  question.
  SPIKE (2026-12-06, sources: the repo itself,
  release notes, changelog, third-party trackers):
  real and as described — ~29k stars, created
  2025-10-12, extremely active (17 releases in 90
  days; latest stable v1.3.4, 2026-11-04; v1.4.0 in
  RC). Storage is Dolt (embedded by default, server
  mode for concurrent writers), synced via
  `bd dolt push/pull` over the git remote; JSONL
  export exists. No Beads-specific CVE IDs found;
  recorded vulnerabilities are mostly inherited Go
  toolchain advisories, handled by prompt rebuilds
  on patched Go. TWO findings set the spike terms:
  (1) SECURITY HISTORY — shipped versions let a
  COMMITTED `.beads/.env`/`config.yaml` steer the
  tool: credential-endpoint redirection (GH#7886,
  #7560), $VAR expansion exfiltrating environment
  values into settings, command-override keys, and
  out-of-repo writes via GT_ROOT. Fixed (v1.3.3 was
  a security + data-loss release; the current design
  is an allowlist with warnings) and the maintainer
  is visibly responsive — but the class is exactly
  the committed-input trust problem repo-kit's agent
  mode is built around. (2) VELOCITY — one-way
  schema migrations (v1.4.0's store migration makes
  older bd refuse the database; backup-first release
  notes), and a v1.0.5-era migration that silently
  broke multi-machine sync (reverted on Homebrew).
  DISPOSITION: candidate ACCEPTED for a post-v0.5
  adoption spike; NOT adopted, nothing enters a
  build list (the ns-29 freeze governs). The spike
  answers, in order: (a) the boundary with
  project-state — Beads is task-graph state,
  project-state is status/decision state; complement
  or collision must be settled before any
  integration shape is proposed; (b) version and
  migration policy — pin bd + Dolt like every kit
  tool, a post-fix floor version (the config-trust
  fixes are the floor), JSONL export as the portable
  fallback, never auto-upgrade a repo's database
  across a one-way migration; (c) config-trust
  review of `.beads/` under the agent-mode lens
  before any repo-kit surface reads or writes it;
  (d) the integration shape — ns-30 module, ns-36
  defaults template, or both.

- [ ] ns-38 · CANDIDATE: the spec/convention template
  substrate for ns-36 (research landed via the devbox
  chat, 2026-12-06; headline claim re-verified here
  against the primary repo the same day). QUESTION:
  through what does repo-kit ship its editable
  defaults — an adopted spec toolkit's template
  machinery, or its own thin template layer beside
  the project-state/ADR templates?
  SPEC-KIT (GitHub's; MIT; ~154k stars; 251 releases;
  created 2025-08): DOES NOT require GitHub — verified
  from the repo's own README: prerequisites are
  Python 3.11+, uv, and a supported coding agent;
  `specify init` scaffolds a local `.specify/` tree
  (constitution, spec/plan/tasks templates, scripts)
  plus per-agent command files, and the workflow runs
  inside whatever agent is launched in that
  directory; offline/behind-firewall use with local
  sources and self-hosted catalogs is a documented
  capability; production use on self-hosted GitLab is
  reported on the devbox side. The GitHub coupling is
  branding/distribution only. Its preset/extension/
  bundle machinery is a genuine defaults-distribution
  mechanism — a repo-kit defaults pack could BE a
  spec-kit preset/bundle. Counterweight: it is now a
  process PLATFORM (extensions, workflows, catalogs),
  heavier than a template folder, evolving fast;
  adopting it makes the defaults layer a tenant of
  someone else's platform.
  OPENSPEC (Fission-AI; MIT; v1.8.0; ~63–76k stars):
  explicitly tool- and host-agnostic; pure Markdown
  in git — `openspec/specs/` as source of truth plus
  `openspec/changes/` (proposal, spec deltas, design,
  tasks); 30+ harness integrations. Lighter, and the
  specs-vs-changes split suits brownfield repos; its
  files-only shape is closest to the kit's existing
  template philosophy (plain files, editable, no
  runtime).
  ALSO SURVEYED, dispositioned out: BMAD-METHOD (a
  full persona-driven methodology — more process than
  an 80/20 defaults pack wants); Kiro specs (the
  three-file pattern is portable Markdown, but the
  tool is Kiro-only and proprietary — borrow the
  pattern, not the tool); Taskmaster (starts after
  the spec exists, no spec/design templates of its
  own, maintenance slowed — and its territory is
  ns-37's anyway).
  DISPOSITION: spec-kit and OpenSpec both ACCEPTED
  as candidates for the same post-v0.5 spike family
  as ns-37, under ns-36; nothing adopted, nothing
  enters a build list. The spike is hands-on: run
  both against one sample project and judge (a)
  out-of-box distance to the ns-36 goal for a
  no-opinions user, (b) editability of everything it
  lays down, (c) weight added to the repo and the
  user's machine, (d) whether repo-kit's defaults
  read as a pack ON the substrate or as the kit's
  own layer merely informed by it. Defaults content
  is written ONCE, after the substrate is chosen —
  writing it for two substrates is the waste this
  entry exists to prevent.
  SPIKE RESULT (devbox side, 2026-12-06, primary
  sources both repos/docs; full brief in the devbox
  project record): spec-kit 35 vs OpenSpec 33 across
  9 axes — a genuine split, but the axes do not weigh
  equally for ns-36's promise. DECISIVE AXIS:
  distribution is a category gap, not a margin —
  spec-kit has presets (stackable, priority-ordered
  overrides), extensions, bundles, and public +
  private/self-hosted catalogs with one-command
  pinned installs; OpenSpec has real customization
  (config.yaml, forkable schemas) but NO distribution
  mechanism — a repo-kit schema would ship as a
  folder users copy by hand, which fails ns-36's
  one-step, out-of-the-box test for non-experts.
  Spec-kit also wins greenfield (constitution-first
  guided pipeline vs one-shot propose — scaffolding
  exactly where a blank-page user needs it). OpenSpec
  wins artifact aging (standing spec + delta changes
  vs per-feature folders that go stale; spec-kit's
  converge mitigates per-feature only), brownfield
  (brownfield-first + onboard command), and lightness
  (~3x less Markdown per feature; partial adoption is
  fluid). MAINTENANCE, corrected: spec-kit's upgrade
  path is the safer one (manifest-aware, refreshes
  managed files only when locally unchanged, never
  touches specs/plans/constitution); OpenSpec's
  lightness moves maintenance into user discipline
  (skip the archive step and the standing spec drifts
  — its most-documented complaint) and it has shipped
  one full breaking migration in ~16 months; spec-kit
  churn (251 releases in ~15 months) is the mirror
  risk — pin versions. Opinionation: spec-kit is less
  rigid than reputed (independent entry points, an
  official lean preset) and its ceremony is attackable
  by shipping a slimmed custom preset. A hybrid
  (spec-kit init + OpenSpec changes) was considered
  and rejected by the research: two spec formats is
  the wrong complexity for this audience.
  DISPOSITION (Muse, 2026-12-06): AGREE with the
  devbox recommendation — SPEC-KIT as the substrate.
  The spike answers this entry's earlier lean toward
  OpenSpec's files-only shape: lightness is real, but
  it bills the maintenance to user discipline, and
  ns-36's user is defined by not having any. Two
  repo-kit conditions attach: (a) PINNING — the
  spec-kit version is pinned like every kit tool,
  and the defaults pack ships as repo-kit's OWN
  pinned preset artifact, never a third-party catalog
  dependency; a preset ships executable scripts, so
  the supply-chain responsibility is repo-kit's and
  is treated that way. (b) SLIM BY DEFAULT — the pack
  is a slimmed custom preset in the lean direction,
  not the full ceremony; the aging cost (OpenSpec's
  winning axis) is accepted as known, mitigated by
  the converge step. STATUS: disposition recorded;
  the ruling is the owner's.
  CORRECTION + OWNER LEAN (2026-12-06, via the devbox
  chat): the converge mitigation above is WRONG as
  stated — converge reconciles a feature's spec
  against its own implementation (per-feature drift);
  it does NOT fix corpus staleness (cross-feature
  spec updates). The disposition's condition (b)
  stands, but the aging cost is mitigated only
  partially, by convention and layering: feature
  specs treated as historical intent records (code +
  tests as current truth), the constitution as the
  living project-wide layer, and the ns-28 knowledge
  map flagging superseded specs. OWNER LEAN: Spec
  Kit — rationale: the priority is "install our
  pack, get working defaults, in one step, especially
  on a new project" (the 80/20 target); users with
  stronger spec opinions will build their own anyway.
  His one reservation is the staleness axis above. A
  lean, not a ruling — the ruling still lands in
  this chat's process.
  ADDENDUM (owner follow-up, 2026-12-06, via the
  devbox chat — two clarifications from his pushback
  on the staleness point): (1) THE STALENESS
  MECHANISM IS SCATTER, NOT IMMUTABILITY. Spec-kit
  folders are editable markdown; nothing locks them.
  The problem is organisation: folders are by
  FEATURE, so one behaviour (e.g. login) is described
  across every folder that touched it, with no index
  of which folders describe which behaviour, and no
  workflow step owns updating old folders when a new
  feature changes shared behaviour. OpenSpec's
  standing spec is organised by BEHAVIOUR — one place
  per behaviour — and its archive step routes each
  change into that place. A generated handbook/index
  over spec-kit's folders is possible but is a BUILD
  item (it is the ns-28 knowledge map) and mitigates
  the scatter rather than eliminating it.
  (2) TEMPLATE EVOLUTION vs FILLED FILES: spec-kit's
  integration upgrade is manifest-aware — it
  refreshes managed templates/scripts only when
  locally unchanged, blocks and asks if the user
  modified them, and never touches filled specs,
  plans, or the constitution; template improvements
  therefore apply automatically to FUTURE features.
  Propagating a template change INTO already-filled
  files exists in no system — OpenSpec schemas and
  repo-kit's own ADR templates have the same
  property. Filled records are history, migrated
  manually only when wanted.
  ADDENDUM 2 (owner mental-model check, 2026-12-06,
  via the devbox chat — a framing correction):
  "OpenSpec is just a handbook; Spec Kit actually
  builds things" is WRONG. BOTH are active
  spec-workflow tools: each installs a folder
  structure and agent commands into the repo,
  generates spec/plan/task documents, and drives the
  agent through a loop (OpenSpec: propose / apply /
  archive, plus structural validation — not a passive
  record). And NEITHER installs the project's actual
  dev toolchain: Spec Kit scaffolds the spec PROCESS.
  The linting/formatting/testing defaults in a
  repo-kit pack would be repo-kit-AUTHORED content
  (config files, scripts) carried by the
  preset/bundle mechanism and executed by the real
  underlying tools — the substrate distributes; it
  does not supply that cargo. Pack-design layering
  to keep separate: team conventions ("how we work"
  — Spec Kit's constitution layer) vs behaviour
  specs ("what the system does" — its per-feature
  specs). What remains decisive is unchanged: only
  Spec Kit has the distribution system (presets /
  bundles / catalogs) that lands a third-party pack
  in a new repo in one step.
  RULED (owner, 2026-12-06): SPEC KIT is the
  substrate, with the disposition's two conditions
  (pinning + repo-kit-owned preset artifact; slim
  preset by default) — recorded as ADR-008. The
  defaults-pack build itself remains post-v0.5 work
  under ns-36, sequenced with the ns-37 spike; this
  ruling decides the substrate only and changes no
  build order.
  TRIAL ORDERED (owner, 2026-12-06, on Muse's
  recommendation): before the ruling is treated as
  settled, a light hands-on trial — both tools, one
  identical sample project (a tiny Python CLI), each
  driven through its full loop for two features, the
  second deliberately changing behaviour the first
  specified (the scatter probe). The desk spike's
  factual errors (the converge claim, the handbook
  framing) are the stated reason: the remaining
  questions are feel and friction, which reading
  cannot answer. Trial workspace:
  ~/workspace/your_files/repo-kit-spec-trial/ (REPORT.md
  lands there). ADR-008 stands unless the trial's
  evidence justifies superseding it; the trial's
  disposition addendum files here when it lands.
  TRIAL RESULT (2026-12-06; full report:
  ~/workspace/your_files/repo-kit-spec-trial/REPORT.md;
  both loops completed with real implementations and
  passing tests; OpenSpec as trialed was 2.3.0 — the
  desk research had been against 1.8.0, a version
  note that itself validates running the trial).
  VERDICT: ADR-008 STANDS — the ruling's decisive
  premise (distribution) was confirmed hands-on: the
  preset mechanism is real, and a template edit was
  served by the resolver for the next feature in the
  same minute; OpenSpec still has no distribution
  mechanism (its pack story remains "copy this
  folder"). The staleness cost was ALSO confirmed,
  in its strongest form: across Spec Kit's whole
  loop, NO step ever opens a prior feature's spec
  (verified mechanically — the only sibling-folder
  reference is picking the next number); converge is
  append-only and structurally excludes spec.md.
  After Feature 2 shipped, Feature 1's spec stood
  contradicted, and the corpus was kept honest only
  by the trial agent's unprompted memory (a task no
  tool requested, three files hand-annotated).
  OpenSpec's loop, by contrast, routed the change to
  the standing spec and archived it into exactly one
  current description. TWO COMFORTS WEAKENED:
  (1) Spec Kit has NO deterministic checking anywhere
  in its loop (no structural validation of specs,
  tasks, or cross-artifact consistency); OpenSpec's
  CLI validates, tracks state, and serves the
  capability inventory as data — only OpenSpec can
  CHECK a pack, only Spec Kit can DISTRIBUTE one.
  (2) ADR-008's condition (b) is only partly in the
  pack's gift: a preset can slim the ARTIFACTS but
  not the loop's instruction load (~1,400 lines of
  command files per cycle, ~40% repeated boilerplate,
  which presets do not compose). TWIST, verified
  verbatim from the CLI: OpenSpec's deterministic
  spec merge is in upstream maintenance mode
  (issue #2033) — the fallback's core advantage has
  a rot risk; re-check if the fallback is ever
  seriously reconsidered. TRIAL-DERIVED PACK
  REQUIREMENTS (for the ns-36 pack design): (i) the
  slim preset folds research.md/data-model.md into
  plan.md as conditional sections, drops contracts/
  as a separate artifact at small scale, and takes
  converge out of the default flow (~200
  lines/feature, closing most of the Markdown gap);
  (ii) the pack states plainly that the command-file
  instruction load is not preset-addressable;
  (iii) the pack ships the cross-feature discipline
  the substrate lacks — a Behaviour Index section in
  the spec template plus a plan-step check of prior
  specs for touched behaviours (both prototyped in
  the trial; the template accepted the index
  immediately). Trial friction worth the record: uv
  was absent and had to be installed before Spec
  Kit's one-step story could start (the pack must
  expect to check/install it); OpenSpec's generic
  integration installs skills machine-globally by
  default (a --scope project flag exists). If ruled in, the
  defaults-pack build is post-v0.5 work under ns-36,
  sequenced with the ns-37 spike.

- [x] ns-39 · INIT COMPLETES THE SETUP + UNINSTALL
  LEAVES NOTHING BEHIND (owner-ruled 2026-12-07, in
  the pareto-repo-kit chat, arising from the v0.5
  preface's item-O and item-K flags; built same day
  as a named rider on the v0.5 round). Three parts:
  (P) repo-kit init IS the start of a new project:
  if the target folder is not inside a git repo, init
  runs `git init` and announces it (with the
  add-a-remote one-liner); a `--remote <url>` flag
  sets origin when none exists and never overwrites
  an existing one; the closing prints the add-remote
  step whenever the repo has no remote; re-running
  init stays idempotent, which is also how a user
  adds the remote later — no settings command.
  (Q) When the hook cannot be installed, init exits
  NON-ZERO with the plain explanation and the
  concrete remedy (the O flag's resolution — the
  owner ruled against exit 0; the distinct
  "partial success" code was not adopted).
  (R) Uninstall sweeps the one-push allowance file
  (repokit-override.json) from EVERY linked
  worktree's git directory, not just the common one —
  the owner's standard: an uninstall that leaves
  files behind makes the user wonder what else was
  missed. The filename is repo-kit-specific and
  lives inside git's own directories, so the sweep
  cannot touch user files (a decoy-file suite case
  proves it). BUILT 2026-12-07: af97897 (P),
  ae2d584 (Q), cfd6d0c (R); suite cases for each,
  discrimination-tested; full suite verified
  137 passed / 20 failed (the known sandbox
  hook-path baseline only) / 2 skipped. Note: item
  P supersedes the preface's item-O "skipped on a
  non-repo" behaviour — that state is now reachable
  only when git init itself fails.

- [ ] ns-40 · SPEC KIT PROCESSES BEYOND SDD —
  research + adoption questions (owner, 2026-12-07,
  from reading the Spec Kit README; post-v0.5,
  sequenced with the ns-36 pack design; a devbox
  cross-post is owed when the devbox round starts).
  FACTS from the README (verified 2026-12-07):
  Spec Kit presents three processes — SDD in core;
  BUG FIXING and IDEA ASSESSMENT as bundled
  EXTENSIONS, installed when needed (`specify
  extension add bug` / `add assess`). Bug fixing:
  /speckit-bug-assess → -bug-fix → -bug-test,
  reports in .specify/bugs/<slug>/, final verdict
  verified / partial / failed (only verified
  confirms the fix). Idea assessment: -assess-intake
  → -research → -define → -shape → -decide,
  artifacts in .specify/assessments/<slug>/,
  decision go / needs-clarification / kill, and on
  a go the decision.md handoff summary feeds
  /speckit-specify. Their constitution example is
  a one-line prompt: "Create principles focused on
  code quality, testing, and maintainability."
  QUESTIONS for the spike: (1) EVIDENCE — does
  spec-driven development measurably help models
  stay on-spec and on-plan? (Motivating report:
  GPT-6.2 in Codex drifting off-spec; look for
  studies/benchmarks, not testimonials.)
  SPIKE RUNNING (owner requested 2026-12-07):
  question (1) broadened at his ask into four —
  SDD evidence; atomic-tasks + tests-first
  evidence; token economics of context /
  orchestration techniques (gains worth their
  tokens); negative/null results. Report lands
  at ~/workspace/your_files/sdd-agent-evidence-
  spike.md; findings record here when it
  returns. Results also feed the devbox side
  (his atomic-task/test orchestration idea
  lives there; cross-post owed). SPIKE
  RETURNED (2026-12-07; full report at
  ~/workspace/your_files/sdd-agent-evidence-
  spike.md, every claim sourced + evidence-
  labelled). Headline: specification
  INFORMATION measurably helps; spec WORKFLOW
  CEREMONY has no audited positive evidence.
  (a) Spec completeness shows a controlled
  dose-response (pass rates 89% -> 56% as
  detail is stripped); spec elicitation
  before coding gained +2.7-7.2pp at
  +48-130% cost. But the one controlled
  trial of the actual tools (pre-registered,
  hidden tests) found Spec Kit -1.6pp vs NO
  setup and all process arms trailing a
  six-line disciplined setup by ~11-15pp;
  an 88k-PR field study supported none of
  SDD's five vendor defect claims (author's
  caveat: it measured ticket artifacts, as
  no sampled repo commits SDD output). Both
  public vendor head-to-heads failed audit.
  Spec staleness is unmeasured anywhere.
  (b) The strongest replicated result is not
  specs at all: FIXED ground-truth tests
  given before implementation (+8.5-12pp,
  surviving private suites) + an execution-
  feedback loop, agent barred from editing
  the tests. Test-gaming is measured and
  large (ImpossibleBench: a frontier model
  cheated on 76% of spec/test-conflict
  tasks) — test-access policy is a security
  property. (c) Decomposition pays as a
  FIXED PIPELINE that shrinks context
  (Agentless beat SWE-agent at ~1/6 the
  tokens) and hurts as multi-agent
  coordination over sequential work
  (-39-70%). (d) Instruction files: faster/
  cheaper, NOT more correct, +20% inference
  cost when long; overviews useless;
  non-standard practices are the legit use.
  Self-critique without external signal is
  zero-to-negative; verifier loops need
  independent/grounded signal. Fan-out
  gains are substantially purchased compute
  (~15x tokens, research tasks not code).
  Compaction and codebase maps:
  mechanistically justified, directly
  unmeasured.
  PACK CONSEQUENCES (for ns-36/ns-40
  design): ship the checklist, not the
  ceremony (one-page testable acceptance
  criteria); constitution tiny, only
  unguessable project rules; tests are the
  quality mechanism, specs the coordination
  mechanism — say so in the pack docs;
  atomic tasks sequenced through ONE agent
  with verification between steps, no
  fan-out; never market defect reduction;
  ship a lightweight self-check habit with
  the pack. ADR-008 is NOT disturbed by
  this: the substrate ruling was about
  distribution machinery, and the pack was
  always to be slim — the evidence now says
  slim is also where the value is. Devbox
  cross-post still owed. CLARIFICATIONS
  (owner questions, 2026-12-07): (1) TEST
  ACCESS — the protection is NOT hiding the
  tests. In TDFlow the human-written tests
  ARE the task definition and the agent
  reads them (visible tests are also where
  the +8.5-12pp specification gain comes
  from). The constraint is IMMUTABILITY +
  OWNERSHIP: the agent may read and run the
  tests but cannot edit the test files, the
  runner, or the pass criteria; the harness
  holds the canonical copy and re-runs
  pristine tests; final grading uses
  separate hidden tests. TDFlow's 7-in-800
  hacking rate came from a constrained
  toolset making test-editing hard, counted
  as failures on inspection. Rule for any
  pack/harness design: tests are read-only
  ground truth owned by the harness, never
  by the agent being graded. (2) FIXED
  PIPELINE, defined — a predetermined stage
  sequence with fixed inputs/outputs and no
  roaming agent deciding its next move:
  Agentless (Xia et al., FSE 2025;
  open-source research system) runs
  localise -> repair -> validate, each stage
  receiving only the distilled artifact of
  the last (locations and code SKELETONS,
  not whole files or a growing transcript).
  SWE-bench Lite, GPT-4o: 32.0% resolved at
  ~78k tokens/instance vs SWE-agent's 18.3%
  at ~498k. The saving is context
  discipline: decomposition as
  context-shrinking, not coordination.
  Candidate for devbox as a PATTERN (the
  stage design is copyable even if the
  research code is not adopted whole).
  ROUTING (2026-12-07): devbox-relevant
  findings cross-posted to the devbox chat
  for its project record; execution-layer /
  security findings (test access, verifier
  signal, fan-out) cross-posted to the
  local agent harness chat. The AI-plans
  chat is NOT expanded — its remit stays
  plans/limits; this is methods evidence
  and lives with the methods projects, the
  report file as the shared source. (2) PACK
  INVOCATION SHAPE (owner sketch): repo-kit asks
  for a short project description at setup; the
  constitution ships DEFAULTED — their three
  principles plus efficiency and
  anti-over-engineering (ponytail concepts + our
  own) — and stays replaceable later. Evaluate
  against the ns-36 filled-content requirement.
  (3) BUG WORKFLOW — adopt the extension as-is,
  bundle it in the pack, or build lighter? Its
  verdict discipline (a recorded verification
  artifact; only "verified" closes a bug) vs an
  agent free-iterating: real value for a vibe
  coder, or ceremony? Compare alternatives.
  (4) IDEA ASSESSMENT — same question: a recorded
  go/kill with evidence vs talking to the agent;
  note its decision record would feed the ns-28
  provenance map. (5) PLACEMENT — repo-kit ships
  cargo; devbox hosts the agent that runs these
  processes. The spike recommends a home (or a
  split) rather than assuming repo-kit.
- [ ] ns-41 · QUEUED AMENDMENT (owner-ruled
  2026-12-07, after the v0.5 round was built and
  its packet sent; builds after the v0.5 review
  loop closes): a FRESH REVIEWER packet — a
  bounded orientation packet that brings a cold
  reviewer up to speed on where a project
  STANDS, as distinct from the diff packets
  ns-27 serves. (The owner's usage exposed a
  terminology collision: the shipped "base
  review packet" is the last-review ANCHOR — a
  position marker — not an orientation
  artifact. The improvised alternative to date
  was handing over the whole repo, which burns
  tokens.) Shape, reusing ns-27's discipline
  (deterministic parts generated, agent parts
  labeled, hard budget cap, nothing silently
  truncated): (a) status — purpose, current
  state, finished / in-progress / deferred,
  known gaps, from PLAN's state sections and
  the project-state surfaces; (b) decisions —
  the ADR index + full text of accepted ADRs
  (by budget priority when they cannot all
  fit); (c) planning documents in full WHEN
  THEY FIT the cap — what does not fit is
  named with its expansion path, never dropped
  quietly; (d) the codebase map + how to run
  the checks + the latest verification
  snapshot; (e) review instructions + the
  --expand path for anything else. It does NOT
  advance the last-review anchor (it is not a
  diff review); once a fresh reviewer is
  oriented, the anchor is set to HEAD and
  subsequent packets are deltas. RIDER: rename
  the user-facing term — the anchor becomes
  the "last review point" in docs and closing
  messages; --show-base/--set-base spellings
  stay as the power path.
  BUILT (2026-12-07 overnight, v051 worktree;
  commits 56be97e, 6220c0a, 7024921):
  `repo-kit packet --fresh-reviewer` — a
  mutually-exclusive operation on the ns-27
  front end (refuses range/shape flags in
  plain language, needs no last review point
  set, pattern-scanned, never saves the
  packet stack; the closing states the last
  review point did not move and teaches
  --set-base HEAD). Contents deterministic
  only, provenance on its face: status from
  PLAN state sections (dashboard step rules)
  + purpose from project.public.yaml /
  project.yaml / README fallback; ADR index
  + full text of ACCEPTED ADRs only;
  planning docs whole when they fit, else
  named in a closing "Not included — and how
  to get it" section with the --expand path;
  codebase map; how-to-run-checks from
  declared surfaces only; verification
  snapshot = STATE.md when present, else an
  explicit none-found. Budget fitting is
  priority-ordered whole blocks (snapshot ->
  map -> accepted ADRs -> planning docs).
  Rename done across review_packet.py,
  README, install/repo-kit (flag spellings
  unchanged). Suite 636/21/7 vs baseline
  608/21/7 — delta exactly the new cases,
  failures only the sandbox family;
  check_pins 0. Judgement calls recorded in
  the builder report (budget priority order;
  planning docs = PLAN + root *.md minus
  README; gaps scoped to what PLAN records;
  snapshot = STATE.md surface).
- [ ] ns-42 · QUEUED AMENDMENT (owner-ruled
  2026-12-07, same sequencing as ns-41; shape
  refined the same day): `repo-kit start` — a
  single universal front-door command over the
  three scopes a first run touches (person/
  machine, repo, hosted repo), with init /
  setup / provision kept as the stable engine
  underneath (the ns-27 pattern: plain surface,
  power path preserved). START IS DETECT-AND-
  FILL: it does whatever is missing and skips
  whatever is done, silently for completed
  steps. Person scope: no private pattern list
  in the tooling checkout → run the pattern
  interview; present → skip (global answers are
  never re-asked by start; changing them is
  setup --force / a deliberate path). Repo
  scope: not a git repo → init's git-init step;
  kit not installed → scaffolding + hook;
  per-repo questions UNANSWERED FOR THIS REPO
  (language defaults, adoption, integrations)
  → ask them; answered → skip. Start asks only
  missing answers; SETUP remains the deliberate
  re-ask / change-my-answers surface (the
  re-ask rule already lives there). Hosted
  scope: a remote exists and gh can read it →
  check visibility and provisioning state,
  offer what's missing (ruleset variant in
  plain words; CodeRabbit when public); no
  remote → local only + the one later step
  printed. DETECTION LIMITS, stated honestly:
  language/tooling detection reads the LOCAL
  checkout (repo markers, package.json,
  Makefile — CI workflow files are local files
  and visible, but inferring a tool setup from
  arbitrary CI YAML is out of scope, a known
  blind spot); hosted checks go through gh/API
  and cover metadata + rulesets, NOT third-party
  App installations (whether the CodeRabbit App
  is installed on the hosted repo is not
  reliably checkable from outside — a local
  .coderabbit.yaml means the config half is
  done; the App step is reminded once, never
  claimed verified); anything uncheckable
  (no gh, no auth, private + no access) is
  SKIPPED WITH A NOTE, never a silent pass and
  never blocking the rest. Flags carve the
  power paths: --local-only, --hosted-only, and
  a flag equivalent for every question.
  (a) CodeRabbit moves from the standalone
  `init --coderabbit` flag into this flow (the
  flag stays as the scripted equivalent):
  PUBLIC → one short screen — recommended as
  an optional PR reviewer, comments-only
  config, the training-terms disclosure in
  plain words, the Learnings opt-out explained
  as a SEPARATE switch (stops stored Learnings
  embeddings; does not change the open-source
  training carve-out) — then "Enable
  CodeRabbit? [y/N]", default No (a hosted
  service with training terms is a consent
  question, not a formatting default); PRIVATE
  → no recommendation, the paid path as
  information only; UNKNOWN → ask or warn,
  never assume public. On yes: seed config +
  checklist, print the one manual step (the
  GitHub App install). Background: init and
  setup grew from different jobs (init =
  per-repo scaffolding + hooks; setup =
  per-person pattern list, later also the
  defaults offer) and setup ended up holding
  two scopes at once; the seam sits where a
  new user will not find it — a user who runs
  only init never meets the pattern interview.
  STRATEGY CHECK: the owner sent this shape to
  the primary reviewer for a strategy-only
  second look (2026-12-07, separate from the
  v0.5 code packet); feedback returns under
  the direct-loop trial and is dispositioned
  with the amendment's build, not before.
  STRATEGY FEEDBACK RECEIVED (2026-12-07;
  filed at review/feedback/2026-12-07-v050-
  strategy-feedback-ns42.md): `start` endorsed
  decisively over chaining + signposting, with
  one design sharpening and one disagreement.
  Sharpening: start is a CHECKLIST WITH A
  MEMORY, not a wizard — every run opens and
  closes with the same fixed checklist (each
  line DONE / ASKED NOW / SKIPPED AND WHY /
  COULDN'T CHECK); idempotent + resumable as
  an explicit commitment. Skip taxonomy:
  verifiably-done may skip asking but never
  skip stating; answered-but-decaying state
  (visibility, provisioning) is RE-VERIFIED
  every run with changes surfaced; uncheckable
  items are noted on the CLOSING checklist,
  not mid-run; presence is not correctness —
  check content where cheap, else the line
  says "found," not "verified," and known-
  unchecked items (hook firing, tooling
  currency, pattern-list contents) appear as
  such. Wording discipline: "a ruleset is
  present," never "this repo is protected."
  Detection scopes to the tooling checkout
  start runs from, named on the checklist.
  Naming `start` endorsed (init-as-front-door
  rejected); every closing teaches resumability
  ("run start again — it picks up what's still
  open"). DISAGREEMENT (registered, for the
  owner's ruling at build time): the hosted
  scope is the riskiest part of the door —
  ship local-first with the hosted section
  VISIBLY SEPARATED on the checklist (own
  heading, own "needs gh" note), not
  interleaved as steps of one flow.
  OWNER RULING on that disagreement
  (2026-12-07): the reviewer's separation is
  adopted, behind the same door — the flow is
  local-first, and at the end of the local
  questions a clearly delineated hosted
  section ASKS ("set up CI on your hosted
  repo?") rather than interleaving. The
  section must state plainly, in two lists,
  what CI DUPLICATES (the local checks re-run
  server-side as an unbypassable backstop,
  with released tooling) and what is GENUINELY
  NEW in CI (ruleset enforcement that cannot
  be bypassed locally, checks on machines
  without the tooling, map refresh write-back,
  the dashboard). The owner's use case wants
  both scopes when setting up either — the
  door offers both; the delineation, not a
  scope cut, is the fix. FRONT-DOOR NAME
  STILL OPEN (2026-12-07): `start` vs
  generalizing `setup` (the incumbent
  questionnaire name); this entry's `start`
  is a placeholder until the owner rules.
  NAME NARROWED (owner, 2026-12-07, later):
  `start` is out — the choice is now
  generalizing `setup` vs NO WORD AT ALL
  (bare `repo-kit` as the front door). Note
  for the bare option: today a bare
  invocation is an argparse error (exit 2,
  the 13 job names in braces) — the least
  friendly landing the CLI has, and nothing
  relies on it; --help stays the full
  reference either way. A bare run would
  print the live-computed checklist
  (read-only when non-interactive; at a
  terminal it offers to fill the gaps) — no
  hints FILE: a generated file would need
  refresh machinery to stay true, and a
  computed checklist is true by construction.
  Decision still open. REFINED (owner,
  2026-12-07, later still): the owner's
  current leaning is a HYBRID — bare
  `repo-kit` prints the checklist as a
  READ-ONLY status surface, headed by the
  routing line: when the repo is configured,
  "run `repo-kit setup` to change any of
  this" (plus, for anything setup does not
  surface, the named config file to edit);
  when nothing is configured yet, it prints
  the blank checklist and "run `repo-kit
  setup` to start". `setup` stays the action
  and change surface; bare is how you SEE
  where you stand. The open choice is now:
  setup-as-the-door vs this hybrid vs bare
  as the full door. Reviewer feedback on the
  shape requested 2026-12-07. REVIEWER
  FEEDBACK RETURNED (2026-12-07; full text at
  review/feedback/2026-12-07-ns42-frontdoor-
  shape-feedback.md): C's surface + A's
  scope — bare = see (read-only, fast, never
  prompts, exit 0 for every reportable state
  incl. not-a-repo as one guidance line;
  header routes to setup, one line routes to
  --help; hosted lines check fast or print
  "not checked" with the reason), setup =
  change (the FULL door incl. the separated
  hosted section). B rejected outright
  (prompts/side effects on the most
  accidental invocation). The see/change
  split does NOT recreate two-doors: that
  problem was two ACTION doors with silent
  skips; bare changes nothing. Design rule
  proposed: every checklist line changeable
  by exactly one of {setup, a named file edit
  the line itself names} — a third route is a
  smell to surface. Blank-state requirements:
  neutral "nothing here yet" header,
  top-level items only, the routing line the
  strongest element on screen. OWNER RULED
  (2026-12-07): ADOPTED — C's surface + A's
  scope. Bare `repo-kit` = status (read-only
  checklist), `repo-kit setup` = the full
  door. ONE PLACEMENT CHANGE from the
  reviewer's draft: the routing lines go at
  the BOTTOM of the checklist, not the top —
  a terminal leaves the user's eyes at the
  bottom of the output when the command
  finishes; a header line forces a scroll
  back up. Both footer lines ride there: the
  setup route ("run `repo-kit setup` to
  start / to change any of this") and the
  --help reference line. Blank-state
  requirements stand (neutral header,
  top-level items only; the footer routing
  line is the strongest element). SAME
  RULING, --help: today `--help` prints the
  full argparse docstring wall (all thirteen
  jobs, unabridged) — a reference dump, not
  help. With this item, `--help` becomes a
  CURATED, SUCCINCT surface: what repo-kit
  is in one or two lines; the two everyday
  commands (bare for status, setup for
  change); the power commands grouped by job
  with one line each; two or three examples;
  per-command `--help` remains the full
  reference. The builder drafts the text;
  brevity is a requirement, not a hope.
  HELP DRIFT + STATE VISIBILITY (owner,
  2026-12-07, same ruling): verified today —
  per-command `--help` works (argparse flag
  help lives beside the argument definitions;
  packet's is review_packet.py's own), but
  the command-level prose all comes from the
  one hand-written module docstring, pinned
  only for the job COUNT ("thirteen jobs") —
  the prose can drift silently. Build
  requirements: (1) single-source the command
  table — one registry (name, handler,
  one-line summary, state line) from which
  the parsers AND the curated --help are
  both generated, plus a suite case asserting
  registry, parsers and help agree; (2)
  every command's --help ends with a State
  line naming where its state lives. There
  is NO single per-repo config file (owner
  asked): declared commands + the installed-
  defaults marker live in repo-kit.toml (the
  hand-editable file); checks off/on and
  adoption declines live in git config
  (repokit.disabled-checks /
  repokit.declined-adoptions, inside
  .git/config); pattern lists live in the
  TOOLING checkout (per person, not per
  repo). The bare checklist's lines name
  their store the same way — this extends
  the reviewer's two-routes rule: the route
  a line names is setup or the NAMED store.
  BUILT (2026-12-07 overnight, v051 worktree;
  commits 1719a4f, 18bf4cf, 2907ffc, b0a10b2,
  05ae377): (1) one REGISTRY in
  install/repo-kit (name, handler, one-line
  summary, group, State line) generates both
  the subparsers and the curated top-level
  --help (~35 lines: 2-line intro, Everyday =
  bare + setup, power commands grouped, 3
  examples); the docstring wall is no longer
  the help source; every command's --help
  ends with its State line (packet's via an
  epilog in review_packet.py); the fixpass
  Q2 pin migrated to the registry form.
  (2) Bare `repo-kit` = cmd_status: read-only,
  never prompts, no gh/network (hosted lines
  print "not checked" + why), exit 0 for
  not-a-repo and blank states, exit 1 only
  on a real error (corrupt repo-kit.toml);
  lines state done / not done / found (never
  "verified"; "a ruleset present," never
  "protected"), each naming its store;
  blank state = neutral header, top-level
  items only, footer routing lines at the
  BOTTOM. (3) `repo-kit setup` = the full
  door: scripted paths keep legacy behaviour
  for the flagged operations (never chain);
  a flagless non-interactive setup now also
  prints the opening/closing checklists and
  the hosted skip note (v0.5.1 fix pass,
  Minor 4: the earlier "exactly" overclaimed
  — the checklists and skip note are new
  output on that path, benign but not
  legacy-identical); the interactive
  door runs opening checklist -> person
  scope (interview only when no list) ->
  repo scope (init when missing, defaults
  offer with its re-ask rule) -> hosted
  section separated and LAST (DUPLICATES vs
  GENUINELY NEW lists, local-only detection
  blind spot stated, provision offered by
  routing to cmd_provision; uncheckable =
  skipped-with-note on the closing
  checklist) -> closing checklist +
  resumability line. Flags: --local-only,
  --hosted-only, --ci/--no-ci, --variant,
  --coderabbit/--no-coderabbit. (4)
  CodeRabbit in the hosted section: public
  -> disclosure screen then Enable [y/N]
  default No, seeds via the ns-22 path and
  prints the App step as not-verified;
  private -> information only, seeds nothing
  (deliberately unlike init --coderabbit,
  which seeds the checklist); unknown ->
  warn, never assume public. (5) Pre-
  existing init wart fixed en route
  (b0a10b2): merge_gitignore's separator made
  init's first re-run rewrite its own
  .gitignore; now byte-stable. No third
  route found — every checklist line routes
  to setup or its named store. Suite
  671/21/7 vs 636/21/7 pre-item (delta
  exactly the +35 frontdoor cases; failures
  byte-identical sandbox family);
  check_pins 0.
- [ ] ns-43 · QUEUED AMENDMENT (owner-ruled
  2026-12-07; the v0.5.1 queue is ns-41 +
  ns-42 + ns-43 + ns-44, building after the
  v0.5 review loop closes): a fifth,
  user-owned slot in repo-kit.toml — one
  optional `custom` key beside format-check /
  lint / build / test, for tooling that maps
  to none of the four (a bespoke scanner, a
  docs checker, a house formatter in check
  mode). Same contract as the other slots:
  runs after test, exit code decides, output
  surfaces in the report and the stamp's
  repo-checks record. Absent unless the user
  writes it; never asked about in setup or
  start; maintained entirely by the user (two
  customs chain inside the one slot with &&).
  Unknown keys OTHER than custom keep failing
  closed — the typo protection is the point.
  Explicitly NOT a plugin/hook system: one
  extra key in the existing tier, no new
  mechanism (owner ruled out a second hook
  system 2026-12-07).
  BUILT (2026-12-07 overnight, v051 worktree;
  commits b952069, 5f30b94, f2264a0):
  tools/repo_checks.py keeps SLOTS = the four
  ecosystem slots (drift/adoption speak only
  of those — custom has no ecosystem source
  and is never drift-noticed) and adds
  DECLARED_SLOTS = SLOTS + ("custom",) in run
  order: discovery, the declarations seam and
  run_declared all use it, so custom runs
  after test with the identical report shape
  inside the repo-checks record (stamp still
  eight checks). Unknown keys still fail
  closed, the error now listing all five
  keys. defaults_offer validates custom via
  DECLARED_SLOTS, composes/adopts only the
  four, and preserves a custom line exactly
  as written (never re-quoted). Agent mode:
  a declared custom is not drift and never
  executes (ADR-001, no new behaviour).
  review_packet's check-lines surface a
  declared custom (builder judgement call:
  a reader surface enumerating the toml keys
  must not hide a declared check). README
  gains "The custom slot" — hand-written
  only, never offered by setup, && chaining,
  typo protection retained. Suite 699/21/7
  vs 671/21/7 (delta exactly +28; failures
  identical sandbox family); check_pins 0.
- [ ] ns-44 · QUEUED AMENDMENT (owner-ruled
  2026-12-07; v0.5.1 queue, same sequencing):
  per-check ADVISORY state — the missing
  middle rung between the one-push override
  and --off. Today a check either blocks
  (patterns, gitleaks, hygiene, shellcheck,
  osv-scanner, repo-checks) or is report-first
  by the kit's design (duplication,
  complexity), or is off entirely (does not
  run, findings lost). Advisory = the check
  still runs, still prints everything it
  found, but its failure does not block the
  push. Motivating failure mode: one check
  false-positives a user during setup, before
  they have gotten any value, and they
  uninstall the whole kit — advisory is the
  pressure valve that keeps the other checks
  alive. Shape: `repo-kit checks --advisory
  NAME` / `--blocking NAME` beside --off/--on,
  same per-repo config store; defaults exactly
  as shipped (blocking class blocks,
  report-first stays report-first); NO setup
  or start question — it is a deliberate
  hand-flip for a user who has hit the wall.
  Guardrails: the downgrade is recorded in the
  stamp and printed in the report as
  advisory-with-findings (an accepted,
  recorded weakening, the coverage-gap
  pattern — never silent); one caution line at
  the moment of choice for the secrets checks
  (warning where the choice is made, not a
  per-push nag); AGENT MODE IGNORES advisory
  exactly as it ignores --off (ADR-001 — in
  agent mode this is the supervisor's
  province). Downgrade-only in v0.5.1:
  promoting a report-first tier to blocking
  is out of scope unless a real case asks.
  BUILT (2026-12-08, v051 worktree; commits
  a49069e, 793e5ca, 3801b85): config key
  repokit.advisory-checks (sibling of
  repokit.disabled-checks). `repo-kit checks
  --advisory/--blocking` through the ns-42
  registry; the dispatcher runs an advisory
  check, prints its findings, and does not
  stop the push; gate_report gains the stamp
  status advisory-with-findings (verdict +
  stamp lines name the downgrade an accepted,
  recorded weakening, never a pass; the check
  counts as ran). One caution line at the
  moment of choice when a secrets check
  (patterns/gitleaks) newly becomes advisory.
  Agent mode ignores the advisory list
  exactly as it ignores --off, and says so;
  agent-mode failures record as plain failed.
  Off wins over advisory, and the stamp says
  so. --advisory/--blocking on a report-first
  tier refuse (exit 2, no change). Uninstall
  also removes the advisory list; bare status
  shows advisory checks when any are set.
  Suite 725/21/8 vs the 699/21/7 baseline —
  failure set byte-identical (sandbox
  family); the config-persistent gate cases
  are probed skips here (shim strips
  repokit.* config), CI-genuine; check_pins
  exit 0. Verified independently by the
  coordinator (full suite re-run).
- [x] ns-45 · v0.5.1 ROUND — OWNER DIRECTIVE
  (2026-12-07, overnight): build the ruled
  queue — ns-41 (fresh reviewer packet +
  last-review-point rename), ns-42 (bare =
  status, setup = full door, as RULED with
  footer routing lines, registry-generated
  curated --help, State lines), ns-43 (custom
  slot), ns-44 (advisory checks) — in the
  v051 worktree (branch v051, based on the
  v0.5 head), WITHOUT touching the frozen
  v0.5 deliverable tree in the main staging
  worktree. The owner has NOT yet applied
  the v0.5 patch; the round's deliverable is
  a patch based on the v0.5 tree, stacked
  behind his apply (tree-verified the same
  way; divergence in his apply reconciles
  like the v0.4.9 follow-up did). Working
  arrangement for the night: builder and
  reviewer iterate directly (standing
  direct-return); anything needing an owner
  DECISION is queued in this round's record
  for the morning, never decided by the
  builder; everything decision-free moves.
  VERSION handling: this branch does NOT
  bump VERSION or pins — the version number
  for the round is set at its own close-out,
  with the pin pairing done in the same
  commit this time (RELEASING.md step 1).
  PROGRESS: baseline (2e78aaa) suite 608/21/7,
  check_pins 0. ns-41 BUILT + verified
  (636/21/7, check_pins 0) — see ns-41 entry.
  ns-42 BUILT + verified (671/21/7,
  check_pins 0) — see ns-42 entry. ns-43
  BUILT + verified (699/21/7, check_pins 0)
  — see ns-43 entry. ns-44 BUILT + verified
  (725/21/8, check_pins 0) — see ns-44
  entry. ALL FOUR ITEMS BUILT. Queued owner
  decisions: none so far.
  BLOCKER RAISED AND LIFTED (2026-12-08):
  the ns-44 builder's first exec in this
  worktree triggered a system execution-risk
  notice (recorded here at ~00:09 ET; the
  builder stopped before any change, HEAD
  and tree verified unchanged). The owner
  investigated (the flagged command was the
  builder's opening cd + branch + ls) and
  EXPLICITLY APPROVED executing code / git
  operations in this worktree on 2026-12-08;
  ns-44 was then built per its entry. Next:
  the round packet (base 2e78aaa) and the
  review loop.
  REVIEW (2026-12-08): the round packet
  (2e78aaa..f209006) returned NEEDS FIXES —
  4 majors, 5 minors. Disposition at
  review/feedback/2026-12-08-v051-disposition-primary.md
  (local-only review folder). QUEUED OWNER
  DECISION (Major 4, from that review): the
  fresh-reviewer packet builds its body from
  the WORKING TREE but stamps HEAD's commit
  and tree SHA in its header, so with
  uncommitted edits the provenance claim is
  false. Options: (a) read the committed
  tree like every other packet type
  (reviewer's recommendation), or (b) keep
  working-tree reads and re-stamp the header
  honestly, dropping the tree line. NOT
  decided by the builder; no fix attempted.
  FIX PASS (2026-12-08, everything except
  Major 4): Major 1 — the CodeRabbit
  question is now reached by a plain
  interactive setup (call condition:
  not --no-coderabbit and (--coderabbit or
  interactive)), with pty suite cases for
  the yes and no answers. Major 2 —
  RECONCILED: the code returns 2 on the
  fresh+range and cmd_checks refusals
  (verified by direct runs); the suite's
  expect_rc "1" asserts any-non-zero by its
  own definition, so the cases passed and
  the packet rendering misled; the four
  refusal cases now pin exactly 2 via a new
  expect_rc_exact helper. Major 3 — first
  suite case reaching the door -> provision
  route (stub gh, --ci): provision runs with
  the parsed OWNER/REPO and variant A; the
  hand-built Namespace matched every args.*
  read, no gap exposed. Minors 1/2/3/5 —
  single-quoted TOML declarations now read
  by _check_lines (+case); the b0a10b2
  discriminating case added (init twice,
  block-only .gitignore, byte-identical);
  blank-state parenthetical now says "no
  repo-kit hook"; the cmd_checks caution is
  computed after both loops, so a
  self-undone downgrade prints none.
  Minor 4 is the ns-42 wording narrowing
  above. Suite 743/21/8 vs the reconciled
  725/21/8 baseline — delta is new cases
  only (+18), the failure set is
  byte-identical (the sandbox hook family);
  check_pins exit 0. Fix packet follows
  (base f209006).
  CONFIRMATION (2026-12-08): the fix packet
  (packet-20261208-143235-f209006-to-0c93448.md)
  returned SAFE TO MERGE from the primary
  reviewer. The reviewer withdrew Major 2
  without qualification as their own error
  (the expect_rc contract is 0-vs-non-zero;
  the round's original numbers were citable
  all along) and noted the exact-2 pinning
  as a landed precision improvement. Majors
  1 and 3 and Minors 1-5 verified fixed.
  The ONLY open item in the round is the
  Major 4 owner decision queued above.
  MAJOR 4 RULED + IMPLEMENTED (2026-12-08):
  the owner ruled option (a) — the fresh
  packet reads the committed tree at HEAD,
  the reviewer's recommendation.
  assemble_fresh and its helpers (_load_adrs,
  _check_lines) now source everything —
  descriptor, PLAN.md, adr/, the codebase
  map, the snapshot, check declarations,
  planning documents — from the committed
  tree at HEAD, via the same git show /
  ls-tree reads the diff packets use; the
  header gained an explicit Contents line
  ("the committed tree at the commit above —
  uncommitted working-tree changes are NOT
  included"), and the working-tree reader
  is gone. Discriminating cases: an
  uncommitted PLAN.md edit is absent from
  the packet and present once committed;
  the two key cases FAIL against the
  pre-fix code (proven by running the new
  cases on the pre-fix tree). Suite
  749/21/8 vs the 743/21/8 baseline
  re-established this run at 714d669 —
  delta +6, all of them the new cases; the
  21-failure set is name-for-name identical
  (the sandbox hook family); check_pins
  exit 0. Next: a confirmation packet for
  this item alone (base 0c93448), then the
  close-out.
  POST-CONFIRMATION NIT FOLDED (2026-12-08):
  the reviewer's addendum flagged that the
  planning-documents loop passed the
  committed read straight to raw.rstrip()
  with no None guard — a committed BINARY
  blob under a root-level .md name reads
  back as None (file_text_at) and crashed
  assemble_fresh with AttributeError. The
  reviewer called it non-blocking and
  waived a packet for it. Fixed at close-out
  per the owner's fix-first rule: the file
  is routed to the packet's Not included
  section, named with the reason (not text —
  the committed file is binary), and the
  caller's notes carry the omission too.
  Discriminating suite case: a committed
  binary BINDOC.md — the fresh packet
  generates cleanly and names it; the
  pre-fix code crashes on the same fixture
  (proven directly). Suite 753/21/8 vs
  749/21/8 — delta +4, all of them the new
  case's assertions; the 21-failure set is
  unchanged (the sandbox hook family);
  check_pins exit 0.
  ROUND COMPLETE (2026-12-08): close-out
  commit 1c03152 — VERSION 0.5.1 with ALL
  pin copies paired in the SAME commit
  (RELEASING.md step 1; check_pins exit 0
  after it). All four items built and
  verified (ns-41, ns-42, ns-43, ns-44);
  the review loop closed: round NEEDS
  FIXES → fix pass SAFE TO MERGE → Major 4
  ruled (a) by the owner, implemented, and
  confirmed SAFE TO MERGE — the round is
  reviewer-clean — and the post-confirmation
  nit is folded above. Final suite 753/21/8
  (the 21 the sandbox hook family;
  CI-genuine on the owner's run).
  Deliverable: repo-kit-v051.patch, the
  diff 2e78aaa..HEAD, tree-verified against
  the v0.5 tree the same way as v0.5,
  stacked behind the owner's v0.5 apply —
  which has NOT yet happened. His apply of
  both rounds, the PRs, and the v0.5.1 tag
  (finish-release) remain owner-side steps.

- [ ] ns-46 · PROPOSAL (owner direction, 2026-12-08):
  ONE AGENTIC-LLM ENDPOINT HOOKUP for the kit. Every
  agentic consumer in the kit needs an LLM endpoint;
  today each would grow its own provider research, key
  handling, and config. The direction: setup offers ONE
  free, low-friction default in the OpenCode Zen mould —
  the user creates one free account, generates one key,
  and repo-kit setup stores that one endpoint + key once.
  EVERY agentic consumer then wires to that single
  configured endpoint: PR-Agent provisioning (ns-23),
  the ns-30 agentic review module, and generated
  project-state BLUF / digest text (the ns-31 digest
  discipline's generated summaries). Power users can
  override the endpoint PER FUNCTION — a stronger model
  for review, a weaker/cheaper one for summaries — the
  swappable-components rule: the brokered default is a
  default, never a lock-in. Design questions this raises
  (endpoint storage shape, per-function override keys,
  what setup asks vs detects, how a consumer declares
  "needs an endpoint") are worked in the ns-23 spike
  first; anything that blocks there is queued as an
  owner DECISION, not decided by a builder. NO build of
  this item in the next-round pass beyond this record
  and the design questions the ns-23 spike surfaces.
- [x] ns-47 · NEXT ROUND (owner directive, 2026-12-08,
  autonomous day run): worktree repo-tooling-next,
  branch next-round, based on the v0.5.1 final head
  (6910895); the main staging and v051 worktrees are
  frozen deliverables and are not touched. Work order,
  from the named deferrals in the owner's reviewed order
  of consequence: ns-18 SAST / regression detectors
  (spike first under the tool-evaluation rule; build
  under the pipeline trial if a clear winner emerges);
  hadolint + typos (ns-26 candidates; abbreviated spike,
  reputation/CVE still required); Trivy image/IaC tier
  (spike; build only if decision-free in the dispatcher
  shape); ns-23 PR-Agent (spike + design against ns-46;
  build only decision-free parts); then, only if the
  above are done or decision-blocked: ns-19, ns-20
  design, mutation scoring spike. PIPELINE TRIAL
  (owner-approved experiment, this round): for each
  build item, a dedicated test-writer agent (NOT the
  builder) writes acceptance suite cases FIRST from the
  item's PLAN entry + public interfaces only, committed
  separately before any implementation; a different
  builder agent implements against them and may NOT
  edit the test-writer's cases (an edit is a defect; it
  may add its own cases under clearly separate names);
  the coordinator holds back 2-3 of the test-writer's
  sharpest cases before the builder starts and runs
  them after the build as the grading set. CATCH
  METRICS are recorded per item in this entry: cases
  written, failures against the builder's first complete
  implementation (the catch count), held-back results,
  builder-added cases. The trial is judged on catches.
  Baseline at 6910895: suite 753/21/8 (the 21 the
  sandbox hook family), check_pins exit 0. (That
  baseline was the 051 worktree's run; THIS worktree's
  own baseline failure set, recorded at ns-18 in this
  same round, was 22 — the 21 hook family plus the
  map-refresh drift case. The conflation is corrected
  in the FIX PASS record at the end of this entry.) This round
  does NOT bump VERSION or pins (close-out, after
  review). PROGRESS: ns-46 logged. ns-18 BUILT + verified
  (see the ns-18 entry for the spike outcome, the
  build record, and the pipeline-trial catch
  metrics). Trivy: spike complete — IaC-misconfig
  half fits offline (Rego checks embedded in the
  binary), image-vulnerability half does NOT (needs
  a ~140 MB DB rebuilt every 6h); 8 scope decisions
  (D1-D8) queued in this round's decision list, so
  Trivy is DECISION-BLOCKED this round; the spike
  also corrected the incident record (poisoned
  versions are 0.69.4 AND the Docker Hub-only
  0.69.5/0.69.6; pin floor 0.71.1 per
  CVE-2026-55092). ns-23: spike + design complete —
  PR-Agent is community-owned (MIT, v0.49.0) and
  LiteLLM accepts OpenAI-compatible endpoints, but
  endpoint+key are host-only (repo config cannot
  set them); ns-46 CORRECTION from the spike: the
  OpenCode Zen FREE tier is not usable from
  non-OpenCode clients (403 FreeTierError; the
  workarounds are fingerprint-spoofing proxies,
  rejected under the honest-claims rule) — the
  one-broker shape survives, the default model
  becomes a paid-but-cheap Zen model unless the
  owner rules otherwise (DECISION D1, blocking for
  ns-23's build; decision-free parts identified in
  the spike). ns-26 (hadolint + typos) BUILT + verified:
  hadolint 2.16.1 and typos 1.53.0 pinned with
  verified sha256s (hadolint from its release
  checksums file, binary run; typos from GitHub
  asset digests, binary run); wrappers
  91-hadolint.sh / 92-typos.sh, both BLOCKING
  tiers over committed-range blobs, applicability
  first, coverage-gap matrix like the other
  tiers; canonical checks 9 -> 11. PIPELINE-
  TRIAL METRICS: test-writer 148 assertions
  (pre-implementation 27/111/2); builder's first
  complete implementation 138/0/2 — committed-case
  catches 0 again. THE TRIAL'S HEADLINE CATCH
  came from the held-back set: 1 of 3 held-back
  cases FAILED against the finished build —
  in agent mode the typos tier honoured a repo-
  committed _typos.toml blessing, because the
  config file was extracted as a scan TARGET
  (it is itself a changed text file) and the
  engine discovered it in the extraction root;
  the agent could bless its own typos. Root-
  caused and fixed (8a1877f: in agent mode,
  config-named files are never extracted under
  a discoverable name), regression cases added
  (9 assertions; proven to fail with the fix
  stashed), held-back case re-run green.
  Hadolint verified NOT to share the bug (its
  config is never a scan target). Full suite
  with all engines provisioned: the failure set
  is this worktree's baseline 22 (the 21-case
  sandbox hook family + the map-refresh drift
  case; named in full in the FIX PASS record).
  MUTATION SCORING: spike complete (ns-21
  family) — mutmut recommended as a CI-only,
  report-first, changed-functions-only tier,
  gated on a one-run prototype against this
  repo (proceed only if changed-only <= ~5 CI
  minutes and >= ~50% of survivors actionable);
  Cosmic Ray dropped (dominated; mutates the
  measured tree on disk); StrykerJS deferred
  by name for a future JS/TS tier (pin floor
  8.6.1 — CVE-2024-57085 fixed there; dashboard
  reporter never default-on). No build this
  round; adoption is an owner-visible spike
  outcome, not a builder decision. ns-19 in
  flight under the trial. Remaining entries
  ns-19 BUILT + verified (pipeline trial):
  test-writer 81 assertions (pre-implementation
  13/67/1); builder's first complete run 80/0/1 —
  committed-case catches 0 for the third item
  running. Shape: tools/self_modification.py
  (range path classification over committed
  blobs; deletions count; exit 0/1/2), a
  dispatcher step in hooks/pre-push (NOT a 12th
  canonical check — canonical stays 11), stamp
  gains self_modification + self_modification_
  paths alongside the check records, report
  attention carries the escalation lines.
  Personal mode: escalation printed, push
  proceeds. Agent mode: push BLOCKED, and the
  one-push override neither bypasses nor is
  consumed by the block (non-consumption pinned
  by a suite case in the FIX PASS below — it
  holds by construction: the block exists only
  in agent mode, where the pattern tier never
  honours the allowance). Full suite, all
  engines provisioned: 1092/22/11 — the 22 are
  this worktree's baseline failure set (21 hook
  family + the map-refresh drift case; named in
  the FIX PASS record). Held-back
  grading for ns-19: the grading file was lost
  when /tmp was wiped mid-round (the spike
  reports went with it; their substance is
  recorded here and in the round report). The
  three held-back scenarios (workflow deletion,
  both-direction committed-vs-working scoping,
  agent override non-bypass) are ALSO pinned
  by committed cases in the section, all green,
  so the loss is duplication, not coverage.
  ROUND STATE: everything buildable without
  the owner is built (ns-18, ns-26 pair, ns-19);
  Trivy and ns-23 are decision-blocked (queues
  below); ns-20 is design-only with its ruling
  queued; mutation is a spike outcome. Next:
  the round packet (base 6910895) and the
  review loop. OWNER-SURFACED FIX (2026-12-08,
  from the owner's first self-install of the
  0.5.1 front door on the kit's own repo): the
  setup language step's heading claimed
  detection over the full five-language menu,
  which read as "it detected every language" on
  a repo where nothing was detected. Fixed
  (7d76436): the step prints "Languages:" and,
  before the menu, either the detected
  languages with their evidence or "None
  detected from the repo's marker files."
  Detection logic unchanged; 4 suite
  assertions pin both renderings.
  DECISIONS QUEUED FOR THE OWNER
  (none decided by builders): (1) ns-46/ns-23
  D1 — the endpoint broker's default: Zen
  paid-but-cheap default model (spike
  recommendation; free tier is OpenCode-client-
  only), vs another free-default provider, vs
  no default (bring-your-own only). (2) Trivy
  D1-D8, headline: image scope = misconfig-
  only / +vuln-with-supervisor-DB-cache /
  CI-only; IaC on by default vs opt-in; pin
  floor 0.71.1 + Sigstore verification bar.
  (3) ns-20: stacked-rulesets approximation
  vs one-approver v1 vs drop. (4) ns-23's
  remaining design decisions (secret name /
  scopes / local-scope shape) — worked from
  the spike once D1 lands. (5) Mutation:
  adopt mutmut CI-only tier behind the
  prototype gate, or leave as spike.
  FIX PASS (2026-12-08, primary review of
  6910895..46675d9: needs fixes — 5 major, 3
  minor, 3 nits. Disposition written before any
  change: review/feedback/2026-12-08-ns47-
  disposition-primary.md). Outcomes:
  (1) MAJOR, typos pyproject.toml channel —
  ACCEPTED, premise verified against real typos
  1.53.0 (a [tool.typos] blessing in a changed
  pyproject.toml suppressed findings in agent
  mode): pyproject.toml joins the typos tier's
  repo-config names (agent mode never extracts
  it, even as a scan target; personal mode
  extracts and honours it) and self_mod's
  check-configuration names.
  (2) MAJOR, ns-19 prefixes — ACCEPTED, fix
  option (a): hooks//tools//install//tests/
  classify only when the pushed repo is
  recognisably the tooling repo (BOTH markers,
  install/repo-kit + hooks/pre-push, in the
  range's tip or base tree); universal sets
  unchanged in every repo. Existing selfmod
  fixtures re-fixtured to carry the markers.
  (3) MAJOR, suite framing + stale map —
  ACCEPTED and corrected above: the round's
  "baseline" was the 051 worktree's run; this
  worktree's failure set was 22 all along (21
  hook family + the map-refresh drift case),
  name-identical at round end and re-verified
  first-hand in this pass (pre-fix run:
  1097/22/11, same sets). The 11 round-final
  skips, named: preface foreign-hook cases;
  defaults decline-persisted / decline /
  push-prompt cases; the --off cases of osv,
  duplication, complexity, advisory
  (config-persistent), sast, hadolint, typos —
  the last three are the new tiers' additions,
  same sandbox species. The two v0.5.1 CI
  harness fixes (map-refresh derive-don't-
  hardcode + plant-landed assertion + FAIL-form
  sibling grep; advisory grep on the fixture
  filename both drivers print) are reconciled
  into this branch here — the map-refresh case
  was the inherited 22nd failure. The committed
  codebase map (stale at ef22c4a, none of the
  round's new files) is regenerated at this
  pass's head and committed on its own.
  (4) MAJOR, override non-consumption —
  REBUTTED as a defect (the block is agent-mode
  only; in agent mode ci_checks never honours
  or consumes the allowance, so a blocked push
  cannot have spent it), ACCEPTED as a pinning
  gap: the suite now asserts the allowance file
  survives the blocked push.
  (5) MAJOR, ENV_TOOLS — ACCEPTED: hadolint +
  typos entries added; a suite case asserts env
  names every binary a canonical check needs.
  (6) MINOR, hadolint subdir config — ACCEPTED
  (premise verified against real hadolint
  2.16.1: discovery is cwd-based; a subdirectory
  config is not found from the extraction root):
  the header promise is narrowed to the root
  config; no case pinned the wider claim.
  (7) MINOR, sast JS rule — ACCEPTED: the ESM
  import forms (destructured + default) are
  added and verified against real opengrep
  1.33.1, including the other-module negative.
  (8) MINOR, hand-fed "all eight" records —
  ACCEPTED: section_report's three cases and
  section_map's stamp case now feed and expect
  all eleven. (9) NITS — ACCEPTED: _is_dockerfile
  is case-insensitive throughout (one rule);
  sast's all-over-limit branch says "nothing
  was scanned"; the paperwork losses are
  discharged by the process fixes below.
  PIPELINE for the pass: a separate test-writer
  wrote the findings 1/2/5 cases from the
  finding texts only, committed before the
  fixes (pre-fix: 21 of the new assertions
  fail, all guards pass; source preserved at
  review/fixpass-ns47/testwriter-cases.sh).
  TRIAL JUDGEMENT repairs, adopted as standing
  process from this pass on: (i) held-back sets
  and spike reports live in the worktree's
  review/held-back/ (durable, builder-invisible),
  never /tmp; (ii) "first complete
  implementation" is measured with real engines
  provisioned; (iii) catches are reported by
  source (committed / held-back / real-engine).
  Metric correction, accepted: ns-18's
  --metrics=off catch belongs to the
  test-writer's real-engine cases (it surfaced
  only once the real engine was provisioned,
  after the stub-stage measurement), and the
  round's committed-case framing is corrected
  accordingly — the catches that landed this
  round were the held-back set's (1) and the
  real-engine cases', not the committed stub
  stage's.
  CI ENUMERATION (the review's not-established
  item, investigated): the reusable gate
  workflow does NOT enumerate the canonical
  tiers (gitleaks + workflow lint + ci_checks
  format/warnings only; no divergence from
  this round). self-gate's this-prs-gate globs
  tools/checks/*.sh, so the three new wrappers
  DO run in CI — but the job installs none of
  opengrep / hadolint / typos, so on an
  applicable PR they would fail as unconfirmed
  coverage gaps. CLOSE-OUT OBLIGATION: add the
  three pinned, hash-verified install steps to
  this-prs-gate with the round's release
  (check_pins verifies the inline hashes when
  they land), mirroring the v0.5 OSV precedent.
  POST-FIX VERIFICATION (this pass, this
  worktree, all engines provisioned): full
  suite 1152/21/11 — the failure set is now
  exactly the 21-case sandbox hook family,
  named above (the map-refresh drift case is
  fixed and no longer fails); the 11 skips are
  the named set above, unchanged. Pre-fix the
  same run was 1097/22/11. check_pins exit 0.
  The fix packet (base 46675d9) goes to the
  primary reviewer under the direct-return
  arrangement; close-out (VERSION + pins) waits
  for the confirmation, as does the this-prs-
  gate install-steps obligation above.
  FOLLOW-UP FIX (2026-12-08, the reviewer's
  fix-pass verdict on 46675d9..767df3c): findings
  1-9 all CLOSED; needs fixes narrowly — one
  MINOR + one NIT, both introduced by the fix
  pass itself. MINOR: the finding-2 marker
  scoping made self_modification.classify()
  return None for tooling-prefix paths unless
  tooling=True, but gate_report.render_report
  re-derived each dispatcher-forwarded path's
  label with the plain call — a tooling-repo
  push touching tools/x.py rendered its report
  attention line with an EMPTY set label
  ("tools/x.py () — mandatory human review")
  while the dispatcher and the stamp were
  correct. Fixed with the reviewer's option 1:
  gate_report._selfmod_label falls back to
  classify(path, tooling=True) when the plain
  call returns None (safe: the dispatcher
  forwards only paths it already classified as
  matched, so the fallback can only label an
  existing escalation, never invent one).
  Pinned by a new dispatcher case in
  section_selfmod: a marker-carrying repo
  changing tools/x.py under the security
  profile — the report attention line must
  name "(gate tool)" and no empty label may
  render; both assertions failed pre-fix and
  pass post-fix. NIT: sast-rules/javascript.yml
  — the ESM import branches covered double
  quotes only and the namespace form was
  unmatched; the destructured / default import
  branches now cover both quote styles,
  import * as $CP branches (both quote styles)
  were added, and the rule comment was widened
  to match the patterns exactly. Verified
  against real opengrep 1.33.1: 9 positive
  forms (require destructured / namespaced /
  direct; import destructured / default /
  namespace across both quote styles) each
  match once; an exec bound from another
  module, a local-module namespace import, and
  spawn on a child_process binding each match
  zero. POST-FIX VERIFICATION (this pass, this
  worktree, all engines provisioned): full
  suite 1156/21/11 — the failure set is exactly
  the named 21-case sandbox hook family, zero
  regressions (the fix-pass run was 1152/21/11;
  the +4 are the new selfmod case's assertions,
  all passing). check_pins exit 0. The
  follow-up fix packet (base 767df3c) goes to
  the primary reviewer; close-out (VERSION +
  pins, plus the this-prs-gate install steps)
  still waits for the confirmation.
- [x] ns-48 · v0.6.0 ROUND CLOSE-OUT (2026-12-08):
  the ns-47 round is REVIEWER-CLEAN — the primary
  reviewer's verdict on the follow-up fix packet
  (767df3c..b8ea814): findings 1-9 from the main
  review, the fix-pass MINOR (gate_report label
  fallback) and NIT (sast JS import forms), and
  the earlier setup-heading delta all verified
  closed; SAFE TO MERGE. Two of the closures
  were builder corrections to the review itself,
  accepted on the record (the suite-baseline
  framing; the override non-consumption
  rebuttal). ns-47 is marked complete above.
  CLOSE-OUT CONTENTS: (1) the recorded
  this-prs-gate obligation discharged WITH the
  release, as the reviewer flagged (it is part
  of the release, not a follow-up): pinned,
  hash-verified install steps for opengrep
  1.33.1, hadolint 2.16.1 and typos 1.53.0 added
  to self-gate.yml's this-prs-gate job (7568524),
  mirroring the v0.5 OSV precedent, and
  check_pins now verifies the three inline
  version + sha256 copies against
  tools/dependencies.txt, like the other
  self-gate tools. (2) VERSION 0.6.0 with ALL
  pin copies paired in the same commit
  (a07d034, RELEASING step 1): VERSION, the two
  reusable workflows' tooling_ref defaults, the
  two caller templates, the README pin examples
  and both map-refresh tooling refs — 7 files,
  9 lines, the same site list as the 0.5.1
  close-out (1c03152). No new kit-version pin
  sites were added this round: the three new
  tools' versions live in dependencies.txt
  (home), their wrappers' diagnostics, and the
  new self-gate steps (check_pins-verified);
  install/repo-kit's ENV_TOOLS probes carry no
  version copies. check_pins exit 0. (3) the
  codebase map regenerated at the close-out
  head — the map commit is last and describes
  this entry's commit, per the described-commit
  rule. VERIFICATION: full suite 1156/21/11,
  identical to the pre-close-out run — the
  failure set is exactly the named 21-case
  sandbox hook family (patterns x5, firstpush
  x2, worktree x2, override x3, agent x3,
  merges x1, fixpass x5), zero regressions;
  zizmor (offline) on the edited self-gate
  workflow reports no findings. DECISION QUEUE
  CARRIED FORWARD UNTOUCHED — none ruled, none
  decided by any pass in this round: ns-46 /
  ns-23 D1 (the endpoint-broker default),
  Trivy D1-D8 (headline: image scope; IaC
  default vs opt-in; pin floor 0.71.1), ns-20's
  shape (stacked-rulesets approximation vs
  one-approver v1 vs drop), the ns-23 remainder
  (after D1), and mutation adoption (mutmut
  CI-only behind the prototype gate). RELEASE
  STATE: no patch is cut yet — the v0.6.0
  patch is cut only after v0.5.1 merges on the
  owner's main, and its base is verified
  against the owner's actual merged tree, not
  staging (the 4ce183a/2e78aaa lesson: records
  committed in staging after a patch cut
  silently desync the next patch's base). The
  owner's release flow then runs as for v0.5.1:
  apply, PR, pre-tag the branch head,
  squash-merge, finish-release, file the three
  job logs.
- [ ] ns-49 · DIRECTION (owner-approved
  2026-12-08; decided as ADR-011): the two-layer
  shape for agentic development, underpinning
  ns-30 and informing ns-23's design when those
  are built. JUDGMENT LAYER, convened before
  anything is built (project start, round or
  feature-set start, and again when a PR opens):
  a panel of persona seats — each a role file,
  stance plus checklist — reviews and argues; a
  consolidator turns agreement into ledger
  entries and disagreement into owner-gate
  decisions; personas never instruct the
  builder directly. BUILD LAYER, a fixed narrow
  pipeline: the consolidated plan goes to a
  planner/test-writer, which scopes the work
  and writes acceptance tests the builder
  cannot edit; one builder implements against
  one consolidated instruction set; the
  deterministic gate verifies; fix iterations
  run builder / gate / reviewer findings only,
  with no panel inside the loop. Standing
  rules: a seat is kept or retired by its
  per-round marginal unique catches (the
  reviewer-economics rule), and agent/persona
  definitions are harness-neutral artifacts
  (role file plus handoff contract) with a thin
  adapter per harness — OpenCode, Codex, cecli
  — never harness-native. Current seats:
  clean-room reviewer, ponytail (scope/waste),
  devil's advocate (consequences), best-case
  advocate (feasibility only), UX, security. A
  plain-language summary lives at
  dev-resources/how-a-round-gets-built.md. A
  spike on additional design-table seats is
  filed at review/spikes/2026-12-08-panel-
  seats-spike.md (local-only); its roster
  recommendations are the owner's to rule on
  and are NOT decided seats. THIS ENTRY
  AUTHORIZES NO BUILD: it is direction the
  ns-30 / ns-23 designs inherit when the owner
  authorizes them.
  ADDENDUM (owner rulings, 2026-12-08): the
  spike's roster recommendations are ruled on.
  (1) ROSTER: the four additions are SEATED —
  premise skeptic (full seat) and
  maintainer/operator (full seat) join the
  panel; customer/domain voice is SCOPED to
  project start and major feature sets;
  first-time contributor is SCOPED to project
  start and setup/contributor-surface changes.
  The panel stands at ten seats at full
  strength. (2) SKIPPED SEATS, logged as
  skipped with reasons and reactivation
  conditions (a seat skipped for one project
  may earn its seat on another):
  data/measurement is skipped for repo-kit
  (no user data or telemetry surface) and
  REACTIVATES for projects with real data
  collection — the owner's example is a South
  Cliff Inn website project (visitor
  conversion tracking, GDPR and
  data-minimisation limits, collecting the
  least data that still yields insight,
  email-campaign success and revenue
  attribution); for such projects the seat is
  expected at the table. QA/test strategy is
  skipped AS A SEAT — its question ("is this
  plan testable, what's the verification
  story") is folded into the planner/
  test-writer handoff contract. Documentation
  is skipped AS A SEAT — its checklist lines
  are folded into the first-time contributor
  and UX checklists. (3) PANEL GRADING RUBRIC
  v1 (owner-directed; a starting point,
  explicitly incomplete and revisable): the
  panel is graded heavily from first use. Per
  seat, per round, the consolidator's record
  captures (a) unique catches (no other seat
  raised it); (b) convergent catches (raised
  with at least one other seat); (c) on
  decisions that diverged and went to the
  human, whether the human's ruling agreed
  with the seat; (d) acted-on rate — unique
  catches actually acted on (a seat whose
  unique catches are never acted on is not
  earning its seat even if often uniquely
  right). Seat retention under ADR-011's
  discipline is judged on this record, with
  (d) as the value gate. (4) TIERED
  CONVENING (owner direction; a design
  requirement for the panel config, not a
  build): three tiers — FULL panel (all ten
  seats) at project start, major version
  bumps (e.g. 1.x to 2.0), and comparably
  large changes; MEDIUM panel for
  minor/feature rounds (e.g. 1.1 to 1.2);
  CORE panel (smallest standing set) for
  patch rounds (e.g. 1.1.7 to 1.1.8) and
  routine PR review. Convening triggers are
  configurable; version-bump magnitude is the
  default trigger, other thresholds
  permitted. Scoped seats belong to the tiers
  their scope names regardless of tier-size
  logic. (5) HARNESS NOTE (factual
  correction): Meta's Muse Code is a terminal
  CLI running Muse models (Spark 1.3 default;
  Ember; Wonder) and is therefore a
  devbox-hostable harness lane for Muse
  models — it has its own subscription plans
  (separate from the Muse personal-agent
  subscription) or Meta Model API billing.
  This corrects the workshop's earlier
  assumption that no self-hostable Muse-models
  CLI exists; the Muse lane can run inside
  devbox via Muse Code, or outside it via the
  Muse agent, both under ADR-011's
  artifact/adapter rule.
- [ ] ns-50 · OWNER FEEDBACK (2026-12-08 evening,
  on the ns-47 digest): (1) BUILD CADENCE
  ASSENTED — the owner agreed with the
  builder-proposed cadence: at most ONE code
  round in flight beyond the last merged
  release; decision-free spikes / designs /
  decision-prep run ahead without limit, and
  when the owner authorizes continued work on
  a project, decision-free spikes are expected
  to run, not wait. (2) BROKER DEFAULT
  DIRECTION (feeds ns-46 D1; stated by the
  owner as his reasoning on the decision —
  recorded as direction, to be confirmed as a
  ruling when the digest is re-presented):
  PR-Agent needs an OpenAI-compatible API
  endpoint; OpenCode Zen's free models are
  OpenCode-client-only and cannot serve it.
  The only free endpoint at or above the
  capability floor (DeepSeek-4.1-class;
  anything weaker is judged useless for PR
  review) is NVIDIA NIM. Direction: NIM as
  the broker's free default for ALL THREE
  consumers (PR-Agent, the judgment panel,
  generated BLUF/digest text), with a
  documented recommendation that users with a
  paid key use it instead (NIM is slow and
  times out; acceptable for async CI work).
  OpenRouter free tier considered and set
  aside by the owner (models too weak today).
  (3) SPIKES STARTED on owner go (2026-12-08):
  ns-37 Beads adoption spike, ns-32 Presidio
  spike, mutation prototype — reports land in
  review/spikes/2026-12-08-*.md.
- [ ] ns-51 · DOCKER-CONDITIONAL TOOLS (owner
  direction, 2026-12-08): Docker-related tools
  (hadolint today; Trivy if adopted) should be
  installed and run ONLY when the repo has a
  Docker surface (Dockerfiles, compose files,
  images) — the same detect-then-provision
  pattern as language tooling: no Docker
  surface, no install, no check. Design into
  the next round: detection markers, what
  `repo-kit env` provisions conditionally, and
  the check tier's behaviour when the surface
  appears mid-history. Feeds the Trivy scope
  decision (ns-47 queue item 2), which remains
  open on the vulnerability-scanning axis.
- [ ] ns-52 · WHOLE-REPO SCAN MODE (owner
  proposal, 2026-12-08; name to workshop —
  "fresh start" is his placeholder, "baseline"
  is the builder's suggestion): every check
  that is normally scoped to the pushed /
  PR range should also be runnable across the
  WHOLE repository. Two motivating cases:
  (a) adopting repo-kit in an existing repo —
  range-scoped checks never look at the
  project to date; (b) new machinery landing
  in a repo-kit release (e.g. the SAST tier in
  0.6.0) never scans anything written before
  it arrived. Setup should PROMPT for a
  whole-repo run at adoption. Local tooling is
  straightforward (run the dispatcher over the
  full tree); the CI initiation path is the
  open design question — options to work:
  workflow_dispatch full-scan mode on the gate
  workflow; a local baseline run at setup with
  the report committed; or both. Design +
  naming in the next round; not a build yet.
- [ ] ns-53 · SELF-MODIFICATION ON THE TOOLING
  REPO ITSELF (owner question, 2026-12-08
  evening; answered from the built ns-19 code,
  tools/self_modification.py): on the repo-kit
  repo itself the classification fires on most
  pushes — correctly: the tooling prefixes
  apply precisely because the repo carries
  both kit markers, and most repo-kit work
  touches tools/, hooks/, install/, tests/.
  PERSONAL mode: escalation lines + stamp
  fields, the push proceeds — the owner's own
  flow is unaffected beyond the loud flag.
  AGENT mode: the push blocks and the one-push
  override does not bypass. NO repo-keyed
  carve-out exists, and none should be added:
  an exception for "this repo is the tooling
  repo" would open the hole exactly where the
  check matters most. The designed release
  valve is the human gate — agent-built gate
  changes land through the human's merge
  (today's courier/PR pattern; in devbox, the
  supervisor pushes under human approval).
  OPEN REFINEMENT for the owner (not decided):
  as built, agent mode blocks the push itself,
  even to a feature branch for PR review. An
  alternative shape — agent may push branches;
  the control is Variant B + human merge —
  is feasible (pre-push sees the target refs)
  but unbuilt. Ruling needed before the
  agentic loop is built on repo-kit itself
  (ns-30 / devbox), not before.
  SPIKE RESULT (2026-12-08, review/spikes/
  2026-12-08-agent-branch-push-spike.md):
  build cost is CONTAINED — a fix-pass-sized
  builder item, not a machinery project
  (self_modification.py needs zero changes;
  the work is hooks/pre-push carrying the
  remote ref per range, stamp plumbing, one
  enforced.env key, ~25–40 suite cases).
  Sharper problem found: in agent mode a
  FIRST branch push in a tooling repo scans
  the tip's whole history, whose root commit
  adds the gate itself — today an agent
  cannot push a first branch in repo-kit at
  all, even for non-gate work.
  RECOMMENDATION: branch-push mechanics
  behind a SUPERVISOR-side opt-in — the flag
  lives in supervisor-written enforced.env,
  NEVER repo config (repo-kit.toml is
  agent-writable; a repo-config opt-in is
  self-granted permission, an ADR-001
  violation). Default off = status quo
  bit-for-bit; enabled only for Variant B
  repos (under Variant A the agent could
  open AND merge its own gate-weakening PR).
  Protected set defaults to refs/heads/main
  + all tags. REQUIRED companion change: CI
  must label self-modifying PRs (a ~20-line
  warnings line in ci_checks.py, printed by
  released-tooling gate/gate) — control moved
  to merge without the signal moved too is
  an uninformed control. Devbox condition:
  the supervisor pins the agent's TOOLING
  checkout to a release/main, never the
  branch under construction. SEQUENCING:
  build in the round where ns-30's loop
  first needs to publish gate changes; until
  an agent loop is actually pushing, the
  status quo costs nothing. Awaiting owner
  ruling when the loop build is scheduled.
  OWNER ASSENT (2026-12-08 late, on the
  voice-note summary; may add feedback after
  reading the spike): the branch-push /
  merge-control SHAPE is approved.
  DEFAULT-ON QUESTION (owner instinct vs
  spike's opt-in): the owner argues the shape
  should be the DEFAULT on any Variant B
  repo, not an opt-in — an opt-in nobody
  finds is the block with extra steps, and
  an unexplained block is how users
  uninstall tools. Builder response: AGREE,
  with one amendment — "Variant B" must be
  VERIFIED, not declared: the supervisor
  checks at session start that the repo's
  ruleset still requires human approval
  (rulesets can be weakened after
  provisioning; trust the platform's current
  state, not the provisioning record).
  Caveats on record: the behaviour change
  ships with a loud release note; release
  branches stay locally blocked (rulesets
  do not cover them); the CI signal (ns-55)
  must ship WITH the shape, not after it.
  Final ruling lands when the build round
  is scheduled.
- [ ] ns-54 · SPLIT BROKER DEFAULT + DIGEST
  PLACEMENT (owner direction-in-discussion,
  2026-12-08 evening; refines ns-50 item (2),
  NOT yet a ruling): the owner proposes the
  broker default split by consumer class —
  (a) PR-Agent is the only consumer that needs
  a raw LLM API key plugged into an existing
  tool → default NVIDIA NIM (pending the
  fact-check spike below); (b) the judgment
  panel and generated BLUF/digest text are
  tasks where the kit itself drives an agent
  → default OpenCode + Zen (headless), setup
  recommending the user create a free
  OpenCode account and generate their own Zen
  key, while (owner's recollection, BEING
  FACT-CHECKED) Zen also works keyless out of
  the box on shared pooled limits. Builder's
  note: the split follows the ns-46
  per-function-override principle applied at
  the default layer; the panel needs an agent
  harness anyway (tools, file reads), so a raw
  completion endpoint was never sufficient for
  it. DIGEST PLACEMENT (owner question):
  builder recommendation — BOTH, different
  scopes, one source: the PR description
  carries the ROUND digest (this PR's
  features, decisions made, decisions this PR
  needs) because the PR is where the merge
  decision happens; the project-state
  dashboard carries the CUMULATIVE digest
  (since-last-review across PRs, standing
  gaps, the gate queue). Both render from the
  same ledger/gate records, generated at
  render time, never stored (the 2026-12-01
  design). Awaiting owner ruling.
  FACT-CHECK SPIKE RUNNING (2026-12-08):
  review/spikes/2026-12-08-free-endpoints-
  factcheck.md — verifies (1) no other free
  third-party-usable endpoints beyond NIM /
  OpenRouter, (2) OpenRouter free roster all
  below the DeepSeek-4.1 floor, (3) the Zen
  keyless/shared-pool recollection.
  FACT-CHECK RESULTS (2026-12-08, same spike):
  Premise 1 REFUTED in letter — Groq, Gemini
  API, Cohere, GitHub Models, Cloudflare,
  SambaNova all offer genuinely free
  any-client API access (Mistral's free tier
  was WITHDRAWN early Nov 2026, keys return
  402; Cerebras is a card-gated 30-day trial;
  HF free credits are $0; Together/Fireworks
  fail) — but through the capability floor
  the field collapses nearly back to the
  owner's answer: Groq's best free model
  benchmarks below DeepSeek V4.1 Flash,
  GitHub Models caps input at 8K tokens (a PR
  diff does not fit), Cohere's trial key is
  terms-barred from production use.
  Premise 2 PARTLY REFUTED — the OpenRouter
  free roster turned over: Inkling (975B) is
  a peer at the floor (ahead of DeepSeek V4
  Flash on agentic Elo), not a clear
  inferior; caveats 50 req/day, weekly churn,
  free serving may train on prompts.
  Premise 3 PARTLY CONFIRMED with a MATERIAL
  CORRECTION — keyless Zen access exists on a
  shared free quota (owner's recollection
  accurate), BUT a Zen API key is not a
  free-account artefact: Zen's flow requires
  billing details and a $20 balance (+fee,
  auto-reload); free models stay $0/token
  once keyed. Setup wording must present the
  key step as billing-backed, never as
  "generate your free key". Also: the prior
  spike's "Zen free is OpenCode-only" is
  corrected in fact (anonymous calls from
  other harnesses demonstrably succeed) and
  upheld in policy (the restriction is
  contractual; Zen-free for PR-Agent stays
  excluded on terms/churn grounds).
  NIM terms CONFIRMED from NVIDIA's own FAQ:
  free, up to 40 RPM most models, no card,
  DeepSeek V4.1 Flash itself on the free
  roster — WITH an evaluation-only clause
  (free use scoped to "internal testing and
  evaluation purposes, not in production")
  and models EOL'd to HTTP 410; a terms
  exposure recorded beside the ns-50
  direction. MISSED ENDPOINT: the Google
  Gemini API free tier (Gemini 4 Hydrogen,
  free of charge per Google's pricing page,
  any client, no card, LiteLLM-native) clears
  the floor easily — but ~5 RPM / ~20 RPD
  (console figures, unverified against a
  public page) and free-tier prompts/outputs
  are eligible for Google's product
  improvement, so it is a per-function
  OVERRIDE candidate for low-volume
  non-sensitive work, not the PR-Agent
  default. NET: the NIM-default direction
  survives with a corrected justification —
  not "nothing else exists" but "NIM is the
  only free endpoint that clears the floor,
  permits arbitrary clients under its terms,
  and offers workable volume". The split
  shape (ns-54) is validated, with the Zen
  key step reworded as billing-backed.
  RESOLUTIONS (owner, 2026-12-08 late):
  (1) SPLIT DEFAULT RULED — no longer a
  single key for all three consumers. Setup
  asks "do you have a paid API key?": one
  paid key may serve every consumer, with
  per-function scoping (judgment panel /
  BLUF generation / PR digest / project-state
  digest / PR-Agent) available via config or
  a command. The FREE path is framed as a
  TRIAL: OpenCode (Zen) for the agentic
  consumers, a free NVIDIA NIM key
  recommended for PR-Agent, with copy that
  recommends moving to a paid key to keep
  the features. NIM terms posture: the free
  path is presented as trial/evaluation —
  what NIM's terms permit — with the terms
  stated at the moment of choice; the kit
  does not present NIM free as a production
  entitlement. The free route (NIM / Zen /
  OpenRouter free) is recommended ONLY when
  the repo is PUBLIC (free tiers' data
  terms); private repos get the paid-key
  recommendation. (2) DIGEST PLACEMENT
  RULED: both, different scopes, one source
  (PR description = round digest;
  project-state dashboard = cumulative
  digest), as recommended in this entry.
  (3) ZEN KEY — RECORD IN CONFLICT,
  UNRESOLVED: the 2026-12-03 finding (devbox
  research) and the owner's own experience
  say he generated a Zen key from a free
  account with personal daily limits and no
  balance; the 2026-12-08 fact-check spike,
  reading Zen's current docs, found a
  billing-backed flow ($20 balance). The
  flow may have changed between Dec 3 and
  Dec 8, or the docs describe the paid path
  while key generation stays free. Decisive
  check: the owner's own console state (does
  his key exist with no balance loaded?) —
  to settle when he is at his laptop. Setup
  wording stays conservative until resolved.
  (4) BRANCH-PUSH DESIGN SPIKE STARTED
  (feeds ns-53's open refinement):
  review/spikes/2026-12-08-agent-branch-
  push-spike.md.
- [ ] ns-55 · CI SIGNAL SURFACING (owner
  direction-in-discussion, 2026-12-08 late):
  today the kit's attention-class signals —
  the self-modification label, tool-version
  bump recommendations, adoption prompts,
  every "question for the human" — surface
  ONLY in the local tooling report; in CI
  they stand down silently (no human
  interface) or fail the gate. For a repo
  developed mostly agentically, the PR is
  the only human interface, so the signals
  must live there. Owner's model: GitHub
  Advanced Security alerts — a finding on
  the PR with the reason and the line, which
  the human can approve/dismiss as an extra
  step, not a bare pass/fail. NOTE: the
  branch-push spike's ci_checks.py warnings
  line is only the minimal version of this
  (a line in the CI report), NOT the alert
  UX. Routes to design: (a) SARIF upload to
  code scanning — the real alert/dismissal
  workflow; free on public repos, but
  private repos need a GitHub Advanced
  Security licence, and dismissal state
  lives in GitHub, not the repo; (b) PR
  comment + check-run annotations posted by
  the Reviewer App (ADR-012 identity) —
  works on every repo, line-level callouts
  like Advanced Security, dismissal as a
  repo-committed acknowledgement (fits the
  kit's state-in-repo philosophy); (c)
  hybrid by signal class. Design item;
  scope and route are the owner's decision
  when designed. The principle is the
  owner's and is recorded as direction:
  any signal that needs a human must be
  able to reach the human where the human
  actually is.
- [ ] ns-56 · BEADS CLAIM RECOVERY (owner
  question, 2026-12-08 late; feeds the ns-37
  decision): mechanics from the spike —
  claiming is `bd update --claim` (atomic;
  sets assignee + in_progress) against the
  Dolt store under .beads/; NO ordinary git
  commit per claim — sync rides Beads' own
  channel (bd dolt push/pull over the git
  remote, separate refs), and the kit's
  wrapper pairs claim with a sync push so
  other agents see it. GAP FOUND: the spike
  found NO built-in lease expiry / timeout
  in Beads — a task claimed by an agent that
  dies stays claimed. ADOPTION CONDITION
  (added to the ns-37 recommendation): the
  wrapper/supervisor layer must implement
  claim recovery — release a session's
  claims when the supervisor tears the
  session down (it knows the session died;
  cleaner than a clock), plus a staleness
  sweep with a configurable age as backstop,
  releases always loud, never silent.
  CORRECTION (community spike, 2026-12-08
  late, review/spikes/2026-12-08-beads-
  stale-claims-community.md): the GAP FOUND
  above is WRONG. Beads v1.3.0 (2026-09-15)
  shipped a complete lease layer, inside the
  first spike's own recommended floor
  (v1.3.4): claims stamp lease_expires_at
  (default TTL 5 min) + heartbeat_at;
  `bd heartbeat` renews (owner-only);
  `bd reclaim --older-than <dur>` is a
  built-in reaper (default grace 2× TTL);
  `bd unclaim` is the give-back verb;
  compare-and-set updates (--if-assignee /
  --if-status) guard completion. The v1.3.0
  release notes state the motivation in
  nearly the owner's words (#4537). The
  first spike missed the entire layer; the
  owner called for the community check that
  caught it. AMENDED CONDITIONS replacing
  the build-our-own shape above: (1) the
  staleness sweep is NOT a build item — it
  is supervisor CONFIGURATION running
  `bd reclaim` on a timer at ~2× TTL (the
  official docs prescribe exactly this;
  expiry is eligibility for reclaim, not
  automatic revocation — something must run
  the reaper); (2) teardown release stays,
  shrunk to a hook calling bd unclaim /
  scoped reclaim (matches Gas Town's
  Witness patrol pattern); (3) NEW upstream
  discipline the original plan missed: the
  wrapper must HEARTBEAT held claims (5-min
  default TTL vs long build tasks); close
  must be a GUARDED close with run-scoped
  actor identities (Beads has no fencing
  tokens — stale-owner safety rests on
  guarded updates); claimable work uses
  durable issues, not wisps (wisps are
  unleased). Net: Beads is stronger than
  the first spike reported; the remaining
  work is smaller than the bespoke layer
  that was about to be built.
  DEVBOX HANDOFF (owner direction,
  2026-12-08 late): the supervisor
  requirements (session-start dolt pull +
  reclaim pass, heartbeat loop inside the
  5-min TTL, reclaim timer at ~2× TTL,
  teardown unclaim with run-scoped
  identities + guarded closes) were sent to
  the devbox chat to log as a devbox next
  step. Boundary restated there: repo-kit
  owns the wrapper + policy; devbox owns
  the runtime. Hosting answer given to the
  owner: no always-on host required — the
  machinery lives exactly while sessions
  live, inside the supervisor; nothing runs
  on Beads' servers (no hosted service in
  this design); CI cron considered and not
  recommended as primary.
- [ ] ns-57 · MUTATION PROTOTYPE RESULT
  (2026-12-08 late, review/spikes/
  2026-12-08-mutation-prototype.md): the
  prototype CLEARS the adoption gate set in
  advance. Changed-scope run on a real
  historical change (7 lines): 2 mutants,
  18 s wall-clock; extrapolated ~4 min for a
  30-line change in this slow sandbox (CI
  faster; tier is report-first) — time
  criterion clears. Actionability: 9 of 10
  genuine sampled survivors actionable (90%)
  — criterion clears. Whole-module run for
  reference: 95.7 min — confirms the tier
  must stay changed-scope only. TWO
  CONDITIONS for the adoption decision:
  (1) pin mutmut 2.5.1 — current mutmut
  3.10.0 is pytest-only and CANNOT drive the
  kit's shell suite (every mutant would
  spuriously survive); 2.5.1 works but is an
  older, unmaintained-generation tool (a
  real pinning/supply-chain cost; a future
  pytest unit layer for the tools would
  unlock mutmut 3 and cut per-mutant cost
  ~10× — the same upgrade). (2) mutmut
  2.5.1's counts are approximate — 2 of 12
  sampled "survivors" were phantoms the
  suite actually kills; tolerable for a
  report-first tier, disqualifying for a
  blocking one. Decision 5 (adopt mutmut
  CI-only, report-first, changed-functions)
  is now evidence-complete; ruling is the
  owner's, with these two conditions
  attached to the recommendation.
  EVALUATION SPIKE LANDED (2026-12-08 late,
  review/spikes/2026-12-08-mutmut-
  evaluation.md — the history/reputation/CVE
  due diligence the prototype skipped, run
  before any ruling per the owner's standing
  rule): mutmut is Anders Hovmöller's
  (boxed), since 2016, BSD-3, ~1.6k stars,
  effectively one lead maintainer. 3.x is
  actively maintained (3.10.0 days old).
  2.x is superseded and de facto
  unmaintained (2.5.1, Aug 2024; nothing in
  ~26 months; if it breaks, the fix is
  "migrate to 3.x", not a 2.5.2) with two
  rot vectors: Python-version shelf life
  (2.5.1 predates 3.13/3.14) and sdist build
  friction. CVEs: NONE against mutmut in
  either generation; the 2.5.1 dependency
  tree (six small pure-Python deps +
  whatthepatch) has no advisories; 2.5.1
  carries no provenance attestations, so
  the kit's sha256 pin is the only integrity
  anchor. Language scope confirmed:
  Python-only — a multi-language tier is an
  engine family behind one report contract;
  Python-only v1 is the honest scope for
  Decision 5. VERDICT: the 2.5.1 pin is
  defensible for a CI-only, report-first,
  changed-scope tier, NOT as a permanent or
  blocking tier; adoption should carry
  written EXIT TRIGGERS (revisit when CI
  moves to a Python the pin can't
  install/parse, or if the kit grows a
  pytest unit layer). The ~10× per-mutant
  saving from mutmut 3 is credible as an
  order of magnitude but contingent on the
  pytest tests being genuinely unit-level.
  Standing alternative on record: cosmic-ray
  (company-backed, runner-agnostic AND
  maintained) if a maintained engine for
  the shell suite is ever preferred over a
  frozen one. Note: 2.5.1 mutates
  module-level code; 3.x mutates only inside
  functions — a real coverage hole for CLI
  tools, and a point in 2.5.1's favour.
  OWNER LEAN + BUILDER RESPONSE (2026-12-08
  late): the owner leans toward GATING the
  kit's-own mutation tier on the pytest unit
  layer — building on 2.5.1 now and again on
  3.x later is building twice, and the
  2.5.1 integration work (runner wiring,
  phantom-count handling) is mostly
  throwaway. Builder's original not-gating
  reasoning (value available now; defects
  degrade a report, not a gate) was put to
  him with its own weakness named: the
  signal is diagnostic, not on any shipping
  path, so delay costs little, and the
  classic gate-on-a-gate failure (the unit
  layer slips forever, the tier never
  lands) is mitigated by scheduling BOTH in
  one round — unit layer first item, tier
  second. THIRD OPTION surfaced from the
  evaluation spike: cosmic-ray is
  runner-agnostic AND maintained — adopting
  it now needs no rebuild when the unit
  layer lands; it deserves a prototype run
  before the owner chooses between gating
  and cosmic-ray. Ruling still the owner's.
  PRODUCT SHAPE (owner direction): the
  SHIPPED tier works like the other
  per-language tooling — setup detects /
  declares languages and provisions the
  appropriate mutation engine per language
  (initial set: Python, JavaScript, Go,
  Rust), matched to the test runner setup
  installs for that language. Per-language
  evaluation + compatibility spike RUNNING:
  review/spikes/2026-12-08-mutation-per-
  language.md.
  PER-LANGUAGE SPIKE RESULT (2026-12-08
  late, same file): NO test-runner changes
  anywhere — the kit's four defaults (pytest
  9.2.0, Vitest 5.1.2, go test, cargo test
  under llvm-cov) all stand; every mismatch
  lives in the engine pin, its provisioning
  shape, or a setup-time gate. Picks:
  Python — mutmut 3.10.0 for USER projects
  (the 2.5.1 problem binds repo-kit's own
  shell suite only); floor ≥3.8.1 is
  load-bearing (3.8.0 hard-crashed on the
  kit's exact pytest 9.2.0); cosmic-ray is
  the fallback where the environment is
  strictly isolated (mutmut runs pytest
  in-process — co-install condition).
  JavaScript — StrykerJS 10.1.1 (never
  10.1.0, tagged but never published to
  npm), Node ≥22.18 gate; DANGEROUS FINDING:
  Stryker ≤10.0.0 on Vitest 5 ran ZERO tests
  per mutant and reported everything
  "Survived" — a silent false score with a
  green-looking dry run; the tier needs a
  post-provision smoke check for that
  signature. Go — gremlins 0.8.0 binary pin
  (cleanest fit; drives go test, consumes
  the gate's coverage.out; maintenance
  bursty, 0.x, no CVEs; reject the
  go-install path). Rust — cargo-mutants
  27.1.0 binary pin (coexists with
  llvm-cov; --in-diff = changed-scope CI
  mode; solo semi-active maintainer →
  advisory only; ARM64 GAP: verified assets
  are x86_64-only, aarch64 asset must be
  confirmed at pin time). The spike also
  specifies the shared report contract
  (identity, counts with denominators,
  per-survivor stable IDs, baseline-validity
  and tests-actually-ran signals) so
  survivors read identically across engines.
  GO/RUST RE-CHECK (2026-12-09, review/
  spikes/2026-12-09-go-rust-mutation-
  recheck.md; first spike under the owner's
  community-discussion rule): BOTH PICKS
  STAND. Go — gremlins confirmed stronger
  than first reported (v0.7.0 Dec 1 +
  v0.8.0 Dec 6, commits landing today, bus
  factor improved 1 → 2). Strongest
  challenger gomutants (speed-focused; 19
  stars, one maintainer, zero adoption) —
  6–12-month watch. FLAGS: gremlins issue
  #301 (open --diff wrong-line-selection bug —
  directly relevant to the tier's
  changed-scope mode) and an unconfirmed
  report of v0.6.0 panics under Go 1.26.x —
  a hands-on Go-version check is owed
  before pinning. Rust — cargo-mutants
  stands; on the owner's bar (larger team /
  better maintenance) the category offers
  NO alternative: every challenger is also
  a one-person project, and adoption is not
  close (1,436 stars, ~764k downloads,
  Thoughtworks Radar Trial, Stellar's
  official docs vs a best challenger at 1
  star). Honest change: maintenance has
  genuinely slowed (no release since Jun
  2026; README self-downgraded to
  "semi-actively-maintained" Aug 2026);
  the community complaint is speed at scale
  (documented 10–33 h full runs), not
  abandonment — the tier's advisory /
  diff-scoped posture already prices it in.
  Strongest challenger mutastic (11
  releases in its first month; 1 star,
  32-day-old repo) — ~6-month watch.
  COMMUNITY YIELD: Reddit EMPTY for both
  languages; Stack Overflow EMPTY for both;
  GitHub issues/discussions RICH for both
  (that is where this conversation lives);
  practitioner blogs/ADRs rich for Go;
  users.rust-lang.org thin-to-moderate for
  Rust.
  MUTATION SHAPE — OWNER POSITION +
  FEASIBILITY CONFIRMED (2026-12-09): the
  owner accepts the picked engines starting
  REPORT-ONLY, and directs that the tier be
  built ON TOP of the unit-test layer, so
  that report-only → blocking is a config
  change, never a rebuild. Builder confirms
  the shape is doable, on the kit's existing
  architecture: engines only ever produce
  the shared report (the per-language
  spike's contract already carries a
  disposition field); what the report DOES
  is decided by the gate layer, which
  already has exactly this mechanism —
  ns-44 advisory checks (run and print,
  never a pass, flip via --advisory /
  --blocking or the repokit.advisory-checks
  config key). So the flip is a policy
  change at the gate, not an engine change.
  Consequences: (1) the kit's-own tier is
  NOT gated on the pytest unit layer —
  CORRECTED 2026-12-09, see the CORRECTION
  entry below: it adopts on the pinned
  mutmut 2.5.1 against the existing shell
  suite; if a unit layer ever lands, the
  engine upgrade is a separate decision
  at that time;
  (2) the shipped per-language engines are
  disposition-config from day one, each
  defaulting to advisory (Rust permanently
  advisory by default posture, per the
  semi-active-maintainer finding — still a
  default, not a hard-code); (3) a flip to
  blocking for any engine should want its
  own evidence bar at flip time (stable
  counts, score trustworthy) — a policy
  decision then, not a build now. Treat as
  the Decision 5 shape unless the owner
  revises.
  CORRECTION — OWNER'S MUTATION LEAN
  (2026-12-09, supersedes the ns-57 "OWNER
  LEAN" record and the earlier wording of
  the MUTATION SHAPE entry): the owner's
  lean was NEVER to gate the kit's-own
  mutation tier on the unit-test layer.
  His lean, against the builder's
  don't-gate framing being about
  gate-vs-report at all: use the OLD
  pinned mutmut (2.5.1) against the
  existing shell suite so no unit-test
  migration has to come first. Two senses
  of "gate" got tangled in the builder's
  record and are now separated:
  (a) sequencing gate — the tier waiting
  on the unit layer: owner says NO;
  (b) gate as blocking check — disposition
  (report-only vs blocking) as config:
  that is the axis his "built on top of
  the unit tests" direction addressed,
  and it stands as recorded in MUTATION
  SHAPE. Remaining kit's-own engine fork,
  named not reopened: mutmut 2.5.1 (the
  owner's stated lean, the default) vs
  cosmic-ray (maintained, runner-agnostic,
  also needs no unit layer).
  DEC-1 ADDENDUM — ONE APP VS TWO: RULED
  (2026-12-09). TWO GitHub Apps, per the
  builder recommendation the owner
  accepted: a Reviewer App whose
  registration never includes contents
  write, and a Builder App with contents +
  PR write. The owner's condition, and the
  design posture confirmed with the
  ruling: the BUILDER seat is not
  internet-facing — egress only to the
  agentic LLM endpoints it needs, plus
  supervisor-mediated git with minted
  tokens; provisioning is pinned, no live
  downloads. The REVIEW seat is the
  research-facing one (web, Reddit, Stack
  Overflow) and hands the builder a narrow
  scope. So the write-capable identity
  only ever operates from the
  least-connected seat, and the
  broadly-connected seat's identity cannot
  write code by construction. This matches
  devbox's existing review/agent instance
  split; the egress posture itself is
  devbox's to implement and should be
  logged on the devbox side when the owner
  directs. (Owner directed the logging
  2026-12-09; sent to the devbox chat the
  same day.)
  NS-55 ADDENDUM — OWNER FLOOR RULED
  (2026-12-09): CI attention signals MUST
  surface on the PR itself; a signal that
  lives only in CI logs is ruled out as
  the weakest form — in the owner's words,
  basically useless. Requirement: a signal
  should require review — acknowledgement
  or dismissal — not be ignorable like
  another "gate passed" line; the
  strongest form is that the required
  check cannot go green while an attention
  signal is unacknowledged. The ROUTE
  (PR annotations + comment via the
  Reviewer App / SARIF to code scanning /
  hybrid) was refreshed for the owner
  2026-12-09 with the dismissal mechanics
  compared; the route ruling is his and
  was still open at this entry's writing.
  GitLab rendering stands as design
  insurance only (dec-2 unpromoted): MR
  discussions (must-resolve) + Code
  Quality report in the MR + approval
  rules as merge control.
  NS-55 UPDATE (2026-12-09): the owner
  RULED OUT the hybrid — twice the
  machinery for the same thing. The route
  decision narrows to ONE of: SARIF to
  code scanning (his stated concern: not
  available on private repos without a
  paid Advanced Security licence) vs PR
  annotations + comment via the Reviewer
  App. He asked for (a) demos of both
  routes to see with his own eyes, and
  (b) a spike on whether an existing
  open-source tool already solves this
  (reviewdog / Danger class) — full
  history/reputation/CVE treatment +
  Reddit/SO/GitHub-discussions community
  check, with the critical fit question
  being where dismissal state lives and
  whether the gate can enforce
  acknowledgement. Spike RUNNING:
  review/spikes/2026-12-09-ci-signal-
  tools.md. Route ruling pending demos +
  spike.
  CI-SIGNAL TOOLS SPIKE RESULT
  (2026-12-09, review/spikes/2026-12-09-
  ci-signal-tools.md): headline — nobody
  has built the acknowledgement layer; it
  is a platform feature, not a tool
  feature. What exists off the shelf is
  the POSTING layer. Findings:
  - reviewdog: ADOPT-grade as route 2's
    posting layer. 9.8k stars, MIT, ~10
    yrs, single Go binary, sha256-pinnable,
    immutable releases since v0.21.0. Its
    github-pr-review reporter posts real
    review threads — the only tool surface
    with human dismissal state (thread
    resolution, gate-readable via GraphQL
    reviewThreads.isResolved, filterable
    by reviewdog's __reviewdog__
    fingerprint; GitHub's require-
    conversation-resolution ruleset can
    block merge natively). BUT reviewdog
    never consults resolution itself and
    warning-level findings map to a
    neutral (passing) check — "red until
    acknowledged" still needs a small
    kit-built enforcement reader +
    per-signal fingerprint convention.
    GitLab side: gitlab-mr-discussion
    ≥ v0.21.1 posts resolvable discussions,
    API-readable, native all-discussions-
    resolved merge block. Caveats: bus
    factor ≈ 1; CVE-2025-30154 (CVSS 8.6,
    KEV-listed) compromised reviewdog's
    action-setup@v1 in Mar 2025 and dumped
    CI secrets — against the ACTIONS, not
    the binary (no CVE against the CLI);
    it defeated tag-pinning → adopt the
    pinned BINARY only, never the actions.
  - Danger: DO NOT ADOPT (no
    acknowledgement record at all;
    comments rewritten every run; the kit
    already owns the policy half).
  - Problem matchers / Checks API
    annotations: DISQUALIFIED —
    annotations cannot be dismissed at
    all. github-comment, Super-Linter,
    MegaLinter: fire-and-forget.
  - SARIF contrast: strongest ack model
    anywhere (dismissal reason enum +
    comment, all REST-readable, ruleset
    merge-blocking per tool) — but paid
    GitHub Code Security on private repos
    (owner's concern confirmed from
    GitHub's docs), and its GitLab
    equivalent is Ultimate-gated → route 1
    is really TWO platform designs, while
    route 2 via reviewdog is ONE design
    across GitHub + GitLab.
  - Community yield: Reddit EMPTY; Stack
    Overflow THIN; GitHub issues/
    discussions RICH — and the gap is the
    finding: a decade of threads on
    duplicate/outdated comments, but NO
    dismissal/acknowledgement feature
    request in either tracker; neither
    community ever converged on ack.
  - Demo correction: third-party SARIF
    alert pages are NOT anonymously
    viewable (GitHub requires write
    permission; anonymous fetches 404) —
    the SARIF UI is fully visible only on
    repos the viewer can write to.
  Route ruling is now the owner's with
  full evidence; builder recommendation:
  route 2 (reviewdog posting layer +
  small kit-built enforcement reader).
  OWNER LEAN + CORRECTIONS (2026-12-09):
  the owner leans route 2 + reviewdog,
  conditional on reviewdog genuinely
  reducing kit-built machinery. Builder
  accounting given: reviewdog removes the
  posting layer (diff-line filtering,
  dedup across runs, outdated-comment
  handling, review-API mechanics, the
  GitLab reporter) — the layer with a
  decade of edge cases; the kit-built
  residue is emitting its signals in a
  format reviewdog consumes (rdjson /
  SARIF) and invoking it with the
  Reviewer App token. Condition met on
  the evidence; lock-in awaited.
  TWO BUILDER CORRECTIONS owned the same
  day: (1) GitHub DOES have require-
  conversation-resolution (branch
  protection + rulesets) for REVIEW
  THREADS — the builder's earlier
  "GitHub doesn't offer it" phrasing was
  wrong; what GitHub lacks is must-
  resolve for plain issue comments, which
  is why the posting surface (threads,
  not comments) is the load-bearing
  choice. GitLab's must-resolve covers
  MR discussions broadly. The kit's own
  GitHub setup standard ALREADY requires
  conversation resolution in its ruleset.
  (2) The enforcement reader is therefore
  NOT required for enforcement on a
  kit-provisioned repo — the ruleset
  blocks merge on unresolved threads
  natively. The reader's real residue:
  signal-vs-ordinary-thread accounting
  for digests, repos without the ruleset,
  and signals with no diff line to anchor
  to (most kit signals carry paths; the
  anchorless case is a build-time
  detail). The spike overstated the
  reader's necessity; corrected.
  NS-55 ROUTE RULED (2026-12-09): ROUTE 2
  — PR surfacing via reviewdog as the
  posting layer, locked in by the owner
  after the machinery accounting. Shape:
  reviewdog adopted as a PINNED BINARY
  only (version + sha256 through the
  kit's own provisioning; NEVER its
  GitHub Actions — CVE-2025-30154),
  invoked with the Reviewer App token so
  signals post as the Reviewer App, as
  REVIEW THREADS (the resolvable,
  ruleset-covered surface — not plain
  comments). The kit emits its signals in
  a reviewdog-consumable format (rdjson /
  SARIF) — that emission plus the
  invocation is the whole kit-built
  residue. Enforcement is the platform's:
  the kit's GitHub ruleset already
  requires conversation resolution before
  merge. The enforcement reader is
  DEMOTED to an optional accounting
  nicety (signal-thread accounting for
  digests; unprovisioned repos), not a
  build requirement. SARIF/code scanning
  is rejected as the route: paid on
  private repos, dismissal state
  platform-locked, and a second platform
  design on GitLab (Ultimate-gated).
  GitLab rendering when dec-2 ever
  promotes: reviewdog's gitlab-mr-
  discussion reporter + must-resolve —
  the same human shape. Build lands with
  the loop-closing round (ns-30 round),
  not before.
- [ ] ns-58 · MULTI-HOST / MULTI-HARNESS
  BEADS (owner design-check question,
  2026-12-08 late; answered from the two
  Beads spikes, recorded so the shape is
  not re-derived later): scenario — devbox
  sessions on the owner's Mac AND on the
  home-lab server, plus agents in IDEs
  (Copilot, Antigravity) that devbox does
  not supervise, all sharing one project's
  Beads store. VERDICT: the adopted shape
  survives it, because recovery is
  LEASE-based, not supervisor-based. (1)
  The store syncs over git refs with
  Dolt cell-level merge — multi-machine is
  the designed case, not an extension.
  (2) Each host's supervisor performs the
  ns-31 duties for ITS OWN sessions only
  (heartbeat, teardown unclaim, reclaim
  timer); the reaper is idempotent, so
  several hosts running it is harmless.
  (3) IDE agents join via `bd setup
  <harness>`; they hold no devbox
  supervisor, so their discipline is the
  lease itself — an IDE agent that dies
  stops heartbeating, its claims expire,
  and any host's reaper reclaims them.
  That is precisely why the lease design
  beats a supervisor-only design in the
  multi-host future. RESIDUAL GAP, named:
  cross-machine claim VISIBILITY latency —
  a claim is visible elsewhere only after
  a dolt push/pull cycle, so two agents on
  different machines can both see a task as
  ready inside the gap. Backstops: the
  claim is atomic, closes are guarded
  (CAS), and actor identities are
  run-scoped — worst case is a duplicated
  effort window, not a double completion.
  No fencing tokens exist; if a future use
  needs stronger than this, that is a new
  spike, not an assumption. NOTHING TO
  BUILD now; the constraint on today's
  work is only: never design a step that
  assumes one host or one supervisor.
  COMPANION QUESTION (devbox's, forwarded
  to the devbox chat 2026-12-08 at the
  owner's request): the current
  one-review + one-agent devbox concurrency
  limit vs the multi-project autonomous
  future (repo-kit + OBS plugin + B&B ops
  package in parallel) — fundamental or
  incidental, cost of multi-session, or a
  queue shape instead. Devbox answers from
  its own record.
## Open decisions

Tracked here until decided; a decision lands as an ADR in `adr/` and is
removed from this list in the same commit.

- [ ] dec-2 · Platform scope: GitHub-only, or GitHub/GitLab-agnostic?
  Logged 2026-11-17 as a curiosity, NOT a direction — do not build
  toward it unprompted. Inventory at logging time: the local core
  (hooks, checks, pattern lists, override, packet tool, setup, init
  scaffolding, dashboard renderer) is already platform-agnostic
  (pure git); the GitHub-specific half is `provision` (gh CLI +
  GitHub API) and the CI layer (Actions workflows, ruleset
  templates, zizmor/actionlint). An agnostic shape would keep the
  local core and add per-platform provision backends + CI templates
  (GitLab: protected branches/approval rules, CI/CD variables,
  GitLab CI YAML, Pages jobs) — moderate, not a rewrite
  OWNER CONFIRMED UNPROMOTED (2026-12-08
  late): dec-2 is NOT to become a scoped
  next step. It stays a future item that
  must not be picked up automatically by any
  round. The owner's revisit conditions:
  (a) the planned core feature set is built,
  (b) repo-kit has been in real use for a
  while, (c) possibly other users exist.
  Builder concurs, on record: building the
  GitLab backend now would double the
  surface every still-moving feature must
  be built against (CI templates, provision,
  signal rendering ×2); the cheap insurance
  is the platform-neutral design discipline
  (signal model, broker shape, identity —
  ADR-012 already covers GitLab), which
  keeps the eventual translation a
  translation.
  OWNER RAISED AGAIN (2026-12-08 late): asked whether GitLab
  support is logged as the NEXT STEP — a translation layer for
  the GitHub-specific CI/permission elements with automatic
  platform selection by repo host. Answer on record: it is
  logged HERE, as a curiosity with an explicit do-not-build
  note, not as a committed next step. Promotion to a logged
  next step awaits the owner's word. Tonight's ns-55 design
  note: the signal model (what fires, what dismissal means)
  should be designed platform-neutral from the start, with
  per-platform rendering (GitHub: PR comment + check
  annotations; GitLab: MR discussions + Code Quality report)
  — so the eventual dec-2 work is a rendering/provision
  translation, not a redesign.
- [ ] ns-59 · COVERAGE-GAP DECLINE ABORTS
  THE GATE IMMEDIATELY (owner-reported
  2026-12-09, from his own push on the
  v0.5.1 follow-up): when a coverage-gap
  prompt ("tool X is not installed —
  continue anyway? [y/N]") is answered NO,
  the push is stopped (correct) but the
  dispatcher keeps running the remaining
  checks and keeps asking FURTHER gap
  questions (shellcheck, then lizard, in
  his run) whose answers are moot — the
  push is already dead. Owner direction:
  a decline exits right then and there.
  Builder analysis, agreed: the current
  behaviour conflates two different
  things — check FAILURES should complete
  the report (show everything in one
  pass), but a gap DECLINE is an abort
  instruction from the user, not a
  finding; honour it immediately. Spec:
  on decline, print that tool's install
  next-step (already works — he noted the
  gitleaks command was given), stop the
  dispatcher, exit non-zero; no further
  checks run, no further prompts, and no
  later gap is recorded as accepted for a
  push that never happened. Interactive
  local pushes only — CI never prompts.
  Optional companion (not required):
  inventory ALL missing tools up front
  and prompt once. Slotting: a small
  dispatcher fix for the next round that
  touches hooks/pre-push — NOT jammed
  into the sealed v0.6.0 round (ADR-004
  round freeze).
- [ ] ns-60 · OWNER PROPOSAL — REPO-LOCAL
  ADDITIVE PATTERNS (raised 2026-12-09;
  proposal, not a ruling): the owner
  expected patterns to be global rather
  than sitting inside the pareto-repo-kit
  directory, and proposed that a project
  may additionally carry its OWN
  patterns file for project-specific
  patterns, with setup auto-adding it to
  that repo's .gitignore. Builder notes
  for when it's taken up: the global half
  already IS the design — discovery
  defaults to the TOOLING root's
  patterns-strict.txt + patterns-relaxed
  .txt (unioned), or $GATE_PATTERNS_FILE
  (multi-path, os.pathsep-joined); the
  file in his clone is the tooling
  checkout's own, gitignored at the
  tooling repo's .gitignore line 9, and
  the tier never runs in CI (ADR-003).
  The repo-local extension is sound ONLY
  as: personal-mode, additive-only (a
  repo may add patterns, never remove or
  weaken the tooling set), setup-managed
  gitignore entry. Agent mode must never
  read patterns from the repo being
  judged (ADR-001; same class as the
  v0.6.0 typos-config bug).
  OWNER PUSHBACK + BUILDER CORRECTION
  (2026-12-09): the personal-mode-only
  restriction was WRONG, owner is right.
  Additive-only is monotonic: the union
  of supervisor patterns + repo patterns
  can only flag MORE, never less — the
  repo is not supplying the patterns it
  is judged by, it is adding to them
  (his case: an agent that catches a
  near-miss secret class mid-task should
  be able to add the pattern). The
  typos-config bug was the opposite
  direction (repo config WEAKENING a
  check by blessing content). Constraints
  that keep additive sound in BOTH modes:
  (1) union semantics — no removal, no
  override; (2) supervisor/tooling files
  load FIRST — gate_common dedups by
  text with first-file-wins identity, so
  a repo file can never re-declare a
  supervisor pattern into a weaker tier;
  (3) loader stays fail-closed on
  malformed patterns. Residual risk is
  over-blocking / a pathological regex
  (DoS against the agent's own push),
  which fails loudly — not a gate-
  integrity hole. Personal-mode-only is
  struck from the proposal.
  TOOLING-CHECKOUT DRIFT (owner-reported
  2026-12-09): his Mac setup has drifted
  from the 2026-12-03 decision — working
  clone (~/projects/pareto-repo-kit) for
  development, consumed copy
  (~/dev-tools/repo-tooling) as THE
  tooling checkout at a known-good
  released tag, never developed in. His
  dev-tools copy is a stale Dec 3 clone,
  and his hooks/patterns effectively run
  from the working clone — the exact
  self-judging arrangement the design
  forbids (cf. the branch-push spike's
  devbox condition: tooling pinned to a
  release, never the branch under
  construction). Fix sequence (owner
  ops, natural moment = right after the
  v0.5.1 tag lands): pull dev-tools copy
  to the release tag; run repo-kit env +
  setup FROM the dev-tools copy so hooks
  point there; move the pattern files to
  the dev-tools tooling root. Also found:
  the patterns.txt in his working clone
  is very likely INERT — the current
  gate code has no reference to that
  filename; discovery reads patterns-
  strict.txt + patterns-relaxed.txt at
  the tooling root. Safety nets that
  held meanwhile: personal mode warns
  rather than silently passing, and CI's
  gate/gate runs released tooling, so no
  merge decision ever rested on his
  in-development local gate. Also
  clarified to the owner: install/
  inside pareto-repo-kit is the product's
  SOURCE (the CLI ships from that repo);
  setup never copies install/, tools/ or
  hooks/ into adopting repos — per-repo
  state is the hook shims, repo-kit.toml,
  workflow files, .coderabbit.yaml;
  per-machine state is the one tooling
  checkout + repo-kit env provisioning.
  His "install once globally, config per
  repo" model is the existing
  architecture.
- [ ] ns-61 · DEPLOYMENT MODEL — OWNER-
  REPORTED FROM LIVE USE (2026-12-09,
  design item; his three complaints are
  one root: the deployment model is
  "clone the dev repo and improvise,"
  not a designed install):
  (a) FRONT DOOR INCOMPLETE: `repo-kit
  setup` does not include `repo-kit env`
  provisioning — he learned at his first
  push, via coverage-gap prompts, that a
  second command was required. This
  contradicts the ns-42 front-door ruling
  (setup = the full door, zero-to-ready)
  and the standing standard that a step
  the user must remember is a design
  defect. Fix direction: setup runs (or
  defaults to) env provisioning as part
  of the door.
  (b) ARTIFACT / STATE SEPARATION: user
  state (pattern files, provisioned
  tools) must not live inside the
  versioned tooling checkout — updating
  the checkout must never touch user
  state, and a re-clone must not wipe
  it. Direction: a state home outside
  the checkout (GATE_PATTERNS_FILE
  already permits pointing discovery
  anywhere; the default location is the
  design change). Interim state lives at
  the dev-tools tooling root, as today.
  (c) SLIM DEPLOYMENT ARTIFACT: the
  consumed copy needs only install/,
  tools/, hooks/, templates/ — not
  PLAN.md, CONTRIBUTING.md, tests/, dev
  resources. Direction: a release
  distribution (artifact/installer) for
  the consumed side, vs a full clone for
  the development side.
  (d) DASHBOARD ENABLEMENT: the
  dashboard workflow renders the repo's
  public status dashboard and deploys
  to GitHub Pages, but REQUIRES a manual
  Settings -> Pages -> Source = GitHub
  Actions toggle — he ran merges with
  the workflow firing and no dashboard
  anywhere. If a user enables the
  dashboard, setup's hosted section
  should set the Pages source via API
  and surface the resulting URL (repo
  About website field / README link —
  GitHub's repo-page menu itself is not
  editable). Manual enablement steps are
  the same defect class as (a).
  RELEASE STATE (2026-12-09): v0.5.1
  MERGED, all gates green. Final CI
  evidence filed in staging
  review/packets/v051-final-*.txt —
  tests 825 passed / 0 failed / 2
  skipped (expected 824; the +1 is the
  follow-up patch's own new assertion).
  finish-release (tag re-point) pending
  the owner's stash dance around his
  uncommitted setup writes. The v0.6.0
  patch may now be cut against the
  merged tree.
  UPDATE (2026-12-09, later): v0.5.1
  release FINISHED — the owner forced
  the tag update through the gate's
  coverage-gap confirmations; the tag
  now points at the merge commit. Also
  discovered in the process: the setup
  writes (.coderabbit.yaml, the
  CodeRabbit setup doc, the .gitignore
  modification) had landed ON main at
  some point in the branch shuffle, so
  the adoption change effectively
  arrived via the side door rather than
  as its own judged commit — repo state
  now, cleanup only if his setup choices
  weren't final. ns-61(d) feasibility
  CONFIRMED same day: the Pages source
  toggle is API-settable (POST
  /repos/{owner}/{repo}/pages with
  build_type=workflow; PUT to change an
  existing source), and the About
  homepage is API-settable (gh repo edit
  --homepage). Setup's hosted section
  can therefore do both; no manual
  settings step needs to survive into
  the design.
  CORRECTION (2026-12-09, owner): Pages
  was ALREADY set to GitHub Actions and
  the dashboard already existed — the
  builder's "manual toggle never
  flipped" diagnosis was wrong. The real
  defect is SURFACING: the dashboard's
  URL appeared nowhere — not printed at
  setup end, not in the repo About
  field, not in the README — so a
  working feature was undiscoverable.
  Same class as ns-55's principle: what
  needs the human must reach the human
  where they are. Owner set the About
  homepage himself (done).
- [ ] ns-62 · NEXT ROUND = DEPLOYMENT
  FIXES (owner-proposed 2026-12-09,
  builder concurs): a small round of
  the defects today's live use exposed.
  Contents:
  (1) ns-59 — coverage-gap decline
      aborts the gate immediately.
  (2) ns-61(a) — `repo-kit env`
      provisioning INSIDE `repo-kit
      setup` (front door completes;
      promoted from design item to
      next-round fix at owner's word).
  (3) Dashboard surfacing in setup's
      hosted phase (phase 2): when the
      dashboard is enabled, setup flips
      the Pages source to GitHub Actions
      (API, build_type=workflow); sets
      the repo About homepage to the
      dashboard URL ONLY IF the field is
      currently empty — never overwrite
      an existing website (owner rule);
      adds the dashboard link at the top
      of the README; and PRINTS the
      dashboard URL at setup end. The
      pareto-repo-kit README link itself
      rides this round (owner declined a
      branch just for it — main is
      protected).
  (4) Candidate rider, owner's call:
      ns-60 additive repo-local patterns
      (design settled 2026-12-09).
  EXCLUDED, stays design-level: ns-61(b)
  artifact/state separation and ns-61(c)
  slim deployment artifact — a redesign,
  not fixes; this round stays small.
  SEQUENCING (cadence): v0.6.0 is the
  one round in flight beyond the last
  merged release; the deployment round
  is scoped now, BUILT after v0.6.0
  merges — v0.6.1 if it stays
  patch-sized.
  AMENDMENT (2026-12-09, owner live
  test): ns-62 item (2) as logged is
  INSUFFICIENT. `repo-kit env` is
  report-only BY DESIGN — its own
  registered summary: "report the
  tooling checkout's mode and whether
  the external tools the checks call are
  installed"; state line: "none — env
  only reports." It was built for
  dev-container entrypoints, where the
  image bakes the binaries in at build.
  On a workstation NOTHING in the kit
  installs the tools: CI installs pinned
  copies in-workflow, the gate prints
  per-tool install next-steps, and the
  human is left to install 8+ tools by
  hand — the manual-step failure in its
  purest form, and the owner's
  expectation ("env installs the
  dependencies") is the reasonable one.
  Item (2) therefore becomes: BUILD A
  REAL PROVISIONER — an explicit install
  action that fetches the pinned,
  sha256-verified binaries (the exact
  pins CI uses) into the tooling/state
  area, and have setup run it. This
  does not breach ADR-002: the gate
  never downloads at run time;
  provisioning is a separate explicit
  act, precisely what CI's install steps
  already do. env remains the reporter —
  the provisioner's end-state is
  verified against env's own checklist
  (the ENV_TOOLS coverage the v0.6.0
  review enforced).
  RATIFIED (2026-12-09): the deployment
  fixes ship as v0.6.1 (after v0.6.0
  merges; scope as logged in ns-62 +
  the provisioner amendment). Owner's
  acceptance test, his own plan: once
  v0.6.1 lands he re-runs setup cold and
  judges whether it works as intended —
  zero-to-ready with no extra commands
  and no surprises at first push. The
  round's proof is that cold re-run, not
  the suite alone.
  PATCH DELIVERED (2026-12-09): the
  v0.6.0 patch is cut and in the owner's
  hands with its runbook
  (~/workspace/your_files/repo-kit-v060
  .patch, 292,683 bytes, sha256
  7f45cb0c…; APPLY-v060.md). Method:
  synthetic base = round base 6910895
  with PLAN.md and tests/run_tests.sh
  replaced by the owner's actual merged
  versions (byte-verified blobs), diffed
  to round head c1bca83, codebase map
  excluded (the PR bot regenerates it).
  Verified: applies cleanly to a
  reconstruction of his merged tree and
  the result is identical to the round
  tree on every patched path; check_pins
  passes. Awaits his apply + PR.
- [ ] ns-63 · MAP WRITE-BACK TIMING
  (owner-raised 2026-12-09 from live
  use): the map-refresh bot commits to
  the PR branch after every CI run, so
  the owner's next push minutes later is
  rejected as out of sync — on every PR,
  for every repo-kit user. Not a bot
  bug: the known tax of "a bot writes to
  a branch humans also push to."
  Mainstream arrangements avoid exactly
  that shape: the bot owns the branch
  outright (Dependabot/Renovate), or CI
  is verify-only and generation happens
  locally before push (Kubernetes
  codegen), or write-back lands
  post-merge where the natural sync
  point is. pre-commit.ci is the popular
  exception and its users do learn the
  pull-the-autofix-commits ritual — the
  outcome the owner is questioning.
  OPTIONS: (a) status quo (ADR-010
  write-back on PR branches); (b)
  POST-MERGE-ONLY refresh — bot commits
  the refreshed map to main after merge;
  the branch never diverges; the map is
  stale during PR review (a generated
  file's diff is not reviewed anyway);
  side-benefit already on record from
  the branch-push spike: the write token
  leaves PR-triggered runs entirely;
  (c) verify-only in CI + local
  regeneration (shifts work to push
  time); (d) don't commit the map at all
  (dashboard-only; loses the in-repo
  artifact ADR-010 wanted); (e) lesser
  refinement of (a): skip the bot commit
  when only the describes-commit line
  would change (structure unchanged).
  BUILDER RECOMMENDATION: (b). The
  map's consumers — review, digest,
  dashboard — all read it at main state;
  the freshness that matters is "main's
  map describes main," which (b)
  guarantees minutes after every merge.
  Needs a companion disposition change:
  in-PR map staleness becomes a warning,
  never a freshness failure. Amends
  ADR-010's trigger, not its principle.
  Candidate for the v0.6.1 deployment
  round with the owner's word; not
  silently added to ns-62.
  RULED (2026-12-09): owner likes and
  adopts post-merge-only write-back as
  the direction. MECHANISM CONSTRAINT
  found the same day (builder, from the
  record): it does NOT work with today's
  GITHUB_TOKEN — the branch-push spike
  verified the actions actor is not a
  bypass actor on his Variant B ruleset,
  so a direct bot push to protected main
  is rejected like anyone else's. Making
  it real requires the bot identity in
  the ruleset bypass list — naturally
  the kit's own GitHub App (ADR-012),
  contents-write only, its refresh
  workflow pinned from the tooling repo;
  GitHub cannot scope a bypass by path,
  so the map-only discipline is by
  workflow construction, and Variant B
  gains one named exception: "no direct
  pushes to main except the map bot."
  That trade is the owner's to accept
  when the App lands. SHORTCUT KILLED
  on inspection: refreshing on PR
  approval dies on stale-review
  dismissal — the bot's refresh commit
  would dismiss the very approval that
  triggered it. Bypass-free alternative
  is publish-don't-commit (map rendered
  into the dashboard site; retires the
  in-repo artifact ADR-010 chose and
  re-homes the freshness check) —
  bigger than it looks. SEQUENCING:
  direction ruled now; mechanism lands
  with the ADR-012 App in the loop
  round; v0.6.1 leaves map timing alone
  rather than half-fixing it.
- [ ] ns-64 · DASHBOARD REDESIGN —
  SUMMARIZED, CAPPED, BLUF-FIRST
  (owner-directed 2026-12-09 after
  viewing the live dashboard; LOGGED AS
  A NEXT STEP, not a fix-now): the
  dashboard renders PLAN next-steps
  verbatim — ns-21 fills a page, ns-29
  runs multiple pages of scrolling. It
  was built exactly as specified; the
  specification is what changes. Owner
  directions, in his words' substance:
  (1) CORRECTED BY OWNER (2026-12-09,
  same day): his message first stood by
  listing ALL next steps, then REVISED
  itself on seeing the length — the cap
  in (3) SUPERSEDES the all-listed
  stance as the dashboard's display
  rule. The builder's first summary
  wrongly carried both as coexisting
  points. PLAN.md stays the canonical
  full text; the dashboard does not
  list everything.
  (2) The dashboard needs a BLUF layer
  on top: each next step shown as a
  plain-language summary of a couple of
  lines, title bolded, possibly
  structured fields (what it touches,
  what it adds) — format to be designed,
  not dictated here.
  (3) Cap the next-steps shown (his
  range: the next 3–4, up to 10 open),
  summarized, with a link to PLAN.md
  for the complete list and full
  context. The NUMBER is a deliberate
  estimate, chosen to roughly capture
  the next round of development —
  knowingly imperfect: sometimes too
  many, sometimes too few, sometimes
  items that land in a different round.
  That imprecision is accepted, not a
  defect to engineer away.
  (4) CAP EVERY SECTION's box height;
  overflow scrolls INSIDE the box,
  never stretches the page. (He
  considered moving open decisions
  above decision records and rejected
  his own idea in the same breath:
  another project carries ~76–100+
  ADRs, so reordering by today's sizes
  is wrong — capping is the fix, not
  order.)
  (5) Recent activity moves closer to
  the top (owner's lean). SECTION ORDER
  overall is NOT settled by the owner:
  his provisional lean is keep-as-is,
  but the final call is explicitly
  delegated to the design persona and
  the data-presentation analyst when
  the work is scheduled (corrected
  2026-12-09 — the first summary
  recorded "order unchanged" as a
  direction; it is an open question
  with an owner lean).
  (6) METHOD: a design persona and a
  data-presentation analyst persona
  (presenting data to decision makers)
  review the dashboard before/with the
  redesign — a judgment-panel task when
  scheduled. Their remit includes the
  section order (see (5)).
  Builder note: this is the dashboard
  catching up to the owner's 2026-12-01
  human-review design — the dashboard
  was always supposed to carry a
  generated BLUF/summary layer (agent-
  generated, explicitly untrusted,
  rendered at render time, never stored
  as state) over the canonical records.
  The raw-verbatim render predates that
  ruling being applied here. Renderer
  lives in tools/render_dashboard.py;
  the summary layer is a generation
  step at render time over PLAN/ADR
  text, with the full text one click
  away.
  CI DIAGNOSIS (2026-12-09, v0.6.0 PR):
  gate/gate PASSED; this-prs-gate and
  tests FAILED; map-refresh job hung
  with all steps complete (log ends at
  runner cleanup) — owner advised to
  cancel it; one occurrence, noted.
  Tests: 1206 passed / 29 failed / 4
  skipped, ALL 29 one cause — the round
  added the new engines' install steps
  to this-prs-gate but NOT to the tests
  job; typos' scan set is every text
  file, so every fixture push hit a
  missing-engine coverage gap with no
  terminal and failed closed. Reproduced
  locally by invoking the dispatcher
  directly (identical stamp/verdict).
  Product code behaved as designed; CI
  provisioning omission — the v0.5.1
  harness class, one level up.
  this-prs-gate: ShellCheck parsed a
  prose comment at tests/run_tests.sh:
  3239 ("# shellcheck: findings...") as
  a directive — SC1073. Follow-up patch
  delivered + verified (installs the
  three engines in the tests job;
  rewords the comment); expected after:
  tests 1235 / 0 / 4.
- [ ] ns-65 · CI TIMEOUT INVARIANT
  (owner-raised 2026-12-09 after the
  map-refresh hang): his research is
  accurate — GitHub's default job
  timeout is 360 min, cancellation is
  unavailable during runner allocation
  and during teardown/finishing, and
  timeout-minutes is the lever. STATE
  TODAY (verified in the round tree):
  every kit job already carries
  timeout-minutes: 15 — gate, tests,
  this-prs-gate, map-refresh (template
  AND self-gate), dashboard; caller jobs
  inherit the reusable workflows' job
  timeouts. The 43-minute hang happened
  ANYWAY because timeout-minutes counts
  execution time, and his job's steps
  had COMPLETED — the stall was in the
  teardown/reporting phase (log ends at
  "Cleaning up orphan processes"), the
  phase neither cancel nor the timeout
  reliably governs. Lowering the numbers
  is therefore not the fix for what he
  hit. The durable item for v0.6.1: a
  mechanical check (check_pins-style)
  that FAILS if any job in the kit's
  workflows or templates lacks an
  explicit timeout-minutes — an
  invariant, not a one-time edit — so
  no future job ships unbounded.
  Comfort already in the design: the
  map-refresh job is never a required
  check and never feeds the stamp, so a
  hung refresh cannot block a merge.
- [ ] ns-66 · BOT WRITE-BACK RE-TRIGGERS CI
  (owner-reported 2026-12-09): every PR
  push produces TWIN workflow runs —
  one for the owner's synchronize, one
  for the map-refresh bot's write-back
  synchronize (actors in his run list:
  ultimaventures vs github-actions[bot]);
  the bot's Gate run parks in "Action
  required" (GitHub holds bot-triggered
  runs for approval), and CodeQL twins
  the same way. Started when write-back
  landed (ns-29 era) — matches his "a
  few rounds ago". Interim fix, small:
  the refresh commit message gains
  [skip ci], so the bot's push fires no
  runs at all (kills the twins and the
  approval noise; does NOT fix the
  branch-divergence tax). Structural
  fix is ns-63 (post-merge write-back,
  ruled; lands with the App). [skip ci]
  is a v0.6.1 candidate — owner's call.
  RUN-2 ADDENDUM (v0.6.0 PR, diagnosed
  2026-12-09): follow-up #1's workflow
  half landed (tests 1206/29/4 →
  1235/7/2) but its comment reword did
  NOT reach the branch (run-2 log still
  flags the original line 3239) —
  re-delivered in follow-up #2 with a
  grep-verify step. The 7 remaining
  failures: (a) ONE hadolint case — the
  fixture Dockerfile's "MAINTAINER
  t@example.test" matches the fixture
  tooling's relaxed pattern #2, so the
  patterns tier blocks every full push
  of that fixture; the tier-disabled
  case could never pass as written
  (reproduced locally; the gate report
  names the pattern hit). Fixture fix:
  MAINTAINER docker-team. (b) SIX
  defaults prompt cases — the gate's
  terminal helper returns no-tty when
  GITHUB_ACTIONS is in the environment
  (by design for real CI), and the
  suite's pty pushes inherit the
  variable from the runner, so the
  simulated local push never asks
  (reproduced locally both ways; the
  v0.5.1 passes of these cases on the
  same code remain unexplained — the
  fix makes the cases hermetic, which
  is the suite's own rule). Harness
  fix: push_pty scrubs GITHUB_ACTIONS,
  the same scrub the ci_checks cases
  already apply per-case. Follow-up #2
  delivered 2026-12-09 (one file,
  tests/run_tests.sh, 1,719 bytes);
  expected: tests 1242/0/2, gate green;
  tiers past shellcheck in this-prs-
  gate run over the round's content
  for the first time on the next run.
  CORRECTION (same evening): the reword
  WAS already committed on v060-round —
  the owner's grep found no original
  line and his tree was clean for that
  file; the run-2 zip predates the
  reword commit (two pushes, not one).
  Follow-up #2 re-cut to the two test
  fixes only (1,199 bytes), verified
  against a reconstruction of the
  branch as it stands. The builder's
  "never landed" claim in the first
  version of the note was wrong; the
  working-tree-vs-commits distinction
  still explains the shape, one level
  up: the zipped run and the branch
  head were different commits.
  SECOND CORRECTION (same evening, the
  real mechanism): range tiers grade
  EVERY DISTINCT BLOB in the range
  (check_blobs.range_blobs — every
  commit, deduped by blob), not the
  tip tree. Follow-up #1's reword added
  a clean blob but the round commit's
  original blob remains in the PR range
  and fails SC1073 on every run — run
  2's log even shows run_tests.sh
  linted twice (old blob flagged, new
  blob clean). Stacked fix commits can
  NEVER cure a range-graded bad blob;
  the branch must be squashed/rewritten
  so the bad version leaves the range.
  Owner instructed: apply follow-up #2,
  reset --soft to origin/main, one
  round commit, re-tag, force-with-
  lease. STANDING LESSON for future
  rounds: a mid-range fix that must
  ERASE a blob (lint-fatal content,
  pattern hits, secrets) requires
  history rewrite before merge, not a
  follow-up commit — and reviewer/
  builder diagnosis must check WHICH
  blob a range tier flagged before
  concluding a fix "didn't land".
  LIVE-USE ADDENDUM (2026-12-09, the
  v0.6.0 tag push): the owner's local
  gate blocked his tag force-push —
  (a) most engines unprovisioned on
  his Mac (ns-61, as scoped); (b) the
  SHELLCHECK tier's gap prompt did not
  register his typed "y" while the
  identical prompts for gitleaks,
  jscpd, lizard, opengrep and typos
  all confirmed — the tier then
  recorded FAILED (unconfirmed gap)
  rather than skipped. ns-59 family:
  the per-tier gap-prompt paths are
  not behaviourally identical (the
  shellcheck wrapper invokes the
  helper as a subprocess on the
  hook's stdin; others differ) —
  v0.6.1's abort-on-decline work must
  also unify how answers are read.
  (c) Cosmetic: the stamp/verdicts
  record the three new tiers by script
  name (90-sast.sh etc.) instead of
  canonical name on the local push
  path. (d) There is no uninstall
  command — removal is manual (hook
  shims out); owner asked directly.
  Deployment-round material, all of it.
ns-67 — Gate terminal output redesign
  (owner, 2026-12-09, from live use):
  the pre-push gate prints too much,
  not readably. Direction: the full
  report/log belongs in a FILE the
  user can open afterwards; the
  terminal shows a short, readable
  summary — what ran, what failed,
  what needs them — and where the
  full log lives. Same treatment as
  ns-64: a design persona and a
  data-presentation analyst review
  the output before/with the build.
  Cut anything the terminal does not
  need; nothing decision-relevant is
  lost because the file carries it.
ns-68 — Bulk findings at adoption:
  grouped disposition, not auto-fix
  (owner-raised 2026-12-09, from the
  run-3 typos experience). Problem:
  ns-52's whole-repo scan on an old
  repo will surface hundreds of
  findings; nobody triages them one
  by one, but blanket auto-fix is
  unsafe for spell-check class tiers —
  the typos engine's own -w would
  have "corrected" unparseable (a
  legitimate word, single dictionary
  candidate) and the planted
  misspelling inside the suite's
  fixtures (breaking the
  tests that plant it). Dictionary-
  unambiguous is not intent-safe.
  Shape recorded: (1) findings are
  presented GROUPED (by token / rule
  / path class) — run 3's 76 findings
  were ~6 decisions; (2) per-group
  disposition: fix, bless (config),
  exclude, or baseline; (3) the
  ns-52 baseline is the bulk
  mechanism — the past is one
  decision, the gate judges new
  findings after it; (4) auto-fix is
  never a gate behaviour — it is a
  separate explicit action producing
  ONE reviewable diff, and only for
  fix classes a tool itself certifies
  behaviour-preserving (ruff safe
  fixes, clippy MachineApplicable;
  formatters are total-per-file and
  semantics-preserving by contract,
  but unselective). Spell-check never
  auto-fixes. Lands with ns-52's
  design round; a per-tool fix-safety
  spike for the defaults pack is the
  prep if the owner wants it.
ns-69 — Finding disposition is a
  product surface, not homework
  (owner, 2026-12-09). The run-3 fix
  was agent-executed triage: bless
  two words, exclude one file, rejoin
  one split word. A non-agentic user
  facing the same report today gets
  findings and NO remedy — they would
  have to hand-write _typos.toml,
  including the **-glob form the
  builder only found by testing the
  real engine twice. Owner's worry,
  endorsed: a gate whose findings
  need an agent to dispose of them
  creates work for everyone else.
  Shape: (1) every tier's report ends
  with the disposition menu for its
  own findings — the exact action
  per finding class, in the report;
  (2) interactive pushes offer
  GROUPED disposition (ns-68) and
  the TOOL writes the config — the
  user decides, never transcribes;
  (3) CI (no terminal) prints the
  ready-to-commit config snippet;
  (4) a machine-level personal
  dictionary (tooling/state level,
  personal mode) so blessing a word
  once can apply across a user's
  repos, with repo config adding on
  top — today per-repo config is the
  only level that exists in personal
  mode. Principle: a finding without
  a one-step remedy is unfinished
  work. Cluster with ns-52/ns-68
  (adoption UX) and ns-67 (output).
  ns-69 ADDENDUM (owner feedback,
  2026-12-09) — logged as an OPEN
  DECISION, explicitly NOT a next
  step and not a ruling:
  (a) The one-step-remedy principle
  is a GUARDRAIL, not a
  non-negotiable gate; exceptions
  are expected.
  (b) Owner's concern: disposition
  machinery for all eleven checks
  could get out of control, and even
  grouped dispositions could become
  a 25-question interrogation after
  every run. The workflow shape
  needs more research and shaping
  before any build.
  (c) Owner's floated mitigation
  (idea, not decision): setup asks
  whether the user will have an
  agent reviewing findings and
  helping apply fixes (and whether
  they use devbox); agent-assisted
  users get everything recommended
  on; non-agent users get the
  high-volume, case-by-case-triage
  checks recommended OFF or down —
  the ones whose findings are dense
  and whose quality payoff does not
  justify human triage (his examples
  of the type: spell-check, mutation
  testing — explicitly not a ruling
  on those two). Rationale: an agent
  is a phenomenal triager of a
  76-finding report; a human is not.
  Builder feedback given in chat the
  same evening (advisory middle
  state, persistence bounding the
  question count, blocking-requires-
  remedy-or-stakes formulation) is
  discussion, not record — the
  decision stays open pending the
  shaping work.
  ns-67/ns-69 ADDENDUM (owner,
  2026-12-09): advisory output
  discipline. Owner endorses the
  spell-check default split by
  surface (docs blocking, code
  advisory) as a design direction
  for the shaping work. His
  correction to the advisory
  recommendation: advisory findings
  printed in full in the terminal
  train the user to skim and ignore
  EVERYTHING the gate prints — his
  own behaviour over the last few
  pushes: check the bottom line
  (did the push succeed?), ignore
  the rest, even while the patterns
  scan was really running. Noise
  doesn't just waste attention, it
  devalues the tiers that matter.
  Direction for the ns-67 redesign:
  advisory checks print a SINGLE-
  LINE terminal summary (finding
  count, severity split where the
  tier has one) with the full
  findings in the report file; the
  terminal is reserved for blockers
  and decisions. Design/data-
  presentation review covers this
  with the rest of ns-67.
  ns-66 CORRECTION (owner, live at
  the v0.6.0 merge, 2026-12-09): the
  bot-triggered twin Gate run DOES
  block merge. The builder's earlier
  claim ("not a required check,
  cannot block") was wrong. The
  mechanism: the map bot's write-back
  commit moves the PR head, so the
  bot-triggered run is the required
  gate/gate check FOR THE HEAD
  COMMIT — and it sits in "Action
  required", so GitHub refused the
  merge (no override available)
  until the owner approved the run.
  Consequences: the [skip ci] interim
  is not noise reduction, it is a
  merge-unblock, and its priority
  rises accordingly; ns-63 (post-
  merge write-back) remains the
  structural cure. Verify the
  skipped-run required-check
  semantics before relying on
  [skip ci] (checked 2026-12-09 —
  see the same evening's chat).
  RELEASE-NIGHT NOTES (2026-12-09,
  v0.6.0 close-out): (1) finish-
  release.sh reads VERSION BEFORE
  its own pull — on a stale main it
  refused against the WRONG version
  (named v0.5.1 while merging
  v0.6.0). The guard worked; the
  message misleads. v0.6.1 candidate:
  pull first, then read VERSION.
  (2) The pre-merge tag must sit on
  the FINAL branch head: follow-up
  #3 landed after the last re-tag,
  so the tagged tree lagged the
  merged tree by exactly #3 (plus
  any bot map refresh) and finish-
  release rightly refused. Runbook
  discipline: any post-tag commit —
  fix or bot — means re-tag before
  merge. (3) The tooling repo's own
  .gitignore carries the committed
  managed block (dogfood state);
  running uninstall in the dev clone
  strips it and leaves a permanent
  dirty tree against main. The dev
  clone is the factory, not a
  customer: do not setup/uninstall
  against it.
  v0.6.0 RELEASED (2026-12-09):
  PR #10 squash-merged as a87baf7,
  finish-release re-pointed the
  v0.6.0 tag at the merge commit
  after the explained-difference
  re-tag (follow-up #3 + bot map).
  The round is closed; v0.6.1
  (deployment fixes, ns-62) is
  unblocked and waits on the
  owner's word to build.
  ns-62 FINAL SCOPE (audited against
  the owner's existing-state filter,
  2026-12-09 evening — only things
  broken in the CURRENT product, no
  future-state design work):
  1. ns-59 coverage-gap decline
     aborts the gate immediately.
  2. Gap-answer reading unified
     across tiers (today's shellcheck
     prompt flake: its wrapper invokes
     the helper on the hook's stdin
     while other tiers read the
     terminal — same question, same
     behaviour, every tier).
  3. Real provisioner run by setup;
     env verifies (ns-62 item 2,
     unchanged).
  4. Dashboard surfacing in setup's
     hosted phase (ns-62 item 3,
     unchanged).
  5. finish-release.sh: pull BEFORE
     reading VERSION (tonight's
     misleading v0.5.1 refusal).
  6. RELEASING.md: re-tag discipline
     — the tag sits on the FINAL
     branch head; any post-tag commit
     (fix or bot) means re-tag
     before merge.
  7. Stamp/verdicts use canonical
     check names for the three new
     tiers on the local push path
     (tonight they printed as
     90-sast.sh / 91-hadolint.sh /
     92-typos.sh).
  EXCLUDED by the filter, with
  reasons: the bot merge-block
  (structural fix is ns-63, gated
  on the ADR-012 App; the [skip ci]
  interim is UNVERIFIED and may
  leave the required check
  unreported — builder's call,
  delegated by the owner: it stays
  out until the two-minute live
  test settles it); ns-65 timeout
  invariant (hardening, nothing
  broke); ns-60 repo-local patterns
  (feature); ns-67/68/69 output and
  disposition design (shaping
  stage); ns-61(b)/(c) state
  separation and slim artifact
  (design-level, as ruled).
  BLOCKING DECISIONS: none. The
  provisioner's install location is
  a builder's call (least-surprise
  default, reported in the ledger),
  not an owner gate. Owner
  authorized the full test-writer
  -> builder -> clean-room reviewer
  loop to run overnight, 2026-12-09.

ns-70 — v0.6.2 cold-setup fix round (2026-12-14, from
the R6 cold Mac acceptance run): stock-macOS Python
3.9.6 provisioning (validated tar extraction fallback
when tarfile lacks the data filter; pip
--break-system-packages only with the EXTERNALLY-MANAGED
marker), post-setup banner failure report, rechecked
still-missing summary, context-aware subcommand footers
inside setup, pattern-list append flow (dedup, count +
categories report; --force still replaces; names
question widened to companies/organizations), plain
repo-kit shim into the tools dir, gate PATH fallback
(install dir appended, PATH wins; agent mode reads the
dir only from enforced.env), README quick-start landing
(help route: GitHub Issues, best-effort), dogfood
seeding (CODERABBIT-SETUP.md + gitignore block refresh).
Still queued: thin shim, no prompt deadline in personal
mode, decline stops the whole push.

ns-71 — v0.6.3 fix round (2026-12-18, R11 + R10): hygiene
entry-point parity (all seven pre-commit-hooks tools linked
into the tools dir; parity test vs file_hygiene HYGIENE_TOOLS),
tools-dir fallback in hygiene lookup, missing tool = named
coverage gap with remedy, never a false finding; gate end
summary banner (failures first with fix lines, warnings
grouped, advisory counted; final dispatcher line names the
failed checks); commit-msg type-prefix menu (TTY + personal
only, feat/fix/docs/chore glossed, other/edit, ignore,
git-config off-switch named in menu, no auto-ignore; agent
mode hard-fails with remedy); CODEOWNERS escalation (R10:
non-owner PR touching CODEOWNERS hard-fails in CI, owner
merges via bypass; CODEOWNERS in self-modification sets).

ns-72 — v0.7.0: C++ support (clang-format canonical 12th
check, pip pin 23.1.8; gersemi + clang-tidy advisory tiers
inside it, tidy database-gated), user-flow map standard
(R8) + advisory freshness, decline stops whole push,
disabled-check tools excluded from setup provisioning.
