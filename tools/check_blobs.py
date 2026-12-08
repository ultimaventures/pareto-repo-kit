#!/usr/bin/env python3
"""Range -> blob extraction, shared by the hygiene and
shellcheck checks (v0.4.8, secondary review passes 3 + 6).

Up to v0.4.7 both checks enumerated the range's file NAMES and
then read the WORKING TREE's bytes for them — so they graded
whatever happened to be on disk at push time: a bad file cleaned
up uncommitted sailed through, a good file dirtied uncommitted
blocked a clean push, and content committed and removed
mid-range was never seen at all. This module is the single
place that turns a range expression into the range's actual
blobs: it enumerates commits (strict — a failed rev-list is an
error, never an empty list), takes each commit's changed names
AND their new blob ids from the same NUL-delimited
diff-tree --raw records (for a merge, the first-parent diff —
the ids are the result tree's), dedupes by (blob, extension),
sizes the whole set in ONE cat-file --batch-check, and (for
the CLI) extracts each distinct blob to a scratch file.
Enumeration cost is proportional to the files each commit
touched, never to the tree's total size (v0.4.9, primary
review item 4; the pre-v0.4.9 shape resolved names against a
full ls-tree per commit and spawned a cat-file per blob).

Consumers read blob bytes, never working-tree files. Names
with newlines or non-ASCII bytes survive end to end: the
enumeration is -z throughout and the manifest is JSON.

Dedupe is by (blob, extension) (v0.4.8 fix pass, secondary
review item 8): consumers' checks are path-classified, so
the same bytes under a different extension are a different
check subject — identical content first seen at a .txt path
must still be checked under its .json path — while same-
extension duplicates still dedupe once.

The range -> commits step itself is gate_common's (the one
range implementation, v0.4.8 consolidation); this module adds
the blob layer on top of it.

CLI:
  check_blobs.py --repo . --range RANGE --out DIR
      Extract into DIR; write DIR/manifest.json:
      [{file, path, commit, blob, size, too_large}] — "file"
      is the extracted file's name inside DIR (None when the
      blob was too large to extract, or a library caller's
      `want` filter passed it over), "path" the true repo
      path, "commit" the first commit in the range carrying
      this blob under this path.
  Exit codes: 0 ok; 2 the range could not be read (callers
  fail closed).
"""

import json
import os
import re
import subprocess
import sys

from gate_common import GitFailure  # noqa: E402
from gate_common import range_commits as _common_range_commits  # noqa: E402

EXTRACT_LIMIT = 32 * 1024 * 1024  # per-blob extraction ceiling


class RangeFailure(Exception):
    pass


def _git(repo, *args):
    try:
        out = subprocess.run(["git", "-C", repo] + list(args),
                             capture_output=True, timeout=120)
    except subprocess.TimeoutExpired:
        # Callers catch RangeFailure only — a raw TimeoutExpired
        # escaped as a traceback (primary review item 9b). It
        # still failed closed; now it fails with a reason.
        raise RangeFailure(
            f"git {' '.join(args[:2])} timed out after 120s")
    if out.returncode != 0:
        raise RangeFailure(
            f"git {' '.join(args[:2])} failed: "
            f"{out.stderr.decode('utf-8', 'replace').strip()[:300]}")
    return out.stdout


def range_commits(repo, range_expr):
    """The range's commits, oldest first — delegated to
    gate_common (the one range implementation: effective-range
    validation included, so an unresolvable base fails here too
    rather than yielding an empty list). GitFailure is
    translated to this module's RangeFailure, the error its
    callers already handle. This module's other git work stays
    on the byte-level _git above: blob enumeration parses
    NUL-delimited bytes so paths survive exactly."""
    try:
        return _common_range_commits(repo, range_expr)
    except GitFailure as exc:
        raise RangeFailure(str(exc))


def commit_blobs(repo, sha):
    """(path, blob_sha) for every name the commit touches, the
    blob taken from the commit's OWN tree (for a merge, the
    result tree). Deleted names have no blob and are absent.

    The blob id comes from the diff itself (v0.4.9, primary
    review item 4): diff-tree --raw prints the NEW blob id on
    the same record as the path, so enumeration costs one
    diff per commit. The pre-v0.4.9 shape ran a full ls-tree
    of the commit's tree per commit and resolved the names
    against it — O(commits × total files). With -m
    --first-parent a merge is diffed against its first
    parent, so the ids are the merge's result-tree blobs:
    the same set the ls-tree resolution produced (verified
    A/B against the old implementation over synthetic
    histories — adds, modifies, deletes, renames, copies,
    merges, an evil merge, non-UTF-8 names — and over this
    repo's own history). Paths decode with surrogateescape
    (item 9a): two paths differing only in invalid UTF-8
    bytes must not collapse into one."""
    raw = _git(repo, "diff-tree", "--root", "-m", "-r",
               "--first-parent", "-z", "--raw",
               "--no-commit-id", sha)
    out = []
    fields = raw.split(b"\x00")
    i = 0
    while i < len(fields):
        head = fields[i]
        i += 1
        if not head.startswith(b":"):
            continue
        # ":<srcmode> <dstmode> <srcsha> <dstsha> <status>"
        parts = head[1:].split(b" ")
        if len(parts) < 5:
            continue
        status = parts[4][:1]
        npaths = 2 if status in (b"R", b"C") else 1
        paths = fields[i:i + npaths]
        i += npaths
        if status == b"D" or len(paths) < npaths:
            continue
        if parts[1] == b"160000":
            continue  # a gitlink: the old ls-tree resolution
            # only ever resolved type-blob entries, so a
            # submodule's commit id was never a check subject.
        dst = parts[3].decode("ascii")
        if dst.strip("0"):
            out.append((paths[-1].decode(
                "utf-8", "surrogateescape"), dst))
    return out


