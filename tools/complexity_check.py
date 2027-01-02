#!/usr/bin/env python3
"""Complexity + coverage attention report over the functions
a range touches (ns-21 as resolved; ns-29 v0.5 build item 4).

The kit's other tiers check safety, hygiene and dependency
state; this one MEASURES a quality signal: which functions
this change touched are both complex and under-tested — the
ones a reviewer (human or agent) should look at first. The
analyzers are established tools, per ADR-002: complexity
comes from Lizard (pinned in tools/dependencies.txt), which
reports per-function cyclomatic complexity (CCN) and line
ranges for ~35 languages; coverage comes from the project's
OWN existing coverage report. The kit builds only the join
glue — the same class as its gitleaks output parsing.

ns-21's resolution, which this tier implements exactly: the
two ingredients are reported SEPARATELY, as an attention
list — touched functions with CCN over the threshold AND
under half their lines covered, worst first. NO composite
score (no CRAP number) is computed anywhere: the metric was
never empirically validated, its threshold was a
self-described starting point, and a single number invites
gaming. The thresholds here are Lizard's own default warning
threshold (CCN > 15) and a plain under-half-covered line;
both are stated on the report's face.

SCOPE — the functions in files the range CHANGED, measured
by Lizard on the range tip's committed BLOBS (extracted via
check_blobs, never read from the working tree — the v0.4.8
rule every content tier follows). "Touched" is ns-21's join
key: the function's line range (at the tip) intersects the
range's ADDED lines, taken from a -U0 diff of the range in
tip coordinates. Name-matching across tools is the known
fiddly part, so file + line range is the only join key.

COVERAGE — parsed from the project's existing report in the
WORKING TREE: LCOV (lcov.info / *.lcov), JaCoCo XML
(jacoco*.xml), Istanbul (coverage-final.json), or a Go cover
profile (coverage.out / cover.out / *.coverprofile), found
by a bounded walk and merged as a UNION into
file -> {line: hits} (a line covered in any report counts
covered; hits merge by max). This is the kit's ONE
working-tree input, and the exception is deliberate and
stated: a coverage report exists only in the working tree
(it is the output of the project's own test run, not a
committed artifact the gate could grade), and the tier is
REPORT-FIRST, so a fabricated report can only ever soften
an advisory list, never pass a gate. The report NAMES every
report file it consumed, so the provenance of its numbers is
on its face — the agent-enforced inventory carries the same
statement. A function whose file has NO coverage entry is
UNKNOWN, not zero: it is gap-counted and never placed on
the attention list. No coverage data anywhere is the loud
gap line — still exit 0, never a fabricated zero.

VERDICTS (the duplication precedent): findings are
INFORMATION — the report renders and exits 0 however the
numbers land; report-first covers what the tier FINDS. What
fails the check (exit 1) is the tier failing to RUN — Lizard
erroring or producing unparseable output: a measurement
that did not happen is not a measurement that passed. A
missing Lizard is decided by the wrapper before this engine
runs (coverage gap in personal mode, fail-closed in agent
mode — the osv / duplication arrangement).

Modes:
  --list   print the number of changed code files in the
           range (the check script decides the
           missing-binary coverage gap from this, BEFORE
           needing the binary)
  (run)    measure and report; exit 0 whenever the report
           rendered (any findings), 1 when the tier could
           not run, 2 when the range cannot be read.
"""

import argparse
import csv
import io
import json
import os
import re
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_blobs  # noqa: E402
from gate_common import GitFailure, effective_range, empty_tree, \
    range_tip, report_item  # noqa: E402

CCN_THRESHOLD = 15  # Lizard's own default warning threshold:
# a function ATTENDS when its CCN is over this.
LOW_COVERAGE = 0.5  # ...and under half its lines are covered.
TIMEOUT_S = 600  # Lizard is a local, offline scan; generous
# but finite — a wedged scan fails, never hangs (the
# gate_common rule for external calls).
MAX_ATTENTION_ROWS = 50
MAX_WALK_DEPTH = 4  # the coverage-report search stays near
# the repo root, where coverage tools write their reports.

