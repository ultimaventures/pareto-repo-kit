#!/usr/bin/env python3
"""repo_checks.py -- the orchestration tier (ns-26(a)): run the
checks the REPO ITSELF declares, and report each one's result.

The kit's other tiers check ABOUT the code — patterns in it,
secrets in it, hygiene of its files, lint of its shell scripts.
This tier runs the repo's own format-check, lint, build, test
and custom commands: the project's own test suite is the highest-value
deterministic check a repo has, and before this tier it only ran
later, in CI, after the push this gate exists to precede. The
kit stays a dispatcher + report (ADR-002): it imposes no
formatter or linter of its own (a kit-chosen one would be
per-language, opinionated, and would violate the
swappable-components and personal-mode-never-harder rules),
runs the declared commands, and reports outcomes — pass, fail
(with the exit status and a bounded tail of the command's own
output), or NOT DECLARED. It does not interpret the output
beyond the exit status.

DECLARATIONS — WHERE THEY COME FROM (settled by the owner,
2026-12-07; PLAN ns-29): the gate reads exactly ONE source at
run time — repo-kit.toml at the repo root, a TOML file with
up to five string keys, the slot names:

    format-check = "..."
    lint = "..."
    build = "..."
    test = "..."
    custom = "..."

each value a command line. The fifth key, custom (ns-43),
is for tooling that maps to none of the four — a bespoke
scanner, a docs checker, a house formatter in check mode.
It is user-owned and hand-written only: setup and the
defaults offer never ask about it, never offer it and never
install it, and no drift notice is ever raised for it (the
ecosystem sources declare no custom slot, and setup will
not adopt or install one). Two custom commands chain
inside the one slot with &&, by ordinary shell semantics.
It is explicitly NOT a plugin or hook system: one extra
key in this existing tier, no new mechanism and no new
canonical check — the verification stamp still accounts
exactly eleven checks, and custom lives inside this tier's
repo-checks record like the other slots. The values are commonly POINTERS
into the ecosystem's own declarations (test = "npm test"):
repo-kit setup reads package.json scripts and Makefile
targets ONCE, at adoption time, and writes the pointers here,
so the ecosystem file stays the real definition and this
config is the single place the gate believes — what the gate
runs can only change when this one visible file changes. An
absent file declares nothing; a present but broken one fails
closed (see VERDICTS). discover_declarations() below is the
ONE place this source is read.

In AGENT mode (hooks/enforced.marker in the tooling
checkout) discovery does not read the file at all: repo
content is the gated process's work product, and a gate that
takes its commands from the gated has no commands worth
running — the tier reports the nothing-declared state there,
and the supervisor's pinned checks are the gate.

The --declarations seam remains for tests: a JSON object
mapping slot names to command lines, e.g.
    {"format-check": "make fmt-check", "test": "make test"}
mirroring ci_checks' --patterns (a caller-named file, not an
ambient input). In agent mode the flag is IGNORED, exactly
as ci_checks ignores --patterns there: anything the gated
process's shell can point the gate at, it can fake.

DRIFT NOTICE (owner, 2026-12-07): the hobbyist will not
remember to re-run setup when the ecosystem grows a command,
so in personal mode the report carries a detection pass:
package.json scripts and Makefile targets are compared
against the config (the slot names, plus the aliases
"format:check" and "fmt" for format-check and "tests" for
test), and for each slot the ecosystem declares but the
config does not, ONE notice line prints — naming the slot,
where it was found, and the remedy in plain words (run
repo-kit setup to adopt it). Detection only: the notice
never adopts, never blocks, and never affects the exit
code, and an unparseable ecosystem file is simply not a
source. When nothing is declared at all, the notices follow
the nothing-declared block, so the user learns the commands
exist and how to adopt them. The notice prints in the
config-driven flow only — not when the test seam supplied
the declarations.

AGENT-MODE DETECTION (owner amendment, 2026-12-07): in
agent mode the tier still never EXECUTES repo-declared
commands and never prompts or adopts — but drift DETECTION
runs there too, because the owner's real development
happens agentically and a personal-mode-only notice would
never reach him. Detection is read-only observation: it
parses repo files to compare them, and believes and
executes nothing the gated process wrote, so it does not
violate the agent-mode trust rule (ADR-001) — the config
is read for comparison only, never as commands to run.
The agent-mode notices are worded for the OWNER (the
remedy they name is the owner running setup, never
anything the agent should do) and carry the marker
"surface to user:" — the digest/ledger class: a line the
supervisor's reporting lifts out of the gate output for
the owner, distinct from the report the agent acts on.
(No earlier output convention existed for this class;
the marker is defined here: lines beginning
"repo-checks: surface to user:".) Detection covers both
drift kinds: ecosystem declarations the config lacks, and
languages the repo shows (marker files, *.html) whose
defaults set is not installed. Like the personal-mode
notice, agent-mode detection never throws, never blocks,
and never affects the exit code.

SLOTS, in the order they run: format-check, lint, build,
test, custom. Custom runs after test. In agent mode custom
inherits the other declared slots' treatment exactly
(ADR-001): it is never executed there, and a declared
custom is not drift — detection reads it for comparison
only, like the other declared slots, and invents no new
agent-mode behaviour for it.

VERDICTS: a declared command that exits 0 passes; a non-zero
exit (or a timeout) FAILS and fails the tier (exit 1) — the
hard-tier precedent of every other dispatcher check (the
warnings tier in ci_checks is the only non-blocking tier, and
it is advisory by design; a failing test suite is not advice).
A slot with no declaration is reported NOT DECLARED and never
counted as a pass. A repo declaring NOTHING gets the loud,
plain nothing-declared report and exit 0: it is not a coverage
gap (the coverage-gap class is for checks that CANNOT run —
a missing binary, a missing list; a repo with no checks of its
own has nothing TO run, and asking/failing on every push to
such a repo would make personal development harder for no
verification gained) — but it is never silent either, because
a skip is not a pass and the report must say what did not run.

A declarations source that is broken — repo-kit.toml that
does not parse, a seam file that cannot be read or is not a
JSON object, either one naming an unknown slot or mapping a
slot to an empty command — FAILS CLOSED (exit 1): a broken
declaration must never silently degrade into "nothing
declared" — the same rule the pattern tier applies to a
pattern list that does not compile.

EXECUTION: each command runs via the shell in the repo root,
against the WORKING TREE (the repo's own tools operate on the
checkout, as they would in the repo's CI; this tier therefore
does not grade blobs by range — --range is accepted for
interface uniformity with the other checks and does not scope
the commands). Output is captured, never streamed live, and
only a bounded tail is printed, on failure. The per-command
timeout is generous (a test suite is a CI-grade workload) but
finite: a wedged command fails the tier rather than hanging a
push forever — the gate_common rule for every external call.

Usage:
    repo_checks.py --repo . [--range A..B]
                   [--declarations FILE]
"""

