#!/usr/bin/env python3
"""
review_packet.py -- Build a review packet from a git commit range.

A review packet is one self-contained markdown file holding everything a
reviewer needs to review a range of commits without access to the repo:
the commit list, per-commit stats, the unified diff, and the full text of
each changed file, under a character budget. Packets are reviewer-neutral:
the same packet can go to any reviewer, human or AI.

    repo-kit packet                 # packet for everything since the last one
    repo-kit packet --history       # show the remembered packet endpoints
    repo-kit packet --rollback 1    # forget the last packet (e.g. never sent)

How the range is chosen:
  The tool remembers the commit each of the last 10 packets ended at (a
  stack stored in .git/repo-kit-packet-state.json -- inside .git, so it is
  never committed). A normal run starts where the last packet ended.
  --base REF overrides the start for that one packet. --rollback N rewinds
  the memory N packets so the next packet re-covers that range. --reset
  clears the memory entirely; the next packet then covers only the most
  recent commit (HEAD~1). A state file that exists but cannot be parsed
  is a loud error, never a silent empty stack.

The plain-language front end (ns-27) over the same engine:
  The operations above assume git fluency; these do not. The top of
  the stack is the LAST REVIEW POINT -- the anchor every "since the
  last packet" range starts from. --show-base says what it is in
  plain words; --set-base REF (or a selector number) sets it.
  (--show-base/--set-base keep their spellings as the power path;
  only the user-facing term changed, in ns-41.)
  --list-commits prints the recent commits numbered, by headline
  (subject + date + short stat); --from N starts a packet at the
  commit with that number, and --pick asks for the number on the
  terminal. Every interactive choice has a flag equivalent.
  A first-ever run with no base ever set and no explicit start
  REFUSES in plain language with the remedy: silently covering
  only the last commit would be a wrong range wearing a right
  answer's clothes. (--reset is the deliberate exception: it
  records an explicitly cleared memory, and the HEAD~1 fallback
  then applies as documented above.)
  Packets are two-tier and size-aware: when the full packet fits
  the budget it is produced as before; when it cannot fit (or
  --index is passed), an INDEX packet is produced instead -- the
  commit list with headlines, per-commit stats, the changed-file
  tree, and a summaries section -- which is built to ALWAYS fit
  the budget, eliding deterministically and saying so on its face.
  --expand PATH... then produces a supplement holding the named
  files in full. Both new packet kinds state on their face which
  parts the tool produced deterministically and which parts are
  agent work (the summaries): the tool never fabricates a summary.
  --full forces the classic full packet; --base/--rollback/--reset
  remain the power-user path, unchanged.
  --fresh-reviewer (ns-41) builds a different artifact: a bounded
  ORIENTATION packet that brings a cold reviewer up to speed on
  where the project STANDS -- status (from PLAN's state sections
  and the project descriptor, where present), the ADR index plus
  the full text of accepted ADRs, planning documents in full when
  they fit, the codebase map, how to run the checks, and the
  latest verification snapshot available. The same budget
  discipline applies: what does not fit is NAMED in the packet
  with its --expand path, never dropped quietly. A fresh packet
  is not a diff review: it does NOT advance the last review
  point, and it needs no last review point to exist.

Where packets live:
  By default, review/packets/ inside the repo, next to a review/feedback/
  folder for incoming reviewer feedback. The whole review/ folder is
  local-only: a nested review/.gitignore (created on demand, seeded by
  `repo-kit init`) keeps it out of every commit and clone. BEFORE the
  packet is written, copied or recorded, the assembled text is scanned
  against the pattern lists (the same discovery as the gate:
  $GATE_PATTERNS_FILE, else patterns-strict.txt AND
  patterns-relaxed.txt at the tooling root, unioned). A match REFUSES
  the packet: nothing is written, copied or recorded, the reviewed
  stack does not advance, and the tool exits 1 -- the scan names the
  pattern (tier + per-file number) and the packet line only, never
  the matched text. The scan also fails closed (v0.4.8 fix pass,
  secondary review major 1): when a discovered list yields loader
  errors, or yields no patterns at all, the packet is REFUSED the
  same way -- a scan that could not load its patterns cannot vouch
  for the packet. (When no list is discovered at all, the scan is
  skipped with a notice, as before: a skip is not a pass.)

Stdlib only -- nothing to install. Works anywhere git + python3 exist.
"""

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
from datetime import datetime, timezone

from gate_common import (  # noqa: E402
    EMPTY_TREES, discover_pattern_files, empty_tree,
    load_patterns)

STATE_NAME = "repo-kit-packet-state.json"
STACK_CAP = 10

REVIEW_GITIGNORE = """\
# Review packets and reviewer feedback are local-only working material:
# generated from this repo's commits, reviewed elsewhere, never committed.
*
!.gitignore
"""

REVIEW_PROMPT = """\
You are reviewing a code change. Be blunt, specific, and concrete.

Check for:
1. Bugs -- logic errors, off-by-one mistakes, wrong assumptions, mishandled
   null/None/empty values, race conditions, resource leaks.
2. Security issues -- injection, exposed secrets, broken auth, unsafe
   deserialization, path traversal.
3. Edge cases -- empty input, huge input, error paths, concurrency.
4. Anything likely to break in production.

For each issue give: the file and line, what is wrong, and a concrete fix.
If a file looks fine, say so in one line -- do not invent problems.
End with a verdict: safe to merge / needs fixes / needs rework.
"""

LANG_BY_EXT = {
    ".py": "python", ".js": "javascript", ".jsx": "jsx", ".ts": "typescript",
    ".tsx": "tsx", ".mjs": "javascript", ".cjs": "javascript", ".go": "go",
    ".rs": "rust", ".java": "java", ".kt": "kotlin", ".rb": "ruby",
    ".php": "php", ".swift": "swift", ".sh": "bash", ".bash": "bash",
    ".zsh": "bash", ".sql": "sql", ".json": "json", ".yaml": "yaml",
    ".yml": "yaml", ".toml": "toml", ".xml": "xml", ".html": "html",
    ".css": "css", ".scss": "scss", ".md": "markdown", ".c": "c",
    ".h": "c", ".cpp": "cpp", ".hpp": "cpp", ".cs": "csharp",
}

STATUS_LABELS = {"A": "added", "M": "modified", "D": "deleted",
                 "R": "renamed", "T": "type-changed"}


def sh(args, cwd):
    return subprocess.run(args, cwd=cwd, capture_output=True,
                          text=True, errors="replace")


def git(args, cwd):
    p = sh(["git", *args], cwd)
    if p.returncode != 0:
        raise RuntimeError("git %s failed:\n%s"
                           % (" ".join(args), p.stderr.strip()))
    return p.stdout


def short(sha):
    return sha[:7]


# ---------------------------------------------------------------- state

def _is_commit(repo, sha):
    p = sh(["git", "cat-file", "-t", sha], repo)
    return p.returncode == 0 and p.stdout.strip() == "commit"


def load_stack(gitdir, repo):
    """Return the stack. Entries are dicts:
    {"sha": ..., "packet": filename-or-None, "ts": iso-or-None},
    oldest first, newest last, at most STACK_CAP entries.

    A state file that exists but cannot be parsed is a LOUD error
    (v0.4.8, secondary review pass 3): up to v0.4.7 corruption was
    silently treated as an empty stack, forgetting the reviewed
    history — the next packet then started at HEAD~1 and the
    unreviewed range in between was covered by no packet, ever.
    Entries naming commits the repo no longer has (rewritten
    history) are still dropped quietly: that is a normal event
    with a visible consequence (the next packet re-covers more),
    not corruption."""
    path = os.path.join(gitdir, STATE_NAME)
    stack = []
    if os.path.exists(path):
        try:
            with open(path, encoding="utf-8") as fh:
                data = json.load(fh)
            entries = data["stack"]
            if not isinstance(entries, list):
                raise ValueError("'stack' is not a list")
        except (ValueError, KeyError, TypeError, OSError) as exc:
            raise RuntimeError(
                "packet state file %s is unreadable or corrupt "
                "(%s) — refusing to guess the reviewed history. "
                "Fix it, or delete it and accept that the next "
                "packet starts from HEAD~1 (or pass --base "
                "explicitly)." % (path, exc))
        for item in entries:
            if isinstance(item, str):
                item = {"sha": item, "packet": None, "ts": None}
            if isinstance(item, dict) and item.get("sha") \
                    and _is_commit(repo, item["sha"]):
                stack.append(item)
    return stack[-STACK_CAP:]


def save_stack(gitdir, stack):
    """Write the stack atomically (tmp + rename): a crash mid-write
    must not leave the truncated file load_stack now refuses."""
    path = os.path.join(gitdir, STATE_NAME)
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump({"stack": stack[-STACK_CAP:]}, fh, indent=1)
        fh.write("\n")
    os.replace(tmp, path)


def commit_line(repo, sha):
    out = git(["log", "-1", "--format=%cs %s", sha], repo).strip()
    return out or short(sha)


# ------------------------------------------------------------- patterns

