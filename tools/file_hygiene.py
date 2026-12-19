#!/usr/bin/env python3
"""File-hygiene check for a commit range — language-agnostic.

Two modes, one home (v0.4.8):

--mode primary: the maintained `pre-commit-hooks` package
(check-merge-conflict, check-json/yaml/toml,
detect-private-key, and the two fixers run as reporters)
over the range's extracted BLOBS. The size limit is enforced
from the manifest's own size figure, NOT via the package's
check-added-large-files: that tool runs `git check-attr` on
the filename it is given, and the extracted path is outside
the repo, so it crashes (exit 128) on every run — a latent
v0.4.8 bug the fix pass found when the suite first ran in
primary mode with the package on PATH.

--mode fallback: the stdlib subset (conflict markers, JSON
validity, private-key headers, oversized blobs hard;
whitespace/final-newline warn) over the same blobs, for when
the package is not installed. The catastrophic classes are
in both.

Everything is read from the range's BLOBS via check_blobs —
never from the working tree (secondary review passes 3 + 6:
the old code enumerated the range's names and opened the
files on disk, grading whatever the working tree happened to
hold at push time — a bad file cleaned uncommitted sailed
through, a good file dirtied uncommitted blocked a clean
push, and content committed and removed mid-range was never
seen). The fixers therefore no longer edit the user's files
as a side effect of pushing: they grade extracted copies,
and their warnings name the committed content and say to fix
it in the working tree and re-commit.

Conflict markers: a bare "=======" line is NOT a marker
(pass 3: it is also a legitimate Setext heading underline; a
real conflict virtually always carries the <<<<<<< / >>>>>>>
lines, which ARE markers).

Usage: file_hygiene.py --repo . --range A..B
       [--mode primary|fallback] [--limit-kib 500]
"""

import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_blobs  # noqa: E402

MARKERS = ("<<<<<<< ", ">>>>>>> ", "<<<<<<<", ">>>>>>>")

def _pem_header(kind):
    # Built from parts on purpose: the contiguous header text in
    # this file is indistinguishable from a leaked key to a secret
    # scanner — the detector's own marker list tripped the gate's
    # gitleaks leg on the first live run (ns-17). The runtime
    # values are exactly the five PEM headers.
    return ("-----BEGIN " + kind + "-----").encode()


KEY_MARKERS = tuple(_pem_header(k) for k in (
    "OPENSSH PRIVATE KEY", "RSA PRIVATE KEY", "EC PRIVATE KEY",
    "PRIVATE KEY", "PGP PRIVATE KEY BLOCK"))
TEXT_EXT = {".md", ".txt", ".py", ".sh", ".yml", ".yaml", ".json", ".toml",
            ".cfg", ".ini", ".js", ".ts", ".rs", ".go", ".html", ".css"}

# Every pre-commit-hooks entry point primary mode invokes
# (v0.6.3). install/repo-kit's _PIP_ENTRY_POINTS must name
# exactly this set for the package, so provisioning links
# them all into the tools dir; a parity test asserts the two
# lists agree (the v0.6.2 map named only check-merge-conflict,
# so the other six were never linked on a stock Mac and the
# gate hard-failed with false findings).
HYGIENE_TOOLS = ("check-merge-conflict", "detect-private-key",
                 "check-json", "check-yaml", "check-toml",
                 "trailing-whitespace-fixer",
                 "end-of-file-fixer")
PARSER_BY_EXT = {".json": "check-json", ".yml": "check-yaml",
                 ".yaml": "check-yaml", ".toml": "check-toml"}
FIXERS = (("trailing-whitespace-fixer", "trailing whitespace"),
          ("end-of-file-fixer", "a missing final newline"))


def _resolve_tool(name):
    """PATH-first lookup with the provisioner install dir
    ($REPOKIT_TOOLS_DIR or ~/.local/bin) as fallback — the
    dispatcher's arrangement (v0.6.2), repeated here so the
    driver also works when invoked directly. Returns the
    path or None."""
    found = shutil.which(name)
    if found:
        return found
    if os.environ.get("REPOKIT_AGENT_MODE") == "1":
        # Agent mode: NO env-sourced fallback (review Major,
        # v0.6.3). The dispatcher already appended the
        # supervisor-sourced tools dir to PATH before any
        # check ran, so shutil.which above is the whole
        # lookup; reading REPOKIT_TOOLS_DIR here would reopen
        # the shell-env channel ADR-001 closes — an agent
        # could point it at a directory of fake entry points
        # that exit 0. A tool not on the pinned PATH is a
        # coverage gap, never an env-directed execution.
        return None
    tools_dir = os.environ.get("REPOKIT_TOOLS_DIR") or \
        os.path.join(os.path.expanduser("~"), ".local", "bin")
    cand = os.path.join(tools_dir, name)
    if os.path.isfile(cand) and os.access(cand, os.X_OK):
        return cand
    return None


