#!/usr/bin/env python3
"""The user-flow map freshness check (R8, 2026-12-16):
advisory only, never blocks a push.

Repo-kit governs the map, it does not generate it (no tool
extracts a user journey; half of one — installer, OS
prompts, remediation — is not in the code). The standard
lives in templates/user-flow-map.md, seeded by `repo-kit
init` into dev-resources/ for UI-detected projects; an
end-user product keeps its map at docs/user-flow-map.md.
This module is the deterministic freshness leg the gate
report carries, the sibling of the codebase map's staleness
note: when a map is committed at the range tip, check what
a script can check —

- the decision-count header (happy/worst, with ◆ markers);
- Mermaid phase diagrams present (fences, ~15 nodes each);
- evidence anchors still grep-able: `path :: anchor` means
  the path exists at the tip and the anchor string is in
  that file (file + symbol/string, never line numbers);
  `external:` evidence is explicitly unprovable and passes;
- every error/timeout node has a remediation edge (a
  non-empty Remediation/next cell) or a GAP: marker, and
  every GAP: names an owner (sprint optional) or an
  explicit wont-fix;
- question/error nodes quote their exact headline/button
  copy;
- a remediation that sends the person off by hand (Settings,
  manually, …) carries the manual-remedy flag.

No map at either location is a NAMED skip, not silence: the
report says the check did not run and where a map would
live. Findings are advisory lines; this module returns text
only and its CLI exits 0 however stale the map is. It reads
the committed tree at the tip (blobs, like every other gate
input), never the working tree. Map-derived text printed
back is control-character-escaped: a crafted map must not
fake report lines.
"""

import argparse
import bisect
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_blobs  # noqa: E402

MAP_PATHS = ("docs/user-flow-map.md",
             "dev-resources/user-flow-map.md")
TEMPLATE_MARKER = "repo-kit: user-flow-map template"
KINDS = ("entry", "screen", "question", "branch", "error",
         "timeout", "remediation", "exit", "notice",
         "external", "restart-boundary")
PHASE_NODE_CAP = 15
MAX_FINDING_LINES = 20
ANCHOR_FILE_CAP = 1024 * 1024

# Anchored, single-line, numeric: the header is one line
# ("**Decision count: happy path N ◆, worst path M ◆**").
# The old DOTALL .*? form backtracked catastrophically on a
# crafted map with "decision count: happy" and no "worst"
# after it; this form cannot leave its line.
_DECISION_RX = re.compile(
    r"(?im)^[ \t]*\*{0,2}decision count:[ \t]*"
    r"happy(?: path)?[ \t]+(\d+)[ \t]*(?:◆[ \t]*)?,[ \t]*"
    r"worst(?: path)?[ \t]+(\d+)")
# Mermaid fences are parsed line by line (CommonMark
# fence rules), never by a DOTALL regex: a regex closing
# fence matches inline backticks inside a node label
# (a["```"] would end the diagram early and hide every
# node after it). The fence line itself is scanned by
# hand too (_fence below): a regex with [ \t]* before a
# lazy info-string capture reconsiders every split of a
# long space run when a backtick follows it (quadratic
# on a crafted map line).
# The explanation must carry a non-separator character:
# "wont-fix:" / "wont-fix —" alone own nothing (the
# separator is not the reason).
_GAP_WONTFIX_RX = re.compile(
    r"\b(?:wont-fix|won't fix)\b[ \t]*"
    r"(?:[:\-—][ \t]*)*[^\s:\-—|]",
    re.IGNORECASE)
_MANUAL_RX = re.compile(
    r"\b(settings|preferences|manually|by hand|"
    r"config file|restart the (app|computer))\b",
    re.IGNORECASE)


def _has_quoted(text):
    """True when TEXT carries a non-empty straight- or
    curly-quoted string. A linear scan, not a regex:
    "[^"]+"-style patterns retry the remaining suffix at
    every unmatched opener, so a label of tens of
    thousands of unmatched “ characters stalls the
    synchronous pre-push report for seconds."""
    for opener, closer in (('"', '"'), ("“", "”")):
        i = text.find(opener)
        while i != -1:
            j = text.find(closer, i + 1)
            if j == -1:
                break
            if j > i + 1:
                return True
            # Empty pair: advance one char, not past the
            # closer — '""Retry"' quotes Retry with the
            # second quote as opener.
            i = text.find(opener, i + 1)
    return False


