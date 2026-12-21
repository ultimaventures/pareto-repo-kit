#!/usr/bin/env python3
"""C/C++ formatting + CMake/tidy advice over a range.

The twelfth canonical check (tools/checks/93-clang-format.sh)
carries three tiers, because the C++ spike's verdicts differ
per tool and the canonical count moves by exactly one:

  clang-format  BLOCKING. The pinned wheel
                (tools/dependencies.txt) in check-only mode
                (--dry-run --Werror) over the C/C++ sources
                the range CHANGES. Formatting drift between
                clang-format versions is the standing
                complaint about the tool, so the pin is the
                point: a resolved binary whose --version is
                not the pin is a coverage gap, never a
                silent system fallback.
  gersemi       ADVISORY (report-first). CMake formatting
                has no settled standard, so findings print
                and never stop a push. A repo carrying a
                cmake-format config is skipped by name —
                the kit does not impose a second formatter
                on a repo that chose the other one.
  clang-tidy    ADVISORY, compilation-database-gated. Only
                when compile_commands.json already exists
                in a conventional location (repo root or
                build/) AND a root .clang-tidy is committed
                does it run, over the changed sources;
                otherwise a named skip. The kit never
                generates a database and never configures a
                build tree to feed a checker.

CONFIG — clang-format's style IS its config, so there is no
default to fall back to: a changed source with no
.clang-format (or _clang-format) in an ancestor directory
of the tip tree is NOT formatted against an unchosen style.
It is a named advisory skip with the seed remedy (dump a
base style, edit, commit), recorded for the stamp when no
changed source is covered at all — skip, never pass, and
never a block on a repo that has not adopted the tool yet.
In AGENT mode only a ROOT config speaks (passed explicitly
via --style=file:), like hadolint's root-only discovery: a
nested config is not gate surface the self-modification
classification covers, so it does not get to weaken the
check that judges the agent. A root config change IS
classified (tools/self_modification.py), which is what
makes honouring the committed root config safe in both
modes. Agent mode is marker-OR-env (hooks/enforced.marker
in the tooling checkout, or REPOKIT_AGENT_MODE=1 from the
dispatcher), one test shared by config discovery and tool
lookup, so direct invocation of the wrapper or this driver
cannot split the two. Gersemi config follows the same
split (.gersemirc, plus the definitions files it names,
extracted with it); clang-tidy's root .clang-tidy is
extracted from the tip tree and passed via --config-file.
A config declaring BasedOnStyle: InheritParentConfig
inherits from the nearest committed ancestor config —
every format config in the tip tree is extracted so the
chain resolves inside the extraction — and a chain that
reaches above the repo root is a named FAILED TO RUN:
the kit never lets an uncommitted parent config, found by
walking up from the extraction, set the style.

SCOPE — changed files only, graded from the range's
committed BLOBS extracted to a temp dir (never the working
tree — the v0.4.8 rule), with ONE stated exception:
clang-tidy needs the build tree that produced its
database (headers, generated files, absolute paths), so
its advisory leg reads the working-tree copies of the
changed sources and the working tree's database. It never
blocks, so the exception can only ever cost advice, never
launder a verdict. The database copy handed to the engine
has plugin-loading flags stripped (-fplugin, -Xclang
-load/-add-plugin/-plugin) and response-file arguments
(@file, whose contents the engine would expand unseen —
plugin flags could hide inside) removed: a compile
command must not become code execution inside the gate.
Every other flag rides verbatim, which is why this tier
stays advisory over working-tree inputs.

Applicability is decided BEFORE any binary is needed: a
range with no C/C++ and no CMake files passes quietly.
The wrapper owns the missing-clang-format decision
(coverage gap in personal mode, fail-closed in agent mode
/ the security profile); a missing gersemi or clang-tidy
is a named advisory skip, never a prompt and never a
block. Tool lookup matches file_hygiene._resolve_tool:
PATH first, the provisioner install dir as fallback in
personal mode, PATH only in agent mode (the dispatcher
already appended the supervisor-sourced dir).

Modes:
  --list   print the number of changed C/C++ sources a
           committed config covers (the wrapper decides
           the missing-binary coverage gap from this,
           BEFORE needing the binary)
  (run)    check and report; exit 0 clean / advisory
           only, 1 clang-format findings or a failed run,
           2 when the range cannot be read.
  --gap-accepted
           internal: the wrapper already took the
           coverage-gap decision for a missing or
           wrong-version clang-format; skip that tier by
           name and still run the advisory tiers.
"""

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_blobs  # noqa: E402
from complexity_check import _range_changes  # noqa: E402
from gate_common import report_item, report_skip  # noqa: E402

