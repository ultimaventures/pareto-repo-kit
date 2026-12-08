#!/usr/bin/env python3
"""repo_adopt.py -- the pre-push adoption prompt (ns-29,
ADOPTION FLOW CORRECTED, owner 2026-12-07).

The dispatcher calls this AFTER every check has run and
only when the push is otherwise going to be allowed
(personal mode, full profile, the repo-checks tier in
force). The gate is a PRE-push hook — the push has not
happened yet — so drift noticed by the tier can be fixed
before it: for each drift item (an ecosystem declaration
repo-kit.toml lacks; a detected language whose defaults
set is not installed), this asks on /dev/tty "Add it
now? [y/N]". On yes it performs the adoption/install
through tools/defaults_offer.py — the SAME engine
`repo-kit setup` drives, so a yes means the same thing
wherever it is given — then RE-RUNS the tier, and the
re-run's verdict becomes part of this push's verdict (a
failure stops the push, correctly, before it happens).
On no, the item is recorded in git config
repokit.declined-adoptions and the prompt never asks
about it again (the drift NOTICE in non-interactive
output may still appear; only the interruption stops).
The adoption writes the working-tree repo-kit.toml — it
is not part of the push in progress, and the report says
to commit it.

Guards, in order: agent mode — never (this process exits
silently; the tier's agent-mode drift lines are marked
"surface to user" for the owner instead). Push already
blocked — the dispatcher never calls here. No terminal
(GUI/IDE pushes) — notice only, never a hang: language
drift gets its notice line here (the tier already
printed the declaration notices), and nothing is asked.
A question with no answer inside the timeout is a No.

This step is an OFFER, not a check: a failure inside it
(a broken manifest, an unreadable config) is printed
loudly and the push proceeds as the checks left it. The
one exception is the re-run: its failure is a check
result, and it stops the push.

Usage: repo_adopt.py [--repo .]   (cwd is the repo root
when the dispatcher calls it)
"""

import argparse
import os
import select
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import coverage_gap  # noqa: E402
import defaults_offer  # noqa: E402
import repo_checks  # noqa: E402

TIMEOUT_SECONDS = 60


def _ask_tty(tty, question):
    """Ask on the tty; True only for an explicit y/yes.
    The bounded read follows coverage_gap's discipline:
    the WHOLE answer lives under the deadline, a partial
    line at the deadline is not an answer, EOF with a
    complete newline-less answer counts."""
    try:
        tty.write(question.encode("utf-8"))
        deadline = time.monotonic() + TIMEOUT_SECONDS
        buf = bytearray()
        saw_eof = False
        expired = False
        while b"\n" not in buf:
            left = deadline - time.monotonic()
            if left <= 0:
                expired = True
                break
            ready, _, _ = select.select([tty], [], [], left)
            if not ready:
                expired = True
                break
            chunk = os.read(tty.fileno(), 1)
            if not chunk:
                saw_eof = True
                break
            buf.extend(chunk)
        if b"\n" not in buf and (expired or not saw_eof
                                 or not buf):
            return False
        line = bytes(buf).decode("utf-8", "replace")
        return line.strip().lower() in ("y", "yes")
    except OSError:
        return False