def find_pattern_files():
    """Every pattern list in force, strict first: $GATE_PATTERNS_FILE
    (possibly several os.pathsep-joined paths), else the tooling
    root's patterns-strict.txt and patterns-relaxed.txt — the one
    discovery rule, gate_common's (v0.4.8 consolidation)."""
    tooling = os.path.dirname(os.path.dirname(
        os.path.realpath(__file__)))
    return discover_pattern_files(
        tooling, os.environ.get("GATE_PATTERNS_FILE"))


def scan_packet(text):
    """Pattern-scan the assembled packet — called BEFORE the packet
    is written, copied or recorded (v0.4.8, secondary review
    pass 3: up to v0.4.7 the scan ran after all three, so the only
    check before sharing happened once the packet was already on
    disk, on the clipboard, and marked reviewed).

    Returns the hits as (tier, number, packet_line), with the
    pattern identity in the GATE's terms — gate_common's loader
    numbers each pattern by its position among the pattern lines
    of its own file, exactly as the gate reports it. Never prints
    matched text.

    Returns None for a refusal by scan failure (v0.4.8 fix pass,
    secondary review major 1 + nit B): loader errors, or no
    patterns loaded from a non-empty paths list, mean the scan
    cannot vouch for the packet, so the caller must refuse it —
    [] is a clean scan only, and the no-paths skip above keeps
    returning [] as before."""
    paths = find_pattern_files()
    if not paths:
        print("Pattern scan: skipped -- no pattern list found "
              "($GATE_PATTERNS_FILE unset, no patterns-strict.txt or "
              "patterns-relaxed.txt at the tooling root). A skip is "
              "not a pass.")
        return []
    patterns, errors = load_patterns(paths)
    print("Pattern scan: %d pattern(s) loaded from %s."
          % (len(patterns), " + ".join(paths)))
    if errors:
        print("Pattern scan: %d pattern(s) could not be compiled "
              "-- refusing the packet: a pattern that cannot be "
              "compiled cannot check the packet, so the scan "
              "cannot vouch for it. Fix the pattern list and "
              "re-run." % len(errors))
        return None
    if not patterns:
        print("Pattern scan: no patterns loaded from %s "
              "-- refusing the packet: the scan cannot vouch "
              "for the packet with no patterns in force. Fix "
              "the pattern list and re-run."
              % " + ".join(paths))
        return None
    lines = text.splitlines()
    hits = []
    for pat in patterns:
        for lineno, line in enumerate(lines, 1):
            if pat["rx"].search(line):
                hits.append((pat["tier"], pat["number"], lineno))
                break
    if hits:
        print("Pattern scan: %d pattern(s) matched: %s"
              % (len(hits), ", ".join(
                  "%s #%d at packet line %d" % h for h in hits)))
    else:
        print("Pattern scan: no matches.")
    return hits


def changed_files(base, head, repo):
    """Return [(status, old_path, new_path)] for base..head. Status in AMDRT."""
    out = git(["diff", "--name-status", "-z", "-M",
               "%s..%s" % (base, head)], repo)
    entries, parts, i = [], out.split("\0"), 0
    while i < len(parts):
        token = parts[i]
        if not token:
            i += 1
            continue
        if token[0] == "R":  # R100<old><new>
            entries.append(("R", parts[i + 1], parts[i + 2]))
            i += 3
        else:
            entries.append((token[0], parts[i + 1], parts[i + 1]))
            i += 2
    return entries


def file_text_at(head, path, repo):
    p = sh(["git", "show", "%s:%s" % (head, path)], repo)
    if p.returncode != 0 or "\0" in p.stdout:
        return None  # submodule, or binary
    return p.stdout


def lang_for(path):
    return LANG_BY_EXT.get(os.path.splitext(path)[1].lower(), "")


def copy_to_clipboard(text):
    if sys.platform == "darwin":
        cmds = [["pbcopy"]]
    elif sys.platform == "win32":
        cmds = [["clip"]]
    else:
        cmds = []
        for c in (["wl-copy"],
                  ["xclip", "-selection", "clipboard"],
                  ["xsel", "--clipboard", "--input"]):
            if shutil.which(c[0]):
                cmds = [c]
                break
        if not cmds:
            return False
    try:
        p = subprocess.run(cmds[0], input=text, capture_output=True,
                           text=True, errors="replace", timeout=15)
        return p.returncode == 0
    except Exception:
        return False


def resolve_base(args, repo, stack, head):
    base = None
    if args.base:
        base = git(["rev-parse", "--verify", args.base], repo).strip()
    elif stack:
        base = stack[-1]["sha"]
    if not base:
        p = sh(["git", "rev-parse", "--verify", "HEAD~1"], repo)
        # The fallback base is the repo's OWN empty tree
        # (v0.4.9, item E — the third emission site, found by
        # the fix-tail review's grep): the SHA-1 form does
        # not resolve on a SHA-256 repo, so a first packet
        # on a single-commit SHA-256 repo named no commits.
        base = p.stdout.strip() if p.returncode == 0 \
            else empty_tree(repo)
    if base not in EMPTY_TREES:
        p = sh(["git", "merge-base", "--is-ancestor", base, "HEAD"], repo)
        if p.returncode != 0:
            raise RuntimeError(
                "base %s is not an ancestor of HEAD (history was "
                "rewritten?). Pass --base explicitly or use --reset."
                % short(base))
    return base


def per_commit_stats(base, head, repo):
    """Return [(sha, subject, stat_text)] oldest-first for base..head."""
    shas = git(["rev-list", "--reverse", "%s..%s" % (base, head)],
               repo).strip().split()
    out = []
    for sha in shas:
        subject = git(["log", "--format=%s", "-n", "1", sha], repo).strip()
        stat = git(["show", "--stat", "--format=", sha], repo).strip()
        out.append((short(sha), subject, stat))
    return out


def diff_block(text, title):
    return "\n## %s\n\n```diff\n%s\n```\n" % (title, text.rstrip())


def _diff_sections(diff):
    """Split a unified diff into per-file sections, each starting
    with its 'diff --git' line. Returns [(path, section_text)] —
    the unit the budget allocation keeps or drops whole."""
    sections = []
    current = []
    path = None
    for line in diff.splitlines(keepends=True):
        if line.startswith("diff --git "):
            if current:
                sections.append((path, "".join(current)))
            current = [line]
            m = re.match(r"diff --git a/(.*) b/(.*)",
                         line.rstrip("\n"))
            path = m.group(2) if m else "?"
        else:
            current.append(line)
    if current:
        sections.append((path, "".join(current)))
    return sections


