#!/usr/bin/env python3
"""defaults_offer.py -- the defaults offer (ns-29 re-scope,
owner 2026-12-07): the engine that installs a language's
standard formatting + linting + testing setup into a repo,
and that adopts the repo's own existing declarations.

THE OFFER. A user with no preferences gets, per language,
the ecosystem's own standard — the mainstream formatter
with vendor defaults, the linter with its recommended
ruleset only, the standard test runner — as FILLED, usable
content (ns-36's pack requirement: the 80/20 promise is
kept by the files as shipped, never by blank forms an
agent must complete first). Repo-kit adopts the language
community's defaults and picks no rules of its own. Tools
are pinned by version (ADR-002) wherever the ecosystem
has a manifest; the tools themselves are installed by the
user's own ecosystem command (npm install, pip install
-r), which the setup closing names — the kit never
downloads a tool at gate run time.

ONE ENGINE, TWO ENTRY POINTS: `repo-kit setup` (the
deliberate interview) and the pre-push adoption prompt
(tools/repo_adopt.py) both call the functions here, so
what a "yes" does is identical wherever it is given.

ADDITIVE ONLY: installing never overwrites or reinstalls
an existing set or a user's existing config. A config
that already exists is kept (and the fact reported); a
manifest gains only the keys it lacks; repo-kit.toml
gains only the slot pieces it lacks, composed onto the
existing command with " && " — and a language piece
already present in a slot is never duplicated.

THE RECORD IN THE REPO: which sets are installed is
recorded in repo-kit.toml itself, as the marker comment
"# repo-kit-defaults: python javascript" (design point
(i): the choice is recorded in the repo's config). It is
a TOML comment, so the gate's discovery — which parses
values and fails closed on unknown keys — never sees it.
repo-kit.toml edits here are surgical: existing lines,
including the user's own comments, are preserved; only
the four slot lines and the marker line are managed.
The fifth key, custom (ns-43), is user-owned: this
engine accepts a config that contains it and preserves
its line exactly as written, but never offers, installs,
adopts, composes into or rewrites it — it is written by
hand only.

DECLINES: a "no" at the pre-push prompt must stick, or
the prompt becomes the nagging it exists to replace. It
is recorded in git config `repokit.declined-adoptions`
(the repokit.disabled-checks pattern: one comma-joined
per-repo value), as keys decl:<slot> (an adoption) and
lang:<language> (a defaults set). Setup ignores declines
— its questions are asked on every run by design (the
re-ask rule) — and a deliberate selection in setup clears
the matching decline.

PINS (verified against the registries on 2026-12-07):
ruff and pytest from PyPI; prettier, eslint, @eslint/js,
vitest and html-validate from npm. The HTML linter is
html-validate — see the spike note at HTML_VALIDATE_VERSION.

COVERAGE WIRING (ns-29 amendment, owner-ruled in-round
2026-12-07): each set's test command also writes the
coverage report the complexity tier (tools/checks/
80-complexity.sh) joins against — a defaults-created repo
otherwise reaches that tier with no report and every
function "unknown". Python: pytest-cov (on coverage.py)
emits lcov.info at the root. JavaScript: Vitest's V8
coverage provider (pinned in lockstep with Vitest) emits
coverage/coverage-final.json and coverage/lcov.info. Go:
the toolchain's own -coverprofile, no adoption. Rust:
cargo-llvm-cov — a kit-side BINARY pin (tools/
dependencies.txt, installed by environments like the
other gate tools, not by an ecosystem manifest in the
repo) — emits lcov.info; its run time also needs the
toolchain's llvm-tools-preview component, which the
Rust closing names. A coverage REPORT is seeded; a
coverage TARGET is not (TESTING.md says why).

UPGRADING THE OFFER'S OWN COMMANDS: a repo that took a
set before this amendment carries the pre-coverage test
piece. Re-running the offer for an INSTALLED set (the
marker is the provenance) upgrades that piece in place —
an exact &&-segment match against the known legacy
piece, swapped for the coverage form (for JavaScript,
the package.json test script the offer itself wrote,
recognised by its exact legacy value). A command the
user wrote — anything that is not the exact legacy
piece — is never rewritten: a kept JavaScript test
script draws a closing note naming the exact coverage
command and pin to add by hand instead.
"""

import json
import os
import re
import subprocess

import repo_checks

try:
    import tomllib
except ImportError:  # Python < 3.11 has no stdlib TOML parser.
    tomllib = None

