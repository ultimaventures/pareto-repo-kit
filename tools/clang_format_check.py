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
modes — unless the root config is a committed SYMLINK:
the classifier sees the link's name, not its target's, so
an agent could edit the unclassified target in the same
push and reconfigure its own judge. Agent mode therefore
does not honour a symlinked root check config in this
driver (the blocking tier fails by name; the advisory
tiers skip by name). Personal mode keeps symlink support:
the owner is the reviewer there. Agent mode is marker-OR-env (hooks/enforced.marker
in the tooling checkout, or REPOKIT_AGENT_MODE=1 from the
dispatcher), one test shared by config discovery and tool
lookup, so direct invocation of the wrapper or this driver
cannot split the two. Gersemi config follows the same
split (.gersemirc, plus the definitions files it names,
extracted with it); clang-tidy's root .clang-tidy is
extracted from the tip tree and passed via --config-file.
A committed .clang-format-ignore is honoured the same
way the engine honours it: personal mode extracts every
committed ignore file (nested ones included, matching
nested configs); agent mode extracts the ROOT ignore file
only, and that root file is classified gate surface
(tools/self_modification.py CHECK_CONFIG_NAMES), so an
agent cannot exempt its own sources from the check that
judges it with an unclassified nested ignore file. A
config declaring BasedOnStyle: InheritParentConfig
inherits from the nearest committed ancestor config —
the directory form InheritParentConfig=<directory> is
rejected by name wherever it appears in the chain,
since its target is never resolved against the
committed tree —
every format config in the tip tree is extracted so the
chain resolves inside the extraction — and a chain that
reaches above the repo root is a named FAILED TO RUN:
the kit never lets an uncommitted parent config, found by
walking up from the extraction, set the style.

SCOPE — changed files only (enumerated by name against
the tip tree, never by added-line intervals: a
deletion-only edit, a pure rename, or a -diff/binary
attribute must not hide a changed source), graded from
the range's committed BLOBS extracted to a temp dir (never the working
tree — the v0.4.8 rule; a committed symlink extracts as
its in-repo target's content, and a link escaping the
tree is a named failure, never the target pathname
graded as a source), with ONE stated exception:
clang-tidy needs the build tree that produced its
database (headers, generated files, absolute paths), so
its advisory leg reads the working-tree copies of the
changed sources and the working tree's database. It never
blocks, so the exception can only ever cost advice, never
launder a verdict. The database copy handed to the engine
has plugin-loading flags stripped (-fplugin, -Xclang
-load/-add-plugin/-plugin in separated and joined
-Xclang= spellings) and response-file arguments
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
from complexity_check import _range_changed_paths  # noqa: E402
from gate_common import report_item, report_skip  # noqa: E402
from self_modification import CHECK_CONFIG_NAMES  # noqa: E402

TIMEOUT_S = 600  # local, offline scans; generous but
# finite — a wedged scan fails, never hangs (the
# gate_common rule for external calls).
CPP_EXTS = {".c", ".cc", ".cpp", ".cxx", ".h", ".hh",
            ".hpp", ".hxx"}
FORMAT_CONFIGS = (".clang-format", "_clang-format")
FORMAT_IGNORE = ".clang-format-ignore"
# The cmake-format configs the self-modification classifier
# covers at the root — agent mode's gersemi skip scope is
# exactly this set (see _gersemi_tier), derived so the two
# cannot drift.
CMAKE_FORMAT_CONFIGS = tuple(sorted(
    n for n in CHECK_CONFIG_NAMES
    if n.startswith(".cmake-format")))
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
        # Absolute: a relative PATH entry (PATH=bin:$PATH)
        # resolves here, in the caller's directory, but the
        # engines run from the extraction temp dir, where
        # that relative path does not exist.
        return os.path.abspath(found)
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
        return os.path.abspath(cand)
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


def _tree_modes(repo, tip):
    """{path: git mode} for the tip tree. The tree dict
    _range_changed_paths returns carries blob ids only;
    the mode is what tells a symlink (120000) from a
    regular file — without it a symlinked source extracts
    as a regular file holding its target's pathname, and
    the formatter grades the pathname, not the header."""
    modes = {}
    raw = check_blobs._git(repo, "ls-tree", "-r", "-z", tip)
    for record in raw.split(b"\x00"):
        meta, sep, raw_path = record.partition(b"\t")
        fields = meta.split(b" ")
        if sep and len(fields) == 3 and \
                fields[1] == b"blob" and raw_path:
            modes[raw_path.decode(
                "utf-8", "surrogateescape")] = \
                fields[0].decode("ascii")
    return modes


