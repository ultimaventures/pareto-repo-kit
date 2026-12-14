# Releasing repo-kit

Maintainer-only. **Consumers never do any of this** — a repo that
uses repo-kit pins a release tag that already exists and needs no
tags of its own. This flow exists because repo-kit's release PR is
also the change that bumps the pins to the new version, and the
gate checks the tooling out at the pinned ref: the tag has to
exist before the PR's own gate leg can pass, and a squash merge
creates a new commit, so the tag moves once at the end. The tag
itself is the immutable version pin for the gate machinery (the
reusable-workflow ref, the tooling checkout, and the consistency
`check_pins` enforces) — it is not ceremony.

1. Build the round. The release PR bumps `VERSION` and every pin
   to the new version; `check_pins` fails the PR if they disagree.
2. Open the PR. Expect the `gate / gate` job to fail its tooling
   checkout at first — the new tag does not exist yet. That
   failure is this flow's known first act, not a defect.
3. Tag the PR branch head — one command:

   ```sh
   scripts/start-release.sh
   ```

   It reads the version from `VERSION`, shows the tag it will
   create, and asks for confirmation before tagging this
   branch's head and pushing branch + tag. It refuses on the
   default branch, on a dirty tree, or if the tag already
   exists. (By hand: `git tag vX.Y.Z && git push origin
   vX.Y.Z`.) Re-run `gate / gate`; all three jobs should now
   pass. (The warnings tier may still print reminder-only
   warnings — commit format, file hygiene. They never block.)
4. Merge the PR (the bypass covers the self-approval, per the
   ruleset variant in force).
5. Move the tag onto the merge commit — one command:

   ```sh
   scripts/finish-release.sh
   ```

   It reads the version from `VERSION` (nobody types the tag),
   checks out `main`, pulls, and force-moves the tag — but only
   after verifying the merge commit's tree is identical to the
   tagged tree. If the merge changed content, it refuses and
   says why; a moved tag must never rename different content.
6. File the three job logs with the round's review evidence.

Done: `main` carries the release, and the version tag points at
its merge commit.

## Re-tag discipline

The release tag sits on the FINAL branch head. Any commit that
lands after tagging — a fix, or a bot refresh such as the
codebase-map write-back — moves the head, so the tag must be
re-pointed (re-created on the new head) before the merge. A tag
left pointing at a superseded head names a tree the release no
longer is. `finish-release.sh`'s tree-identity refusal is the
backstop that catches a missed re-tag at the end; it is not the
plan — the plan is to re-tag when the head moves.
