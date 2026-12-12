---
description: Run or resume Phase 14 (Chat and voice extras: @ references, deliverable files, mixture-of-agents presets, wake word, live captions) from its progress log
---

Work on Phase 14 for Iris, following the run book exactly.

1. Read `docs/superpowers/plans/2026-11-17-next-phases-run.md` in full, then
   `docs/superpowers/plans/2026-11-17-next-phases-progress.md`. Read the current subphase's plan header and spec if
   they exist.
2. Follow "Starting or resuming a chat" in the run book for **Phase 14**: find the first Phase 14 row that is not `done`,
   check the branch and git against the log, and check that the model you are running as is not lower than the one that
   row needs. Models are Opus, Sonnet or Haiku only. If yours is lower, stop and tell the user which to switch to.
3. If the next row is a Spec stage, first check the feature against the Hermes docs
   (`https://hermes-agent.nousresearch.com/docs/llms.txt`), the live server and the Iris code, then invoke
   `superpowers:brainstorming`; write no product code. If it is a Plan stage, invoke `superpowers:writing-plans`; the
   plan's first task is a live probe. Otherwise carry on task by task, logging after each one, until the next segment
   boundary or a blocker.

$ARGUMENTS