def _pick(repo, range_expr):
    """(tree, modes, sources, cmake): the range's changed
    C/C++ sources and CMake files, sorted. Raises
    RangeFailure when the range cannot be read."""
    tip, tree, changed = _range_changed_paths(
        repo, range_expr)
    sources = [p for p in changed if _is_cpp(p)]
    cmake = [p for p in changed if _is_cmake(p)]
    return tree, _tree_modes(repo, tip), sources, cmake


def _blob_data(repo, tree, modes, path):
    """(data, problem): PATH's tip bytes, following a
    committed symlink chain to its final in-repo target.
    A link that is absolute, escapes the repo, points at
    nothing committed, or loops is a named problem, never
    silently the target pathname parsed as content (a
    symlinked .clang-format is a config, not the string
    naming one). Data is None with problem None when the
    final blob is over the extraction limit."""
    seen = set()
    cur = path
    while modes.get(cur) == "120000":
        if cur in seen:
            return None, "is a symlink loop"
        seen.add(cur)
        raw = check_blobs.blob_bytes(repo, tree[cur])
        if raw is None:
            return None, None
        target = raw.decode("utf-8", "surrogateescape")
        if os.path.isabs(target):
            return None, ("is a symlink to an absolute "
                          "path outside the committed tree")
        cur = os.path.normpath(os.path.join(
            os.path.dirname(cur), target))
        if cur == ".." or cur.startswith("../"):
            return None, ("is a symlink escaping the "
                          "committed tree")
        if cur not in tree:
            return None, ("is a symlink to a path that is "
                          "not in the committed tree")
    return check_blobs.blob_bytes(repo, tree[cur]), None


def _symlinked(modes, paths):
    """The first of PATHS that is a committed symlink, or
    None. Agent mode does not honour a symlinked root
    check config (see header): the self-modification
    classifier covers the link's name, never its target's,
    so the target could be edited unclassified in the
    same push that it judges."""
    for path in paths:
        if path and modes.get(path) == "120000":
            return path
    return None


def _extract(repo, tree, modes, root, paths):
    """Extract PATHS' tip blobs under ROOT at their repo
    paths, dereferencing committed symlinks to their
    in-repo targets (see _blob_data). Returns
    (path, reason) for the first path that cannot be
    extracted, else None."""
    for path in paths:
        if path not in tree:
            continue
        data, problem = _blob_data(repo, tree, modes, path)
        if problem:
            return path, problem
        if data is None:
            return path, "is over the extraction limit"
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


def _parse_diagnostics(err):
    """(findings, errors) from clang-format stderr.

    A violation is a header line
    (path:line:col: error: code should be
    clang-formatted) followed by an echo of the
    offending source line. The echo is source text, not
    a diagnostic: a changed line containing ": error:"
    (say inside a string literal) must not be classified
    as an analyzer failure — that misreport hides every
    violation location behind a FAILED TO RUN. So the
    line after a violation header is skipped as the
    excerpt (unless it is itself a violation header),
    and only other ": error:" / "Error " lines are
    genuine config/engine errors, the path:line:col:
    error: config form included."""
    findings, errors = [], []
    excerpt_next = False
    for line in err.splitlines():
        m = _VIOLATION_RX.match(line)
        if m:
            findings.append((m.group(1), int(m.group(2)),
                             int(m.group(3))))
            excerpt_next = True
            continue
        if excerpt_next:
            excerpt_next = False
            continue
        if ": error:" in line or line.startswith("Error "):
            errors.append(line.strip())
    return findings, errors
# Block style (BasedOnStyle: at a line start) and flow
# style ({BasedOnStyle: InheritParentConfig, …}) alike:
# both are valid YAML the engine honours, so both must
# trip the escape check below. The line-start whitespace
# is [ \t]*, never \s*: comment stripping turns a run of
# comment lines into a run of newlines, and ^\s* rescans
# the remaining newlines at every line start (quadratic
# on a heavily commented config). A flow key split onto
# its own line still matches the line-start alternative.
# The prefix also admits the document marker, a sequence
# or explicit-key marker, and an anchor/tag before the
# key; the colon may sit on the next line (explicit key)
# and an anchor/tag may sit between colon and value.
_INHERIT_PREFIX = (
    r"(?m)(?:^[ \t]*(?:---[ \t]*(?:\n[ \t]*)?)?"
    r"(?:[-?][ \t]+)?|[{,][ \t]*)"
    r"(?:[&!]\S+(?:[ \t]+|\n[ \t]*))?"
    r"['\"]?BasedOnStyle['\"]?"
    r"[ \t]*(?:\n[ \t]*)?:"
    r"(?:[ \t]*\n)*[ \t]*"
    r"(?:[&!]\S+\s+)?")
_INHERIT_RX = re.compile(
    _INHERIT_PREFIX
    + r"['\"]?InheritParentConfig['\"]?(?=[\s,}\]#]|$)")
