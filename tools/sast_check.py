#!/usr/bin/env python3
"""SAST / dangerous-sink report over the code files a range
changes (ns-18).

The kit's other tiers check secrets, hygiene, dependencies
and quality signals; none of them parses code structure or
names the dangerous sinks a change opens — eval() on a
tool-derived string, pickle.loads on untrusted bytes,
subprocess with shell=True, yaml.load without a safe loader.
This tier runs the established analyzer for that job —
Opengrep (pinned in tools/dependencies.txt; the ns-18 spike
picked it over Semgrep CE and Bandit: LGPL engine including
the cross-function taint Semgrep moved commercial,
multi-vendor governance, one self-contained signed binary,
no Python runtime) — over the kit's OWN vendored ruleset
(tools/sast-rules/), written for this tier and owned by
repo-kit. No rule is ever pulled from a registry at run
time: the invocation names only the local rules directory,
asks for JSON. Opengrep has no metrics/telemetry to turn
off (it removed the Semgrep-era --metrics flag entirely; the
engine rejects it), so no metrics flag is passed. Semgrep CE reads the
same rule format and is the documented fallback engine if
Opengrep stalls (the spike records the trade).

SCOPE — the range's CHANGED code files (the complexity
tier's applicability set and picker, reused, so "changed
code file" means one thing across the gate), read from the
range tip's committed BLOBS (extracted via check_blobs,
never read from the working tree — the v0.4.8 rule every
content tier follows). Uncommitted edits can neither hide a
committed sink nor invent one. A file over the extraction
limit is counted and reported as not scanned, never
silently dropped.

VERDICTS (the complexity / duplication precedent):
findings are INFORMATION — the report renders as an
attention list (file, line, rule) and exits 0 however the
scan lands; report-first covers what the tier FINDS. What
fails the check (exit 1) is the tier failing to RUN — the
engine erroring, timing out, producing unparseable output,
or reporting errors of its own in its JSON errors[] array:
a scan that did not complete is not a scan that passed.
A missing engine is decided by the wrapper before this
script runs (coverage gap in personal mode, fail-closed
in agent mode / the security profile — the osv /
duplication / complexity arrangement).

Modes:
  --list   print the number of changed code files in the
           range (the check script decides the
           missing-binary coverage gap from this, BEFORE
           needing the binary)
  (run)    scan and report; exit 0 whenever the report
           rendered (any findings), 1 when the tier could
           not run, 2 when the range cannot be read.
"""

import argparse
import json
import os
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_blobs  # noqa: E402
from complexity_check import _pick_changed_code_files  # noqa: E402
from gate_common import report_item  # noqa: E402

TIMEOUT_S = 600  # Opengrep is a local, offline scan;
# generous but finite — a wedged scan fails, never hangs
# (the gate_common rule for external calls).
MAX_ATTENTION_ROWS = 50


def _tooling_root():
    return os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def _rules_dir():
    return os.path.join(_tooling_root(), "tools", "sast-rules")


def _display(path):
    """A path for printing: undecodable bytes replaced, never
    a crash (the manifest idiom from check_blobs)."""
    return path.encode("utf-8", "surrogateescape").decode(
        "utf-8", "replace")


def _fail_run(reason, stderr_text=""):
    print(f"sast: {reason} — the SAST scan could not "
          "complete, so this tier FAILED TO RUN: that is "
          "not a finding and it is not a pass. Report-first "
          "covers what the analyzer FINDS, not whether it "
          "ran. Fix the analyzer install (opengrep 1.33.1, "
          "tools/dependencies.txt), or disable this check "
          "for this repo: repo-kit checks --off sast.")
    tail = (stderr_text or "").strip().splitlines()[-10:]
    for line in tail:
        print(f"    {line}")
    return 1


