# How a round of work gets built

This is the shape we use when software agents do the building. It has
two halves: a panel that argues about what *should* happen, and a
pipeline that does the work in a fixed order. The panel never touches
the building directly, and the pipeline never re-opens the panel's
arguments.

## First, the panel argues

Before anything is built — when a project starts, when a new round of
work begins, and again when the finished work is proposed for merging —
a panel of reviewers looks at the plan. Each reviewer is a written
role: a point of view plus a checklist. One checks the work the way a
careful outsider would. One asks whether the scope is bigger than the
problem deserves. One argues the worst case: what breaks, what it
commits us to. One is allowed only to ask whether something is
possible, and to look for a legitimate way through. One thinks about
the person who will use the thing. One thinks about how it could be
attacked or misused.

They do not have to agree, and their disagreement is the point:
different points of view catch different problems.

## One voice sorts it out

A single coordinator — call it the consolidator — reads everything the
panel said and sorts it into two piles:

- **Where the panel agrees**, the decision is made, written into a
  running record (what was decided, why, and on what evidence), and
  work proceeds. Nobody waits for a human on these.
- **Where the panel disagrees**, the question goes to the human owner,
  with the arguments on both sides. The owner rules; the ruling is
  final.

The panel then goes quiet. It does not supervise the building, and it
does not send the builder instructions of its own.

## Then the pipeline builds, in a fixed order

1. **A planner and test-writer** take the settled plan and cut it into
   a narrow, specific job. Before anyone writes the real code, the
   test-writer writes the tests that will prove the job is done. The
   builder is allowed to read and run those tests but never to change
   them — that separation is what keeps "done" honest.
2. **One builder** does the work, following the single consolidated
   instruction set: the plan, the scope, and the tests. Not five
   opinions — one brief.
3. **Automated checks** verify the result: the tests pass, nothing
   forbidden slipped in, the project's standing rules hold. These
   checks are mechanical, and no agent is allowed to weaken them to
   make its own work pass.
4. **A reviewer** examines the finished work and reports problems. The
   builder fixes them, the checks run again, and this back-and-forth
   continues until the work is clean. It is deliberately narrow: the
   builder, the checks, and the reviewer's specific findings — no
   panel, no new debates.

## The panel returns at the end

When the work is proposed for merging, the panel looks once more, this
time at what was actually built rather than what was planned. Anything
it catches follows the same sorting: agreement is recorded and acted
on, disagreement goes to the owner.

## Where the human sits

The owner is never the messenger. Nothing in this shape requires a
person to carry feedback from one agent to another, copy a file, or
relay a result. The owner sees three things:

- **Decisions waiting** — the questions the panel could not settle,
  each with a recommendation.
- **Decisions already made** — the written record of what was decided
  without them, and why, so any of it can be revisited.
- **A short summary** of what was built and how it works, because
  seeing a finished feature described plainly sometimes sparks the
  best feedback of all.

Everything else runs on its own until one of those three needs the
owner's attention.

## Two standing rules

- **Seats are earned.** Each panel role is kept only while it keeps
  catching problems the other roles miss. A role that stops adding
  anything new is retired, and a new one can be proposed the same way.
- **Roles are portable.** Every role is written as a plain document —
  its point of view, its checklist, what it receives and what it must
  hand back — so the same panel can work inside different agent tools
  without being rewritten for each one.
