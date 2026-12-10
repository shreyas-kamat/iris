---
description: Run or resume Phase 10 (Fluid Iris: thinking bubble, bubble shadows, then chat, screen and voice motion) from its progress log
---

Work on Phase 10 for Iris, following the run book exactly.

1. Read `docs/superpowers/plans/2026-11-17-next-phases-run.md` in full, then
   `docs/superpowers/plans/2026-11-17-next-phases-progress.md`. Read the current subphase's plan header only (for 10.1:
   `docs/superpowers/plans/2026-11-17-thinking-bubble.md`, Global Constraints and Review Focus) and its spec.
2. Follow "Starting or resuming a chat" in the run book for **Phase 10**: find the first Phase 10 row that is not `done`,
   check the branch and git against the log, and check that the model you are running as is not lower than the one that
   row needs. Models are Opus, Sonnet or Haiku only. If yours is lower, stop and tell the user which to switch to; do
   not edit code.
3. Before B1 starts, ask the user to confirm they have read and accept the 10.1 spec and plan (the log's Setup entry
   says they had not yet). Record their answer in the log.
4. If the next row is a Spec stage, invoke `superpowers:brainstorming`, mock the motion in the browser before writing
   the spec, and write no product code. If it is a Plan stage, invoke `superpowers:writing-plans`. Otherwise carry on
   task by task, logging after each one, until the next segment boundary or a blocker. Then stop and say what the run
   book tells you to say.

$ARGUMENTS