import argparse
import json
import os
import re
import subprocess
import sys

try:
    import tomllib
except ImportError:  # Python < 3.11 has no stdlib TOML parser.
    tomllib = None

SLOTS = ("format-check", "lint", "build", "test")
# Every key repo-kit.toml may declare, in run order: the
# four ecosystem slots above plus the user-owned custom
# slot (ns-43), which runs after test. The ecosystem /
# adoption / drift machinery speaks only of SLOTS — custom
# has no ecosystem source and is never offered, adopted or
# drift-noticed; discovery, the --declarations seam and
# execution speak of DECLARED_SLOTS.
DECLARED_SLOTS = SLOTS + ("custom",)
CONFIG_NAME = "repo-kit.toml"
# The languages the defaults offer (tools/defaults_offer.py)
# knows, in offer order, and their display names. Detection
# of them lives here, with the tier's other detection,
# because it is read-only observation shared by the
# personal-mode prompt flow and the agent-mode notices;
# the offer itself (installing) lives in defaults_offer.
LANGUAGES = ("python", "javascript", "go", "rust", "html")
LANGUAGE_NAMES = {"python": "Python",
                  "javascript": "JavaScript/TypeScript",
                  "go": "Go", "rust": "Rust", "html": "HTML"}
# The line in repo-kit.toml recording which defaults sets
# setup installed: "# repo-kit-defaults: python javascript"
# — a TOML comment, so discovery (which parses values)
# never sees it; it is how setup and the drift detection
# know what the offer has already done in this repo.
DEFAULTS_MARKER = re.compile(r"^#\s*repo-kit-defaults:\s*(.*?)\s*$")
# The names a slot also goes by in the ecosystem sources, for
# the drift notice's detection pass (discovery itself reads
# only the canonical slot names, from repo-kit.toml).
ALIASES = {"format-check": ("format:check", "fmt"),
           "test": ("tests",)}
# A Makefile target line: a name at column 0, optional spaces,
# a colon (or double colon for double-colon rules) NOT
# followed by "=" — the lookahead keeps "VAR := value"
# assignments from counting as targets.
_MAKE_TARGET = re.compile(r"^([A-Za-z0-9_.-]+)\s*::?(?![=])")
TIMEOUT_S = 1800  # per declared command; see the docstring.
TAIL_LINES = 20
TAIL_CHARS = 4000


