#!/usr/bin/env python3
"""OSV-Scanner over the range tip's dependency lockfiles
(ns-26(b), v0.5 build item 2).

The kit's other tiers check the code itself — patterns in it,
secrets in it, hygiene of its files. This tier checks what
the code DEPENDS on: the dependency state the push will
publish, matched against the OSV database by Google's
osv-scanner (pinned in tools/dependencies.txt; the kit stays
a dispatcher + report per ADR-002 — the scanner is the
analyzer, this driver is selection, binding and verdict).

SCOPE — the range TIP's tree, not just the lockfiles the
range touched. A vulnerability tier that only scanned
changed lockfiles would never see a vulnerable lockfile
committed before the tier existed, or while it was disabled;
the question at push time is whether the state being
published carries known-vulnerable dependencies, so the
scan set is every lockfile in the tip commit's tree
(gate_common.range_tip names that commit for every range
shape, first pushes included). Enumeration is by basename
against the set below — the ecosystems osv-scanner reads —
decided BEFORE anything is extracted or the binary is
needed, so a repo with no lockfiles never hears about the
scanner at all (the shellcheck tier's applicability rule,
round 6 item 2). A lockfile added by this push is in the
tip tree like any other, so new dependencies are scanned
from their first push.

The lockfiles are extracted from BLOBS (check_blobs), never
read from the working tree: uncommitted edits can neither
launder a committed vulnerable lockfile nor block a clean
push (the v0.4.8 rule every content tier follows). A
lockfile over the extraction limit fails closed, as the
shellcheck tier's over-limit files do — unscannable is not
clean.

The scan runs with --no-resolve: the tier grades the pinned
state recorded in the repo's own files, deterministically.
Live resolution (deps.dev) would make the same commit pass
on Monday and fail on Friday with no repo change; resolving
manifests for real is the repo's own CI's job, with its
package manager. Manifest files in the set (requirements.txt,
pom.xml) are scanned as written — pinned entries match,
unpinned ones cannot and do not.

CONFIG — osv-scanner's own osv-scanner.toml files, one per
directory (verified on the pinned 2.7.1: a config applies to
the lockfiles in ITS directory and does not cascade, and an
explicit --config replaces directory discovery entirely).
In PERSONAL mode the config sitting beside each lockfile is
extracted with it, so the repo author's own ignores apply
exactly as the scanner would apply them in their tree. In
AGENT mode no repo config is extracted and the scan runs
under --config naming the tooling's own
tools/osv-scanner.toml: the scanned repo does not get to
suppress findings — the supervisor blesses suppressions in
the supervisor config (the gitleaks arrangement, v0.4.4).

VERDICTS: findings FAIL the check (exit 1) — the hard-tier
precedent for security findings (a known-vulnerable
dependency is not advice; the warnings tier in ci_checks is
the kit's only advisory tier, by design). No findings exits
0. A scanner that cannot complete — unreachable database,
unparseable output, a timeout — fails CLOSED with the
scanner's own message: a scan that errored is not a scan
that passed. The database is LIVE (the scanner queries
api.osv.dev at scan time; the gate pins the scanner, never
a snapshot), so a push can start failing when a new
advisory lands on an unchanged repo — that is the tier
working, and the remedies are the usual ones (update the
dependency, suppress it in the config, or disable the
check for the repo).

Modes:
  --list   print the number of lockfiles at the range tip
           (the check script decides the missing-binary
           coverage gap from this, BEFORE needing the binary)
  (run)    scan; exit 0 clean, 1 findings or a failed scan,
           2 when the range cannot be read.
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

# The lockfile basenames osv-scanner extracts from — the
# applicability set. A basename joins this set when the
# pinned scanner reads the format; it is the tier's whole
# notion of "this repo has dependencies to check".
LOCKFILE_NAMES = {
    "package-lock.json", "yarn.lock", "pnpm-lock.yaml",
    "bun.lock", "Gemfile.lock", "gems.locked",
    "go.mod", "go.sum", "Cargo.lock",
    "requirements.txt", "Pipfile.lock", "poetry.lock",
    "pdm.lock", "uv.lock", "composer.lock", "pom.xml",
    "pubspec.lock", "mix.lock", "packages.lock.json",
    "Package.resolved", "Podfile.lock", "conan.lock",
    "cabal.project.freeze", "stack.yaml.lock",
    "Manifest.toml", "renv.lock", "gradle.lockfile",
}
CONFIG_NAME = "osv-scanner.toml"
TIMEOUT_S = 900  # the scanner queries a live database;
# generous but finite — a wedged scan fails, never hangs
# (the gate_common rule for external calls).
MAX_FINDING_LINES = 50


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


def _pick_lockfiles(repo, range_expr):
    """The range tip's lockfiles: [{path, blob}] sorted by
    path, plus the tip's full {path: blob} map (the caller
    needs it for the beside-the-lockfile configs). Raises
    RangeFailure when the range cannot be read."""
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
              if os.path.basename(path) in LOCKFILE_NAMES]
    return tip, tree, picked


def _display(path):
    """A path for printing: undecodable bytes replaced, never
    a crash (the manifest idiom from check_blobs)."""
    return path.encode("utf-8", "surrogateescape").decode(
        "utf-8", "replace")


def _findings(doc, tmp):
    """Flatten the scanner's JSON into report rows:
    (relpath, name, version, ecosystem, primary_id, aliases,
    summary, max_severity) — one row per vulnerability GROUP
    (the scanner's own alias-equivalence grouping), so one
    issue is reported once, under its primary id, with its
    other ids (the CVE especially) named beside it."""
    rows = []
    for result in doc.get("results") or []:
        src = (result.get("source") or {}).get("path") or ""
        rel = os.path.relpath(src, tmp) if src.startswith(
            tmp) else src
        for pkg in result.get("packages") or []:
            info = pkg.get("package") or {}
            records = {v.get("id"): v
                       for v in pkg.get("vulnerabilities") or []}
            groups = pkg.get("groups") or [
                {"ids": [vid], "aliases": [vid]}
                for vid in records]
            for group in groups:
                ids = group.get("ids") or []
                if not ids:
                    continue
                primary = ids[0]
                aliases = [a for a in group.get("aliases") or []
                           if a != primary]
                aliases.sort(key=lambda a: (
                    not a.startswith("CVE-"), a))
                summary = ""
                for cand in ids + (group.get("aliases") or []):
                    rec = records.get(cand)
                    if rec and rec.get("summary"):
                        summary = rec["summary"]
                        break
                rows.append((rel, info.get("name") or "?",
                             info.get("version") or "?",
                             info.get("ecosystem") or "",
                             primary, aliases, summary,
                             group.get("max_severity") or ""))
    rows.sort()
    return rows


def _fail_scan(reason, stderr_text=""):
    print(f"osv-scanner: {reason} — failing closed: a scan "
          "that cannot complete is not a scan that passed.")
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
        tip, tree, picked = _pick_lockfiles(repo, args.range)
    except check_blobs.RangeFailure as exc:
        print(f"osv-scanner: {exc} — failing closed",
              file=sys.stderr)
        return 2
    if args.list:
        print(len(picked))
        return 0
    if not picked:
        print("osv-scanner: no dependency lockfiles at the "
              "range tip")
        return 0
    agent = _agent_mode()
    with tempfile.TemporaryDirectory(
            prefix="repokit-osv-") as tmp:
        targets = []
        for entry in picked:
            data = check_blobs.blob_bytes(repo, entry["blob"])
            if data is None:
                print(f"osv-scanner: {entry['path']} is over "
                      f"the {check_blobs.EXTRACT_LIMIT} byte "
                      "extraction limit — cannot scan it, "
                      "failing closed")
                return 1
            dest = os.path.join(tmp, entry["path"])
            os.makedirs(os.path.dirname(dest), exist_ok=True)
            with open(dest, "wb") as fh:
                fh.write(data)
            targets.append(dest)
            if not agent:
                # Personal mode: the config beside the
                # lockfile is the author's own — extract it
                # too, so their ignores apply (see header).
                cfg = os.path.join(
                    os.path.dirname(entry["path"]),
                    CONFIG_NAME).lstrip("/")
                if cfg in tree:
                    cfg_data = check_blobs.blob_bytes(
                        repo, tree[cfg])
                    if cfg_data is not None:
                        with open(os.path.join(tmp, cfg),
                                  "wb") as fh:
                            fh.write(cfg_data)
        cmd = ["osv-scanner", "scan", "source", "--no-resolve",
               "--format", "json"]
        if agent:
            cmd += ["--config", os.path.join(
                _tooling_root(), "tools", CONFIG_NAME)]
        for dest in targets:
            cmd += ["--lockfile", dest]
        try:
            proc = subprocess.run(
                cmd, capture_output=True, text=True,
                encoding="utf-8", errors="replace",
                timeout=TIMEOUT_S)
        except subprocess.TimeoutExpired:
            return _fail_scan(
                f"the scan timed out after {TIMEOUT_S}s")
        except OSError as exc:
            return _fail_scan(
                f"the scanner could not be run ({exc})")
        if proc.returncode == 0:
            print(f"osv-scanner: no known vulnerabilities — "
                  f"scanned {len(picked)} lockfile(s) at the "
                  "range tip")
            return 0
        doc = None
        if proc.returncode == 1:
            try:
                doc = json.loads(proc.stdout)
            except (ValueError, TypeError):
                doc = None
        if doc is None:
            return _fail_scan(
                f"the scanner exited {proc.returncode} "
                "without a findings report", proc.stderr)
        rows = _findings(doc, tmp)
        if not rows:
            return _fail_scan(
                "the scanner reported failure but named no "
                "findings", proc.stderr)
        shown = rows[:MAX_FINDING_LINES]
        for rel, name, version, eco, primary, aliases, \
                summary, severity in shown:
            line = f"osv-scanner: {name} {version}"
            if eco:
                line += f" ({eco})"
            line += f" in {_display(rel)} — {primary}"
            if aliases:
                line += f" ({', '.join(aliases)})"
            if summary:
                flat = " ".join(summary.split())
                line += f": {flat[:160]}"
            if severity:
                line += f" [max severity {severity}]"
            print(line)
            report_item("osv-scanner", "failure", args.range,
                        line)
        if len(rows) > len(shown):
            print(f"osv-scanner: … and {len(rows) - len(shown)} "
                  "more (run osv-scanner on the repo for the "
                  "full list)")
        packages = {(r[0], r[1], r[2]) for r in rows}
        print(f"osv-scanner: {len(rows)} known "
              f"vulnerabilit{'y' if len(rows) == 1 else 'ies'} "
              f"in {len(packages)} package(s) — this check "
              "fails")
        return 1


if __name__ == "__main__":
    sys.exit(main())