TIMEOUT_S = 600  # local, offline scans; generous but
# finite — a wedged scan fails, never hangs (the
# gate_common rule for external calls).
CPP_EXTS = {".c", ".cc", ".cpp", ".cxx", ".h", ".hh",
            ".hpp", ".hxx"}
FORMAT_CONFIGS = (".clang-format", "_clang-format")
SEED_REMEDY = (
    "seed one and commit it: clang-format "
    "--style=LLVM --dump-config > .clang-format (then edit "
    "it to the style the project actually uses; from then "
    "on this check enforces it on changed files)")
MAX_PRINTED = 50  # findings printed per tier; the count
# line always carries the true total.


def _tooling_root():
    return os.path.dirname(os.path.dirname(
        os.path.abspath(__file__)))


def _agent_mode():
    """Agent mode is marker-OR-env: hooks/enforced.marker
    in the tooling checkout (the hadolint_check /
    typos_check test), or REPOKIT_AGENT_MODE=1 (set by the
    dispatcher). One test for config discovery AND tool
    lookup — split tests let a direct invocation honour a
    nested config while resolving tools as personal, or
    the reverse."""
    return os.environ.get("REPOKIT_AGENT_MODE") == "1" or \
        os.path.exists(os.path.join(
            _tooling_root(), "hooks", "enforced.marker"))


def _resolve_tool(name):
    """PATH-first lookup with the provisioner install dir
    ($REPOKIT_TOOLS_DIR or ~/.local/bin) as fallback;
    agent mode is PATH only — file_hygiene._resolve_tool's
    discipline, repeated so the driver also works when
    invoked directly. With HOME unset and no
    $REPOKIT_TOOLS_DIR there is no fallback dir to guess
    (expanduser would invent one from the password
    database; the wrapper cannot), so lookup is PATH only
    there too — the two must agree."""
    found = shutil.which(name)
    if found:
        return found
    if _agent_mode():
        return None
    tools_dir = os.environ.get("REPOKIT_TOOLS_DIR")
    if not tools_dir:
        home = os.environ.get("HOME")
        if not home:
            return None
        tools_dir = os.path.join(home, ".local", "bin")
    cand = os.path.join(tools_dir, name)
    if os.path.isfile(cand) and os.access(cand, os.X_OK):
        return cand
    return None


def _pins():
    """{name: version} from the tooling checkout's own
    tools/dependencies.txt — the manifest is the pin's
    home; this driver never carries a second copy."""
    pins = {}
    path = os.path.join(_tooling_root(), "tools",
                        "dependencies.txt")
    try:
        with open(path, encoding="utf-8") as fh:
            lines = fh.read().splitlines()
    except OSError:
        return pins
    for line in lines:
        parts = [p.strip() for p in line.split("|")]
        if len(parts) >= 3 and parts[0] and parts[2] \
                and not line.lstrip().startswith("#"):
            pins[parts[0]] = parts[2]
    return pins