LANGUAGES = repo_checks.LANGUAGES
LANGUAGE_NAMES = repo_checks.LANGUAGE_NAMES
SLOTS = repo_checks.SLOTS
# Every key a repo-kit.toml may declare (the four slots
# plus the user-owned custom key, ns-43): validation here
# and in the gate speaks of this set, while the offer's
# own composing/adoption machinery speaks only of SLOTS.
DECLARED_SLOTS = repo_checks.DECLARED_SLOTS
CONFIG_NAME = repo_checks.CONFIG_NAME
# Read-only observation lives with the tier (repo_checks);
# re-exported here so both entry points speak to one
# engine module.
detect_languages = repo_checks.detect_languages
installed_default_sets = repo_checks.installed_default_sets

RUFF_VERSION = "0.17.6"
PYTEST_VERSION = "9.2.0"
# Coverage wiring (ns-29 amendment): pytest-cov drives
# coverage.py from the pytest run the set already
# declares. 7.1.0 verified current on PyPI 2026-12-07;
# its floor (coverage >= 7.10.6, pytest >= 7) is met by
# the pytest pin above (pip resolves coverage itself).
PYTEST_COV_VERSION = "7.1.0"
PRETTIER_VERSION = "3.10.2"
ESLINT_VERSION = "10.16.0"
ESLINT_JS_VERSION = "10.0.1"
VITEST_VERSION = "5.1.2"
# Vitest's coverage providers release in lockstep with
# Vitest itself; the V8 provider is Vitest's documented
# default and recommended option (verified on npm
# 2026-12-07: @vitest/coverage-v8@5.1.2 exists and is
# the vitest@5.1.2 companion).
COVERAGE_V8_VERSION = "5.1.2"
# HTML LINTER SPIKE (2026-12-07, primary sources: the
# projects' own sites/registries, npm, Snyk): HTMLHint
# (github.com/htmlhint/HTMLHint, created 2011, MIT) is the
# adoption winner (~260k npm downloads/week, ~3.3k stars)
# but lightly maintained — latest release 1.9.2
# (2026-03-05), a handful of releases a year after a long
# quiet stretch. html-validate (GitLab
# html-validate/html-validate, created 2016, MIT) is a
# full offline HTML5 conformance validator (content
# models, ARIA, form correctness — not just tag linting),
# released every few days (11.27.0 current on the spike
# date; 11.26.0 two days earlier). No known CVEs were
# found for either package (NVD/Snyk searches, 2026-12-07).
# Verdict: maintenance and rigor beat raw adoption for a
# gate tool (ADR-002's criteria) — html-validate ships.
# Its config follows the vendor's own getting-started,
# including the html-validate:prettier preset the docs
# prescribe when Prettier is the formatter (it is, here).
HTML_VALIDATE_VERSION = "11.27.0"

LANG_ALIASES = {"py": "python", "js": "javascript",
                "ts": "javascript", "typescript": "javascript",
                "node": "javascript"}

# The slot pieces each set contributes to repo-kit.toml.
# JavaScript's are POINTERS at the scripts the set writes
# into package.json; HTML's lint piece points at its
# lint:html script, and its format piece (used only when
# the JavaScript set is not in play — its Prettier script
# already covers HTML/CSS) at format-check:html.
# Every test piece carries the coverage wiring (ns-29
# amendment): the run writes the report the complexity
# tier discovers, at the repo root or under coverage/.
# Python's --cov is BARE on purpose: it means "no source
# filtering" (the set cannot know the user's package
# name). The empty-value form --cov= does NOT mean that
# on pytest-cov 7.x — verified live 2026-12-07: coverage
# reads the empty string as a module name, collects no
# data and writes NO report. A bare --cov can swallow a
# following POSITIONAL argument; it is safe here because
# the piece never ends with it and never follows it with
# a positional — the next token is the --cov-report
# option, which argparse will not consume as its value.
PYTHON_PIECES = {"format-check": "python3 -m ruff format --check .",
                 "lint": "python3 -m ruff check .",
                 "test": "python3 -m pytest --cov "
                         "--cov-report=lcov:lcov.info"}
JAVASCRIPT_PIECES = {"format-check": "npm run format-check",
                     "lint": "npm run lint",
                     "test": "npm test"}
GO_PIECES = {"format-check": 'test -z "$(gofmt -l .)"',
             "lint": "go vet ./...",
             "test": "go test -covermode=count "
                     "-coverprofile=coverage.out ./..."}
RUST_PIECES = {"format-check": "cargo fmt --check",
               "lint": "cargo clippy",
               "test": "cargo llvm-cov --lcov "
                       "--output-path lcov.info"}

