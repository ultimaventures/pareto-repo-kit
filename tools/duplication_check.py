#!/usr/bin/env python3
"""Duplication measurement over the range tip's code files
(ns-29 v0.5 build item 3; spike settled under ns-21).

The kit's other tiers check safety and hygiene; this one
MEASURES a quality signal the rest do not: how much of the
code being published is copy-pasted clones of itself. The
analyzer is jscpd (pinned in tools/dependencies.txt; the kit
stays a dispatcher + report per ADR-002 — jscpd tokenizes
and finds the clones, this driver is selection, binding and
presentation).

REPORT-FIRST (the round's settled semantics): findings are
INFORMATION. This tier never fails the push in v0.5, however
much duplication it finds — a push carrying heavy duplication
gets the full report and exits 0. Failing on a threshold is
a future round's decision, taken with real numbers in hand;
the report says so on its face, so a green push is never
mistaken for a clean bill of health. What DOES fail the
check (exit 1) is the tier failing to RUN — the scanner
crashing, timing out, or producing no parseable report:
that is the tool-error class, not a finding, and it follows
the osv tier's fail-closed precedent (a scan that errored
is not a scan that passed). A missing binary is decided by
the wrapper before this engine runs (coverage gap in
personal mode, fail-closed in agent mode — the osv
arrangement).

SCOPE — the range TIP's tree, like the osv tier: the
question at push time is the duplication state of what will
be published, not only of the files this range touched (a
clone pair committed before the tier existed still counts).
The scan set is the tip tree's CODE files, extracted from
BLOBS (check_blobs), never read from the working tree —
uncommitted edits can neither hide a committed clone nor
invent one (the v0.4.8 rule every content tier follows).
"Code files" is decided BEFORE anything is extracted or
the binary is needed (the applicability-first rule), by the
pinned jscpd 5.4.3's own format table (rust/crates/
cpd-tokenizer/src/formats.rs at the pin), restricted to
source-code formats: extensions in CODE_EXTENSIONS, the
conventional names in CODE_FILENAMES, and extension-less
files whose first line is a shebang jscpd itself recognises
(python, node, ruby, bash/sh, perl, php). The table also
tokenizes document and data formats — Markdown, JSON, YAML,
TOML, plain text, spreadsheets — which this tier does NOT
scan in v0.5: their shared lines are not duplication anyone
can refactor away, and a repo of prose must not light up a
code gate. Within the scan set, format detection is
jscpd's own. A file over the extraction limit, or past the
total extraction budget, is counted and reported as not
scanned — never silently dropped. A committed vendored
directory is part of the published tree and is scanned;
the author's remedy is their own .jscpd.json (below), the
--off switch, or not committing it.

CONFIG — jscpd's own .jscpd.json. Verified on the pinned
5.4.3: config discovery is from the process's WORKING
DIRECTORY (a config sitting in a scanned directory is not
picked up from across the filesystem), and an explicit
--config replaces discovery entirely. So: in PERSONAL mode
the tip tree's root .jscpd.json is extracted with the code
and the scan runs with the extraction as its working
directory — the repo author's own settings apply exactly
as they would in their tree. In AGENT mode the repo's
config is never extracted and the scan runs under
--config naming the tooling's own tools/jscpd.json, from
a neutral working directory: the scanned repo does not get
to soften the measurement — the supervisor blesses
settings in the supervisor config (the gitleaks /
osv-scanner arrangement). That file is where per-repo
config would live for a consumer too: a .jscpd.json at
the repo root, jscpd's own format — this tier builds no
config layer of its own.

VERDICTS: clones found → reported, exit 0 (report-first).
No clones → reported clean, exit 0. Code files present but
all below the tool's detection floor → reported as
analyzed-nothing, exit 0. A scan that cannot complete
fails closed (exit 1) with the scanner's own message.

Modes:
  --list   print the number of code files at the range tip
           (the check script decides the missing-binary
           coverage gap from this, BEFORE needing the binary)
  (run)    scan; exit 0 whenever the scan completed (any
           findings), 1 when it could not complete, 2 when
           the range cannot be read.
"""

