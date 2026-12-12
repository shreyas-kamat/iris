# Redesign Home (10.3) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task,
> inline. Do not spawn subagents (the user's global rule). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Give home the approved glass look and motion: glass chat cards with the lit edge, a hero with one grey line,
a top bar that frosts as the list passes under it, search in the bar, a frosted composer, the launch sequence, and the
card-to-chat open with Step back.

**Architecture:** Home stays `ConversationListScreen` (`lib/features/chat/conversation_list_screen.dart`) and composes the 10.2
pieces (`IrisCard`, `IrisGlassBox`, `IrisSegmented`, `IrisSettingsGroup`/`IrisSettingsRow`, `IrisCircleButton`,
`IrisPageRoute`). Two shared pieces grow one option each: `IrisScaffold.overlayHeader` (the header floats over the
body so the list can pass under it) and `IrisPageRoute.origin` (a page that grows out of a card and steps back into
the page). The launch sequence is one controller in home's state, staged by interval, like `IrisPage`'s rising list.

**Tech Stack:** Flutter (existing), no new packages. Tests with `flutter_test` and `themed()` in `test/support/harness.dart`
(`motion: true` turns animations on); the home harness is `home(...)` in
`test/features/conversation_list_screen_test.dart`.

**Spec:** `docs/superpowers/specs/2026-12-11-iris-redesign-design.md`, sections Home (with "Approved in mockups"),
Surfaces, Lettering, Colour, Motion. Reference mockup: `.superpowers/brainstorm/60217-1797016473/content/home-v3.html`
(local, approved 2026-12-12).

**Run book:** `docs/superpowers/plans/2026-11-17-next-phases-run.md` (Phase 10.3). Branch `feat/redesign-home`.

## Global Constraints

- No new package in `pubspec.yaml`.
- The orb is untouched: `iris_orb.dart` does not change and home's orb keeps size 84.
- Side margin 16; cards 12 apart; section label 13 medium grey, 24 above and 10 below; card padding 20 across, 16 down;
  card radius 28.
- Type on home: Instrument Serif italic only for the greeting (size 34); Geist 400/500 only, sizes 16 (card titles, the
  profile name is 15), 13 (secondary lines, labels), 12 (state words, "Profile"). **No mono on home.**
- Colour: grey by default. State colour only on a running card's lit edge and word, and on the link line when the link
  is in trouble (any phase but `live`, `connecting` and `idle`). The send circle is `palette.ink` with `palette.inkInverse`
  on it. Nothing on home uses `palette.accent` (the orb draws its own).
- Running states: `working` -> "Working", `AgentState.working` (amber); `waiting` -> "Needs you", `AgentState.waiting`;
  `starting` -> "Starting", `AgentState.loading` (blue). `liveChatsProvider` keeps only replying chats, so "Starting" is
  drawn only if the provider ever passes it; the provider is not changed here (it also guards delete).
- Motion values (from the mockup): launch items rise 26 px (hero greeting 14 px) on the Calm move curve
  (`IrisPageRoute.calmCurve`, 550 ms) with opacity over 450 ms, item *i* starting at 120 + 45 x *i* ms; the orb scales
  from .4 and fades in over 350 ms on the pop spring starting at 40 ms; the home layer fades in from 0. Card open: 550 ms
  on the move curve, the chat clipped from the card's rect and radius 28 to the full screen and radius 0, its content
  fading in over the first 300 ms; home scales to .94, blurs (sigma 3) and darkens to brightness .85. Step back: the chat
  moves down 40 px and scales to .96 over 550 ms and fades over 450 ms; home returns to 1 and un-blurs.
- Reduced motion: no launch, the card open and Step back are cuts (as `IrisPageRoute` already does), the lit edge holds
  still, no ticker runs.
- Commits under the user's name only: no `Co-Authored-By` trailer, no session line. Add files by name; never
  `git add -A`; never commit `android/gradle.properties`, `store/screenshots/`, `.impeccable/` or `windows/flutter/`.
- After each task: `flutter analyze` reports **No issues found** (CI fails on infos).
- Goldens are regenerated only in Task 10. Golden failures in Tasks 1 to 9 are expected and not fixed there.

## Not in this plan

The chat screen's own header, bubbles and composer (10.4: until then the chat that grows out of a card is today's chat
screen). The Usage section page (10.5): the usage rows leave home here and sit at the top of today's usage settings
screen until 10.5 builds the page. The archived screen's own look (10.6), although its rows become cards here because
it shares `ConversationRow`. The Scheduled and Tasks tabs' contents (10.6).