# The JavaScript set's package.json test script, in its
# coverage form and its pre-amendment form. The legacy
# value is how the offer recognises ITS OWN script when
# upgrading an installed set (see the module docstring).
JS_TEST_COMMAND = ("vitest run --coverage "
                   "--coverage.provider=v8 "
                   "--coverage.reporter=json "
                   "--coverage.reporter=lcov")
JS_LEGACY_TEST_COMMAND = "vitest run"

# The pre-amendment test pieces, per language — the
# exact &&-segments the upgrade in apply_install swaps
# for the coverage forms above, and only for sets the
# marker already records as installed. JavaScript has
# no entry: its toml piece is the "npm test" pointer,
# unchanged by the amendment; its upgrade happens in
# package.json (JS_LEGACY_TEST_COMMAND).
LEGACY_TEST_PIECES = {"python": "python3 -m pytest",
                      "go": "go test ./...",
                      "rust": "cargo test"}
HTML_PIECES = {"lint": "npm run lint:html"}
HTML_FORMAT_PIECE = "npm run format-check:html"

DECLINE_KEY = "repokit.declined-adoptions"

_TABLE_LINE = re.compile(r"^\s*\[")
_KEY_LINE = re.compile(
    r"^(format-check|lint|build|test|custom)\s*=")


class OfferError(Exception):
    """The offer cannot proceed (a broken repo-kit.toml is
    the standing case): the caller reports it and writes
    nothing further."""


def _tooling_root():
    return os.path.dirname(os.path.dirname(
        os.path.abspath(__file__)))


def _templates():
    return os.path.join(_tooling_root(), "templates",
                        "defaults")


def canon_language(raw):
    """A user-typed language name -> the canonical set
    name, or None when unknown."""
    name = (raw or "").strip().lower()
    if name in LANGUAGES:
        return name
    return LANG_ALIASES.get(name)


# ----------------------------------------------------------------
# repo-kit.toml state
# ----------------------------------------------------------------

def read_toml_state(repo):
    """(declarations, installed_sets, error) for the
    repo's repo-kit.toml. Exactly one of the declarations
    result and error is meaningful: an absent file is
    ({}, [], None); a broken one is (None, None, reason) —
    the same fail-closed grammar as the gate's discovery,
    but read directly: setup is the owner's deliberate
    command, so discovery's agent-mode refusal to read the
    file does not apply here."""
    path = os.path.join(repo, CONFIG_NAME)
    if not os.path.exists(path):
        return {}, [], None
    if tomllib is None:
        return None, None, "cannot be parsed (this Python " \
                           "has no stdlib tomllib to read " \
                           "TOML with)"
    try:
        with open(path, "rb") as fh:
            data = tomllib.load(fh)
    except OSError as exc:
        return None, None, f"cannot be read " \
                           f"({exc.strerror or exc})"
    except tomllib.TOMLDecodeError as exc:
        return None, None, f"is not valid TOML ({exc})"
    decls = {}
    for key, command in data.items():
        if key not in DECLARED_SLOTS:
            return None, None, f"names unknown key {key!r} " \
                               f"(the keys are: " \
                               f"{', '.join(DECLARED_SLOTS)})"
        if not isinstance(command, str) or not command.strip():
            return None, None, f"maps key {key!r} to no " \
                               "command — an empty declaration " \
                               "declares nothing and must not " \
                               "silently count as one"
        decls[key] = command
    return decls, repo_checks.installed_default_sets(repo), None


def _write_toml(repo, decls, sets):
    """Write repo-kit.toml with the given declarations and
    installed-set marker, surgically: lines that are not a
    managed slot line or the marker (the user's comments,
    blank lines) are preserved in place, and a custom line
    (ns-43) is preserved exactly as written — it is
    user-owned and this engine never rewrites it. A file
    containing a [table] is beyond the managed grammar —
    the offer refuses to edit it rather than guess."""
    path = os.path.join(repo, CONFIG_NAME)
    lines = []
    old_text = None
    if os.path.exists(path):
        with open(path, encoding="utf-8") as fh:
            old_text = fh.read()
        lines = old_text.splitlines()
        if any(_TABLE_LINE.match(ln) for ln in lines):
            raise OfferError(
                "repo-kit.toml contains a [table] section, "
                "which is outside the flat five-key format "
                "the gate reads — edit it by hand; the "
                "offer will not guess at its structure")
    marker = None
    if sets:
        marker = "# repo-kit-defaults: " + " ".join(sets)
    out = []
    seen = set()
    marker_done = False
    for ln in lines:
        if repo_checks.DEFAULTS_MARKER.match(ln):
            if marker is not None and not marker_done:
                out.append(marker)
                marker_done = True
            continue
        kmatch = _KEY_LINE.match(ln)
        if kmatch:
            slot = kmatch.group(1)
            seen.add(slot)
            if slot == "custom":
                # User-owned (ns-43): preserve the line
                # exactly as written, never rewrite it.
                out.append(ln)
            elif slot in decls:
                out.append(f"{slot} = {json.dumps(decls[slot])}")
            continue
        out.append(ln)
    if not lines:
        out = ["# repo-kit declarations — the one file the "
               "pre-push gate's",
               "# repo-checks tier reads (written by "
               "`repo-kit setup`; edit",
               "# freely). Each value is the command the "
               "gate runs for that",
               "# slot, often a pointer at the ecosystem's "
               "own declaration",
               "# (test = \"npm test\")."]
    if marker is not None and not marker_done:
        idx = 0
        while idx < len(out) and out[idx].startswith("#"):
            idx += 1
        out.insert(idx, marker)
    for slot in DECLARED_SLOTS:
        if slot in decls and slot not in seen:
            out.append(f"{slot} = {json.dumps(decls[slot])}")
    new_text = "\n".join(out).rstrip("\n") + "\n"
    if new_text == old_text:
        return False
    with open(path, "w", encoding="utf-8") as fh:
        fh.write(new_text)
    return True