# The directory form (InheritParentConfig=<directory>,
# accepted by clang-format 23) redirects inheritance to
# a named directory the walk-up below never reads, so
# it is rejected wherever it appears in the chain —
# absolute, ../, and in-repo targets alike (allowing a
# committed in-repo target would need resolution
# against the declaring config's directory).
_INHERIT_DIR_RX = re.compile(
    _INHERIT_PREFIX + r"['\"]?InheritParentConfig=")


def _quoted_end(text, i):
    """Index of the closing quote for the quoted scalar
    opening at I, or None when it never closes (then it
    is not a quoted scalar at all). Double-quoted
    backslash escapes and the single-quoted '' escape
    ride over."""
    quote, j = text[i], i + 1
    while j < len(text):
        if quote == '"' and text[j] == "\\":
            j += 2
            continue
        if text[j] == quote:
            if quote == "'" and text[j + 1:j + 2] == "'":
                j += 2
                continue
            return j
        j += 1
    return None


def _decoded_double_quoted(body):
    """BODY with YAML double-quoted escapes decoded, for
    comparing against the inherit key/value: an encoded
    "\\u0042asedOnStyle" is still the key. Invalid
    escapes decode to a placeholder that matches
    nothing."""
    def sub(m):
        esc = m.group(1)
        if esc[0] in "xuU":
            try:
                return chr(int(esc[1:], 16))
            except (ValueError, OverflowError):
                return "\ufffd"
        return {"n": "\n", "t": "\t", "r": "\r",
                "0": "\0", "\\": "\\", '"': '"',
                "/": "/", " ": " "}.get(esc, "\ufffd")
    return re.sub(r"\\(x[0-9a-fA-F]{2}|u[0-9a-fA-F]{4}"
                  r"|U[0-9a-fA-F]{8}|.)", sub, body,
                  flags=re.S)


def _property_end(text, i):
    """End index of an anchor (&name) or tag (!tag,
    !!str, !<verbatim>) starting at I, or None when the
    token is not a property (no separation after it)."""
    m = re.match(r"[&!][^\s\[\]{},]*", text[i:])
    if not m:
        return None
    j = i + m.end()
    if j >= len(text) or text[j] in " \t\r\n,]}":
        return j
    return None


_BLOCK_HEADER_RX = re.compile(
    r"[|>](?:[+-][1-9]?|[1-9][+-]?)?[ \t]*"
    r"(?=#|\r?\n|$)")


def _plain_end(text, i, flow, colon_ok):
    """End of the plain scalar starting at I on its
    line: a comment, a flow delimiter, or (in key
    position) the mapping colon ends it. A colon glued
    to an exact BasedOnStyle key also ends it, so the
    glued spelling still trips the check."""
    j = i
    while j < len(text) and text[j] != "\n":
        ch = text[j]
        if ch == "#" and j > i and text[j - 1] in " \t":
            break
        if flow and ch in ",]}":
            break
        if ch == ":" and colon_ok:
            nxt = text[j + 1:j + 2]
            if nxt in ("", " ", "\t", "\r", "\n", "'", '"',
                       "[", "{") \
                    or (flow and nxt in ",]}") \
                    or text[i:j].strip() == "BasedOnStyle":
                break
        j += 1
    return j



def _line_has_key_colon(text, i, eol):
    """True when the line starting at I is a mapping
    entry (a key colon outside quotes), rather than a
    scalar value on its own line after a colon, marker,
    or anchor/tag. That decides whether a plain/quoted
    token there is in key or value position."""
    j = i
    while True:
        while j < eol and text[j] in " \t":
            j += 1
        if j < eol and text[j] in "&!":
            end = _property_end(text, j)
            if end is not None and end <= eol:
                j = end
                continue
        break
    if j >= eol:
        return False
    if text[j] in "[{:-?":
        return True
    if text[j] in "'\"":
        end = _quoted_end(text, j)
        if end is None:
            return False
        k = end + 1
        while k < len(text) and text[k] in " \t\r\n":
            k += 1
        return k < len(text) and text[k] == ":"
    while j < eol:
        if text[j] == "#" and j > i \
                and text[j - 1] in " \t":
            return False
        if text[j] == ":" and (
                j + 1 >= eol
                or text[j + 1] in " \t\r'\"[{"):
            return True
        j += 1
    return False


def _mask_span(span):
    return "".join(c if c in " \t\r\n" else "x"
                   for c in span)


