# Phases 10 to 15 run book

The phases after Phase 9, set with the user on 2026-11-17. Each phase has its own slash command and is split into
subphases that run one at a time, each on the cheapest model that can do it well. Read this file first in every chat,
then the progress log, then the current subphase's plan.

- Progress log: `docs/superpowers/plans/2026-11-17-next-phases-progress.md` (the only record of progress).
- Models are **Opus, Sonnet and Haiku** only. Never assign or ask for another model.
- These phases do not depend on Phase 9's open rows (PS6, PS7, IN3) or on the 1.0 release list. Phase 11 touches the
  `hermes-iris` plugin, so it starts only after Phase 9.2's plugin release (PS7) is merged.
- The order of phases is my proposal (motion first, then server setup, then the backlog). The user may reorder; change
  the log's table when they do.

## Phases

| Phase | Command | What | Why it exists |
|---|---|---|---|
| 10 | `/phase10` | **Fluid Iris**: thinking bubble, bubble shadows, then motion for chat, screens and voice | The user wants a more fluid UI with custom animation and a minimal thinking indicator |
| 11 | `/phase11` | **Server setup from Iris**: system facts through the plugin, voice advisor, optimisation proposals, server settings | The user wants to configure Hermes from the app, with consent |
| 12 | `/phase12` | **Agent control**: goals, loops and heartbeats, checkpoints and rollback, delegated agents view | Hermes features Iris does not surface |
| 13 | `/phase13` | **Server admin**: skills and hub, MCP manager, memory and SOUL editor, logs, gateway and updates, channels | Dashboard features worth having on a phone |
| 14 | `/phase14` | **Chat and voice extras**: `@` references, deliverable files, mixture-of-agents presets, wake word, live captions | Smaller additions, last |
| 15 | `/phase15` | **Richer generated displays**: GenUI fixes, then more components, charts, layouts, media and live displays | The user finds generated UI limited to buttons, simple tables and graphs |

Phase 15 is numbered last but does not depend on 11 to 14; its fixes subphase (15.1) can run any time after Phase
9.2's plugin release.

## Subphases

A subphase with no spec starts with **Spec** and **Plan** stages, not code. "Scope" below is the starting point for
that brainstorm, not a decision.

### Phase 10: Fluid Iris

| # | Subphase | Spec / plan | Branch |
|---|---|---|---|
| 10.1 | **Thinking bubble** | `specs/2026-11-17-thinking-bubble-design.md`, `plans/2026-11-17-thinking-bubble.md` | `feat/thinking-bubble` |
| 10.2 | **Bubble depth**: a soft shadow around the chat bubbles (detail below) | none yet | `feat/bubble-depth` |
| 10.3 | **Chat motion**: message send (bubble rises from the composer), transcript entries arriving, send/stop morph, composer growth, tool cards opening | none yet | `feat/motion-chat` |
| 10.4 | **Screen changes**: conversation row opening into its chat, tab switches, list first-load, sheets and menus, back gesture | none yet | `feat/motion-screens` |
| 10.5 | **Voice motion**: mic button expanding into the call screen, orb mode changes, call end, captions | none yet | `feat/motion-voice` |

Carry into 10.3 to 10.5: the user said the current look is "too colourful" and wants "custom animations and beautiful
screens". `docs/design-language.md` says springs never bounce and (after 10.1) only the orb and the bubble move
continuously; whether to relax "never bounce" is the first question of the 10.3 Spec stage. Mock each subphase's motion
in the browser before writing its spec, as 10.1 did.

#### 10.2 Bubble depth (scope for its Spec stage)

The user's words (2026-11-17): "I want a little shadow around the chat bubbles as well." It runs after 10.1, so the
thinking bubble exists, and before 10.3, so the send animation moves a bubble that already has its final look.

**What exists today**

- The person's message bubble (`_UserBubble` in `lib/features/chat/transcript_view.dart`) is a flat `accentQuiet` fill
  with asymmetric corners (20, 20, 6, 20; a steer is 18, 6, 18, 18 with a dashed accent outline). No shadow, no border.
