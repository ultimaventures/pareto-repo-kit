#!/usr/bin/env python3
"""codebase_map.py -- the ns-28 codebase map generator.

One generated map per repo, committed at
dev-resources/codebase-map.md (a dev-resources folder,
excluded from builds the way tests are): a file tree plus a
per-folder map of top-level functions/classes/exports plus a
per-folder dependency sketch, so any agent or human opening
the repo finds a current map of what exists and reuses it
instead of reinventing it. Reference shape: ponytail-map.js
-- dependency-free, top-level symbols per folder within a
character budget, shared code first.

THE DESCRIBED COMMIT. The map stamps the commit it was
generated from, and that stamp is the newest commit at or
before the requested ref whose change touched anything OTHER
than the map file itself (the described-commit walk below).
A commit that only regenerates the map does not move the
stamp. That one rule is what makes the standard workflow
honest: generate -> commit the map -> regenerate is a
byte-identical no-op, and the push that carries the map
commit does not report its own map as stale -- while any
later code commit makes the stamp visibly old, which the
review report (tools/gate_report.py) notes loudly. The
generator reads the described commit's COMMITTED tree
(blobs from the object store), never working-tree drift:
the header SHA is the tree the map describes.

DETERMINISTIC: stable ordering everywhere, no timestamps,
no environment-dependent content -- regenerating on an
unchanged tree produces a byte-identical file (lockfile
behaviour: the map's diff moves only when the code does).

APPROXIMATE, LABELED ON ITS FACE: symbol and import
extraction is regex-based (Python and JavaScript/TypeScript,
the same coverage as the review report's blast-radius note,
whose import resolution this module reuses so the two always
agree). The map is a discovery aid -- "does this exist,
roughly where" -- not ground truth.

BUDGET: the tree and the dependency sketch are always
complete (they are the navigation skeleton); symbol detail
is added folder by folder, shared code first (folders other
folders import from most), until the character budget runs
out. Anything the budget cut is named at the end of the map.

Stdlib only.
"""

import argparse
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_blobs  # noqa: E402
import gate_report  # noqa: E402
from gate_common import git  # noqa: E402

MAP_DIR = "dev-resources"
MAP_NAME = "codebase-map.md"
MAP_PATH = MAP_DIR + "/" + MAP_NAME

DEFAULT_BUDGET = 65536

# Scan bounds, shared with the review report's blast-radius
# scan (gate_report's caps): a code file over the per-file
# cap, or past the aggregate cap, is not read -- it is listed
# in the tree without symbols and the map's notes say so.
FILE_CAP = gate_report.IMPORT_FILE_CAP
TOTAL_CAP = gate_report.IMPORT_TOTAL_CAP

# Directories never listed (vendored dependencies and build
# output), matched on any path component. The map file
# itself is excluded separately (a map does not list itself).
EXCLUDED_DIRS = {".git", "node_modules", "vendor", "dist",
                 "build", "target", "__pycache__", ".venv",
                 "venv", ".tox", ".pytest_cache",
                 ".mypy_cache", ".nyc_output"}

STAMP_RX = re.compile(
    r"^Generated from commit: ([0-9a-f]{40,64})$", re.M)

# The described-commit walk's bound: it stops at the first
# commit that changed code, which in any real history is the
# ref itself or a map-only commit or two back. The bound
# exists so a pathological history (a thousand map-only
# commits) degrades to stamping the ref, consistently for
# the generator and the staleness check, which share this
# one function.
WALK_CAP = 1000


class MapFailure(Exception):
    """The map cannot be generated (not a repo, no commits,
    an unreadable ref or tree). The CLI reports it and exits
    2; nothing is written."""


def _git_bytes(repo, *args):
    """Byte-level git for tree/diff enumeration (paths with
    newlines or non-UTF-8 bytes survive via -z +
    surrogateescape, check_blobs' arrangement). Raises
    MapFailure on any failure."""
    try:
        out = subprocess.run(["git", "-C", repo] + list(args),
                             capture_output=True, timeout=120)
    except subprocess.TimeoutExpired:
        raise MapFailure(
            f"git {' '.join(args[:2])} timed out after 120s")
    if out.returncode != 0:
        raise MapFailure(
            f"git {' '.join(args[:2])} failed: "
            f"{out.stderr.decode('utf-8', 'replace').strip()[:300]}")
    return out.stdout


