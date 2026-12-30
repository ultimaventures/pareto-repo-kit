#!/usr/bin/env python3
"""Self-modification classification over a committed range
(ns-19).

The anti-gaming rule: if a change can modify the check that
judges it, the check is broken. This engine is the mechanical
piece -- pure path analysis over the COMMITTED range (never
the working tree): every path the range touches is classified
against the self-judging set, the paths whose change can
modify the gate that judges the change itself:

  .github/workflows/**   (gate workflow)
  repo-kit.toml          (gate configuration)
  the check tiers' own root config files -- osv-scanner.toml,
  .hadolint.yaml, .hadolint.yml, _typos.toml, typos.toml,
  .typos.toml, .jscpd.json, .coderabbit.yaml, pyproject.toml,
  .clang-format, _clang-format, .clang-format-ignore,
  .clang-tidy, .gersemirc,
  .cmake-format.yaml, .cmake-format.yml
                         (check configuration)
  hooks/**               (gate hook)
  tools/**               (gate tool)
  install/**             (gate installer)
  tests/**               (gate tests)

The first three sets are gate surface in ANY gated repo:
the caller workflow lives under .github/workflows/,
repo-kit.toml configures the gate, and the root config
files configure the checks judging the push (pyproject.toml
among them — it can carry [tool.typos] config, ns-47 fix
pass, finding 1). The four tooling prefixes are different:
they are the gate's judging surface only when the pushed
repo IS a tooling checkout, so they apply only when the
repo is recognisably one — its tree, at the range's tip or
at its base, carries BOTH of the kit's marker files,
install/repo-kit and hooks/pre-push (ns-47 fix pass,
finding 2: an ordinary project's own tools/ or tests/
directory is ordinary project surface, and in agent mode
classifying it would hard-block normal work there). The
config names count only at the repo ROOT -- a
docs/repo-kit.toml or sub/osv-scanner.toml is an ordinary
file. A DELETED path still counts: removing a workflow
modifies the judging surface exactly as editing it does,
and a range that deletes a marker file still counts as a
tooling-repo range (the base tree carried the markers).

This is NOT a thirteenth canonical check. The pre-push
dispatcher runs the classification for every push, prints the
escalation lines, and threads the result into the ns-24
report's attention section and the ns-25 stamp's own fields
(self_modification / self_modification_paths) alongside the
twelve canonical check records. PERSONAL mode: the push
proceeds (the owner is the human reviewer). AGENT mode: the
dispatcher blocks the push, and a one-push override allowance
does NOT bypass the block.

Modes:
  --list   print the number of matched paths (the count
           only; exit 0 whenever the range could be read)
  (run)    print one escalation line per matched path,
             self-modification: <path> (<set>) -- mandatory
             human review (with an em dash), and exit 1; a
             clean range prints
             "self-modification: no self-modifying paths in
             range" and exits 0; an unreadable range exits 2,
             failing closed (the other engines' shape).

Stdlib only.
"""

import argparse
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_blobs  # noqa: E402
from gate_common import GitFailure, git, range_commits  # noqa: E402

CHECK_CONFIG_NAMES = frozenset({
    "osv-scanner.toml", ".hadolint.yaml", ".hadolint.yml",
    "_typos.toml", "typos.toml", ".typos.toml", ".jscpd.json",
    ".coderabbit.yaml", "pyproject.toml", ".clang-format",
    "_clang-format", ".clang-format-ignore", ".clang-tidy",
    ".gersemirc",
    ".cmake-format.yaml", ".cmake-format.yml",
})

# The universal prefix: gate surface in every gated repo.
_WORKFLOW_PREFIX = (".github/workflows/", "gate workflow")

# The tooling prefixes: gate surface only in a repo that
# is recognisably the tooling checkout (see the header).
_TOOLING_PREFIXES = (
    ("hooks/", "gate hook"),
    ("tools/", "gate tool"),
    ("install/", "gate installer"),
    ("tests/", "gate tests"),
)

