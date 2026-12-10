#!/usr/bin/env python3
"""typos over the text files a range changes (ns-26).

The kit's other tiers check code, secrets and dependencies;
none of them spell-checks what a change writes — and a wrong
identifier is exactly the kind of error an agent plausibly
generates, in a file's contents or in its NAME. This tier
runs typos (crate-ci, pinned in tools/dependencies.txt)
over the text files the range CHANGES — a BLOCKING tier:
the engine's exit 2 (typos found) fails the check, naming
file, line, the typo and its correction; filename findings
are labelled as filename findings (filename checking is
ON, the engine's default and the ns-26 use case).

SCOPE — the range's changed files, read from committed
BLOBS extracted to a temp dir (never the working tree —
the v0.4.8 rule every content tier follows). Deleted files
carry no blob and are never handed to the engine (the
engine errors on a missing path, which would surface as a
tool error, not a verdict). Binary files — a NUL in the
first 8 KiB, the kit's content classification — are
excluded. Applicability is decided BEFORE the binary is
needed: a range with no changed text files passes quietly
(the shellcheck tier's applicability rule, round 6 item
2); the wrapper owns the missing-binary decision (coverage
gap in personal mode, fail-closed in agent mode / the
security profile).

CONFIG — a repo `_typos.toml` (or `typos.toml` /
`.typos.toml`) at the repo root or beside a changed file is
extracted with the blobs in PERSONAL mode, so the repo's
extend-exclude and extend-words work — exclusions need
`--force-exclude` because the helper passes explicit paths
(without it, an explicitly passed path overrides the
config's exclusions). A repo `pyproject.toml` is config
too: the engine reads its `[tool.typos...]` tables
(verified against typos 1.53.0, ns-47 fix pass), so in
PERSONAL mode it is extracted with the other configs and
honoured the same way. In AGENT mode no repo config is
extracted — and a config-named file (pyproject.toml
included) that is itself a changed text file is not
extracted as a scan target either: the engine discovers
config implicitly in the extraction root (its working
directory, and the targets' parent directories), so a
repo config sitting there under its own name would speak
even though it was never passed. Only a config in the
tooling checkout itself may speak in agent mode (passed
explicitly when one exists) — the scanned repo does not
get to bless its own typos (the osv arrangement).

VERDICTS: engine exit 0 passes, exit 2 fails with the
findings, ANY other exit — or unparseable output — is the
tier FAILED TO RUN (exit 1, fail closed), never collapsed
into "typos found".

Modes:
  --list   print the number of changed text files in the
           range (the check script decides the
           missing-binary coverage gap from this, BEFORE
           needing the binary)
  (run)    scan and report; exit 0 clean, 1 findings or a
           failed run, 2 when the range cannot be read.
"""

import argparse
import json
import os
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_blobs  # noqa: E402
from complexity_check import _blob_head, _range_changes  # noqa: E402
from gate_common import report_item  # noqa: E402

TIMEOUT_S = 600  # typos is a local, offline scan; generous
# but finite — a wedged scan fails, never hangs (the
# gate_common rule for external calls).
CONFIG_NAMES = ("_typos.toml", "typos.toml", ".typos.toml")
# The names a REPO's files can carry typos config under:
# the three config files, plus pyproject.toml, whose
# [tool.typos...] tables the engine reads the same way
# (ns-47 fix pass, finding 1 — in agent mode a changed
# pyproject.toml was extracted as an ordinary scan target
# and discovered, the _typos.toml leak one filename over).
# Used for the personal-mode config extraction and the
# agent-mode skip-as-target; _tooling_config keeps the
# narrower CONFIG_NAMES (a tooling --config names a file
# written as a typos config, not a project manifest).
REPO_CONFIG_NAMES = CONFIG_NAMES + ("pyproject.toml",)
BINARY_PROBE = 8192  # a NUL in the first 8 KiB classifies
# a file as binary (the ns-13 content rule).


def _tooling_root():
    return os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def _agent_mode():
    """Agent mode is on when hooks/enforced.marker exists in
    the tooling checkout — the same test ci_checks and
    repo_checks make, from the file, never from the shell's
    environment."""
    return os.path.exists(os.path.join(
        _tooling_root(), "hooks", "enforced.marker"))


def _pick_text_files(repo, range_expr):
    """(tip, tree, [paths]): the range's changed TEXT files,
    sorted — deleted files absent (no tip blob), binary
    files excluded by content. Raises RangeFailure when the
    range cannot be read."""
    tip, tree, added = _range_changes(repo, range_expr)
    picked = []
    for path in sorted(added):
        head = _blob_head(repo, tree[path], limit=BINARY_PROBE)
        if b"\x00" in head:
            continue
        picked.append(path)
    return tip, tree, picked


def _display(path):
    return path.encode("utf-8", "surrogateescape").decode(
        "utf-8", "replace")


def _fail_run(reason, stderr_text=""):
    print(f"typos: {reason} — the typos scan could not "
          "complete, so this tier FAILED TO RUN: that is "
          "not a finding and it is not a pass. Fix the "
          "analyzer install (typos 1.53.0, "
          "tools/dependencies.txt), or disable this check "
          "for this repo: repo-kit checks --off typos.")
    tail = (stderr_text or "").strip().splitlines()[-10:]
    for line in tail:
        print(f"    {line}")
    return 1


