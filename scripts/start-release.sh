#!/bin/sh
# start-release.sh — the middle step of a repo-kit release:
# tag the release PR's branch head with the new version and
# push branch + tag, so the PR's gate/gate leg can check out
# the tooling at the pinned ref (see RELEASING.md).
#
# Maintainer-only. The version is read from the VERSION file
# — the source check_pins keeps authoritative — and shown
# for confirmation; nobody types a tag, so the tag cannot
# disagree with the pins. After the merge, the tag moves
# onto the merge commit via scripts/finish-release.sh.
set -eu

cd "$(git rev-parse --show-toplevel)"

if [ -n "$(git status --porcelain)" ]; then
  echo "start-release: working tree is not clean — commit or stash first." >&2
  exit 1
fi

branch=$(git branch --show-current)
default_branch=$(git symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null | sed 's|^origin/||')
if [ -z "$default_branch" ]; then
  default_branch=$(git ls-remote --symref origin HEAD 2>/dev/null | awk '$1 == "ref:" && $3 == "HEAD" { sub("refs/heads/", "", $2); print $2 }')
fi
default_branch=${default_branch:-main}
if [ -z "$branch" ] || [ "$branch" = "$default_branch" ]; then
  echo "start-release: run this on the release PR's branch, not on the default branch ($default_branch) or a detached HEAD." >&2
  exit 1
fi

version="v$(cat VERSION)"

if git rev-parse --verify "refs/tags/$version" >/dev/null 2>&1; then
  echo "start-release: tag $version already exists locally (at $(git rev-parse --short "$version"))." >&2
  echo "If the PR is already merged, the remaining step is scripts/finish-release.sh." >&2
  exit 1
fi

if [ -n "$(git ls-remote origin "refs/tags/$version")" ]; then
  echo "start-release: tag $version already exists on origin but not locally — fetch it first (git fetch origin tag $version)." >&2
  exit 1
fi

printf 'start-release: tag this branch head (%s) as %s and push branch + tag? [y/N] ' "$(git rev-parse --short HEAD)" "$version"
read -r answer || { echo "start-release: no answer (the input ended) — not tagging." >&2; exit 1; }
case "$answer" in
  y|Y|yes|YES) ;;
  *) echo "start-release: not tagging."; exit 0 ;;
esac

git push origin "$branch"
git tag "$version"
git push origin "refs/tags/$version"
echo "start-release: $version now points at $(git rev-parse --short HEAD) on branch $branch."
echo "Next: re-run the PR's gate/gate job; after the merge, run scripts/finish-release.sh."
