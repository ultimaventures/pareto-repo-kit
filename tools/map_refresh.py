#!/usr/bin/env python3
"""map_refresh.py -- keep the committed codebase map fresh in
CI, so nobody has to remember to run `repo-kit map`.

Owner ruling (ns-29 amendment, 2026-12-07): a freshness
mechanism that depends on a human remembering a command is a
mechanism that decays, and it contradicts the kit's 80/20
promise. So the provisioned gate workflow runs this unit on
pull requests and on pushes to main: it regenerates the map
(tools/codebase_map.py, from the pinned tooling checkout --
never from code the change itself supplies) and commits the
result back to the branch. The manual `repo-kit map` command
stays as the override; the pre-push staleness note stays as
the local signal.

THE INVARIANTS, enforced here in code, not by convention:

1. PATH RESTRICTION. The commit this unit creates touches
   dev-resources/codebase-map.md and nothing else. Before
   committing, the whole working tree is audited: any other
   modified, staged, deleted or untracked path (the tooling
   checkout inside the repo is the one named exception --
   --tooling-dir) aborts the run loudly and nothing is
   committed. After staging, the staged set is verified to
   be exactly the map before the commit is made.
2. CONVERGENCE. A map-only commit does not move the map's
   described-commit stamp (codebase_map's rule), so the
   refresh's own commit leaves the map fresh and the
   re-triggered run no-ops. A run that finds the map already
   current creates no commit at all.
3. AUTHORSHIP. The commit is authored and committed by the
   CI bot identity (github-actions[bot]), set per-invocation
   via -c -- never the checkout's configured user, never a
   human or agent identity.
4. GRACEFUL DEGRADATION. This unit is not a gate check and
   never joins the required-check set. Where the token
   cannot write (a fork PR is the workflow's own early-out;
   any other push denial lands here), the commit is left
   unpushed, a clear note is printed, and the exit code is
   3 -- which the workflow maps to a notice, not a failure.

Adoption stays deliberate (item 6's rule): a repo with no
committed map gets a note and a no-op, never a surprise
first map from a bot. Exit codes: 0 = refreshed, already
current, or not adopted; 1 = loud failure (the tree or the
staged set is not the map alone, or no branch to push);
2 = the map cannot be generated (not a repo, no commits --
codebase_map's MapFailure); 3 = committed but the push was
refused.

Stdlib only.
"""

import argparse
import os
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import codebase_map  # noqa: E402

MAP_PATH = codebase_map.MAP_PATH

BOT_NAME = "github-actions[bot]"
BOT_EMAIL = "41898282+github-actions[bot]@users.noreply.github.com"
COMMIT_SUBJECT = "docs: refresh codebase map (CI)"


class RefreshFailure(Exception):
    """A loud, commit-nothing failure (exit 1)."""


def _git(repo, *args, check=True):
    """Run git in REPO, returning stdout text. Raises
    RefreshFailure on a failed command when CHECK."""
    try:
        out = subprocess.run(["git", "-C", repo] + list(args),
                             capture_output=True, text=True,
                             encoding="utf-8", errors="replace",
                             timeout=120)
    except subprocess.TimeoutExpired:
        raise RefreshFailure(
            f"git {' '.join(args[:2])} timed out after 120s")
    if out.returncode != 0 and check:
        raise RefreshFailure(
            f"git {' '.join(args[:2])} failed: "
            f"{out.stderr.strip()[:300]}")
    return out


def _porcelain_paths(repo):
    """Every path git status reports -- modified, staged,
    deleted, renamed (both ends), untracked -- as a list.
    Porcelain v1 with -z (paths are never quoted) and
    --untracked-files=all (untracked directories are
    expanded, so the tooling-dir exclusion sees the files
    themselves)."""
    out = _git(repo, "status", "--porcelain=v1", "-z",
               "--untracked-files=all")
    tokens = out.stdout.split("\x00")
    paths = []
    i = 0
    while i < len(tokens):
        entry = tokens[i]
        i += 1
        if len(entry) < 4:
            continue
        xy, path = entry[:2], entry[3:]
        paths.append(path)
        if "R" in xy or "C" in xy:
            # A rename/copy entry carries a second path
            # (the source) as the next token.
            if i < len(tokens):
                paths.append(tokens[i])
                i += 1
    return paths


def _audit_tree(repo, tooling_dir):
    """Invariant 1, first half: after regeneration, the only
    path the working tree may report is the map itself (plus
    anything under the tooling checkout, which lives inside
    the repo in CI and is not the caller's content)."""
    offenders = []
    for path in _porcelain_paths(repo):
        if path == MAP_PATH:
            continue
        if tooling_dir and (path == tooling_dir
                            or path.startswith(tooling_dir + "/")):
            continue
        offenders.append(path)
    if offenders:
        raise RefreshFailure(
            "the working tree is not clean apart from the "
            "map -- refusing to commit anything. Other "
            "changed path(s): " + ", ".join(sorted(offenders)))


