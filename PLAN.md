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
- [ ] ns-17 · v0.4.8 review path (split out of ns-16 in the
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
- [ ] ns-33 · v0.4.9 FIX ROUND (owner-authorized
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

## Open decisions

Tracked here until decided; a decision lands as an ADR in `adr/` and is
removed from this list in the same commit.

- [ ] dec-1 · Machine identity for agent pushes: a GitHub App (1-hour
  installation tokens, distinct `app[bot]` actor) vs a dedicated machine
  user account (simpler, long-lived credentials). Until one exists,
  agents holding the owner's personal access token authenticate AS the
  owner, so `repo-kit provision` Variant B (required approvals) is
  unenforceable and Variant A semantics apply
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