def _tooling_config():
    """The tooling checkout's own typos config, if it
    carries one (agent mode's only config source)."""
    for name in CONFIG_NAMES:
        for cand in (os.path.join(_tooling_root(), name),
                     os.path.join(_tooling_root(), "tools", name)):
            if os.path.exists(cand):
                return cand
    return None


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--repo", default=".")
    ap.add_argument("--range", required=True)
    ap.add_argument("--list", action="store_true")
    args = ap.parse_args(argv)
    repo = os.path.abspath(args.repo)
    try:
        _tip, tree, picked = _pick_text_files(repo, args.range)
    except check_blobs.RangeFailure as exc:
        print(f"typos: {exc} — failing closed",
              file=sys.stderr)
        return 2
    if args.list:
        print(len(picked))
        return 0
    if not picked:
        print("typos: no changed text files in range")
        return 0
    agent = _agent_mode()
    with tempfile.TemporaryDirectory(
            prefix="repokit-typos-") as tmp:
        root = os.path.join(tmp, "tree")
        os.makedirs(root)
        targets = []
        for path in picked:
            if agent and os.path.basename(path) in REPO_CONFIG_NAMES:
                # Agent mode: a repo config must not reach
                # the extraction root even as a scan target
                # — the engine discovers config implicitly
                # there and would honour it (see header).
                continue
            data = check_blobs.blob_bytes(repo, tree[path])
            if data is None:
                return _fail_run(
                    f"{_display(path)} is over the extraction "
                    "limit and cannot be scanned")
            dest = os.path.join(root, path)
            os.makedirs(os.path.dirname(dest), exist_ok=True)
            with open(dest, "wb") as fh:
                fh.write(data)
            targets.append(dest)
        if not targets:
            # Agent mode and every changed text file was a
            # repo config file: nothing the repo may speak
            # through is left to scan.
            print("typos: no changed text files in range")
            return 0
        if not agent:
            # Personal mode: the repo's own config at the
            # root or beside a changed file is the author's
            # — extract it too, so their exclusions and
            # blessed words apply (see header).
            cfg_dirs = {os.path.dirname(p) for p in picked}
            cfg_dirs.add("")
            for d in sorted(cfg_dirs):
                for name in REPO_CONFIG_NAMES:
                    cfg = os.path.join(d, name).lstrip("/")
                    if cfg in tree:
                        data = check_blobs.blob_bytes(
                            repo, tree[cfg])
                        if data is not None:
                            dest = os.path.join(root, cfg)
                            os.makedirs(os.path.dirname(dest),
                                        exist_ok=True)
                            with open(dest, "wb") as fh:
                                fh.write(data)
        cmd = ["typos", "--format", "json", "--force-exclude"]
        if agent:
            cfg = _tooling_config()
            if cfg:
                cmd += ["--config", cfg]
        cmd += ["--"] + targets
        try:
            proc = subprocess.run(
                cmd, capture_output=True, text=True,
                encoding="utf-8", errors="replace",
                timeout=TIMEOUT_S, cwd=root)
        except subprocess.TimeoutExpired:
            return _fail_run(
                f"the analyzer timed out after {TIMEOUT_S}s")
        except OSError as exc:
            return _fail_run(
                f"the analyzer could not be run ({exc})")
        if proc.returncode not in (0, 2):
            return _fail_run(
                f"the analyzer exited {proc.returncode} "
                "without completing the scan", proc.stderr)
        findings = []
        bad_output = False
        for line in proc.stdout.splitlines():
            if not line.strip():
                continue
            try:
                item = json.loads(line)
            except ValueError:
                bad_output = True
                break
            if not isinstance(item, dict):
                bad_output = True
                break
            if item.get("type") != "typo":
                continue
            raw = str(item.get("path") or "")
            if os.path.isabs(raw):
                raw = os.path.relpath(raw, root)
            raw = raw.replace(os.sep, "/")
            if raw.startswith("./"):
                raw = raw[2:]
            corrections = [str(c) for c in
                           item.get("corrections") or []]
            findings.append((raw, item.get("line_num"),
                             bool(item.get("filename")),
                             str(item.get("typo") or "?"),
                             corrections))
        if bad_output:
            return _fail_run(
                "the analyzer's report could not be read",
                proc.stderr)
    if proc.returncode == 2 and not findings:
        return _fail_run(
            "the analyzer reported typos but named none",
            proc.stderr)
    findings.sort(key=lambda row: (row[0], row[1] or 0, row[3]))
    for path, line_num, is_filename, typo, corrections in findings:
        corr = ", ".join(corrections) if corrections else "?"
        if is_filename or line_num is None:
            text = (f"typos: {_display(path)}: filename "
                    f"finding: '{typo}' -> '{corr}'")
        else:
            text = (f"typos: {_display(path)}:{line_num}: "
                    f"'{typo}' -> '{corr}'")
        print(text)
        report_item("typos", "failure", args.range, text)
    if findings:
        print(f"typos: {len(findings)} typo(s) in "
              f"{len(targets)} changed text file(s) — this "
              "check fails")
        return 1
    print(f"typos: no typos in {len(targets)} changed text "
          "file(s) at the range tip")
    return 0


if __name__ == "__main__":
    sys.exit(main())