def _compose(existing, piece):
    """existing && piece, unless the piece is already one
    of the &&-separated segments (additive means never
    duplicated)."""
    if not existing:
        return piece
    parts = [p.strip() for p in existing.split("&&")]
    if piece in parts:
        return existing
    return existing + " && " + piece


# ----------------------------------------------------------------
# declines (git config, the disabled-checks pattern)
# ----------------------------------------------------------------

def read_declines(repo):
    out = subprocess.run(
        ["git", "-C", repo, "config", "--get", DECLINE_KEY],
        capture_output=True, text=True)
    if out.returncode != 0:
        return []
    return [k for k in out.stdout.replace(",", " ").split()
            if k]


def _save_declines(repo, keys):
    if keys:
        subprocess.run(["git", "-C", repo, "config",
                        DECLINE_KEY, ",".join(keys)],
                       check=False)
    else:
        subprocess.run(["git", "-C", repo, "config", "--unset",
                        DECLINE_KEY], check=False)


def add_declines(repo, keys):
    current = read_declines(repo)
    for key in keys:
        if key not in current:
            current.append(key)
    _save_declines(repo, current)


def remove_declines(repo, keys):
    current = read_declines(repo)
    kept = [k for k in current if k not in keys]
    if kept != current:
        _save_declines(repo, kept)


# ----------------------------------------------------------------
# ecosystem declarations, adoption side
# ----------------------------------------------------------------

def ecosystem_with_names(repo):
    """What the ecosystem sources declare, as slot ->
    [(where, invoke), ...]: the adoption-side twin of the
    tier's drift detection — the same sources (package.json
    scripts, Makefile targets), the same slot names and
    aliases (repo_checks'), but carrying the exact name
    found, because the pointer written at adoption must
    invoke THAT name ("npm run fmt", "make lint"). Never
    raises: an unparseable source is simply not a source."""
    found = {}

    def note(slot, where, invoke):
        found.setdefault(slot, []).append((where, invoke))

    try:
        with open(os.path.join(repo, "package.json"),
                  encoding="utf-8") as fh:
            data = json.load(fh)
        scripts = data.get("scripts") if isinstance(
            data, dict) else None
        if isinstance(scripts, dict):
            for slot in SLOTS:
                for name in repo_checks._slot_names(slot):
                    if name in scripts:
                        invoke = "npm test" if name == "test" \
                            else f"npm run {name}"
                        note(slot, f"package.json script "
                                   f"\"{name}\"", invoke)
                        break
    except Exception:
        pass
    try:
        targets = []
        with open(os.path.join(repo, "Makefile"),
                  encoding="utf-8", errors="replace") as fh:
            for line in fh:
                match = repo_checks._MAKE_TARGET.match(line)
                if match and match.group(1) not in targets:
                    targets.append(match.group(1))
        for slot in SLOTS:
            for name in repo_checks._slot_names(slot):
                if name in targets:
                    note(slot, f"Makefile target \"{name}\"",
                         f"make {name}")
                    break
    except Exception:
        pass
    return found


def adoption_candidates(repo):
    """(candidates, error): slot -> (where, invoke) for
    each slot the ecosystem declares but repo-kit.toml
    does not — the first source found wins (package.json
    before the Makefile, the tier's own order)."""
    decls, _sets, error = read_toml_state(repo)
    if error is not None:
        return None, error
    found = ecosystem_with_names(repo)
    cands = {}
    for slot in SLOTS:
        if slot in decls or slot not in found:
            continue
        cands[slot] = found[slot][0]
    return cands, None


