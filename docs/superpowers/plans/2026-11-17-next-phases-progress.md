# Phases 10 to 15 progress log

Run book: `2026-11-17-next-phases-run.md`. Update the table when a status changes; append journal entries at the
bottom, newest last. Models are the minimum (Opus, Sonnet or Haiku); a higher one is fine.

## Status

| ID | Subphase / segment | Model | Status | Last commit |
|---|---|---|---|---|
| **10** | **Iris redesign** (`/phase10`; spec `2026-12-11-iris-redesign-design.md`) | | | |
| 10.1 | Thinking bubble (`feat/thinking-bubble`; plan `2026-11-17-thinking-bubble.md`) | | | |
| B-spec | Brainstorm and design | Opus | done | 33c00c2 |
| B-plan | Implementation plan | Opus | done | 33c00c2 |
| B1 | Tasks 1 to 4: component, pending rule, transcript, chat screen | Opus | done | f8a5eaf |
| B2-B4 | Goldens, device pass, review: folded into 10.4 by the redesign spec | | done | n/a |
| R-spec | Redesign brainstorm with browser mockups, written design | Opus | done | d58e9b5 |
| 10.2 | Foundation (`feat/redesign-foundation`) | | | |
| FD-plan | Light-mode and component-sheet mockups for approval, then the implementation plan with segment table | Opus | done | see journal |
| FD1 | Tasks 1 to 4: calm springs, Graphite, glass tokens and type, glass box | Sonnet | done | 77394c5 |
| FD2 | Tasks 5 to 10: cards and lit edge, settings rows, segmented, switch and buttons, sheets, page ground | Sonnet | done | 0b29f9f |
| FD3 | Tasks 11 and 12: slide-in route with edge swipe, page scaffold | Opus | done | dbcff62 |
| FD4 | Task 13: gallery, design language, goldens | Haiku | done | ed07941 |
| FD5 | Task 14: device pass | Sonnet | done | see journal |
| FD6 | Task 15: final review, PR | Opus | done | 9c3df3f |
| 10.3 | Home and the chat list (`feat/redesign-home`) | | | |
| HM-mock | Browser mockups of home in the new look, approved by the user | Opus | done | see journal |
| HM-plan | Implementation plan with segment table (`2026-12-12-redesign-home.md`) | Opus | done | see journal |
| HM1 | Tasks 1 to 4: system bars, chat card, list sections, hero and top bar | Sonnet | done | df8d21b |
| HM2 | Tasks 5 to 7: list under a frosted bar, search in the bar, composer | Sonnet | done | a11f249 |
| HM3 | Tasks 8 and 9: launch sequence, card-to-chat open and Step back | Opus | done | eb04954 |
| HM4 | Task 10: goldens, gallery, design language | Haiku | done | c5d57f7 |
| HM5 | Task 11: device pass | Sonnet | done | f62f578 |
| HM6 | Task 12: final review, PR | Opus | done | fe9e057 |
| 10.4 | Chat (`feat/redesign-chat`; includes 10.1's goldens and device checks) | | | |
| CH-mock | Browser mockups, approved | Opus | done | see journal |
| CH-plan | Implementation plan with segment table (`2026-12-12-redesign-chat.md`) | Opus | done | see journal |
| CH1 | Tasks 1 to 4: floating ends and header pill, bubbles and reply, tool cards and thinking pill, decision and failed cards | Sonnet | done | 17d9803 |
| CH2 | Tasks 5 to 8: composer pill and one action, under-row and states, recording bar, new chat | Sonnet | done | 557e91f |
| CH3 | Task 9: send, think, arrive | Opus | done | dfa2f2a |
| CH4 | Task 10: goldens, gallery, design language (10.1's B2) | Haiku | done | ab6cbb1 |
| CH5 | Task 11: device pass (10.1's B3; 10.3's card open, Step back and lit edge) | Sonnet | done | 8a51066 |
| CH6 | Task 12: final review, PR | Opus | done | 8557510 |
| 10.5 | Settings as pages (`feat/redesign-settings`) | | | |
| ST-mock | Browser mockups of every section page, approved | Opus | todo | |
| ST-plan | Implementation plan with segment table | Opus | todo | |
| ST-build | Per the plan (Opus for the slide-in route) | per plan | todo | |
| 10.6 | Other screens (`feat/redesign-screens`) | | | |
| OS-mock | Browser mockups, approved | Opus | todo | |
| OS-plan | Implementation plan with segment table | Opus | todo | |
| OS-build | Per the plan | per plan | todo | |
| 10.7 | Voice (`feat/redesign-voice`) | | | |
| VO-mock | Browser mockups and motion, approved | Opus | todo | |
| VO-plan | Implementation plan with segment table | Opus | todo | |
| VO-build | Per the plan | per plan | todo | |
| 10.8 | Onboarding (`feat/redesign-onboarding`) | | | |
| OB-mock | Browser mockups, approved | Opus | todo | |
| OB-plan | Implementation plan with segment table | Opus | todo | |
| OB-build | Per the plan | per plan | todo | |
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

### R-spec - Phase 10 widened to a full redesign - doing - 2026-12-11 - Opus

- The user asked to change Phase 10 from chat motion to a revamp of the whole app's UI, using the
  `mobile-app-ui-design` skill (github.com/ceorkm/mobile-app-ui-design, commit 0ad61f0; three markdown files, read in
  full, no scripts) installed to `~/.claude/skills/mobile-app-ui-design`.
- Brainstorm with browser mockups. The user chose: Glass; Graphite in the dark (themes later); Calm motion; Step back
  from a chat; Lit edge for running chats ("Working is enough", no server work); serif for one title line and Geist for
  the rest; settings as pages that slide in; foundation first, then area by area. The orb and its connecting loader stay
  exactly as today.
- Design written: `specs/2026-12-11-iris-redesign-design.md`. Awaiting the user's approval.
- Run book Phase 10 rewritten (subphases 10.2 to 10.8, Mock/Plan/Build/Mechanical/Device/Review stages with models);
  this table rewritten to match. 10.1's B2 to B4 fold into 10.4. Old 10.2 Bubble depth dropped.
- `.impeccable/config.json` was created by the design-check hook (font and orb-glow exceptions); untracked.
- Next: the user approves the spec, then FD-plan (Opus) on `feat/redesign-foundation` from `feat/thinking-bubble`.

### R-spec - done - 2026-12-11 - Opus

- The user approved the redesign spec as written ("approved"), including the calls listed in it.
- FD-plan started on Opus on `feat/redesign-foundation`, branched from `feat/thinking-bubble` (d58e9b5).
- Next: FD-plan, light-mode and component-sheet mockups.

### FD-plan - Foundation plan - done - 2026-12-11 - Opus

- The user approved the light mode and component sheet mockup (`foundation-sheet.html`): light is a pale page with a
  faint grey-blue wash, white glass, tinted shadows; primary controls are ink, not violet.
- Plan written: `plans/2026-12-11-redesign-foundation.md`, 15 tasks in six segments (FD1 to FD6).
- Decisions for later tasks: the theme resolves to the new `IrisSkin.graphite` whatever skin is saved; existing
  components keep their APIs and turn glass, so every screen changes look in this subphase; screen-specific font sizes
  are trimmed per area later.
- Next: FD1 (Sonnet), Task 1 of `2026-12-11-redesign-foundation.md`.

### segment FD-plan complete

- Next segment: FD1 on **Sonnet**, Task 1 (Calm springs).

### FD1 - Foundation tasks 1 to 4 - done - 2026-12-11 - Sonnet

- Commits: 6d1e01a feat(design): calm springs; e5773d8 feat(design): Graphite skin, used whatever skin is saved;
  00ca77b feat(design): glass tokens, radii and the two-face type rule; 77394c5 feat(design): glass box
- Verified: `flutter test test/design/motion_tokens_test.dart` 3 passed; `graphite_test.dart` and
  `contrast_test.dart` 19 passed; `glass_tokens_test.dart` 7 passed; `glass_box_test.dart` 5 passed (each seen failing
  first)
- Verified: `flutter test --exclude-tags live` 2217 passed, 4 skipped, 88 failed, all 88 golden tests (expected until
  Task 13); `flutter analyze` No issues found
- Packages: none
- Deviations: the spring settle test uses a 1.5% threshold (the plan's 0.001 measures 0.81 s for the spec's move
  spring, not 0.55). The glass shadow is painted by a `CustomPainter` outside the box only, as the CSS mockups do;
  Flutter's `BoxShadow` shows through a translucent fill. Chips take `palette.chipInk(state)` instead of
  `colorFor(state)`: once labels stopped being upper-cased the contrast guideline could find them and light "done"
  measured 3.88 at 12 px. `colorFor` is unchanged. The gallery's skin row grows with text size. Tests that expected
  upper-cased labels now expect them as written; the label scale-cap test became "a label follows the text size".
- Decisions for later tasks: `dart format` only the files you touch (formatting all of `test/` rewrote 55 unrelated
  files and the orb; reverted). Labels written in capitals in source stay for their subphases: `transcript_view.dart`
  (steer and queue tags, 10.4), `composer.dart` busy word (10.4), `captions_layer.dart` and `voice_controls.dart`
  (10.7). The lit edge (Task 5) can pass its colour to `IrisGlassBox(border:)`.
- Next: FD2 (Sonnet), Task 5: cards become glass, with a lit edge.

### segment FD1 complete

- Next segment: FD2 on **Sonnet**, Tasks 5 to 10 of `2026-12-11-redesign-foundation.md`, starting at Task 5.

### FD2 - Foundation tasks 5 to 10 - done - 2026-12-11 - Sonnet

- Commits: 2314d72 feat(design): glass cards with a lit edge for running state; aaa93b3 feat(design): glass settings
  groups and section rows; 4cbf980 feat(design): glass segmented control with a springing thumb; fd6867c feat(design):
  ink switches and buttons, glass secondary; 4130af2 feat(design): frosted sheets; 0b29f9f feat(design): glass page ground
- Verified: new tests seen failing first, then passing: `glass_card_test.dart` 5, `settings_list_test.dart` 5,
  `segmented_test.dart` (with `glass_box_test.dart`) 14, `controls_glass_test.dart` 6, `sheet_glass_test.dart` 3,
  `scaffold_ground_test.dart` 1
- Verified: `flutter test --exclude-tags live` 2236 passed, 4 skipped, 91 failed, all 91 in golden test files
  (expected until Task 13); `flutter analyze` No issues found
- Packages: none
- Deviations: Task 7's planned thumb test already passed (key and sliding thumb existed), so the glass track and spring
  travel are tested instead. `IrisTopLight` is public so the dark thumb can carry the highlight; at large text the
  segmented track uses radius 26, not full. Danger and ghost buttons took the full radius too (the plan said
  unchanged; a square danger beside a pill Cancel looked wrong). `IrisCircleButton` gained `frosted` (default true),
  off for the two generated-display stepper buttons inside a scrolling card. `iris_app.dart` needed no change.
- Decisions for later tasks: `themed()` now uses Graphite and takes `motion: true` to switch reduced motion off for the
  whole app, routes included (a `MediaQuery` round the home widget does not reach a pushed route; Task 11 needs this).
  `showIrisSheet` enters on `IrisSprings.move` through `createSimulation`, the same hook the Task 11 route can use. An
  `IrisCard` with `live` set changes widget type, so toggling it rebuilds the card's child state. `flutter analyze`
  takes 1 to 3 minutes here.
- Next: FD3 (Opus), Task 11: the slide-in page route.

### segment FD2 complete

- Next segment: FD3 on **Opus**, Tasks 11 and 12 of `2026-12-11-redesign-foundation.md`, starting at Task 11.

### FD3 - Foundation tasks 11 and 12 - done - 2026-12-11 - Opus

- Commits: b3b14db feat(design): slide-in route with a dimmed page beneath and edge swipe back; dbcff62 feat(design):
  page scaffold with a serif title and rising sections
- Verified: `page_route_test.dart` 9 passed (dim, short drag springs back while following the finger, long drag and
  fling go back, a drag off the edge does nothing, reduced-motion swipe, spring curve), new ones seen failing first
- Verified: `iris_page_test.dart` 5 passed (serif 40 title and grey lede, spacing 18/6/24, back pops or calls
  onBack, edge swipe on a page, no ticker under reduced motion, sections rise in turn), seen failing first (file missing)
- Verified: `flutter test test/design test/features --exclude-tags live` 1303 passed, 92 failed: 91 in golden files
  (expected until Task 13) and `connect_screen_test` "a rejected token says so", which waits 100 ms of real time and
  fails only under load (passed alone and in a features-only run); `flutter analyze` No issues found
- Packages: none
- Deviations: the route's reverse is 550 ms on the flipped curve (both directions decelerate). The dim is drawn by the
  incoming route, so a page pushed over any route dims it. On release the page settles on a real spring
  (`IrisSprings.move`) from the finger's position and speed, staying linear until it settles, as Cupertino does. A
  fling left keeps the page. `IrisPage`'s back button is the existing 40 pt `IrisCircleButton` pinned in the
  scaffold header (the plan said 44). `IrisPage` passes `onBack` to the scaffold only when given, so a plain page
  keeps the edge swipe and system back.
- Decisions for later tasks: `IrisPageRoute.calmCurve` is the move spring as a curve; reuse it for staged entries.
  `IrisPageRoute.dimKey` is `@visibleForTesting`. Tests that drag must use the real test surface width (800), not
  the harness's 390 `MediaQuery` size. The connect-screen timing flake may show in Task 13's full run; it is not a
  golden.
- Next: FD4 (Haiku), Task 13: gallery, design language, goldens.

### segment FD3 complete

- Next segment: FD4 on **Haiku**, Task 13 of `2026-12-11-redesign-foundation.md` (gallery, design language,
  goldens).

### FD4 - Foundation task 13 - done - 2026-12-11 - Haiku

- Commits: ed07941 docs(design): glass design language; gallery and goldens
- Verified: `flutter test --exclude-tags live` (first run) 2248 passed, 91 failed, all 91 in the seven golden files
  (`gallery_golden_test`, `screens_golden_test`, `voice_golden_test`, `welcome_demo_golden_test`,
  `open_ui_view_golden_test`, `reply_kit_golden_test`, `study_review_golden_test`); the gallery's new Glass section
  checked in the captured image before regenerating
- Verified: `flutter test --update-goldens` on those seven files exited 0; `flutter test --exclude-tags live` after
  regenerating: All tests passed (2339, 4 skipped); `flutter analyze`: No issues found (after fixing one import order
  and one redundant argument)
- Packages: none
- Deviations: the design-language doc's reduced-motion line names the thinking bubble and the lit edge, as the task
  asks. The doc's text-scaling guarantee said tracked mono labels stop scaling at 1.6x; FD1 had already removed that
  cap (its test now reads "a label follows the text size"), so I corrected the line to match. Not in the plan. The
  Glass section's sample page is pushed with `IrisPageRoute`, reached from a settings row.
- Decisions for later tasks: 95 golden files were committed, all regenerated and visually inspected in the gallery
  (the Glass section is in the gallery, which pushed later sections down in the 430x3400 capture). The connect-screen
  timing flake did not appear in either full run.
- Next: FD5 (Sonnet), Task 14: device pass with the user on the Moto G45 (or the Pixel 9 emulator).

### segment FD4 complete

- Next segment: FD5 on **Sonnet**, Task 14 of `2026-12-11-redesign-foundation.md` (device pass, needs the user).

### FD5 - doing - 2026-12-11 19:10 - Sonnet

- Release APK built (125.2 MB) and installed on the Moto G45 (ZN4226ZPW5). The phone had a debug-signed build from
  2026-12-08, so a copy of the APK was re-signed with the debug key (in the scratchpad) and installed with `-r`; app
  data was kept. No uninstall.
- Not checked yet: every item of Task 14 (the phone was locked). The release build has no Flutter performance overlay,
  so frame times are to be read from `adb shell dumpsys SurfaceFlinger --latency` while the user scrolls.
- Next: walk the Task 14 checklist with the user, record pass or fail here.

### FD5 - doing - 2026-12-11 19:22 - Sonnet

Checked on the Moto G45 over adb (screenshots, screen recordings, SurfaceFlinger frame times; 120 Hz panel):

- Pass: opens in Graphite; light mode shows light glass (home, settings, sheet); glass groups and ink switches in
  settings; Profiles slides in over a dimmed Settings; the sheet is frosted; orb and connecting loader intact (orb files
  unchanged against `feat/thinking-bubble`); home and settings scroll with no frame over 17.5 ms (125 frames each);
  with all animation scales at 0 the route cuts instead of sliding and two orb frames 1.3 s apart are identical.
- Not checked: the edge swipe (the phone uses gesture navigation, which owns the edge); an ink primary button (none on
  the screens visited); a skin saved before the change (covered by Task 2's test only); the lit edge (no running card).
- Seen, not fixed: on Android 14 the status bar has a grey scrim and the navigation bar stays black, in light mode most
  visibly. `lib/app/iris_app.dart` is unchanged by this phase. Radio selection and the usage bar still use the violet
  accent (their screens belong to later subphases, or to FD6 to rule on).
- Phone settings restored: night mode on, animation scales 1.0, stay-awake off.
- Next: the user checks the edge swipe and the feel by hand, then FD5 is marked done.

### FD5 - Foundation task 14 - done - 2026-12-11 - Opus

- Commits: a59fe54 docs(phase10): log FD5 device checks (no code changed in this segment)
- Verified: the adb checks in the 19:22 entry above (Graphite, light glass, scrolling with no frame over 17.5 ms,
  slide-in over a dimmed page, frosted sheet, orb and loader unchanged, reduced motion cuts the route)
- Verified by the user by hand: the feel of pages and sheets is fine.
- Skipped at the user's word: the edge swipe on the phone (gesture navigation owns the edge; `page_route_test.dart`
  covers it). No ink primary button was seen. The lit edge was not seen (no running card).
- Deviations: the system bars (grey status-bar scrim, black navigation bar on Android 14) are not fixed here; the user
  left them for a later subphase.
- Decisions for later tasks: a later 10.x plan (10.3 Home is the first) takes the system bars: transparent status and
  navigation bars, icons following light and dark, with a test.
- Next: FD6 (Opus), Task 15: whole-branch review, then ask about the PR.

### segment FD5 complete

- Next segment: FD6 on **Opus**, Task 15 of `2026-12-11-redesign-foundation.md` (whole-branch review, then the PR
  only when the user says so).

### FD6 - Foundation task 15 - done - 2026-12-11 - Opus

- Commits: 9c3df3f fix(design): shared controls use ink, not the accent
- Verified: read the whole branch diff against `feat/thinking-bubble` (d58e9b5) against the spec's Surfaces, Shape
  and space, Lettering, Colour and Motion sections. Tokens, glass box, card and lit edge, settings group and row,
  segmented, switch, buttons, sheet, page route and page match the plan's pinned values.
- Verified: `accent_free_controls_test.dart` failed 3 of 3 before the fix and passed after; `flutter test
  --exclude-tags live`: All tests passed (2342, 4 skipped), no golden changed; `flutter analyze`: No issues found
- Packages: none
- Deviations: the review was done by me, not by a separate reviewer (no subagents, by the user's rule). The one gap
  fixed: the text field's focus edge, cursor and selection, a selected list row and the toast's action were still
  violet; they are ink now (Colour: the accent is the orb's).
- Decisions for later tasks: left as they are, for their areas: markdown links and code in the accent (10.4); the
  toast and `IrisField` still have the old surface (toast should be frosted glass; the field is redesigned with the
  composer in 10.4); the lit edge repaints its card's contents each breath, to be measured on the G45 in 10.3;
  the system bars (from FD5) go to 10.3.
- Next: the user decides whether to push `feat/redesign-foundation` and open its PR; then HM-mock (Opus).

### segment FD6 complete

- Subphase 10.2 is built and reviewed. Next: the PR when the user says so, then HM-mock on **Opus** (10.3, Home),
  on a new branch `feat/redesign-home` from `feat/redesign-foundation`.

### 10.2 PR - merged - 2026-12-11 - Opus

- PR #50 `feat/redesign-foundation` -> `feat/push` (the stack's open base; `feat/thinking-bubble` was never pushed, so
  10.1's B1 commits ride in it). CI: Analyze, Test, Build Android, Gitleaks all pass. Merged by the user's word:
  MERGED 2026-12-11T14:31:56Z 6abd2dd.
- Next: HM-mock (Opus), 10.3 Home, on `feat/redesign-home` from `feat/redesign-foundation`.

### HM-mock - doing - 2026-12-12 00:50 - Opus

- Branch `feat/redesign-home` created from `feat/redesign-foundation` (4593b02).
- Mockup shown: `.superpowers/brainstorm/60217-1797016473/content/home-v3.html` (local): home at rest in Graphite
  and light, scrolled (frosted bar, compact link), search open, loading, held card, empty, and a motion player for the
  launch, card-to-chat open and Step back, with reduced motion.
- Open calls put to the user: keep the Live section or leave running chats in place; greeting line with the
  conversation count or the server name.
- Next: the user's verdict on the mockup, then write the approved values into the spec's Home section.

### HM-mock - Home mockups - done - 2026-12-12 - Opus

- The user answered the mockup's two calls: running chats stay in place (no Live section; the lit edge marks them),
  and the greeting line shows the server name, as the spec said. No other change asked for; the rest of
  `home-v3.html` stands as shown.
- Approved values written into the spec's Home section ("Approved in mockups").
- Deviations: none.
- Decisions for later tasks: the Live section and the conversation count leave home; the system bars from 10.2 are in
  the Home section; the lit edge's repaint cost is to be measured on the G45 (from FD6).
- Next: HM-plan (Opus).

### segment HM-mock complete

- Next segment: HM-plan on **Opus**: `superpowers:writing-plans` for 10.3 from the spec's Home section, ending in a
  segment table that replaces the HM-build row.

### HM-plan - Home implementation plan - done - 2026-12-12 - Opus

- Plan: `docs/superpowers/plans/2026-12-12-redesign-home.md`, 12 tasks in six segments (HM1 to HM6), from the spec's
  Home section ("Approved in mockups") and the motion values in `home-v3.html`.
- Verified: read the current home (`conversation_list_screen.dart`, `conversation_row.dart`, `conversation_search.dart`),
  the 10.2 pieces (`IrisCard` lit edge, `IrisGlassBox`, `IrisPageRoute`, `IrisPage`, `IrisScaffold`) and the home
  tests; every file and name the plan cites exists. No product code changed.
- Deviations: none from the spec. Calls made in the plan (the user can overrule): the usage rows leave home and sit
  at the top of today's usage settings screen until 10.5 (its row renamed "Usage"); "Starting" is drawn only if
  `liveChatsProvider` passes it (it keeps only replying chats, and also guards delete), so in practice cards say
  Working or Needs you; the card-to-chat open is an `origin` on `IrisPageRoute` so the edge swipe and reduced motion
  carry over; home's blur behind an opening chat is to be dropped if the G45 drops frames (Task 11).
- Decisions for later tasks: `windows/flutter/` generated files are modified in the tree from a Windows build and are
  never committed. Archived rows become cards here because they share `ConversationRow`.
- Next: HM1 (Sonnet), Task 1 of `2026-12-12-redesign-home.md`.

### segment HM-plan complete

- Next segment: HM1 on **Sonnet**, Task 1 of `2026-12-12-redesign-home.md` (system bars edge to edge).

### HM1 - Home tasks 1 to 4 - done - 2026-12-12 - Sonnet

- Commits:
  - df8d21b feat(home): glass top bar and a quiet hero
  - f5f31c3 feat(home): Pinned and Recent cards; usage leaves home
  - ce54fbd feat(home): chat cards in glass with the lit edge
  - 763bfca fix(app): transparent system bars, edge to edge
- Verified: `flutter test test/features test/design test/app --exclude-tags live` - only the 23 golden tests fail (screens, voice settings, welcome and demo goldens; HM4 regenerates them); `flutter analyze` - No issues found (after the last tearoff fix, `flutter analyze lib/features/chat` - No issues found).
- Packages: none
- Deviations: none from the plan. Test harness changes: `home(...)` in `conversation_list_screen_test.dart` gained `loading` and `phase`, because a provider cannot be overridden twice in one scope. `dart format` on a whole directory touched unrelated files; those were reverted, only files this segment changed are committed. Removed the now-unused `sheet.dart` import from the list screen (`IrisListRow` left with the old Archived row).
- Decisions for later tasks: the bar's search button is wired to `_searchFocus.requestFocus` as a stand-in; Task 6 moves search into the bar. The old `SearchField` is still in the list until then. `_HomeBar` takes `onSearch` (null off the Sessions tab). `homeLinkLine` and `liveWordOf` are top-level for tests. The hero no longer shows the replying count; `headlineText` was removed.
- Next: HM2 (Sonnet), Task 5: the list under a frosted bar (`IrisScaffold.overlayHeader`).

### segment HM1 complete

- Next segment: HM2 on **Sonnet**, Tasks 5 to 7 of `2026-12-12-redesign-home.md`, starting at Task 5.

### HM2 - Home tasks 5 to 7 - done - 2026-12-12 - Sonnet

- Commits:
  - 083b00c feat(home): the list passes under a frosted top bar
  - a4878d3 feat(home): search opens in the top bar
  - a11f249 feat(home): frosted composer
- Verified: new tests failed first (Task 5: two home tests and the bar-frost test; Task 7: all three composer tests), then passed. `flutter analyze` - No issues found. `flutter test --exclude-tags live` - only the 23 golden tests fail (screens, voice settings, welcome and demo; HM4 regenerates them); in that full run two `connect_screen_test` cases also failed (the known timing flake: they pass alone, and the file passed 15 of 15 on this branch and on 65e472f when the machine was quiet).
- Packages: none
- Deviations: `IrisScaffold` gained a second option, `headerExtent` (a `ValueNotifier<double>` the scaffold fills with the floating header's height, re-measured on size change), because the scaffold owns the offline line and the status inset and home must pad its list for both. In overlay mode the header takes the status-bar inset itself, so the frosted bar reaches under the clock. The frosted fill is `palette.canvas` at 55% x collapse (the page ground is a gradient with no single top colour). `SearchField` also carries the Cancel button (its `onCancel` is required) rather than `_HomeBar`. `SearchHitRow` lost its `best` flag and orb tile; its match is underlined (title and snippet), meta line in caption grey. The search field, progress line and cursor use ink, not the accent. Existing tests: the search tests now open search first (`openSearch` in `test/support/harness.dart`); "clearing the field" became "Cancel clears the query and brings the list back"; the focus-loss scope-reset test now closes with Cancel.
- Decisions for later tasks: `_searchOpen` hides the hero, the tab control and the Pinned/Recent/Archived sections; opening search resets the scroll to 0. `_barClearance` is 102 plus the bottom safe area. The bar's blur is built only while the hero is under it (key `home-bar-frost`).
- Next: HM3 (Opus), Tasks 8 and 9: launch sequence, card-to-chat open and Step back.

### segment HM2 complete

- Next segment: HM3 on **Opus**, Tasks 8 and 9 of `2026-12-12-redesign-home.md` (launch sequence, then the card-to-chat open and Step back).

### HM3 - Home tasks 8 and 9 - done - 2026-12-12 - Opus

- Commits:
  - d7d02b9 feat(home): launch sequence
  - eb04954 feat(home): a card grows into its chat; Step back
- Verified: `home_entrance_test.dart` failed 4 of 4 before home was wired, then passed 4 of 4; `page_route_test.dart`
  failed to compile before `IrisRouteOrigin`, then 14 of 14; the shrink-and-blur home test failed, then passed.
  `flutter test test/features --exclude-tags live` after Task 8: All tests passed (1158). `flutter test --exclude-tags
  live` after Task 9: 2361 passed, 4 skipped, 23 failed, all 23 the known goldens (screens, voice settings, welcome and
  demo; HM4 regenerates them). `flutter analyze`: No issues found.
- Packages: none
- Deviations: the "45 ms apart" test checks at 275 ms (slot 3 moving, slot 5 not), because slot 5 starts at 345 ms and
  the plan's 355 ms check could not hold. The whole-layer fade runs over 0 to 300 ms, not over slot 0 (120 to 420),
  so the orb (from 40 ms) is not hidden under it; the mockup fades the layer first too. The pop spring as a curve is
  the Calm curve over 350 ms (it settles in 350 ms with the same critically damped shape). The replay test covers a
  chat pop and a refresh; a tab change cannot reach `HomeEntrance`, which sits above the tab switch. Home's blur and
  shade stay in the tree at rest (`ImageFiltered.enabled` false, scale 1, a clear shade) rather than being added
  while the chat opens, because swapping the tree would rebuild home and lose its scroll; the tests check `enabled`.
  `chatRoute` now returns `IrisPageRoute<void>` so home can read the route's animation. The archived-from-the-menu
  test passed before the change and stays as a guard.
- Decisions for later tasks: `IrisRouteOrigin` and `IrisPageRoute.stepKey` are in `platform_feel.dart`; the grow
  clip is a `ClipRRect` with a custom clipper, the Step back is a `Transform` keyed `stepKey` under an `Opacity`.
  A route's first frame is laid out offstage (for heroes), so route tests pump twice before reading it. Home's layer
  is keyed `home-behind`. Launch slots: 0 greeting, 1 bar, 2 tabs or the first section label, 3 to 6 the first four
  cards, 7 the composer. Under motion the orb never settles, so home tests with `motion: true` use timed pumps, not
  `pumpAndSettle`. On the G45 (HM5): check the blur behind an opening chat holds 60 fps; drop it if not (plan Task 11).
- Next: HM4 (Haiku), Task 10: goldens, gallery, design language.

### segment HM3 complete

- Next segment: HM4 on **Haiku**, Task 10 of `2026-12-12-redesign-home.md` (goldens, gallery, design language).

### HM4 - doing - 2026-12-12 11:40 - Haiku

- Next: Task 10 of `2026-12-12-redesign-home.md` (goldens, gallery, design language). Starting from clean tree on `feat/redesign-home` at 82b6966.

### HM4 - Home task 10 - done - 2026-12-12 11:55 - Haiku

- Commits: c5d57f7 test(home): goldens, gallery and design language for the new home
- Verified: `flutter test --exclude-tags live -r json` before the update: 23 failed, all in the known home, settings, archived, usage, voice E1a, demo and welcome goldens (the list HM3 recorded)
- Verified: `flutter test --update-goldens` on `screens_golden_test.dart`, `welcome_demo_golden_test.dart`, `voice_golden_test.dart` and `gallery_golden_test.dart`: exit 0
- Verified: the regenerated home goldens, viewed against `home-v3.html`: `screen_home_dark.png` (glass cards, no Live section, grey hero line, frosted top bar with search, frosted composer), `screen_home_pinned_running_dark.png` (Pinned and Recent, running card with lit edge and "Working"), `screen_home_search_dark.png` (search in the bar, matches underlined, Cancel)
- Verified: `flutter test --exclude-tags live` after the update: exit 0, 2599 passed, 4 skipped, 0 failed
- Verified: `flutter analyze`: first run 2 directive-ordering infos (my new imports), fixed; second run No issues found
- Packages: none
- Deviations: (1) `voice_golden_test.dart` was regenerated too, though Task 10 names only the screens and welcome/demo files: its voice E1a goldens failed in the baseline, and FD4 regenerated the same seven golden files; they are now `voice_e1a_*.png`. (2) `welcome, light` failed in the baseline run but its PNG did not change on regeneration, and the final full run passed; not investigated further. (3) The plan's "Live section gone" in `docs/design-language.md`: the doc had no Live section; the change is one added sentence in the motion bullet for home's launch, open and Step back. (4) The gallery "Home" entry is three `ConversationRow`s (resting, running with `LiveStatus` working, held with `lifted`); the gallery golden was regenerated for it.
- Decisions for later tasks: the home search golden now opens search through `openSearch` before typing (the bar's Search button). Usage overrides are still set on that case; the usage rows no longer appear on home.
- Next: HM5 (Sonnet), Task 11: device pass on the Moto G45 with the user (60 fps, launch, open and back, reduced motion, light and dark). The blur behind an opening chat is to be dropped if it does not hold 60 fps.

### segment HM4 complete

- Next segment: HM5 on **Sonnet**, Task 11 of `2026-12-12-redesign-home.md` (device pass on the Moto G45, with the user).

### HM5 - doing - 2026-12-12 13:55 - Sonnet

- Commits: 9af9c7a fix(app): system bar style reaches Android; bottom inset kept without a footer; f62f578 perf(home): no
  blur behind an opening chat (Task 11)
- Found and fixed: (1) the HM1 system-bar fix never worked on a device: `MaterialApp` calls
  `SystemChrome.setSystemUIOverlayStyle` on every build and won over ours. The style is now an `AnnotatedRegion` in
  `MaterialApp.builder`. (2) `IrisScaffold` removed the body's bottom inset even with no footer, so home's composer got
  none. Both have tests that failed first.
- Verified: `flutter analyze` No issues found; `flutter test --exclude-tags live` 2386 passed, 4 skipped (before the
  blur commit; after it, `conversation_list_screen_test.dart` 70 passed and analyze clean).
- G45, pass: bars transparent with the right icons, dark and light; composer above the navigation bar; launch plays
  once (screen recording); scroll with no frame over 17.5 ms (6 runs); search opens in the bar; compact link in the
  top bar as the hero folds; back by button, back key and edge swipe; reduced motion cuts open and back, two screenshots 1.3 s apart are identical below the status bar.
- G45, **fail**: card open and Step back drop frames (25 to 50 ms), with and without the blur, so the blur was not the
  main cost. Profile timeline: UI thread fine; raster thread late (`GPURasterizer::Draw` up to 34 ms; encode and glyph
  atlas rebuilds up to 23 ms) on Impeller OpenGLES. Blur removed anyway, as Task 11 says; reverting f62f578 restores it.
  Candidate fix, not tried: a `SnapshotWidget` over home (and perhaps the chat) while the route moves (motion code,
  Opus per the run book).
- Not checked: the lit edge (no chat was running); the feel by hand; returning from a chat not replaying the launch
  was not seen on the phone separately (covered by the Task 8 test; the after-back frames show no replay).
- Phone restored: night mode on, animation scales 1.0. It now has the release build of f62f578, debug re-signed.
- Next: the user decides on the dropped frames (accept, or an Opus fix) and on the blur, and starts a running chat for
  the lit edge; then mark HM5 done and HM6 (Opus).

### HM5 - Home task 11 - done - 2026-12-12 - Sonnet

- Closed at the user's word, with the 13:55 entry above as the record.
- Carried open into HM6, neither accepted nor fixed: card open and Step back drop frames on the G45 (Task 11's 60 fps
  item fails); the lit edge was never seen on the phone (no running chat), so its repaint cost is still unmeasured; the
  feel by hand was not reported.
- Next: HM6 (Opus), Task 12: whole-branch review against `feat/redesign-foundation`, then ask about the PR. Rule on
  the dropped frames there before the PR.

### segment HM5 complete

- Next segment: HM6 on **Opus**, Task 12 of `2026-12-12-redesign-home.md`.

### HM6 - doing - 2026-12-12 - Opus

- Commits: fe9e057 fix(home): refresh spinner in ink; usage page no longer says on home (Task 12)
- Review: self-review of `git diff feat/redesign-foundation...HEAD -- lib` against the spec's Home section and the
  plan's Global Constraints and Review Focus (no subagents, per the user's rule). Two gaps found and fixed, each with a
  test that failed first: (1) home's pull-to-refresh spinner used `palette.accent` (Global Constraints: nothing on home
  uses the accent); now `palette.ink` ("pull to refresh spins in ink, not the accent"). (2) the usage page's group was
  still titled "Shown on home" (Task 3: the words must not say "on home"); now "Shown first" ("nothing on the page says
  the usage is on home"). The two usage settings goldens regenerated for the new title and viewed.
- Checked, no change: no mono, no accent elsewhere on home, the card, hero, bar, search, composer and section values
  match the plan; the route keeps only the rect (Review Focus 3); back closes search (4); `liveWordOf` covers every
  `LiveStatus` value.
- Verified: `flutter test --exclude-tags live` 2386 passed, 4 skipped, 2 failed (the two usage settings goldens, then
  regenerated; `screens_golden_test.dart` 50 passed); `flutter analyze` No issues found.
- Deferred minor: `dart format` would reflow `design_gallery.dart`, `screens_golden_test.dart` and
  `usage_settings_screen_test.dart` (much of the repo is the same; CI does not check format).
- Open, for the user: the dropped frames on card open and Step back on the G45 (HM5: raster thread, 25 to 50 ms, with
  and without the blur). Accept for now, or an Opus fix (a `SnapshotWidget` over home while the route moves) before the
  PR. Then whether to push and open the PR.
- Next: the user's ruling on the dropped frames, then the PR question.

### HM6 - Home task 12 - done - 2026-12-12 - Opus

- Commits: fe9e057 fix(home): refresh spinner in ink; usage page no longer says on home (Task 12)
- Ruling (the user's, 2026-12-12): the dropped frames on card open and Step back on the G45 are **deferred, not
  accepted**. Carried to 10.4's device pass: re-measure card-to-chat open and Step back there (the chat that grows out
  of the card is then the new chat screen); if still over 17.5 ms, try a `SnapshotWidget` over home while the route
  moves (Opus). The blur stays out (f62f578). The lit edge's repaint cost is also still unmeasured; check it there with
  a running chat. 10.4's plan must carry both as device-pass items.
- PR: the user said to push, open and merge it.
- Next: 10.4 CH-mock (Opus).

### segment HM6 complete

- 10.3 Home is done. Next: 10.4 Chat, CH-mock on **Opus**, on `feat/redesign-chat` from `feat/redesign-home`.
- PR #51 (`feat/redesign-home` into `feat/push`): CI passed (Analyze, Test, Android build, Gitleaks); merged at the user's word as 20c220e.

### CH-mock - doing - 2026-12-12 - Opus

- Branch `feat/redesign-chat` created from `feat/redesign-home` (6e09000; PR #51 merged into `feat/push` as 20c220e).
- Mockup shown: `.superpowers/brainstorm/1897-1797065937/content/chat-v1.html` (local): chat at rest in Graphite and
  light; the composer as two options (A glass box radius 28, B round pill with the model chip above); working (tool
  running, tool failed, thinking pill, Stop), steer, queue tray and the busy mode word; approval, failed turn and
  offline marker; new chat, attachment, dictation, branched; a motion player for send, think and arrive, with reduced
  motion.
- Open calls put to the user: composer A or B; decision and failed cards as a coloured edge on glass.
- Next: the user's verdict on the mockup, then write the approved values into the spec's Chat section.

### CH-mock - Chat mockups - done - 2026-12-12 - Opus

- Mockups: `chat-v1.html` (the chat in every state, motion player) and `chat-v3.html` (the composer in the user's
  layout), in `.superpowers/brainstorm/1897-1797065937/content/` (local).
- The user's calls: the composer is a fully round pill (+, field, voice-mode button, one action button that is
  dictation when empty and send when typed), with the model selector and the context percentage then ring in a row
  under the pill, not above it; needs-you and failed cards keep their colour as a coloured edge on glass. The rest of
  `chat-v1.html` stands as shown.
- Approved values written into the spec's Chat section ("Approved in mockups").
- Deviations: the spec said the model chip sits inside the composer; the user moved it under the pill, and dictation
  and send now share one button (today they are two).
- Decisions for later tasks: 10.3's deferred device items (card open and Step back frame times, lit edge repaint) are
  in the Chat section for the plan's device pass.
- Next: CH-plan (Opus).

### segment CH-mock complete

- Next segment: CH-plan on **Opus**: `superpowers:writing-plans` for 10.4 from the spec's Chat section, ending in a
  segment table that replaces the CH-build row.

### CH-plan - Chat implementation plan - done - 2026-12-12 - Opus

- Plan: `docs/superpowers/plans/2026-12-12-redesign-chat.md`, 12 tasks in six segments (CH1 to CH6), from the spec's
  Chat section and `chat-v1.html` / `chat-v3.html`.
- Verified: plan self-review against the spec's Chat section (every approved value has a task); file paths checked.
- Deviations: none from the spec. Calls made in the plan where the spec is silent (the user can overrule): the
  composer pill keeps radius 28 at every height (round at one line, the approved box when it grows); deny on an
  approval is a grey glass button, not red (the spec: buttons in ink); the needs-you and failed cards lose their small
  orb (the mockup has none); the percentage under the composer always shows; slash suggestions float in a frosted card;
  `IrisScaffold` grows `overlayFooter` so the transcript scrolls under the composer.
- Decisions for later tasks: CH5 carries 10.1's device checks and 10.3's card open, Step back and lit-edge items; a
  failing card open or Step back there is `blocked` and its fix (`SnapshotWidget`) is Opus.
- Next: CH1 (Sonnet), Task 1.

### segment CH-plan complete

- Next segment: CH1 on **Sonnet**: Task 1 of `2026-12-12-redesign-chat.md` (floating ends and the header pill).

### CH1 - doing - 2026-12-12 - Sonnet

- Branch `feat/redesign-chat` at bae1f8a, matching the log. Next: Task 1 of `2026-12-12-redesign-chat.md`.
- Task 1 done (faf3e72): 66 tests in the six touched files passed; analyze clean. Next: Task 2.
- Task 2 done: markdown, chat widgets, chat screen, contrast and genui tests pass except 4 goldens
  (`test/features/genui/open_ui_view_golden_test.dart`: data and more, dark and light), which Task 10 must regenerate
  too (its file list in the plan may not name it). Ruling: code keywords are ink, not the accent (spec: the accent is
  only in the orb), so highlighted code now has ink and muted comments only. Costs a revert of one line in
  `code_colors.dart` if wrong. Next: Task 3.
- Task 3 done: tests pass except the same 4 goldens; analyze clean. Ruling: `SurfaceBlock` had no outer decoration to
  turn into glass, so the frame is added (`OpenUiView.framed`, not in the dock) and skipped when the display's root is
  one Card, which is already glass. A root Stack of Cards still sits glass in glass; check it on the device pass.
  Also: "Show all" under a display is grey, not the accent. Next: Task 4.
- Task 4 done. Rulings: (1) the footer decision card is frosted by a blur in `_Decision` rather than by passing
  `IrisPlane.overlay` through five cards; (2) a clarify card's one ink button is its first choice, and "Answer" is ink
  only when there are no choices. Also: the settled line's detail and the secret note are Geist, not mono; "Try again"
  on the missed-dictation note is ink. Next: the whole suite, then close CH1.

### CH1 - Chat tasks 1 to 4 - done - 2026-12-12 - Sonnet

- Commits: faf3e72 frosted header pill; 3fc01ae glass bubbles, reply in ink, glass code blocks; 80a392e glass tool
  cards and thinking pill; 17d9803 decision and failed cards; plus this entry with a test fix in
  `demo_flow_test.dart` (one more frame after the voice tags go).
- Verified: `flutter analyze` No issues found.
- Verified: `flutter test --exclude-tags live`: 2386 passed, 4 skipped, 31 failed: 30 goldens (gallery, screens,
  welcome/demo, and `features/genui/open_ui_view_golden_test.dart` data and more) and the demo flow test, then fixed
  (`demo_flow_test.dart` 10 passed). The goldens are Task 10's.
- Packages: none
- Deviations: the rulings in the CH1 doing entry above.
- Decisions for later tasks: (1) `themed()` reports 390x844 while the test surface is 800x600; set `tester.view` when a
  test taps something placed by MediaQuery. (2) The transcript's padding follows the footer one frame late; pump once
  more in tests after the footer changes height. (3) Task 10 must also regenerate the GenUI goldens. (4) Do not run
  `dart format` on whole folders; much of the repo is unformatted. (5) Device pass: look at a display whose root is a
  Stack of Cards (glass in glass).

### segment CH1 complete

- Next segment: CH2 on **Sonnet**: Task 5 of `2026-12-12-redesign-chat.md` (composer pill and one action button).

### CH2 - doing - 2026-12-12 - Sonnet

- Branch `feat/redesign-chat` at 9cfe9a8, matching the log. Next: Task 5 of `2026-12-12-redesign-chat.md`.
- Task 5 done: 181 tests in the seven touched and neighbouring files passed; analyze clean. Ruling: the chips, model and ring were moved out of the box already in this task (the pill has no row for them); Task 6 gives them their look. Next: Task 6.
- Task 6 done: chat widget, ring, screen, attachment, offline, voice and demo tests passed; analyze clean. Rulings: (1) the under-row is 44 high, not 32, so model and ring are full-size targets; (2) offline dims the pill's contents, not the glass, which would lose its blur; (3) voice now stays, dimmed, while offline (it was hidden); (4) the chip's size line is Geist 12, not mono. Next: Task 7.
- Task 7 done: dictation, voice, chat and demo tests passed (188); analyze clean. Next: Task 8.
- Task 8 done: chat screen tests passed (48); analyze clean. Next: the whole suite, then close CH2.

### CH2 - Chat tasks 5 to 8 - done - 2026-12-12 - Sonnet

- Commits: f0025d7 feat(chat): the composer pill; one action button for dictation and send; 0de9eee feat(chat): model and context under the composer; chips, suggestions, offline; 6eb2a48 feat(chat): the recording bar in the pill; 557e91f feat(chat): a new chat in glass
- Verified: `flutter analyze` No issues found.
- Verified: `flutter test --exclude-tags live`: 2403 passed, 4 skipped, 30 failed, all 30 goldens (gallery 7, screens 16,
  welcome/demo 3, GenUI data and more 4). They are Task 10's.
- Packages: none
- Deviations: the rulings in the CH2 doing entry above.
- Decisions for later tasks: (1) the composer's keys are `composer-pill`, `recording-bar`, `recording-dot`,
  `recording-level`, and `mic`/`send`/`stop`/`busy-<mode>`/`voice` for the buttons. (2) `Composer.state` is no
  longer drawn (the border that used it is gone); the constructor was left unchanged as the plan says. (3) Device pass:
  the offline pill (contents dimmed, glass blurred), the 44 under-row's spacing, and the level meter with a real voice.
- Next: CH3 (Opus), Task 9.

### segment CH2 complete

- Next segment: CH3 on **Opus**: Task 9 of `2026-12-12-redesign-chat.md` (send, think, arrive).

### CH3 - Chat task 9 - done - 2026-12-12 - Opus

- Commits: dfa2f2a feat(chat): send rises, replies fade up
- Verified: `flutter test test/design/arrive_test.dart test/design/markdown_test.dart test/features/chat_screen_test.dart`: 87 passed.
- Verified: `flutter analyze` No issues found.
- Verified: `flutter test --exclude-tags live`: 2411 passed, 4 skipped, 30 failed, the same 30 goldens as after CH2
  (gallery 7, screens 16, welcome/demo 3, GenUI data and more 4). They are Task 10's.
- Verified: the re-resume test fails with the resume's history bump removed and passes with it back.
- Packages: none
- Deviations (rulings): (1) `ChatState.history` counts the times stored history replaced or extended the items
  (`withNewestPage`, `withEarlierPage`, and the controller's `_attach` and `_reattach` after replaying a resume's
  events); the screen settles every id when it changes. The plan's "whenever loadEarlier, a re-resume or a reopen
  replaces the items" needs a signal the screen can see. Costs one field. (2) `gpt_markdown` draws a text section
  as one block, so with `riseIn` the text is cut into paragraphs (`paragraphs()` in `markdown.dart`: never inside a
  fence, a list or an indent). History is not cut. If wrong, a live reply lays out a little differently from the same
  reply reopened. (3) The thinking bubble's exit is an `AnimatedSwitcher` whose fading bubble sits over the text's
  top left in a `Stack`, so the reply takes its place without the bubble holding height. (4) Settled ids follow the
  items: an id that leaves (an undone exchange) can arrive again on a new entry. (5) `FakeChatBackend.resumeGate`
  added so a test draws frames between history and resume, as a real network does.
- Decisions for later tasks: (1) Device pass: a sent message rising from behind the composer; a long reply landing in
  one event (blocks 90 ms apart); the bubble handing over to the text. (2) Device pass: a queued message's "From queue"
  tag: the `SendRise` wrapper goes on the next rebuild, so the bubble remounts once and the tag's 2 s timer restarts.
  Fix only if it is visible. (3) Task 10's goldens draw history, which is never animated, so no golden needs
  `motion: true` for this.
- Next: CH4 (Haiku), Task 10.

### segment CH3 complete

- Next segment: CH4 on **Haiku**: Task 10 of `2026-12-12-redesign-chat.md` (goldens, gallery, design language; 10.1's B2).

### CH4 - Chat task 10: goldens, gallery, design language - done - 2026-12-12 - Haiku

- Commits: ab6cbb1 test(chat): goldens, gallery and design language for the new chat
- Verified: `flutter test --exclude-tags live` before the change: 2412 passed, 30 failed (all 30 goldens: gallery 7, screens 16, welcome/demo 3, GenUI data and more 4).
- Verified: `flutter test --update-goldens` on those four files: 71 passed; then the full run: 2442 passed, 4 skipped, 0 failed.
- Verified: `flutter analyze` No issues found.
- Verified by eye against the approved values: the header pill frosted with grey "Ready" and "Needs you" in state colour; glass bubble and ink reply; glass code block with grey Geist labels; tool cards; the under-row (model left, percentage and ring right) and the needs-you card's coloured edge (dark, context golden); the new chat with the serif line and glass suggestions.
- Packages: none
- Deviations: (1) the gallery's Chat section has no approval card: there is no public approval TranscriptItem to build it from; (2) the plain-chat goldens set no model or context, so the row under the pill is empty in them; the context golden shows it.
- Decisions for later tasks: (1) CH5 device pass: the CH1 to CH3 device items (the offline pill, the 44 under-row, the level meter, send rise, reply fade, the bubble handoff, a queued message's tag, a display whose root is a Stack of Cards, 10.3's card open and Step back). (2) In the needs-you golden the sudo password field's placeholder reads like mono; the plan limits mono to code, tool names, arguments and commands. Check on the device pass.
- Next: CH5 (Sonnet), Task 11.

### segment CH4 complete

- Next segment: CH5 on **Sonnet**: Task 11 of `2026-12-12-redesign-chat.md` (device pass on the Moto G45, with the user).

### CH5 - doing - 2026-12-12 - Sonnet

- Branch `feat/redesign-chat` at a208e8b, matching the log. Moto G45 attached (ZN4226ZPW5).
- Next: release build, install on the G45, run Task 11's checklist.

### CH5 - blocked - 2026-12-12 16:20 - Sonnet

- Commits: none (no code changed). Release build of a208e8b, debug re-signed, installed on the G45 with data kept.
- Frame times from `SurfaceFlinger --latency`, over = above 17.5 ms. The buffer holds 127 frames (about 1 s at
  120 Hz), so clear, act and dump in one `adb shell` command, dumping 0.5 to 0.6 s after the input. A longer wait
  evicts the start of a transition and reads as a false pass.
- **Fail: card open and Step back** (10.3's carried item), 5 runs each on one long chat: open had 1 to 14 frames over
  per run (worst 33.5 to 33.8 ms), Step back 2 to 11 (worst 33.8 ms). Per Task 11 this is `blocked`: the next step is a
  `SnapshotWidget` over home while the route moves, on **Opus**.
- Pass: scrolling the long chat under the frosted header and composer, 6 runs, no frame over 17.5 ms; mic becomes send
  as you type and back when cleared; voice mode steps aside and returns; long text grows the pill; the keyboard carries
  it and the newest reply stays visible; light and dark; 200% text in the chat with no overflow (title ellipsised).
- Seen, not fixed: (1) the transcript scrolls behind the status bar with nothing between them, so card text and the
  clock overlap, dark and light; (2) on a reopened chat the model name appears only once the resume returns (absent for
  more than 8 s) and no context percentage or ring showed at all, probably because the server sends no context until a
  turn runs (not verified).
- Not checked: send rise, reply fade and no replay on reopening; all of 10.1's checks; the recording bar and level; the
  lit edge (no running chat); reduced motion; TalkBack. Sending needs a live turn on the user's server.
- Phone restored: night mode on, font scale 1.0. No message was sent.
- Next: Opus fixes card open and Step back (test first), then the rest of Task 11 with the user.

### CH5 - blocked - 2026-12-12 17:05 - Opus

- The user answered the 16:20 block in this chat: fix card open and Step back now, and fix the status-bar overlap too.
- Commits: 6bb857f fix(home): hold home as a picture while a chat opens and steps back; e4acfc8 fix(chat): shade the
  status bar so the transcript never meets the clock
- Verified: tests that failed first, then passed: "home is held as a picture only while the chat moves"
  (`conversation_list_screen_test.dart`), "the status bar is shaded so the transcript never meets the clock"
  (`chat_screen_test.dart`). 18 chat goldens updated (top 60 px only, checked by eye). `flutter analyze` No issues
  found. `flutter test --exclude-tags live`: 2444 passed, 4 skipped, 0 failed.
- G45, release build of e4acfc8 (debug re-signed, data kept), `SurfaceFlinger --latency` as before, two long chats, 5
  runs each: **open** 0 or 1 frames over 17.5 ms on most runs (was 1 to 14); **Step back** 0 to 2 (was 2 to 11),
  nearly always exactly one, 25 to 34 ms, 65 to 90 ms after the input. `adb input` takes about that long to arrive,
  so it is the transition's first frame: home comes back onstage and is drawn once, glass and all, for the snapshot.
- Tried and reverted (no gain, measured): (1) reading home's list only after the Step back ends; (2) snapshotting the
  stepping-back chat in `IrisPageRoute` (Step back got worse, up to 34 ms every run). Two attempts on the residue, so
  stopped per rule 8.
- Seen on the phone: the status shade works (clock clear over a scrolled card). **New, not fixed:** the row under the
  composer (model name, context ring) has nothing behind it, so transcript cards scroll through it at the bottom.
- The phone holds the build with attempt (2), now reverted; reinstall from HEAD before more checks.
- Next: the user decides on the one first-frame drop per open and Step back (accept, or try keeping home's snapshot
  from the open alive while the chat is up so Step back reuses it), and whether to shade the under-row. Then the rest
  of Task 11 with the user (send, reply, 10.1's checks, recording bar, lit edge, reduced motion, TalkBack).

### CH5 - doing - 2026-12-12 17:15 - Opus

- The user's answers to the 17:05 block: **accept** the one first-frame drop per card open and Step back; **shade** the
  row under the composer.
- Commits: 07b1ade fix(chat): shade under the composer so cards never meet the model row
- Verified: "the row under the composer is shaded down to the screen edge" (`chat_screen_test.dart`) failed first
  (no shade), then passed. 18 chat goldens updated. `flutter test --exclude-tags live`: 2445 passed, 4 skipped, 0
  failed. `flutter analyze` No issues found.
- G45, release build of 07b1ade installed (debug re-signed, data kept; this replaces the reverted test build): the
  model row sits on a clean strip and cards fade out behind the composer; the status shade still keeps the clock clear.
  Dark only.
- Card open and Step back: accepted as measured at 17:05 (open mostly 0 or 1 frames over 17.5 ms, Step back about 1).
- Next: the rest of Task 11 with the user at the phone: send rise, reply fade and no replay on reopening; 10.1's checks;
  the recording bar and level; the lit edge with a running chat; light mode for both shades; reduced motion; TalkBack.

### CH5 - doing - 2026-12-12 17:20 - Sonnet

- Branch `feat/redesign-chat` at 725fd21; the G45 still holds the 07b1ade release build.
- Pass (G45, no message sent): light mode shows both shades (status bar and under-composer), checked by screenshot;
  night mode restored. In the uiautomator tree the header (Back, More, title, state), the action button and the model
  button are labelled.
- Seen, not fixed (not in Task 11's TalkBack line; for CH6 or the user): a tool card's label carries its whole argument
  text (up to 4000 characters) and repeats the name and state; "Thought process" is read twice.
- Next, with the user at the phone: send rise, reply fade, no replay on reopening; 10.1's checks; the recording bar and
  level; the lit edge with a running chat; reduced motion; TalkBack by ear. Needs a live turn on the user's server.

### CH5 - doing - 2026-12-12 - Sonnet

- The user: the rest passed (send, reply, reopen, lit edge, dictation, reduced motion, TalkBack, as listed in chat);
  on a new chat with the keyboard up, a black block rose with the composer and cut off the suggestions. Seen on the G45.
- Cause: the new chat was padded to end at the composer's top, and the under-composer shade filled below it.
- Fixed: a new chat's content now runs on behind the composer (still scrollable clear of it) and draws no under-shade.
  Long chats keep the shade. Tests: "a new chat with the keyboard up: only the composer rises over it" (failed first);
  the 320 pt test now asks that the last card scrolls clear; the two empty-chat goldens updated.
- Verified: `flutter analyze` clean; full suite had only those 3 failures, then the chat screen (56) and the two goldens
  passed.
- Next: install the built, debug-signed APK on the G45 (it dropped off adb) and check the keyboard on a new chat.

### CH5 - doing - 2026-12-12 - Sonnet

- Branch `feat/redesign-chat` at 8a51066, matching the log. The G45 is not visible to adb.
- Correction: the 8a51066 release APK was signed with the personal release certificate, not the debug key. A debug
  re-signed copy was made in the session scratchpad (`iris-8a51066-debugsigned.apk`), verified as Android Debug.
- Next: with the G45 attached, `adb install -r` that copy (rebuild and re-sign if the scratchpad is gone), then check the
  keyboard on a new chat. After it passes, mark CH5 done.

### CH5 - Chat task 11: device pass - done - 2026-12-12 - Sonnet

- The user deferred the last check ("defer the check, its fine"): the new-chat keyboard fix (8a51066) has **not** been
  seen on a phone. It is covered by the test "a new chat with the keyboard up: only the composer rises over it".
- Carried to CH6: that phone check, and the two seen at 17:20 (a tool card's label reads its whole argument text and
  repeats name and state; "Thought process" is read twice).
- Next: CH6 (Opus), Task 12.

### segment CH5 complete

- Next segment: CH6 on **Opus**: Task 12 of `2026-12-12-redesign-chat.md` (final review, then ask about the PR).

### CH6 - doing - 2026-12-12 - Opus

- Commits: 4a0daa2 fix(chat): TalkBack reads tool cards, Thought process and slash suggestions once
- Review: self-review (no subagents, the user's rule) of `git diff origin/feat/push...HEAD -- lib` against the spec's
  Chat section and the plan's Global Constraints and Review Focus. Fixed, each with a test that failed first: a tool
  card's label read its name, arguments and state a second time (now "terminal, Done"; the arguments and output are
  read only when the card is open); "Thought process" was read twice; a slash suggestion read its name and description
  twice. Tests: "TalkBack reads a tool card once, without its arguments", "TalkBack reads "Thought process" once",
  "TalkBack reads a slash suggestion once".
- Checked, no change: mono only in code, tool names and arguments, commands, env var names and the code-entry cells;
  no tracked capitals; no `palette.accent` in the chat's own widgets.
- Deferred minor: `ConnectionCard` (the rare connect-a-service card in the chat footer) still uses `palette.accent`
  for its Skip, Reopen and step marks; it was not in the 10.4 plan. For 10.6 or the user.
- Still unseen on a phone: the new-chat keyboard fix (8a51066); covered by its test.
- Verified: `flutter test --exclude-tags live` 2449 passed, 4 skipped, 0 failed; `flutter analyze` No issues found.
- Next: the user decides whether to push `feat/redesign-chat` and open the PR into `feat/push`.

### CH6 - Chat task 12: final review and PR - done - 2026-12-12 - Opus

- The user said "push and merge it". Pushed `feat/redesign-chat`; PR #52 into `feat/push`; CI passed (Analyze,
  Test, Build Android, Gitleaks); merged as 8557510.
- Next: 10.5 ST-mock (Opus) on `feat/redesign-settings`, branched from `feat/redesign-chat`.

### segment CH6 complete

- Subphase 10.4 done. Next: ST-mock on **Opus**: browser mockups of every Settings section page.