def _clean(text):
    """Escape control characters in map-derived text (the
    coverage_gap scheme, minus ASCII-only: ◆ and friends in
    node labels are legitimate map content)."""
    return "".join(
        ch if (ord(ch) >= 32 and ord(ch) != 127)
        else f"\\x{ord(ch):02x}" for ch in text)


def _fence(line):
    """(fence, info) when LINE is a CommonMark fence
    line — up to three leading spaces, three or more
    backticks or tildes, then an info string carrying
    no backtick (backtick fences only; CommonMark
    permits backticks in a tilde fence's info string) —
    else None. A hand scan, linear in the
    line: the marker is consumed once and the rest is
    only stripped and searched, never re-split."""
    i = 0
    while i < len(line) and line[i] == " ":
        i += 1
    if i > 3 or i >= len(line) or line[i] not in "`~":
        return None
    j = i
    while j < len(line) and line[j] == line[i]:
        j += 1
    if j - i < 3 or (line[i] == "`" and "`" in line[j:]):
        return None
    return line[i:j], line[j:].strip()


def _mermaid_diagrams(text):
    """The Mermaid diagram bodies in TEXT, by line-based
    CommonMark fence parsing: an opening fence (up to
    three leading spaces, three or more backticks or
    tildes, info string exactly "mermaid") is closed
    only by a line that is a fence of the same character,
    at least as long, with nothing after it but
    whitespace. Every fence is tracked, Mermaid or not:
    a ```mermaid block quoted inside a ````markdown
    example is literal text, not a rendered diagram, so
    it must not satisfy the diagram check. Inline
    backticks in a node label are label text, never a
    closing fence. An unclosed fence yields no diagram.
    Linear in the map's size."""
    diagrams, cur, fence = [], None, None
    for line in text.splitlines():
        found = _fence(line)
        if fence is None:
            if found:
                fence = found[0]
                cur = [] if found[1] == "mermaid" else None
            continue
        if found and not found[1] \
                and found[0][0] == fence[0] \
                and len(found[0]) >= len(fence):
            if cur is not None:
                diagrams.append("\n".join(cur))
            cur, fence = None, None
        elif cur is not None:
            cur.append(line)
    return diagrams


def _tree_blobs(repo, tip):
    raw = check_blobs._git(repo, "ls-tree", "-r", "-z", tip)
    blobs = {}
    for entry in raw.split(b"\x00"):
        meta, _, path = entry.partition(b"\t")
        fields = meta.split(b" ")
        if len(fields) == 3 and fields[1] == b"blob" and path:
            blobs[path.decode("utf-8",
                              "surrogateescape")] = \
                fields[2].decode("ascii")
    return blobs


_MERMAID_KEYWORDS = frozenset({
    "flowchart", "graph", "subgraph", "end", "class",
    "classdef", "click", "style", "linkstyle", "direction",
    "td", "tb", "bt", "lr", "rl",
})
# Mermaid edge arrows, longest first. Split by hand, not
# by regex: an arrow regex is indistinguishable from an
# HTML-comment filter to static analysis (CodeQL
# py/bad-tag-filter flagged exactly that), and a token
# scan says what it means.
_ARROWS = ("<-->", "---x", "---o", "-->", "---", "-.->",
           ".->", "==>", "--x", "--o")


def _split_arrows(stmt):
    """STMT split on Mermaid edge arrows."""
    parts, cur, i = [], [], 0
    while i < len(stmt):
        for arrow in _ARROWS:
            if stmt.startswith(arrow, i):
                parts.append("".join(cur))
                cur = []
                i += len(arrow)
                break
        else:
            cur.append(stmt[i])
            i += 1
    parts.append("".join(cur))
    return parts