def _tooling_root():
    return os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def _agent_mode():
    """Agent mode is on when hooks/enforced.marker exists in
    the tooling checkout — the same test ci_checks makes, from
    the file, never from the shell's environment."""
    return os.path.exists(os.path.join(
        _tooling_root(), "hooks", "enforced.marker"))


def _slot_names(slot):
    """Every name a slot goes by in the ecosystem sources:
    its canonical name plus its settled aliases."""
    return (slot,) + ALIASES.get(slot, ())


def discover_declarations(repo):
    """Read the repo's declarations from repo-kit.toml at its
    root — the ONE source the gate believes at run time
    (settled by the owner, 2026-12-07; see the docstring).
    Returns (declarations, error): exactly one is non-None.
    An absent file is ({}, None) — nothing declared. A
    present but broken file is (None, the reason) — the
    caller fails closed. In agent mode the file is not read
    at all (repo content is the gated process's work
    product) and this returns ({}, None)."""
    if _agent_mode():
        return {}, None
    path = os.path.join(repo, CONFIG_NAME)
    if not os.path.exists(path):
        return {}, None
    if tomllib is None:
        return None, "cannot be parsed (this Python has no " \
                     "stdlib tomllib to read TOML with)"
    try:
        with open(path, "rb") as fh:
            data = tomllib.load(fh)
    except OSError as exc:
        return None, f"cannot be read ({exc.strerror or exc})"
    except tomllib.TOMLDecodeError as exc:
        return None, f"is not valid TOML ({exc})"
    decls = {}
    for key, command in data.items():
        if key not in DECLARED_SLOTS:
            return None, f"names unknown key {key!r} (the " \
                         f"keys are: {', '.join(DECLARED_SLOTS)})"
        if not isinstance(command, str) or not command.strip():
            return None, f"maps key {key!r} to no command — " \
                         "an empty declaration declares " \
                         "nothing and must not silently count " \
                         "as one"
        decls[key] = command
    return decls, None


def _ecosystem_declarations(repo):
    """What the ecosystem sources declare, as a dict of
    slot -> [(source, noun), ...]: package.json's "scripts"
    and the Makefile's targets, matched against the slot
    names and their aliases. Detection for the drift notice
    ONLY — the gate never runs these. This must never raise:
    an unreadable or unparseable source is simply not a
    source, because a notice mechanism that can break the
    gate is worse than no notice."""
    found = {}

    def note(slot, source, noun):
        found.setdefault(slot, []).append((source, noun))

    try:
        with open(os.path.join(repo, "package.json"),
                  encoding="utf-8") as fh:
            data = json.load(fh)
        scripts = data.get("scripts") if isinstance(
            data, dict) else None
        if isinstance(scripts, dict):
            for slot in SLOTS:
                if any(name in scripts
                       for name in _slot_names(slot)):
                    note(slot, "package.json", "script")
    except Exception:
        pass
    try:
        targets = set()
        with open(os.path.join(repo, "Makefile"),
                  encoding="utf-8", errors="replace") as fh:
            for line in fh:
                match = _MAKE_TARGET.match(line)
                if match:
                    targets.add(match.group(1))
        for slot in SLOTS:
            if any(name in targets
                   for name in _slot_names(slot)):
                note(slot, "the Makefile", "target")
    except Exception:
        pass
    return found


def print_drift_notices(repo, config_decls):
    """One notice line per slot the ecosystem declares but
    repo-kit.toml does not (owner, 2026-12-07): detection
    only — never adopts, never blocks, never touches the
    exit code. The notice names the slot, where the
    declaration was found, and the remedy in plain words."""
    found = _ecosystem_declarations(repo)
    for slot in SLOTS:
        if slot in config_decls or slot not in found:
            continue
        sources = found[slot]
        if len(sources) == 1:
            source, noun = sources[0]
            where = f"{source} declares a \"{slot}\" {noun}"
        else:
            where = "package.json and the Makefile declare " \
                    f"a \"{slot}\" command"
        print(f"repo-checks: note — {where} that is not in "
              "repo-kit.toml, so it did not run. Run "
              "repo-kit setup to adopt it.")


