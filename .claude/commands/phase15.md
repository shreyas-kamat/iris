---
description: Run or resume Phase 15 (Richer generated displays: GenUI fixes, then more components, charts, layouts, media and live displays) from its progress log
---

Work on Phase 15 for Iris, following the run book exactly.

1. Read `docs/superpowers/plans/2026-11-17-next-phases-run.md` in full (the Phase 15 audit findings and constraints
   matter), then `docs/superpowers/plans/2026-11-17-next-phases-progress.md`, then
   `docs/superpowers/specs/2026-10-31-genui-design.md`. Read the current subphase's plan header and spec if they exist.
2. Check that Phase 9.2's PS7 row is `done` in `docs/superpowers/plans/2026-11-06-phase9-progress.md`. If it is not,
   say so and stop: Phase 15 releases the same plugin.
3. Follow "Starting or resuming a chat" in the run book for **Phase 15**: find the first Phase 15 row that is not `done`,
   check the branch and git against the log, and check that the model you are running as is not lower than the one that
   row needs. Models are Opus, Sonnet or Haiku only. If yours is lower, stop and tell the user which to switch to.
4. If the next row is a Spec stage, invoke `superpowers:brainstorming` and write no product code. For 15.1, first
   reproduce each audit finding with a test so the spec rests on what the code does today. For 15.2 to 15.6, the run
   book's component lists are candidates: pick from them with the user, and mock new components in the browser before
   writing the spec. If it is a Plan stage, invoke `superpowers:writing-plans`. Otherwise carry on task by task,
   logging after each one, until the next segment boundary or a blocker.
5. The library is defined once in `lib/features/genui/render/iris_library.dart` and exported to
   `server/hermes-iris/catalog/`; never edit the exported JSON by hand. Rule 5 (server safety) applies to every plugin
   install and every live turn.

$ARGUMENTS