def _collect_items(repo):
    """The drift items to offer, as dicts with kind
    ("decl"/"lang"), the decline key, the context line to
    print, and the payload the engine needs. Raises
    defaults_offer.OfferError on a broken repo-kit.toml —
    but the dispatcher only calls here when the tier
    passed, and the tier fails closed on a broken config,
    so that path is a belt-and-braces loud print, not a
    live one."""
    items = []
    cands, error = defaults_offer.adoption_candidates(repo)
    if error is not None:
        raise defaults_offer.OfferError(
            f"repo-kit.toml {error}")
    for slot in repo_checks.SLOTS:
        if slot not in cands:
            continue
        where, invoke = cands[slot]
        items.append({
            "kind": "decl", "key": f"decl:{slot}",
            "slot": slot,
            "context": f"repo-checks: {where} is not in "
                       f"repo-kit.toml, so it did not run "
                       f"(adopting adds {slot} = \"{invoke}\").",
            "notice": None,
        })
    installed = repo_checks.installed_default_sets(repo)
    detected = repo_checks.detect_languages(repo)
    for lang in repo_checks.LANGUAGES:
        if lang not in detected or lang in installed:
            continue
        name = repo_checks.LANGUAGE_NAMES[lang]
        items.append({
            "kind": "lang", "key": f"lang:{lang}",
            "lang": lang,
            "context": f"repo-checks: this repo has {name} "
                       f"files ({detected[lang]}) but the "
                       f"{name} defaults (formatter, linter, "
                       "test runner, example tests) are not "
                       "installed.",
            "notice": f"repo-checks: note — this repo has "
                      f"{name} files ({detected[lang]}) but "
                      f"the {name} defaults are not "
                      "installed, so no "
                      f"{name} checks ran. Run repo-kit "
                      "setup . to install them.",
        })
    return items


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--repo", default=".")
    args = ap.parse_args(argv)
    repo = os.path.abspath(args.repo)
    if repo_checks._agent_mode():
        # Agent mode: never a prompt, never an offer — the
        # tier's surface-to-user lines are the channel.
        return 0
    try:
        items = _collect_items(repo)
    except defaults_offer.OfferError as exc:
        print(f"repo-checks: the adoption step could not "
              f"read the repo's declarations ({exc}) — "
              "skipping it; the push proceeds as the checks "
              "left it.")
        return 0
    except Exception as exc:  # the offer must not break a push
        print(f"repo-checks: the adoption step hit a "
              f"problem and was skipped ({exc}) — the push "
              "proceeds as the checks left it.")
        return 0
    if not items:
        return 0
    declines = set(defaults_offer.read_declines(repo))
    tty = coverage_gap._tty()
    if tty is None:
        # No terminal: notice only, never a hang. Declara-
        # tion drift was already noticed by the tier; the
        # language notices live here.
        for item in items:
            if item["notice"]:
                print(item["notice"])
        return 0
    accepted_slots, accepted_langs, new_declines = [], [], []
    try:
        for item in items:
            if item["key"] in declines:
                continue
            print(item["context"])
            if _ask_tty(tty, "Add it now? [y/N] "):
                if item["kind"] == "decl":
                    accepted_slots.append(item["slot"])
                else:
                    accepted_langs.append(item["lang"])
            else:
                new_declines.append(item["key"])
                print("repo-checks: noted — the prompt will "
                      "not ask about this again (re-running "
                      "repo-kit setup . can still add it).")
    finally:
        tty.close()
    if new_declines:
        defaults_offer.add_declines(repo, new_declines)
    if not accepted_slots and not accepted_langs:
        return 0
    try:
        written = []
        if accepted_slots:
            w, _n = defaults_offer.apply_adoption(
                repo, accepted_slots)
            written += w
        if accepted_langs:
            w, _n, _s = defaults_offer.apply_install(
                repo, accepted_langs)
            written += w
    except defaults_offer.OfferError as exc:
        print(f"repo-checks: the adoption could not be "
              f"written ({exc}) — the push proceeds as the "
              "checks left it.")
        return 0
    for line in written:
        print(f"repo-checks: wrote {line}")
    print("repo-checks: the adoption wrote to your working "
          "tree — repo-kit.toml (and any seeded files) are "
          "not part of this push; commit them.")
    print("repo-checks: re-running the repo's declared "
          "checks with the additions…")
    rerun = subprocess.run(
        [sys.executable, "-E", "-s",
         os.path.join(os.path.dirname(
             os.path.abspath(__file__)), "repo_checks.py"),
         "--repo", repo])
    if rerun.returncode != 0:
        print("repo-checks: the newly added checks FAILED "
              "— push stopped. The push has not happened; "
              "fix the failure (or remove the declaration "
              "from repo-kit.toml) and re-push.")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