def _active_yaml(text):
    """TEXT reduced to its YAML skeleton for the inherit
    check: comments removed, scalar contents masked,
    block-scalar and plain-continuation lines masked,
    except an inherit key/value token in position. A
    mention inside another value (quoted, plain, block,
    or commented) is data, not a declaration, and a
    quote inside a plain scalar opens nothing: a quoted
    scalar only starts where a YAML node may start (line
    start after indentation or a - / ? marker, after a
    mapping colon, after a flow opener/separator, after
    an anchor/tag or document marker), and an unclosed
    quote is plain text. Structure (colons, commas,
    flow brackets, markers, anchors/tags) rides verbatim
    so _INHERIT_RX sees every declaration spelling. A
    leading UTF-8 BOM is dropped (YAML allows it, and it
    would otherwise mask the first key). A block scalar
    that is BasedOnStyle's own value is collected and
    re-emitted only when its whole content is the
    inherit token; every other block stays masked."""
    if text.startswith("\ufeff"):
        text = text[1:]
    out, i, n = [], 0, len(text)
    flow = 0
    node = True        # a node may start at the cursor
    colon_ok = True    # a mapping colon may follow
    marker_ok = True   # a - / ? / --- marker may start
    continuation = False
    at_line_start = True
    line_start_pos = 0
    line_indent = 0
    candidate = 0      # parent indent of the next node
    key_col = 0        # column of the current key
    pending = None     # candidate for a later-line value
    plain_parent = None
    block_parent = None
    based_key = False  # last key seen was BasedOnStyle
    block_lines = None  # collected BasedOnStyle block

    def flush_block():
        # Emit a collected BasedOnStyle block value:
        # verbatim only when the whole content is the
        # inherit token (bare or directory form),
        # masked otherwise, so a multi-line value that
        # merely starts with the token stays data.
        nonlocal block_lines
        if block_lines is None:
            return
        lines = [ln.strip() for ln in block_lines
                 if ln.strip()]
        if len(lines) == 1 and (
                lines[0] == "InheritParentConfig"
                or lines[0].startswith(
                    "InheritParentConfig=")):
            out.append(lines[0] + "\n")
        else:
            for ln in block_lines:
                out.append(_mask_span(ln) + "\n")
        block_lines = None

    while i < n:
        if at_line_start:
            j = i
            while j < n and text[j] == " ":
                j += 1
            indent = j - i
            eol = text.find("\n", i)
            if eol < 0:
                eol = n
            first = text[j] if j < eol else ""
            if flow == 0 and block_parent is not None \
                    and first and indent > block_parent:
                if block_lines is not None:
                    block_lines.append(text[j:eol])
                else:
                    out.append(_mask_span(text[i:eol]))
                i = eol
                if i < n:
                    out.append("\n")
                    i += 1
                    line_start_pos = i
                continue
            if not first or first == "#":
                # Blank/comment-only lines change no
                # state: a value, plain continuation, or
                # block scalar may still follow.
                out.append(text[i:j] if first == "#"
                           else text[i:eol])
                i = eol
                if i < n:
                    out.append("\n")
                    i += 1
                    line_start_pos = i
                continue
            line_indent = indent
            if flow == 0:
                if block_parent is not None \
                        and indent <= block_parent:
                    flush_block()
                    block_parent = None
                if plain_parent is not None \
                        and indent > plain_parent:
                    continuation = True
                    node = False
                    colon_ok = False
                    marker_ok = False
                else:
                    continuation = False
                    plain_parent = None
                    node = True
                    colon_ok = True
                    marker_ok = True
                    if pending is not None \
                            and indent > pending:
                        candidate = pending
                        colon_ok = _line_has_key_colon(
                            text, j, eol)
                    else:
                        candidate = indent
                    pending = None
            else:
                continuation = False
                marker_ok = False
            at_line_start = False
            out.append(text[i:j])
            i = j
            continue
        ch = text[i]
        if ch == "\n":
            out.append(ch)
            i += 1
            line_start_pos = i
            at_line_start = True
            if flow == 0 and node and not continuation:
                pending = candidate
            continuation = False
            continue
        if ch == "#" and (i == 0
                          or text[i - 1] in " \t\r\n"):
            while i < n and text[i] != "\n":
                i += 1
            continue
        if continuation:
            out.append(_mask_span(ch))
            i += 1
            continue
        col = i - line_start_pos
        if node and ch in "'\"":
            if colon_ok and flow == 0:
                key_col = col
            end = _quoted_end(text, i)
            if end is None:
                out.append(ch)
                i += 1
                node = False
                marker_ok = False
                based_key = False
                if flow == 0:
                    plain_parent = candidate
                continue
            body = text[i + 1:end]
            decoded = _decoded_double_quoted(body) \
                if ch == '"' else body.replace("''", "'")
            based_key = colon_ok \
                and decoded == "BasedOnStyle"
            if colon_ok and decoded == "BasedOnStyle":
                out.append("'BasedOnStyle'")
            elif not colon_ok and (
                    decoded == "InheritParentConfig"
                    or decoded.startswith(
                        "InheritParentConfig=")):
                out.append("'" + "".join(
                    c if c not in "'\n" else " "
                    for c in decoded) + "'")
            else:
                out.append(ch)
                out.append(_mask_span(body))
                out.append(ch)
            if "\n" in text[i:end + 1]:
                line_start_pos = text.rfind(
                    "\n", i, end + 1) + 1
            i = end + 1
            node = False
            marker_ok = False
            continue
        if node and flow == 0 and ch in "|>":
            m = _BLOCK_HEADER_RX.match(text, i)
            if m:
                if based_key and not colon_ok:
                    # BasedOnStyle's own block value:
                    # blank the header (it would sit
                    # between colon and value) and
                    # collect the content for
                    # flush_block to judge whole.
                    block_lines = []
                    out.append(" " * (m.end() - i))
                else:
                    out.append(text[i:m.end()])
                based_key = False
                i = m.end()
                if i < n and text[i] == "#":
                    while i < n and text[i] != "\n":
                        i += 1
                block_parent = candidate
                plain_parent = None
                node = False
                colon_ok = False
                marker_ok = False
                continue
        if node and ch in "&!":
            end = _property_end(text, i)
            if end is not None:
                out.append(text[i:end])
                i = end
                marker_ok = False
                continue
        if marker_ok and flow == 0 and (
                text.startswith("---", i)
                or text.startswith("...", i)) and (
                i + 3 >= n or text[i + 3] in " \t\r\n"):
            out.append(text[i:i + 3])
            i += 3
            based_key = False
            node = True
            colon_ok = True
            candidate = line_indent
            continue
        if marker_ok and flow == 0 and ch in "-?" and (
                i + 1 >= n or text[i + 1] in " \t\r\n"):
            out.append(ch)
            i += 1
            based_key = False
            node = True
            colon_ok = True
            candidate = col
            continue
        if node and ch in "[{":
            if flow == 0 and colon_ok:
                key_col = col
            flow += 1
            based_key = False
            out.append(ch)
            i += 1
            node = True
            colon_ok = True
            marker_ok = False
            continue
        if flow and ch in "]}":
            flow -= 1
            if flow == 0:
                plain_parent = None
            out.append(ch)
            i += 1
            node = False
            colon_ok = True
            marker_ok = False
            continue
        if flow and ch == ",":
            out.append(ch)
            i += 1
            node = True
            colon_ok = True
            marker_ok = False
            continue
        if ch == ":" and colon_ok and (
                flow or i + 1 >= n
                or text[i + 1] in " \t\r\n'\"[{"):
            out.append(ch)
            i += 1
            node = True
            colon_ok = False
            marker_ok = False
            plain_parent = None
            if flow == 0:
                candidate = key_col
            continue
        if ch in " \t\r":
            out.append(ch)
            i += 1
            continue
        if node:
            # A plain scalar: mask it unless it is the
            # inherit key in key position or the inherit
            # value in value position.
            if colon_ok and flow == 0:
                key_col = col
            end = _plain_end(text, i, flow, colon_ok)
            scalar = text[i:end]
            stripped = scalar.strip()
            based_key = colon_ok \
                and stripped == "BasedOnStyle"
            if (colon_ok and stripped == "BasedOnStyle") \
                    or (not colon_ok and (
                        stripped == "InheritParentConfig"
                        or stripped.startswith(
                            "InheritParentConfig="))):
                out.append(scalar)
            else:
                out.append(_mask_span(scalar))
            i = end
            node = False
            marker_ok = False
            if flow == 0:
                plain_parent = candidate
            continue
        out.append(ch)
        i += 1
    flush_block()
    return "".join(out)