def _diagram_nodes(diagram):
    """The node ids a Mermaid diagram names: BOTH endpoints
    of every edge and every node definition, several
    statements per line included. Counting only line-start
    ids undercounts a phase that chains nodes on one line
    or introduces nodes purely as edge targets — exactly
    how a diagram grows past the cap unnoticed. Labels are
    stripped first (bracket contents, edge |labels|, quoted
    strings) so label words never count as nodes; edge text
    riding before an arrow ("a -- label --> b") is handled
    in the token scan below."""
    text = re.sub(r'"[^"\n]*"', '""', diagram)
    text = re.sub(r"\|[^|\n]*\|", "", text)
    # Node-definition labels: a[label] / a(label) / a{label}
    # keep the id, drop the label (nested brackets in a
    # label are beyond this advisory count). The lookbehind
    # anchors the id at its first character: without it a
    # long bracket-less identifier retries the match from
    # every character inside it (quadratic on a crafted
    # diagram).
    # Each label class also stops at its own opener:
    # a[a[a[… otherwise scans to end-of-line per opener
    # (quadratic on a crafted line of unclosed labels).
    text = re.sub(r"(?<![\w-])([A-Za-z][\w-]*)[ \t]*"
                  r"(?:\[[^\[\]\n]*\]|\([^()\n]*\)|"
                  r"\{[^{}\n]*\})", r"\1", text)
    nodes = set()
    for stmt in re.split(r"[;\n]", text):
        stmt = stmt.strip()
        if not stmt or stmt.startswith("%%"):
            continue
        # Every id touching an arrow or an & group, on
        # either side, plus a lone id statement (a node
        # definition with its label stripped above).
        parts = _split_arrows(stmt)
        for part in parts:
            for token in part.split("&"):
                token = token.strip().strip(",")
                m = re.match(r"([A-Za-z][\w-]*)", token)
                if m and m.group(1).lower() \
                        not in _MERMAID_KEYWORDS:
                    # Only count it when the token IS the id
                    # (plus punctuation), not prose that
                    # happens to start a statement.
                    rest = token[m.end():].strip()
                    if rest in ("", ",", ":::") \
                            or rest.startswith(
                                (":::", "--", "-.", "==")):
                        # A bare id, a classed id, or an id
                        # carrying edge text before its arrow
                        # ("a -- label --> b": the arrow split
                        # leaves "a -- label" as one part).
                        nodes.add(m.group(1))
    return nodes


def _gap_owned(text):
    """A GAP is owned when owner= carries a non-empty
    value (owner is the load-bearing field; sprint= is
    optional scheduling, but non-empty when present), or
    wont-fix carries an explanation. Bare "owner=",
    "sprint=" alone, "owner=dan sprint=" half-filled, or
    "wont-fix" with nothing after it owns nothing."""
    fields = {}
    for m in re.finditer(r"\b(owner|sprint)\s*=\s*"
                         r"([^\s,;|]*)", text, re.IGNORECASE):
        fields[m.group(1).lower()] = bool(
            m.group(2) and not re.match(
                r"(?:owner|sprint)=", m.group(2),
                re.IGNORECASE))
    if fields.get("owner") and all(fields.values()):
        return True
    return bool(_GAP_WONTFIX_RX.search(text))