def detect_languages(repo):
    """Which of the offer's languages this repo shows, as
    lang -> the evidence for it (a marker file, or the
    *.html files). Read-only observation, shared by the
    drift flows; never raises (a directory that cannot be
    walked simply shows fewer languages)."""
    found = {}

    def marker(*names):
        for name in names:
            if os.path.exists(os.path.join(repo, name)):
                return name
        return None

    hit = marker("pyproject.toml", "setup.py", "setup.cfg",
                 "requirements.txt")
    if hit:
        found["python"] = hit
    if os.path.exists(os.path.join(repo, "package.json")):
        found["javascript"] = "package.json"
    if os.path.exists(os.path.join(repo, "go.mod")):
        found["go"] = "go.mod"
    if os.path.exists(os.path.join(repo, "Cargo.toml")):
        found["rust"] = "Cargo.toml"
    try:
        for root, dirs, files in os.walk(repo):
            dirs[:] = [d for d in dirs
                       if d not in (".git", "node_modules")]
            if any(f.endswith(".html") for f in files):
                found["html"] = "*.html files"
                break
    except OSError:
        pass
    return found


def installed_default_sets(repo):
    """The defaults sets setup has installed in this repo,
    from the marker comment in repo-kit.toml (see
    DEFAULTS_MARKER). Read-only; an absent or unreadable
    config means no sets. Never raises."""
    try:
        with open(os.path.join(repo, CONFIG_NAME),
                  encoding="utf-8", errors="replace") as fh:
            for line in fh:
                match = DEFAULTS_MARKER.match(line.rstrip("\n"))
                if match:
                    return [s for s in match.group(1).split()
                            if s in LANGUAGES]
    except OSError:
        pass
    return []


def _config_slots_for_detection(repo):
    """The slot names repo-kit.toml declares, read for
    COMPARISON ONLY (agent-mode detection): the values are
    never executed or believed — discovery proper refuses
    to read the file in agent mode, and this lenient parse
    exists so detection can tell an adopted declaration
    from an unadopted one. Any problem (absent, unpar-
    seable, no tomllib) reads as "declares nothing", and
    it never raises."""
    if tomllib is None:
        return set()
    try:
        with open(os.path.join(repo, CONFIG_NAME), "rb") as fh:
            data = tomllib.load(fh)
    except Exception:
        return set()
    if not isinstance(data, dict):
        return set()
    return {k for k, v in data.items()
            if k in DECLARED_SLOTS and isinstance(v, str)
            and v.strip()}


def print_agent_drift_notices(repo):
    """Agent mode's drift report (owner amendment,
    2026-12-07; see the docstring): detection only, lines
    worded for the OWNER and marked "surface to user:".
    Never raises, never blocks, never affects the exit
    code."""
    try:
        declared = _config_slots_for_detection(repo)
        found = _ecosystem_declarations(repo)
        for slot in SLOTS:
            if slot in declared or slot not in found:
                continue
            sources = found[slot]
            if len(sources) == 1:
                source, noun = sources[0]
                where = f"{source} declares a \"{slot}\" {noun}"
            else:
                where = "package.json and the Makefile " \
                        f"declare a \"{slot}\" command"
            print(f"repo-checks: surface to user: {where} "
                  "that is not in repo-kit.toml. This ran in "
                  "agent mode: nothing was run or adopted. "
                  "The owner can run `repo-kit setup .` in "
                  "this repo to adopt it.")
        installed = installed_default_sets(repo)
        detected = detect_languages(repo)
        for lang in LANGUAGES:
            evidence = detected.get(lang)
            if evidence is None or lang in installed:
                continue
            name = LANGUAGE_NAMES[lang]
            print(f"repo-checks: surface to user: this repo "
                  f"has {name} files ({evidence}) but the "
                  f"{name} defaults are not installed. This "
                  "ran in agent mode: nothing was installed. "
                  "The owner can run `repo-kit setup .` in "
                  "this repo to install them.")
    except Exception:
        pass


def load_declarations(path):
    """Read a --declarations JSON file into a slot -> command
    dict. Returns (declarations, error): exactly one is
    non-None. Every malformation is an error, never an empty
    dict — see the docstring's fail-closed rule."""
    try:
        with open(path, encoding="utf-8") as fh:
            data = json.load(fh)
    except OSError as exc:
        return None, f"cannot be read ({exc.strerror or exc})"
    except (UnicodeDecodeError, json.JSONDecodeError) as exc:
        return None, f"is not valid JSON ({exc})"
    if not isinstance(data, dict):
        return None, "is not a JSON object mapping slot names " \
                     "to command lines"
    decls = {}
    for slot, command in data.items():
        if slot not in DECLARED_SLOTS:
            return None, f"names unknown slot {slot!r} (the " \
                         f"slots are: {', '.join(DECLARED_SLOTS)})"
        if not isinstance(command, str) or not command.strip():
            return None, f"maps slot {slot!r} to no command — " \
                         "an empty declaration declares nothing " \
                         "and must not silently count as one"
        decls[slot] = command
    return decls, None