def range_blobs(repo, range_expr):
    """Distinct blobs of the range: [{path, commit, blob}] —
    deduped by (blob, extension), extension lowercased from
    the path (v0.4.8 fix pass, secondary review item 8).
    Hygiene's checks are path-classified, so identical bytes
    under a different extension are a different check subject
    and get their own entry (reported under the first path
    seen for that (blob, extension) pair); identical content
    under the same extension is still checked once."""
    seen = {}
    for sha in range_commits(repo, range_expr):
        for path, blob in commit_blobs(repo, sha):
            ext = os.path.splitext(path)[1].lower()
            key = (blob, ext)
            if key not in seen:
                seen[key] = {"path": path, "commit": sha,
                             "blob": blob}
    return list(seen.values())


def blob_sizes(repo, blobs):
    """{blob: size} for many blobs in ONE cat-file process
    (v0.4.9, primary review item 4 — a `cat-file -s` spawn
    per blob was the other half of the old scaling problem).
    A blob git cannot size fails the whole call: a size a
    caller trusts must not silently go missing."""
    uniq = list(dict.fromkeys(blobs))
    if not uniq:
        return {}
    try:
        proc = subprocess.run(
            ["git", "-C", repo, "cat-file",
             "--batch-check=%(objectname) %(objectsize)"],
            input=("\n".join(uniq) + "\n").encode("ascii"),
            capture_output=True, timeout=120)
    except subprocess.TimeoutExpired:
        raise RangeFailure(
            "git cat-file --batch-check timed out after 120s")
    if proc.returncode != 0:
        raise RangeFailure(
            "git cat-file --batch-check failed: "
            f"{proc.stderr.decode('utf-8', 'replace').strip()[:300]}")
    sizes = {}
    for line in proc.stdout.decode("ascii", "replace").splitlines():
        name, _, size = line.partition(" ")
        if size.isdigit():
            sizes[name] = int(size)
    missing = [b for b in uniq if b not in sizes]
    if missing:
        raise RangeFailure(
            f"git cat-file could not size {len(missing)} "
            "blob(s) in this repo")
    return sizes


def blob_bytes(repo, blob, limit=EXTRACT_LIMIT):
    """The blob's bytes, or None when it exceeds the limit."""
    if blob_size(repo, blob) > limit:
        return None
    return _git(repo, "cat-file", "blob", blob)


def blob_size(repo, blob):
    return blob_sizes(repo, [blob])[blob]


_SAFE = re.compile(r"[^A-Za-z0-9._-]+")


def _extract_name(index, path):
    base = path.rsplit("/", 1)[-1] or "file"
    base = _SAFE.sub("_", base)[-80:]
    return f"{index:04d}__{base}"


def extract(repo, range_expr, out_dir, want=None):
    """Extract the range's blobs into out_dir; return the
    manifest. Sizes come from one --batch-check (item 4).
    `want` (library use) is an optional ENTRY predicate:
    entries it rejects are still described in the manifest
    but not written to disk (their "file" is None, like an
    over-limit entry's; "too_large" reports size alone).
    The shellcheck driver uses it to extract only its
    candidates instead of every blob in the range."""
    entries = range_blobs(repo, range_expr)
    sizes = blob_sizes(repo, [e["blob"] for e in entries])
    manifest = []
    for i, entry in enumerate(entries):
        size = sizes[entry["blob"]]
        name = None
        too_large = size > EXTRACT_LIMIT
        if not too_large and (want is None or want(entry)):
            data = _git(repo, "cat-file", "blob", entry["blob"])
            name = _extract_name(i, entry["path"])
            with open(os.path.join(out_dir, name), "wb") as fh:
                fh.write(data)
        manifest.append({**entry, "file": name, "size": size,
                         "too_large": too_large})
    with open(os.path.join(out_dir, "manifest.json"), "w",
              encoding="utf-8") as fh:
        json.dump(manifest, fh)
    return manifest


def main(argv=None):
    import argparse
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--repo", default=".")
    ap.add_argument("--range", required=True)
    ap.add_argument("--out", required=True)
    args = ap.parse_args(argv)
    os.makedirs(args.out, exist_ok=True)
    try:
        manifest = extract(os.path.abspath(args.repo),
                           args.range, args.out)
    except RangeFailure as exc:
        print(f"check_blobs: {exc}", file=sys.stderr)
        return 2
    print(f"check_blobs: {len(manifest)} distinct blob(s)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