def _resolve_commit(repo, ref):
    sha = git(repo, "rev-parse", "--verify", "-q",
              f"{ref}^{{commit}}").strip()
    if not sha:
        raise MapFailure(
            f"{ref!r} does not resolve to a commit in this "
            "repo -- a repo with no commits has nothing to "
            "map yet; commit something first")
    return sha


def _changed_paths(repo, sha):
    """The paths SHA changed against its first parent (the
    root commit against the empty tree; a merge against its
    first parent -- the tree change the merge brought in)."""
    raw = _git_bytes(repo, "diff-tree", "--root", "-m", "-r",
                     "--first-parent", "--no-commit-id",
                     "--name-only", "-z", sha)
    return [p.decode("utf-8", "surrogateescape")
            for p in raw.split(b"\x00") if p]


def described_commit(repo, ref):
    """The commit a map generated at REF describes: the
    newest commit at or before REF (first-parent walk) whose
    change touched anything other than the map file itself.
    Map-only commits and empty commits do not move the
    described state, so they are walked past; if the bounded
    walk finds no code commit at all, the ref itself is the
    stamp. Generator and staleness check share this
    function, so the two can never disagree about what
    'current' means."""
    sha = _resolve_commit(repo, ref)
    walk = git(repo, "rev-list", "--first-parent",
               f"--max-count={WALK_CAP}", sha).split()
    for cand in walk:
        if any(p != MAP_PATH for p in _changed_paths(repo, cand)):
            return cand
    return sha


def _tree_blobs(repo, sha):
    """{path: blob} for every blob in SHA's tree (gitlinks
    are not blobs and are not listed)."""
    raw = _git_bytes(repo, "ls-tree", "-r", "-z", sha)
    blobs = {}
    for entry in raw.split(b"\x00"):
        meta, _, path = entry.partition(b"\t")
        fields = meta.split(b" ")
        if len(fields) == 3 and fields[1] == b"blob" and path:
            blobs[path.decode("utf-8", "surrogateescape")] = \
                fields[2].decode("ascii")
    return blobs


def _excluded(path):
    if path == MAP_PATH:
        return True
    return any(part in EXCLUDED_DIRS
               for part in path.split("/"))


def _folder(path):
    return path.rsplit("/", 1)[0] if "/" in path else "."


# --- Symbol extraction (regex-based, top-level only) --------

_PY_CLASS_RX = re.compile(r"^class\s+([A-Za-z_]\w*)")
_PY_DEF_RX = re.compile(r"^(?:async\s+)?def\s+([A-Za-z_]\w*)\s*\(")

_JS_RES = [
    (re.compile(r"^export\s+(?:default\s+)?(?:async\s+)?"
                r"function\s*\*?\s*([A-Za-z_$][\w$]*)"),
     "function"),
    (re.compile(r"^export\s+(?:default\s+)?class\s+"
                r"([A-Za-z_$][\w$]*)"), "class"),
    (re.compile(r"^export\s+(?:const|let|var)\s+"
                r"([A-Za-z_$][\w$]*)"), "const"),
    (re.compile(r"^(?:async\s+)?function\s*\*?\s*"
                r"([A-Za-z_$][\w$]*)"), "function"),
    (re.compile(r"^class\s+([A-Za-z_$][\w$]*)"), "class"),
    (re.compile(r"^const\s+([A-Za-z_$][\w$]*)\s*=\s*"
                r"(?:async\s+)?(?:function\b|"
                r"\([^)]*\)\s*=>|[A-Za-z_$][\w$]*\s*=>)"),
     "const"),
    (re.compile(r"^(?:module\.)?exports\.([A-Za-z_$][\w$]*)"
                r"\s*="), "export"),
]
_JS_EXPORT_LIST_RX = re.compile(r"^export\s*\{([^}]*)\}")
_JS_DEFAULT_RX = re.compile(
    r"^export\s+default\s+([A-Za-z_$][\w$]*)\s*;?$")
_JS_NAME_RX = re.compile(r"^[A-Za-z_$][\w$]*$")


def _py_symbols(text):
    found, seen = [], set()
    for line in text.splitlines():
        m = _PY_CLASS_RX.match(line) or _PY_DEF_RX.match(line)
        if not m:
            continue
        kind = "class" if line.startswith("class") else "def"
        item = (kind, m.group(1))
        if item not in seen:
            seen.add(item)
            found.append(item)
    return found