def _run_engine(root, rules_dir):
    """(findings, rc): findings is [(path, line, rule_id,
    message)] sorted, or None with rc the fail-closed exit
    code (the failure already reported) when the engine
    could not complete. The engine runs as `opengrep scan`
    — never `opengrep ci`, whose default error suppression
    would hide exactly the failures this tier must surface
    (the ns-18 spike) — with only the vendored rules as its
    config: no registry, no auto config, no metrics flag
    (Opengrep removed metrics; the flag is an unknown option)."""
    cmd = ["opengrep", "scan", "--config", rules_dir,
           "--json", root]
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
    try:
        doc = json.loads(proc.stdout)
    except (ValueError, TypeError):
        doc = None
    if not isinstance(doc, dict):
        return None, _fail_run(
            "the analyzer exited 0 but its report could not "
            "be read", proc.stderr)
    errors = doc.get("errors") or []
    if errors:
        named = []
        for err in errors[:5]:
            if isinstance(err, dict):
                named.append(str(
                    err.get("message") or err.get("type")
                    or err)[:300])
            else:
                named.append(str(err)[:300])
        return None, _fail_run(
            "the analyzer reported errors of its own: "
            + "; ".join(named), proc.stderr)
    findings = []
    for result in doc.get("results") or []:
        if not isinstance(result, dict):
            continue
        raw_path = result.get("path") or ""
        if os.path.isabs(raw_path):
            raw_path = os.path.relpath(raw_path, root)
        raw_path = raw_path.replace(os.sep, "/")
        if raw_path.startswith("./"):
            raw_path = raw_path[2:]
        start = result.get("start") or {}
        try:
            line = int(start.get("line") or 0)
        except (TypeError, ValueError):
            line = 0
        extra = result.get("extra") or {}
        message = " ".join(
            str(extra.get("message") or "").split())[:200]
        rule_id = str(result.get("check_id") or "?")
        # The engine namespaces a rule id by the config's
        # path when the config is a directory (the dotted
        # filesystem path of tools/sast-rules rides in front
        # of the id the rule file declares). The report names
        # the rule as the kit declares it — the part from the
        # kit's own "repokit." prefix on.
        marker = ".repokit."
        if marker in rule_id:
            rule_id = "repokit." + rule_id.rsplit(marker, 1)[1]
        findings.append((raw_path, line, rule_id, message))
    findings.sort(key=lambda row: (row[0], row[1], row[2]))
    return findings, 0


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--repo", default=".")
    ap.add_argument("--range", required=True)
    ap.add_argument("--list", action="store_true")
    args = ap.parse_args(argv)
    repo = os.path.abspath(args.repo)
    try:
        _tip, tree, _added, picked = _pick_changed_code_files(
            repo, args.range)
    except check_blobs.RangeFailure as exc:
        print(f"sast: {exc} — failing closed",
              file=sys.stderr)
        return 2
    if args.list:
        print(len(picked))
        return 0
    if not picked:
        print("sast: no changed code files in range")
        return 0

    with tempfile.TemporaryDirectory(
            prefix="repokit-sast-") as tmp:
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
        findings = []
        if measured:
            findings, rc = _run_engine(root, _rules_dir())
            if findings is None:
                return rc

    out = []
    if skipped:
        out.append(
            f"sast: {skipped} changed file(s) were over "
            "the extraction limit and were NOT scanned")
    if findings:
        out.append(
            "sast: attention — dangerous sinks in the code "
            "this change touches, by file and line:")
        shown = findings[:MAX_ATTENTION_ROWS]
        for path, line, rule_id, message in shown:
            text = (f"sast: attention: {_display(path)}:{line} "
                    f"{rule_id}")
            if message:
                text += f" — {message}"
            out.append(text)
            report_item("sast", "attention", args.range, text)
        if len(findings) > len(shown):
            out.append(
                f"sast: … and {len(findings) - len(shown)} "
                "more on the attention list (run opengrep "
                "with tools/sast-rules for the full list)")
        out.append(
            f"sast: {len(findings)} dangerous sink(s) in "
            f"{len(measured)} changed code file(s) at the "
            "range tip. Report-only in v0.5: findings are "
            "information — this check does not stop the push.")
    elif not measured:
        # Every picked file was over the extraction limit:
        # nothing was scanned, and the closing line must
        # say so — the clean-scan sentence here would read
        # as a pass over files the engine never saw (ns-47
        # fix pass, nit 9b). The skipped line above carries
        # the count.
        out.append(
            "sast: nothing was scanned — every changed "
            "code file in the range was over the extraction "
            "limit. Report-only in v0.5: this check does "
            "not stop the push, but it also reports no "
            "clean result.")
    else:
        out.append(
            "sast: no dangerous sinks found in the "
            f"{len(measured)} changed code file(s) at the "
            "range tip. Report-only in v0.5: this check "
            "does not stop the push.")
    print("\n".join(out))
    return 0


if __name__ == "__main__":
    sys.exit(main())