def _declares_inherit_dir(text):
    """True when TEXT actively declares the directory
    form BasedOnStyle: InheritParentConfig=<directory>
    (block or flow style, comments and quoted mentions
    excluded)."""
    return bool(_INHERIT_DIR_RX.search(_active_yaml(text)))


_INHERIT_ALIAS_RX = re.compile(
    r"(?im)^[ \t]*(?:BasedOnStyle[ \t]*:[ \t]*\*[A-Za-z0-9_-]+"
    r"|<<[ \t]*:)"
    r"|[{,][ \t]*(?:BasedOnStyle[ \t]*:[ \t]*\*[A-Za-z0-9_-]+"
    r"|<<[ \t]*:)")


def _declares_inherit(text):
    """True when TEXT actively declares BasedOnStyle:
    InheritParentConfig (block or flow style, comments
    and quoted mentions excluded). Alias/merge-key forms
    (BasedOnStyle: *anchor, <<: *anchor) count too: the
    anchored value is not resolved here, so fail closed
    rather than let an alias smuggle inheritance past."""
    # Alias form searched in raw text: skeleton masking
    # rewrites *anchor, and a comment/quoted mention
    # false-positive only fails closed by name.
    return bool(_INHERIT_RX.search(_active_yaml(text))
                or _INHERIT_ALIAS_RX.search(text))