def apply_adoption(repo, slots):
    """Write the adoption pointers for the given slots
    into repo-kit.toml. Returns (written, notes)."""
    decls, sets, error = read_toml_state(repo)
    if error is not None:
        raise OfferError(f"repo-kit.toml {error}")
    cands, error = adoption_candidates(repo)
    if error is not None:
        raise OfferError(f"repo-kit.toml {error}")
    written, notes = [], []
    for slot in SLOTS:
        if slot not in slots or slot not in cands:
            continue
        where, invoke = cands[slot]
        decls[slot] = invoke
        written.append(f"repo-kit.toml: {slot} = "
                       f"\"{invoke}\" (adopted from {where})")
    if written:
        _write_toml(repo, decls, sets)
        remove_declines(repo, [f"decl:{s}" for s in slots])
    return written, notes





# ----------------------------------------------------------------
# installing language sets
# ----------------------------------------------------------------

class _Install:
    """One install run's accumulation: the slot pieces the
    chosen sets contribute, and the written / notes /
    next-steps lines the closing summary prints."""

    def __init__(self, repo, langs):
        self.repo = repo
        self.langs = langs
        self.pieces = {}
        self.written = []
        self.notes = []
        self.next_steps = []

    def add_pieces(self, pieces):
        # Two sets can contribute to the same slot (the
        # JavaScript and HTML sets both lint): the pieces
        # compose, in offer order — never replace.
        for slot, piece in pieces.items():
            self.pieces[slot] = _compose(self.pieces.get(slot),
                                         piece)

    def write_file(self, rel, content, label):
        """Write a file only when absent (additive only);
        returns True when written."""
        path = os.path.join(self.repo, rel)
        if os.path.exists(path):
            return False
        parent = os.path.dirname(path)
        if parent:
            os.makedirs(parent, exist_ok=True)
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(content)
        self.written.append(f"{rel} ({label})")
        return True

    def copy_template(self, template_rel, rel, label):
        src = os.path.join(_templates(), template_rel)
        with open(src, encoding="utf-8") as fh:
            content = fh.read()
        return self.write_file(rel, content, label)

    def guidelines(self):
        self.copy_template(
            "TESTING.md", os.path.join("tests", "TESTING.md"),
            "the four-test checklist")


def _sanitize_pkg_name(raw):
    name = re.sub(r"[^a-z0-9-._]+", "-",
                  (raw or "").strip().lower())
    name = name.strip("._-")
    return name or "project"


def _load_package_json(repo):
    """(data, error): data is None when package.json is
    absent; error is a reason string when it exists but
    does not parse — a manifest the offer cannot read is
    one it will not edit."""
    path = os.path.join(repo, "package.json")
    if not os.path.exists(path):
        return None, None
    try:
        with open(path, encoding="utf-8") as fh:
            data = json.load(fh)
    except (OSError, UnicodeDecodeError,
            json.JSONDecodeError) as exc:
        return None, f"package.json exists but does not " \
                     f"parse ({exc}) — fix it by hand; the " \
                     "offer will not edit a manifest it " \
                     "cannot read"
    if not isinstance(data, dict):
        return None, "package.json is not a JSON object — " \
                     "fix it by hand; the offer will not " \
                     "edit it"
    return data, None


def _save_package_json(repo, data):
    with open(os.path.join(repo, "package.json"), "w",
              encoding="utf-8") as fh:
        fh.write(json.dumps(data, indent=2) + "\n")


def _ensure_package_json(ctx):
    """The repo's package.json as a dict, creating the
    minimal manifest when absent. Raises OfferError when
    it exists but cannot be read."""
    data, error = _load_package_json(ctx.repo)
    if error is not None:
        raise OfferError(error)
    if data is None:
        data = {"name": _sanitize_pkg_name(
                    os.path.basename(
                        os.path.abspath(ctx.repo))),
                "version": "0.1.0", "private": True}
        _save_package_json(ctx.repo, data)
        ctx.written.append("package.json (minimal manifest — "
                           "the npm ecosystem's home for the "
                           "tool pins)")
    return data