def refresh(repo, branch=None, remote="origin",
            tooling_dir=None, push=True):
    """Regenerate REPO's map and, when it moved, commit it
    back (bot-authored, map file only) and push. Returns the
    process exit code (see the module docstring)."""
    repo = os.path.abspath(repo)
    if not _git(repo, "rev-parse", "--git-dir",
                check=False).stdout.strip():
        print(f"map_refresh: {repo} is not a git repository",
              file=sys.stderr)
        return 2
    if not _git(repo, "rev-parse", "--verify", "-q", "HEAD",
                check=False).stdout.strip():
        print("map_refresh: this repo has no commits yet -- "
              "there is nothing to refresh", file=sys.stderr)
        return 2
    tracked = _git(repo, "ls-tree", "-r", "--name-only", "HEAD",
                   "--", MAP_PATH).stdout.strip()
    if not tracked:
        print(f"map_refresh: no committed codebase map "
              f"({MAP_PATH}) in this repo -- nothing to "
              "refresh. Adoption stays deliberate: run "
              "`repo-kit map` once and commit the result, "
              "and CI keeps it fresh from there.")
        return 0
    if push and not branch:
        branch = _git(repo, "branch", "--show-current").stdout \
            .strip()
        if not branch:
            print("map_refresh: detached HEAD and no --branch "
                  "given -- there is no branch to commit the "
                  "refresh back to; refusing to guess",
                  file=sys.stderr)
            return 1
    try:
        text, described, _info = codebase_map.generate_map(
            repo, ref="HEAD")
    except codebase_map.MapFailure as exc:
        print(f"map_refresh: {exc}", file=sys.stderr)
        return 2
    out_path = os.path.join(repo, MAP_PATH)
    existing = ""
    if os.path.exists(out_path):
        with open(out_path, encoding="utf-8") as fh:
            existing = fh.read()
    changed = existing != text
    if changed:
        os.makedirs(os.path.dirname(out_path), exist_ok=True)
        with open(out_path, "w", encoding="utf-8") as fh:
            fh.write(text)
    try:
        _audit_tree(repo, tooling_dir)
    except RefreshFailure as exc:
        print(f"map_refresh: {exc}", file=sys.stderr)
        return 1
    if not changed:
        print(f"map_refresh: {MAP_PATH} is already current "
              f"(describes commit {described[:12]}) -- no "
              "commit needed")
        return 0
    _git(repo, "add", "--", MAP_PATH)
    staged = [p for p in _git(
        repo, "diff", "--cached", "--name-only", "-z").stdout
        .split("\x00") if p]
    if staged != [MAP_PATH]:
        print(f"map_refresh: the staged set is {staged}, not "
              f"the map alone -- refusing to commit",
              file=sys.stderr)
        return 1
    _git(repo, "-c", f"user.name={BOT_NAME}",
         "-c", f"user.email={BOT_EMAIL}",
         "commit", "-q", "-m", COMMIT_SUBJECT,
         "-m", f"Regenerated by the provisioned CI map "
               f"refresh (tools/map_refresh.py); the map "
               f"describes commit {described}.")
    print(f"map_refresh: committed a refreshed {MAP_PATH} "
          f"(describes commit {described[:12]}) as "
          f"{BOT_NAME}")
    if not push:
        print("map_refresh: --no-push -- the commit is local "
              "only")
        return 0
    out = _git(repo, "push", remote,
               f"HEAD:refs/heads/{branch}", check=False)
    if out.returncode != 0:
        print(f"map_refresh: the refresh commit could not be "
              f"pushed to {remote}'s {branch}: "
              f"{out.stderr.strip()[:300]}")
        print("map_refresh: this is the cannot-write case "
              "(for example a token without write access to "
              "the branch) -- the map stays stale until a run "
              "that can write refreshes it. The refresh is "
              "not a gate check and does not fail one.")
        return 3
    print(f"map_refresh: pushed to {remote} {branch}")
    return 0


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--repo", default=".")
    ap.add_argument("--branch", default=None,
                    help="the branch to commit the refresh "
                         "back to (default: the checked-out "
                         "branch; a detached HEAD without "
                         "--branch is refused)")
    ap.add_argument("--remote", default="origin")
    ap.add_argument("--tooling-dir", default=None,
                    help="a directory inside the repo to "
                         "exclude from the clean-tree audit "
                         "(the CI tooling checkout, e.g. "
                         ".repo-tooling)")
    ap.add_argument("--no-push", action="store_true",
                    help="commit locally but do not push "
                         "(the commit is still bot-authored "
                         "and map-only)")
    args = ap.parse_args(argv)
    tooling_dir = None
    if args.tooling_dir:
        tooling_dir = args.tooling_dir.strip("/")
    return refresh(args.repo, branch=args.branch,
                   remote=args.remote, tooling_dir=tooling_dir,
                   push=not args.no_push)


if __name__ == "__main__":
    sys.exit(main())