import argparse
import json
import os
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_blobs  # noqa: E402
from gate_common import GitFailure, range_tip, report_item  # noqa: E402

CONFIG_NAME = ".jscpd.json"
TIMEOUT_S = 600  # jscpd is a local, offline scan; generous
# but finite — a wedged scan fails, never hangs (the
# gate_common rule for external calls).
MAX_CLONE_LINES = 50
MAX_TOTAL_BYTES = 256 * 1024 * 1024  # the extraction budget
# for one tip tree: past it, remaining files are reported
# as not scanned rather than extracted without bound.

# The applicability set (see header): the pinned jscpd
# 5.4.3 format table's extensions for SOURCE-CODE formats.
CODE_EXTENSIONS = {
    "abap", "abnf", "ada", "ado", "agda", "ah2", "ahk",
    "apex", "apl", "applescript", "aql", "as", "asm", "asp",
    "aspx", "astro", "au3", "awk", "b", "bas", "bash",
    "bat", "bats", "bf", "bicep", "bison", "bnf", "bro",
    "c", "c++", "cbl", "cc", "cfc", "cfm", "cginc", "cjs",
    "cl", "clj", "cljc", "cljd", "cljs", "cljx", "cls",
    "cmake", "cmd", "cob", "cobol", "coffee", "comp",
    "containerfile", "cpp", "cppm", "cpy", "cql", "cr",
    "cs", "cshtml", "css", "csx", "cts", "cxx", "cyp",
    "cypher", "d", "dart", "dhall", "do", "dockerfile",
    "dot", "e", "ebnf", "ejs", "el", "elm", "erb", "erl",
    "erlang", "es", "es6", "ex", "exs", "f", "f77", "f90",
    "factor", "feature", "for", "frag", "fs", "fsi", "fsx",
    "ftl", "ftlh", "fx", "fxh", "g4", "gd", "gemspec",
    "geom", "glsl", "go", "gradle", "graphql", "groovy",
    "gss", "gv", "gvy", "h", "h++", "haml", "handlebars",
    "hb", "hbs", "hcl", "hh", "hlsl", "hlsli", "hpp",
    "hrl", "hs", "htm", "html", "hx", "hxml", "hxx",
    "i7x", "icn", "idr", "ijs", "inl", "ino", "io", "iol",
    "ipp", "ixx", "j2", "jade", "java", "jbuilder", "jinja",
    "jinja2", "jl", "jq", "js", "jsp", "jsx", "kql", "ksh",
    "kt", "kts", "ld", "less", "lhs", "liquid", "lisp",
    "ll", "lol", "ls", "lua", "ly", "m", "mak", "make",
    "mata", "matlab", "mel", "mermaid", "miz", "mjs", "mk",
    "ml", "mli", "mll", "mly", "mm", "mmd", "mongodb",
    "monkey", "monkey2", "mts", "n1ql", "n4js", "n4jsd",
    "nas", "nasm", "nginx", "ni", "nim", "nimble", "nims",
    "nix", "nsh", "nsi", "ocaml", "odin", "ol", "opencl",
    "oz", "p", "pas", "pde", "php", "phtml", "pl",
    "plantuml", "plsql", "pm", "podspec", "pp", "pq",
    "pro", "promql", "proto", "ps1", "psd1", "psm1", "pug",
    "puml", "puppet", "pure", "purs", "pxd", "pxi", "py",
    "pyi", "pyx", "q", "qasm", "qs", "r", "rahit", "rake",
    "razor", "rb", "rcall", "rchit", "re", "regex",
    "regexp", "rego", "rei", "res", "rgen", "rhtml",
    "rint", "rip", "rkt", "rmiss", "robot", "rpy", "rq",
    "rs", "ru", "sas", "sass", "sbt", "scala", "scm",
    "scss", "sh", "sh-session", "smali", "smarty", "sol",
    "soy", "sql", "ss", "st", "styl", "stylus", "svelte",
    "swift", "tcl", "tesc", "tese", "tf", "tfvars", "thor",
    "tpl", "tpp", "trigger", "ts", "tsx", "tt2", "twig",
    "typoscript", "uc", "v", "vala", "vapi", "vb", "vba",
    "vbs", "vert", "vhd", "vhdl", "vim", "vtl", "vue",
    "wast", "wat", "wgsl", "wl", "xojo_code", "xojo_menu",
    "xojo_report", "xojo_script", "xojo_toolbar",
    "xojo_window", "xquery", "xsl", "xslt", "xy", "y",
    "yacc", "z80", "zeek", "zig", "zsh",
}
# Conventional names whose format the name itself declares
# (the pinned table's filename entries, minus the pure
# configuration/data names — server confs, .editorconfig,
# Pipfile, go.mod — which follow the extension rule's
# exclusion of data formats).
CODE_FILENAMES = {
    ".bash_aliases", ".bash_logout", ".bash_profile",
    ".bashrc", ".exrc", ".gvimrc", ".profile", ".vimrc",
    ".zlogin", ".zprofile", ".zshenv", ".zshrc",
    "BSDmakefile", "Berksfile", "Brewfile", "CMakeLists.txt",
    "Capfile", "Containerfile", "Dangerfile", "Dockerfile",
    "Emakefile", "Fastfile", "GNUmakefile", "Gemfile",
    "Guardfile", "Jenkinsfile", "Makefile", "PKGBUILD",
    "Podfile", "Rakefile", "Thorfile", "Vagrantfile",
    "_vimrc", "gvimrc", "makefile", "vimrc",
}
_SHEBANG_WORDS = ("python", "node", "ruby", "bash", "/sh",
                  "perl", "php")


