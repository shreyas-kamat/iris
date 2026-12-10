---
description: Run or resume Phase 10 (Iris redesign: glass, rounded cards, Calm motion, area by area) from its progress log
---

Work on Phase 10 for Iris, following the run book exactly.

1. Read `docs/superpowers/plans/2026-11-17-next-phases-run.md` in full, then
   `docs/superpowers/plans/2026-11-17-next-phases-progress.md`. Read the redesign spec
   `docs/superpowers/specs/2026-12-11-iris-redesign-design.md`, and the current subphase's plan header (Global
   Constraints, Review Focus, file list) once its plan exists.
2. Follow "Starting or resuming a chat" in the run book for **Phase 10**: find the first Phase 10 row that is not `done`,
   check the branch and git against the log, and check that the model you are running as is not lower than the one that
   row needs. Models are Opus, Sonnet or Haiku only. If yours is lower, stop and tell the user which to switch to; do
   not edit code.
3. If `R-spec` is not `done`, ask the user whether they approve the redesign spec. Record their answer in the log, and
   apply any changes they ask for to the spec first.
4. By the row's stage:
   - **Mock** (`*-mock`): load the `mobile-app-ui-design` skill and `superpowers:brainstorming`; build browser mockups
     of the area from the spec with the visual companion; get the user's approval; write the approved values into the
     spec's section for that area. No product code.
   - **Plan** (`*-plan`): load `mobile-app-ui-design` and invoke `superpowers:writing-plans`. FD-plan first shows light
     mode and the component sheet in the browser for approval. End the plan with a segment table and replace the
     subphase's `build` row in the log with its segments.
   - **Build, Mechanical, Device, Review**: carry on task by task with `superpowers:executing-plans`, logging after each
     one, until the next segment boundary or a blocker.

   Then stop and say what the run book tells you to say.

$ARGUMENTS