def _tool_at_pin(name, pins):
    """(path, problem): the resolved tool when it reports
    exactly the pinned version, else (None, why not). A
    wrong-version binary is a gap, not a fallback —
    clang-format output is version-sensitive by design."""
    path = _resolve_tool(name)
    if not path:
        return None, f"{name} is not installed"
    want = pins.get(name)
    if not want:
        return None, (f"no {name} pin in "
                      "tools/dependencies.txt")
    try:
        proc = subprocess.run([path, "--version"],
                              capture_output=True, text=True,
                              encoding="utf-8",
                              errors="replace", timeout=30)
    except (OSError, subprocess.TimeoutExpired) as exc:
        return None, f"{name} at {path} could not run ({exc})"
    out = f"{proc.stdout or ''}\n{proc.stderr or ''}"
    first = out.strip().splitlines()
    got = first[0] if first else "no version output"
    if proc.returncode != 0:
        return None, (f"{name} at {path} --version exited "
                      f"{proc.returncode} ({got!r}), so it "
                      f"does not report the pinned {want}")
    # Exact-token match: the pin must appear as a whole
    # version token, never as a substring of a longer one
    # (23.1.80 and 123.1.8 are not 23.1.8; a -rc/+build
    # suffix is a different token too). The wrapper makes
    # the same test in shell.
    if not re.search(r"(?<![0-9A-Za-z.+-])"
                     + re.escape(want)
                     + r"(?![0-9A-Za-z.+-])", out):
        return None, (f"{name} at {path} reports "
                      f"{got!r}, not the pinned {want}")
    return path, None


def _display(path):
    return path.encode("utf-8", "surrogateescape").decode(
        "utf-8", "replace")


def _is_cpp(path):
    return os.path.splitext(path)[1].lower() in CPP_EXTS


def _is_cmake(path):
    base = os.path.basename(path)
    return base == "CMakeLists.txt" or base.endswith(".cmake")


def _ancestors(path):
    """Ancestor dirs of PATH, nearest first, root last
    ("" is the repo root)."""
    dirs = []
    d = os.path.dirname(path)
    while True:
        dirs.append(d)
        if not d:
            return dirs
        d = os.path.dirname(d)


def _config_for(path, tree, names, agent):
    """The config path covering PATH, or None. Personal
    mode: the nearest ancestor carrying one of NAMES.
    Agent mode: the root config only (see header)."""
    dirs = [""] if agent else _ancestors(path)
    for d in dirs:
        for name in names:
            cand = os.path.join(d, name).lstrip("/")
            if cand in tree:
                return cand
    return None


def _pick(repo, range_expr):
    """(tree, sources, cmake): the range's changed C/C++
    sources and CMake files, sorted. Raises RangeFailure
    when the range cannot be read."""
    _tip, tree, added = _range_changes(repo, range_expr)
    sources = [p for p in sorted(added) if _is_cpp(p)]
    cmake = [p for p in sorted(added) if _is_cmake(p)]
    return tree, sources, cmake


def _extract(repo, tree, root, paths):
    """Extract PATHS' tip blobs under ROOT at their repo
    paths. Returns the first path that cannot be
    extracted (over the size limit), else None."""
    for path in paths:
        if path not in tree:
            continue
        data = check_blobs.blob_bytes(repo, tree[path])
        if data is None:
            return path
        dest = os.path.join(root, path)
        os.makedirs(os.path.dirname(dest) or root,
                    exist_ok=True)
        with open(dest, "wb") as fh:
            fh.write(data)
    return None


def _run(cmd, cwd):
    """(returncode, stdout, stderr) or (None, "", why)."""
    try:
        proc = subprocess.run(
            cmd, capture_output=True, text=True,
            encoding="utf-8", errors="replace",
            timeout=TIMEOUT_S, cwd=cwd)
    except subprocess.TimeoutExpired:
        return None, "", f"timed out after {TIMEOUT_S}s"
    except OSError as exc:
        return None, "", f"could not be run ({exc})"
    return proc.returncode, proc.stdout, proc.stderr


# ----------------------------------------------------------------
# clang-format (blocking)
# ----------------------------------------------------------------

_VIOLATION_RX = re.compile(
    r"^(.+?):(\d+):(\d+): error: code should be "
    r"clang-formatted")
