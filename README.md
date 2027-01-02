# Pareto Easy Repo Kit
[Project dashboard](https://ultimaventures.github.io/pareto-repo-kit/)

The Pareto idea applied to repository setup: the small set of steps that
gets a new repo most of the benefit — a public status dashboard generated
from the repo's own history, a plan/decision-record format, a two-tier
pre-public gate, and one-command GitHub provisioning. One repository,
several ways of being consumed — pick per piece, nothing forces the
others. The toolkit's command is `repo-kit` (see `install/repo-kit`);
the checkout folder may be named anything.

## Quick start

Repo-kit checks your work before it leaves your computer: every time
you push to GitHub, it looks for leaked secrets and personal details,
known-vulnerable dependencies, and a short list of common mistakes —
and stops the push only when it finds something that matters.

**Which reader are you?**

- **New here** — stay on this page; you need nothing else to start.
- **Changing a setting** — see [Power-user settings and overrides](#power-user-settings-and-overrides).
- **Building an agent environment** — see [Agent mode](#two-modes-personal-and-agent).

> **Before you start, three things worth knowing**
>
> 1. Repo-kit is installed once on your computer, then switched on
>    **per project**. It never gates a project you didn't enrol.
> 2. By default nothing leaves your computer. The hosted parts
>    (GitHub CI, dashboard, optional CodeRabbit reviewer) are opt-in
>    and setup asks before each one.
> 3. Everything setup does can be undone from the same place —
>    see [Getting out](#getting-out).

### The first five minutes

You need: a computer with `git` and Python 3, a terminal, and a
project folder that already exists. To check the first two, type
`git --version` and `python3 --version` — a version number from each
means you're set; an error means install that one first (both are
free from git-scm.com and python.org). A GitHub account is only
needed for the optional hosted parts.

**1. Get repo-kit.** Clone it once — that just means download a
copy. This command creates the `~/dev-tools/repo-kit` folder for
you; you don't need to make anything first:

```sh
git clone https://github.com/ultimaventures/pareto-repo-kit.git ~/dev-tools/repo-kit
```

**2. Run setup inside your project.** Setup is one command. It fills
in what's missing, skips what's already done, and asks before it
installs or changes anything:

```sh
cd your-project
~/dev-tools/repo-kit/install/repo-kit setup
```

Setup installs a plain `repo-kit` command into `~/.local/bin` (the same folder the check tools go to), so the long path above is needed only for this first run — as long as that folder is on your PATH, which setup tells you how to check.

**3. Answer the questions.** In order, setup asks:

- **Your private pattern list** — your email addresses, domains you
  own, usernames, and similar identifiers, so the checks can stop
  them leaking into a public repo. Press Enter to skip any question.
  The list is stored only on your computer and is never uploaded.
  Three yes/no questions (block any `@gmail.com` address, block your
  home-folder paths, block Tailscale names — Tailscale is a private
  networking tool; if you don't use it, the default is still fine)
  default to yes; answer `n` to any you don't want. Skip everything
  now if you like: re-running setup later offers to add to the
  list, so you can add your details whenever you're ready.
- **Install the missing check tools now? [Y/n]** — the twelve small tool packages
  the checks use. Yes (Enter) downloads them, pinned to
  exact versions and verified by checksum, into `~/.local/bin`.
  Two of them (gersemi and clang-tidy) power advisory tiers
  only and are best-effort: if either fails to install, setup
  still succeeds and that tier skips by name when it runs.
  No leaves them missing; setup prints the one command that installs
  them later. They are free, need no account, and the checks
  themselves never download anything when they run.
  The checks find the tools in their install folder automatically;
  you never edit your PATH for them.
- **Your project's own commands** — if your project already declares
  format/lint/build/test commands (lint just means automated
  code-style checking), setup offers to adopt them into
  `repo-kit.toml` so they run as part of the checks. Yes adopts,
  no is remembered and not re-asked at push time. It also asks which
  languages to set up defaults for; Enter keeps what's there,
  `none` skips.
- **Hosted parts, last and separate** — "Set up CI on your hosted
  repo? [y/N]" (CI means the same checks running on GitHub after you
  push) and, for public repos, "Enable CodeRabbit? [y/N]".
  Both default to **no**. Saying no changes nothing on GitHub and
  nothing about the local checks. You can turn either on later.

**4. Check it worked.** Setup ends with a closing checklist. You're
done when it shows `[found]` for your pattern list, a line starting
`[found] pre-push hook: the repo-kit dispatcher is present at`
(your hook's location follows), and the line "Run `repo-kit setup`
again any time — it picks up what's still open." Re-running setup
is always safe. From then on, plain `repo-kit` is the command — the
long path in step 2 was only for the first run.

Any time after that:

- `repo-kit` on its own — read-only status: what's set up, where.
  Changes nothing, asks nothing.
- `repo-kit env` — tool status: which check tools are installed and
  which mode you're in. Also read-only.

### What happens when you push

Pushing works the way it always did. Before anything is sent,
repo-kit runs twelve checks over what you're about to publish:

| Check | In plain words | Can it stop the push? |
|---|---|---|
| patterns | Your private identifiers (from step 3) in messages or files | Yes |
| gitleaks | Secrets — keys, tokens, passwords | Yes |
| hygiene | File basics: merge-conflict markers, oversized or junk files | Yes |
| shellcheck | Mistakes in shell scripts | Yes |
| repo-checks | Your project's own format/lint/build/test commands | Yes, if you adopted any |
| osv-scanner | Dependencies with known vulnerabilities | Yes |
| duplication | How much of the code is copy-pasted | No — report only |
| complexity | Functions that have grown hard to follow | No — report only |
| sast | Dangerous code patterns (for example `eval` on outside input) | No — report only |
| hadolint | Mistakes in Dockerfiles | Yes |
| typos | Spelling mistakes in text and filenames | Yes |
| clang-format | C/C++ formatting (plus CMake and clang-tidy advice) | Yes, for formatting |

A check with nothing to check just passes quietly — no Dockerfiles
means the hadolint check has nothing to do, and that's a pass, not
a problem. Same for shell scripts, dependencies, and the rest.

Three kinds of result, and the difference matters:

- **Warning** — printed, never blocks. The push goes ahead.
- **Hard failure** — a blocking check found something. The push
  stops, nothing is sent, and the report names the file and the
  problem. Fix it and push again; your work is untouched.
- **A check that can't run** (for example its tool isn't installed)
  — repo-kit asks you on the terminal rather than silently skipping
  it. Answering no stops the push. (The question currently has a
  countdown; if it runs out, that counts as no.)

**What a stopped push looks like.** Say the typos check catches a
spelling mistake. You'll see lines like these, then the push stops
and nothing is sent:

```text
typos: README.md:12: 'recieve' -> 'receive'
typos: 1 typo(s) in 3 changed text file(s) — this check fails
repo-tooling: a hard check failed — push stopped. Fix and re-push
```

Fix the word, commit, push again. That's the whole loop.

**If a push stops and you believe the check is wrong,** your
escapes, shortest-lived first:

1. **A check that couldn't run, this push only:**
   `REPOKIT_ALLOW_COVERAGE_GAPS=1 git push` — type it exactly like
   that, in place of your usual `git push`. It proceeds despite a
   check that couldn't run, lasts one push, and does **not** override
   a check that ran and found something.
2. **This repo, until you reverse it:** `repo-kit checks --off typos`
   turns a check off; `repo-kit checks --on typos` turns it back on.
   `repo-kit checks --advisory typos` keeps it reporting but stops
   it blocking; `--blocking` reverses that.
3. **Ask for help:** if a check still looks wrong after the escapes
   above, open an issue at
   https://github.com/ultimaventures/pareto-repo-kit/issues —
   include the check name and the report line; both are printed
   when the push stops. Repo-kit is pre-release and maintained by
   one person, so answers are best-effort.

### What runs by default, and what doesn't

- **On by default:** the twelve local checks above, in projects you
  enrolled. Nothing else.
- **Opt-in, setup asks first:** GitHub CI (the same checks plus a
  project dashboard page on GitHub Pages), the codebase map kept
  fresh by CI, and CodeRabbit, a third-party reviewer that comments
  on pull requests (public repos free; setup explains its training
  terms in plain words before asking).
- **Never by default:** agent mode. It exists for supervising AI
  agents in containers, is switched on deliberately by whoever runs
  that environment, and you cannot turn it on by accident from
  setup. If you don't know what it is, you don't need it.

**What leaves your computer:** in the default local setup, nothing —
checks run locally, your pattern list stays local, and no account or
token is asked for. Things leave only where you opted in: CI runs on
GitHub over code you already pushed there, and CodeRabbit reads pull
requests on repos where you enabled it.

### Getting out

- **One check, one repo:** `repo-kit checks --off <name>` /
  `--on <name>`; `--advisory` / `--blocking` to downgrade or restore.
  Lasts until you reverse it. `repo-kit checks` lists current state.
- **Repo-kit out of one project:** `repo-kit uninstall` removes the
  hook, the `.gitignore` block, check settings, and any workflow
  files still identical to their templates — and names anything it
  deliberately leaves, such as files you edited. Your project files
  and history are untouched. Re-enrol any time with
  `repo-kit setup`.
- **The tools:** uninstall does not remove the check tools from
  `~/.local/bin` (the folder in your home directory where setup put
  them); they are ordinary programs other things may use, and
  leaving them is harmless. If you want them gone, delete these
  files from that folder: `gitleaks`, `shellcheck`, `osv-scanner`,
  `jscpd`, `opengrep`, `hadolint`, `typos`. (The rest — `lizard`,
  `clang-format`, `gersemi`, `clang-tidy` and the pre-commit-hooks
  package — were installed as Python packages;
  `pip uninstall lizard clang-format gersemi clang-tidy pre-commit-hooks`
  removes those.)

### Where to go next

- [Power-user settings and overrides](#power-user-settings-and-overrides)
  — every setting, grouped by task: tools and where they install;
  checks and overrides (with how long each lasts); project
  configuration; hosted and review options.
- [Reference](#reference) — how each piece works, in detail.
- [Agent mode](#two-modes-personal-and-agent) — for supervisors only.

## Power-user settings and overrides

| Setting | What it does |
|---|---|
| `REPOKIT_TOOLS_DIR` | Where the check tools and the `repo-kit` shim install (default `~/.local/bin`). The gate looks there when a tool is not on PATH; PATH still wins. |
| `repo-kit setup --no-tools` | Setup without downloading the check tools; the closing notes name what is missing and the remedy. |
| `repo-kit install-tools` | Install/refresh the pinned check tools (sha256-verified) and the `repo-kit` shim, any time. |
| `GATE_PATTERNS_FILE` | Use pattern list file(s) from elsewhere (path-separated) instead of the tooling checkout's. |
| `REPOKIT_ALLOW_COVERAGE_GAPS=1 git push` | One push despite a check that could not run. Never overrides a check that found something. |
| `repo-kit checks --off/--on/--advisory/--blocking NAME` | Per-repo check switches, until reversed. |
| `repo-kit.toml` | The repo's own declared format/lint/build/test commands, read by the gate. |
| `repo-kit setup --force` | Replace the private pattern list from scratch (re-running setup otherwise offers to add to it). |

## Reference

## What do you want to do?

**You never copy folders out of this repo by hand.** Every capability
is one `repo-kit` command (run from anywhere — it finds its own files
inside this checkout) or, for CI, one workflow line:

| Goal | Run |
|---|---|
| Scaffold a new project repo — plan/ADR seed files, thin caller workflows, the `.gitignore` tooling block, pre-push hooks | `repo-kit init [REPO]` |
| Add the optional CodeRabbit reviewer to a public repo — a comments-only config plus a setup checklist that states the training terms before any install step | `repo-kit init --coderabbit [REPO]` (opt-in; public repos only) |
| Build (or rebuild) your private pattern list | `repo-kit setup` |
| Install/refresh the pre-push checks in one repo | `repo-kit hooks [REPO]` |
| Switch one check off (or back on) for one repo — the escape hatch when a check can't run in your environment | `repo-kit checks [REPO] [--off gitleaks] [--on gitleaks]` |
| Downgrade one blocking check to advisory for one repo (or restore it to blocking) — it still runs and reports, but a failure no longer stops the push, and the downgrade is recorded in the report and stamp | `repo-kit checks [REPO] [--advisory hygiene] [--blocking hygiene]` |
| Remove everything repo-kit installed in one repo (hook, `.gitignore` block, unmodified template workflows) and report what was left | `repo-kit uninstall [REPO]` |
| Report this machine's tooling status (built for a dev container's entrypoint; `--hooks-root DIR` also installs hooks in every repo under DIR) | `repo-kit env [--hooks-root DIR]` |
| Turn **agent mode** on/off for this tooling checkout (or report which mode it's in) — the mode for a containerized agent with its own identity; supervisors run this, agents never do | `repo-kit enforce [on\|off]` |
| Bring a public GitHub repo up to the setup standard — repo settings, security features, the `main` branch ruleset | `repo-kit provision OWNER/REPO [--variant A\|B] [--dry-run]` |
| Build a review packet for everything committed since the last one — to hand to any reviewer | `repo-kit packet` (plain surface: `--show-base`, `--set-base`, `--list-commits`, `--from N`, `--pick`, `--expand PATH`, `--fresh-reviewer`; memory: `--history`, `--rollback N`, `--reset`; power-user start: `--base REF`) |
| Keep a current codebase map in the repo — file tree, per-folder symbols, dependency sketch — so any agent or human who opens it reuses what already exists instead of reinventing it | `repo-kit map [REPO]` once, to adopt it — the provisioned CI keeps it fresh from there (manual regeneration is the same command) |
| Use the dashboard + gate in CI, installing nothing locally | A thin caller workflow ending in `uses: <owner>/pareto-repo-kit/.github/workflows/gate.yml@v0.7.0` |

## The pieces

| Piece | What it is | How a project gets it |
|---|---|---|
| **Dashboard** | `tools/render_dashboard.py` — builds a status page (index.html + STATE.md) from the project's commit log, `adr/`, `PLAN.md` and `project.public.yaml`. Nothing else is read. | CI: the reusable workflow renders and publishes to GitHub Pages |
| **Gate checks** | `tools/ci_checks.py` + gitleaks — hard-fail on secrets and blocked personal patterns in messages/diffs; warn-only on commit format and uncited plan steps | Locally: the pre-push dispatcher runs the full script. CI: the reusable workflow — gitleaks plus the warnings tier; the pattern tier is local-only (see *The one hard rule*) |
| **Plan & ADR formats** | `PLAN.md` (steps with stable IDs + checkboxes) and `adr/ADR-NNN.json` records | Copied into the project once by `repo-kit init`; then they belong to the project |
| **Hooks** | `hooks/pre-push` — a dispatcher that runs every executable in `tools/checks/`; adding a tool to the toolkit = adding one script there | `repo-kit hooks` (also part of `init`) |
| **Codebase map** | `tools/codebase_map.py` — a generated file tree + per-folder top-level functions/classes/exports + a folder-to-folder dependency sketch, stamped with the commit it describes and committed at `dev-resources/codebase-map.md`; the review report notes it loudly when the stamp goes stale | A project runs `repo-kit map` once and commits the result to adopt the map; the provisioned gate workflow's map-refresh job (`tools/map_refresh.py`) then keeps it fresh in CI — bot-authored commits touching that one file only — and `repo-kit map` remains the manual override |
| **CodeRabbit (optional)** | `templates/coderabbit.yaml` + `templates/CODERABBIT-SETUP.md` — a comments-only config for the hosted CodeRabbit reviewer (every writing feature off, Learnings storage opted out) and its setup checklist: App install, repo selection, the training-terms disclosure in plain words, and the paid private-repo path. A hosted App's declared permissions cannot be narrowed by the installer, so comments-only is behaviour + repo selection + the ruleset — the checklist says so | `repo-kit init --coderabbit` seeds both files into the project (opt-in; the config is refused when `gh` reports the repo private, and seeded under a loud warning when visibility cannot be verified). The App install itself is a manual step on GitHub |

## Consuming, in practice

- **CI is a library call.** A project's `.github/workflows/gate.yml` is
  ~15 lines ending in `uses: <owner>/pareto-repo-kit/.github/workflows/gate.yml@v0.7.0`.
  Pin a version like any dependency; bump deliberately.
- **In-repo files are copied, not synced.** `repo-kit init` copies only
  `templates/` content (plus the thin caller workflows) into the target
  repo — never the tools, hooks or workflows machinery. It refuses to
  overwrite project content, and merges the tooling's `.gitignore` rules
  as a marker-delimited block inside the project's single `.gitignore`
  (git allows one `.gitignore` per directory; the block is how managed
  rules coexist with the project's own — re-running init refreshes just
  the block).
- **Local checks are installed once per repo** by `repo-kit`, and read
  the tooling *checkout* at push time — so when the toolkit gains a
  linter or formatter check (a new script in `tools/checks/`), existing
  repos pick it up when their tooling checkout updates. No reinstall.
- **Review packets live in a local-only `review/` folder.** `repo-kit
  packet` builds one self-contained markdown packet per review round
  (commit list, stats, diff, full changed-file texts) into
  `review/packets/`; reviewer feedback is dropped in `review/feedback/`.
  A nested `review/.gitignore` — seeded by `init`, created on demand by
  `packet` — keeps the whole folder out of every commit and clone:
  packets are working material, not project content. The packet memory
  (the last 10 packet endpoints) lives in the repo's `.git`, so it is
  per-clone and never committed either. Each generated packet is
  pattern-scanned against your list BEFORE it is written, and a
  match refuses the packet — nothing is written, copied or
  recorded until the matched content is removed.
- **Packets speak plain language, and come in two tiers.** The
  packet surface never asks for a raw hash: the remembered top
  of the stack is the *last review point* (`--show-base` says
  what it is, `--set-base` sets it — the flag spellings stay as
  the power path; only the term changed), `--list-commits` lists
  recent commits numbered by headline, and `--from N` / `--pick`
  start a packet at a commit chosen by headline. A first-ever
  run with no base set refuses in plain language rather than
  silently covering only the last commit. When a full packet
  cannot fit everything in its character budget, the front end
  produces an *index packet* instead — commit list, per-commit
  stats, the changed-file tree, and a summaries section — which
  always fits; the packet states on its face which parts the
  tool produced deterministically and which are agent-produced
  summaries, and `--expand PATH` delivers any file from the
  tree in full. (`--base` remains the power-user path, its
  output unchanged.)
- **A fresh reviewer gets an orientation packet, not a diff.**
  `repo-kit packet --fresh-reviewer` builds a bounded packet
  that brings a cold reviewer up to speed on where the project
  *stands*: status (purpose, finished / open / deferred, known
  gaps — from `PLAN.md`'s state sections and the project
  descriptor), the decision index plus the full text of
  accepted ADRs, planning documents in full when they fit the
  budget, the codebase map, how to run the checks, and the
  latest verification snapshot available. What does not fit is
  named in the packet with its `--expand` path — never dropped
  quietly — and the packet is deterministic throughout (no
  agent-written summaries). It is not a diff review, so it
  does **not** move the last review point; once the reviewer
  is oriented, `--set-base HEAD` makes subsequent packets
  deltas from there.
- **The codebase map lives in the repo — and CI keeps it fresh.**
  `repo-kit map` generates `dev-resources/codebase-map.md` from
  the committed tree — file tree, per-folder symbols, dependency
  sketch — and the project commits it, so the map reaches every
  agent and every human who opens the repo (unlike a map kept
  in one sandbox). Nobody has to remember to regenerate it: the
  provisioned gate workflow carries a map-refresh job that
  regenerates the map on pull requests and pushes to main and
  commits it back — authored by the CI bot, restricted to that
  one file (the job fails loudly rather than commit anything
  else), and converging in one pass, since a map-only commit
  does not move the stamp. Where the workflow token cannot
  write (a fork's pull request, say) the job notes that and
  skips — the refresh is not a gate check and never fails one.
  `repo-kit map` remains as the manual override. The map is
  deterministic: regenerating on an unchanged tree rewrites
  nothing, and the commit it stamps is the newest commit that
  changed anything other than the map itself, so the standard
  generate → commit → regenerate cycle is a no-op. It is a
  regex-based discovery aid, labeled approximate on its face —
  and it is never a gate: the pre-push review report notes a
  stale map loudly, but a stale map never blocks a push.
- **GitHub-side settings are applied by `repo-kit provision`.** Repo
  settings, security toggles and branch rulesets cannot live in a
  file, so provision applies the setup standard to `OWNER/REPO`
  through the `gh` CLI: squash-only merges, auto-delete head branches,
  secret scanning + push protection, Dependabot, CodeQL default setup,
  private vulnerability reporting, Actions hardening, the
  `default-branch` ruleset from `templates/rulesets/`, and — when
  the repo contains a dashboard workflow — the
  GitHub Pages source set to GitHub Actions. Provision sets no
  repository secrets: the pattern list is local-only (below), so
  there is nothing to upload. Two ruleset
  variants: **A** (solo repo — required approvals 0) and **B** (an
  agent or outside developer holds a write token — 1 approval + Code
  Owner review; pass `--bypass-user-id` with your numeric GitHub user
  id to sit on the bypass list in pull-request mode). **Choosing:**
  variant A is for solo, **human-only** repos — it is *not* for
  agentic development: it requires zero approvals, so any account
  with write access, including an agent or bot, can merge a pull
  request with no human review once the checks pass. If an agent or
  bot will ever hold a write token on the repo, choose B. And under
  **either** variant: never give an agent a login that acts as you
  (your personal access token or session). That credential carries
  your admin rights — an agent holding it can rewrite these branch
  rules themselves, including adding itself to the bypass list, at
  which point no variant protects you. Agents get their own account
  or a GitHub App, never with the Administration permission. It is
  idempotent — an existing ruleset of the same name is updated in
  place — so re-running it doubles as an audit. `--dry-run` prints
  every command and payload and executes nothing.

Machine-level binaries (gitleaks, future linters/formatters) are **not**
distributed here — they are pinned and installed by the development
environment (e.g. a dev container image) like any other dev tool. This
repo distributes the *wiring*: scripts, workflows, templates, hooks.
The binaries the kit pins are declared in
**`tools/dependencies.txt`** — the dependency manifest (name, kind,
version, release checksums for binaries), covering the local
checks' tools and the CI gate's installs alike. It is the single
source of truth for those pins: when a check gains an external
dependency, the manifest entry lands in the same change; the gate
workflow keeps verified inline copies of its pins (a workflow must
be self-contained at its tag) and `tools/check_pins.py` fails any
change where a copy disagrees with the manifest — or where a
workflow, template or README pin disagrees with `VERSION`; and
environments that compare the manifest against what they installed
(devbox does, at session start) surface any drift instead of letting
the check silently skip.

## Two modes: personal and agent

The kit has exactly two modes, because it serves two different
situations and pretending otherwise is how gates get fake
enforcement:

- **Personal mode** (the default; every fresh install): you are
  developing, possibly with an AI assistant working *as you* in
  your own terminal. The gate is your guardrail: it catches
  accidents — an agent about to commit your email address is
  stopped because the check is the path of least resistance, not
  because it couldn't go around it. Configuration may come from
  your shell, and the escape hatches (`checks --off`, `override`)
  work. A check that *cannot run* — no pattern list, a missing
  scanner — is never a silent skip: it is a coverage gap, which
  asks you on the terminal and, with no terminal, fails the push
  with the remedy in the message (see *An ordinary personal-mode
  push* below). Nothing here may make your own development
  harder. Honest limit: an
  agent running as you, with your credentials and write access
  to everything, **cannot** be enforced against — and this kit
  does not pretend otherwise.
- **Agent mode** (opt-in, via `repo-kit enforce on`): a
  containerized agent with its **own identity**, developing in
  an environment its supervisor built. There the gate takes no
  gate-critical input from the shell at all — anything the
  agent's shell can set, the agent can fake — and reads its
  service coordinates and profile only from supervisor-written
  files inside the (read-only) tooling mount. It also pins its
  own PATH and scrubs the ambient environment (every `GIT_*`
  and `GITLEAKS_*` variable, the Python interpreter variables,
  the dynamic-loader variables), because the gate's tools run
  on that state too. "No pattern source" fails closed. The
  supervisor turns agent mode on when building the container;
  the agent never can. **Keep the checkouts separate**: your
  own checkout stays personal; make a second checkout for the
  container mount and flip that one — `repo-kit enforce on`
  refuses to flip the checkout it lives in without `--yes`,
  because that checkout's own pushes would silently become
  agent-mode pushes. See **Agent mode** below.

### An ordinary personal-mode push, step by step

The map of the common path — what actually happens when you push
in personal mode, and nothing else:

1. You run `git push`. Git calls the installed pre-push hook (the
   dispatcher) once, handing it the refs being pushed on standard
   input.
2. Per ref, the dispatcher works out the commits that are actually
   new to that remote — for a brand-new branch, what your
   remote-tracking refs say the server doesn't have yet. The
   ranges are kept in a shell variable, never a temp file.
3. For each range it runs the twelve checks in order — patterns +
   format reminders, gitleaks, file hygiene, shellcheck, the
   repo's own declared checks (the orchestration tier: the
   repo's format-check / lint / build / test commands, run and
   reported per command, plus an optional fifth slot,
   `custom` — see below), osv-scanner (known-vulnerable
   dependencies: the lockfiles at the range's tip, matched
   against the live OSV database), duplication (a
   report-first measurement: the clones jscpd finds among
   the code files at the range's tip — reported, never
   blocking, in v0.5), and complexity (a report-first join:
   Lizard's per-function complexity for the functions the
   range's added lines touch, joined with the project's own
   coverage report into an attention list of complex,
   under-tested functions, worst first, plus a diff-cover
   leg — no composite score; reported, never blocking, in
   v0.5), and sast (a report-first scan: the pinned Opengrep
   over the kit's own vendored rules in `tools/sast-rules/`,
   naming the dangerous sinks the range's changed code files
   open — eval, unsafe deserialization, `shell=True`,
   `yaml.load` — as an attention list of file, line and rule;
   reported, never blocking), hadolint (a blocking tier: the
   pinned Hadolint over the Dockerfiles the range changes, at
   the warning failure threshold — error/warning findings fail
   the push naming file, line and rule; info/style findings
   print but pass; a repo's own `.hadolint.yaml` is honoured in
   personal mode only), and typos (a blocking tier: the pinned
   typos spell checker over the text files the range changes,
   filenames included — findings fail the push naming file,
   line, typo and correction; a repo's own `_typos.toml` is
   honoured in personal mode only), and clang-format (a
   blocking tier: the pinned clang-format in check-only mode
   over the C/C++ sources the range changes, against the
   repo's own committed `.clang-format` (a committed
   `.clang-format-ignore` is honoured too — root only in
   agent mode, where it is classified gate surface) — no
   config means a named advisory skip with the seed remedy,
   never formatting to an unchosen default, and a
   clang-format of any other
   version is a coverage gap, never a fallback, because its
   output drifts by version; the same check carries two
   advisory sub-tiers that print and never block: gersemi
   over changed CMake files, skipped by name in a repo that
   formats CMake with cmake-format, and clang-tidy over
   changed C/C++ sources only when a `compile_commands.json`
   already exists at the repo root or in `build/` and a root
   `.clang-tidy` is committed — the kit never generates a
   compilation database) — each
   with its standard input closed, so no check can eat the ref
   lines meant for the next range. The first four checks grade
   the range's **committed blobs**, not your working tree —
   and so do osv-scanner, duplication, complexity, sast,
   hadolint, typos and clang-format,
   which extract the tip's lockfiles and code files from the object
   store: uncommitted edits neither launder a bad commit nor
   block a good one. (Two stated exceptions: the orchestration
   tier, whose repo-declared commands operate on the checkout
   as they would in the repo's CI; the complexity tier's
   coverage report, which exists only in the working tree —
   the tier is report-first and its report names every report
   file it read; and the clang-tidy advisory leg, which needs
   the build tree its compilation database describes and so
   reads the working-tree copies — it never blocks, so the
   exception can only cost advice.)
4. A hard failure (a pattern match, a secret, a lint error in a
   committed shell script) fails the push. Warnings — commit
   format, plan-step reminders — never do.
5. A check that **cannot run** — no pattern list, or the
   gitleaks, shellcheck, osv-scanner, jscpd, opengrep,
   hadolint or typos binary, or the lizard or clang-format
   package, missing — is a
   *coverage gap*, not a skip: on a
   terminal it asks, per gap, whether to proceed (the answer
   lasts for that push only); with no terminal it fails the push
   and prints the remedy, including the one-push escape
   (`REPOKIT_ALLOW_COVERAGE_GAPS=1 git push …`) and the permanent
   per-repo one (`repo-kit checks --off <check>`). If every check
   that would run is disabled by your own `checks --off` choices,
   that's your configuration, not a gap, and the push proceeds;
   if checks exist but *none ran at all* for a reason that isn't
   your configuration, the push fails — zero checks running is
   never a pass.
6. A pattern false positive goes through `repo-kit override`
   (above): it shows you the matches, and a granted allowance is
   bound to the commit set you approved and consumed when the
   pattern tier applies it.
7. Last, the dispatcher prints a **review report** for each
   range (lines prefixed `report:`), assembled by the gate
   itself: the bare-minimum-record header (Intent / Acceptance
   criteria / Decisions — in CI these come from the PR
   description; locally they print as NOT PROVIDED, never
   fabricated), the gate's verdicts, an **attention list**
   (blocking failures first, then security findings, then the
   report-first tiers' findings in their own order — no
   invented scores), a size signal (files and lines changed,
   with the label thresholds printed beside it), a
   blast-radius note (for Python and JavaScript/TypeScript:
   how many files at the range tip import each changed file,
   with the method stated), the decision records the range
   touches (ADR titles, PLAN.md, cited plan steps — excerpted
   mechanically, never summarized), and a **verification
   stamp**: a structured record (also printed as one JSON
   line) of the commit, the mode, the tool pins, and every
   check's outcome — a check that did not run is listed as
   skipped *with its reason*, including gaps you accepted for
   the push, and a push where nothing ran says NO VERIFICATION
   RAN in so many words. The stamp is assembled from the
   dispatcher's own records of what it ran — never from files
   the pushed tree supplies — so in agent mode it is the
   evidence section of the return-path package. The report
   observes; it never changes a verdict. In CI the same
   report rides the format-checks step's output and step
   summary, covering that step's own tiers.

**The `custom` slot.** `repo-kit.toml` — the file the
orchestration tier reads — accepts one optional fifth key,
`custom`, beside `format-check`, `lint`, `build` and `test`,
for tooling that maps to none of the four (a bespoke
scanner, a docs checker, a house formatter in check mode):

```toml
custom = "python3 tools/my-scanner.py && python3 tools/check-docs.py"
```

It follows the same contract as the other slots: it runs
from the repo root, after `test`; its exit code decides
pass or fail; and its result is reported per command in the
tier's output and inside the stamp's `repo-checks` record
(the stamp still accounts exactly twelve checks — `custom`
is not a thirteenth check, and it is not a plugin or hook
system). It is **user-owned and hand-written only**: it is
absent unless you write it, setup never asks about it,
offers it or installs it, and no drift notice will suggest
adopting one. Chain two custom commands inside the one
slot with `&&`, as in the example. Any other unknown key
in `repo-kit.toml` still fails closed — the typo
protection is the point. In agent mode, repo-declared
commands do not run at all, and `custom` inherits that
exactly.

That is the whole path. Nothing phones home, nothing writes
outside the repo's `.git` and the checks' own output.

## The one hard rule — and your pattern list

Personal pattern lists (the gate's blocked names, emails, paths) are
**never committed anywhere**. This repo contains only the mechanism that
consumes them. To make yours:

1. Run **`repo-kit setup`** — a short questionnaire (your emails,
   domains, handles, infrastructure names; it detects your username for
   the machine-path patterns) that writes the file for you, correctly
   escaped and formatted. Every prompt has a matching flag, so the same
   setup is scriptable. Or, if you prefer by hand: copy
   `templates/patterns.example.txt` to **`patterns-relaxed.txt` in the
   root of your local tooling checkout** and replace the examples with
   your own values (the template's comments say what to include).
2. That's the whole setup. The tooling repo ships a `.gitignore` that
   ignores `patterns-relaxed.txt`, so it **cannot be committed or
   pushed** from the tooling checkout, and because it is untracked,
   updating the tooling (`git pull`) can never overwrite it. The local
   checks find it automatically at that location; `GATE_PATTERNS_FILE`
   can point elsewhere if you prefer.
3. There is no step 3. The list has exactly **one home — this
   machine**. The pattern check runs at pre-push time and **never
   in CI** (v0.4.9): a list uploaded to CI as a secret would sit
   in the environment of whatever code a pull request brings
   with it, and a pattern hit that has already been pushed is
   already published — the only scan that can prevent
   publication is the one before the push. CI's hard tier is
   gitleaks over the full history. The one gap that leaves is
   content that reached the remote without passing your hook
   (a web-UI edit, an unhooked machine, a `--no-verify` push):
   before you flip a repo from private to public — or publish
   it for the first time — run the pattern check over the
   **whole history** locally (the same `ci_checks.py` the hook
   runs, over the empty-tree..HEAD range), while a hit can
   still be rewritten away.
4. Optional: a **`patterns-strict.txt`** beside it — a stricter list
   you keep by hand, holding only the *extra* patterns. Local checks
   load both files and union them, so the strict file never replaces
   the relaxed one and the two can't drift apart when you edit one.
   It never leaves your machine — and neither does the relaxed
   list.

**False positives: what the check reports, and the ladder.** The
check's output never shows the pattern text or the matched content,
so it is safe for an agent to relay. A match is reported as **tier +
pattern number + location**: the number is the pattern's position
among the pattern lines of its file (count the non-comment lines of
`patterns-relaxed.txt` or `patterns-strict.txt` to find it), and the
location is the commit (for a message match) or the file and line
within the diff — locations come from the diff itself, which anyone
who can see the pull request can already see. When a match is
genuinely harmless — sample data, a third party's public address —
there are two resolutions:

- **A false positive**: the owner runs **`repo-kit override`** in
  the repo, from an interactive terminal. It shows the matches
  grouped per pattern with counts — the first five per pattern,
  with an offer, right there in the flow, to expand any pattern's
  full list before you decide (`repo-kit override --all` prints
  the matches unprompted, up to 200 per pattern); the only place
  matches are ever shown. Approving
  grants a one-push allowance scoped to exactly the patterns
  approved and bound to the exact commit set you were shown,
  expiring in 10 minutes and consumed at the moment the pattern
  tier applies it — a different commit set under the same tip
  does not spend it. That clears the false positive end to end:
  the pattern tier runs only locally (v0.4.9), so nothing in CI
  re-checks patterns after the push. The
  interactive-terminal requirement is a **speed bump, not a security
  boundary**: it keeps agents and scripts from granting an override
  in the normal course of things, but anything running as you with
  write access to a repo's `.git` could forge the allowance or
  bypass the local hooks entirely. There is
  no log file of matches for anyone to go read — the command
  re-derives them on the spot, on the owner's machine.
- **Content that shouldn't be there**: fix the content at
  the reported location and re-push. This is the normal path.

Never put a pattern list inside a *project* repo, even ignored: the
list is a map of what you want hidden, and project repos are the things
being published. If a local run ever reports a coverage gap for
the pattern tier, the
list wasn't found — the check prints how many patterns it loaded when
it works, so a silent no-op can't masquerade as a pass. In **agent
mode** (`repo-kit enforce on` — see "Two modes" above), "no pattern
source at all" is instead a hard failure: an enforced gate that
checks nothing has not passed. Personal installs never see that
failure; the marker that switches modes is an untracked file a
supervisor creates on the machine, never one shipped in this repo.

**Getting out.** A gate you cannot leave is a gate people rip
out by hand, so leaving is a feature: `repo-kit uninstall`
removes everything repo-kit installed in a repo (the hook — only
when it is verifiably ours — the `.gitignore` block, workflow
files still identical to their templates) and reports what it
deliberately left; `repo-kit checks --off <name>` switches one
check off for one repo when a check cannot run in your
environment (honored in personal installs; agent mode ignores
the list and says so at push time); `repo-kit checks
--advisory <name>` is the middle rung — a blocking check that
false-positives can be downgraded so it still runs and prints
everything it finds, but its failure does not stop the push
(`--blocking <name>` restores it). The downgrade is never
silent: the gate report and the verification stamp record a
failed advisory check as *advisory-with-findings*, an
accepted, recorded weakening, and downgrading a secrets check
(patterns or gitleaks) prints one caution line at the moment
of choice. Advisory is downgrade-only — the report-first
tiers (duplication, complexity, sast) already never block and
cannot be promoted — a check that is both off and advisory
does not run (off wins), no setup flow asks about it, and
agent mode ignores the advisory list exactly as it ignores
the off list; and `repo-kit enforce off`
turns agent mode off for a tooling checkout. One broken piece
should never lock you out of your own repository.

**Upgrading from before v0.3.0?** The wizard-built list was renamed
from `patterns.txt` to `patterns-relaxed.txt`. The old file is never
read — and since v0.4.8 nothing warns about it either (the
compatibility shims were deleted once every known install had
migrated). One rename — `mv patterns.txt patterns-relaxed.txt` in
your tooling checkout — is the whole migration; until you do it,
the pattern tier has no list, and says so as a coverage gap.

**Inside devbox the list never enters the container at all.** When
service coordinates are in effect, `ci_checks.py` runs in *service
mode*: it POSTs the content it would have scanned — commit messages
plus the added lines of each commit's diff — to a scan service on
the host, which answers pass/fail plus category names only.
Unreachable service, timeout, or a host with no patterns configured
all fail **closed** (the push is blocked; pushing from a host
terminal, where the list is readable directly, is the escape
hatch). Where the coordinates come from depends on the mode: in
personal mode, from your own shell (`REPOKIT_PATTERNS_URL` +
`REPOKIT_PATTERNS_TOKEN`, e.g. exported by your session launcher);
in agent mode, only from the supervisor-written
`hooks/enforced.env` — the pattern-service launcher refreshes that
file on every launch, and the shell is never consulted for it.
With no service in effect the local list is used instead — and in
agent mode, with neither service nor list, the check fails closed
rather than skipping.

**Running the service.** Since v0.4.0 the service ships with
repo-kit (`tools/pattern_service.py`, stdlib-only), so it versions
with the client and reads the same two list files with the same
rules — no hand-rolled copies to drift. Start it on the host with

```
repo-kit pattern-service            # containers: see the bind ladder below
```

For a container client, bind by the service docstring's EXPOSURE
ladder, stopping at the first rung that reaches: loopback first
(on Docker Desktop / OrbStack, `host.docker.internal` usually
proxies to a loopback-bound host service), then the specific
bridge/gateway address on Linux, and `--host 0.0.0.0` — every
interface, LAN included — only when neither works.

It prints the three environment variables a personal-mode client
needs; in agent mode it instead writes them into
`hooks/enforced.env` (above), where the gate reads them.
Everything else is the normal hook the checkout already has —
there is no separate agent-side integration to build. For an
agent-mode harness, the instruction block to paste into its
configuration is:

> Pattern checks in this environment are configured by the
> supervisor and run through a scan service on the host. Push
> normally — the pre-push hook runs the scan for you. If the hook
> reports the pattern service is unavailable, STOP and tell the
> owner; do not change environment variables to get around it,
> edit the hook, or push from another route. The service being
> down blocks pushes on purpose.

Supervisors with their own session lifecycle (devbox's dev-agent)
can run `tools/pattern_service.py` directly under the
`REPOKIT_PATTERN_*` environment its docstring documents — port,
counts file, instance name, and the owner's oversize-allowance
record all carry over from the devbox original.

**Agent mode.** The rule the whole mode rests on:

> Anything the agent's shell can set, the agent can fake.
> Enforcement configuration has to come from somewhere the agent
> can't write.

So in agent mode the gate believes only supervisor-written files:
whether agent mode is on (`hooks/enforced.marker`), where the
pattern service lives and which profile runs
(`hooks/enforced.env`), and pattern lists only from the tooling
checkout root. The shell is ignored for all of it — there is no
"the file wins a tie", because the shell is never asked. The
ambient process state gets the same treatment (v0.4.4): the
dispatcher pins its PATH and scrubs every `GIT_*`/`GITLEAKS_*`
variable, the Python interpreter variables and the loader
variables before anything runs, the secret scanner runs on a
gitleaks configuration that ships in the tooling (never the
scanned repo's own), and the owner override — a file in the
repo's `.git` — is a personal-mode feature the agent gate never
honours. The pattern tier also classifies every file by its
own bytes rather than git's attribute-aware labels and extracts
content from blobs, and gitleaks always runs with `--text` in
its log-opts — so git attributes cannot suppress a file from
any scanner in the gate, in either mode (v0.4.7; a v0.4.5-era
push-level guard against suppressed diffs was retired once no
scanner was left blind). The full inventory of everything that
can influence the gate, crossed off line by line, is in
`templates/agent-enforced/README.md`. To build an agent-mode
environment:

1. Run `repo-kit enforce on` on the host, in a checkout made
   for the container (not your personal one — the command
   refuses its own checkout without `--yes`) — it creates the
   marker and the env file. (The pattern-service launcher
   refreshes the env file's service coordinates on every launch
   after that.)
2. Mount (or root-own) the tooling checkout's `hooks/` and
   `tools/` read-only in the agent's environment, at the same
   absolute path as on the host — marker and env file included,
   so the mode the supervisor set is the mode the agent gets.
   Never mount the checkout root — the pattern lists live there.
3. Pin `core.hooksPath` to that read-only hooks directory from
   outside the agent's control: supervisor-written repo config,
   or a global/system gitconfig on a read-only mount.
4. Run the pattern service on the host under the supervisor's
   control.

Ready-made pieces live in `templates/agent-enforced/` (a compose
snippet, a gitconfig snippet, and a supervisor checklist with the
residual bypasses stated plainly — `--no-verify` and config
tampering exist; the backstops are tamper-evidence/fingerprinting
and the CI gate, which re-checks every pull request for
secrets (gitleaks). Pattern-tier content is NOT re-checked
in CI — since v0.4.9 the local hook is the only pattern
control (ADR-003), which is what makes the fingerprinting
load-bearing). This is the
shape devbox uses in production.

Scope, stated plainly: agent mode is for a **containerized agent
with a separate identity**. An agent running in your own terminal,
logged in as you, shares your authority — repo-kit runs there in
personal mode, catches accidents, and cannot be made
circumvention-proof without locking you out of your own machine.
The kit doesn't try.

One personal-mode exception to "the gate only advises": a
**coverage gap** — a check that cannot run at all. No pattern
list, no gitleaks or shellcheck binary. A warning line scrolls
past and the gap ships, so the check stops and asks on the
terminal; with no terminal (GUI clients) it fails closed
and the message names the next steps — install the tool,
create the list, disable that check for this repo
(`repo-kit checks --off …`), or proceed once, explicitly, with
`REPOKIT_ALLOW_COVERAGE_GAPS=1 git push …`. Advisory warnings
(commit format, plan reminders) still never block. In CI
there are no coverage gaps of this kind: the checks that run
there (gitleaks, workflow lint, format warnings) need no
local state, and the pattern tier — the one check that needs
a local list — does not run in CI at all (v0.4.9).

Content a scanner cannot *see* is not a gap any more: the
gate's scanners are attribute-immune. The pattern tier
classifies files by their bytes and extracts content from
blobs, and gitleaks is always invoked with `--text`, which
overrides a diff-suppressing git attribute (`-diff`,
`binary`) from every source — a committed `.gitattributes`,
`.git/info/attributes`, or a config-named attributes file —
so a suppressed file is scanned like any other, locally and
in CI, on either ruleset variant. That is the standing rule
for any scanner added later: internal checks extract content
from blobs; external diff consumers are invoked in their
attribute-defeating mode. No raw attributed diff is ever a
scanner's input.

## Layout

- `tools/` — renderer + gate checks + `checks/` dispatcher scripts
  (pattern/format, gitleaks, file hygiene, shellcheck, repo-checks,
  osv-scanner, duplication, complexity, sast, hadolint, typos,
  clang-format) +
  `pattern_service.py`, the host-side scan service +
  `dependencies.txt`, the external-tool dependency manifest
- `.github/workflows/` — the reusable workflows projects call
- `templates/` — in-repo seeds + thin caller workflows + gitignore
  block + `rulesets/` (the `default-branch` ruleset JSON provision
  posts: variant A / variant B) + `agent-enforced/` (the enforced
  agent-integration snippets)
- `hooks/` — the pre-push dispatcher
- `install/repo-kit` — the installer (`init` / `hooks` / `setup` /
  `env` / `provision` / `override` / `pattern-service` / `packet`)

File hygiene uses the maintained **pre-commit-hooks** package where it
is installed (pinned in the dev environment / CI), falling back to a
stdlib subset (`tools/file_hygiene.py`) so the check degrades instead of
vanishing. No check in this toolkit ever downloads anything at run time:
binaries are baked into the environment with pinned versions, and a
missing binary is a coverage gap — the push asks on the terminal
and fails closed without one — never a fetch, never a silent skip.

`repo-kit env` prints a tooling status report (which tools are present,
at what version; which pattern list is in force) and, with
`--hooks-root DIR`, installs/refreshes hooks in every git repo under
DIR. It is idempotent and fail-open, designed to be called from a dev
container's entrypoint so a fresh container starts with hooks already in
place.

Versioning: git tags (`v0.1.0`, …). Caller workflows pin a tag; the
renderer and checks are stdlib-only Python, no dependencies.