- Assistant replies have no bubble; they are text on the page.
- The app has depth tokens: `IrisDepth.of(IrisPlane, palette)` in `lib/design/tokens/metrics.dart`. `raised` gives, in
  light themes, two shadows (alpha .06 blur 10 offset 0,2 and alpha .04 blur 2 offset 0,1); in dark themes one shadow
  (alpha .25 blur 12 offset 0,3) plus a `line` border. Shadow colour is tinted to the palette's neutral hue, not black.
- Two written rules bear on this. `metrics.dart`: "Depth is used to say what can be dismissed, not to decorate", and
  "a shadow on near-black is invisible", which is why dark themes lift planes with a light top edge. The default skin's
  dark canvas is `#0B0B10`.

**Questions the Spec stage must settle with the user, with browser mockups on the real dark and light grounds**

1. *Which bubbles.* My starting proposal: the person's message bubble, the thinking bubble's pill, and attachment
   chips above a message. Not tool cards, needs-you cards or failed cards (they are cards, and already have borders).
   Ask whether assistant replies should gain a bubble at all; today they deliberately have none.
2. *What "a little shadow" looks like in the dark.* A plain drop shadow will not show on `#0B0B10`. Mock at least
   these three and let the user pick: (a) a tinted drop shadow in the bubble's own hue at low alpha, so the bubble
   seems to cast coloured light; (b) a darker, tighter contact shadow plus a 1 px lighter top edge, the app's existing
   dark-theme answer; (c) a soft outer glow all the way round, no offset. Light themes: a small two-layer shadow close
   to `IrisPlane.raised`.
3. *All the way round, or falling downward.* "Around" suggests even on all sides; a slight downward offset reads as
   more physical. Show both.
4. *Strength.* "A little": start near blur 10 to 14, offset 0 to 3, and alpha low enough that a long thread of
   bubbles does not look heavy. Show a thread of eight messages, not one bubble.

**Design constraints to carry into the spec**