# The kit's marker files: a tree carrying BOTH is the
# tooling repo (or a fork of it). An ordinary project may
# have a hooks/ or tools/ directory; it does not carry an
# install/repo-kit beside a hooks/pre-push.
TOOLING_MARKERS = ("install/repo-kit", "hooks/pre-push")


def classify(path, tooling=False):
    """The self-judging set PATH belongs to, or None. Pure
    path classification: anchored at the repo root, so
    lookalikes below subdirectories never match. The
    tooling prefixes match only when TOOLING says the
    pushed repo is recognisably the tooling repo."""
    if path == "repo-kit.toml":
        return "gate configuration"
    if path in ("CODEOWNERS", ".github/CODEOWNERS",
                "docs/CODEOWNERS"):
        # R10-B (v0.6.3): who may approve is gate surface.
        return "code ownership"
    if path in CHECK_CONFIG_NAMES:
        return "check configuration"
    prefix, label = _WORKFLOW_PREFIX
    if path.startswith(prefix) and len(path) > len(prefix):
        return label
    if tooling:
        for prefix, label in _TOOLING_PREFIXES:
            if path.startswith(prefix) \
                    and len(path) > len(prefix):
                return label
    return None


def _tree_carries_markers(repo, sha):
    """True when SHA's tree carries both kit marker files."""
    try:
        out = git(repo, "ls-tree", "-r", "--name-only", sha,
                  check=True)
    except GitFailure:
        return False
    names = set(out.splitlines())
    return all(m in names for m in TOOLING_MARKERS)


def _is_tooling_repo(repo, range_expr):
    """Whether the pushed repo is recognisably the tooling
    repo for this range: the markers are present in the
    range's TIP tree or in its BASE tree (the parent of the
    oldest commit in the range — so a range that deletes a
    marker file still counts). Raises GitFailure when the
    range cannot be read."""
    shas = range_commits(repo, range_expr)
    if not shas:
        return False
    if _tree_carries_markers(repo, shas[0]):
        return True
    base = shas[-1]
    try:
        parent = git(repo, "rev-parse", f"{shas[-1]}^",
                     check=True).strip()
        if parent:
            base = parent
    except GitFailure:
        pass
    return _tree_carries_markers(repo, base)


def range_paths(repo, range_expr):
    """The range's changed paths, first-seen order,
    deduplicated -- the per-commit diff-tree walk the report
    uses (gate_report._range_diff_stats' shape), so every
    range form (A..B, a bare tip, a rev-list expression) is
    answered the same way and deletions are included (a
    name-only diff lists a deleted path exactly once, on the
    commit that deleted it). Raises GitFailure when the range
    cannot be read."""
    paths = []
    seen = set()
    for sha in range_commits(repo, range_expr):
        out = git(repo, "diff-tree", "--pretty=format:",
                  "--root", "-r", "-m", "--first-parent",
                  "--name-only", sha, check=True)
        for line in out.splitlines():
            path = line.strip()
            if path and path not in seen:
                seen.add(path)
                paths.append(path)
    return paths


def matched_paths(repo, range_expr):
    """[(path, set label)] for the range's self-judging
    paths, in first-seen order. Raises GitFailure /
    check_blobs.RangeFailure when the range cannot be read."""
    tooling = _is_tooling_repo(repo, range_expr)
    out = []
    for path in range_paths(repo, range_expr):
        label = classify(path, tooling)
        if label is not None:
            out.append((path, label))
    return out


def escalation_line(path, label):
    return (f"self-modification: {path} ({label}) "
            "— mandatory human review")


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--repo", default=".")
    ap.add_argument("--range", required=True)
    ap.add_argument("--list", action="store_true")
    args = ap.parse_args(argv)
    repo = os.path.abspath(args.repo)
    try:
        matched = matched_paths(repo, args.range)
    except (GitFailure, check_blobs.RangeFailure) as exc:
        print(f"self-modification: {exc} — failing closed",
              file=sys.stderr)
        return 2
    if args.list:
        print(len(matched))
        return 0
    if not matched:
        print("self-modification: no self-modifying paths "
              "in range")
        return 0
    for path, label in matched:
        print(escalation_line(path, label))
    return 1


if __name__ == "__main__":
    sys.exit(main())