def run_fallback(repo, range_expr, limit_kib):
    failures = warnings = 0
    try:
        entries = check_blobs.range_blobs(repo, range_expr)
        # One --batch-check for the whole range (v0.4.9,
        # primary review item 4), not a cat-file spawn per
        # blob inside the loop.
        sizes = check_blobs.blob_sizes(
            repo, [e["blob"] for e in entries])
    except check_blobs.RangeFailure as exc:
        # A range that cannot be read is a failed check, never
        # an empty one (round 5 item 6).
        print(f"::error::File hygiene: {exc} — failing closed")
        return 1
    checked = 0
    for entry in entries:
        name = entry["path"]
        size = sizes[entry["blob"]]
        if size > limit_kib * 1024:
            print(f"::error::File hygiene: {name} is "
                  f"{size // 1024} KiB — large files in public "
                  f"history are forever. Keep blobs under "
                  f"{limit_kib} KiB or store them elsewhere.")
            failures += 1
        raw = check_blobs.blob_bytes(repo, entry["blob"])
        if raw is None:
            continue  # oversize already reported above
        checked += 1
        if any(k in raw for k in KEY_MARKERS):
            print(f"::error::File hygiene: {name} contains a "
                  "private-key header.")
            failures += 1
        ext = os.path.splitext(name)[1].lower()
        if ext not in TEXT_EXT and b"\x00" in raw[:4096]:
            continue  # binary — size/key checks above are all
        text = raw.decode("utf-8", errors="replace")
        for i, line in enumerate(text.splitlines(), 1):
            if any(line.startswith(m) for m in MARKERS):
                print(f"::error::File hygiene: {name}:{i} "
                      "contains a merge-conflict marker.")
                failures += 1
                break
        if ext == ".json":
            try:
                json.loads(text)
            except ValueError as exc:
                print(f"::error::File hygiene: {name} is not "
                      f"valid JSON ({exc}).")
                failures += 1
        tw = sum(1 for ln in text.splitlines()
                 if ln != ln.rstrip())
        if tw:
            print(f"::warning::File hygiene: {name} has "
                  f"trailing whitespace on {tw} line(s). "
                  "(Reminder only.)")
            warnings += 1
        if text and not text.endswith("\n"):
            print(f"::warning::File hygiene: {name} has no "
                  "final newline. (Reminder only.)")
            warnings += 1
    print(f"file_hygiene: {failures} hard failure(s), "
          f"{warnings} warning(s) over {checked} changed "
          "file(s)")
    return 1 if failures else 0


def _tool(argv, extracted, true_path):
    """Run one pre-commit-hooks tool on one extracted blob;
    returns (rc, output with the extracted path replaced by
    the true repo path). rc is None when the tool could not
    run at all (missing/unexecutable/timed out) — a coverage
    gap, never a finding about the file (v0.6.3: a missing
    fixer used to read as trailing whitespace on every file).
    """
    exe = _resolve_tool(argv[0])
    if exe is None:
        return None, (f"file hygiene: {argv[0]} could not run "
                      "(not found on PATH or in the tools "
                      "dir)")
    try:
        proc = subprocess.run([exe] + argv[1:] + [extracted],
                              capture_output=True, text=True,
                              encoding="utf-8", errors="replace",
                              timeout=120)
    except (OSError, subprocess.TimeoutExpired) as exc:
        return None, f"file hygiene: {argv[0]} could not run ({exc})"
    out = (proc.stdout + proc.stderr).replace(extracted, true_path)
    return proc.returncode, out