_INHERIT_RX = re.compile(
    r"(?m)^\s*BasedOnStyle\s*:\s*['\"]?InheritParentConfig"
    r"['\"]?\s*(?:#.*)?$")


def _inherit_escape(repo, tree, cfg):
    """The config in CFG's InheritParentConfig chain whose
    parent would be searched for ABOVE the repo root, or
    None when the chain stays inside the committed tree
    (or CFG does not inherit at all). The engine resolves
    inheritance by walking up from the extracted config,
    so an escaping chain would read an uncommitted config
    above the extraction root — or fail obscurely when
    none exists. Named here instead."""
    cur = cfg
    while True:
        data = check_blobs.blob_bytes(repo, tree[cur])
        if data is None or not _INHERIT_RX.search(
                data.decode("utf-8", "replace")):
            return None
        cur_dir = os.path.dirname(cur)
        if not cur_dir:
            return cur
        parent = None
        d = os.path.dirname(cur_dir)
        while True:
            for name in FORMAT_CONFIGS:
                cand = os.path.join(d, name).lstrip("/")
                if cand in tree:
                    parent = cand
                    break
            if parent or not d:
                break
            d = os.path.dirname(d)
        if not parent:
            return cur
        cur = parent


def _clang_format_tier(repo, tree, sources, agent, pins,
                       range_expr, gap_accepted):
    """0 pass / advisory-only, 1 findings or failed run."""
    if not sources:
        print("clang-format: no C/C++ sources in range")
        return 0
    covered, uncovered = {}, []
    for path in sources:
        cfg = _config_for(path, tree, FORMAT_CONFIGS, agent)
        if cfg:
            covered.setdefault(cfg, []).append(path)
        else:
            uncovered.append(path)
    if uncovered:
        where = "at the repo root" if agent else \
            "in an ancestor directory"
        names = ", ".join(_display(p) for p in uncovered[:5])
        if len(uncovered) > 5:
            names += f", and {len(uncovered) - 5} more"
        text = (f"clang-format: {len(uncovered)} changed "
                f"C/C++ source(s) have no .clang-format "
                f"{where} ({names}) — formatting SKIPPED "
                "for them, advisory only: the kit never "
                "formats to a style nobody chose. To "
                f"adopt the check, {SEED_REMEDY}.")
        print(text)
        report_item("clang-format", "attention",
                    range_expr, text)
        if not covered:
            # Nothing was checked: the stamp must say
            # skipped, never passed.
            report_skip(
                "clang-format",
                "no .clang-format covers the changed C/C++ "
                "sources — formatting skipped (advisory; "
                "seed remedy in the check output)")
            return 0
    if gap_accepted:
        print("clang-format: SKIPPED — coverage gap "
              "accepted for this push (the advisory tiers "
              "below still ran)")
        return 0
    exe, problem = _tool_at_pin("clang-format", pins)
    if problem:
        print(f"clang-format: {problem} — the format check "
              "CANNOT run: that is a coverage gap, not a "
              "finding and not a pass. Fix: repo-kit "
              "install-tools (installs the pinned wheel), "
              "or disable this check for this repo: "
              "repo-kit checks --off clang-format.")
        return 1
    for cfg in sorted(covered):
        esc = _inherit_escape(repo, tree, cfg)
        if esc:
            print(f"clang-format: {_display(esc)} declares "
                  "BasedOnStyle: InheritParentConfig, but "
                  "no committed ancestor config exists "
                  "above it in this repo — the parent "
                  "style would be searched for outside "
                  "the committed tree, so this tier "
                  "FAILED TO RUN: that is not a finding "
                  "and it is not a pass. Fix: commit the "
                  "parent config in the repo, or give "
                  f"{_display(esc)} a concrete BasedOnStyle "
                  "(inline the settings it inherits).")
            return 1
    findings, errors = [], []
    with tempfile.TemporaryDirectory(
            prefix="repokit-clang-format-") as tmp:
        root = os.path.join(tmp, "tree")
        os.makedirs(root)
        want = [p for group in covered.values() for p in group]
        # Every committed format config, not only the
        # covering ones: an InheritParentConfig chain
        # resolves through ancestor configs, and they must
        # be inside the extraction when it does.
        want += [p for p in sorted(tree)
                 if os.path.basename(p) in FORMAT_CONFIGS]
        bad = _extract(repo, tree, root, want)
        if bad:
            print(f"clang-format: {_display(bad)} is over "
                  "the extraction limit and cannot be "
                  "checked — this tier FAILED TO RUN: that "
                  "is not a finding and it is not a pass.")
            return 1
        for cfg in sorted(covered):
            cmd = [exe, "--dry-run", "--Werror",
                   f"--style=file:{os.path.join(root, cfg)}"]
            cmd += covered[cfg]
            rc, _out, err = _run(cmd, root)
            if rc is None:
                errors.append(f"the analyzer {err}")
                continue
            if rc not in (0, 1):
                errors.append(
                    f"the analyzer exited {rc}: "
                    + " ".join(err.split())[:300])
                continue
            before = len(findings)
            for line in err.splitlines():
                m = _VIOLATION_RX.match(line)
                if m:
                    findings.append((m.group(1),
                                     int(m.group(2)),
                                     int(m.group(3))))
                elif ": error:" in line or \
                        line.startswith("Error "):
                    errors.append(line.strip())
            if rc != 0 and len(findings) == before:
                # A nonzero exit that produced no parseable
                # violation is a failed run, never a clean
                # pass and never a finding: the engine
                # objected to something this driver cannot
                # read (or died silently).
                detail = " ".join(err.split())[:300]
                errors.append(
                    f"the analyzer exited {rc} with no "
                    "parseable violations"
                    + (f": {detail}" if detail else ""))
    if errors:
        print("clang-format: the check could not complete "
              f"({errors[0]}) — this tier FAILED TO RUN: "
              "that is not a finding and it is not a pass. "
              "A config the pinned version cannot parse is "
              "the usual cause; fix the config or the "
              "install (repo-kit install-tools), or "
              "disable this check for this repo: repo-kit "
              "checks --off clang-format.")
        return 1
    findings = sorted(set(findings))
    total = sum(len(g) for g in covered.values())
    if not findings:
        print(f"clang-format: {total} changed C/C++ "
              "source(s) clean at the range tip")
        return 0
    for path, line, col in findings[:MAX_PRINTED]:
        text = (f"clang-format: {_display(path)}:{line}:"
                f"{col}: code should be clang-formatted")
        print(text)
        report_item("clang-format", "failure", range_expr,
                    text)
    if len(findings) > MAX_PRINTED:
        print(f"clang-format: and {len(findings) - MAX_PRINTED} "
              "more violation(s) not printed")
    print(f"clang-format: {len(findings)} formatting "
          f"violation(s) in {total} changed C/C++ "
          "source(s) — this check fails. Fix: run the "
          "pinned clang-format -i on the named files, "
          "re-commit, re-push. (Upgrading the pin is a "
          "whole-tree reformat in a formatting-only commit "
          "plus .git-blame-ignore-revs — never a silent "
          "version drift.)")
    return 1