def _cell_text(cell):
    """One raw table cell with Markdown inline escapes
    resolved: escaped backticks/backslashes unescape
    outside a code span,
    where Markdown processes no escapes, so a
    code-spanned anchor keeps its literal backslashes.
    A code span is a backtick run with a matching run
    later in THIS cell; an escaped or unmatched
    backtick is literal text and opens nothing, so
    inline state never leaks into the next cell. Other
    backslashes ride verbatim. Run positions are indexed
    by length first, so closing searches stay linear
    however many unmatched runs a cell carries."""
    runs = {}
    i = 0
    while i < len(cell):
        if cell[i] == "`":
            j = i
            while j < len(cell) and cell[j] == "`":
                j += 1
            runs.setdefault(j - i, []).append((i, j))
            i = j
        else:
            i += 1
    out, i = [], 0
    while i < len(cell):
        ch = cell[i]
        if ch == "\\" and i + 1 < len(cell) \
                and cell[i + 1] in "`\\":
            out.append(cell[i + 1])
            i += 2
            continue
        if ch == "`":
            j = i
            while j < len(cell) and cell[j] == "`":
                j += 1
            spans = runs.get(j - i, ())
            # Tuple search key, not bisect's key=
            # argument (Python 3.10+; stock macOS
            # ships 3.9): (j,) sorts before any span
            # starting at j, so this lands on the
            # first span starting at or after j.
            at = bisect.bisect_left(spans, (j,))
            close = spans[at][1] if at < len(spans) \
                else None
            if close is None:
                out.append(cell[i:j])  # unmatched: literal
                i = j
            else:
                out.append(cell[i:close])  # span, verbatim
                i = close
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def _split_row(line):
    """Markdown table cells: split on UNESCAPED pipes
    only, so a label carrying an escaped pipe stays one
    cell and the columns after it do not shift. Escaped
    pipes unescape everywhere (the table split runs
    before inline parsing, code spans included); the
    rest of each cell resolves per _cell_text."""
    # Placeholder for an escaped pipe while cells are
    # split and inline-processed; a NUL cannot appear
    # in a committed map (Markdown replaces it).
    cells, cur, i = [], [], 0
    while i < len(line):
        if line[i] == "\\" and i + 1 < len(line) \
                and line[i + 1] == "|":
            cur.append("\x00")
            i += 2
        elif line[i] == "|":
            cells.append("".join(cur))
            cur = []
            i += 1
        else:
            cur.append(line[i])
            i += 1
    cells.append("".join(cur))
    if line.startswith("|") and cells \
            and not cells[0].strip():
        cells = cells[1:]
    if line.endswith("|") \
            and not line.endswith("\\|") \
            and cells and not cells[-1].strip():
        cells = cells[:-1]
    return [_cell_text(c).replace("\x00", "|").strip()
            for c in cells]


def _is_separator(cells):
    """True when CELLS form a Markdown table delimiter
    row (each cell only dashes/colons/spaces, at least
    two cells), with or without outer pipes."""
    return len(cells) >= 2 and all(
        set(c) <= set("-: ") and c for c in cells)


def _node_rows(text):
    """Node-table rows. A table is the node table when its
    header is the standard's (ID | Kind | …); rows inside
    it are node rows whatever their Kind cell says, so an
    unknown kind (Error for error) is reported instead of
    silently dropping the row and every check it owed.
    Known-kind rows outside such a table still count
    (header-less maps); unrelated tables do not. Returns
    dicts with the standard's columns (ID | Kind | Label |
    Evidence | Remediation | Flags); short rows pad with
    empty cells so the checks below name what is missing
    instead of crashing."""
    rows = []
    in_node_table = False
    in_unrelated_table = False
    fence = None
    lines = text.splitlines()
    for idx, raw in enumerate(lines):
        found = _fence(raw)
        if fence is None:
            if found:
                fence = found[0]
                in_node_table = in_unrelated_table = False
                continue
        else:
            if found and not found[1] \
                    and found[0][0] == fence[0] \
                    and len(found[0]) >= len(fence):
                fence = None
            continue
        line = raw.strip()
        # Delimiter rows may omit the outer pipes
        # ("---|---|…"); they neither start nor end a
        # table, so they must not reset the header state
        # the lookahead below just set.
        if "|" in line and _is_separator(_split_row(line)):
            continue
        if not line.startswith("|"):
            in_node_table = in_unrelated_table = False
            continue
        cells = _split_row(line)
        if len(cells) < 2:
            continue
        # A row followed by a separator is a header: node
        # table when ID|Kind, unrelated headed table
        # otherwise — its known-kind-looking rows are data
        # (e.g. Name|Status with status "entry"), not nodes.
        nxt = lines[idx + 1].strip() if idx + 1 < len(lines) else ""
        if "|" in nxt:
            ncells = _split_row(nxt)
            if _is_separator(ncells):
                hdr = [c.strip("*`_ ").lower()
                       for c in cells[:2]]
                in_node_table = hdr == ["id", "kind"]
                in_unrelated_table = not in_node_table
                continue
        if in_unrelated_table:
            continue
        if cells[1] not in KINDS and not in_node_table:
            continue
        cells += [""] * (6 - len(cells))
        rows.append({"id": cells[0], "kind": cells[1],
                     "label": cells[2], "evidence": cells[3],
                     "remediation": cells[4],
                     "flags": cells[5]})
    return rows