## Review Focus

1. **200% text in the floating top bar**: the bar grows taller; the first card must still start below it, not under it.
   Test in Task 5.
2. **Coming back from a chat must not replay the launch**, nor must a refresh, a profile switch or a tab change. Only
   the screen's first build plays it. Test in Task 8.
3. **The card is gone when the chat closes** (it was archived or deleted from the chat's menu, or the list refreshed and
   scrolled): Step back still plays from the rect the route kept, and nothing throws. A chat opened from a
   notification (no card) still slides in as before. Tests in Task 9.
4. **System back while search is open** closes search and restores the list; it does not leave home. Test in Task 6.
5. **The offline line** ("Offline · saved ...") still shows under the floating bar, and the list starts below it. Test
   in Task 5.

---

### Task 1: System bars edge to edge

**Files:**
- Modify: `lib/app/iris_app.dart` (the `SystemChrome.setSystemUIOverlayStyle` call), `lib/main.dart` (before `runApp`)
- Test: `test/app/system_bars_test.dart` (create)

**Interfaces:**
- Produces: `SystemUiOverlayStyle irisSystemBars({required bool dark})` in `iris_app.dart`.

- [ ] **Step 1: Write the failing test**

```dart
test('both bars are transparent and their icons follow the theme', () {
  for (final dark in [true, false]) {
    final style = irisSystemBars(dark: dark);
    expect(style.statusBarColor, const Color(0x00000000));
    expect(style.systemNavigationBarColor, const Color(0x00000000));
    expect(style.systemNavigationBarDividerColor, const Color(0x00000000));
    expect(style.systemNavigationBarContrastEnforced, isFalse);
    expect(style.systemStatusBarContrastEnforced, isFalse);
    final icons = dark ? Brightness.light : Brightness.dark;
    expect(style.statusBarIconBrightness, icons);
    expect(style.systemNavigationBarIconBrightness, icons);
    expect(style.statusBarBrightness, dark ? Brightness.dark : Brightness.light);
  }
});
```

- [ ] **Step 2:** `flutter test test/app/system_bars_test.dart` - Expected: FAIL (`irisSystemBars` undefined).
- [ ] **Step 3:** Add `irisSystemBars` and call it from `IrisApp` in place of the inline style. In `main.dart`, call
  `SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge)` after `WidgetsFlutterBinding.ensureInitialized()`
  (the grey status scrim and black navigation bar on Android 14 come from not being edge to edge). The contrast flags
  off are what stop Android drawing its own scrim.
- [ ] **Step 4:** Run the test - PASS. `flutter analyze` - No issues found.
- [ ] **Step 5: Commit** `fix(app): transparent system bars, edge to edge`

### Task 2: The chat card

**Files:**
- Modify: `lib/features/chat/conversation_row.dart` (`ConversationRow`), `lib/design/components/primitives.dart` (`IrisCard`)
- Test: `test/features/conversation_card_test.dart` (create)

**Interfaces:**
- Produces: `({String word, AgentState state})? liveWordOf(LiveStatus status)` in `conversation_row.dart`;
  `IrisCard.bright` (`bool`, default false, passed to `IrisGlassBox.bright`). `ConversationRow` keeps its constructor.

- [ ] **Step 1: Write the failing tests**