# ----------------------------------------------------------------
# gersemi (advisory)
# ----------------------------------------------------------------

def _gersemi_definitions(config_text):
    """The definitions paths a .gersemirc names — the
    small YAML subset the file uses in practice (a
    `definitions:` block list, or an inline [a, b] list).
    Anything fancier is the engine's to parse; a missed
    path surfaces as its named error, advisory only."""
    paths = []
    lines = config_text.splitlines()
    for i, line in enumerate(lines):
        m = re.match(r"\s*definitions\s*:\s*(.*)$", line)
        if not m:
            continue
        rest = m.group(1).strip()
        if rest.startswith("["):
            paths += [p.strip().strip("'\"")
                      for p in rest.strip("[]").split(",")
                      if p.strip()]
            continue
        for nxt in lines[i + 1:]:
            item = re.match(r"\s*-\s*(\S.*?)\s*$", nxt)
            if not item:
                break
            paths.append(item.group(1).strip("'\""))
    return paths


def _gersemi_tier(repo, tree, cmake, agent, pins, range_expr):
    """Advisory: always returns 0."""
    if not cmake:
        return 0
    # A repo that chose cmake-format keeps it: named skip.
    # Index the tree's .cmake-format* configs by directory
    # ONCE — rescanning (and re-sorting) the whole tree for
    # every changed CMake file's every ancestor is
    # O(files x depth x tree) on a large repo.
    cmake_format_by_dir = {}
    for cand in sorted(tree):
        if os.path.basename(cand).startswith(
                ".cmake-format"):
            cmake_format_by_dir.setdefault(
                os.path.dirname(cand), []).append(cand)
    for path in cmake:
        for d in _ancestors(path):
            cands = cmake_format_by_dir.get(d)
            if cands:
                print(f"gersemi: SKIPPED (advisory) — "
                      f"{_display(cands[0])} present: this "
                      "repo formats CMake with "
                      "cmake-format, so gersemi does "
                      "not impose a second formatter")
                return 0
    exe, problem = _tool_at_pin("gersemi", pins)
    if problem:
        print(f"gersemi: SKIPPED (advisory) — {problem}; "
              "CMake formatting was not checked. Fix: "
              "repo-kit install-tools.")
        return 0
    groups = {}
    for path in cmake:
        cfg = _config_for(path, tree, (".gersemirc",), agent)
        groups.setdefault(cfg, []).append(path)
    findings, notes = [], []
    with tempfile.TemporaryDirectory(
            prefix="repokit-gersemi-") as tmp:
        root = os.path.join(tmp, "tree")
        os.makedirs(root)
        want = list(cmake)
        for cfg in groups:
            if cfg:
                want.append(cfg)
                data = check_blobs.blob_bytes(repo, tree[cfg])
                if data is None:
                    notes.append(f"{_display(cfg)} is over "
                                 "the extraction limit")
                    continue
                # Definitions resolve relative to the
                # config's directory (verified against
                # gersemi 0.30.0); extract them with it.
                base = os.path.dirname(cfg)
                for rel in _gersemi_definitions(
                        data.decode("utf-8", "replace")):
                    target = os.path.normpath(
                        os.path.join(base, rel))
                    if target in tree:
                        want.append(target)
                    else:
                        notes.append(
                            f"{_display(cfg)} names "
                            f"definitions file "
                            f"{_display(target)}, which is "
                            "not in the tip tree")
        bad = _extract(repo, tree, root, want)
        if bad:
            print(f"gersemi: SKIPPED (advisory) — "
                  f"{_display(bad)} is over the extraction "
                  "limit; CMake formatting was not checked")
            return 0
        empty_cfg = os.path.join(tmp, "empty.gersemirc")
        with open(empty_cfg, "w", encoding="utf-8") as fh:
            fh.write("")
        for cfg in sorted(groups, key=lambda c: c or ""):
            # --config always: without it the engine's
            # discovery walks above the extraction root
            # and could find a config nobody committed.
            cfg_path = os.path.join(root, cfg) if cfg \
                else empty_cfg
            cmd = [exe, "--check", "--config", cfg_path,
                   "--"] + groups[cfg]
            rc, out, err = _run(cmd, root)
            if rc is None:
                notes.append(f"the analyzer {err}")
                continue
            for line in (out + err).splitlines():
                line = line.strip()
                if line.endswith("would be reformatted"):
                    raw = line[:-len(" would be reformatted")]
                    if os.path.isabs(raw):
                        raw = os.path.relpath(raw, root)
                    findings.append(raw.replace(os.sep, "/"))
                elif line:
                    notes.append(line)
            if rc not in (0, 1):
                notes.append(f"the analyzer exited {rc}")
    for note in notes[:5]:
        print(f"gersemi: advisory note — {note}")
    findings = sorted(set(findings))
    if not findings:
        print(f"gersemi: {len(cmake)} changed CMake "
              "file(s) clean (advisory)")
        return 0
    for path in findings[:MAX_PRINTED]:
        text = (f"gersemi: {_display(path)} would be "
                "reformatted (advisory — never blocks; fix "
                "with the pinned gersemi -i if you agree)")
        print(text)
        report_item("clang-format", "attention",
                    range_expr, text)
    print(f"gersemi: {len(findings)} of {len(cmake)} "
          "changed CMake file(s) would be reformatted "
          "(advisory — this does not stop the push)")
    return 0