def _inherit_escape(repo, tree, modes, cfg):
    """(config, directory_form) for the config in CFG's
    InheritParentConfig chain whose parent would be
    searched for ABOVE the repo root — or which declares
    the directory form, rejected outright — or None when
    the chain stays inside the committed tree (or CFG
    does not inherit at all). The engine resolves
    inheritance by walking up from the extracted config,
    so an escaping chain would read an uncommitted config
    above the extraction root — or fail obscurely when
    none exists. Named here instead."""
    cur = cfg
    while True:
        data, _problem = _blob_data(repo, tree, modes, cur)
        if data is None:
            return None
        text = data.decode("utf-8-sig", "replace")
        if _declares_inherit_dir(text):
            return cur, True
        if not _declares_inherit(text):
            return None
        cur_dir = os.path.dirname(cur)
        if not cur_dir:
            return cur, False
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
            return cur, False
        cur = parent


def _clang_format_tier(repo, tree, modes, sources, agent,
                       pins, range_expr, gap_accepted):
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
    if agent:
        linked = _symlinked(
            modes, sorted(covered)
            + ([FORMAT_IGNORE] if FORMAT_IGNORE in tree
               else []))
        if linked:
            print(f"clang-format: {_display(linked)} is a "
                  "committed symlink, and agent mode does "
                  "not honour a symlinked root check "
                  "config — the self-modification "
                  "classification covers the link's name, "
                  "not its target's, so the target could "
                  "be edited unclassified in the push it "
                  "judges. This tier FAILED TO RUN: that "
                  "is not a finding and it is not a pass. "
                  f"Fix: commit {_display(linked)} as a "
                  "regular file (personal mode keeps "
                  "symlink support).")
            return 1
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
        esc = _inherit_escape(repo, tree, modes, cfg)
        if esc:
            esc_cfg, esc_dir = esc
            if esc_dir:
                print(f"clang-format: {_display(esc_cfg)} "
                      "declares BasedOnStyle: "
                      "InheritParentConfig=<directory>, "
                      "and a directory redirect is not "
                      "allowed: its target is never "
                      "resolved against the committed "
                      "tree, so the verdict could depend "
                      "on a file other checkouts do not "
                      "have — this tier FAILED TO RUN: "
                      "that is not a finding and it is "
                      "not a pass. Fix: give "
                      f"{_display(esc_cfg)} a concrete "
                      "BasedOnStyle (inline the settings "
                      "it inherits), or bare "
                      "InheritParentConfig with the "
                      "parent config committed above it "
                      "in the repo.")
            else:
                print(f"clang-format: {_display(esc_cfg)} "
                      "declares BasedOnStyle: "
                      "InheritParentConfig, but no "
                      "committed ancestor config exists "
                      "above it in this repo — the "
                      "parent style would be searched "
                      "for outside the committed tree, "
                      "so this tier FAILED TO RUN: that "
                      "is not a finding and it is not a "
                      "pass. Fix: commit the parent "
                      "config in the repo, or give "
                      f"{_display(esc_cfg)} a concrete "
                      "BasedOnStyle (inline the settings "
                      "it inherits).")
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
        # Committed .clang-format-ignore files ride along
        # so the engine applies them inside the extraction
        # exactly as it would in the repo: every committed
        # one in personal mode, the classified ROOT one
        # only in agent mode (a nested ignore file is not
        # gate surface there and must not exempt sources).
        if agent:
            if FORMAT_IGNORE in tree:
                want.append(FORMAT_IGNORE)
        else:
            want += [p for p in sorted(tree)
                     if os.path.basename(p) == FORMAT_IGNORE]
        bad = _extract(repo, tree, modes, root, want)
        if bad:
            print(f"clang-format: {_display(bad[0])} "
                  f"{bad[1]} and cannot be checked — this "
                  "tier FAILED TO RUN: that is not a "
                  "finding and it is not a pass.")
            return 1
        for cfg in sorted(covered):
            cmd = [exe, "--dry-run", "--Werror",
                   f"--style=file:{os.path.join(root, cfg)}",
                   "--"]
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
            found, failed = _parse_diagnostics(err)
            findings += found
            errors += failed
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