# The applicability set: extensions of the languages the
# pinned Lizard reads (its documented language list). The
# engine defers to Lizard for the final word — a file in the
# set that Lizard cannot parse simply yields no functions —
# but the set decides applicability BEFORE the binary is
# needed, so a docs-only push never hears about the analyzer
# (the duplication tier's applicability-first rule).
CODE_EXTENSIONS = {
    "ada", "adb", "ads", "bas", "c", "cc", "clj", "cljs",
    "cpp", "cs", "cxx", "c++", "d", "dart", "erl", "ex",
    "exs", "f", "f90", "f95", "gd", "go", "groovy", "h",
    "hh", "hpp", "hxx", "hs", "java", "jl", "js", "jsx",
    "kt", "kts", "lua", "m", "mm", "nim", "pas", "php",
    "pl", "pm", "ps1", "py", "pyi", "r", "rb", "rs",
    "scala", "sh", "bash", "zsh", "sol", "swift", "ts",
    "tsx", "vue", "zig",
}
_SHEBANG_WORDS = ("python", "node", "ruby", "bash", "/sh",
                  "perl", "php")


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
    whole large blob through memory to classify it. (The
    duplication engine's probe, reused for the same job.)"""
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
    if not head.startswith(b"#!"):
        return False
    line = head.split(b"\n", 1)[0].decode("utf-8", "replace")
    return any(word in line for word in _SHEBANG_WORDS)


def _is_code_file(repo, path, blob):
    ext = os.path.splitext(os.path.basename(path))[1] \
        .lstrip(".").lower()
    if ext:
        return ext in CODE_EXTENSIONS
    return _shebang_is_code(_blob_head(repo, blob))


_HUNK = re.compile(rb"^@@ -\d+(?:,\d+)? \+(\d+)(?:,(\d+))? @@")


def _unquote_git_path(raw):
    """Decode a path from a diff header line: git C-quotes
    paths with special bytes ("..." with octal escapes);
    anything else is literal. Returns the path as text
    (surrogateescape), or None for /dev/null."""
    if raw.startswith(b'"') and raw.endswith(b'"') \
            and len(raw) >= 2:
        body = raw[1:-1]
        out = bytearray()
        i = 0
        while i < len(body):
            byte = body[i]
            if byte == 0x5C and i + 1 < len(body):  # backslash
                nxt = body[i + 1]
                if 0x30 <= nxt <= 0x37:  # octal, up to 3 digits
                    j = i + 1
                    val = 0
                    while j < len(body) and j < i + 4 \
                            and 0x30 <= body[j] <= 0x37:
                        val = val * 8 + (body[j] - 0x30)
                        j += 1
                    out.append(val)
                    i = j
                    continue
                out.append(nxt)
                i += 2
                continue
            out.append(byte)
            i += 1
        raw = bytes(out)
    path = raw.decode("utf-8", "surrogateescape")
    if path == "/dev/null":
        return None
    if path.startswith("b/"):
        path = path[2:]
    return path


def _range_diff_args(repo, range_expr):
    """(tip, diff_args): the range tip and the git-diff
    arguments that diff the range against its base. Raises
    RangeFailure when the range cannot be read.

    The diff base depends on the range's shape: an A..B
    range diffs as written (gate_common validates it first);
    a rev-list expression ("<tip> --not <bounds>") diffs
    from the merge-base of the tip and its boundaries — the
    same "what this push adds" question in tip coordinates;
    a bare tip diffs against the empty tree (its whole
    history is the change)."""
    try:
        tip = range_tip(repo, range_expr)
    except GitFailure as exc:
        raise check_blobs.RangeFailure(str(exc))
    if not tip:
        raise check_blobs.RangeFailure(
            f"range {range_expr!r}: the tip does not resolve "
            "to a commit in this repo")
    try:
        effective = effective_range(repo, range_expr)
    except GitFailure as exc:
        raise check_blobs.RangeFailure(str(exc))
    if " --not " in effective:
        _, _, bounds = effective.partition(" --not ")
        cmd_args = []
        try:
            out = subprocess.run(
                ["git", "-C", repo, "merge-base", tip]
                + bounds.split(),
                capture_output=True, timeout=120)
        except subprocess.TimeoutExpired:
            raise check_blobs.RangeFailure(
                "git merge-base timed out after 120s")
        if out.returncode != 0 or not out.stdout.strip():
            raise check_blobs.RangeFailure(
                f"range {range_expr!r}: no merge-base of the "
                "tip and its boundaries — cannot derive the "
                "range's added lines")
        cmd_args = [out.stdout.decode("ascii").strip(), tip]
    elif ".." in effective:
        cmd_args = [effective]
    else:
        cmd_args = [empty_tree(repo), tip]
    return tip, cmd_args


def _range_changes(repo, range_expr):
    """(tip, tree, {path: [(start, end)]}): the range tip,
    its tree, and each changed file's ADDED line intervals
    in TIP coordinates, from a -U0 diff of the range. Raises
    RangeFailure when the range cannot be read."""
    tip, cmd_args = _range_diff_args(repo, range_expr)
    try:
        diff = subprocess.run(
            ["git", "-C", repo, "diff", "-U0", "--no-color"]
            + cmd_args, capture_output=True, timeout=300)
    except subprocess.TimeoutExpired:
        raise check_blobs.RangeFailure(
            "git diff timed out after 300s")
    if diff.returncode != 0:
        raise check_blobs.RangeFailure(
            "git diff failed: " + diff.stderr.decode(
                "utf-8", "replace").strip()[:300])
    added = {}
    current = None
    for raw in diff.stdout.split(b"\n"):
        if raw.startswith(b"+++ "):
            current = _unquote_git_path(raw[4:].strip())
            continue
        match = _HUNK.match(raw)
        if match and current is not None:
            start = int(match.group(1))
            count = int(match.group(2)) \
                if match.group(2) is not None else 1
            if count > 0:
                added.setdefault(current, []).append(
                    (start, start + count - 1))
    tree = _ls_tree(repo, tip)
    # A file added and deleted again inside the range has
    # added lines but no tip blob — nothing to measure.
    added = {path: ivals for path, ivals in added.items()
             if path in tree}
    return tip, tree, added


def _range_changed_paths(repo, range_expr):
    """(tip, tree, [paths]): the range's changed paths that
    still exist at the tip, sorted. Raises RangeFailure
    when the range cannot be read.

    This is the enumeration for checks that grade a changed
    file WHOLE (clang-format): the added-line intervals
    above miss a deletion-only edit (no added lines), a pure
    rename (no hunks at all), and a file carrying a -diff /
    binary attribute (git suppresses its text diff), so a
    check keyed on intervals silently skips exactly the
    files an attribute or a rename can hide. --name-only is
    independent of text-diff attributes; --no-renames makes
    a rename an add of the new path (the deleted old path
    falls out against the tip tree, as does every deletion);
    --no-ext-diff/--no-textconv keep external drivers out of
    the enumeration entirely."""
    tip, cmd_args = _range_diff_args(repo, range_expr)
    try:
        diff = subprocess.run(
            ["git", "-C", repo, "diff", "--name-only", "-z",
             "--no-renames", "--no-ext-diff", "--no-textconv",
             "--no-color"] + cmd_args,
            capture_output=True, timeout=300)
    except subprocess.TimeoutExpired:
        raise check_blobs.RangeFailure(
            "git diff timed out after 300s")
    if diff.returncode != 0:
        raise check_blobs.RangeFailure(
            "git diff failed: " + diff.stderr.decode(
                "utf-8", "replace").strip()[:300])
    tree = _ls_tree(repo, tip)
    paths = [raw.decode("utf-8", "surrogateescape")
             for raw in diff.stdout.split(b"\x00") if raw]
    return tip, tree, sorted({p for p in paths if p in tree})


def _pick_changed_code_files(repo, range_expr):
    """(tip, tree, added, [paths]): the range's changed CODE
    files (the applicability set), sorted. Raises
    RangeFailure when the range cannot be read."""
    tip, tree, added = _range_changes(repo, range_expr)
    picked = [path for path in sorted(added)
              if _is_code_file(repo, path, tree[path])]
    return tip, tree, added, picked


def _display(path):
    """A path for printing: undecodable bytes replaced, never
    a crash (the manifest idiom from check_blobs)."""
    return path.encode("utf-8", "surrogateescape").decode(
        "utf-8", "replace")


# ----------------------------------------------------------------
# Coverage: discovery + the four parsers. Each parser returns
# {raw_path: {line: hits}} in ITS OWN path vocabulary; the
# resolver below binds those to the range's changed files.
# ----------------------------------------------------------------

def _coverage_format(name):
    if name == "lcov.info" or name.endswith(".lcov"):
        return "LCOV"
    if name == "coverage-final.json":
        return "Istanbul"
    if name == "jacoco.xml" or (name.startswith("jacoco")
                                and name.endswith(".xml")):
        return "JaCoCo"
    if name in ("coverage.out", "cover.out") \
            or name.endswith(".coverprofile"):
        return "Go cover"
    return None


def _discover_coverage(repo):
    """[(relpath, format, abspath)]: the coverage reports in
    the repo's working tree, by the bounded walk. .git and
    dependency vendoring are never descended into; the walk
    stays near the root, where coverage tools write."""
    found = []
    for dirpath, dirnames, filenames in os.walk(repo):
        rel_dir = os.path.relpath(dirpath, repo)
        depth = 0 if rel_dir == "." else \
            rel_dir.count(os.sep) + 1
        dirnames[:] = sorted(
            d for d in dirnames
            if d not in (".git", "node_modules", "__pycache__")
            and depth < MAX_WALK_DEPTH)
        if depth > MAX_WALK_DEPTH:
            continue
        for name in sorted(filenames):
            fmt = _coverage_format(name)
            if fmt:
                rel = name if rel_dir == "." else os.path.join(
                    rel_dir, name)
                found.append((rel.replace(os.sep, "/"), fmt,
                              os.path.join(dirpath, name)))
    return sorted(found)


def _parse_lcov(text):
    out = {}
    current = None
    for line in text.splitlines():
        if line.startswith("SF:"):
            current = out.setdefault(line[3:].strip(), {})
        elif line.startswith("DA:") and current is not None:
            parts = line[3:].split(",")
            try:
                lineno, hits = int(parts[0]), int(parts[1])
            except (ValueError, IndexError):
                continue
            if hits > current.get(lineno, -1):
                current[lineno] = hits
        elif line.startswith("end_of_record"):
            current = None
    return out


def _parse_jacoco(text):
    root = ET.fromstring(text)
    out = {}
    for package in root.iter("package"):
        pkg = package.get("name") or ""
        for source in package.findall("sourcefile"):
            name = source.get("name") or ""
            path = f"{pkg}/{name}" if pkg else name
            lines = out.setdefault(path, {})
            for entry in source.findall("line"):
                try:
                    lineno = int(entry.get("nr"))
                    hits = int(entry.get("ci") or 0) \
                        + int(entry.get("cb") or 0)
                except (TypeError, ValueError):
                    continue
                if hits > lines.get(lineno, -1):
                    lines[lineno] = hits
    return out


def _parse_istanbul(text):
    doc = json.loads(text)
    out = {}
    if not isinstance(doc, dict):
        return out
    for key, entry in doc.items():
        if not isinstance(entry, dict):
            continue
        path = entry.get("path") or key
        lines = out.setdefault(path, {})
        if isinstance(entry.get("l"), dict):
            for lineno, hits in entry["l"].items():
                try:
                    lineno, hits = int(lineno), int(hits)
                except (TypeError, ValueError):
                    continue
                if hits > lines.get(lineno, -1):
                    lines[lineno] = hits
            continue
        statements = entry.get("statementMap") or {}
        counts = entry.get("s") or {}
        for sid, loc in statements.items():
            start = (loc or {}).get("start") or {}
            lineno = start.get("line")
            hits = counts.get(sid)
            if lineno is None or hits is None:
                continue
            if hits > lines.get(lineno, -1):
                lines[lineno] = hits
    return out


_GO_BLOCK = re.compile(
    r"^(.+):(\d+)\.\d+,(\d+)\.\d+ \d+ (\d+)$")


def _parse_go_cover(text):
    out = {}
    for line in text.splitlines():
        match = _GO_BLOCK.match(line.strip())
        if not match:
            continue
        path = match.group(1)
        start, end = int(match.group(2)), int(match.group(3))
        count = int(match.group(4))
        lines = out.setdefault(path, {})
        for lineno in range(start, end + 1):
            if count > lines.get(lineno, -1):
                lines[lineno] = count
    return out


_PARSERS = {"LCOV": _parse_lcov, "JaCoCo": _parse_jacoco,
            "Istanbul": _parse_istanbul, "Go cover": _parse_go_cover}


def _resolve_coverage(repo, reports, changed):
    """Bind every report's path vocabulary to the changed
    files and merge as a union: {changed_path: {line: hits}}.

    A report path binds to a changed file when it IS the
    file's repo-relative path, when an absolute path resolves
    to it, when it is relative to the report's own directory,
    or when it is an unambiguous path suffix of the file (or
    the file of it) — JaCoCo's package-relative names and Go
    module paths both need the suffix rule. An ambiguous
    suffix binds nothing: an unbound file stays UNKNOWN
    rather than borrowing another file's numbers."""
    merged = {}
    for rel, fmt, abspath in reports:
        try:
            with open(abspath, encoding="utf-8",
                      errors="replace") as fh:
                parsed = _PARSERS[fmt](fh.read())
        except (OSError, ValueError, ET.ParseError):
            print(f"complexity: coverage report {_display(rel)} "
                  f"could not be parsed as {fmt} — ignored")
            continue
        report_dir = os.path.dirname(rel)
        for raw_path in sorted(parsed):
            lines = parsed[raw_path]
            candidates = []
            norm = raw_path.replace("\\", "/")
            if os.path.isabs(raw_path):
                rel_to_repo = os.path.relpath(raw_path, repo) \
                    .replace(os.sep, "/")
                if rel_to_repo in changed:
                    candidates.append(rel_to_repo)
            if norm in changed:
                candidates.append(norm)
            if report_dir:
                joined = os.path.normpath(os.path.join(
                    report_dir, norm)).replace(os.sep, "/")
                if joined in changed:
                    candidates.append(joined)
            if not candidates:
                suffix = [path for path in changed
                          if norm.endswith("/" + path)
                          or path.endswith("/" + norm)]
                if len(suffix) == 1:
                    candidates = suffix
            for target in dict.fromkeys(candidates):
                dest = merged.setdefault(target, {})
                for lineno, hits in lines.items():
                    if hits > dest.get(lineno, -1):
                        dest[lineno] = hits
    return merged


def _fail_run(reason, stderr_text=""):
    print(f"complexity: {reason} — the complexity scan could "
          "not complete, so this tier FAILED TO RUN: that is "
          "not a finding and it is not a pass. Report-first "
          "covers what the analyzer FINDS, not whether it "
          "ran. Fix the analyzer install (lizard 1.26.1, "
          "tools/dependencies.txt), or disable this check "
          "for this repo: repo-kit checks --off complexity.")
    tail = (stderr_text or "").strip().splitlines()[-10:]
    for line in tail:
        print(f"    {line}")
    return 1


def _run_lizard(root, relpaths):
    """[(file, name, start, end, ccn)] from Lizard's CSV over
    the extracted files, or None (with the failure already
    reported) when the analyzer could not run or its output
    could not be read."""
    cmd = ["lizard", "--csv"] + relpaths
    try:
        proc = subprocess.run(
            cmd, capture_output=True, text=True,
            encoding="utf-8", errors="replace",
            timeout=TIMEOUT_S, cwd=root)
    except subprocess.TimeoutExpired:
        return None, _fail_run(
            f"the analyzer timed out after {TIMEOUT_S}s")
    except OSError as exc:
        return None, _fail_run(
            f"the analyzer could not be run ({exc})")
    if proc.returncode != 0:
        return None, _fail_run(
            f"the analyzer exited {proc.returncode} without "
            "completing the scan", proc.stderr)
    rows = []
    try:
        for fields in csv.reader(io.StringIO(proc.stdout)):
            if not fields:
                continue
            if len(fields) < 11:
                raise ValueError("short row")
            rows.append((fields[6],
                         fields[8] or fields[7],
                         int(fields[9]), int(fields[10]),
                         int(fields[1])))
    except (ValueError, IndexError):
        return None, _fail_run(
            "the analyzer exited 0 but its report could not "
            "be read", proc.stderr)
    return rows, 0


def _touched(intervals, start, end):
    return any(not (stop < start or begin > end)
               for begin, stop in intervals)


def _added_lines(intervals):
    lines = set()
    for begin, stop in intervals:
        lines.update(range(begin, stop + 1))
    return lines


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--repo", default=".")
    ap.add_argument("--range", required=True)
    ap.add_argument("--list", action="store_true")
    args = ap.parse_args(argv)
    repo = os.path.abspath(args.repo)
    try:
        _tip, tree, added, picked = _pick_changed_code_files(
            repo, args.range)
    except check_blobs.RangeFailure as exc:
        print(f"complexity: {exc} — failing closed",
              file=sys.stderr)
        return 2
    if args.list:
        print(len(picked))
        return 0
    if not picked:
        print("complexity: no changed code files in range")
        return 0

    reports = _discover_coverage(repo)
    coverage = _resolve_coverage(repo, reports, set(picked)) \
        if reports else {}

    with tempfile.TemporaryDirectory(
            prefix="repokit-complexity-") as tmp:
        root = os.path.join(tmp, "tree")
        os.makedirs(root)
        skipped = 0
        measured = []
        for path in picked:
            data = check_blobs.blob_bytes(repo, tree[path])
            if data is None:
                skipped += 1
                continue
            dest = os.path.join(root, path)
            os.makedirs(os.path.dirname(dest), exist_ok=True)
            with open(dest, "wb") as fh:
                fh.write(data)
            measured.append(path)
        functions = []
        if measured:
            rows, rc = _run_lizard(root, measured)
            if rows is None:
                return rc
            functions = rows

    out = []
    if skipped:
        out.append(
            f"complexity: {skipped} changed file(s) were "
            "over the extraction limit and were NOT measured")
    if reports:
        named = ", ".join(
            f"{_display(rel)} ({fmt})"
            for rel, fmt, _ in reports)
        out.append(
            f"complexity: coverage data: {named} — read "
            "from the working tree (the project's own "
            "report; this tier's one working-tree input)")
    else:
        out.append(
            "complexity: NO COVERAGE DATA — no coverage "
            "report found in the working tree (looked for "
            "LCOV lcov.info, JaCoCo jacoco.xml, Istanbul "
            "coverage-final.json, a Go cover profile): the "
            "coverage join did not happen, so NO coverage "
            "figure is reported for any function — an "
            "unmeasured function is unknown, never a zero. "
            "Run your project's coverage tool to get the "
            "join, or disable this check: repo-kit checks "
            "--off complexity.")

    by_file = {}
    for path, name, start, end, ccn in functions:
        by_file.setdefault(path, []).append(
            (name, start, end, ccn))
    touched_count = 0
    attention = []
    unknown_hot = []
    for path in picked:
        intervals = added[path]
        for name, start, end, ccn in by_file.get(path, []):
            if not _touched(intervals, start, end):
                continue
            touched_count += 1
            if ccn <= CCN_THRESHOLD:
                continue
            line_map = coverage.get(path)
            total = covered = 0
            if line_map:
                for lineno in range(start, end + 1):
                    if lineno in line_map:
                        total += 1
                        if line_map[lineno] > 0:
                            covered += 1
            if not total:
                unknown_hot.append((path, name, start, end,
                                    ccn))
            elif covered / total < LOW_COVERAGE:
                attention.append((path, name, start, end, ccn,
                                  covered, total))
    attention.sort(key=lambda row: (-row[4], row[0], row[2]))

    if reports:
        if attention:
            out.append(
                "complexity: attention — functions this "
                f"change touched with CCN over {CCN_THRESHOLD} "
                "and under 50% of their lines covered, worst "
                "first:")
            shown = attention[:MAX_ATTENTION_ROWS]
            for path, name, start, end, ccn, covered, total \
                    in shown:
                pct = round(100 * covered / total)
                line = (
                    f"complexity: attention: "
                    f"{_display(path)}:{start}-{end} "
                    f"{_display(name)} — CCN {ccn}, coverage "
                    f"{pct}% ({covered} of {total} lines)")
                out.append(line)
                report_item("complexity", "attention",
                            args.range, line)
            if len(attention) > len(shown):
                out.append(
                    f"complexity: … and "
                    f"{len(attention) - len(shown)} more on "
                    "the attention list (run lizard with your "
                    "coverage report for the full list)")
        else:
            out.append(
                "complexity: attention: no touched function "
                f"is both over CCN {CCN_THRESHOLD} and under "
                "50% covered")
        if unknown_hot:
            names = ", ".join(
                f"{_display(p)}:{_display(n)}"
                for p, n, _, _, _ in unknown_hot[:5])
            more = "" if len(unknown_hot) <= 5 else \
                f" (and {len(unknown_hot) - 5} more)"
            out.append(
                f"complexity: {len(unknown_hot)} touched "
                f"function(s) over CCN {CCN_THRESHOLD} have "
                f"NO coverage data — coverage unknown (not "
                f"zero), so they are not on the attention "
                f"list: {names}{more}")

    # The diff-cover leg: of the lines this range added, how
    # many does the coverage report show as hit?
    agg_covered = agg_total = 0
    files_with_data = 0
    for path in picked:
        added_lines = _added_lines(added[path])
        line_map = coverage.get(path)
        if line_map is None:
            out.append(
                f"complexity: diff-cover: {_display(path)}: "
                f"no coverage data — {len(added_lines)} added "
                "line(s) unmeasured")
            continue
        files_with_data += 1
        with_data = [ln for ln in added_lines if ln in line_map]
        covered = sum(1 for ln in with_data
                      if line_map[ln] > 0)
        agg_covered += covered
        agg_total += len(with_data)
        note = ""
        if len(with_data) < len(added_lines):
            note = (f" (the report has no data for the other "
                    f"{len(added_lines) - len(with_data)})")
        out.append(
            f"complexity: diff-cover: {_display(path)}: "
            f"{covered} of {len(with_data)} added lines "
            f"covered{note}")
    if files_with_data:
        no_data = len(picked) - files_with_data
        out.append(
            f"complexity: diff-cover: {agg_covered} of "
            f"{agg_total} added lines covered across "
            f"{files_with_data} changed file(s) with coverage "
            f"data" + (f" ({no_data} changed file(s) had "
                       "none)" if no_data else ""))

    out.append(
        f"complexity: measured {len(functions)} function(s) "
        f"in {len(measured)} changed file(s) at the range "
        f"tip; {touched_count} touched by the range's added "
        "lines. No composite score is computed — complexity "
        "and coverage are reported as themselves. "
        "Report-only in v0.5: findings are information — "
        "this check does not stop the push.")
    print("\n".join(out))
    return 0


if __name__ == "__main__":
    sys.exit(main())