```dart
test('running states have a word and a state colour', () {
  LiveStatus s(String status) => LiveStatus(runtimeId: 'r', storedId: 's', status: status);
  expect(liveWordOf(s('working')), (word: 'Working', state: AgentState.working));
  expect(liveWordOf(s('waiting')), (word: 'Needs you', state: AgentState.waiting));
  expect(liveWordOf(s('starting')), (word: 'Starting', state: AgentState.loading));
  expect(liveWordOf(s('idle')), isNull);
});

testWidgets('a card is glass with a title, a grey line and a chevron, and no orb', ...);
  // pump themed(ConversationRow(title: 'Fix the build', subtitle: '2h ago · telegram'))
  // expect one IrisCard; find.byType(IrisOrb) findsNothing; Icons.chevron_right found
  // title style fontSize 16, w500; subtitle fontSize 13, colour palette.inkMuted, family not mono

testWidgets('a running card lights its edge and says Working before the chevron', ...);
  // live: LiveStatus(status: 'working'): IrisCard.live == AgentState.working;
  // find.text('Working') colour == palette.colorFor(AgentState.working), fontSize 12;
  // getTopLeft(Working).dx < getTopLeft(chevron).dx
  // semantics label 'Fix the build, Working'

testWidgets('a pinned card shows a pin instead of the chevron', ...);

testWidgets('a held card grows to 101.5% with a brighter edge', ...);
  // lifted: true -> the AnimatedScale scale is 1.015 and IrisCard.bright is true

testWidgets('a long title stays on one line at 200% text', ...);
  // MediaQuery textScaler 2.0, width 320: no overflow exception; title Text maxLines 1
```

- [ ] **Step 2:** `flutter test test/features/conversation_card_test.dart` - Expected: FAIL.
- [ ] **Step 3:** Add `IrisCard.bright`. Rebuild `ConversationRow.build`: `IrisPressable(scale: .965)` around an
  `AnimatedScale(1.015 when lifted)` around `IrisCard(live: liveWordOf(live)?.state, bright: lifted)` (default padding is
  already 20 by 16) holding a row: title (16, w500, ink, one line) over the subtitle (`type.caption`, 13, inkMuted, one
  line); then the state word (`type.labelSmall`, 12 w500, `colorFor(state)`) and 8 px; then `trailing` or the pin
  (`Icons.push_pin_outlined`, 16, inkMuted) or the chevron (`Icons.chevron_right`, 18, inkMuted). Drop the orb tile, the
  `IrisChip` and the mono subtitle. Semantics label is the title, plus ", <word>" when running. `Leaving` is unchanged.
- [ ] **Step 4:** Run the new test, then `flutter test test/features` - new tests pass; the only other failures are the home
  tests Task 3 rewrites ("12 messages", "Live", "Replying") and goldens.
- [ ] **Step 5: Commit** `feat(home): chat cards in glass with the lit edge`

### Task 3: The list: sections, Archived, loading, empty, usage leaves home