- Add a named token, not ad-hoc `BoxShadow`s: a new `IrisPlane.bubble` (or an `IrisDepth.bubble(palette, fill)`
  factory when the shadow is tinted by the bubble's fill). Every bubble reads it.
- Amend the depth rule in `metrics.dart` and add a line to `docs/design-language.md`: bubbles are the one place depth
  is used for softness rather than to mean "dismissable".
- The shadow follows the bubble's asymmetric corner radius, and must not be clipped by the transcript list. The list
  has 18 px side padding and 22 px between entries; the blur plus offset must fit inside those, or the padding grows.
- The steer bubble keeps its dashed outline; decide whether it also gets the shadow (my proposal: yes, same token).
- All ten skins, both brightnesses. `contrast` (near-achromatic) and `mono` must still show the shadow. Add a test
  that the token returns at least one shadow for every skin and brightness.
- Performance: a blurred shadow per visible bubble in a scrolling list. Use `BoxShadow` on a `DecoratedBox` (cached by
  the raster cache), not `BackdropFilter` or a per-frame `MaskFilter` path. Check scrolling a long thread on the
  Moto G45 in the device pass.
- Reduced motion is unaffected (the shadow is static). In 10.3, the shadow travels with the bubble as it rises.
- Goldens with a transcript change; regenerate the explained ones, add none.

**Expected size:** small. One token, one test file, edits to `_UserBubble`, `IrisThinkingBubble` and the attachment
chip, two doc edits, goldens, a device pass. Stages: Spec (Opus, with mockups), Plan (Opus), Build (Sonnet), goldens
and docs (Haiku), device pass (Sonnet), final review (Opus).

### Phase 11: Server setup from Iris

| # | Subphase | Scope | Branch |
|---|---|---|---|
| 11.1 | **System facts** | Plugin route that reports what the dashboard does not: GPU and VRAM, whether faster-whisper, ffmpeg and espeak-ng are present, Python extras installed. A "This server" screen combining it with `GET /api/system/stats`. A consent step before the first read | `feat/server-facts` |
| 11.2 | **Voice advisor** | From the facts, the keys present (`GET /api/env`) and a short measured STT run on the server, recommend STT and TTS settings that work with Iris voice mode; show the exact config change; apply with `PUT /api/config` and a gateway restart after the user confirms; verify with a test call. TTS default is `edge` | `feat/voice-advisor` |
| 11.3 | **Optimisation proposals** | Read-only findings with a one-tap fix each: memory or disk pressure, oversized local models, missing streaming STT, Hermes update available | `feat/server-advice` |
| 11.4 | **Server settings** | Default model and effort, approvals mode (both deferred from Phase 6), API keys entry | `feat/server-settings` |

Known facts for the 11.x Spec stages (from the Hermes docs, 2026-11-17; re-check against the live server in each
plan's probe task):

- The dashboard already serves `GET /api/system/stats` (OS, CPU, memory, disk, uptime), `GET/PUT /api/config`,
  `GET /api/config/schema`, `GET/PUT/DELETE /api/env`, `POST /api/gateway/restart`. It does not report a GPU.
- Config changes apply on the next session or a gateway restart.
- STT providers: `local` (faster-whisper: tiny, base, small, medium, large-v3, turbo), `groq`, `openai`, `mistral`,
  `xai`, `elevenlabs`, `deepinfra`. Live transcription (`stt.streaming: true`) works only with `openai`, `xai` and
  `elevenlabs`. Local faster-whisper is unavailable on Windows ARM64 and Intel macOS.
- TTS providers: `edge` (default, free, no key, sentence by sentence), `elevenlabs` and `openai` (stream raw audio),
  `neutts`, `piper`, `kittentts`, `minimax`, `mistral`, `gemini`, `xai`.
- Iris voice always relays audio through the server and never uses provider keys on the phone.
- Anyone signed in to the dashboard can already rewrite the config, so the app's "permission" is a consent screen that
  shows the change before applying it, not a security boundary. Say so in the UI copy.

### Phase 12: Agent control

| # | Subphase | Scope | Branch |
|---|---|---|---|
| 12.1 | **Goals** | Persistent goals: list, set, clear, see which is active | `feat/goals` |
| 12.2 | **Loops and heartbeats** | Recurring prompts on a session; start, stop, interval | `feat/loops` |
| 12.3 | **Checkpoints and rollback** | List a session's checkpoints, preview, roll back with confirmation | `feat/checkpoints` |
| 12.4 | **Delegated agents** | Live view of child agents a turn spawns | `feat/delegation-view` |

### Phase 13: Server admin

| # | Subphase | Scope | Branch |
|---|---|---|---|
| 13.1 | **Skills** | List and toggle, hub search, install, update | `feat/skills` |
| 13.2 | **MCP manager** | Add, test, enable, remove servers; catalog (the full card deferred from Phase 6) | `feat/mcp-manager` |
| 13.3 | **Memory and persona** | View and edit MEMORY.md, USER.md, SOUL.md | `feat/memory-editor` |
| 13.4 | **Logs, gateway, updates** | Log viewer with filters, gateway start/stop/restart, Hermes update check and run | `feat/server-ops` |
| 13.5 | **Channels** | Per-platform setup and test for the messaging gateway | `feat/channels` |

### Phase 14: Chat and voice extras

| # | Subphase | Scope | Branch |
|---|---|---|---|
| 14.1 | **`@` references** | File, diff and URL references in the composer | `feat/at-references` |
| 14.2 | **Deliverable files** | Files the agent produces arrive as attachments | `feat/deliverables` |
| 14.3 | **Mixture-of-agents presets** | Shown in the model sheet | `feat/moa-presets` |
| 14.4 | **Wake word and live captions** | Hands-free call start; your words on screen when the server has streaming STT | `feat/voice-handsfree` |

### Phase 15: Richer generated displays (GenUI)

The user's words (2026-11-17): "I feel like the UI is limited to just buttons and some simple tables and graphs, I
want phase 15 to have expanded genui components." The library today (`lib/features/genui/render/iris_library.dart`,
exported to `server/hermes-iris/catalog/v1.library.json`, version 0.1.0) has 39 components: layout (Stack, Card,
Section, Divider, Tabs, Expander), text and data (Text, Markdown, KeyValue, Stat, StatRow, StatusPill, Table, ListRow,
Timeline, Checklist, Progress, CodeBlock, Diff, Image, Link), charts (Sparkline, LineChart, BarChart, Donut), inputs
(ChoiceChips, Input, Slider, Toggle, DatePicker, Stepper, ApproveReject, Submit, Button), and three functions
(Percent, Money, Ago).

| # | Subphase | Scope | Branch |
|---|---|---|---|
| 15.1 | **GenUI fixes** | The audit findings below. No new components | `fix/genui-audit` |
| 15.2 | **Interactive data** | Table that holds pills, links and progress in cells, sorts by a column and has tappable rows; tappable ListRow; a checklist the person can tick; Select, radio list, time and date-range pickers, rating, segmented control; search-filter over a list | `feat/genui-data` |
| 15.3 | **Charts v2** | Area, stacked and horizontal bars, scatter, gauge, heatmap (and calendar heatmap), candlestick, funnel; tap a point to read its value; axis and unit labels | `feat/genui-charts` |
| 15.4 | **Layout and content** | Grid, Carousel, Callout, Badge, Avatar, hero header, Steps, side-by-side Comparison, Quote, Agenda (a day's schedule), Tree (files, outlines), mini board (columns of cards), Countdown | `feat/genui-layout` |
| 15.5 | **Media and device actions** | Image gallery, audio clip, file card for a produced file, location card; actions for copy, share, open link, add to calendar, each behind the app's existing confirmation where it leaves the app | `feat/genui-media` |
| 15.6 | **Live displays** | Displays that refresh themselves from a Hermes tool (`Query`/`Mutation`, left out of v1 on purpose); pin a display to the Displays screen | `feat/genui-live` |

The grouping and order are my proposal from the brainstorm; the 15.2 to 15.6 lists are candidates, and each Spec stage
picks from its list with the user. Order matters once: 15.1 first.

**Audit findings for 15.1 (2026-11-17).** All three suites pass (270 Flutter GenUI tests, 324 `openui_lang` tests,
521 plugin tests). Edge-case programs were then sent through the plugin's `surfaces.submit` and drawn in `OpenUiView`
at 390 and 320 pt. Nothing threw or overflowed. No live turn was run against the server. Defects found:

1. *A number where text is expected kills the component.* `Stat("Users", 12)` is rejected by the plugin and, drawn
   directly, shows "Can't show this part" for the whole display. Models write bare numbers constantly. Both validators
   should turn a number or boolean into text for a text prop, and numeric text (`"12"`) into a number for chart values.
2. *The plugin accepts displays the app cannot draw,* so the model is never told to fix them: `BarChart([], [])`, a
   Series with no values, a LineChart with one point, a Donut whose slices are all zero. Each draws "Can't show this
   part". The plugin should reject these with a sentence saying what is missing.
3. *A table cell holding a component or an object prints "[object Object]".* The plugin accepts it. Until 15.2 lets
   cells hold components, the plugin should reject it and the app should draw the cell empty.
4. *Error hints do not say what was expected.* A wrong type answers `"/variant" has the wrong type. Signature:
   Text(value*, variant)`, with no types and no allowed values. Hints should print the typed signature
   (`variant?: "body" | "title" | ...`).
5. *The per-turn context lists argument names only* (1,939 of 2,500 characters used). Allowed values for the common
   enums (Text variant, StatusPill tone, Stack direction, Button variant) fit in the remaining room and would save a
   skill lookup or a failed first try.
6. *The plugin accepts what its own descriptions forbid:* a Card inside a Card; a chart whose labels and values differ
   in length (the app silently drops the extra labels). Reject or warn.
7. *`Progress(0.4)` draws an almost empty bar.* The description says 0 to 100; a value between 0 and 1 is nearly always
   a fraction. Decide in the spec: treat as a fraction, or reject with a hint.
8. *The rules steer the model toward small displays:* "Use a display only when it beats text: status, comparisons,
   lists, forms, choices." Part of the "just buttons and simple tables" feeling may be this sentence and the three
   worked examples in `skills/iris-genui/references/patterns.md`, not the component list. Rewrite both alongside any
   new components.
9. *Unverified:* the 2026-11-07 device pass recorded an empty BarChart from a real turn (finding 2 explains it) and a
   stat value breaking mid-word at 320 pt (a later fix and `stat_row_test.dart` cover it; re-check on a phone).

**Constraints for every 15.x subphase**

- The library is defined once in Dart and exported; `iris_library_test.dart` fails on drift. New components mean a new
  library version, a regenerated catalog, a plugin release, and the plugin installer's pinned version moving.
- An older app must keep working against a newer plugin, and the reverse: the plugin's `capabilities` route lists
  library ids, and the model must only be offered components the connected app can draw. Design this in 15.2's spec
  before the first new component ships.
- Closed vocabulary stays: no code runs on the phone, images come only from allowed hosts, links and anything leaving
  the app go through a confirmation.
- Every component needs: a description that tells the model when to use it, validation on both sides with a useful
  hint, a degraded look when its data is bad, TalkBack labels, light and dark, 320 pt, reduced motion, an entry in
  demo mode, and a worked example in the skill's patterns file.
- The per-turn context is capped at 2,500 characters. More components will not fit as full signatures; the spec must
  say how the digest shrinks (names only, grouped, or the skill reference).
- Limits stay unless the spec changes them: 60 statements, 12 KB, depth 8, 4 displays per reply.
- Models: Spec and Plan on Opus. Build on Sonnet. Opus for the validators and the language package (15.1 items 1 to 4,
  the version handshake in 15.2, `Query`/`Mutation` in 15.6). Haiku for catalog regeneration, patterns, demo content
  and goldens.

Each 12.x to 14.x Spec stage begins by checking the feature against the Hermes docs
(`https://hermes-agent.nousresearch.com/docs/llms.txt`) and the live server, and by checking Iris for an existing
implementation. If the server has no usable route for it, record that in the log and mark the subphase `blocked`.

## Segments and models

### 10.1 Thinking bubble (plan written)

| Segment | Plan tasks | Model | Why |
|---|---|---|---|
| B1 | 1 to 4 | **Sonnet** | Test-first widget and state work; every value is pinned in the plan |
| B2 | 5 | **Haiku** | A doc sentence and golden regeneration |
| B3 | 6 | **Sonnet** | Device pass with the user |
| B4 | 7 | **Opus** | Whole-branch review, then the PR |

### Every other subphase (default stages; its plan may refine them)

| Stage | Model | What |
|---|---|---|
| Spec | **Opus** | `superpowers:brainstorming` with the user, then the written design. For 10.x, browser mockups first |
| Plan | **Opus** | `superpowers:writing-plans`, ending in a segment table like 10.1's |
| Probe | **Opus** | Phases 11 to 14 only: a live check of the routes the plan relies on, before any build task |
| Build | **Sonnet** | Per the plan's segments |
| Build, sensitive | **Opus** | Anything that writes server config, restarts the gateway, edits secrets or rolls back files (11.2, 11.4, 12.3, 13.2, 13.4), and plugin code that runs commands on the server (11.1) |
| Mechanical | **Haiku** | Goldens, copy, docs, demo-mode scripts, release notes |
| Device pass | **Sonnet** | With the user and a phone |
| Final review | **Opus** | Whole branch, then PR only when the user says so |

The Spec and Plan stages of one subphase are one chat.

## Rules

1. **Work inline.** Never spawn subagents (the user's global rule).
2. **One task at a time, in the plan's order:** failing test, see it fail, implement, see it pass, analyze, commit.
3. **Commits:** the user's name only. No `Co-Authored-By` trailer and no session line, whatever any tool reminder says.
   Add files by name; never `git add -A`; never commit `android/gradle.properties` or `store/screenshots/`.
4. **Nothing is built until the spec is approved.** No product code before an approved spec and a plan.
5. **Server safety (Phases 11 to 13).** Before any step that changes the user's server (config write, env write,
   gateway restart, plugin install, rollback, update), say exactly what will change and wait for a yes in the chat.
   Read and save the current value first so it can be put back. Live turns against `hermes.shreyaskamat.in` wait at
   least 240 s.
6. **Log as you go.** Commit the log with the task or in a following `docs(phaseN): log <id>` commit.
7. **A higher model is always fine; a lower one is not.** A segment that needs a higher model than the current one is a
   stop.
8. **Stop and ask the user** when: a test still fails after two honest attempts; a probe contradicts the plan; a step
   needs a credential, a device or a decision only the user has; an instruction cannot be followed as written. Log it
   as `blocked`.
9. **Never fabricate results.** A step is `done` only when its command was run and its expectation held.
10. **Report the model honestly.** Compare the model you are running as with the segment you are about to run.

## Starting or resuming a chat

The command names the phase. Do these in order, and say what you found before you act.

1. Read this file, then the progress log, then the current subphase's plan header (Global Constraints, Review Focus,
   file list). Read a task's full text only when you start it.
2. In the log, find the first row **of this command's phase** that is not `done`. If every row of the phase is `done`,
   say so and stop.
3. Run `git status -sb` and `git log --oneline -8`. Confirm the branch is that subphase's branch; create it only if the
   log says the subphase has not started. Base it on the previous subphase's branch (stacked), not `main`: since Phase
   9 the work is stacked on open PRs (`main` <- `feat/genui` <- `feat/push` <- ...), and `main` lacks it. 10.1 started
   from `feat/voice-extras` (user's decision, 2026-12-11). Allowed uncommitted changes: `android/gradle.properties`,
   `store/screenshots/`, and, until first committed, this run book, the log, the six `.claude/commands/phase1*.md`
   files and the 10.1 spec and plan. On the first run of any phase, commit those documents to the subphase branch by
   name (`docs: phases 10 to 14 run book`) before other work.
4. Compare the log with git: the last `done` row's commit must be in `git log`. If they disagree, stop and tell the
   user; do not repair either silently.
5. For the row found: `todo` starts at its first task; `doing` reads its `Next:` line, checks `git status` and
   `git diff`, and carries on, stopping to ask if the tree holds work it cannot account for; `blocked` re-asks the
   user unless they answered in this chat.
6. If the row is a Spec stage, invoke `superpowers:brainstorming`. If it is a Plan stage, invoke
   `superpowers:writing-plans`. Write no product code in either.
7. Check the model. If the row needs a higher model than you are running as, stop and ask the user to switch, without
   touching code.
8. Set the row to `doing` in the log before editing code.

## Segment boundaries

When the last task of a segment is committed and logged:

1. Write the journal entry `segment <id> complete`, with the next segment's model and first task. Commit the log.
2. Tell the user, in these words or close to them:

   > Segment <id> is done and logged. The next segment needs **<Model>** for <first task>. Please open a new chat,
   > switch to <Model> with `/model <name>`, and run `/phase<N>`. It will read the log and carry on.

3. Stop. Do not start the next segment, even if the current model could do it. Where the current model is higher than
   the next needs, still stop, and ask once whether to continue on the current model instead.

At the end of a subphase, ask whether to open the PR; do not push or open it until the user says so. The next
subphase's Spec stage is next.

## The log

`2026-11-17-next-phases-progress.md` has a status table at the top and an append-only journal below it.

- **Status table:** one row per segment or stage: `todo`, `doing`, `done` or `blocked`, the model it ran on, and the
  sha of its last commit. When a plan is written, replace that subphase's `build` row with the plan's segment rows.
- **Journal entry** after each segment, appended at the bottom, newest last:

  ```
  ### <id> - <title> - done - <date time> - <model>
  - Commits: <sha> <subject>; <sha> <subject>
  - Verified: <the commands run and what they printed, one line each>
  - Packages: <name version, only when added>
  - Deviations: <where you did something other than the plan says, and why; "none" if none>
  - Decisions for later tasks: <anything the next task must know>
  - Next: <id or task>
  ```

- **Mid-task checkpoints:** `### <id> - doing - <time>` with `Next: <step>` and what is already on disk.
- The log never holds secrets (no tokens, keys, transcripts, or contents of `~/.iris-live.json`).