def _gersemi_tier(repo, tree, modes, cmake, agent, pins,
                  range_expr):
    """Advisory: always returns 0."""
    if not cmake:
        return 0
    # A repo that chose cmake-format keeps it: named skip.
    # PERSONAL mode: any .cmake-format* config in an
    # ancestor directory of a changed CMake file counts.
    # AGENT mode: only the exact ROOT config names the
    # self-modification classifier covers
    # (CHECK_CONFIG_NAMES) count — a nested
    # src/.cmake-format.yaml, or a root .cmake-format with
    # no classified suffix, is not gate surface there, so
    # it must not switch off the advisory tier that judges
    # the agent (the nested-.clang-format rule, same shape).
    if agent:
        for name in CMAKE_FORMAT_CONFIGS:
            if name in tree:
                print(f"gersemi: SKIPPED (advisory) — "
                      f"{name} present: this repo formats "
                      "CMake with cmake-format, so gersemi "
                      "does not impose a second formatter")
                return 0
    else:
        # Index the tree's .cmake-format* configs by
        # directory ONCE — rescanning (and re-sorting) the
        # whole tree for every changed CMake file's every
        # ancestor is O(files x depth x tree) on a large
        # repo.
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
                          f"{_display(cands[0])} present: "
                          "this repo formats CMake with "
                          "cmake-format, so gersemi does "
                          "not impose a second formatter")
                    return 0
    if agent and _symlinked(modes, [".gersemirc"]):
        print("gersemi: SKIPPED (advisory) — .gersemirc "
              "is a committed symlink, and agent mode "
              "does not honour a symlinked root check "
              "config (its target is not classified gate "
              "surface); CMake formatting was not checked")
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
    findings, notes, incomplete = [], [], []
    with tempfile.TemporaryDirectory(
            prefix="repokit-gersemi-") as tmp:
        root = os.path.join(tmp, "tree")
        os.makedirs(root)
        want = list(cmake)
        for cfg in groups:
            if cfg:
                want.append(cfg)
                data, problem = _blob_data(
                    repo, tree, modes, cfg)
                if data is None:
                    incomplete.append(
                        f"{_display(cfg)} "
                        + (problem or "is over the "
                           "extraction limit"))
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
                        incomplete.append(
                            f"{_display(cfg)} names "
                            f"definitions file "
                            f"{_display(target)}, which is "
                            "not in the tip tree")
        bad = _extract(repo, tree, modes, root, want)
        if bad:
            print(f"gersemi: SKIPPED (advisory, incomplete) "
                  f"— {_display(bad[0])} {bad[1]}; CMake "
                  "formatting was not checked")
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
                # A timeout / spawn failure is an incomplete
                # advisory run, never a clean one.
                incomplete.append(f"the analyzer {err}")
                continue
            before = len(findings)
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
                incomplete.append(
                    f"the analyzer exited {rc}")
            elif rc == 1 and len(findings) == before:
                # Exit 1 with no reformatted file named is
                # the engine failing (bad config, missing
                # definitions), not a finding — incomplete,
                # never clean.
                detail = " ".join(
                    (out + err).split())[:200]
                incomplete.append(
                    "the analyzer exited 1 with no "
                    "reformatted file named"
                    + (f": {detail}" if detail else ""))
    for note in notes[:5]:
        print(f"gersemi: advisory note — {note}")
    findings = sorted(set(findings))
    if incomplete:
        text = (f"gersemi: advisory check INCOMPLETE — "
                f"{incomplete[0]}; CMake formatting was not "
                "fully checked (advisory — never blocks, "
                "this does not stop the push)")
        print(text)
        report_item("clang-format", "attention",
                    range_expr, text)
    if not findings:
        if not incomplete:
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
                if not isinstance(entry[key], str):
                    del entry[key]
                    continue
                import shlex
                try:
                    argv = shlex.split(entry[key])
                except ValueError:
                    argv = entry[key].split()
            else:
                if not isinstance(entry[key], list) or \
                        not all(isinstance(a, str)
                                for a in entry[key]):
                    # Malformed (arguments: null is the
                    # seen shape): drop the key rather than
                    # crash — the tier validates and skips
                    # by name before this ever runs.
                    del entry[key]
                    continue
                argv = list(entry[key])
            # Normalize the joined -Xclang=<arg> spelling
            # to the two-token form, so the plugin match
            # below sees every spelling (-Xclang=-load
            # -Xclang=/path/lib.so loads a plugin exactly
            # like the separated form).
            argv = [tok for arg in argv for tok in (
                ("-Xclang", arg[len("-Xclang="):])
                if arg.startswith("-Xclang=")
                and len(arg) > len("-Xclang=") else (arg,))]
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
                    if arg in _PLUGIN_FLAGS \
                            and i + 1 < len(argv) \
                            and not argv[i + 1].startswith(
                                "-"):
                        skip = 1  # the plugin path
                    continue
                if arg == "-Xclang" and i + 1 < len(argv) \
                        and argv[i + 1].split("=", 1)[0] in (
                            "-load", "-add-plugin", "-plugin"):
                    # -Xclang -load, and the plugin path
                    # that follows it (bare, or behind its
                    # own -Xclang) — all of it goes. The
                    # -load=/path spelling carries its path
                    # joined, so nothing follows to skip.
                    skip = 1
                    if "=" not in argv[i + 1]:
                        rest = argv[i + 2:]
                        if rest[:1] == ["-Xclang"] \
                                and len(rest) > 1:
                            skip = 3
                        elif rest and not rest[0].startswith(
                                "-"):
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


