# Thinking Bubble Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task,
> inline. Do not spawn subagents (the user's global rule). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the transcript's coloured orb and auto-opening thoughts card with a small grey three-dot bubble that
waves while the agent thinks and scans while a tool runs, with reasoning hidden behind a tap.

**Architecture:** One new design component, `IrisThinkingBubble`, drawn on a single `AnimationController`. `ChatState`
gains a derived `pendingMark` that says when the transcript needs a trailing bubble row because no live reply exists.
`transcript_view.dart` uses the bubble in the live reply and on running tool cards; `chat_screen.dart` draws the trailing
row.

**Tech Stack:** Flutter (existing), no new packages. Tests with `flutter_test` and the `themed()` harness in
`test/support/harness.dart` (which sets `disableAnimations: true`, the app's reduced-motion signal).

**Spec:** `docs/superpowers/specs/2026-11-17-thinking-bubble-design.md`. Read it before Task 1.

**Run book:** `docs/superpowers/plans/2026-11-17-next-phases-run.md` (Phase 10.1). Branch `feat/thinking-bubble` from
`main`.

## Global Constraints

- No new package in `pubspec.yaml`.
- Colours from palette roles only: dots and bar `palette.inkMuted`; pill fill `palette.surface`; pill border
  `palette.line` at `IrisStroke.hairline`. No `colorFor(...)` call in the bubble.
- Under `context.reduceMotion` the bubble paints one still frame and `SchedulerBinding.instance.transientCallbackCount`
  stays 0.
- Sizes, verbatim from the spec: pill height 30, horizontal padding 12, radius 16; dots 6 px, 5 px apart; wave period
  1300 ms, stagger 150 ms, lift 4 px, opacity .4 to 1; scan bar 12 x 6 radius 3 in a 28 x 6 track, 1100 ms each way,
  curve `Cubic(.4, 0, .2, 1)`.
- Copy: semantics labels `Iris is thinking` and `Iris is using a tool`; link text `Thought process`.
- No new golden files. Existing goldens are regenerated only in Task 5.
- Commits under the user's name only: no `Co-Authored-By` trailer, no session line. Add files by name; never
  `git add -A`; never commit `android/gradle.properties` or `store/screenshots/`.
- After each task: `flutter analyze` reports no issue that was not there before the task.

## Review Focus

1. **Resuming into a running turn.** Opening a chat whose agent is already working gives `turn: thinking` with no live
   reply, possibly with no items at all. A person expects the bubble, not an empty-state screen. Tests in Tasks 2 and 4.
2. **Waiting on the person mid-reply.** A live reply with text while an approval is pending should show neither bubble
   nor caret. Test in Task 3.
3. **Reasoning that arrives after text has started.** The "Thought process" line should appear closed and not push the
   reply open. Test in Task 3.
4. **A tool that fails while its card shows the scan bar.** The bar must go and the coloured cross appear. Test in Task 3.
5. **Every skin, both brightnesses.** Grey dots on the pill must stay visible: `inkMuted` against `surface` at 3.0 or
   better. Test in Task 1.

---

### Task 1: The bubble component

**Files:**
- Create: `lib/design/components/iris_thinking_bubble.dart`
- Modify: `lib/features/design_gallery/design_gallery.dart` (add a `_BubbleShowcase` directly after `_OrbShowcase`,
  near line 244, and list it where `_OrbShowcase` is listed)
- Test: `test/design/iris_thinking_bubble_test.dart`

**Interfaces:**
- Produces:

```dart
enum ThinkingBubbleMode { wave, scan }

class IrisThinkingBubble extends StatefulWidget {
  const IrisThinkingBubble({
    this.mode = ThinkingBubbleMode.wave,
    this.bare = false,       // no pill: dots or bar only
    this.animateIn = true,   // entry spring; ignored under reduced motion
    this.onTap,              // non-null makes it a button
    super.key,
  });

  /// How far dot [dot] (0..2) is through its lift at loop position [t] (0..1). 0 is resting, 1 is the peak.
  @visibleForTesting
  static double waveLift(double t, int dot);
}
```

- [ ] **Step 1: Write the failing tests** in `test/design/iris_thinking_bubble_test.dart`

```dart
test('a dot peaks 30% into its cycle and rests for the last 40%', () {
  expect(IrisThinkingBubble.waveLift(.3, 0), closeTo(1, 1e-9));
  expect(IrisThinkingBubble.waveLift(0, 0), closeTo(0, 1e-9));
  expect(IrisThinkingBubble.waveLift(.6, 0), closeTo(0, 1e-9));
  expect(IrisThinkingBubble.waveLift(.8, 0), 0);
});

test('each dot runs 150 ms behind the one before', () {
  const lag = 150 / 1300;
  expect(IrisThinkingBubble.waveLift(.3 + lag, 1), closeTo(1, 1e-9));
  expect(IrisThinkingBubble.waveLift(.3 + 2 * lag, 2), closeTo(1, 1e-9));
});

testWidgets('both modes render, with and without the pill', (tester) async {
  for (final mode in ThinkingBubbleMode.values) {
    for (final bare in [false, true]) {
      await tester.pumpWidget(themed(Center(child: IrisThinkingBubble(mode: mode, bare: bare))));
      expect(tester.takeException(), isNull, reason: '$mode bare=$bare');
    }
  }
});

testWidgets('the pill is 30 high', (tester) async {
  await tester.pumpWidget(themed(const Center(child: IrisThinkingBubble())));
  expect(tester.getSize(find.byType(IrisThinkingBubble)).height, 30);
});

testWidgets('under reduced motion it schedules nothing', (tester) async {
  await tester.pumpWidget(themed(const Center(child: IrisThinkingBubble())));
  expect(SchedulerBinding.instance.transientCallbackCount, 0);
});

testWidgets('with motion allowed it animates, and stops when removed', (tester) async {
  await tester.pumpWidget(themed(const MediaQuery(
    data: MediaQueryData(),
    child: Center(child: IrisThinkingBubble()),
  )));
  expect(SchedulerBinding.instance.transientCallbackCount, greaterThan(0));
  await tester.pumpWidget(themed(const SizedBox()));
  expect(SchedulerBinding.instance.transientCallbackCount, 0);
});

testWidgets('it says what it means, and is a button only when tappable', (tester) async {
  await tester.pumpWidget(themed(const Center(child: IrisThinkingBubble())));
  expect(find.bySemanticsLabel('Iris is thinking'), findsOneWidget);
  await tester.pumpWidget(themed(const Center(child: IrisThinkingBubble(mode: ThinkingBubbleMode.scan))));
  expect(find.bySemanticsLabel('Iris is using a tool'), findsOneWidget);
  var taps = 0;
  await tester.pumpWidget(themed(Center(child: IrisThinkingBubble(onTap: () => taps++))));
  await tester.tap(find.byType(IrisThinkingBubble));
  expect(taps, 1);
});

test('grey dots stay visible on the pill in every skin', () {
  for (final skin in IrisSkin.values) {
    for (final dark in [true, false]) {
      final p = skin.palette(isDark: dark);
      expect(contrast(p.inkMuted, p.surface), greaterThanOrEqualTo(3.0), reason: '${skin.name} dark=$dark');
    }
  }
});
```

`contrast` is the ratio helper `test/design/contrast_test.dart` already uses; import or copy it the way that file's
neighbours do.

- [ ] **Step 2: Run to see them fail**

Run: `flutter test test/design/iris_thinking_bubble_test.dart`
Expected: FAIL, `iris_thinking_bubble.dart` not found.

- [ ] **Step 3: Implement `IrisThinkingBubble`**

`waveLift`: let `p = (t - dot * 150 / 1300) mod 1`; return `sin(pi * p / .6)` when `p < .6`, else `0`. A dot's offset is
`-4 * lift` px and its opacity `.4 + .6 * lift`. One `AnimationController` per bubble: 1300 ms repeating for wave,
1100 ms repeating in reverse for scan. Start it in `didChangeDependencies` only when `context.reduceMotion` is false, as
`_Caret` in `transcript_view.dart` does. Entry: `SpringBuilder(initial: 0, value: 1, spring: IrisSprings.snappy)` driving
scale `.6 + .4 * v` and opacity `v.clamp(0, 1)`; skipped when `animateIn` is false. Wrap in `RepaintBoundary`.

- [ ] **Step 4: Add `_BubbleShowcase` to the design gallery**: both modes, each with and without the pill, labelled with
`IrisLabel` as `_OrbShowcase` labels its orbs.

- [ ] **Step 5: Run to see them pass**

Run: `flutter test test/design/iris_thinking_bubble_test.dart` then `flutter analyze`
Expected: all pass; no new analyzer issue. (`test/design/gallery_golden_test.dart` will now fail; that is Task 5's.)

- [ ] **Step 6: Commit**

```bash
git add lib/design/components/iris_thinking_bubble.dart lib/features/design_gallery/design_gallery.dart test/design/iris_thinking_bubble_test.dart
git commit -m "feat(design): thinking bubble component"
```

---

### Task 2: When the transcript needs a trailing bubble

**Files:**
- Modify: `lib/features/chat/chat_state.dart` (enum beside `TurnPhase` at line 30; getter beside `running` at line 118)
- Test: `test/features/chat_state_test.dart` (add a group)

**Interfaces:**
- Produces:

```dart
enum PendingMark { none, thinking, working }

// on ChatState
PendingMark get pendingMark;
```

Rule, in this order: last item is a streaming `AssistantTurn` gives `none`; `turn == TurnPhase.thinking` gives
`thinking`; `turn == TurnPhase.working` with no `ToolCall` whose status is `ToolStatus.running` in `items` gives
`working`; anything else `none`.

- [ ] **Step 1: Write the failing tests**

```dart
group('pendingMark', () {
  const user = UserTurn(id: 'u', text: 'hi');
  test('thinking with no live reply needs the bubble', () {
    expect(const ChatState(items: [user], turn: TurnPhase.thinking).pendingMark, PendingMark.thinking);
  });
  test('resuming a running chat with nothing loaded still needs it', () {
    expect(const ChatState(turn: TurnPhase.thinking).pendingMark, PendingMark.thinking);
  });
  test('a live reply carries its own bubble', () {
    const live = AssistantTurn(id: 'a', text: '', streaming: true);
    expect(const ChatState(items: [user, live], turn: TurnPhase.thinking).pendingMark, PendingMark.none);
  });
  test('a running tool card carries the scan bar', () {
    const tool = ToolCall(id: 't', name: 'terminal', status: ToolStatus.running);
    expect(const ChatState(items: [user, tool], turn: TurnPhase.working).pendingMark, PendingMark.none);
  });
  test('working with no running card on screen needs it', () {
    expect(const ChatState(items: [user], turn: TurnPhase.working).pendingMark, PendingMark.working);
  });
  test('idle, writing and waiting never do', () {
    for (final turn in [TurnPhase.idle, TurnPhase.streaming, TurnPhase.waiting]) {
      expect(ChatState(items: const [user], turn: turn).pendingMark, PendingMark.none, reason: turn.name);
    }
  });
});
```

- [ ] **Step 2: Run to see them fail**

Run: `flutter test test/features/chat_state_test.dart`
Expected: FAIL, `PendingMark` undefined.

- [ ] **Step 3: Implement the enum and getter** per the rule above.

- [ ] **Step 4: Run to see them pass**

Run: `flutter test test/features/chat_state_test.dart` then `flutter analyze`
Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git add lib/features/chat/chat_state.dart test/features/chat_state_test.dart
git commit -m "feat(chat): say when the transcript needs a trailing bubble"
```

---

### Task 3: The transcript uses the bubble

**Files:**
- Modify: `lib/features/chat/transcript_view.dart`: `_AssistantBlock` (line 337), `_ThoughtsCard` (line 427, becomes
  `_Thoughts`), `_Caret` colour (line 590), `ToolCard` tile and status colours (lines 930 to 977)
- Test: `test/features/chat_widgets_test.dart`

**Interfaces:**
- Consumes: `IrisThinkingBubble`, `ThinkingBubbleMode` (Task 1); `PendingMark` (Task 2).
- Produces, in `transcript_view.dart`:

```dart
/// "Iris" and a bubble, for the stretch where the agent works and no reply exists yet.
class PendingTurn extends StatelessWidget {
  const PendingTurn(this.mark, {super.key});   // mark is thinking or working
  final PendingMark mark;
}
```

Behaviour to build:

| Live reply state | Under the "Iris" name |
|---|---|
| `live == null` (finished) | text only |
| `live` is `thinking`, or `streaming` with no text | text if any, then wave bubble (`animateIn: false`) |
| `live` is `streaming` with text | text, then the caret in `palette.inkMuted` |
| `live` is `working` or `waiting` | text if any; no bubble, no caret |

- The header row is the name "Iris" alone: no `IrisOrb`, no state word. `PendingTurn` uses the same header (extract a
  private `_IrisName` widget) and a bubble with `animateIn: true`: wave for `thinking`, scan for `working`.
- `_Thoughts(text, bubble)`: always starts closed. When a bubble is showing and the turn has reasoning, the bubble's
  `onTap` toggles it and no link is drawn. Otherwise a `Thought process` line (`type.body` at 12.5, `palette.inkFaint`,
  the existing rotating chevron) toggles it. Open text keeps the existing style (13, height 1.55, italic, `inkMuted`)
  and the existing `AnimatedSize` with its reduced-motion guard; no card, no border.
- `ToolCard`: `ToolStatus.running` tile child is `IrisThinkingBubble(mode: ThinkingBubbleMode.scan, bare: true)`; the
  `running` word is `palette.inkMuted`; the done tick is `palette.inkFaint`. Failed keeps `colorFor(AgentState.failed)`.
- Remove the `iris_orb.dart` import only if nothing else in the file uses it (lines 674 and 729 do, so it stays).

- [ ] **Step 1: Write the failing tests** (replace the test `a live reply with no text yet says it is thinking`; add the
rest)

```dart
Finder bubble = find.byType(IrisThinkingBubble);

testWidgets('a live reply with no text yet shows the bubble, not an orb or a word', (tester) async {
  await tester.pumpWidget(themed(const TranscriptEntry(
    AssistantTurn(id: 'a', text: '', streaming: true), live: AgentState.thinking)));
  expect(bubble, findsOneWidget);
  expect(find.text('thinking'), findsNothing);
  expect(find.byType(IrisOrb), findsNothing);
});

testWidgets('a reply being written shows no bubble', (tester) async {
  await tester.pumpWidget(themed(const TranscriptEntry(
    AssistantTurn(id: 'a', text: 'Hi', streaming: true), live: AgentState.streaming)));
  expect(bubble, findsNothing);
});

testWidgets('thinking again under written text shows the bubble', (tester) async {
  await tester.pumpWidget(themed(const TranscriptEntry(
    AssistantTurn(id: 'a', text: 'Hi', streaming: true), live: AgentState.thinking)));
  expect(find.text('Hi'), findsOneWidget);
  expect(bubble, findsOneWidget);
});

testWidgets('a reply waiting on the person shows neither bubble nor caret', (tester) async {
  await tester.pumpWidget(themed(const TranscriptEntry(
    AssistantTurn(id: 'a', text: 'Hi', streaming: true), live: AgentState.waiting)));
  expect(bubble, findsNothing);
  expect(find.byKey(const ValueKey('reply-caret')), findsNothing);
});

testWidgets('reasoning stays hidden until the bubble is tapped', (tester) async {
  await tester.pumpWidget(themed(const TranscriptEntry(
    AssistantTurn(id: 'a', text: '', reasoning: 'weighing options', streaming: true),
    live: AgentState.thinking)));
  expect(find.text('weighing options'), findsNothing);
  expect(find.text('Thought process'), findsNothing);
  await tester.tap(bubble);
  await tester.pump();
  expect(find.text('weighing options'), findsOneWidget);
});

testWidgets('reasoning that arrives mid-reply offers a closed link', (tester) async {
  await tester.pumpWidget(themed(const TranscriptEntry(
    AssistantTurn(id: 'a', text: 'Hi', reasoning: 'weighing options', streaming: true),
    live: AgentState.streaming)));
  expect(find.text('Thought process'), findsOneWidget);
  expect(find.text('weighing options'), findsNothing);
});

testWidgets('a finished turn opens its thought process on tap', (tester) async {
  await tester.pumpWidget(themed(const TranscriptEntry(
    AssistantTurn(id: 'a', text: 'Done', reasoning: 'weighing options'))));
  expect(find.text('weighing options'), findsNothing);
  await tester.tap(find.text('Thought process'));
  await tester.pump();
  expect(find.text('weighing options'), findsOneWidget);
});

testWidgets('a running tool card scans; a failed one shows its cross', (tester) async {
  await tester.pumpWidget(themed(const ToolCard(
    ToolCall(id: 't', name: 'terminal', status: ToolStatus.running))));
  expect(tester.widget<IrisThinkingBubble>(bubble).mode, ThinkingBubbleMode.scan);
  expect(find.byType(IrisOrb), findsNothing);
  await tester.pumpWidget(themed(const ToolCard(
    ToolCall(id: 't', name: 'terminal', status: ToolStatus.failed))));
  expect(bubble, findsNothing);
  expect(find.byIcon(Icons.close), findsOneWidget);
});

testWidgets('the trailing row is the name and a bubble', (tester) async {
  await tester.pumpWidget(themed(const PendingTurn(PendingMark.working)));
  expect(find.text('Iris'), findsOneWidget);
  expect(tester.widget<IrisThinkingBubble>(bubble).mode, ThinkingBubbleMode.scan);
});
```

Give `_Caret`'s root the key `ValueKey('reply-caret')`.

- [ ] **Step 2: Run to see them fail**

Run: `flutter test test/features/chat_widgets_test.dart`
Expected: the new tests FAIL (no `IrisThinkingBubble` in the tree, `PendingTurn` undefined).

- [ ] **Step 3: Implement** the table and bullets above.

- [ ] **Step 4: Run to see them pass**

Run: `flutter test test/features/chat_widgets_test.dart test/features/failed_card_test.dart test/features/genui_transcript_test.dart` then `flutter analyze`
Expected: all pass. If another existing test asserted the old orb, state word or `Thinking…` title, change that
assertion to the new behaviour and say so in the commit body.

- [ ] **Step 5: Commit**

```bash
git add lib/features/chat/transcript_view.dart test/features/chat_widgets_test.dart
git commit -m "feat(chat): grey thinking bubble in the transcript, reasoning behind a tap"
```

---

### Task 4: The trailing row in the chat screen

**Files:**
- Modify: `lib/features/chat/chat_screen.dart` (the transcript `ListView.separated`, lines 980 to 1050)
- Test: `test/features/chat_screen_test.dart`

**Interfaces:**
- Consumes: `ChatState.pendingMark` (Task 2), `PendingTurn` (Task 3).

- [ ] **Step 1: Write the failing tests**

Follow the setup of the existing tests `sending puts the message in the transcript and submits it` (line 79) and
`a streamed reply appears as it arrives` (line 59), using the same fake backend calls they use.

```dart
testWidgets('after sending, a bubble waits where the reply will be', (tester) async {
  // ...same arrange and send as the line-79 test...
  expect(find.byType(PendingTurn), findsOneWidget);
});

testWidgets('the waiting bubble goes once the reply starts', (tester) async {
  // ...same arrange as the line-59 test, up to the first streamed text...
  expect(find.byType(PendingTurn), findsNothing);
});

testWidgets('a chat resumed mid-run with nothing loaded shows the bubble, not the empty state', (tester) async {
  // Arrange the fake backend to resume as running with no stored messages, the way the fake's own
  // "running" option does; pump the ChatScreen.
  expect(find.byType(PendingTurn), findsOneWidget);
});
```

- [ ] **Step 2: Run to see them fail**

Run: `flutter test test/features/chat_screen_test.dart`
Expected: the three new tests FAIL with `findsOneWidget` finding none (first and third).

- [ ] **Step 3: Implement**

When `state.pendingMark != PendingMark.none`, the reversed list gets one extra child at index 0 (the bottom):
`ReadableColumn(child: SizedBox(width: double.infinity, child: PendingTurn(state.pendingMark)))`. Shift the item index
arithmetic by one for every other child, including the "Show earlier messages" row and the voice-call dividers. The
empty-state branch above the list (line 980) is taken only when `items.isEmpty` and `pendingMark` is `none`.

- [ ] **Step 4: Run to see them pass**

Run: `flutter test test/features/chat_screen_test.dart` then `flutter analyze`
Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git add lib/features/chat/chat_screen.dart test/features/chat_screen_test.dart
git commit -m "feat(chat): trailing bubble while the agent works and no reply exists"
```

---

### Task 5: Design note, goldens, whole suite

**Files:**
- Modify: `docs/design-language.md` (lines 16 to 19)
- Modify: golden images under `test/**/goldens/` that this change explains

- [ ] **Step 1: Amend the design language.** Replace the sentence "The orb (`lib/design/components/iris_orb.dart`) is the
only element allowed continuous motion." with: "The orb (`lib/design/components/iris_orb.dart`) is the only element
allowed continuous motion, with one exception: inside the transcript that role belongs to the thinking bubble
(`lib/design/components/iris_thinking_bubble.dart`), which is grey so the conversation stays quiet." Leave the rest of
the paragraph.

- [ ] **Step 2: Run the whole suite**

Run: `flutter test --exclude-tags live`
Expected: failures only in golden tests whose screens include the design gallery or a transcript. Any other failure is
a bug in Tasks 1 to 4: fix it there before going on. (If the project excludes live tests another way, use the command
the Phase 9 progress log's most recent `Verified:` line used.)

- [ ] **Step 3: Regenerate the explained goldens.** For each failing golden test file, open its `failures/*_isolatedDiff.png`,
confirm the diff is only the bubble, the missing orb or the greyed tool card, then run
`flutter test --update-goldens <that test file>`. Do not add new golden files. Delete the `failures/` images the run
created.

- [ ] **Step 4: Run the suite again**

Run: `flutter test --exclude-tags live` then `flutter analyze`
Expected: all pass; no new analyzer issue.

- [ ] **Step 5: Commit**

```bash
git add docs/design-language.md <each regenerated golden by name>
git commit -m "docs(design): the bubble carries motion in the transcript; regenerate goldens"
```

---

### Task 6: Device pass (needs the user)

- [ ] **Step 1:** Build and install a release APK on the user's phone or the Pixel 9 emulator (the debug APK is over
200 MB; the emulator's storage is nearly full).
- [ ] **Step 2:** With the user, on a real chat against their server, check and record each as pass or fail in the
progress log:
  1. Send a message: the bubble pops in under "Iris" within a moment and waves.
  2. A turn that calls a tool: the tool card shows the scanning bar; no amber orb.
  3. The reply starts: the bubble goes, grey caret follows the text.
  4. A model with visible reasoning: nothing opens by itself; tapping the bubble shows it; afterwards "Thought process"
     toggles it.
  5. Light mode and one non-default skin: the bubble is visible.
  6. System reduced motion on: three still dots, nothing moves.
  7. An approval mid-turn: the needs-you card still has its colour.
- [ ] **Step 3:** Fix anything that fails with a test first, then commit.

### Task 7: Final review and PR

- [ ] **Step 1:** Read the whole branch diff against `main` and against the spec, section by section. Fix gaps.
- [ ] **Step 2:** `flutter test --exclude-tags live` and `flutter analyze` once more.
- [ ] **Step 3:** Ask the user whether to push and open the PR. Do neither until they say so.

## Segments and models

| Segment | Tasks | Model | Why |
|---|---|---|---|
| B1 | 1 to 4 | **Sonnet** | Test-first widget and state work with every value pinned here |
| B2 | 5 | **Haiku** | One doc sentence and golden regeneration: mechanical |
| B3 | 6 | **Sonnet** | Device pass with the user |
| B4 | 7 | **Opus** | Whole-branch review against the spec, then the PR |