# ----------------------------------------------------------------
# clang-tidy (advisory, database-gated)
# ----------------------------------------------------------------

_TIDY_RX = re.compile(
    r"^(.+?):(\d+):(\d+): (warning|error): (.*)$")
_PLUGIN_FLAGS = ("-fplugin", "--plugin")


def _sanitize_db(entries):
    """Strip plugin-loading flags and response-file
    arguments from compile commands: the database is a
    build artifact, and a flag that loads a shared library
    must not become code execution inside the gate. A
    response file (@file) is expanded by the engine from
    the working tree, unseen here — plugin flags could
    hide inside it, so the argument goes too (the tier is
    advisory; losing a response file's defines can only
    cost advice). Everything else rides verbatim."""
    out = []
    for entry in entries:
        if not isinstance(entry, dict):
            continue
        entry = dict(entry)
        for key in ("command", "arguments"):
            if key not in entry:
                continue
            if key == "command":
                import shlex
                try:
                    argv = shlex.split(str(entry[key]))
                except ValueError:
                    argv = str(entry[key]).split()
            else:
                argv = [str(a) for a in entry[key]]
            kept, skip = [], 0
            for i, arg in enumerate(argv):
                if skip:
                    skip -= 1
                    continue
                if arg.startswith("@") and len(arg) > 1:
                    # Response file: expanded unseen by
                    # the engine (see docstring).
                    continue
                if arg.startswith(_PLUGIN_FLAGS):
                    continue
                if arg == "-Xclang" and i + 1 < len(argv) \
                        and argv[i + 1] in (
                            "-load", "-add-plugin", "-plugin"):
                    # -Xclang -load, and the plugin path
                    # that follows it (bare, or behind its
                    # own -Xclang) — all of it goes.
                    skip = 1
                    rest = argv[i + 2:]
                    if rest[:1] == ["-Xclang"] \
                            and len(rest) > 1:
                        skip = 3
                    elif rest and not rest[0].startswith("-"):
                        skip = 2
                    continue
                kept.append(arg)
            if key == "command":
                import shlex
                entry[key] = shlex.join(kept)
            else:
                entry[key] = kept
        out.append(entry)
    return out