def _requirements_gains_cov_pin(repo):
    """Append the pytest-cov pin to an existing
    requirements-dev.txt the offer itself wrote (it
    carries this set's exact pytest pin) when the pin is
    not already recorded — the manifest gains the one
    line it lacks, its other lines untouched. A file
    without the set's pytest pin is the user's own:
    returns False and nothing is appended."""
    path = os.path.join(repo, "requirements-dev.txt")
    try:
        with open(path, encoding="utf-8") as fh:
            text = fh.read()
    except OSError:
        return False
    lines = [ln.strip() for ln in text.splitlines()]
    if any(ln.startswith("pytest-cov") for ln in lines):
        return False
    if f"pytest=={PYTEST_VERSION}" not in lines:
        return False
    if text and not text.endswith("\n"):
        text += "\n"
    text += f"pytest-cov=={PYTEST_COV_VERSION}\n"
    with open(path, "w", encoding="utf-8") as fh:
        fh.write(text)
    return True


def _install_python(ctx):
    ctx.copy_template(
        "python/pyproject.toml", "pyproject.toml",
        "Ruff + pytest configuration, vendor defaults")
    pins = ("# Development tools — pinned by `repo-kit "
            "setup` (the defaults\n# offer). Install with:\n"
            "#   python3 -m pip install -r "
            "requirements-dev.txt\n"
            f"ruff=={RUFF_VERSION}\npytest=={PYTEST_VERSION}\n"
            f"pytest-cov=={PYTEST_COV_VERSION}\n")
    if ctx.write_file("requirements-dev.txt", pins,
                      "the pinned tool versions"):
        ctx.next_steps.append(
            "Python tools: python3 -m pip install -r "
            "requirements-dev.txt")
    elif _requirements_gains_cov_pin(ctx.repo):
        ctx.written.append(
            "requirements-dev.txt (added the "
            f"pytest-cov=={PYTEST_COV_VERSION} pin — the "
            "coverage wiring; every other line untouched)")
        ctx.next_steps.append(
            "Python tools: python3 -m pip install -r "
            "requirements-dev.txt")
    else:
        ctx.notes.append(
            "requirements-dev.txt already exists — kept "
            f"as-is; the pins this set uses are "
            f"ruff=={RUFF_VERSION}, "
            f"pytest=={PYTEST_VERSION} and "
            f"pytest-cov=={PYTEST_COV_VERSION} if you want "
            "them recorded there")
    ctx.copy_template(
        "python/test_repokit_examples.py",
        os.path.join("tests", "test_repokit_examples.py"),
        "the four example tests (pytest)")
    ctx.guidelines()
    ctx.add_pieces(PYTHON_PIECES)


def _install_javascript(ctx):
    data = _ensure_package_json(ctx)
    scripts = data.get("scripts")
    if not isinstance(scripts, dict):
        scripts = {}
        data["scripts"] = scripts
    # npm's own placeholder test script is not a test
    # setup: treat it as absent, or the gate would point
    # at a command that fails by design.
    if scripts.get("test") == 'echo "Error: no test ' \
            'specified" && exit 1':
        del scripts["test"]
    added = {}
    upgraded = []
    for name, command in (("format-check",
                           "prettier --check ."),
                          ("lint", "eslint ."),
                          ("test", JS_TEST_COMMAND)):
        if name not in scripts:
            scripts[name] = command
            added[name] = command
        elif name == "test" and scripts[name] == \
                JS_LEGACY_TEST_COMMAND and \
                "javascript" in ctx.installed:
            # The offer's own pre-coverage script, in a
            # set the marker records as installed:
            # upgrade it in place (module docstring).
            scripts[name] = command
            added[name] = command
            upgraded.append(name)
        else:
            note = (f"package.json already has a \"{name}\" "
                    "script — kept as-is; the repo-kit.toml "
                    "pointer runs yours")
            if name == "test" and scripts[name] != \
                    JS_TEST_COMMAND:
                note += ("; to give the complexity tier a "
                         "coverage report, run Vitest with "
                         "its V8 coverage provider — "
                         f"\"{JS_TEST_COMMAND}\" — with "
                         "@vitest/coverage-v8@"
                         f"{COVERAGE_V8_VERSION} as a "
                         "devDependency")
            ctx.notes.append(note)
    devdeps = data.get("devDependencies")
    if not isinstance(devdeps, dict):
        devdeps = {}
        data["devDependencies"] = devdeps
    deps = data.get("dependencies")
    if not isinstance(deps, dict):
        deps = {}

    def need(pkg, version):
        if pkg not in devdeps and pkg not in deps:
            devdeps[pkg] = version

    if "format-check" in added:
        need("prettier", PRETTIER_VERSION)
    if "lint" in added:
        need("eslint", ESLINT_VERSION)
        need("@eslint/js", ESLINT_JS_VERSION)
    if "test" in added:
        need("vitest", VITEST_VERSION)
        need("@vitest/coverage-v8", COVERAGE_V8_VERSION)
    if added:
        _save_package_json(ctx.repo, data)
        fresh = sorted(n for n in added if n not in upgraded)
        parts = []
        if fresh:
            parts.append("added the " + ", ".join(fresh)
                         + " script(s)")
        if upgraded:
            parts.append("upgraded the set's own test "
                         "script to its coverage form")
        ctx.written.append(
            "package.json (" + " and ".join(parts)
            + " and pinned devDependencies — existing "
            "entries untouched)")
        ctx.next_steps.append(
            "JavaScript tools: npm install (installs the "
            "pinned devDependencies)")
    if "lint" in added and not _eslint_config_exists(
            ctx.repo, data):
        ctx.copy_template(
            "javascript/eslint.config.mjs",
            "eslint.config.mjs",
            "ESLint's recommended ruleset, nothing custom")
    if "test" in added:
        ctx.copy_template(
            "javascript/repokit-examples.test.js",
            os.path.join("tests", "repokit-examples.test.js"),
            "the four example tests (vitest)")
        ctx.guidelines()
    ctx.add_pieces(JAVASCRIPT_PIECES)


