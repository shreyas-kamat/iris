# Phases 10 to 15 progress log

Run book: `2026-11-17-next-phases-run.md`. Update the table when a status changes; append journal entries at the
bottom, newest last. Models are the minimum (Opus, Sonnet or Haiku); a higher one is fine.

## Status

| ID | Subphase / segment | Model | Status | Last commit |
|---|---|---|---|---|
| **10** | **Fluid Iris** (`/phase10`) | | | |
| 10.1 | Thinking bubble (`feat/thinking-bubble`; plan `2026-11-17-thinking-bubble.md`) | | | |
| B-spec | Brainstorm and design | Opus | done | uncommitted, see journal |
| B-plan | Implementation plan | Opus | done | uncommitted, see journal |
| B1 | Tasks 1 to 4: component, pending rule, transcript, chat screen | Opus | done | f8a5eaf |
| B2 | Task 5: design note, goldens, whole suite | Haiku | todo | |
| B3 | Task 6: device pass | Sonnet | todo | |
| B4 | Task 7: final review, PR | Opus | todo | |
| 10.2 | Bubble depth: shadow around chat bubbles (`feat/bubble-depth`; scope in the run book) | | | |
| BD-spec | Brainstorm with browser mockups (dark and light, a thread of eight), design | Opus | todo | |
| BD-plan | Implementation plan with segment table | Opus | todo | |
| BD-build | Token, bubbles, tests | Sonnet | todo | |
| BD-mech | Docs and goldens | Haiku | todo | |
| BD-device | Device pass, including scrolling a long thread | Sonnet | todo | |
| BD-review | Final review, PR | Opus | todo | |
| 10.3 | Chat motion (`feat/motion-chat`) | | | |
| MC-spec | Brainstorm with browser mockups, design | Opus | todo | |
| MC-plan | Implementation plan with segment table | Opus | todo | |
| MC-build | Per the plan | per plan | todo | |
| 10.4 | Screen changes (`feat/motion-screens`) | | | |
| MS-spec | Brainstorm with browser mockups, design | Opus | todo | |
| MS-plan | Implementation plan with segment table | Opus | todo | |
| MS-build | Per the plan | per plan | todo | |
| 10.5 | Voice motion (`feat/motion-voice`) | | | |
| MV-spec | Brainstorm with browser mockups, design | Opus | todo | |
| MV-plan | Implementation plan with segment table | Opus | todo | |
| MV-build | Per the plan | per plan | todo | |
| **11** | **Server setup from Iris** (`/phase11`; after Phase 9.2 PS7 is merged) | | | |
| 11.1 | System facts (`feat/server-facts`) | | | |
| SF-spec | Brainstorm and design | Opus | todo | |
| SF-plan | Implementation plan, starting with a live probe | Opus | todo | |
| SF-build | Per the plan (Opus for plugin code that runs commands) | per plan | todo | |
| 11.2 | Voice advisor (`feat/voice-advisor`) | | | |
| VA-spec | Brainstorm and design | Opus | todo | |
| VA-plan | Implementation plan, starting with a live probe | Opus | todo | |
| VA-build | Per the plan (Opus for config writes and restart) | per plan | todo | |
| 11.3 | Optimisation proposals (`feat/server-advice`) | | | |
| SA-spec | Brainstorm and design | Opus | todo | |
| SA-plan | Implementation plan | Opus | todo | |
| SA-build | Per the plan | per plan | todo | |
| 11.4 | Server settings (`feat/server-settings`) | | | |
| SS-spec | Brainstorm and design | Opus | todo | |
| SS-plan | Implementation plan | Opus | todo | |
| SS-build | Per the plan (Opus for config and key writes) | per plan | todo | |
| **12** | **Agent control** (`/phase12`) | | | |
| 12.1 | Goals (`feat/goals`): spec, plan, build | Opus, Opus, per plan | todo | |
| 12.2 | Loops and heartbeats (`feat/loops`): spec, plan, build | Opus, Opus, per plan | todo | |
| 12.3 | Checkpoints and rollback (`feat/checkpoints`): spec, plan, build (Opus for rollback) | Opus, Opus, per plan | todo | |
| 12.4 | Delegated agents view (`feat/delegation-view`): spec, plan, build | Opus, Opus, per plan | todo | |
| **13** | **Server admin** (`/phase13`) | | | |
| 13.1 | Skills (`feat/skills`): spec, plan, build | Opus, Opus, per plan | todo | |
| 13.2 | MCP manager (`feat/mcp-manager`): spec, plan, build (Opus for server writes) | Opus, Opus, per plan | todo | |
| 13.3 | Memory and persona (`feat/memory-editor`): spec, plan, build | Opus, Opus, per plan | todo | |
| 13.4 | Logs, gateway, updates (`feat/server-ops`): spec, plan, build (Opus for gateway and update) | Opus, Opus, per plan | todo | |
| 13.5 | Channels (`feat/channels`): spec, plan, build | Opus, Opus, per plan | todo | |
| **14** | **Chat and voice extras** (`/phase14`) | | | |
| 14.1 | `@` references (`feat/at-references`): spec, plan, build | Opus, Opus, per plan | todo | |
| 14.2 | Deliverable files (`feat/deliverables`): spec, plan, build | Opus, Opus, per plan | todo | |
| 14.3 | Mixture-of-agents presets (`feat/moa-presets`): spec, plan, build | Opus, Opus, per plan | todo | |
| 14.4 | Wake word and live captions (`feat/voice-handsfree`): spec, plan, build | Opus, Opus, per plan | todo | |
| **15** | **Richer generated displays** (`/phase15`; 15.1 after Phase 9.2 PS7 is merged) | | | |
| 15.1 | GenUI fixes (`fix/genui-audit`; findings in the run book) | | | |
| GF-spec | Short design: confirm the nine findings, settle item 7 | Opus | todo | |
| GF-plan | Implementation plan with segment table | Opus | todo | |
| GF-build | Validators and hints, both sides (Opus); context and skill text (Sonnet) | per plan | todo | |
| GF-live | One live turn per finding against the server, with the user's yes | Sonnet | todo | |
| GF-review | Final review, plugin release, PR | Opus | todo | |
| 15.2 | Interactive data (`feat/genui-data`): spec, plan, build (Opus for the version handshake) | Opus, Opus, per plan | todo | |
| 15.3 | Charts v2 (`feat/genui-charts`): spec, plan, build | Opus, Opus, per plan | todo | |
| 15.4 | Layout and content (`feat/genui-layout`): spec, plan, build | Opus, Opus, per plan | todo | |
| 15.5 | Media and device actions (`feat/genui-media`): spec, plan, build | Opus, Opus, per plan | todo | |
| 15.6 | Live displays (`feat/genui-live`): spec, plan, build (Opus for Query and Mutation) | Opus, Opus, per plan | todo | |