def _gap_annotations(rows):
    """The tails of the GAP: annotations in ROWS (the
    text after each "GAP:"). Only node data counts —
    the remediation cell, or the evidence cell when the
    gap is why there is no anchor. Scanning the whole
    map text treats the standard's own explanatory rule
    ("A `GAP:` requires an owner …", which a
    filled-in map legitimately retains) as an unowned
    annotation, so such a map could never report fresh."""
    tails = []
    for row in rows:
        for cell in (row["remediation"], row["evidence"]):
            # Cells are already split on unescaped pipes,
            # so a literal pipe inside a cell (from an
            # escaped \| in the source) is annotation
            # text, not a delimiter: split on the marker
            # itself, never on pipes.
            tails += cell.split("GAP:")[1:]
    return tails


def _check_map(repo, blobs, path, text):
    """Advisory finding strings for one map (empty = fresh
    by every deterministic check this module owns)."""
    findings = []
    if TEMPLATE_MARKER in text:
        return [f"{path} is still the seeded template "
                "(examples unreplaced) — fill in the real "
                "journey or delete the file"]
    if not _DECISION_RX.search(text):
        findings.append(
            "no decision-count header (want a line like "
            "'Decision count: happy path N ◆, worst path "
            "M ◆')")
    elif "◆" not in text:
        findings.append(
            "decision-count header present but no ◆ "
            "decision markers in the map")
    diagrams = _mermaid_diagrams(text)
    if not diagrams:
        findings.append(
            "no Mermaid phase diagram (want one ```mermaid "
            "flowchart per journey phase)")
    for i, diagram in enumerate(diagrams, 1):
        if "flowchart" not in diagram and \
                "graph " not in diagram:
            findings.append(
                f"Mermaid block {i} declares no flowchart/"
                "graph")
        nodes = _diagram_nodes(diagram)
        if len(nodes) > PHASE_NODE_CAP:
            findings.append(
                f"phase diagram {i} has ~{len(nodes)} nodes "
                f"(cap ~{PHASE_NODE_CAP}) — split it by "
                "journey phase")
    rows = _node_rows(text)
    for tail in _gap_annotations(rows):
        if not _gap_owned(tail):
            findings.append(
                "GAP without owner or wont-fix: "
                f"GAP: {_clean(tail.strip())[:80]}")
    if not rows:
        findings.append(
            "no node table rows found (want | ID | Kind | "
            "Label / exact copy | Evidence | Remediation / "
            "next | Flags | with kinds: "
            + "/".join(KINDS) + ")")
    anchor_cache = {}
    for row in rows:
        nid = _clean(row["id"]) or "(unnamed)"
        if row["kind"] not in KINDS:
            findings.append(
                f"node {nid} has unknown kind "
                f"'{_clean(row['kind'])[:40]}' (want one "
                "of: " + "/".join(KINDS) + ")")
        if row["kind"] in ("error", "timeout"):
            rem = row["remediation"]
            if not rem or rem in ("—", "-"):
                findings.append(
                    f"{row['kind']} node {nid} has no "
                    "remediation edge and no GAP: marker")
        if row["kind"] in ("question", "error") and \
                not _has_quoted(row["label"]):
            findings.append(
                f"{row['kind']} node {nid} does not quote "
                "its exact headline/button copy")
        if _MANUAL_RX.search(row["remediation"]) and \
                "manual-remedy" not in row["flags"]:
            findings.append(
                f"node {nid}: remediation sends the person "
                "off by hand but is not flagged "
                "manual-remedy")
        ev = row["evidence"].strip("` ")
        if not ev or ev in ("—", "-"):
            findings.append(
                f"node {nid} has no evidence anchor (want "
                "'path :: anchor' or 'external: …')")
            continue
        if ev.lower().startswith("external:"):
            continue
        if "GAP:" in ev:
            continue
        ev_path, sep, anchor = ev.partition("::")
        ev_path, anchor = ev_path.strip(), anchor.strip()
        if not sep or not anchor:
            findings.append(
                f"node {nid}: evidence '{_clean(ev)[:80]}' "
                "is not 'path :: anchor' (file + symbol/"
                "string, never a line number)")
            continue
        blob = blobs.get(ev_path)
        if blob is None:
            findings.append(
                f"node {nid}: evidence file {_clean(ev_path)} is "
                "not in the tree at this tip (moved or "
                "deleted?)")
            continue
        if ev_path not in anchor_cache:
            data = check_blobs.blob_bytes(
                repo, blob, limit=ANCHOR_FILE_CAP)
            anchor_cache[ev_path] = (
                None if data is None else
                data.decode("utf-8", "replace"))
        body = anchor_cache[ev_path]
        if body is None:
            findings.append(
                f"node {nid}: evidence file {_clean(ev_path)} is "
                "over the scan bound; anchor freshness "
                "unverified")
        elif anchor not in body:
            findings.append(
                f"node {nid}: anchor '{_clean(anchor)[:80]}' "
                f"no longer found in {_clean(ev_path)} (renamed?)")
    return findings