def _tooling_root():
    return os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def _agent_mode():
    """Agent mode is on when hooks/enforced.marker exists in
    the tooling checkout — the same test ci_checks and
    repo_checks make, from the file, never from the shell's
    environment."""
    return os.path.exists(os.path.join(
        _tooling_root(), "hooks", "enforced.marker"))


def _ls_tree(repo, tip):
    """{path: blob} for every blob in the tip's tree, from
    one NUL-delimited ls-tree (paths survive exactly:
    surrogateescape end to end, like check_blobs)."""
    try:
        out = subprocess.run(
            ["git", "-C", repo, "ls-tree", "-r", "-z", tip],
            capture_output=True, timeout=120)
    except subprocess.TimeoutExpired:
        raise check_blobs.RangeFailure(
            "git ls-tree timed out after 120s")
    if out.returncode != 0:
        raise check_blobs.RangeFailure(
            "git ls-tree failed: " + out.stderr.decode(
                "utf-8", "replace").strip()[:300])
    entries = {}
    for record in out.stdout.split(b"\x00"):
        if not record or b"\t" not in record:
            continue
        meta, _, raw_path = record.partition(b"\t")
        parts = meta.split(b" ")
        if len(parts) < 3 or parts[1] != b"blob":
            continue
        path = raw_path.decode("utf-8", "surrogateescape")
        entries[path] = parts[2].decode("ascii")
    return entries


def _blob_head(repo, blob, limit=512):
    """The first bytes of a blob, read from a stream that is
    closed after the head — a shebang probe must not pull a
    whole large blob through memory to classify it."""
    try:
        proc = subprocess.Popen(
            ["git", "-C", repo, "cat-file", "blob", blob],
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL)
    except OSError:
        return b""
    try:
        return proc.stdout.read(limit) or b""
    except OSError:
        return b""
    finally:
        try:
            proc.stdout.close()
        except OSError:
            pass
        proc.terminate()
        try:
            proc.wait(timeout=10)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()