def _clang_tidy_tier(repo, tree, sources, pins, range_expr):
    """Advisory: always returns 0."""
    if not sources:
        return 0
    if ".clang-tidy" not in tree:
        print("clang-tidy: SKIPPED (advisory) — no root "
              ".clang-tidy committed, so there is no check "
              "set to run; nothing was analysed")
        return 0
    db_dir = None
    for cand in (repo, os.path.join(repo, "build")):
        if os.path.isfile(os.path.join(
                cand, "compile_commands.json")):
            db_dir = cand
            break
    if db_dir is None:
        print("clang-tidy: SKIPPED (advisory) — no "
              "compile_commands.json at the repo root or "
              "in build/, and the kit never generates one "
              "(configuring a build tree is the project's "
              "own machinery); nothing was analysed")
        return 0
    exe, problem = _tool_at_pin("clang-tidy", pins)
    if problem:
        print(f"clang-tidy: SKIPPED (advisory) — {problem}; "
              "nothing was analysed. Fix: repo-kit "
              "install-tools.")
        return 0
    targets = [p for p in sources
               if os.path.isfile(os.path.join(repo, p))]
    if not targets:
        print("clang-tidy: SKIPPED (advisory) — the "
              "changed sources are not in the working "
              "tree the database describes; nothing was "
              "analysed")
        return 0
    findings, notes = [], []
    with tempfile.TemporaryDirectory(
            prefix="repokit-clang-tidy-") as tmp:
        cfg_data = check_blobs.blob_bytes(
            repo, tree[".clang-tidy"])
        if cfg_data is None:
            print("clang-tidy: SKIPPED (advisory) — the "
                  "committed .clang-tidy is over the "
                  "extraction limit; nothing was analysed")
            return 0
        cfg_path = os.path.join(tmp, ".clang-tidy")
        with open(cfg_path, "wb") as fh:
            fh.write(cfg_data)
        try:
            with open(os.path.join(
                    db_dir, "compile_commands.json"),
                    encoding="utf-8") as fh:
                entries = json.load(fh)
            if not isinstance(entries, list):
                raise ValueError("not a JSON list")
        except (OSError, ValueError) as exc:
            print(f"clang-tidy: SKIPPED (advisory) — the "
                  f"compilation database could not be read "
                  f"({exc}); nothing was analysed")
            return 0
        with open(os.path.join(tmp, "compile_commands.json"),
                  "w", encoding="utf-8") as fh:
            json.dump(_sanitize_db(entries), fh)
        cmd = [exe, "-p", tmp, f"--config-file={cfg_path}",
               "--quiet"] + [os.path.join(repo, p)
                             for p in targets]
        rc, out, err = _run(cmd, repo)
        if rc is None:
            print(f"clang-tidy: SKIPPED (advisory) — the "
                  f"analyzer {err}; nothing was analysed")
            return 0
        for line in out.splitlines():
            m = _TIDY_RX.match(line)
            if m:
                raw = m.group(1)
                if os.path.isabs(raw):
                    raw = os.path.relpath(raw, repo)
                findings.append(
                    (raw.replace(os.sep, "/"),
                     int(m.group(2)), int(m.group(3)),
                     m.group(4),
                     " ".join(m.group(5).split())))
        if rc not in (0, 1) and not findings:
            notes.append(
                "the analyzer exited "
                f"{rc}: " + " ".join(err.split())[:300])
    for note in notes[:5]:
        print(f"clang-tidy: advisory note — {note}")
    findings = sorted(set(findings))
    if not findings:
        print(f"clang-tidy: no findings in {len(targets)} "
              "changed C/C++ source(s) (advisory; working-"
              "tree copies against the existing database)")
        return 0
    for path, line, col, level, message in \
            findings[:MAX_PRINTED]:
        text = (f"clang-tidy: {_display(path)}:{line}:"
                f"{col}: {level}: {message} (advisory — "
                "never blocks)")
        print(text)
        report_item("clang-format", "attention",
                    range_expr, text)
    print(f"clang-tidy: {len(findings)} finding(s) in "
          f"{len(targets)} changed C/C++ source(s) "
          "(advisory — this does not stop the push)")
    return 0


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--repo", default=".")
    ap.add_argument("--range", required=True)
    ap.add_argument("--list", action="store_true")
    ap.add_argument("--gap-accepted", action="store_true")
    args = ap.parse_args(argv)
    repo = os.path.abspath(args.repo)
    try:
        tree, sources, cmake = _pick(repo, args.range)
    except check_blobs.RangeFailure as exc:
        print(f"clang-format: {exc} — failing closed",
              file=sys.stderr)
        return 2
    agent = _agent_mode()
    if args.list:
        covered = [p for p in sources
                   if _config_for(p, tree, FORMAT_CONFIGS,
                                  agent)]
        print(len(covered))
        return 0
    pins = _pins()
    rc = _clang_format_tier(repo, tree, sources, agent,
                            pins, args.range,
                            args.gap_accepted)
    _gersemi_tier(repo, tree, cmake, agent, pins, args.range)
    _clang_tidy_tier(repo, tree, sources, pins, args.range)
    return rc


if __name__ == "__main__":
    sys.exit(main())