def _js_symbols(text):
    found, seen = [], set()

    def add(kind, name):
        item = (kind, name)
        if item not in seen:
            seen.add(item)
            found.append(item)

    for line in text.splitlines():
        m = _JS_EXPORT_LIST_RX.match(line)
        if m:
            for part in m.group(1).split(","):
                part = part.strip()
                if part.startswith("type "):
                    part = part[5:].strip()
                if " as " in part:
                    part = part.split(" as ")[-1].strip()
                if _JS_NAME_RX.match(part):
                    add("export", part)
            continue
        hit = None
        for rx, kind in _JS_RES:
            m = rx.match(line)
            if m:
                hit = (kind, m.group(1))
                break
        if hit is None:
            m = _JS_DEFAULT_RX.match(line)
            if m:
                hit = ("export", m.group(1))
        if hit:
            add(*hit)
    return found


def _symbols_for(path, text):
    if os.path.splitext(path)[1] in gate_report.PY_EXTS:
        return _py_symbols(text)
    return _js_symbols(text)


# --- Rendering ----------------------------------------------

def _header(described, budget):
    names = sorted(EXCLUDED_DIRS)
    half = (len(names) + 1) // 2
    excluded_a = ", ".join(names[:half])
    excluded_b = ", ".join(names[half:])
    return [
        "# Codebase map",
        "",
        "Generated by repo-kit -- do not edit by hand. The "
        "provisioned CI",
        "refreshes this file automatically (a bot commit "
        "touching only",
        "this file); `repo-kit map` is the manual override.",
        f"Generated from commit: {described}",
        "",
        "This map is APPROXIMATE: a regex-based discovery aid "
        "(\"does this",
        "exist, roughly where\"), not ground truth. Verify "
        "against the",
        "source before relying on it.",
        "",
        "Coverage of this map:",
        "- Files: every file tracked at that commit, except "
        "this map itself",
        f"  and anything under an excluded directory "
        f"({excluded_a},",
        f"  {excluded_b}) -- vendored dependencies and "
        "build output.",
        "- Symbols: top-level functions, classes and exports, "
        "extracted for",
        "  Python and JavaScript/TypeScript files only. "
        "Other files are",
        "  listed in the tree without symbol detail.",
        "  Extension-less scripts (a shebang file with no "
        "suffix, e.g.",
        "  install/repo-kit) are listed the same way: no "
        "symbols, and no",
        "  dependency edges.",
        "- Dependency sketch: folder-to-folder edges from "
        "import statements",
        "  in Python and JavaScript/TypeScript files, "
        "resolved by path (the",
        "  review report's blast-radius resolution). Other "
        "languages'",
        "  imports, and dynamic imports, are not counted.",
        f"- Budget: {budget} characters. The file tree and "
        "the dependency",
        "  sketch are always complete; symbol detail is "
        "added folder by",
        "  folder, shared code first (the folders other "
        "folders import from",
        "  most), until the budget runs out -- anything "
        "cut is named at",
        "  the end of this file.",
        "",
    ]


def _tree_lines(paths):
    """The file tree: nested, folders first at each level,
    alphabetical within a kind, stable for a given path
    set."""
    root = {}
    for path in paths:
        node = root
        parts = path.split("/")
        for part in parts[:-1]:
            node = node.setdefault(part, {})
        node[parts[-1]] = None
    out = []

    def render(node, depth):
        names = sorted(node, key=lambda n: (node[n] is None, n))
        for name in names:
            child = node[name]
            if child is None:
                out.append("  " * depth
                           + gate_report._display(name))
            else:
                out.append("  " * depth
                           + gate_report._display(name) + "/")
                render(child, depth + 1)

    render(root, 0)
    return out


def _folder_section(folder, files, symbols, shared_count):
    disp = gate_report._display(folder)
    head = f"### {disp}" if folder == "." else f"### {disp}/"
    if shared_count:
        head += (f" (imported by {shared_count} other "
                 f"folder{'s' if shared_count != 1 else ''})")
    lines = [head, ""]
    for path in files:
        syms = ", ".join(f"{kind} {name}"
                         for kind, name in symbols[path])
        lines.append(
            f"- {gate_report._display(os.path.basename(path))}"
            f": {syms}")
    return "\n".join(lines) + "\n"


