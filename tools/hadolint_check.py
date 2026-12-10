#!/usr/bin/env python3
"""Hadolint over the Dockerfiles a range changes (ns-26).

The kit's other tiers check code, secrets and dependencies;
none of them lints the container recipes a repo ships. This
tier runs Hadolint (pinned in tools/dependencies.txt) over
the Dockerfiles the range CHANGES, at the kit's chosen
failure threshold: findings at error/warning FAIL the check
(blocking tier); info/style findings print but pass — a
universal gate must not fail a typical Dockerfile on day
one over DL3015-style advice (the ns-26 spike's
recommendation, `--failure-threshold warning`).

SCOPE — applicability is by path: a changed file whose
basename is `Dockerfile`, `Dockerfile.*` (a `.txt` suffix is
a note, not a recipe) or `*.dockerfile`. The scan grades
the range's committed BLOBS, extracted to a temp dir (never
the working tree — the v0.4.8 rule every content tier
follows), so uncommitted edits can neither hide a committed
finding nor invent one. Deleted files carry no blob and are
never scanned. Applicability is decided BEFORE the binary
is needed: a range with no Dockerfiles passes quietly and
never hears about Hadolint (the shellcheck tier's
applicability rule, round 6 item 2); the wrapper owns the
missing-binary decision (coverage gap in personal mode,
fail-closed in agent mode / the security profile).

CONFIG — a repo-committed `.hadolint.yaml` (or `.yml`)
at the repo ROOT is extracted with the blobs in PERSONAL
mode, so the author's own ignores apply. Only the root
config speaks: the engine discovers config from its
working directory (the extraction root — its discovery
is cwd-based, verified against hadolint 2.16.1 in the
ns-47 fix pass), so a config beside a Dockerfile in a
subdirectory is extracted with the blobs but is NOT
discovered and does not apply. In AGENT mode no repo
config is extracted; only a config in the tooling
checkout itself may speak (passed explicitly when one
exists) — the scanned repo does not get to suppress
findings (the osv arrangement).

VERDICTS: a finding at or above the warning threshold
fails the check (exit 1), naming file, line and rule code.
The engine erroring (any exit outside {0, 1}), timing out
or producing unparseable output is the tier FAILED TO RUN
— exit 1, never a finding and never a pass.

Modes:
  --list   print the number of Dockerfiles the range
           changes (the check script decides the
           missing-binary coverage gap from this, BEFORE
           needing the binary)
  (run)    scan and report; exit 0 clean / below threshold,
           1 findings at threshold or a failed run, 2 when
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
from complexity_check import _range_changes  # noqa: E402
from gate_common import report_item  # noqa: E402

TIMEOUT_S = 600  # Hadolint is a local, offline scan;
# generous but finite — a wedged scan fails, never hangs
# (the gate_common rule for external calls).
CONFIG_NAMES = (".hadolint.yaml", ".hadolint.yml")
FAIL_LEVELS = {"error", "warning"}


def _tooling_root():
    return os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def _agent_mode():
    """Agent mode is on when hooks/enforced.marker exists in
    the tooling checkout — the same test ci_checks and
    repo_checks make, from the file, never from the shell's
    environment."""
    return os.path.exists(os.path.join(
        _tooling_root(), "hooks", "enforced.marker"))


def _is_dockerfile(path):
    # One case rule throughout (ns-47 fix pass, nit 9a):
    # the basename tests are case-insensitive — `dockerfile`
    # counts exactly as `Dockerfile` does.
    base = os.path.basename(path).lower()
    if base == "dockerfile":
        return True
    if base.endswith(".dockerfile"):
        return True
    return base.startswith("dockerfile.") \
        and not base.endswith(".txt")


def _pick_dockerfiles(repo, range_expr):
    """(tip, tree, [paths]): the range's changed Dockerfiles,
    sorted. Raises RangeFailure when the range cannot be
    read."""
    tip, tree, added = _range_changes(repo, range_expr)
    picked = [path for path in sorted(added)
              if _is_dockerfile(path)]
    return tip, tree, picked


def _display(path):
    return path.encode("utf-8", "surrogateescape").decode(
        "utf-8", "replace")


def _fail_run(reason, stderr_text=""):
    print(f"hadolint: {reason} — the hadolint scan could "
          "not complete, so this tier FAILED TO RUN: that "
          "is not a finding and it is not a pass. Fix the "
          "analyzer install (hadolint 2.16.1, "
          "tools/dependencies.txt), or disable this check "
          "for this repo: repo-kit checks --off hadolint.")
    tail = (stderr_text or "").strip().splitlines()[-10:]
    for line in tail:
        print(f"    {line}")
    return 1


def _tooling_config():
    """The tooling checkout's own hadolint config, if it
    carries one (agent mode's only config source)."""
    for cand in (os.path.join(_tooling_root(), ".hadolint.yaml"),
                 os.path.join(_tooling_root(), ".hadolint.yml"),
                 os.path.join(_tooling_root(), "tools",
                              ".hadolint.yaml"),
                 os.path.join(_tooling_root(), "tools",
                              ".hadolint.yml")):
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
        _tip, tree, picked = _pick_dockerfiles(repo, args.range)
    except check_blobs.RangeFailure as exc:
        print(f"hadolint: {exc} — failing closed",
              file=sys.stderr)
        return 2
    if args.list:
        print(len(picked))
        return 0
    if not picked:
        print("hadolint: no Dockerfiles in range")
        return 0
    agent = _agent_mode()
    with tempfile.TemporaryDirectory(
            prefix="repokit-hadolint-") as tmp:
        root = os.path.join(tmp, "tree")
        os.makedirs(root)
        targets = []
        for path in picked:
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
        if not agent:
            # Personal mode: the repo's own config beside a
            # scanned Dockerfile (or at the root) is the
            # author's — extract it too. Only the root one
            # is discovered by the engine (see header); the
            # extraction keeps the tree faithful regardless.
            cfg_dirs = {os.path.dirname(p) for p in picked}
            cfg_dirs.add("")
            for d in sorted(cfg_dirs):
                for name in CONFIG_NAMES:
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
        cmd = ["hadolint", "--format", "json",
               "--failure-threshold", "warning"]
        if agent:
            cfg = _tooling_config()
            if cfg:
                cmd += ["--config", cfg]
        cmd += targets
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
        if proc.returncode not in (0, 1):
            return _fail_run(
                f"the analyzer exited {proc.returncode} "
                "without completing the scan", proc.stderr)
        try:
            doc = json.loads(proc.stdout)
        except (ValueError, TypeError):
            doc = None
        if not isinstance(doc, list):
            return _fail_run(
                "the analyzer's report could not be read",
                proc.stderr)
    findings = []
    for item in doc:
        if not isinstance(item, dict):
            continue
        raw = str(item.get("file") or "")
        if os.path.isabs(raw):
            raw = os.path.relpath(raw, root)
        raw = raw.replace(os.sep, "/")
        if raw.startswith("./"):
            raw = raw[2:]
        try:
            line = int(item.get("line") or 0)
        except (TypeError, ValueError):
            line = 0
        findings.append((raw, line,
                         str(item.get("code") or "?"),
                         str(item.get("level") or ""),
                         " ".join(str(
                             item.get("message") or "").split())))
    findings.sort(key=lambda row: (row[0], row[1], row[2]))
    failing = [f for f in findings if f[3] in FAIL_LEVELS]
    if proc.returncode == 1 and not failing:
        return _fail_run(
            "the analyzer reported failure but named no "
            "finding at or above the warning threshold",
            proc.stderr)
    for path, line, code, level, message in findings:
        text = (f"hadolint: {_display(path)}:{line} {code} "
                f"{level}")
        if level not in FAIL_LEVELS:
            text += " (below the warning threshold)"
        if message:
            text += f": {message}"
        print(text)
        if level in FAIL_LEVELS:
            report_item("hadolint", "failure", args.range, text)
    if failing:
        print(f"hadolint: {len(failing)} finding(s) at or "
              f"above the warning threshold in "
              f"{len(picked)} Dockerfile(s) — this check fails")
        return 1
    if findings:
        print(f"hadolint: {len(findings)} finding(s), all "
              "below the warning threshold (info/style) — "
              "printed, not failing")
    else:
        print(f"hadolint: no findings in {len(picked)} "
              "Dockerfile(s) at the range tip")
    return 0


if __name__ == "__main__":
    sys.exit(main())