def assemble(repo, repo_name, branch, base, head, commits, commit_stats,
             entries, diff, full, unc_diff, budget):
    notes = []
    h = ["# Code review packet\n"]
    h.append("- Repo: `%s` (branch `%s`)" % (repo_name, branch))
    if base != head:
        h.append("- Range: `%s..%s`" % (short(base), short(head)))
        if commits:
            h.append("- Commits:")
            h.extend("  - " + c for c in commits.splitlines())
    h.append("- Generated: %s UTC"
             % datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M"))
    h.append("- Tree: `%s` (`git rev-parse HEAD^{tree}` -- the reviewed "
             "tree; compare with the pushed side's tree to confirm "
             "reviewed == pushed)"
             % git(["rev-parse", "HEAD^{tree}"], repo).strip())
    h.append("\n## Instructions for the reviewer\n\n"
             + REVIEW_PROMPT.rstrip() + "\n")
    if commit_stats:
        h.append("\n## Per-commit stats\n")
        for sha, subject, stat in commit_stats:
            h.append("### `%s` %s\n\n```\n%s\n```" % (sha, subject, stat))
    if entries:
        h.append("\n## Changed files (%d)\n" % len(entries))
        for st, old, new in entries:
            if st == "R":
                h.append("- renamed `%s` -> `%s`" % (old, new))
            else:
                h.append("- %s `%s`" % (STATUS_LABELS.get(st, st), new))
    header = "\n".join(h) + "\n"

    # Budget allocation (v0.4.8, secondary review pass 3): the
    # surface that can be COMPLETE takes first claim. When the
    # whole diff fits, it goes first — a delta packet exists to
    # show what changed — and full texts fill what remains. When
    # the diff alone exceeds the budget (a full-history packet),
    # full texts take first claim instead: the final tree is that
    # packet's substance, and a fitted diff still shows the shape
    # of the history. Either way, the fitted surface is truncated
    # only at FILE boundaries (whole per-file sections kept or
    # dropped, with the dropped files named in the packet), and
    # no per-file size cap excludes a file the budget could hold.
    # Up to v0.4.7 the diff took the whole budget first and was
    # cut MID-STREAM — a half-shown file diff reads as complete —
    # while a 20k per-file cap excluded large files from full
    # text regardless of the remaining budget, so the tool
    # structurally could not produce a complete packet for a
    # large range.
    def build_full(budget_left):
        parts = ["\n## Full file contents\n"]
        omitted = []
        for path, text, reason in full:
            if text is None:
                omitted.append((path, reason))
                continue
            block = ("\n### `%s`\n\n```%s\n%s\n```\n"
                     % (path, lang_for(path), text.rstrip()))
            if len(block) <= budget_left:
                parts.append(block)
                budget_left -= len(block)
            else:
                omitted.append((path, "over character budget"))
        if omitted:
            note = ("\n_Full text omitted for: "
                    + ", ".join("`%s` (%s)" % (p, r)
                                for p, r in omitted)
                    + " -- review from the diff above._\n")
            if len(note) > budget_left:
                note = ("\n_Full text omitted for %d file(s) "
                        "-- review from the diff above._\n"
                        % len(omitted))
            parts.append(note)
            budget_left -= len(note)
        return "".join(parts), budget_left

    def build_body(budget_left):
        body = ""
        for title, text in blocks:
            whole = diff_block(text, title)
            if len(whole) <= budget_left:
                body += whole
                budget_left -= len(whole)
                continue
            sections = _diff_sections(text)
            fence = len("\n## %s\n\n```diff\n\n```\n" % title)
            kept, dropped, used = [], [], fence
            for spath, stext in sections:
                if used + len(stext) <= budget_left:
                    kept.append(stext)
                    used += len(stext)
                else:
                    dropped.append(spath)
            if kept:
                body += diff_block("".join(kept), title)
                budget_left -= used
            if dropped:
                # Charge the note against the budget too
                # (v0.4.8 fix pass, secondary review item 18):
                # build_full deducts its omitted-note; this one
                # used to ride free, so the packet could exceed
                # the stated budget by the note's length.
                note = ("\n_%s omitted for: %s -- over the "
                        "character budget; where a file's full "
                        "text appears below, that is its review "
                        "surface._\n"
                        % (title, ", ".join("`%s`" % p
                                            for p in dropped)))
                body += note
                budget_left -= len(note)
                notes.append("%s for %d file(s) omitted from "
                             "the packet (over budget): %s"
                             % (title.lower(), len(dropped),
                                ", ".join(dropped)))
        return body, budget_left

    blocks = [(title, text) for title, text in (
        ("Diff", diff),
        ("Uncommitted changes (not yet committed)", unc_diff))
        if text.strip()]
    remaining = budget - len(header)
    if remaining < 0:
        notes.append("packet header alone exceeds the character "
                     "budget; no diff or file text included")
        remaining = 0
    diff_len = sum(len(diff_block(text, title))
                   for title, text in blocks)
    if blocks and diff_len <= remaining:
        body, remaining = build_body(remaining)
        full_text, remaining = build_full(remaining)
    else:
        full_text, remaining = build_full(remaining)
        body, remaining = build_body(remaining)

    return header + body + full_text, notes


# ------------------------------------------------- plain-language front end

SELECTOR_COUNT = 30


def shortstat_for(repo, sha):
    """One-line change size for a commit: "3 files, +40 -12"."""
    out = git(["show", "--shortstat", "--format=", sha], repo).strip()
    files = re.search(r"(\d+) files? changed", out)
    ins = re.search(r"(\d+) insertions?\(\+\)", out)
    dele = re.search(r"(\d+) deletions?\(-\)", out)
    if not files:
        return "no file changes"
    n = int(files.group(1))
    return "%d file%s, +%s -%s" % (
        n, "" if n == 1 else "s",
        ins.group(1) if ins else "0",
        dele.group(1) if dele else "0")


def recent_commits(repo, count=SELECTOR_COUNT):
    """[(sha, date, subject, shortstat)] newest-first — the
    selector listing's rows. Deterministic for a given HEAD."""
    out = git(["log", "-n", str(count), "--format=%H%x09%cs%x09%s",
               "HEAD"], repo)
    rows = []
    for line in out.splitlines():
        if not line.strip():
            continue
        sha, date, subject = line.split("\t", 2)
        rows.append((sha, date, subject, shortstat_for(repo, sha)))
    return rows


def selector_listing(repo, count=SELECTOR_COUNT):
    """The numbered listing text: commits by headline, never by
    raw hash — the number is the handle the plain surface uses."""
    rows = recent_commits(repo, count)
    lines = ["Recent commits (newest first) — pick one by number:"]
    for i, (sha, date, subject, stat) in enumerate(rows, 1):
        lines.append("  %2d. %s  %s  (%s)" % (i, date, subject, stat))
    return "\n".join(lines) + "\n", rows


def resolve_selector(repo, value):
    """Resolve a front-end commit reference: a bare number is a
    selector number from the current listing (the listing is
    deterministic for a given HEAD, so scripts can rely on it);
    anything else is a git ref. Plain-language errors only."""
    value = value.strip()
    if value.isdigit():
        rows = recent_commits(repo)
        n = int(value)
        if not rows:
            raise RuntimeError(
                "there are no commits to pick from yet.")
        if n < 1 or n > len(rows):
            raise RuntimeError(
                "there is no commit #%d in the listing — it has "
                "%d commit(s). Run `repo-kit packet --list-commits` "
                "to see the choices." % (n, len(rows)))
        return rows[n - 1][0]
    p = sh(["git", "rev-parse", "--verify", value], repo)
    if p.returncode != 0:
        raise RuntimeError(
            "%r is not a commit number from the listing and not a "
            "ref this repo knows. Run `repo-kit packet "
            "--list-commits` to pick by headline, or pass a branch, "
            "tag or commit id." % value)
    return p.stdout.strip()


def pick_commit(repo):
    """Interactive selector: list by headline, read a number.
    Only ever called with a terminal present (checked by the
    caller); the answer comes from /dev/tty when available so a
    piped stdin cannot be mistaken for a person."""
    text, rows = selector_listing(repo)
    sys.stdout.write(text)
    if not rows:
        raise RuntimeError("there are no commits to pick from yet.")
    tty = None
    try:
        tty = open("/dev/tty", "r+", encoding="utf-8")
        stream_in, stream_out = tty, tty
    except OSError:
        stream_in, stream_out = sys.stdin, sys.stdout
    try:
        stream_out.write(
            "Start the packet at which commit? Enter its number "
            "(the packet covers everything AFTER it): ")
        stream_out.flush()
        answer = stream_in.readline().strip()
    finally:
        if tty is not None:
            tty.close()
    if not answer.isdigit():
        raise RuntimeError(
            "%r is not a number from the listing — nothing was "
            "generated. Re-run and enter a number, or use "
            "`repo-kit packet --from N`." % answer)
    return resolve_selector(repo, answer)


def tree_lines(entries):
    """The changed-file tree: paths from the range rendered as an
    indented tree, each file carrying its status label."""
    paths = {}
    for st, old, new in entries:
        label = STATUS_LABELS.get(st, st)
        paths[new] = ("renamed from `%s`" % old) if st == "R" else label
    root = {}
    for path in sorted(paths):
        node = root
        for part in path.split("/"):
            node = node.setdefault(part, {})
    lines = []

    def walk(node, prefix, depth):
        for name in sorted(node):
            is_dir = bool(node[name])
            lines.append("%s- %s%s" % ("  " * depth, name,
                                       "/" if is_dir else ""))
            if is_dir:
                walk(node[name], prefix + [name], depth + 1)
            else:
                full = "/".join(prefix + [name])
                lines[-1] += " (%s)" % paths[full]
    walk(root, [], 0)
    return lines


def _provenance_block(summaries_source):
    """The deterministic/agent split, on the packet's face (ns-27
    (d)): what this tool produced from git data, and what is agent
    work. The tool never writes the summaries itself."""
    if summaries_source:
        summary_line = (
            "- Summaries: AGENT-PRODUCED — supplied by the agent "
            "in `%s` and included verbatim below; this tool did "
            "not write or verify them." % summaries_source)
    else:
        summary_line = (
            "- Summaries: AGENT-PRODUCED — none supplied; the "
            "placeholders in the Summaries section mark where an "
            "agent's summary belongs. This tool does not write "
            "summaries.")
    return "\n".join([
        "## How this packet was produced",
        "",
        "- Commit list, per-commit stats, changed-file tree and "
        "file selection: produced DETERMINISTICALLY by "
        "`repo-kit packet` from this repo's git data.",
        summary_line,
        "- Full file texts are not in an index packet. To see any "
        "file in full, the reviewer names it from the tree: "
        "`repo-kit packet --expand <path>`.",
        "",
    ])


def assemble_index(repo, repo_name, branch, base, head, rows,
                   entries, summaries_text, summaries_source, budget):
    """The index packet (ns-27 (c)): commit list with headlines,
    per-commit stats, the changed-file tree, and the summaries
    section — and NOTHING else, so it can ALWAYS fit the budget.
    Fitting is deterministic elision, stated on the face: stat
    lines go first, then commit entries (oldest kept), then tree
    lines; a final hard trim covers absurd budgets."""
    notes = []
    header = ["# Code review packet — index\n"]
    header.append("- Repo: `%s` (branch `%s`)" % (repo_name, branch))
    header.append("- Range: `%s..%s`" % (short(base), short(head)))
    header.append("- Generated: %s UTC"
                  % datetime.now(timezone.utc).strftime(
                      "%Y-%m-%d %H:%M"))
    header.append("- Tree: `%s` (the reviewed tree)"
                  % git(["rev-parse", "HEAD^{tree}"], repo).strip())
    header.append("- This is an INDEX packet: it maps the range "
                  "and always fits the character budget; full "
                  "texts arrive via expansion (see below).")
    header.append("\n" + _provenance_block(summaries_source))
    header_text = "\n".join(header) + "\n"
    tree = tree_lines(entries)

    def build(with_stats, keep_rows, keep_tree, fit_notes):
        parts = [header_text]
        parts.append("\n## Commits (%d, oldest first)\n"
                     % len(rows))
        shown = rows if keep_rows is None else rows[:keep_rows]
        for sha7, subject, stat in shown:
            parts.append("- `%s` %s" % (sha7, subject))
            if with_stats:
                parts.append("  - %s" % stat)
        if keep_rows is not None and keep_rows < len(rows):
            parts.append("- … and %d more commit(s), elided to "
                         "fit the budget (the range above is "
                         "complete; use a smaller range for their "
                         "entries)" % (len(rows) - keep_rows))
        parts.append("\n## Changed files (%d)\n" % len(entries))
        shown_tree = tree if keep_tree is None else tree[:keep_tree]
        parts.extend(shown_tree)
        if keep_tree is not None and keep_tree < len(tree):
            parts.append("- … and %d more tree line(s), elided to "
                         "fit the budget" % (len(tree) - keep_tree))
        parts.append("\n## Summaries (agent-produced)\n")
        if summaries_text is not None:
            parts.append(summaries_text.rstrip())
        else:
            for sha7, subject, stat in shown:
                parts.append("- `%s` %s — _(no agent summary "
                             "provided for this commit)_"
                             % (sha7, subject))
            if keep_rows is not None and keep_rows < len(rows):
                parts.append("- _(summaries for the elided "
                             "commits are likewise not provided)_")
        if fit_notes:
            parts.append("\n## Fit notes\n")
            for n in fit_notes:
                parts.append("- %s" % n)
        return "\n".join(parts) + "\n"

    text = build(True, None, None, notes)
    if len(text) <= budget:
        return text, notes
    notes.append("per-commit stat lines elided to fit the "
                 "character budget")
    text = build(False, None, None, notes)
    if len(text) <= budget:
        return text, notes
    # The elision notes are appended BEFORE each search: a note
    # is part of the text whose length is being fitted, so the
    # search must run with the final note set in place.
    notes.append("commit entries elided to fit the character "
                 "budget (oldest kept)")
    lo, hi, best = 0, len(rows), None
    while lo <= hi:
        mid = (lo + hi) // 2
        cand = build(False, mid, None, notes)
        if len(cand) <= budget:
            best = cand
            lo = mid + 1
        else:
            hi = mid - 1
    if best is not None:
        return best, notes
    notes.append("changed-file tree elided to fit the character "
                 "budget")
    lo, hi, best = 0, len(tree), None
    while lo <= hi:
        mid = (lo + hi) // 2
        cand = build(False, 0, mid, notes)
        if len(cand) <= budget:
            best = cand
            lo = mid + 1
        else:
            hi = mid - 1
    if best is not None:
        return best, notes
    text = build(False, 0, 0, notes)
    if len(text) > budget:
        marker = "\n[elided to fit the character budget]\n"
        text = text[:max(budget - len(marker), 0)] + marker
    return text, notes


def assemble_expansion(repo, repo_name, at_sha, at_line, wanted,
                       budget):
    """The expansion packet: the named files in full at one
    commit. A file is included whole or named as omitted — never
    cut mid-file (the engine's rule, carried over)."""
    notes = []
    h = ["# Code review packet — expansion\n"]
    h.append("- Repo: `%s`" % repo_name)
    h.append("- Files shown at: %s (`%s`)"
             % (at_line, short(at_sha)))
    h.append("- Generated: %s UTC"
             % datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M"))
    h.append("\n## How this packet was produced\n")
    h.append("- File selection and full texts: produced "
             "DETERMINISTICALLY by `repo-kit packet --expand` "
             "from this repo's git data. No agent-produced "
             "content is in this packet.\n")
    header = "\n".join(h) + "\n"
    parts = [header]
    included, omitted = [], []
    remaining = budget - len(header)
    for path in wanted:
        text = file_text_at(at_sha, path, repo)
        if text is None:
            omitted.append((path, "not a text file at that commit "
                                  "(missing, binary or submodule)"))
            continue
        block = ("\n### `%s`\n\n```%s\n%s\n```\n"
                 % (path, lang_for(path), text.rstrip()))
        if len(block) <= remaining:
            parts.append(block)
            remaining -= len(block)
            included.append(path)
        else:
            omitted.append((path, "over character budget — "
                                  "request it on its own"))
    if omitted:
        note = ("\n_Full text omitted for: "
                + ", ".join("`%s` (%s)" % (p, r) for p, r in omitted)
                + "._\n")
        parts.append(note)
        notes.append("expansion omitted %d file(s): %s"
                     % (len(omitted),
                        ", ".join(p for p, _ in omitted)))
    return "".join(parts), included, omitted, notes


# ------------------------------------------------- fresh reviewer packet

FRESH_REVIEW_PROMPT = """\
You are a fresh reviewer: you have not seen this project before, and
this packet is your orientation. It states where the project STANDS,
not what changed recently.

Check for:
1. Stale records -- does the stated status (finished / open /
   deferred, known gaps) match what the codebase map and the
   decision records imply? A record that disagrees with the code
   is a finding, not a detail.
2. Decisions -- do the accepted ADRs still describe the project
   as it stands? Name any decision the current state appears to
   contradict or quietly supersede.
3. Gaps and risks -- what is blocked, undecided, or deferred, and
   what does deferring it cost? Name anything the packet does not
   mention that a project in this state would normally need.
4. Next steps -- are the open steps the right ones, in the right
   order, for the stated purpose?

Be blunt, specific, and concrete. Where the packet names material
it could not fit, ask for it by its expansion path rather than
guessing at its contents.
End with a verdict: oriented / oriented with gaps / not oriented
(say what is missing).
"""

_PLAN_STEP_RX = re.compile(
    r"^- \[(?P<done>[ x])\] (?P<id>[A-Za-z]+-\d+) · (?P<text>.*)$")
_HEADLINE_CAP = 200


def _read_committed(repo, head, rel):
    """A file's text in the committed tree at head, or None --
    the fresh packet's only source (ns-41, Major 4; owner
    ruling 2026-12-08, option (a)): the header stamps HEAD and
    HEAD^{tree}, so the contents must be that tree's. Working-
    tree files are never read, and uncommitted edits stay
    invisible, exactly as in the diff packets."""
    return file_text_at(head, rel, repo)


def _list_committed(repo, head, sub=None):
    """Names of the blob entries directly under sub (the repo
    root when sub is None) in the committed tree at head;
    [] when sub is absent from that tree."""
    tree = head if sub is None else "%s:%s" % (head, sub)
    p = sh(["git", "ls-tree", tree], repo)
    if p.returncode != 0:
        return []
    names = []
    for line in p.stdout.splitlines():
        meta, _, name = line.partition("\t")
        parts = meta.split()
        if len(parts) >= 2 and parts[1] == "blob" and name:
            names.append(name)
    return names


def _flat_yaml(text):
    """Tiny parser for the flat project descriptor (no nested
    maps) -- the same shape tools/render_dashboard.py reads."""
    data = {}
    lines = text.splitlines()
    i = 0
    while i < len(lines):
        line = lines[i]
        i += 1
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        m = re.match(r"^([a-z_]+):\s*(.*)$", line)
        if not m:
            continue
        key, val = m.group(1), m.group(2).strip()
        if val in (">-", ">"):
            buf = []
            while i < len(lines) and (lines[i].startswith("  ")
                                      or not lines[i].strip()):
                buf.append(lines[i].strip())
                i += 1
            val = " ".join(buf).strip()
        data[key] = val.strip("'\"")
    return data


def _parse_plan_steps(text):
    """PLAN.md -> [{section, id, done, text, blocked_by}], with
    indented continuation lines joined (the dashboard's rules)."""
    steps = []
    current = None
    step = None
    for line in text.splitlines():
        h = re.match(r"^## (.+)$", line)
        if h:
            current = h.group(1).strip()
            step = None
            continue
        m = _PLAN_STEP_RX.match(line)
        if m and current:
            step = {"section": current, "id": m.group("id"),
                    "done": m.group("done") == "x",
                    "text": m.group("text").strip(),
                    "blocked_by": None}
            steps.append(step)
            continue
        c = re.match(r"^\s+(\S.*)$", line)
        if c and step is not None:
            t = c.group(1).strip()
            b = re.search(r"blocked-by:\s*(\S+)", t)
            if b:
                step["blocked_by"] = b.group(1)
            else:
                step["text"] += " " + t
    return steps


def _headline(text):
    """A step's headline: its text capped, the cap marked -- an
    excerpt, never a silent cut. Full text lives in PLAN.md."""
    if len(text) <= _HEADLINE_CAP:
        return text
    return text[:_HEADLINE_CAP].rstrip() + " …"


def _is_deferred(step):
    t = step["text"].lower()
    return "deferred" in t or "queued" in t


def _load_adrs(repo, head):
    """[(id, title, status, date, raw_text, parsed)] from adr/
    in the committed tree at head, in filename order; the
    ADR-000 template is not a decision."""
    out = []
    for name in sorted(_list_committed(repo, head, "adr")):
        if not re.match(r"ADR-\d+\.json$", name):
            continue
        raw = _read_committed(repo, head, os.path.join("adr", name))
        if raw is None:
            continue
        try:
            data = json.loads(raw)
        except ValueError:
            data = None
        if data is not None and data.get("id") == "ADR-000":
            continue  # the template
        out.append({
            "file": os.path.join("adr", name), "raw": raw,
            "data": data,
            "id": (data or {}).get("id", name[:-5]),
            "title": (data or {}).get("title",
                                      "(unreadable as JSON)"),
            "status": (data or {}).get("status", "unknown"),
            "date": (data or {}).get("date", "")})
    return out


def _check_lines(repo, head):
    """How to run this repo's checks, from the surfaces that
    declare them in the committed tree at head -- named, never
    invented."""
    lines = []
    toml = _read_committed(repo, head, "repo-kit.toml")
    if toml:
        for key in ("format-check", "lint", "build", "test",
                    "custom"):
            m = re.search(r'^%s\s*=\s*(?:"([^"]+)"|\'([^\']+)\')'
                          % re.escape(key), toml, re.M)
            if m:
                lines.append("- %s (declared in `repo-kit.toml`): "
                             "`%s`" % (key, m.group(1) or m.group(2)))
    if "run_tests.sh" in _list_committed(repo, head, "tests"):
        lines.append("- Test suite: `bash tests/run_tests.sh`")
    mk = _read_committed(repo, head, "Makefile")
    if mk:
        for target in ("test", "check", "lint"):
            if re.search(r"^%s\s*:" % target, mk, re.M):
                lines.append("- Makefile: `make %s`" % target)
    if not lines:
        lines.append("- No check commands are declared in the "
                     "surfaces this tool reads (`repo-kit.toml`, "
                     "`tests/run_tests.sh`, `Makefile`) -- ask the "
                     "project, do not guess.")
    return lines


def assemble_fresh(repo, repo_name, branch, head, stack, budget):
    """The fresh reviewer packet (ns-41): a bounded orientation
    packet. Deterministic parts only -- status excerpts, the ADR
    index, file texts -- and no agent-produced content: where a
    summary would go, the packet says the tool does not write
    one. Every source is read from the committed tree at head
    (Major 4, owner ruling 2026-12-08): the header's HEAD /
    HEAD^{tree} stamp is the tree the contents came from, and
    uncommitted edits are invisible. Optional blocks are
    fitted in a stated priority order; anything that does not
    fit is named, with its expansion path, in the closing
    section. Returns (text, notes)."""
    notes = []
    head_line = commit_line(repo, head)
    if stack:
        top = stack[-1]
        anchor = ("`%s` — %s" % (short(top["sha"]),
                                 commit_line(repo, top["sha"])))
    else:
        anchor = "none set"

    h = ["# Code review packet — fresh reviewer\n"]
    h.append("- Repo: `%s` (branch `%s`)" % (repo_name, branch))
    h.append("- Project state at: %s (`%s`)" % (head_line, short(head)))
    h.append("- Generated: %s UTC"
             % datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M"))
    h.append("- Tree: `%s` (`git rev-parse HEAD^{tree}`)"
             % git(["rev-parse", "HEAD^{tree}"], repo).strip())
    h.append("- Contents: the committed tree at the commit "
             "above -- uncommitted working-tree changes are "
             "NOT included.")
    h.append("- This is a FRESH REVIEWER packet: an orientation to "
             "where the project stands, not a diff review of a "
             "commit range.")
    h.append("- Last review point: %s. This packet does NOT move "
             "it." % anchor)
    h.append("\n## How this packet was produced\n")
    h.append("- Status, the decision index, check commands and "
             "file selection: produced DETERMINISTICALLY by "
             "`repo-kit packet --fresh-reviewer` from the "
             "committed tree at the commit above (the project "
             "descriptor, `PLAN.md`, `adr/`, the codebase map, "
             "as committed there).")
    h.append("- Agent-produced content: NONE. This tool does not "
             "write summaries or assessments; status headlines "
             "below are mechanical excerpts of `PLAN.md` step "
             "lines (capped at %d characters, the cap marked "
             "with …), not paraphrases." % _HEADLINE_CAP)
    h.append("\n## Instructions for the reviewer\n\n"
             + FRESH_REVIEW_PROMPT.rstrip() + "\n")

    # (a) Status -------------------------------------------------
    h.append("\n## Status\n")
    desc = None
    for cand in ("project.public.yaml", "project.yaml"):
        raw = _read_committed(repo, head, cand)
        if raw is not None:
            desc = _flat_yaml(raw)
            h.append("### Purpose (from `%s`)\n" % cand)
            for key, label in (("name", "Project"), ("status",
                               "Status"), ("tagline", "Tagline"),
                               ("summary", "Summary")):
                if desc.get(key):
                    h.append("- %s: %s" % (label, desc[key]))
            break
    if desc is None:
        readme = _read_committed(repo, head, "README.md")
        para = []
        if readme:
            for line in readme.splitlines():
                if line.startswith("#"):
                    continue
                if not line.strip():
                    if para:
                        break
                    continue
                para.append(line.strip())
        if para:
            h.append("### Purpose (first paragraph of `README.md`)\n")
            h.append(" ".join(para))
        else:
            h.append("- Purpose: no project descriptor "
                     "(`project.public.yaml`) and no usable "
                     "`README.md` paragraph found -- the packet "
                     "does not invent one.")
    plan_raw = _read_committed(repo, head, "PLAN.md")
    steps = _parse_plan_steps(plan_raw) if plan_raw is not None else []
    if plan_raw is None:
        h.append("\n- No `PLAN.md` found: finished / open / "
                 "deferred state cannot be stated from plan "
                 "records, and none is claimed.")
    else:
        finished = [s for s in steps if s["done"]]
        deferred = [s for s in steps if not s["done"]
                    and _is_deferred(s)]
        open_steps = [s for s in steps if not s["done"]
                      and not _is_deferred(s)
                      and s["section"] != "Open decisions"]
        decisions = [s for s in steps if not s["done"]
                     and s["section"] == "Open decisions"]
        blocked = [s for s in steps if not s["done"]
                   and s["blocked_by"]]

        def step_list(title, rows, empty):
            h.append("\n### %s (%d)\n" % (title, len(rows)))
            if not rows:
                h.append("- %s" % empty)
            for s in rows:
                extra = (" (blocked-by: %s)" % s["blocked_by"]
                         if s["blocked_by"] else "")
                h.append("- `%s` %s%s" % (s["id"], _headline(s["text"]),
                                          extra))
        step_list("Finished", finished, "none recorded as done.")
        step_list("In progress / open", open_steps,
                  "none recorded as open.")
        step_list("Deferred", deferred, "none recorded as deferred.")
        h.append("\n### Known gaps\n")
        if blocked or decisions:
            for s in blocked:
                h.append("- `%s` is blocked-by %s: %s"
                         % (s["id"], s["blocked_by"],
                            _headline(s["text"])))
            for s in decisions:
                h.append("- Open decision `%s`: %s"
                         % (s["id"], _headline(s["text"])))
            h.append("- These are the gaps PLAN.md itself records "
                     "(blocked steps and open decisions); the "
                     "packet claims no others.")
        else:
            h.append("- None recorded in `PLAN.md` (no blocked "
                     "steps, no open decisions) -- that is a "
                     "statement about the records, not a claim "
                     "that the project has no gaps.")

    # (b) Decision index ----------------------------------------
    adrs = _load_adrs(repo, head)
    h.append("\n## Decisions — index (`adr/`)\n")
    if not adrs:
        h.append("- No decision records found in `adr/`.")
    for a in adrs:
        h.append("- `%s` (%s%s) %s — `%s`"
                 % (a["id"], a["status"],
                    ", " + a["date"] if a["date"] else "",
                    a["title"], a["file"]))

    # (d, commands half) Checks ---------------------------------
    h.append("\n## Checks and verification\n")
    h.extend(_check_lines(repo, head))
    snap_rel = None
    for cand in ("STATE.md", os.path.join("_site", "STATE.md")):
        if _read_committed(repo, head, cand) is not None:
            snap_rel = cand
            break
    if snap_rel:
        h.append("- Latest verification snapshot available: "
                 "`%s` (included in full below if it fits; "
                 "otherwise named at the end)." % snap_rel)
    else:
        h.append("- Latest verification snapshot: none found "
                 "(`STATE.md` / `_site/STATE.md`) -- no snapshot "
                 "is claimed.")
    map_rel = os.path.join("dev-resources", "codebase-map.md")
    map_raw = _read_committed(repo, head, map_rel)
    if map_raw is not None:
        h.append("- Codebase map: `%s` (included in full below "
                 "if it fits; otherwise named at the end)."
                 % map_rel)
    else:
        h.append("- Codebase map: none at `%s` -- run "
                 "`repo-kit map` to create one; none is claimed "
                 "here." % map_rel)

    # (e) Review instructions + expansion path -------------------
    h.append("\n## Getting more\n")
    h.append("- Anything named at the end of this packet as not "
             "included can be requested in full at the commit "
             "above: `repo-kit packet --expand <path>`.")
    h.append("- A diff review of recent work is a different "
             "packet: `repo-kit packet` covers everything since "
             "the last review point.")
    h.append("- Once you are oriented, the last review point is "
             "normally set to the commit above "
             "(`repo-kit packet --set-base HEAD`), so subsequent "
             "packets are deltas from here.")
    mandatory = "\n".join(h) + "\n"

    # Optional blocks, in budget priority order: verification
    # snapshot, codebase map, accepted ADRs in full (index
    # order), planning documents in full (PLAN.md first, then
    # the other root-level Markdown documents, sorted; README.md
    # is not a planning document -- its opening already served
    # as the purpose fallback above).
    items = []  # (label, block, expand_path)
    if snap_rel:
        items.append(("verification snapshot `%s`" % snap_rel,
                      "\n## Verification snapshot — `%s` (in full)\n\n"
                      "````\n%s\n````\n"
                      % (snap_rel, _read_committed(repo, head, snap_rel).rstrip()),
                      snap_rel))
    if map_raw is not None:
        items.append(("codebase map `%s`" % map_rel,
                      "\n## Codebase map — `%s` (in full)\n\n````\n%s\n````\n"
                      % (map_rel, map_raw.rstrip()), map_rel))
    for a in adrs:
        if a["status"] == "accepted":
            items.append(("decision record `%s` (%s)"
                          % (a["file"], a["id"]),
                          "\n## Decision record — `%s` %s (in full)\n\n"
                          "````json\n%s\n````\n"
                          % (a["id"], a["title"], a["raw"].rstrip()),
                          a["file"]))
    plan_docs = []
    if plan_raw is not None:
        plan_docs.append("PLAN.md")
    for name in sorted(_list_committed(repo, head)):
        if name.endswith(".md") and name not in ("PLAN.md",
                                                 "README.md"):
            plan_docs.append(name)
    unreadable = []  # (label, path): committed but not text
    for rel in plan_docs:
        raw = _read_committed(repo, head, rel)
        if raw is None:
            # A committed blob that is not text (a binary file
            # under a .md name): name it in the closing section
            # instead of crashing on it (reviewer nit, folded
            # in after the v0.5.1 confirmation).
            unreadable.append(("planning document `%s`" % rel, rel))
            continue
        items.append(("planning document `%s`" % rel,
                      "\n## Planning document — `%s` (in full)\n\n"
                      "````\n%s\n````\n" % (rel, raw.rstrip()), rel))

    def not_included(omitted):
        if not omitted and not unreadable:
            return ("\n## Not included\n\n- Nothing was omitted: "
                    "every part named above is in this packet "
                    "in full.\n")
        parts = ["\n## Not included — and how to get it\n"]
        if omitted:
            parts.append("The following did not fit the character "
                         "budget (%d). Each is named with its "
                         "expansion path; nothing was truncated "
                         "silently or cut mid-file.\n" % budget)
            for label, _block, path in omitted:
                parts.append("- %s — over the character budget. "
                             "Expansion: `repo-kit packet "
                             "--expand %s`" % (label, path))
        for label, _path in unreadable:
            parts.append("- %s — not text: the committed file "
                         "is binary, so it cannot be reproduced "
                         "in this packet. It is named here so its "
                         "absence is not silent; read it in the "
                         "repo at the commit above." % label)
        return "\n".join(parts) + "\n"

    included, omitted = [], []
    for i, item in enumerate(items):
        rest = items[i + 1:]
        tentative_omitted = omitted + rest
        cand = (mandatory + "".join(b for _l, b, _p in included)
                + item[1] + not_included(tentative_omitted))
        if len(cand) <= budget:
            included.append(item)
        else:
            omitted.append(item)
    text = (mandatory + "".join(b for _l, b, _p in included)
            + not_included(omitted))
    if len(text) > budget:
        marker = "\n[elided to fit the character budget]\n"
        text = text[:max(budget - len(marker), 0)] + marker
        notes.append("even the mandatory orientation sections "
                     "exceed the character budget; the packet "
                     "was hard-trimmed -- raise --budget for a "
                     "complete one")
    for label, _b, _p in omitted:
        notes.append("%s omitted (over the character budget) -- "
                     "named in the packet with its expansion path"
                     % label)
    for label, _p in unreadable:
        notes.append("%s omitted (not text -- the committed "
                     "file is binary) -- named in the packet"
                     % label)
    return text, notes


def ensure_review_dirs(repo):
    """Create review/packets + review/feedback and the nested
    .gitignore that keeps the whole folder local-only."""
    review = os.path.join(repo, "review")
    os.makedirs(os.path.join(review, "packets"), exist_ok=True)
    os.makedirs(os.path.join(review, "feedback"), exist_ok=True)
    gi = os.path.join(review, ".gitignore")
    if not os.path.exists(gi):
        with open(gi, "w", encoding="utf-8") as fh:
            fh.write(REVIEW_GITIGNORE)
    return review


def main(argv=None):
    ap = argparse.ArgumentParser(
        description="Build a review packet: one self-contained markdown "
                    "file covering a commit range (commit list, stats, "
                    "diff, full changed-file texts), ready to hand to "
                    "any reviewer.",
        epilog="State: .git/repo-kit-packet-state.json in the repo "
               "(the last review point and the packet history) and "
               "the packets under review/packets/ in the repo.")
    ap.add_argument("--repo", default=".",
                    help="repo path (default: current directory)")
    ap.add_argument("--base", default=None,
                    help="start the packet at this ref instead of where "
                         "the last packet ended (any commit, tag or "
                         "branch; applies to this packet only)")
    ap.add_argument("--out", default=None,
                    help="output file (default: a timestamped file "
                         "under review/packets/ in the repo; '-' = stdout)")
    ap.add_argument("--copy", dest="copy", action="store_true", default=True,
                    help="copy packet to clipboard (default on)")
    ap.add_argument("--no-copy", dest="copy", action="store_false",
                    help="do not copy to clipboard")
    ap.add_argument("--budget", type=int, default=100_000,
                    help="max packet size in characters (default 100000)")
    ap.add_argument("--include-uncommitted", action="store_true",
                    help="also include uncommitted working-tree changes")
    ap.add_argument("--history", action="store_true",
                    help="list the remembered packet endpoints "
                         "(oldest first) and exit")
    ap.add_argument("--rollback", type=int, default=None, metavar="N",
                    help="rewind the memory by N packets and exit, so "
                         "the next packet re-covers what those packets "
                         "covered (for a packet generated but never sent)")
    ap.add_argument("--reset", action="store_true",
                    help="forget all remembered packet endpoints and "
                         "exit; the next packet covers only the most "
                         "recent commit")
    # The plain-language front end (ns-27): the same engine, a
    # surface that never asks for a raw hash.
    ap.add_argument("--list-commits", action="store_true",
                    help="list recent commits numbered, by headline "
                         "(subject, date, short stat), and exit — "
                         "the listing --from and --pick pick from")
    ap.add_argument("--pick", action="store_true",
                    help="choose the packet's starting commit from "
                         "the numbered headline listing (needs a "
                         "terminal; the flag equivalent of the "
                         "choice is --from N)")
    ap.add_argument("--from", dest="from_ref", default=None,
                    metavar="N|REF",
                    help="start the packet at this commit: a number "
                         "from --list-commits, or any ref (branch, "
                         "tag, commit id)")
    ap.add_argument("--show-base", action="store_true",
                    help="show the last review point — the commit "
                         "the next packet will start after — in "
                         "plain language, and exit")
    ap.add_argument("--set-base", dest="set_base", default=None,
                    metavar="N|REF",
                    help="set the last review point: record this "
                         "commit (a listing number or any ref) as "
                         "already reviewed, so the next packet "
                         "starts after it, and exit")
    ap.add_argument("--index", action="store_true",
                    help="produce the index packet (commit list, "
                         "stats, changed-file tree, summaries) "
                         "instead of the full packet — the index "
                         "always fits the character budget")
    ap.add_argument("--full", action="store_true",
                    help="produce the classic full packet even "
                         "when it exceeds the budget allocation "
                         "(the default is size-aware: an index "
                         "packet is produced when the full packet "
                         "cannot fit)")
    ap.add_argument("--summaries", default=None, metavar="FILE",
                    help="a file holding agent-written summaries "
                         "to include in the index packet's "
                         "Summaries section, labeled agent-produced")
    ap.add_argument("--fresh-reviewer", action="store_true",
                    help="produce a fresh reviewer packet: a bounded "
                         "orientation packet on where the project "
                         "stands (status, decisions, planning "
                         "documents, codebase map, checks) for a "
                         "reviewer who has not seen the project; "
                         "does not advance the last review point "
                         "and needs none set")
    ap.add_argument("--expand", nargs="+", default=None,
                    metavar="PATH",
                    help="produce an expansion packet holding the "
                         "named files in full at --at (default "
                         "HEAD) and exit; does not advance the "
                         "reviewed stack")
    ap.add_argument("--at", dest="at_ref", default=None, metavar="REF",
                    help="the commit --expand reads files at "
                         "(default: HEAD)")
    args = ap.parse_args(argv)

    ops = sum([bool(args.history), args.rollback is not None,
               bool(args.reset), bool(args.list_commits),
               bool(args.show_base), args.set_base is not None,
               bool(args.fresh_reviewer),
               args.expand is not None])
    if ops > 1:
        print("error: --history, --rollback, --reset, --list-commits, "
              "--show-base, --set-base, --fresh-reviewer and "
              "--expand are mutually exclusive operations -- pick "
              "one.", file=sys.stderr)
        return 2
    if args.fresh_reviewer and (args.base or args.from_ref is not None
                                or args.pick or args.index or args.full
                                or args.summaries
                                or args.include_uncommitted):
        print("error: --fresh-reviewer orients on the whole "
              "project as it stands; it takes no commit range or "
              "packet shape -- drop --base/--from/--pick/--index/"
              "--full/--summaries/--include-uncommitted.",
              file=sys.stderr)
        return 2
    selectors = sum([bool(args.base), args.from_ref is not None,
                     bool(args.pick)])
    if selectors > 1:
        print("error: --base, --from and --pick each choose the "
              "packet's starting commit -- pick one.", file=sys.stderr)
        return 2
    if args.index and args.full:
        print("error: --index and --full are opposite packet "
              "shapes -- pick one.", file=sys.stderr)
        return 2

    try:
        repo = git(["rev-parse", "--show-toplevel"], args.repo).strip()
    except RuntimeError:
        raise SystemExit("error: not inside a git repository")

    gitdir = git(["rev-parse", "--absolute-git-dir"], args.repo).strip()
    state_path = os.path.join(gitdir, STATE_NAME)
    head = git(["rev-parse", "HEAD"], repo).strip()
    branch = sh(["git", "rev-parse", "--abbrev-ref", "HEAD"],
                repo).stdout.strip()
    stack = load_stack(gitdir, repo)

    if args.fresh_reviewer:
        text, fnotes = assemble_fresh(
            repo, os.path.basename(repo), branch, head, stack,
            args.budget)
        scan = scan_packet(text)
        if scan is None:
            print("Fresh reviewer packet REFUSED: the pattern "
                  "scan could not vouch for it (cause named "
                  "above). Nothing was written or copied.")
            return 1
        if scan:
            print("Fresh reviewer packet REFUSED: the assembled "
                  "packet contains pattern matches (named above). "
                  "Nothing was written or copied.")
            return 1
        if args.out == "-":
            sys.stdout.write(text)
            out = "-"
        elif args.out:
            out = args.out
            with open(out, "w", encoding="utf-8") as fh:
                fh.write(text)
        else:
            review = ensure_review_dirs(repo)
            stamp = datetime.now(timezone.utc).strftime(
                "%Y%m%d-%H%M%S")
            out = os.path.join(
                review, "packets",
                "packet-%s-fresh-%s.md" % (stamp, short(head)))
            with open(out, "w", encoding="utf-8") as fh:
                fh.write(text)
        copied = copy_to_clipboard(text) if args.copy else False
        print("Fresh reviewer packet ready: %s (%s chars)"
              % (out if out != "-" else "stdout", f"{len(text):,}"))
        print("It orients a cold reviewer on where the project "
              "stands at %s; it is not a diff review."
              % short(head))
        for n in fnotes:
            print("Note: %s" % n)
        if stack:
            print("The last review point did not move: the next "
                  "packet still starts after %s (%s)."
                  % (short(stack[-1]["sha"]),
                     commit_line(repo, stack[-1]["sha"])))
        else:
            print("The last review point did not move: none is "
                  "set, and this packet sets none.")
        print("Next step: once the reviewer is oriented, set "
              "the last review point to this commit with "
              "`repo-kit packet --set-base HEAD` so subsequent "
              "packets are deltas.")
        if copied:
            print("Clipboard: copied.")
        elif args.copy:
            print("Clipboard: not copied (no clipboard tool "
                  "found) -- use the file.")
        return 0

    if args.list_commits:
        text, _rows = selector_listing(repo)
        sys.stdout.write(text)
        print("Use a number with --from (repo-kit packet --from N), "
              "or let --pick ask you.")
        return 0

    if args.show_base:
        if stack:
            top = stack[-1]
            print("Last review point: the next packet starts "
                  "after this commit:")
            print("  %s  %s"
                  % (short(top["sha"]), commit_line(repo, top["sha"])))
            if top.get("packet"):
                print("  Set by the packet generated %s (%s)."
                      % (top.get("ts") or "at an unrecorded time",
                         top["packet"]))
            elif top.get("ts"):
                print("  Set directly (--set-base) at %s."
                      % top["ts"])
            print("Everything up to and including it counts as "
                  "already reviewed. Change it with --set-base, "
                  "inspect the whole memory with --history.")
        elif os.path.exists(state_path):
            print("The last review point was cleared (--reset): "
                  "the next packet covers only the most recent "
                  "commit (HEAD~1), or the range --base/--from "
                  "names.")
        else:
            print("No last review point is set yet — no packet "
                  "has been recorded for this repo, so there is "
                  "nothing for a 'since the last packet' range to "
                  "start from.")
            print("Set one with `repo-kit packet --set-base N` "
                  "(pick N from --list-commits), or start one "
                  "packet at a chosen commit with --from.")
        return 0

    if args.set_base is not None:
        sha = resolve_selector(repo, args.set_base)
        if sha not in EMPTY_TREES:
            p = sh(["git", "merge-base", "--is-ancestor", sha,
                    "HEAD"], repo)
            if p.returncode != 0:
                print("error: that commit is not an ancestor of "
                      "HEAD (history was rewritten?) — the last "
                      "review point must be a commit this branch "
                      "already contains.", file=sys.stderr)
                return 2
        save_stack(gitdir, [{
            "sha": sha, "packet": None,
            "ts": datetime.now(timezone.utc).strftime(
                "%Y-%m-%dT%H:%M:%SZ")}])
        print("Last review point set: the next packet starts "
              "after")
        print("  %s  %s" % (short(sha), commit_line(repo, sha)))
        print("The memory lives in %s (inside .git — never "
              "committed)." % state_path)
        print("Next step: run `repo-kit packet` to build the "
              "packet since this point.")
        return 0

    if args.expand is not None:
        at_sha = (git(["rev-parse", "--verify", args.at_ref], repo)
                  .strip() if args.at_ref else head)
        at_line = commit_line(repo, at_sha)
        text, included, omitted, enotes = assemble_expansion(
            repo, os.path.basename(repo), at_sha, at_line,
            args.expand, args.budget)
        if not included:
            print("error: none of the named files could be "
                  "included — nothing was written:", file=sys.stderr)
            for path, reason in omitted:
                print("  %s: %s" % (path, reason), file=sys.stderr)
            print("Check the paths against the index packet's "
                  "tree, and that the files exist at %s."
                  % short(at_sha), file=sys.stderr)
            return 2
        scan = scan_packet(text)
        if scan is None:
            print("Expansion REFUSED: the pattern scan could not "
                  "vouch for it (cause named above). Nothing was "
                  "written or copied.")
            return 1
        if scan:
            print("Expansion REFUSED: the assembled expansion "
                  "contains pattern matches (named above). "
                  "Nothing was written or copied.")
            return 1
        review = ensure_review_dirs(repo)
        stamp = datetime.now(timezone.utc).strftime("%Y%m%d-%H%M%S")
        out = os.path.join(
            review, "packets",
            "packet-%s-expand-%s.md" % (stamp, short(at_sha)))
        with open(out, "w", encoding="utf-8") as fh:
            fh.write(text)
        copied = copy_to_clipboard(text) if args.copy else False
        print("Expansion packet ready: %s (%s chars)"
              % (out, f"{len(text):,}"))
        print("Files in full at %s: %s"
              % (short(at_sha), ", ".join(included)))
        for n in enotes:
            print("Note: %s" % n)
        print("It supplements the packet whose range ends at "
              "that commit; the reviewed stack did not advance.")
        if copied:
            print("Clipboard: copied.")
        elif args.copy:
            print("Clipboard: not copied (no clipboard tool "
                  "found) -- use the file.")
        return 0

    if args.history:
        if not stack:
            print("No packets recorded yet -- the memory is empty. "
                  "The next packet starts from the most recent commit "
                  "(HEAD~1), or from --base if given.")
            return 0
        print("Remembered packet endpoints (oldest first; the next "
              "packet starts after #%d):" % len(stack))
        for i, item in enumerate(stack, 1):
            extra = "  [%s]" % item["packet"] if item.get("packet") else ""
            print("  #%d  %s  %s%s"
                  % (i, short(item["sha"]), commit_line(repo, item["sha"]),
                     extra))
        return 0

    if args.rollback is not None:
        n = args.rollback
        if n < 1:
            print("error: --rollback needs a count of at least 1.",
                  file=sys.stderr)
            return 2
        if not stack:
            print("error: nothing to roll back -- no packets are "
                  "recorded for this repo.", file=sys.stderr)
            return 2
        if n > len(stack):
            print("error: cannot roll back %d packet(s) -- only %d "
                  "endpoint(s) are remembered (oldest: %s)."
                  % (n, len(stack), short(stack[0]["sha"])),
                  file=sys.stderr)
            return 2
        dropped = stack[-n:]
        stack = stack[:-n]
        save_stack(gitdir, stack)
        print("Rolled back %d packet(s): %s"
              % (n, ", ".join(short(d["sha"]) for d in dropped)))
        if stack:
            print("The next packet will start after %s (%s)."
                  % (short(stack[-1]["sha"]),
                     commit_line(repo, stack[-1]["sha"])))
        else:
            print("The memory is now empty -- the next packet starts "
                  "from the most recent commit (HEAD~1), or from "
                  "--base if given.")
        return 0

    if args.reset:
        # An explicitly CLEARED memory is recorded as an empty
        # stack, not a deleted file (ns-27): the file's existence
        # is what distinguishes "the user deliberately cleared
        # the base" (HEAD~1 fallback, as documented) from "no
        # base was ever set" (the plain-language refusal below).
        save_stack(gitdir, [])
        print("Forgot all remembered packet endpoints. The next packet "
              "starts from the most recent commit (HEAD~1), or from "
              "--base if given.")
        return 0

    # Front-end base selection (ns-27): --from resolves a listing
    # number or a ref; --pick asks on the terminal. Both feed the
    # same engine path --base uses. Whether the caller arrived
    # via the front end or via an explicit --base decides the
    # packet SHAPE below: --base is the power-user path and its
    # output never changes shape on its own.
    explicit_base = bool(args.base)
    if args.pick:
        if not sys.stdin.isatty():
            print("error: --pick needs a terminal to show the "
                  "listing. In a script, pick by number instead: "
                  "`repo-kit packet --list-commits` to see the "
                  "choices, then `repo-kit packet --from N`.",
                  file=sys.stderr)
            return 2
        args.base = pick_commit(repo)
    elif args.from_ref is not None:
        args.base = resolve_selector(repo, args.from_ref)

    if not args.base and not stack and not os.path.exists(state_path):
        # No last review point was ever set and no state file
        # exists: refuse in plain language rather than silently
        # covering only the last commit (ns-27).
        print("No last review point is set yet — there is no "
              "last packet for this packet to start after, and "
              "guessing would silently cover only the most "
              "recent commit.", file=sys.stderr)
        print("Pick a starting point, one of:", file=sys.stderr)
        print("  repo-kit packet --pick            (choose from "
              "a headline listing)", file=sys.stderr)
        print("  repo-kit packet --from N          (a number "
              "from --list-commits)", file=sys.stderr)
        print("  repo-kit packet --set-base N      (record the "
              "last review point now; future packets start there)",
              file=sys.stderr)
        print("  repo-kit packet --base REF        (the "
              "power-user path)", file=sys.stderr)
        return 2

    base = resolve_base(args, repo, stack, head)
    unc_diff = (git(["diff", "--no-color", "-M", "HEAD"], repo)
                if args.include_uncommitted else "")

    if base == head and not unc_diff.strip():
        print("Nothing new since the last review point. "
              "(--rollback N to re-cover a previous range, --reset to "
              "forget the memory, --base REF for a custom range)")
        return 0

    commits = (git(["log", "--oneline", "%s..%s" % (base, head)], repo).strip()
               if base != head else "")
    commit_stats = (per_commit_stats(base, head, repo) if base != head else [])
    diff = (git(["diff", "--no-color", "-M", "%s..%s" % (base, head)], repo)
            if base != head else "")
    entries = changed_files(base, head, repo) if base != head else []

    full = []
    for st, old, new in entries:
        if st == "D":
            full.append((new, None, "deleted"))
            continue
        text = file_text_at(head, new, repo)
        if text is None:
            full.append((new, None, "binary or submodule"))
        else:
            # No per-file size cap (v0.4.8): whether a file's full
            # text is included is decided by the budget allocation
            # in assemble(), not by an absolute cap that excluded
            # a file regardless of the budget remaining.
            full.append((new, text, None))

    packet, notes = assemble(repo, os.path.basename(repo), branch, base,
                             head, commits, commit_stats, entries, diff,
                             full, unc_diff, args.budget)

    # Size-aware tier selection (ns-27 (c)): on the front-end
    # path, when the full packet cannot fit EVERYTHING in the
    # budget (the engine omits diff sections or full texts, and
    # says so in its notes and in the text) — or --index asks
    # for it on any path — the packet becomes the index packet,
    # which always fits. --full pins the classic shape, and an
    # explicit --base keeps the classic shape unasked: the
    # power-user path's output does not change on its own. The
    # scan, the write and the stack treat the index exactly as
    # they treat a full packet. Uncommitted-changes packets stay
    # classic: the index describes committed ranges.
    shape_note = None
    summaries_text = None
    if args.summaries:
        with open(args.summaries, encoding="utf-8") as fh:
            summaries_text = fh.read()
    incomplete = bool(notes) or "_Full text omitted for" in packet \
        or "over the character budget; where a file" in packet \
        or len(packet) > args.budget
    want_index = base != head and not args.include_uncommitted \
        and (args.index
             or (not explicit_base and not args.full and incomplete))
    if want_index:
        rows = []
        for sha in git(["rev-list", "--reverse",
                        "%s..%s" % (base, head)], repo).split():
            subject = git(["log", "--format=%s", "-n", "1", sha],
                          repo).strip()
            rows.append((short(sha), subject,
                         shortstat_for(repo, sha)))
        packet, inotes = assemble_index(
            repo, os.path.basename(repo), branch, base, head, rows,
            entries, summaries_text,
            os.path.basename(args.summaries) if args.summaries
            else None,
            args.budget)
        notes = inotes
        shape_note = ("index packet (%s) — the commit list, stats "
                      "and tree above map the whole range; full "
                      "texts arrive via `repo-kit packet --expand "
                      "<path>`"
                      % ("requested with --index" if args.index
                         else "the full packet could not fit "
                              "everything in the character budget"))
    elif args.summaries:
        print("Note: --summaries applies to index packets; this "
              "packet is the full shape, so the summaries were "
              "not included.")

    # The pattern scan runs HERE — on the assembled text, before
    # the packet is written, copied or recorded (v0.4.8). A match
    # refuses the packet outright: the packet exists to be shared,
    # and a packet carrying listed content must not reach disk,
    # the clipboard, or the reviewed stack. A scan failure refuses
    # it too (v0.4.8 fix pass, secondary review major 1):
    # scan_packet returns None when it could not vouch for the
    # packet, and its message above names the cause.
    scan = scan_packet(packet)
    if scan is None:
        print("Packet REFUSED: the pattern scan could not vouch "
              "for the packet (cause named above). Nothing was "
              "written, copied or recorded, and the reviewed "
              "stack did not advance. Fix the pattern list and "
              "re-run.")
        return 1
    if scan:
        print("Packet REFUSED: the assembled packet contains "
              "pattern matches (named above). Nothing was written, "
              "copied or recorded, and the reviewed stack did not "
              "advance. Remove the matched content (or narrow the "
              "range) and re-run.")
        return 1

    default_out = args.out is None
    if default_out:
        review = ensure_review_dirs(repo)
        stamp = datetime.now(timezone.utc).strftime("%Y%m%d-%H%M%S")
        span = ("%s-to-%s" % (short(base), short(head))
                if base != head else "working-tree")
        out = os.path.join(review, "packets",
                           "packet-%s-%s.md" % (stamp, span))
    else:
        out = args.out
    if out == "-":
        sys.stdout.write(packet)
    else:
        with open(out, "w", encoding="utf-8") as fh:
            fh.write(packet)

    if base != head:
        if not stack or stack[-1]["sha"] != head:
            stack.append({
                "sha": head,
                "packet": (os.path.basename(out)
                           if out != "-" else None),
                "ts": datetime.now(timezone.utc).strftime(
                    "%Y-%m-%dT%H:%M:%SZ"),
            })
            save_stack(gitdir, stack)

    copied = copy_to_clipboard(packet) if args.copy else False

    n_commits = len(commits.splitlines()) if commits else 0
    print("Review packet ready: %s (%s chars, %d changed files)"
          % (out if out != "-" else "stdout", f"{len(packet):,}",
             len(entries)))
    if shape_note:
        print("Shape: %s" % shape_note)
    print("Range %s..%s on %s (%d commit(s))"
          % (short(base), short(head), branch, n_commits))
    if default_out:
        print("Stored under review/packets/ -- local-only, covered by "
              "review/.gitignore; reviewer feedback goes in "
              "review/feedback/.")
    for n in notes:
        print("Note: %s" % n)
    if copied:
        print("Clipboard: copied.")
    elif args.copy:
        print("Clipboard: not copied (no clipboard tool found) -- "
              "use the file.")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except RuntimeError as e:
        print("error: %s" % e, file=sys.stderr)
        sys.exit(1)