def _eslint_config_exists(repo, data):
    for name in ("eslint.config.js", "eslint.config.mjs",
                 "eslint.config.cjs", ".eslintrc",
                 ".eslintrc.js", ".eslintrc.cjs",
                 ".eslintrc.json", ".eslintrc.yml",
                 ".eslintrc.yaml"):
        if os.path.exists(os.path.join(repo, name)):
            return True
    return isinstance(data, dict) and \
        isinstance(data.get("eslintConfig"), dict)


def _install_go(ctx):
    base = "repokit_examples"
    ctx.copy_template(
        "go/doc.go", os.path.join(base, "doc.go"),
        "the example package (stand-in subject)")
    ctx.copy_template(
        "go/repokit_examples_test.go",
        os.path.join(base, "repokit_examples_test.go"),
        "the four example tests (go test)")
    ctx.guidelines()
    if not os.path.exists(os.path.join(ctx.repo, "go.mod")):
        ctx.next_steps.append(
            "Go: run `go mod init <your-module-path>` once "
            "— gofmt, go vet and go test are part of the Go "
            "toolchain (nothing to install, nothing to "
            "pin), and the Go commands fail until the "
            "module exists")
    ctx.add_pieces(GO_PIECES)


def _install_rust(ctx):
    if not os.path.exists(os.path.join(ctx.repo, "Cargo.toml")):
        name = _sanitize_pkg_name(os.path.basename(
            os.path.abspath(ctx.repo)))
        cargo = ("# Seeded by `repo-kit setup` (the "
                 "defaults offer) — the smallest\n# crate "
                 "that builds. Rename the package and grow\n"
                 "# from here.\n\n[package]\n"
                 f"name = \"{name}\"\nversion = \"0.1.0\"\n"
                 "edition = \"2021\"\n")
        ctx.write_file("Cargo.toml", cargo,
                       "a minimal crate manifest")
        ctx.copy_template(
            "rust/lib.rs", os.path.join("src", "lib.rs"),
            "the example crate, with the four example "
            "tests")
    else:
        ctx.copy_template(
            "rust/repokit_examples.rs",
            os.path.join("tests", "repokit_examples.rs"),
            "the four example tests (cargo test)")
    ctx.guidelines()
    ctx.next_steps.append(
        "Rust: rustfmt and Clippy ship with the Rust "
        "toolchain (rustup component add rustfmt clippy "
        "if yours lacks them); the coverage test command "
        "also needs cargo-llvm-cov (pinned in repo-kit's "
        "tools/dependencies.txt — your environment "
        "provides it like the other gate tools) and the "
        "toolchain component: rustup component add "
        "llvm-tools-preview")
    ctx.add_pieces(RUST_PIECES)


