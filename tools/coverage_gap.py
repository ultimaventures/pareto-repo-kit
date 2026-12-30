#!/usr/bin/env python3
"""The coverage-gap decision, shared by every check
(v0.4.7, round 6 items 5 and 6).

A COVERAGE GAP is a check that cannot run at all — a
missing pattern list, a missing scanner binary. (Content a
scanner cannot *see* is no longer in this class: the gate's
scanners are attribute-immune by construction or by
invocation, so there is nothing left to ask about there.)
In personal mode a gap is decided here, once:

- REPOKIT_ALLOW_COVERAGE_GAPS=1 in the environment is the
  owner's explicit choice to proceed — honoured only on
  this personal-mode path (agent mode never calls here,
  and the dispatcher scrubs the variable besides).
- With a terminal, the run STOPS and asks on /dev/tty (a
  pre-push hook's stdin is git's ref-line pipe, never the
  keyboard). The question has a 60-second timeout — no
  answer counts as no — and a backgrounded process (not the
  terminal's foreground group) counts as no-terminal: its
  read would stop the job with SIGTTIN instead of failing
  cleanly.
- Without a terminal (CI, GUI clients) the gap fails
  closed, with the remedy in the message where the log
  reader will find it.

Answers are memoized per push in the file named by
REPOKIT_GAP_STATE (created and removed by the dispatcher),
keyed by the gap's summary: `git push --all` runs the
checks once per range, and the same gap must not ask
twice — while a DIFFERENT gap still asks on its own. The
memo records whether a decline was EXPLICIT (a typed
n/no/Enter) separately from a timeout / no-terminal /
terminal-error no: only an explicit decline aborts the
whole push, on the first answer AND on a memo replay, so
the replay must not upgrade a timeout into a decline.
Everything printed is escaped for control characters: the
summaries can contain filenames from pushed commits, and a
crafted name must not be able to fake or bury the [y/N]
line (round 6 item 6).

Used two ways: ci_checks imports coverage_gap_ok; the
shell checks execute this file with (summary, remedy) as
argv — exit 0 proceeds, exit 1 stops. Either way an
optional check name may ride along: when a gap is ACCEPTED
and the caller named its check, the acceptance is recorded
as that check's skip note for the ns-25 verification stamp
(gate_common.report_skip) — the wrapper exits 0, but the
stamp must still say the check did not run, and why.
"""

import hashlib
import os
import select
import sys

try:
    from gate_common import report_skip
except ImportError:  # a copied-out helper still decides gaps
    def report_skip(check, reason):
        pass

TIMEOUT_SECONDS = 60


def _clean(text):
    """Escape every non-printable / non-ASCII character, the
    same scheme repo-kit's override output uses, so a
    crafted filename cannot inject terminal controls."""
    return "".join(
        ch if 32 <= ord(ch) < 127 else
        f"\\x{ord(ch):02x}" if ord(ch) < 256 else
        f"\\u{ord(ch):04x}" for ch in text)


def _tty():
    """Open /dev/tty for asking, or return None when there
    is no terminal to ask on: the device does not open (no
    controlling terminal), GitHub Actions (no-terminal by
    rule — a run must never block on input), or this process
    group is not the terminal's foreground group (a
    backgrounded push)."""
    if os.environ.get("GITHUB_ACTIONS") == "true":
        return None
    try:
        tty = open("/dev/tty", "r+b", buffering=0)
    except OSError:
        return None
    try:
        if os.tcgetpgrp(tty.fileno()) != os.getpgrp():
            tty.close()
            return None
    except OSError:
        pass  # no tcgetpgrp on this platform: proceed
    return tty


def _memo(key):
    """(answer, explicit_decline) for KEY, or None. The
    stored value is y (accepted), n (declined without an
    explicit answer — timeout, terminal error, EOF junk),
    or x (explicitly declined). A legacy plain n reads as
    non-explicit: when in doubt, never abort a whole push
    on a decline nobody typed."""
    path = os.environ.get("REPOKIT_GAP_STATE")
    if not path:
        return None
    try:
        with open(path, encoding="utf-8") as fh:
            for line in fh:
                k, _, v = line.rstrip("\n").partition(" ")
                if k == key:
                    return v == "y", v == "x"
    except OSError:
        pass
    return None


def _memo_save(key, answer, explicit_decline=False):
    path = os.environ.get("REPOKIT_GAP_STATE")
    if not path:
        return
    value = "y" if answer else \
        "x" if explicit_decline else "n"
    try:
        with open(path, "a", encoding="utf-8") as fh:
            fh.write(f"{key} {value}\n")
    except OSError:
        pass


def _mark_gap_abort(check):
    """Record an explicit decline for the dispatcher (ns-59,
    whole-push form owner-ruled 2026-12-13): when
    REPOKIT_GAP_ABORT names a marker file (the dispatcher
    sets it per push), append this check's name. The
    dispatcher sees the non-empty marker after the check
    runs and stops the WHOLE push immediately — no further
    checks, no further ranges. Only explicit declines mark
    it — timeout, no-terminal and terminal-error declines do
    not, so CI still completes its full report. Standalone
    use (no dispatcher, var unset) is unchanged."""
    path = os.environ.get("REPOKIT_GAP_ABORT")
    if not path:
        return
    try:
        with open(path, "a", encoding="utf-8") as fh:
            fh.write(f"{check or 'coverage-gap'}\n")
    except OSError:
        pass