def _clang_tidy_tier(repo, tree, modes, sources, agent,
                     pins, range_expr):
    """Advisory: always returns 0."""
    if not sources:
        return 0
    if agent and _symlinked(modes, [".clang-tidy"]):
        print("clang-tidy: SKIPPED (advisory) — "
              ".clang-tidy is a committed symlink, and "
              "agent mode does not honour a symlinked "
              "root check config (its target is not "
              "classified gate surface); nothing was "
              "analysed")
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
    findings, notes, incomplete = [], [], False
    with tempfile.TemporaryDirectory(
            prefix="repokit-clang-tidy-") as tmp:
        cfg_data, problem = _blob_data(
            repo, tree, modes, ".clang-tidy")
        if cfg_data is None:
            print("clang-tidy: SKIPPED (advisory) — the "
                  "committed .clang-tidy "
                  + (problem or "is over the extraction "
                     "limit")
                  + "; nothing was analysed")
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
            for entry in entries:
                if not isinstance(entry, dict):
                    raise ValueError(
                        "an entry is not a JSON object")
                if "arguments" in entry and (
                        not isinstance(entry["arguments"],
                                       list)
                        or not all(
                            isinstance(a, str)
                            for a in entry["arguments"])):
                    raise ValueError(
                        "an entry's arguments is not a "
                        "list of strings")
                if "command" in entry and not isinstance(
                        entry["command"], str):
                    raise ValueError(
                        "an entry's command is not a "
                        "string")
        except (OSError, ValueError) as exc:
            print(f"clang-tidy: SKIPPED (advisory, "
                  f"incomplete) — the compilation database "
                  f"could not be read ({exc}); nothing was "
                  "analysed")
            return 0
        with open(os.path.join(tmp, "compile_commands.json"),
                  "w", encoding="utf-8") as fh:
            json.dump(_sanitize_db(entries), fh)
        cmd = [exe, "-p", tmp, f"--config-file={cfg_path}",
               "--quiet"] + [os.path.join(repo, p)
                             for p in targets]
        rc, out, err = _run(cmd, repo)
        if rc is None:
            print(f"clang-tidy: SKIPPED (advisory, "
                  f"incomplete) — the analyzer {err}; "
                  "nothing was analysed")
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
        if rc != 0 and (not findings or rc not in (0, 1)):
            # A nonzero exit with no parsed diagnostics is
            # the engine erroring (bad config, unreadable
            # database entry), not a clean run; an exit
            # outside 0/1 with findings is a partial run.
            # Either way: incomplete advisory, never "no
            # findings". (Exit 1 WITH diagnostics is the
            # warnings-as-errors shape — a complete run.)
            detail = " ".join(err.split())[:300]
            notes.append(
                f"the analyzer exited {rc} with "
                + ("no diagnostics" if not findings
                   else "diagnostics, so the run may be "
                        "partial")
                + (f": {detail}" if detail else ""))
            incomplete = True
    for note in notes[:5]:
        print(f"clang-tidy: advisory note — {note}")
    findings = sorted(set(findings))
    if incomplete:
        text = ("clang-tidy: advisory check INCOMPLETE — "
                "the analyzer did not complete cleanly "
                "(see the advisory note above); nothing "
                "here is a clean verdict (advisory — never "
                "blocks, this does not stop the push)")
        print(text)
        report_item("clang-format", "attention",
                    range_expr, text)
    if not findings:
        if not incomplete:
            print(f"clang-tidy: no findings in "
                  f"{len(targets)} changed C/C++ source(s) "
                  "(advisory; working-tree copies against "
                  "the existing database)")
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
        tree, modes, sources, cmake = _pick(
            repo, args.range)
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
    rc = _clang_format_tier(repo, tree, modes, sources,
                            agent, pins, args.range,
                            args.gap_accepted)
    _gersemi_tier(repo, tree, modes, cmake, agent, pins,
                  args.range)
    _clang_tidy_tier(repo, tree, modes, sources, agent,
                     pins, args.range)
    return rc


if __name__ == "__main__":
    sys.exit(main())