def generate_map(repo, ref="HEAD", budget=DEFAULT_BUDGET):
    """Generate the map text for REPO at REF. Returns
    (text, described_sha, info) where info carries the
    counts the CLI reports: files listed, folders whose
    symbol detail the budget cut, code files not read
    (scan bounds), and the text's length. Raises
    MapFailure when there is nothing mappable to read."""
    repo = os.path.abspath(repo)
    if not os.path.isdir(os.path.join(repo, ".git")) \
            and not git(repo, "rev-parse", "--git-dir").strip():
        raise MapFailure(f"{repo} is not a git repository")
    described = described_commit(repo, ref)
    blobs = {p: b for p, b in
             _tree_blobs(repo, described).items()
             if not _excluded(p)}
    sizes = check_blobs.blob_sizes(repo, list(blobs.values())) \
        if blobs else {}
    code_exts = gate_report.PY_EXTS | gate_report.JS_EXTS
    texts = {}
    unread = 0
    read_total = 0
    for path in sorted(blobs):
        if os.path.splitext(path)[1] not in code_exts:
            continue
        size = sizes.get(blobs[path], 0)
        if size > FILE_CAP or read_total + size > TOTAL_CAP:
            unread += 1
            continue
        data = check_blobs.blob_bytes(repo, blobs[path],
                                      limit=FILE_CAP)
        if data is None:
            unread += 1
            continue
        read_total += size
        texts[path] = data.decode("utf-8", "replace")
    symbols = {p: _symbols_for(p, t) for p, t in texts.items()}
    # The dependency sketch: folder -> folders it imports
    # from, via gate_report's import resolution (the same
    # resolution the blast-radius note uses, so the map and
    # the report always agree). Only targets that exist in
    # the tree count; same-folder imports are not edges.
    fileset = set(blobs)
    edges = {}
    importers = {}
    for path in sorted(texts):
        ext = os.path.splitext(path)[1]
        if ext in gate_report.PY_EXTS:
            found = gate_report._py_imported_paths(
                path, texts[path])
        else:
            found = gate_report._js_imported_paths(
                path, texts[path])
        src = _folder(path)
        for target in found & fileset:
            dst = _folder(target)
            if dst != src:
                edges.setdefault(src, set()).add(dst)
                importers.setdefault(dst, set()).add(src)
    folders = sorted({_folder(p) for p in blobs})
    shared = {f: len(importers.get(f, ())) for f in folders}
    # Shared code first, then path order: deterministic.
    folder_order = sorted(
        folders, key=lambda f: (-shared.get(f, 0), f))
    # --- assemble: header + tree + sketch are the skeleton
    head = _header(described, budget)
    tree = ["## File tree", ""] + _tree_lines(sorted(blobs)) \
        + [""]
    sketch = ["## Dependency sketch", ""]
    if edges:
        for folder in sorted(edges):
            targets = ", ".join(
                gate_report._display(t)
                for t in sorted(edges[folder]))
            sketch.append(
                f"- {gate_report._display(folder)} -> "
                f"{targets}")
    else:
        sketch.append(
            "No cross-folder imports were found in the "
            "covered languages.")
    sketch.append("")
    skeleton = "\n".join(head + tree + sketch) \
        + "\n## Symbols by folder\n\n"
    # Symbol sections in shared-first order, fitted exactly:
    # include greedily, then shed the least-shared included
    # sections (from the end) until the text plus its notes
    # fit the budget.
    sections = []
    for folder in folder_order:
        files = sorted(p for p in symbols
                       if _folder(p) == folder and symbols[p])
        if files:
            sections.append((folder, _folder_section(
                folder, files, symbols, shared.get(folder, 0))))

    def notes(omitted, skeleton_over):
        lines = []
        if skeleton_over:
            lines.append(
                f"- budget: the file tree and dependency "
                f"sketch alone exceed the {budget}-character "
                "budget, so no symbol detail is included.")
        elif omitted:
            lines.append(
                f"- budget: symbol detail for "
                f"{len(omitted)} folder(s) was cut to fit "
                f"the {budget}-character budget: "
                + ", ".join(gate_report._display(f)
                            for f in omitted)
                + " (the file tree and dependency sketch "
                  "above are complete).")
        if unread:
            lines.append(
                f"- scan bounds: {unread} code file(s) were "
                "over the per-file/total scan bounds and "
                "were not read -- their symbols and imports "
                "are missing from this map.")
        if not lines:
            return ""
        return "\n## Notes\n\n" + "\n".join(lines) + "\n"

    def assemble(included):
        kept = {f for f, _s in included}
        omitted = [f for f, _s in sections if f not in kept]
        body = skeleton + "\n".join(
            text for _f, text in included)
        tail = notes(omitted,
                     len(skeleton) > budget and not included)
        return body, tail, omitted

    included = list(sections)
    while True:
        body, tail, omitted = assemble(included)
        if len(body) + len(tail) <= budget or not included:
            break
        included.pop()
    if not sections:
        body = skeleton + ("No Python or JavaScript/"
                           "TypeScript files with top-level "
                           "symbols were found at that "
                           "commit.\n")
        tail = notes([], False)
    text = body + tail
    if not text.endswith("\n"):
        text += "\n"
    info = {"files": len(blobs),
            "omitted": omitted,
            "unread": unread,
            "chars": len(text)}
    return text, described, info