def _shebang_is_code(head):
    """jscpd's own shebang table (the pinned formats.rs):
    a #! line naming python, node, ruby, bash/sh, perl or
    php. The line must BE a shebang — the tool's contains
    test on an arbitrary first line would call a .gitignore
    comment code."""
    if not head.startswith(b"#!"):
        return False
    line = head.split(b"\n", 1)[0].decode("utf-8", "replace")
    return any(word in line for word in _SHEBANG_WORDS)


def _is_code_file(repo, path, blob):
    base = os.path.basename(path)
    if base in CODE_FILENAMES:
        return True
    ext = os.path.splitext(base)[1].lstrip(".").lower()
    if ext:
        return ext in CODE_EXTENSIONS
    return _shebang_is_code(_blob_head(repo, blob))


def _pick_code_files(repo, range_expr):
    """The range tip's code files: (tip, tree, [{path, blob}]
    sorted by path). Raises RangeFailure when the range
    cannot be read."""
    try:
        tip = range_tip(repo, range_expr)
    except GitFailure as exc:
        raise check_blobs.RangeFailure(str(exc))
    if not tip:
        raise check_blobs.RangeFailure(
            f"range {range_expr!r}: the tip does not resolve "
            "to a commit in this repo")
    tree = _ls_tree(repo, tip)
    picked = [{"path": path, "blob": tree[path]}
              for path in sorted(tree)
              if _is_code_file(repo, path, tree[path])]
    return tip, tree, picked


def _display(path):
    """A path for printing: undecodable bytes replaced, never
    a crash (the manifest idiom from check_blobs)."""
    return path.encode("utf-8", "surrogateescape").decode(
        "utf-8", "replace")