**Files:**
- Modify: `lib/features/chat/conversation_list_screen.dart` (`_ConversationList`, the build's `top:` list),
  `lib/features/settings/usage_settings_screen.dart`, `lib/features/settings/settings_screen.dart` (the "Home" group)
- Test: `test/features/conversation_list_screen_test.dart`, `test/features/usage_strip_test.dart`

**Interfaces:**
- Consumes: `ConversationRow` (Task 2), `IrisSettingsGroup`/`IrisSettingsRow(icon:)`, `IrisCard`, `IrisSkeleton`.

- [ ] **Step 1: Rewrite and add the failing tests**

```dart
// 'lists conversations with when and where they started': expect '3h ago · telegram' (no message count).
testWidgets('a running chat stays in its section, lit, with no Live section', ...);
  // liveChatsProvider: stored-1 working -> find.text('Live') nothing; find.text('Recent') one;
  // find.text('Working') one; 'Weekly planning' still listed once under Recent.
testWidgets('sections are 24 below what is above and cards 12 apart', ...);
  // two chats: getTopLeft(second card).dy - getBottomLeft(first card).dy == 12;
  // getTopLeft(first card).dy - getBottomLeft(find.text('Recent')).dy == 10
testWidgets('Archived is a glass row with an icon tile', ...);
  // find.widgetWithText(IrisSettingsRow, 'Archived') one; tap opens ArchivedScreen (existing test keeps passing)
testWidgets('loading shows glass cards with grey bars', ...);
  // conversationsProvider never completes -> find.byType(IrisCard) findsNWidgets(4); IrisSkeleton inside each
testWidgets('empty and failed lists are a glass card', ...);
  // 'No conversations yet' inside an IrisCard; the failure's 'Try again' inside an IrisCard
// 'the usage strip sits under the hero ...' moves to usage_strip_test.dart:
testWidgets('home has no usage rows; the usage settings screen shows them first', ...);
```

- [ ] **Step 2:** Run both test files - Expected: the new and rewritten tests FAIL.
- [ ] **Step 3:** In `_ConversationList._rows`: drop `liveRows` and the "Live" section (a running chat stays in Pinned or
  Recent; `live` is still passed to each card). `_section` label: `IrisLabel` with padding 24 above, 10 below
  (the first section after the hero or tabs keeps 24); cards `EdgeInsets.fromLTRB(16, 0, 16, 12)`. `_subtitle` loses the
  message count. Archived: `IrisSettingsGroup(children: [IrisSettingsRow(label: 'Archived', icon: Icons.archive_outlined, onTap: onArchived)])`
  24 below the last card. `_placeholder`: four `IrisCard`s 12 apart, each two `IrisSkeleton`s (title 16 high,
  60% wide; line 12 high, 35% wide, 8 apart); the error and the empty state are an `IrisEmptyState` inside an `IrisCard`.
  "Show more" stays as it is. Remove `UsageStrip` from home's `top:` and add it as the first child of
  `UsageSettingsScreen`; rename the settings row from "Usage on home" to "Usage" and its group from "Home" to "Usage"
  (10.5 rebuilds this page; the words must not say "on home" meanwhile).
- [ ] **Step 4:** Run both files and `flutter test test/features` - only goldens fail. `flutter analyze` clean.
- [ ] **Step 5: Commit** `feat(home): Pinned and Recent cards; usage leaves home`

### Task 4: Hero and top bar

**Files:**
- Modify: `conversation_list_screen.dart` (`_Hero`, `_HomeBar`, `_ProfilePill`, `_CompactLink`),
  `lib/design/components/controls.dart` (`IrisCircleButton`)
- Test: `test/features/conversation_list_screen_test.dart`, `test/design/controls_glass_test.dart`

**Interfaces:**
- Produces: `IrisCircleButton.diameter` (`double`, default 40). `_HomeBar.onSearch` (`VoidCallback?`; null hides the button).
  `String homeLinkLine({required bool live, required String headline, required String host})` (top level, for tests).

- [ ] **Step 1: Write the failing tests**

```dart
test('the hero line says ready and the host when live, else the link', () {
  expect(homeLinkLine(live: true, headline: 'Connected', host: 'h.example'), 'Iris is ready · h.example');
  expect(homeLinkLine(live: false, headline: 'Reconnecting', host: 'h.example'), 'Reconnecting · h.example');
  expect(homeLinkLine(live: true, headline: 'Connected', host: ''), 'Iris is ready');
});
// 'the header names the server and the link' now expects 'Iris is ready · h.example' (one line, grey, no conversation count)
testWidgets('the hero has the orb, the serif greeting at 34 and no mono', ...);
  // IrisOrb size 84; greeting Text fontSize 34 family IrisFonts.serif; no Text under the hero uses IrisFonts.mono
testWidgets('the top bar has search and settings at 44, and a grey Demo chip in demo', ...);
  // tester.getSize(find.bySemanticsLabel('Search')) == Size(44, 44) (and Settings);
  // demoModeProvider true -> find.text('Demo') colour is palette.inkMuted (not a state colour)
testWidgets('the profile pill reads Profile over the name, and a chevron only with several', ...);
  // 'Profile' fontSize 12; name fontSize 15 w500; avatar fill is not accentQuiet
testWidgets('a link in trouble colours its word; connecting does not', ...);
  // LinkPhase.retrying -> the hero line's colour == colorFor(linkState); LinkPhase.connecting -> inkMuted
```

- [ ] **Step 2:** Run - FAIL.
- [ ] **Step 3:** `IrisCircleButton` takes `diameter`. `_Hero`: `Row(orb 84, 16, Column(greeting serif 34, 4, link line))`; padding
  16 across, 16 above, 24 below; the link line is one `Text` (`type.caption`, 13, inkMuted; colorFor(linkState) when in
  trouble) inside the existing `IrisPressable` that opens `LinkStatusScreen`. Drop `total`, the "N replying" count and
  the gateway dot. `_ProfilePill`: an `IrisGlassBox` pill (radius full, padding 6/6/14/6), a 32 grey initial avatar
  (`glass.brightFill` circle, initial 13 w500 ink), "Profile" 12 inkMuted over the name 15 w500, the chevron when tappable.
  Demo chip: a small `IrisGlassBox` pill with "Demo" 12 w500 inkMuted. Right side: search then settings, both
  `IrisCircleButton(diameter: 44)`, 8 apart; search only on the Sessions tab. `_CompactLink`: a 6 px dot and the
  headline, both inkMuted unless the link is in trouble.
- [ ] **Step 4:** Run - PASS. `flutter test test/features test/design --exclude-tags live` - only goldens fail.
- [ ] **Step 5: Commit** `feat(home): glass top bar and a quiet hero`

### Task 5: The list passes under a frosted top bar

**Files:**
- Modify: `lib/design/platform/iris_scaffold.dart`, `conversation_list_screen.dart` (build, `_HomeBar`, `_onScroll`)
- Test: `test/design/scaffold_ground_test.dart`, `conversation_list_screen_test.dart`

**Interfaces:**
- Produces: `IrisScaffold.overlayHeader` (`bool`, default false). When true the header and the offline line are drawn in a
  `Stack` over a full-height body; the header still takes the status-bar inset itself, and the body's `MediaQuery`
  top padding is left at the status-bar inset (the body adds the header's height itself).

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('an overlay header floats over a body that fills the screen', ...);
  // IrisScaffold(overlayHeader: true, header: SizedBox(height: 60), body: ColoredBox(key: k))
  // tester.getTopLeft(find.byKey(k)).dy == 0
testWidgets('the bar is clear at rest and frosted with a hairline once the hero is under it', ...);
  // at rest: no BackdropFilter in _HomeBar; drag the list up by 300: one BackdropFilter under the bar,
  // and the compact link shows (the existing fold-in tests keep passing)
testWidgets('at 200% text the first card starts below the bar', ...);
  // textScaler 2.0, hero scrolled away (drag 400): getTopLeft(first card).dy >= getBottomLeft(bar).dy when the
  // list is scrolled back to 0; and at offset 0 the hero's top is below the bar's bottom
testWidgets('offline, the offline line shows under the bar and the hero below it', ...);
  // themed(offline: true): find.byType(OfflineLine) one; its top == bar bottom; hero top >= line bottom
```

- [ ] **Step 2:** Run - FAIL.
- [ ] **Step 3:** `IrisScaffold`: with `overlayHeader`, `Stack(children: [body (not top-padded), Positioned(top/left/right: 0, child: Column(header with the safe-area top padding, OfflineLine))])`;
  footer and back handling unchanged. Home: `overlayHeader: true`; a `GlobalKey` on the bar's `Positioned` column and a
  `ValueNotifier<double> _barExtent` set after each layout (post-frame, only when it changed; first estimate
  `safeArea.top + 60`); the Sessions `ListView` takes `padding.top = _barExtent` (via `ValueListenableBuilder`); with
  tabs, the hero-and-tabs column starts below `_barExtent`. `_HomeBar`: when `collapse > 0`, a full-width
  `BackdropFilter` (sigma `glass.blur`) under the bar's row, filled with the page's top colour at 55% x collapse and a
  hairline (`glass.border`) whose alpha follows collapse; at 0 no `BackdropFilter` is built. The snap and fold-in
  logic stay as they are.
- [ ] **Step 4:** Run - PASS, including the existing "the bar folds in the hero" group. `flutter analyze` clean.
- [ ] **Step 5: Commit** `feat(home): the list passes under a frosted top bar`

### Task 6: Search in the top bar

**Files:**
- Modify: `conversation_list_screen.dart` (state: `_searchOpen`; `_HomeBar`; `_rows`),
  `lib/features/chat/conversation_search.dart` (`SearchField`, `SearchHitRow`, `RecentSearchChips`)
- Test: `conversation_list_screen_test.dart` (search groups), `cross_profile_search_test.dart`, `home_tabs_test.dart`

**Interfaces:**
- Produces: `SearchField.onCancel` (`VoidCallback`, required); the test helper
  `Future<void> openSearch(WidgetTester t)` (taps `find.bySemanticsLabel('Search')` and settles), added to
  `test/support/harness.dart` and used by every search test.

- [ ] **Step 1: Update and add the failing tests**

```dart
// Every existing search test calls openSearch(tester) before entering text.
testWidgets('the search button swaps the bar for a field and Cancel', ...);
  // before: no 'Search conversations' field; after openSearch: field focused, find.text('Cancel') one,
  // the profile pill and settings button are gone, the hero and sections are gone
testWidgets('Cancel clears the query, closes search and brings the list back', ...);
  // enter 'plan', tap Cancel: field gone, 'Recent' back, searchScopeProvider back to SearchScope.here
testWidgets('system back closes search before it leaves home', ...);
  // openSearch; await tester.binding.handlePopRoute(); search closed, ConversationListScreen still shown
testWidgets('recent searches are glass chips and Clear is grey', ...);
  // chips are IrisGlassBox; find.text('Clear') colour == palette.inkMuted
testWidgets('hits are cards and the match is underlined, not coloured', ...);
  // SearchHitRow inside an IrisCard; the matched TextSpan has decoration underline and colour == the line's colour
// home_tabs_test 'search belongs to Sessions only': the Search button is absent on Scheduled and Tasks.
```

- [ ] **Step 2:** Run - FAIL.
- [ ] **Step 3:** The search button sets `_searchOpen` and focuses the field. While open, `_HomeBar` draws, in place of its
  row, a frosted `SearchField` (an `IrisGlassBox(frosted: true)` pill, 44 high: search icon, the field, a clear button
  when there is text) and a "Cancel" text button (15, ink); the list shows only the scope bar (several profiles), the
  recent chips or the results, starting below the bar. Cancel and system back (a `PopScope` with `canPop: !_searchOpen`)
  clear the query, unfocus, put the scope back and close search. Focus loss alone no longer closes anything. Recent
  chips: `IrisGlassBox` pills, 40 high, text 15 ink; "Clear" 13 inkMuted. `SearchHitRow`: inside an `IrisCard` like
  the chat card; the match underlined in the same colour as its text; no accent anywhere. Remove the old in-list field
  and `searchFieldExtent` if nothing else uses it.
- [ ] **Step 4:** Run the three files - PASS. `flutter analyze` clean.
- [ ] **Step 5: Commit** `feat(home): search opens in the top bar`

### Task 7: The frosted composer

**Files:**
- Modify: `conversation_list_screen.dart` (`_NewChatBar`, `_barClearance`)
- Test: `conversation_list_screen_test.dart`, `home_tabs_test.dart` (the Ask bar tests keep passing)

- [ ] **Step 1: Write the failing test**

```dart
testWidgets('the composer is a frosted pill with a near-white send circle', ...);
  // the bar: IrisGlassBox(frosted: true), height 56, left 16 and right 16 from the screen edges,
  // its bottom 22 above the bottom inset; a 40x40 circle filled palette.ink; the plus and the
  // prompt 'Ask Iris anything…' are inkMuted; semantics 'New conversation' once; disabled -> opacity .5
testWidgets('the last card scrolls clear of the composer', ...);
  // 12 chats, scroll to the end: getBottomLeft(Archived row).dy <= getTopLeft(composer).dy - 12
```

- [ ] **Step 2:** Run - FAIL.
- [ ] **Step 3:** `_NewChatBar`: no gradient; `Padding(16, 0, 16, 22 + safeArea.bottom)` around an
  `IrisPressable(scale: .97)` `IrisGlassBox(frosted: true, radius full)`, 56 high: 16 in, `Icons.add` 20 inkMuted, 12, the
  prompt (15, inkMuted), then a 40 circle of `palette.ink` holding `SendGlyph(SendKind.send, color: palette.inkInverse, size: 20)`,
  8 from the right edge. `_barClearance` = 56 + 22 + 24 (the safe-area bottom is added where it is used).
- [ ] **Step 4:** Run - PASS. `flutter analyze` clean.
- [ ] **Step 5: Commit** `feat(home): frosted composer`

### Task 8: The launch sequence

**Files:**
- Create: `lib/features/home/home_entrance.dart`
- Modify: `conversation_list_screen.dart`
- Test: `test/features/home_entrance_test.dart` (create)

**Interfaces:**
- Produces: `class HomeEntrance extends StatefulWidget { HomeEntrance({required Widget child}) }` that owns one
  `AnimationController` (duration 120 + 45 x 7 + 550 ms) started on first build unless animations are disabled;
  `static Animation<double> slot(BuildContext context, int index)` (an `Interval` from (120 + 45 x index) ms for 550 ms on
  `IrisPageRoute.calmCurve`; `kAlwaysCompleteAnimation` when there is no running entrance);
  `class EntranceRise extends StatelessWidget { EntranceRise({required int index, double distance = 26, required Widget child}) }`
  (translate by distance x (1 - t), opacity over the first 450/550 of its slot); `class EntranceOrb` (scale .4 -> 1 and
  fade, 350 ms from 40 ms, on the pop spring as a curve). Slots: 0 hero greeting (distance 14), 1 top bar, 2 tabs or the
  first section label, 3 to 6 the first four cards, 7 the composer. Cards past the fourth are not staged.

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('home rises in on first build', ...);
  // themed(motion: true): at pump(0) the composer's opacity < .05 and its offset 26 down; the orb's scale .4;
  // after pump(1100 ms) all at rest (opacity 1, offset 0, scale 1)
testWidgets('the items start 45 ms apart', ...);
  // at 120 + 45*3 + 100 ms, slot 3 has moved and slot 5 has not
testWidgets('under reduced motion nothing animates and no ticker runs', ...);
  // themed(): everything at rest at pump(0); tester.binding.hasScheduledFrame is false after one pump
testWidgets('coming back from a chat, a refresh and a tab change do not replay it', ...);
  // motion: true; settle; open a chat and pop it; invalidate conversationsProvider; switch tab and back:
  // after each, at pump(0) the composer's opacity is 1
```

- [ ] **Step 2:** Run - FAIL.
- [ ] **Step 3:** Implement `home_entrance.dart` (an `InheritedWidget` carries the controller; the state is created once
  per `ConversationListScreen` element, so rebuilds never restart it). Wrap home's scaffold in `HomeEntrance` and a
  `FadeTransition` over slot 0's first 300 ms for the whole layer; wrap the orb in `EntranceOrb` and the other items
  in `EntranceRise` with the slots above. Each item builds through `AnimatedBuilder` on its own animation; nothing
  else rebuilds per frame.
- [ ] **Step 4:** Run - PASS; `flutter test test/features` - only goldens fail. `flutter analyze` clean.
- [ ] **Step 5: Commit** `feat(home): launch sequence`

### Task 9: The card grows into the chat; Step back

**Files:**
- Modify: `lib/design/platform/platform_feel.dart` (`IrisPageRoute`), `lib/features/chat/chat_route.dart` (`chatRoute`),
  `conversation_list_screen.dart` (`_open`, `_section`, the home layer)
- Test: `test/design/page_route_test.dart`, `conversation_list_screen_test.dart`

**Interfaces:**
- Produces: `IrisPageRoute({required builder, RouteSettings? settings, IrisRouteOrigin? origin})`;
  `final class IrisRouteOrigin { const IrisRouteOrigin(this.rect, {this.radius = 28}); final Rect rect; final double radius; }`;
  `chatRoute(..., IrisRouteOrigin? origin)`. Home wraps its layer in `HomeBehind(route: Animation<double>?)` (private
  is fine) that scales to .94, blurs and dims while the route that home pushed is opening.

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('a page with an origin grows out of that rect', ...);
  // push IrisPageRoute(origin: IrisRouteOrigin(Rect.fromLTWH(16, 300, 358, 72)));
  // at pump(0) the page's ClipRRect clip == that rect, radius 28; at 550 ms the full screen, radius 0;
  // no SlideTransition moves it
testWidgets('popping it steps back: down 40, .96, fading', ...);
  // pop; at ~275 ms the page's transform has dy in (0, 40) and scale in (.96, 1), opacity < 1; at 550 ms gone
testWidgets('the edge swipe still takes it back', ...);
  // the existing long-edge-drag test, with an origin
testWidgets('under reduced motion it cuts both ways', ...);
testWidgets('home shrinks and blurs behind a chat opened from a card, and returns', ...);
  // tap a card; at 550 ms the home layer's Transform scale == .94 and an ImageFiltered is present;
  // pop; after 600 ms scale 1 and no ImageFiltered
testWidgets('a card archived from the chat menu still steps back cleanly', ...);
  // open card, archive via the chat's menu hook, pop: no exception; the card is gone from the list
testWidgets('a chat opened from a notification slides in as before', ...);
  // chatRoute without origin: the SlideTransition path (the existing push_router test keeps passing)
```

- [ ] **Step 2:** Run - FAIL.
- [ ] **Step 3:** In `IrisPageRoute.buildTransitions`, when `origin` is set and animations are on: while the route is
  pushing (`animation.status` forward or completed and no gesture), clip the page with a `ClipRRect` whose rect lerps
  from `origin.rect` to the full screen and radius from `origin.radius` to 0 on `calmCurve`, and fade its content in
  over the first 300 ms; no dim, no slide. While popping or following a swipe, Step back: translate (0, 40 x (1 - t)),
  scale .96 + .04 x t, opacity on the last 450/550 of t. Keep `_EdgeSwipeBack` around the child in both. The route
  keeps the `Rect`, never the card's widget or context. Home: in `_section` give each card a `Builder`; its tap
  reads `box.localToGlobal(Offset.zero) & box.size` and passes it to `_open(..., origin:)`. `_open` keeps the pushed
  route's `animation` in state; the home layer reads it: scale `1 - .06 x t`, `ImageFiltered` (sigma 3 x t) and a black
  overlay at .15 x t, built only while `t > 0` so a resting home pays nothing. Search hits and the composer's new chat
  open with no origin (slide, as now).
- [ ] **Step 4:** Run both files, then `flutter test --exclude-tags live` - only goldens fail. `flutter analyze` clean.
- [ ] **Step 5: Commit** `feat(home): a card grows into its chat; Step back`

### Task 10: Goldens, gallery, design language

**Files:**
- Modify: `test/design/screens_golden_test.dart` (home cases: rename `home_pinned_live` to `home_pinned_running` and
  `home_usage_search` to `home_search`, the search one opening search first), `test/design/welcome_demo_golden_test.dart`,
  `lib/features/design_gallery/` (a "Home" entry: a resting, a running and a held chat card), `docs/design-language.md`
  (home's launch, open and Step back in the motion list; "Live" section gone)
- [ ] Run `flutter test --exclude-tags live` and note every failing golden.
- [ ] `flutter test --update-goldens` on those files; open each changed home golden and check it against `home-v3.html`
  (glass cards, no Live section, no mono, the grey line, the frosted composer). Delete the renamed goldens' old PNGs.
- [ ] `flutter test --exclude-tags live` - all pass; `flutter analyze` - No issues found.
- [ ] **Commit** `test(home): goldens, gallery and design language for the new home`

### Task 11: Device pass

With the user, on the Moto G45 (release APK; see FD5's journal for installing over the debug-signed build), and the
Pixel 9 emulator if the phone is not to hand. Record pass or fail for each in the log:

- [ ] Cold launch: the sequence plays once, smoothly; returning from a chat does not replay it.
- [ ] Scroll a long list: no frame over 17.5 ms (`adb shell dumpsys SurfaceFlinger --latency`), with one running chat (lit
  edge breathing) on screen. This is FD6's open question about the lit edge's repaint cost.
- [ ] Card to chat and Step back, by the back button, system back and (on gesture navigation, if possible) the edge:
  no frame over 17.5 ms during the home blur; if it drops frames, take the blur out (scale and dim stay) and note it.
- [ ] The top bar frosts as the hero passes under it; search opens and cancels in the bar.
- [ ] Light and dark; the status and navigation bars transparent with the right icons in both.
- [ ] Reduced motion (animation scales 0): no launch, cuts on open and back, the lit edge still.
- [ ] Restore the phone's settings afterwards.

### Task 12: Review and PR

- [ ] Read the whole branch diff against `feat/redesign-foundation` with the spec's Home section and this plan's Global
  Constraints beside it. Fix gaps.
- [ ] `flutter test --exclude-tags live` and `flutter analyze` once more.
- [ ] Ask the user whether to push and open the PR. Do neither until they say so.

## Segments and models

| Segment | Tasks | Model | Why |
|---|---|---|---|
| HM1 | 1 to 4 | **Sonnet** | System bars, card, list and hero: restyling with every value pinned here |
| HM2 | 5 to 7 | **Sonnet** | The overlaid bar, search in the bar, the composer |
| HM3 | 8 and 9 | **Opus** | The launch sequence and the card-to-chat route: motion that is easy to get subtly wrong (run book: Opus for the card-to-chat open) |
| HM4 | 10 | **Haiku** | Goldens, gallery entry, design-language lines |
| HM5 | 11 | **Sonnet** | Device pass with the user |
| HM6 | 12 | **Opus** | Whole-branch review, then the PR |