def _tail(text):
    """The bounded tail of a command's combined output: the
    last TAIL_LINES lines, capped at TAIL_CHARS characters."""
    lines = (text or "").splitlines()[-TAIL_LINES:]
    tail = "\n".join(lines)
    if len(tail) > TAIL_CHARS:
        tail = "…" + tail[-TAIL_CHARS:]
    return tail


def run_declared(repo, decls):
    """Run every declared slot's command, print the per-slot
    report, and return the number of failures. Undeclared
    slots are reported, never run and never passed."""
    failures = 0
    for slot in DECLARED_SLOTS:
        command = decls.get(slot)
        if command is None:
            print(f"repo-checks: {slot}: not declared — did "
                  "not run")
            continue
        try:
            out = subprocess.run(
                command, shell=True, cwd=repo,
                capture_output=True, text=True,
                encoding="utf-8", errors="replace",
                timeout=TIMEOUT_S)
        except subprocess.TimeoutExpired as exc:
            failures += 1
            print(f"repo-checks: {slot}: FAIL (timed out after "
                  f"{TIMEOUT_S}s) — {command}")
            tail = _tail((exc.output or b"").decode(
                "utf-8", "replace")
                if isinstance(exc.output, bytes) else exc.output)
            if tail:
                print(f"repo-checks: last output of the {slot} "
                      "command:")
                for line in tail.splitlines():
                    print(f"    {line}")
            continue
        if out.returncode == 0:
            print(f"repo-checks: {slot}: PASS (exit 0) — "
                  f"{command}")
            continue
        failures += 1
        print(f"repo-checks: {slot}: FAIL (exit "
              f"{out.returncode}) — {command}")
        tail = _tail((out.stdout or "") + (out.stderr or ""))
        if tail:
            print(f"repo-checks: last output of the {slot} "
                  "command:")
            for line in tail.splitlines():
                print(f"    {line}")
    return failures


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--repo", default=".")
    ap.add_argument("--range", default="HEAD~1..HEAD",
                    help="accepted for interface uniformity "
                         "with the other checks; declared "
                         "commands are whole-repo operations "
                         "and are not scoped by it")
    ap.add_argument("--declarations", default=None,
                    help="JSON file mapping slot names to the "
                         "repo's declared command lines (the "
                         "integration seam; ignored in agent "
                         "mode)")
    args = ap.parse_args(argv)
    repo = os.path.abspath(args.repo)

    agent = _agent_mode()
    config_decls, config_error = discover_declarations(repo)
    if config_error is not None:
        # Discovery declines to read the file in agent mode,
        # so an error here is a personal-mode repo with a
        # broken repo-kit.toml: fail closed, whatever input
        # the caller also named.
        print(f"repo-checks: repo-kit.toml {config_error} — "
              "failing closed: a broken declaration must not "
              "silently become \"nothing declared\".")
        return 1
    decls = None
    if args.declarations is not None:
        if agent:
            # ci_checks' --patterns precedent: in agent mode a
            # caller-named input file is not believed. Say so —
            # never silently.
            print("repo-checks: --declarations is IGNORED in "
                  "agent mode: the gated process's shell cannot "
                  "feed the gate the commands it runs.")
        else:
            decls, error = load_declarations(args.declarations)
            if error is not None:
                print(f"repo-checks: declarations file "
                      f"{args.declarations} {error} — failing "
                      "closed: a broken declaration must not "
                      "silently become \"nothing declared\".")
                return 1
    if not decls:
        decls = config_decls
    # The drift notice compares the ecosystem against
    # repo-kit.toml, so it prints when the declarations in
    # force came from discovery — not when the test seam
    # supplied them, and never in agent mode.
    drift = not agent and decls is config_decls
    if not decls:
        print("repo-checks: NO repo-declared checks ran: this "
              "repo declares no format-check, lint, build, "
              "test or custom command of its own, so this "
              "tier verified NOTHING about the code. A check "
              "that does not run is not a pass.")
        print("repo-checks: when this repo declares its own "
              "check commands, this tier runs each one here "
              "and reports pass or fail per command.")
        if drift:
            print_drift_notices(repo, config_decls)
        if agent:
            # Agent mode runs no repo commands, but drift
            # DETECTION still runs (owner amendment,
            # 2026-12-07): owner-worded, surface-marked.
            print_agent_drift_notices(repo)
        return 0
    failures = run_declared(repo, decls)
    if drift:
        print_drift_notices(repo, config_decls)
    if failures:
        print(f"repo-checks: {failures} declared check(s) "
              "failed")
        return 1
    print("repo-checks: every declared check passed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