def coverage_gap_ok(summary, remedy, check=None):
    """True when the run may proceed despite the gap. When
    the caller names its CHECK, an acceptance is recorded as
    that check's skip note for the ns-25 stamp (the check
    exits 0 without running; the stamp says so)."""
    summary = _clean(summary)
    remedy = _clean(remedy)

    def accepted():
        if check:
            report_skip(
                check, f"{summary} (coverage gap accepted "
                       "for this push)")
        return True

    if os.environ.get("REPOKIT_ALLOW_COVERAGE_GAPS") == "1":
        print("coverage gap accepted for this push via "
              f"REPOKIT_ALLOW_COVERAGE_GAPS: {summary}")
        return accepted()
    key = hashlib.sha256(summary.encode("utf-8")).hexdigest()[:16]
    memo = _memo(key)
    if memo is not None:
        memo_answer, memo_explicit = memo
        print(f"coverage gap already answered this push "
              f"({'proceeding' if memo_answer else 'stopping'}): "
              f"{summary}")
        if memo_answer:
            return accepted()
        if memo_explicit:
            _mark_gap_abort(check)
        return False
    tty = _tty()
    if tty is None:
        print("::error::Pre-public gate: coverage gap with "
              "no terminal to confirm on — failing closed. "
              f"{summary} {remedy}")
        print("Pre-public gate: coverage gap with no "
              "terminal to confirm on — failing closed. "
              f"{summary} {remedy}")
        return False
    answer = None
    explicit_decline = False
    try:
        tty.write(f"COVERAGE GAP — {summary} Continue "
                  "anyway? [y/N] ".encode("utf-8"))
        # The WHOLE answer read lives under ONE deadline
        # (v0.4.8, pass 3): the old code bounded only the
        # select() wait for the first byte, then called
        # readline() — a partial line (bytes, no newline)
        # blocked the push indefinitely.
        #
        # The read is line-by-line within that same deadline
        # (v0.6.1): a line that is not a recognized token is
        # NOT an answer. A stray earlier keystroke queued in
        # the tty (typeahead) can concatenate with the real
        # answer ("yy") and the old one-line read treated
        # that as a decline; now an unrecognized line prints
        # a re-ask and reading continues until a recognized
        # token, EOF, or the deadline. Only the FINAL verdict
        # is memoized.
        import time
        deadline = time.monotonic() + TIMEOUT_SECONDS
        buf = bytearray()
        while answer is None:
            # Read one line (up to \n), EOF, or the deadline.
            deadline_expired = False
            saw_eof = False
            while b"\n" not in buf:
                left = deadline - time.monotonic()
                if left <= 0:
                    deadline_expired = True
                    break
                ready, _, _ = select.select([tty], [], [], left)
                if not ready:
                    deadline_expired = True
                    break
                chunk = os.read(tty.fileno(), 1)
                if not chunk:
                    saw_eof = True
                    break
                buf.extend(chunk)
            if b"\n" not in buf and (deadline_expired
                                     or not buf):
                # Deadline/timeout with a partial (or empty)
                # buffer, or an empty buffer at EOF: no answer
                # counts as no, per this module's contract
                # (v0.4.8 fix pass, secondary review item 6: a
                # newline-less buffer is evaluated ONLY on
                # EOF — at the deadline it is not an answer,
                # however complete it looks).
                print("coverage gap: no answer within "
                      f"{TIMEOUT_SECONDS}s — treating as no. "
                      f"{remedy}")
                _memo_save(key, False)
                return False
            line = bytes(buf).decode("utf-8", "replace")
            buf.clear()
            token = line.strip().lower()
            if token in ("y", "yes"):
                answer = True
            elif token in ("n", "no", ""):
                answer = False
                explicit_decline = True
            elif saw_eof:
                # An unrecognized partial line at EOF declines:
                # there is nobody left to re-ask.
                answer = False
            else:
                # The re-ask goes to the tty, like the
                # original prompt — a pre-push hook's stdout
                # is not guaranteed to reach the person at
                # the keyboard, and a re-ask printed there
                # would leave them facing silence until the
                # deadline.
                tty.write(("coverage gap: answer y or n — "
                           "that line was not a recognized "
                           "answer; please answer y or n. "
                           "Continue anyway? [y/N] "
                           ).encode("utf-8"))
    except OSError:
        # Never fail silently (v0.4.8, pass 3): a terminal that
        # errors mid-question is a no, WITH the reason and the
        # remedy where the user can see them.
        print("coverage gap: the terminal could not be read — "
              f"treating as no. {summary} {remedy}")
        _memo_save(key, False)
        return False
    finally:
        tty.close()
    _memo_save(key, answer, explicit_decline)
    if answer:
        print("coverage gap confirmed by the user for this "
              "push — proceeding.")
        return accepted()
    print("push stopped — the coverage gap was not "
          f"confirmed. {remedy}")
    if explicit_decline:
        _mark_gap_abort(check)
    return False


if __name__ == "__main__":
    _summary = (sys.argv[1] if len(sys.argv) > 1
                else "a check cannot run")
    _remedy = sys.argv[2] if len(sys.argv) > 2 else ""
    _check = sys.argv[3] if len(sys.argv) > 3 else None
    sys.exit(0 if coverage_gap_ok(_summary, _remedy, _check)
             else 1)
