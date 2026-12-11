---
description: Run or resume Phase 11 (Server setup from Iris: system facts, voice advisor, optimisation proposals, server settings) from its progress log
---

Work on Phase 11 for Iris, following the run book exactly.

1. Read `docs/superpowers/plans/2026-11-17-next-phases-run.md` in full (the Phase 11 "Known facts" list matters), then
   `docs/superpowers/plans/2026-11-17-next-phases-progress.md`. Read the current subphase's plan header and spec if
   they exist.
2. Check that Phase 9.2's PS7 row is `done` in `docs/superpowers/plans/2026-11-06-phase9-progress.md`. If it is not,
   say so and stop: Phase 11 changes the same plugin.
3. Follow "Starting or resuming a chat" in the run book for **Phase 11**: find the first Phase 11 row that is not `done`,
   check the branch and git against the log, and check that the model you are running as is not lower than the one that
   row needs. Models are Opus, Sonnet or Haiku only. If yours is lower, stop and tell the user which to switch to.
4. If the next row is a Spec stage, invoke `superpowers:brainstorming` and write no product code. If it is a Plan
   stage, invoke `superpowers:writing-plans`; the plan's first task is a live probe of every route it relies on.
   Otherwise carry on task by task, logging after each one, until the next segment boundary or a blocker.
5. Rule 5 (server safety) applies to every step that changes the user's server: say what will change, wait for a yes,
   save the old value first.

$ARGUMENTS