def advisory_lines(repo, tip):
    """The gate report's user-flow-map lines for a push tip.
    Always at least the named skip; advisory only — the
    caller prints these and nothing here can move a verdict
    or a stamp field."""
    try:
        blobs = _tree_blobs(repo, tip)
    except Exception:
        return ["user-flow-map: advisory check skipped — "
                "the range tip's tree could not be read"]
    present = [p for p in MAP_PATHS if p in blobs]
    if not present:
        return ["user-flow-map: advisory check skipped — no "
                "map at docs/user-flow-map.md (end-user "
                "product) or dev-resources/user-flow-map.md "
                "(internal tool); `repo-kit init` seeds the "
                "standard's template for UI-detected "
                "projects"]
    lines = []
    if len(present) > 1:
        lines.append(
            "user-flow-map: advisory — maps exist at BOTH "
            "docs/ and dev-resources/; keep one home "
            "(docs/ for end-user products, dev-resources/ "
            "for internal tools)")
    for path in present:
        try:
            data = check_blobs.blob_bytes(
                repo, blobs[path], limit=ANCHOR_FILE_CAP)
        except Exception:
            # A tip tree that lists the map but cannot
            # produce its blob (a deleted loose object is
            # the seen shape) is a named advisory skip,
            # never a traceback out of the CLI/report.
            lines.append(
                f"user-flow-map: advisory check skipped "
                f"— {path} is in the tip tree but its "
                "blob could not be read; freshness "
                "unverified (never blocks a push)")
            continue
        if data is None:
            lines.append(
                f"user-flow-map: advisory — {path} is over "
                "the scan bound; freshness unverified "
                "(never blocks a push)")
            continue
        text = data.decode("utf-8", "replace")
        try:
            findings = _check_map(repo, blobs, path, text)
        except Exception as exc:  # advisory: never cost the report
            findings = [f"freshness check could not "
                        f"complete ({exc})"]
        if not findings:
            rows = _node_rows(text)
            gaps = len(_gap_annotations(rows))
            lines.append(
                f"user-flow-map: {path} fresh by the "
                f"advisory checks ({len(rows)} nodes, "
                f"{gaps} GAP marker(s); anchors grep-able, "
                "error nodes remediated or GAP-owned)")
            continue
        lines.append(
            f"user-flow-map: advisory — {path} has "
            f"{len(findings)} freshness finding(s) "
            "(advisory only, never blocks a push):")
        for finding in findings[:MAX_FINDING_LINES]:
            lines.append(f"user-flow-map:   - {finding}")
        if len(findings) > MAX_FINDING_LINES:
            lines.append(
                "user-flow-map:   - … and "
                f"{len(findings) - MAX_FINDING_LINES} more")
    return lines


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--repo", default=".")
    ap.add_argument("--ref", default="HEAD",
                    help="the commit whose tree carries the "
                         "map (default HEAD)")
    args = ap.parse_args(argv)
    repo = os.path.abspath(args.repo)
    try:
        tip = check_blobs._git(
            repo, "rev-parse", "--verify",
            args.ref + "^{commit}").decode().strip()
    except Exception:
        print("user-flow-map: advisory check skipped — "
              f"ref {args.ref} could not be read")
        return 0
    for line in advisory_lines(repo, tip):
        print(line)
    return 0  # advisory only: stale is a report, not a gate


if __name__ == "__main__":
    sys.exit(main())