For 12.x to 15.x, split a subphase's single row into spec, plan and segment rows when its Spec stage starts. Each
subphase ends with a final review and PR row (Opus); add it when the plan is written.

## Journal

### Setup - 2026-11-17

- Phases 10 to 14 were laid out in a brainstorming chat with the user on 2026-11-17, on branch `feat/push` with Phase
  9.2 still open (PS6 doing, PS7 and IN3 todo).
- 10.1's spec and plan were written in that chat, on a model above Opus, so B-spec and B-plan are `done`. The user
  approved the bubble's look (option B of four browser mockups) and "reasoning hidden behind a tap". They asked for
  the spec and plan to be written without building. They have not yet read the written spec or plan: the first
  `/phase10` chat asks them to confirm both before B1 starts.
- Nothing here is committed. Files written: this log, the run book, `specs/2026-11-17-thinking-bubble-design.md`,
  `plans/2026-11-17-thinking-bubble.md`, `.claude/commands/phase10.md` to `phase14.md`.
- Phases 11 to 14 have scope notes only (in the run book). Their designs are not settled; each starts at its Spec stage.
- Later the same chat, the user asked for "a little shadow around the chat bubbles". Added as subphase 10.2 (Bubble
  depth), ahead of the motion subphases, which moved to 10.3 to 10.5. Its look is not chosen; it starts at BD-spec.
- Later again, the user asked for a check of GenUI and a Phase 15 with more components. The audit ran in that chat
  (suites green; nine findings from edge-case programs, listed in the run book under Phase 15; no live turn was run).
  Phase 15 was added with `/phase15`. Its component lists are brainstorm candidates, not decisions.
- Next: B1 (Sonnet), Task 1 of `2026-11-17-thinking-bubble.md`, after the user confirms the spec and plan.

### 10.1 start - 2026-12-11 01:10 - Opus

- The user confirmed in chat that they have read and accept the 10.1 spec and plan.
- Base branch: `main` is at PR #35 and lacks GenUI, push and the rest of Phase 9 (stacked on open PRs #42, #43). The
  user chose to branch `feat/thinking-bubble` from `feat/voice-extras` (773230d). Run book step 3 amended to match.
- `windows/flutter/generated_plugin_registrant.cc` and `generated_plugins.cmake` were already modified; the user said to
  leave them uncommitted and untouched.
- B1 set to `doing` on Opus (above the Sonnet it needs).
- Next: B1 Task 1.

### B1 - Thinking bubble tasks 1 to 4 - done - 2026-12-11 01:45 - Opus

- Commits: eaecbed feat(design): thinking bubble component; 8e6f166 feat(chat): say when the transcript needs a trailing
  bubble; 5e92900 feat(chat): grey thinking bubble in the transcript, reasoning behind a tap; f8a5eaf feat(chat):
  trailing bubble while the agent works and no reply exists
- Verified: `flutter test test/design/iris_thinking_bubble_test.dart` 8 passed (seen failing first: class missing)
- Verified: `flutter test test/features/chat_state_test.dart` 42 passed (seen failing first: `PendingMark` undefined)
- Verified: `flutter test test/features/chat_widgets_test.dart failed_card_test.dart genui_transcript_test.dart` 76
  passed (seen failing first: `PendingTurn` missing)
- Verified: `flutter test test/features/chat_screen_test.dart` 38 passed (new tests 1 and 3 seen failing first)
- Verified: `flutter test test/features --exclude-tags live` 1127 passed; `flutter analyze` No issues found
- Packages: none
- Deviations: the caret shows only while `live` is streaming and there is text (was: whenever the turn streamed), per
  the spec's table. With the bubble showing, opened reasoning sits under the bubble; otherwise the "Thought process"
  link and text sit above the reply where the old card was. One extra assertion (caret present while writing).
- Decisions for later tasks: `test/design/gallery_golden_test.dart` and transcript goldens are expected to fail until
  B2 regenerates them. The whole suite (with goldens) was not run in B1.
- Next: B2 (Haiku), Task 5: design note, goldens, whole suite.

### segment B1 complete

- Next segment: B2 on **Haiku**, Task 5 of `2026-11-17-thinking-bubble.md`.