# --- Staleness (consumed by the review report) --------------

def map_staleness(repo, tip):
    """The review report's map lines for a push tip: [] when
    no map is committed at TIP (the repo has not adopted one
    -- silence by design) or the committed map is current;
    one loud line when it is stale or its stamp cannot be
    read. The comparison is the gate's own: the map's
    self-declared stamp against described_commit(TIP),
    derived from the object store -- a forged stamp can at
    most move this advisory note, never a verdict or a
    stamp field, and the note never blocks a push."""
    try:
        blobs = _tree_blobs(repo, tip)
    except MapFailure:
        return []
    blob = blobs.get(MAP_PATH)
    if blob is None:
        return []
    remedy = ("regenerate with `repo-kit map` and commit "
              "the result (the map is a report aid only -- "
              "this never stops a push)")
    data = check_blobs.blob_bytes(repo, blob,
                                  limit=1024 * 1024)
    if data is None:
        return [f"map: STALE -- {MAP_PATH} is committed at "
                f"this tip but is over the scan bound and "
                f"could not be read, so its freshness cannot "
                f"be verified; {remedy}"]
    m = STAMP_RX.search(data.decode("utf-8", "replace"))
    if not m:
        return [f"map: STALE -- {MAP_PATH} carries no "
                f"readable 'Generated from commit' stamp, so "
                f"its freshness cannot be verified; {remedy}"]
    stamped = m.group(1)
    try:
        described = described_commit(repo, tip)
    except MapFailure:
        return []
    if described == stamped:
        return []
    return [f"map: STALE -- {MAP_PATH} was generated from "
            f"commit {stamped[:12]}, but the newest code "
            f"commit at this tip is {described[:12]} -- the "
            f"map no longer describes the code; {remedy}"]


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--repo", default=".")
    ap.add_argument("--ref", default="HEAD",
                    help="the ref to map (default HEAD; the "
                         "map describes the newest code commit "
                         "at or before it)")
    ap.add_argument("--budget", type=int,
                    default=DEFAULT_BUDGET,
                    help="character budget for the map "
                         f"(default {DEFAULT_BUDGET})")
    ap.add_argument("--stdout", action="store_true",
                    help="print the map instead of writing "
                         f"{MAP_PATH}")
    args = ap.parse_args(argv)
    repo = os.path.abspath(args.repo)
    try:
        text, described, info = generate_map(
            repo, ref=args.ref, budget=args.budget)
    except MapFailure as exc:
        print(f"codebase_map: {exc}", file=sys.stderr)
        return 2
    if args.stdout:
        print(text, end="")
        return 0
    out = os.path.join(repo, MAP_PATH)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    existing = ""
    if os.path.exists(out):
        with open(out, encoding="utf-8") as fh:
            existing = fh.read()
    if existing == text:
        print(f"codebase_map: {MAP_PATH} is already current "
              f"(describes commit {described[:12]})")
        return 0
    with open(out, "w", encoding="utf-8") as fh:
        fh.write(text)
    print(f"codebase_map: wrote {MAP_PATH} -- describes "
          f"commit {described[:12]}, {info['files']} file(s), "
          f"{info['chars']} character(s)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
