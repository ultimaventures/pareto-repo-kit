#!/bin/sh
# finish-release.sh — the last step of a repo-kit release:
# move the version tag onto the merge commit on main.
#
# Maintainer-only (see RELEASING.md). The tag is read from
# the VERSION file — the same source check_pins keeps
# authoritative — so nobody types or remembers it. The move
# is guarded: the script refuses unless the tagged tree and
# main's tree are identical, so it can never silently retag
# different content under a released version name.
set -eu

cd "$(git rev-parse --show-toplevel)"

if [ -n "$(git status --porcelain)" ]; then
  echo "finish-release: working tree is not clean — commit or stash first." >&2
  exit 1
fi

version="v$(cat VERSION)"

if ! git rev-parse --verify "refs/tags/$version" >/dev/null 2>&1; then
  echo "finish-release: tag $version does not exist locally." >&2
  echo "It is created on the release PR's branch head before the merge (RELEASING.md, step 3)." >&2
  exit 1
fi

tagged_tree=$(git rev-parse "$version^{tree}")

git checkout main
git pull --ff-only

head_tree=$(git rev-parse "HEAD^{tree}")
if [ "$tagged_tree" != "$head_tree" ]; then
  echo "finish-release: refusing to move $version — the tagged tree differs from main's tree." >&2
  echo "The merge changed content; check why before tagging anything by hand." >&2
  exit 1
fi

git tag -f "$version"
git push -f origin "refs/tags/$version"
echo "finish-release: $version now points at $(git rev-parse --short HEAD) (tree $head_tree)"