def _install_html(ctx):
    js_active = "javascript" in ctx.langs or \
        "javascript" in ctx.installed
    data = _ensure_package_json(ctx)
    scripts = data.get("scripts")
    if not isinstance(scripts, dict):
        scripts = {}
        data["scripts"] = scripts
    devdeps = data.get("devDependencies")
    if not isinstance(devdeps, dict):
        devdeps = {}
        data["devDependencies"] = devdeps
    deps = data.get("dependencies")
    if not isinstance(deps, dict):
        deps = {}
    changed = []

    def need(pkg, version):
        if pkg not in devdeps and pkg not in deps:
            devdeps[pkg] = version

    if not js_active and "format-check:html" not in scripts:
        # HTML only, deliberately: Prettier exits non-zero
        # when a pattern matches NO files, so a "**/*.css"
        # pattern would fail every repo that has no CSS —
        # a default that fails out of the box is worse
        # than a narrower one. (The JavaScript set's
        # `prettier --check .` covers CSS when it exists.)
        scripts["format-check:html"] = \
            'prettier --check "**/*.html"'
        need("prettier", PRETTIER_VERSION)
        changed.append("format-check:html")
        ctx.pieces["format-check"] = HTML_FORMAT_PIECE
    elif js_active:
        ctx.notes.append(
            "HTML formatting rides the JavaScript set's "
            "Prettier script (prettier --check . covers "
            "*.html and *.css)")
    if "lint:html" not in scripts:
        scripts["lint:html"] = 'html-validate "**/*.html"'
        need("html-validate", HTML_VALIDATE_VERSION)
        changed.append("lint:html")
    if changed:
        _save_package_json(ctx.repo, data)
        ctx.written.append(
            "package.json (added the "
            + ", ".join(changed)
            + " script(s) and pinned devDependencies — "
            "existing entries untouched)")
        ctx.next_steps.append(
            "HTML tools: npm install (installs the pinned "
            "devDependencies)")
    if not _htmlvalidate_config_exists(ctx.repo):
        # Written literally, in Prettier's own layout: this
        # file lands in repos whose format-check runs
        # Prettier (possibly this very set's), and a config
        # the formatter immediately flags would fail the
        # user's first gated push.
        config = '{\n  "extends": ["html-validate:recommended", ' \
                 '"html-validate:prettier"]\n}\n'
        ctx.write_file(".htmlvalidate.json", config,
                       "html-validate's recommended preset "
                       "(+ its prettier preset, per the "
                       "vendor's own guidance)")
    ctx.add_pieces(HTML_PIECES)


def _htmlvalidate_config_exists(repo):
    for name in (".htmlvalidate.json", ".htmlvalidate.js",
                 ".htmlvalidate.cjs", ".htmlvalidate.mjs",
                 "html-validate.config.js"):
        if os.path.exists(os.path.join(repo, name)):
            return True
    return False


_INSTALLERS = {"python": _install_python,
               "javascript": _install_javascript,
               "go": _install_go,
               "rust": _install_rust,
               "html": _install_html}


def _upgrade_own_test_pieces(decls, langs, sets):
    """Swap the pre-coverage test piece for the coverage
    form, per installed set (module docstring): an exact
    &&-segment match against the language's legacy piece,
    in a repo whose marker already records the set —
    provenance twice over. Any other segment (the user's
    own commands, a piece already in coverage form) is
    left exactly as written; the compose that follows
    then finds the coverage piece already present and
    adds nothing."""
    current = decls.get("test")
    if not current:
        return
    pieces = {"python": PYTHON_PIECES, "go": GO_PIECES,
              "rust": RUST_PIECES}
    segments = [p.strip() for p in current.split("&&")]
    changed = False
    for lang in langs:
        if lang not in sets or lang not in \
                LEGACY_TEST_PIECES:
            continue
        legacy = LEGACY_TEST_PIECES[lang]
        if legacy in segments:
            segments[segments.index(legacy)] = \
                pieces[lang]["test"]
            changed = True
    if changed:
        decls["test"] = " && ".join(segments)


def apply_install(repo, langs):
    """Install the given languages' standard sets into
    the repo, additively, and compose their slot pieces
    into repo-kit.toml. Returns (written, notes,
    next_steps). Raises OfferError when repo-kit.toml is
    broken or a manifest cannot be read — in which case
    the caller reports it; files already written by this
    run stay (each is independently valid), but
    repo-kit.toml is written last and only on success of
    the reads that shape it."""
    decls, sets, error = read_toml_state(repo)
    if error is not None:
        raise OfferError(f"repo-kit.toml {error}")
    ctx = _Install(repo, list(langs))
    ctx.installed = sets
    for lang in LANGUAGES:
        if lang in langs:
            _INSTALLERS[lang](ctx)
    _upgrade_own_test_pieces(decls, langs, sets)
    for slot in SLOTS:
        piece = ctx.pieces.get(slot)
        if piece:
            decls[slot] = _compose(decls.get(slot), piece)
    new_sets = list(sets)
    for lang in LANGUAGES:
        if lang in langs and lang not in new_sets:
            new_sets.append(lang)
    if ctx.pieces or new_sets != sets:
        if _write_toml(repo, decls, new_sets):
            ctx.written.append(
                "repo-kit.toml (the gate's declarations: "
                + ", ".join(f"{s} = \"{ctx.pieces[s]}\""
                            for s in SLOTS if s in ctx.pieces)
                + ")")
    remove_declines(repo, [f"lang:{lang}" for lang in langs])
    return ctx.written, ctx.notes, ctx.next_steps