def _fail_scan(reason, stderr_text=""):
    print(f"duplication: {reason} — the duplication scan "
          "could not complete, so this tier FAILED TO RUN: "
          "that is not a finding and it is not a pass. "
          "Report-first covers what the scanner FINDS, not "
          "whether it ran. Fix the scanner install (jscpd "
          "5.4.3, tools/dependencies.txt), or disable this "
          "check for this repo: repo-kit checks --off "
          "duplication.")
    tail = (stderr_text or "").strip().splitlines()[-10:]
    for line in tail:
        print(f"    {line}")
    return 1


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--repo", default=".")
    ap.add_argument("--range", required=True)
    ap.add_argument("--list", action="store_true")
    args = ap.parse_args(argv)
    repo = os.path.abspath(args.repo)
    try:
        tip, tree, picked = _pick_code_files(repo, args.range)
    except check_blobs.RangeFailure as exc:
        print(f"duplication: {exc} — failing closed",
              file=sys.stderr)
        return 2
    if args.list:
        print(len(picked))
        return 0
    if not picked:
        print("duplication: no code files at the range tip")
        return 0
    agent = _agent_mode()
    with tempfile.TemporaryDirectory(
            prefix="repokit-jscpd-") as tmp:
        root = os.path.join(tmp, "tree")
        os.makedirs(root)
        total = 0
        skipped = 0
        extracted = 0
        for entry in picked:
            data = check_blobs.blob_bytes(repo, entry["blob"])
            if data is None or total + len(data) \
                    > MAX_TOTAL_BYTES:
                skipped += 1
                continue
            total += len(data)
            dest = os.path.join(root, entry["path"])
            os.makedirs(os.path.dirname(dest), exist_ok=True)
            with open(dest, "wb") as fh:
                fh.write(data)
            extracted += 1
        if not agent and CONFIG_NAME in tree:
            # Personal mode: the author's own config, from
            # the committed tree, discovered by the scan
            # because the extraction is its working directory
            # (see header). Over-limit it cannot be a config
            # anyone wrote; blob_bytes returning None drops
            # it, and the scan runs on the tool's defaults.
            cfg_data = check_blobs.blob_bytes(
                repo, tree[CONFIG_NAME])
            if cfg_data is not None:
                with open(os.path.join(root, CONFIG_NAME),
                          "wb") as fh:
                    fh.write(cfg_data)
        out_dir = os.path.join(tmp, "report")
        cmd = ["jscpd", root, "--reporters", "json",
               "--output", out_dir, "--no-colors"]
        cwd = root
        if agent:
            cmd += ["--config", os.path.join(
                _tooling_root(), "tools", "jscpd.json")]
            cwd = os.path.join(tmp, "neutral")
            os.makedirs(cwd)
        try:
            proc = subprocess.run(
                cmd, capture_output=True, text=True,
                encoding="utf-8", errors="replace",
                timeout=TIMEOUT_S, cwd=cwd)
        except subprocess.TimeoutExpired:
            return _fail_scan(
                f"the scan timed out after {TIMEOUT_S}s")
        except OSError as exc:
            return _fail_scan(
                f"the scanner could not be run ({exc})")
        if proc.returncode != 0:
            return _fail_scan(
                f"the scanner exited {proc.returncode} "
                "without completing the scan", proc.stderr)
        report_path = os.path.join(
            out_dir, "jscpd-report.json")
        doc = None
        try:
            with open(report_path, encoding="utf-8") as fh:
                doc = json.load(fh)
        except (OSError, ValueError):
            doc = None
        if doc is None or "statistics" not in doc:
            return _fail_scan(
                "the scanner exited 0 but its report could "
                "not be read", proc.stderr)
        stats = (doc.get("statistics") or {}).get(
            "total") or {}
        sources = stats.get("sources") or 0
        note = ""
        if skipped:
            note = (f"duplication: {skipped} code file(s) "
                    "were over the extraction limit and were "
                    "NOT scanned\n")
        if sources == 0:
            print(note + "duplication: jscpd analyzed no "
                  f"files — the {extracted} code file(s) at "
                  "the range tip are all below the tool's "
                  "detection floor (report-only tier)")
            return 0
        clones = doc.get("duplicates") or []
        rows = []
        for clone in clones:
            first = clone.get("firstFile") or {}
            second = clone.get("secondFile") or {}
            rows.append((
                first.get("name") or "?",
                first.get("start") or 0, first.get("end") or 0,
                second.get("name") or "?",
                second.get("start") or 0,
                second.get("end") or 0,
                clone.get("lines") or 0,
                clone.get("tokens") or 0))
        rows.sort()
        shown = rows[:MAX_CLONE_LINES]
        lines = []
        for name_a, start_a, end_a, name_b, start_b, end_b, \
                nlines, ntokens in shown:
            line = (
                f"duplication: {_display(name_a)}:"
                f"{start_a}-{end_a} duplicates "
                f"{_display(name_b)}:{start_b}-{end_b} "
                f"({nlines} lines, {ntokens} tokens)")
            lines.append(line)
            report_item("duplication", "attention",
                        args.range, line)
        if len(rows) > len(shown):
            lines.append(
                f"duplication: … and {len(rows) - len(shown)} "
                "more clone(s) (run jscpd on the repo for "
                "the full list)")
        dup_lines = stats.get("duplicatedLines") or 0
        total_lines = stats.get("lines") or 0
        pct = stats.get("percentage") or 0.0
        dup_tokens = stats.get("duplicatedTokens") or 0
        if note:
            lines.append(note.rstrip("\n"))
        if rows:
            lines.append(
                f"duplication: {len(rows)} clone(s) — "
                f"{dup_lines} duplicated line(s) of "
                f"{total_lines} scanned ({pct:.1f}%), "
                f"{dup_tokens} duplicated token(s), across "
                f"{sources} file(s) at the range tip. "
                "Report-only in v0.5: findings are "
                "information — this check does not stop "
                "the push.")
        else:
            lines.append(
                "duplication: no duplicated code found — "
                f"scanned {sources} code file(s), "
                f"{total_lines} lines at the range tip "
                "(report-only tier)")
        print("\n".join(lines))
        return 0


if __name__ == "__main__":
    sys.exit(main())