def run_primary(repo, range_expr, limit_kib):
    failures = 0
    missing = set()
    with tempfile.TemporaryDirectory(prefix="repokit-hygiene-") \
            as tmp:
        try:
            manifest = check_blobs.extract(repo, range_expr, tmp)
        except check_blobs.RangeFailure as exc:
            print(f"::error::File hygiene: {exc} — failing "
                  "closed")
            return 1
        if not manifest:
            print("file hygiene (pre-commit-hooks): no changed "
                  "files")
            return 0
        for entry in manifest:
            path = entry["path"]
            if entry["file"] is None:
                if limit_kib * 1024 > check_blobs.EXTRACT_LIMIT:
                    # The configured limit is ABOVE the
                    # extraction ceiling, so this blob may be
                    # perfectly legal under the repo's own limit
                    # — what binds is that its content could not
                    # be extracted for scanning (v0.4.8
                    # correction pass, confirmation review:
                    # the forever wording named the wrong
                    # constraint for exactly this case).
                    print(f"::error::File hygiene: {path} is "
                          f"{entry['size'] // 1024} KiB — over "
                          f"the check's "
                          f"{check_blobs.EXTRACT_LIMIT // 1024} "
                          "KiB extraction limit, so its content "
                          "could not be scanned. (Your configured "
                          f"limit is {limit_kib} KiB; the "
                          "extraction limit is the one that "
                          "binds here.)")
                else:
                    print(f"::error::File hygiene: {path} is "
                          f"{entry['size'] // 1024} KiB — large "
                          "files in public history are forever.")
                failures += 1
                continue
            extracted = os.path.join(tmp, entry["file"])
            ext = os.path.splitext(path)[1].lower()
            # v0.4.8 fix pass, secondary review item 9: the
            # fallback's binary guard, applied in primary too.
            # Read the extracted file's first 4096 bytes: a
            # non-text extension with a NUL is binary, so the
            # purely text-level checks below (merge-conflict,
            # the parsers, and the two fixers) must not run on
            # it — a PNG whose last byte is not 0x0A is not a
            # missing-final-newline warning. The size and
            # private-key tools are byte-level and still run.
            # (The parser extensions are all in TEXT_EXT, so
            # the guard can never fire for them in practice;
            # it is applied there anyway for parity.)
            with open(extracted, "rb") as fh:
                _head = fh.read(4096)
            _binary = ext not in TEXT_EXT and b"\x00" in _head
            # The size limit, from the manifest (see the module
            # docstring for why check-added-large-files is not
            # used): the committed size is the blob's size — an
            # LFS-tracked file's blob is its small pointer, so
            # no LFS filtering is lost by grading blobs.
            if entry["size"] > limit_kib * 1024:
                print(f"::error::File hygiene: {path} is "
                      f"{entry['size'] // 1024} KiB — large "
                      f"files in public history are forever. "
                      f"Keep blobs under {limit_kib} KiB or "
                      f"store them elsewhere.")
                failures += 1
            for argv in (["check-merge-conflict",
                          "--assume-in-merge"],
                         ["detect-private-key"]):
                if _binary and argv[0] == "check-merge-conflict":
                    continue
                rc, out = _tool(argv, extracted, path)
                if rc is None:
                    missing.add(argv[0])
                elif rc != 0:
                    failures += 1
                    print(out.rstrip() or
                          f"file hygiene: {argv[0]} failed for "
                          f"{path}")
            parser = PARSER_BY_EXT.get(ext)
            if parser and not _binary:
                rc, out = _tool([parser], extracted, path)
                if rc is None:
                    missing.add(parser)
                elif rc != 0:
                    failures += 1
                    print(out.rstrip() or
                          f"file hygiene: {parser} failed for "
                          f"{path}")
            if not _binary:
                for fixer, what in FIXERS:
                    rc, _out = _tool([fixer], extracted, path)
                    if rc is None:
                        missing.add(fixer)
                    elif rc != 0:
                        print(f"::warning::File hygiene: {path} "
                              f"has {what} as committed — fix "
                              "it in your working tree and "
                              "re-commit. (The check inspects "
                              "the committed blobs; it no "
                              "longer edits your files.) "
                              "(Reminder only.)")
    if missing:
        # A tool that could not run is a coverage gap, named
        # once per tool with its remedy — never dressed as a
        # finding about the files (v0.6.3). It still fails:
        # primary mode was selected because the package is
        # (partly) installed, so a missing entry point is a
        # broken install, and an unconfirmed gap is a hard
        # failure by the gate's standing rule.
        for name in HYGIENE_TOOLS:
            if name in missing:
                print(f"::error::File hygiene: {name} could "
                      "not run — that part of the check did "
                      "not happen (coverage gap, not a "
                      "finding). Fix: run `repo-kit "
                      "install-tools` to link the "
                      "pre-commit-hooks entry points into "
                      "the tools dir, then re-push.")
                failures += 1
    if failures:
        print("file hygiene (pre-commit-hooks): hard failure(s) "
              "above")
        return 1
    print("file hygiene (pre-commit-hooks): clean")
    return 0


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--repo", default=".")
    ap.add_argument("--range", default="HEAD~1..HEAD")
    ap.add_argument("--mode", choices=("primary", "fallback"),
                    default="fallback")
    ap.add_argument("--limit-kib", type=int, default=500)
    args = ap.parse_args(argv)
    repo = os.path.abspath(args.repo)
    if args.mode == "primary":
        return run_primary(repo, args.range, args.limit_kib)
    return run_fallback(repo, args.range, args.limit_kib)


if __name__ == "__main__":
    sys.exit(main())
