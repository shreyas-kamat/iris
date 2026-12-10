# Redesign Foundation (10.2) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task,
> inline. Do not spawn subagents (the user's global rule). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Give Iris the redesign's foundation: Calm springs, the Graphite skin, glass tokens, the two-face type rule,
and the shared components (glass box, card with lit edge, settings group and section row, segmented control, switch,
buttons, sheet, page route, page scaffold), so every later 10.x subphase only composes them.

**Architecture:** Tokens live in `lib/design/tokens/` and are resolved from the palette (`IrisGlass.of(palette)`,
like `IrisDepth.of`), exposed on `IrisThemeData`. Existing components keep their public APIs and change their look, so
every screen that already uses them turns glass at once; new parameters are additive. The theme always resolves to
`IrisSkin.graphite` until the themes phase.

**Tech Stack:** Flutter (existing), no new packages. Tests with `flutter_test` and `themed()` in
`test/support/harness.dart` (dark, aperture skin, `disableAnimations: true`).

**Spec:** `docs/superpowers/specs/2026-12-11-iris-redesign-design.md` (approved 2026-12-11). Reference mockups:
`.superpowers/brainstorm/186-1796934171/content/foundation-sheet.html` (approved) and `settings-pages.html`.

**Run book:** `docs/superpowers/plans/2026-11-17-next-phases-run.md` (Phase 10.2). Branch `feat/redesign-foundation`.

## Global Constraints

- No new package in `pubspec.yaml`.
- The orb is untouched: `lib/design/components/iris_orb.dart`, `iris_voice_orb.dart` and `IrisPalette.colorFor` /
  `voiceOrbColor` do not change, and the idle orb's colour (the palette accent) stays the Aperture accent.
- Calm springs are critically damped: damping = 2 * sqrt(stiffness * mass), mass 1. move: stiffness 130.5, damping
  22.85 (settles about 0.55 s); pop: stiffness 322.3, damping 35.9 (about 0.35 s); press: stiffness 631.7, damping
  50.27 (about 0.25 s).
- Graphite dark: page gradient top `#17171C` to bottom `#0E0E12`; glass fill white 5.5%, border white 8%, inner top
  highlight white 8%, shadow (0, 8) blur 24 black 35%; bright glass (the person's bubble) fill and border white 10%.
- Light: page `#F3F4F8` with two radial washes, `rgba(176,192,224,.45)` from the top left (radius 1.1 x 0.55 of the
  page) and `rgba(196,214,236,.35)` from the right at 40% height (0.9 x 0.5); glass fill white 72%, border white 95%,
  highlight white 100%, shadow (0, 6) blur 22 `rgba(70,84,120,.10)`; bright glass fill white 95%, border white.
- Frosted blur sigma 26, only on surfaces that float over moving content.
- Radii: card 28, group 26, bubble 22 (tail corner 8), icon tile 11, sheet 32, pills full.
- Type: Instrument Serif italic only for a screen's title line; Geist everywhere else at weights 400 and 500 only;
  mono only for `code`, `codeSmall` and `numeric`. Labels are sentence case, not tracked capitals.
- Colour: primary buttons, switches (on) and the send button use `palette.ink` with `palette.inkInverse` on top, never
  the accent. State colour only via `colorFor` on lit edges, needs-you, failed.
- Reduced motion: every new animation is skipped (value set directly) and no ticker runs.
- Commits under the user's name only: no `Co-Authored-By` trailer, no session line. Add files by name; never
  `git add -A`; never commit `android/gradle.properties`, `store/screenshots/` or `.impeccable/`.
- After each task: `flutter analyze` reports **No issues found** (CI fails on infos).
- Goldens are regenerated only in Task 13. Golden failures in Tasks 1 to 12 are expected and not fixed there.

## Not in this plan

Left to their subphases, which compose these pieces: home's chat cards, launch sequence and card-to-chat open (10.3);
the chat header, bubbles, composer and the thinking bubble's glass pill (10.4); the settings section pages and the
Appearance page's Theme row (10.5; until then the old skin picker still lists ten skins that all draw as Graphite);
trimming screen-specific font sizes to the spec's four (each area, as it is redesigned).

## Review Focus

1. **A skin saved before this change** (e.g. `nous`, or one followed from the browser) must still open the app in
   Graphite without losing the saved choice. Test in Task 2.
2. **Contrast on glass**: grey text over 5.5% white glass on the darkest page stop, and over 72% white glass on the
   light wash, at AA. Test in Task 3.
3. **200% text** in the section row, settings group and segmented control: no overflow, labels wrap rather than clip.
   Tests in Tasks 6 and 7.
4. **Interrupted back swipe**: a drag from the left edge that is let go before halfway must spring the page back, not
   pop it, and a fast fling must pop it. Test in Task 11.
5. **Frosted surfaces in a scrolling list**: only `frosted: true` boxes build a `BackdropFilter`; cards and groups never
   do. Test in Task 4.

---

### Task 1: Calm springs

**Files:**
- Modify: `lib/design/tokens/motion.dart` (`IrisSprings`)
- Test: `test/design/motion_tokens_test.dart` (create)

**Interfaces:**
- Produces: `IrisSprings.move`, `IrisSprings.pop`, `IrisSprings.press` (`SpringDescription`). The old names become
  aliases: `snappy = press`, `standard = pop`, `gentle = move`. `ambient` is unchanged (the orb uses it).

- [ ] **Step 1: Write the failing tests**

```dart
double ratio(SpringDescription s) => s.damping / (2 * math.sqrt(s.stiffness * s.mass));

test('calm springs are critically damped', () {
  for (final s in [IrisSprings.move, IrisSprings.pop, IrisSprings.press]) {
    expect(ratio(s), closeTo(1, 0.01));
  }
});

test('calm springs settle in about .55, .35 and .25 seconds', () {
  double settle(SpringDescription s) {
    final sim = SpringSimulation(s, 0, 1, 0);
    var t = 0.0;
    while ((1 - sim.x(t)).abs() > 0.001 || (1 - sim.x(t + .05)).abs() > 0.001) { t += 0.005; }
    return t;
  }
  expect(settle(IrisSprings.move), closeTo(.55, .06));
  expect(settle(IrisSprings.pop), closeTo(.35, .05));
  expect(settle(IrisSprings.press), closeTo(.25, .04));
});

test('the old names are the calm springs', () {
  expect(IrisSprings.snappy, same(IrisSprings.press));
  expect(IrisSprings.standard, same(IrisSprings.pop));
  expect(IrisSprings.gentle, same(IrisSprings.move));
});
```

If the settle expectations miss by more than the tolerance with the constraint values, keep the constraint values
and widen the tolerance, and ledger it: the constraint values are the spec's.

- [ ] **Step 2:** `flutter test test/design/motion_tokens_test.dart` — Expected: FAIL (`move` undefined).
- [ ] **Step 3:** Add the three springs with the Global Constraints values and turn `snappy`, `standard`, `gentle`
  into `static const ... = press;` etc. Update the class doc: Calm, no overshoot, three speeds.
- [ ] **Step 4:** Run the test, then `flutter test test/design` — Expected: the new test passes; failures only in
  golden tests.
- [ ] **Step 5:** Commit `feat(design): calm springs`.

---

### Task 2: Graphite, always

**Files:**
- Modify: `lib/design/tokens/palette.dart` (`IrisSkin`, `IrisPalette`), `lib/app/theme_controller.dart`
  (`ThemePreference.resolve`)
- Test: `test/design/graphite_test.dart` (create)

**Interfaces:**
- Produces: `IrisSkin.graphite` (label `Graphite`, accentHue 296, neutralHue 270, chroma 0.165, neutral chroma 0.004)
  and `IrisPalette.graphiteDark`, fixed like `apertureDark`: canvas `#131318`, surface `#1B1B21`, surfaceRaised
  `#222229`, surfaceSunken `#0E0E12`, accent and accentInk and accentQuiet equal to `apertureDark`'s, other roles
  derived. `ThemePreference.resolve` returns `IrisThemeData(skin: IrisSkin.graphite, isDark: ...)` whatever `skin`
  holds; `skin` itself is kept and saved as before.

- [ ] **Step 1: Write the failing tests**

```dart
test('every saved skin still opens in Graphite', () {
  for (final skin in IrisSkin.values) {
    final theme = ThemePreference(skin: skin).resolve(Brightness.dark);
    expect(theme.skin, IrisSkin.graphite, reason: skin.name);
  }
});

test('the saved skin is not lost', () {
  expect(const ThemePreference(skin: IrisSkin.nous).skin, IrisSkin.nous);
});

test('the orb keeps its colour: Graphite idle is the Aperture accent', () {
  expect(IrisSkin.graphite.palette(isDark: true).colorFor(AgentState.idle),
      IrisPalette.apertureDark.colorFor(AgentState.idle));
});

test('Graphite dark is near-neutral', () {
  final p = IrisSkin.graphite.palette(isDark: true);
  expect(p.canvas, const Color(0xFF131318));
});
```

- [ ] **Step 2:** `flutter test test/design/graphite_test.dart` — Expected: FAIL (`graphite` undefined).
- [ ] **Step 3:** Add the skin (after `aperture`), its `_neutralChroma` case, the fixed dark palette, and the resolve
  change. `IrisSkin.parse` is unchanged.
- [ ] **Step 4:** Run it, then `flutter test test/design/contrast_test.dart` (it iterates `IrisSkin.values`, so
  Graphite is now measured) — Expected: both pass. If a Graphite role misses a contrast floor, adjust that role's
  lightness, not the test, and ledger it.
- [ ] **Step 5:** Commit `feat(design): Graphite skin, used whatever skin is saved`.

---

### Task 3: Glass tokens, radii and the two-face type rule

**Files:**
- Create: `lib/design/tokens/glass.dart`
- Modify: `lib/design/tokens/metrics.dart` (`IrisRadius`), `lib/design/tokens/typography.dart`,
  `lib/design/theme/iris_theme.dart` (`IrisThemeData.glass`), `lib/design/components/primitives.dart` (`IrisLabel`)
- Test: `test/design/glass_tokens_test.dart` (create)

**Interfaces:**
- Produces:

```dart
final class IrisGlass {
  const IrisGlass({required this.page, required this.fill, required this.border, required this.highlight,
      required this.shadow, required this.brightFill, required this.brightBorder, this.blur = 26});
  final Decoration page;          // the page ground: gradient (dark) or wash (light)
  final Color fill, border, highlight, brightFill, brightBorder;
  final List<BoxShadow> shadow;
  final double blur;              // frosted surfaces only
  static IrisGlass of(IrisPalette palette);   // values from Global Constraints, by palette.isDark
}
// IrisThemeData: IrisGlass get glass => IrisGlass.of(palette);
// IrisRadius: card 28, group 26, bubble 22, tile 11; sheet becomes 32.
```

- Typography: `displayLarge`, `display`, `title` weight 500 (was 600); `body` 15 (was 15.5); `label` becomes Geist
  13, weight 500, no tracking; `labelSmall` Geist 12, weight 500, no tracking. `code`, `codeSmall`, `numeric`,
  `serif` unchanged. `IrisLabel` stops upper-casing and its 1.6x text-scale cap is removed (it was for tracked caps).

- [ ] **Step 1: Write the failing tests**

```dart
test('dark glass is the Graphite recipe', () {
  final g = IrisGlass.of(IrisSkin.graphite.palette(isDark: true));
  expect(g.fill, const Color(0x0EFFFFFF));   // white at 5.5%
  expect(g.border, const Color(0x14FFFFFF)); // 8%
  expect(g.brightFill, const Color(0x1AFFFFFF)); // 10%
  expect(g.shadow.single.blurRadius, 24);
  expect(g.blur, 26);
});

test('light glass is white and its shadow is tinted, not black', () {
  final g = IrisGlass.of(IrisSkin.graphite.palette(isDark: false));
  expect(g.fill.a, closeTo(.72, .01));
  expect(g.shadow.single.color, isNot(const Color(0x1A000000)));
});

test('grey text stays readable on glass over the page', () {
  for (final dark in [true, false]) {
    final p = IrisSkin.graphite.palette(isDark: dark);
    final g = IrisGlass.of(p);
    final ground = dark ? const Color(0xFF0E0E12) : const Color(0xFFF3F4F8);
    final under = Color.alphaBlend(g.fill, ground);
    expect(contrast(p.inkMuted, under), greaterThanOrEqualTo(4.5), reason: 'dark=$dark');
    expect(contrast(p.ink, under), greaterThanOrEqualTo(7), reason: 'dark=$dark');
  }
});

test('labels are Geist and sentence case', () {
  final t = IrisTypography.resolve(const Color(0xFF000000));
  expect(t.label.fontFamily, IrisFonts.sans);
  expect(t.label.letterSpacing ?? 0, 0);
  for (final s in [t.displayLarge, t.display, t.title, t.heading, t.body, t.caption, t.label]) {
    expect([FontWeight.w400, FontWeight.w500], contains(s.fontWeight));
  }
});

testWidgets('IrisLabel shows its text as written', (tester) async {
  await tester.pumpWidget(themed(const IrisLabel('Recent')));
  expect(find.text('Recent'), findsOneWidget);
});
```

(`contrast` from `test/design/contrast_test.dart`, imported with `show contrast` as `iris_thinking_bubble_test.dart`
does.)

- [ ] **Step 2:** `flutter test test/design/glass_tokens_test.dart` — Expected: FAIL (`glass.dart` missing).
- [ ] **Step 3:** Implement. The dark `page` is a `BoxDecoration` with a vertical `LinearGradient`; the light one
  stacks the two `RadialGradient` washes over `#F3F4F8` (a `BoxDecoration` with a `RadialGradient` for the first wash
  over the colour; the second wash may be a `foregroundDecoration` on the scaffold in Task 10, or both may be one
  custom `Decoration`; builder's choice). Rewrite the `IrisDepth` doc's rule to the spec's: glass gives every grouped
  surface the same lift; depth no longer encodes dismissability.
- [ ] **Step 4:** Run it, `flutter test test/design` (goldens may fail), then `flutter test test/features` — fix any
  non-golden test that asserted an upper-cased label by changing its expected text to the sentence-case original, and
  say so in the commit body.
- [ ] **Step 5:** Commit `feat(design): glass tokens, radii and the two-face type rule`.

---

### Task 4: The glass box

**Files:**
- Create: `lib/design/components/glass.dart`
- Test: `test/design/glass_box_test.dart` (create)

**Interfaces:**
- Produces:

```dart
class IrisGlassBox extends StatelessWidget {
  const IrisGlassBox({required this.child, this.borderRadius = const BorderRadius.all(IrisRadius.card),
      this.padding = EdgeInsets.zero, this.frosted = false, this.bright = false, this.border, super.key});
  final Widget child;
  final BorderRadius borderRadius;   // a BorderRadius, so bubbles can pass asymmetric corners
  final EdgeInsetsGeometry padding;
  final bool frosted;   // adds ClipRRect + BackdropFilter(sigma = glass.blur)
  final bool bright;    // brightFill / brightBorder (the person's bubble)
  final Color? border;  // overrides the glass border (the lit edge uses it)
}
```

The highlight is a 1 px inner top line: paint it as a second `BoxShadow` with `inset`-like effect is not available in
Flutter, so draw it as a `foregroundDecoration` gradient border or a 1 px `Positioned` line clipped to the radius;
builder's choice, but it must follow the corner radius.

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('plain glass never blurs', (tester) async {
  await tester.pumpWidget(themed(const IrisGlassBox(child: Text('a'))));
  expect(find.byType(BackdropFilter), findsNothing);
});

testWidgets('frosted glass blurs what is behind it', (tester) async {
  await tester.pumpWidget(themed(const IrisGlassBox(frosted: true, child: Text('a'))));
  expect(find.byType(BackdropFilter), findsOneWidget);
});

testWidgets('it uses the glass fill and the card radius', (tester) async {
  await tester.pumpWidget(themed(const IrisGlassBox(child: Text('a'))));
  final box = tester.widget<DecoratedBox>(find.descendant(of: find.byType(IrisGlassBox), matching: find.byType(DecoratedBox)).first);
  final d = box.decoration as BoxDecoration;
  expect(d.borderRadius, const BorderRadius.all(IrisRadius.card));
  expect(d.color, isNotNull);
});
```

- [ ] **Step 2:** Run — Expected: FAIL (file missing).
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run — Expected: pass. `flutter analyze`.
- [ ] **Step 5:** Commit `feat(design): glass box`.

---

### Task 5: Cards become glass, with a lit edge

**Files:**
- Modify: `lib/design/components/primitives.dart` (`IrisCard`)
- Test: `test/design/glass_card_test.dart` (create)

**Interfaces:**
- Consumes: `IrisGlassBox` (Task 4).
- Produces: `IrisCard` gains `final AgentState? live;` — when set, its edge breathes in `palette.colorFor(live)`
  between alpha .60 and .20 over 2400 ms (`IrisCurves.breath`, reversing), with a 1 px outer ring at alpha .25; under
  reduced motion the edge holds at .60 and no ticker runs. `IrisCard` defaults change: `radius` `IrisRadius.card`,
  `padding` `EdgeInsets.symmetric(horizontal: 20, vertical: 16)`. `plane` is kept for API compatibility and only
  `IrisPlane.overlay` changes anything (it uses `frosted: true`). `accent` keeps today's meaning (tinted border).

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('a card is glass', (tester) async {
  await tester.pumpWidget(themed(const IrisCard(child: Text('a'))));
  expect(find.byType(IrisGlassBox), findsOneWidget);
});

testWidgets('a running card breathes, and stops under reduced motion', (tester) async {
  await tester.pumpWidget(themed(const MediaQuery(data: MediaQueryData(),
      child: IrisCard(live: AgentState.working, child: Text('a')))));
  expect(SchedulerBinding.instance.transientCallbackCount, greaterThan(0));
  await tester.pumpWidget(themed(const IrisCard(live: AgentState.working, child: Text('a'))));
  expect(SchedulerBinding.instance.transientCallbackCount, 0);
});

testWidgets('the lit edge is the state colour', (tester) async {
  await tester.pumpWidget(themed(const IrisCard(live: AgentState.waiting, child: Text('a'))));
  final glass = tester.widget<IrisGlassBox>(find.byType(IrisGlassBox));
  final palette = IrisSkin.aperture.palette(isDark: true);
  expect(glass.border!.withValues(alpha: 1), palette.colorFor(AgentState.waiting).withValues(alpha: 1));
});
```

- [ ] **Step 2:** Run — Expected: FAIL (`live` undefined).
- [ ] **Step 3:** Implement (`IrisCard` becomes a `StatefulWidget` only when `live` is set; keep a cheap stateless path
  for the common case).
- [ ] **Step 4:** Run, then `flutter test test/features` — Expected: non-golden tests pass.
- [ ] **Step 5:** Commit `feat(design): glass cards with a lit edge for running state`.

---

### Task 6: Settings group and section rows

**Files:**
- Modify: `lib/design/components/settings_list.dart`
- Test: `test/design/settings_list_test.dart` (create)

**Interfaces:**
- Produces: `IrisSettingsGroup` draws on `IrisGlassBox` (radius `IrisRadius.group`), its title an `IrisLabel` in
  sentence case; `title` becomes optional (`String?`, no label when null). `IrisSettingsRow` gains
  `final IconData? icon;` — a 34 x 34 tile (radius `IrisRadius.tile`, fill `palette.ink` at 8%) holding the icon at 18
  in `palette.ink`, and the divider between rows then starts at 62 instead of 16. `value` is drawn in Geist (`caption`,
  `inkMuted`), no longer mono.

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('a section row has its icon tile, title, summary and chevron', (tester) async {
  await tester.pumpWidget(themed(IrisSettingsGroup(children: [
    IrisSettingsRow(icon: Icons.notifications_none, label: 'Notifications', sub: 'Replies and approvals', onTap: () {}),
  ])));
  expect(find.byIcon(Icons.notifications_none), findsOneWidget);
  expect(find.text('Notifications'), findsOneWidget);
  expect(find.text('Replies and approvals'), findsOneWidget);
  expect(find.byType(IrisGlassBox), findsOneWidget);
});

testWidgets('a group without a title draws no label', (tester) async {
  await tester.pumpWidget(themed(const IrisSettingsGroup(children: [IrisSettingsRow(label: 'About')])));
  expect(find.byType(IrisLabel), findsNothing);
});

testWidgets('at 200% text a section row wraps instead of overflowing', (tester) async {
  await tester.pumpWidget(themed(MediaQuery(
    data: const MediaQueryData(size: Size(320, 640), textScaler: TextScaler.linear(2)),
    child: IrisSettingsGroup(title: 'Look and feel', children: [
      IrisSettingsRow(icon: Icons.tune, label: 'Generated displays', sub: 'On · Study my work', value: 'On', onTap: () {}),
    ]))));
  expect(tester.takeException(), isNull);
});
```

- [ ] **Step 2:** Run — Expected: FAIL (`icon` undefined).
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run, then `flutter test test/features` — Expected: non-golden tests pass (fix any that found
  `value` by its mono style only).
- [ ] **Step 5:** Commit `feat(design): glass settings groups and section rows`.

---

### Task 7: Segmented control with a springing thumb

**Files:**
- Modify: `lib/design/components/segmented.dart`
- Test: `test/design/segmented_test.dart` (exists; add to it)

**Interfaces:**
- Produces: same API. The track is `IrisGlassBox` with radius full and padding 4; the selected segment's thumb is one
  shared pill (dark: white 14% with the highlight; light: white with a soft shadow) that springs (`IrisSprings.move`)
  to the selected index; labels `body` 14, `inkMuted`, selected `ink` weight 500. Reduced motion: the thumb jumps.

- [ ] **Step 1: Write the failing tests** (add)

```dart
testWidgets('the thumb travels to the new choice', (tester) async {
  var selected = 'System';
  await tester.pumpWidget(themed(StatefulBuilder(builder: (context, set) => IrisSegmented<String>(
    values: const ['Light', 'Dark', 'System'], selected: selected, labelOf: (v) => v,
    onChanged: (v) => set(() => selected = v)))));
  final thumb = find.byKey(const ValueKey('segmented-thumb'));
  final before = tester.getTopLeft(thumb).dx;
  await tester.tap(find.text('Light'));
  await tester.pumpAndSettle();
  expect(tester.getTopLeft(thumb).dx, lessThan(before));
});

testWidgets('at 200% text the control does not overflow', (tester) async {
  await tester.pumpWidget(themed(MediaQuery(
    data: const MediaQueryData(size: Size(320, 640), textScaler: TextScaler.linear(2)),
    child: IrisSegmented<String>(values: const ['Interrupt', 'Queue', 'Steer'], selected: 'Queue',
        labelOf: (v) => v, onChanged: (_) {}))));
  expect(tester.takeException(), isNull);
});
```

- [ ] **Step 2:** Run — Expected: the thumb test FAILS (no keyed thumb).
- [ ] **Step 3:** Implement (keep the existing wide-text fallback the file already has).
- [ ] **Step 4:** Run `flutter test test/design/segmented_test.dart` — Expected: all pass.
- [ ] **Step 5:** Commit `feat(design): glass segmented control with a springing thumb`.

---

### Task 8: Switch and buttons without the accent

**Files:**
- Modify: `lib/design/components/controls.dart` (`IrisSwitch`, `IrisButton`, `IrisCircleButton`)
- Test: `test/design/controls_glass_test.dart` (create)

**Interfaces:**
- Produces: `IrisSwitch` 52 x 32, knob 26; on: track `palette.ink`, knob `palette.inkInverse`; off: track `palette.ink`
  at 14%, knob white. The knob moves on `IrisSprings.move` and stretches to 1.25 wide at 30% of its travel; reduced
  motion: no animation. `IrisButton` primary: fill `palette.ink`, label `palette.inkInverse`, radius full; secondary:
  an `IrisGlassBox` (radius full) with `ink` label; ghost and danger unchanged. `IrisCircleButton` becomes a frosted
  glass circle.

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('a primary button is ink, not accent', (tester) async {
  await tester.pumpWidget(themed(IrisButton(label: 'Go', tone: IrisButtonTone.primary, onPressed: () {})));
  final palette = IrisSkin.graphite.palette(isDark: true);
  final fills = tester.widgetList<DecoratedBox>(find.descendant(of: find.byType(IrisButton), matching: find.byType(DecoratedBox)))
      .map((b) => (b.decoration as BoxDecoration).color);
  expect(fills, contains(palette.ink));
});

testWidgets('a switch that is on is ink', (tester) async {
  await tester.pumpWidget(themed(IrisSwitch(value: true, onChanged: (_) {})));
  final palette = IrisSkin.graphite.palette(isDark: true);
  final fills = tester.widgetList<DecoratedBox>(find.descendant(of: find.byType(IrisSwitch), matching: find.byType(DecoratedBox)))
      .map((b) => (b.decoration as BoxDecoration).color);
  expect(fills, contains(palette.ink));
});
```

(`themed()` uses Aperture but Task 2 makes every theme resolve to Graphite only through `ThemePreference`; the
harness builds `IrisThemeData` directly. Change `themed()` to `IrisSkin.graphite` in this task, and say so in the
commit body.)

- [ ] **Step 2:** Run — Expected: FAIL (accent fill).
- [ ] **Step 3:** Implement, and change the harness skin.
- [ ] **Step 4:** Run, `flutter test test/design test/features` — Expected: non-golden tests pass.
- [ ] **Step 5:** Commit `feat(design): ink switches and buttons, glass secondary`.

---

### Task 9: Frosted sheets

**Files:**
- Modify: `lib/design/components/sheet.dart` (`IrisSheet`, `_SheetHost`)
- Test: `test/design/sheet_glass_test.dart` (create)

**Interfaces:**
- Produces: the sheet body is `IrisGlassBox(frosted: true)` with top radius 32; the grabber is 40 x 5, `palette.ink` at
  8%. Its entry uses `IrisSprings.move`.

- [ ] **Step 1: Write the failing test**: open a sheet with `showIrisSheet` (as the existing sheet tests do) and expect `find.byType(BackdropFilter)` to find one inside it and the top-left radius to be 32.
- [ ] **Step 2:** Run — Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run, then `flutter test test/features` — Expected: non-golden tests pass.
- [ ] **Step 5:** Commit `feat(design): frosted sheets`.

---

### Task 10: The page ground

**Files:**
- Modify: `lib/design/platform/iris_scaffold.dart`, `lib/app/iris_app.dart` (system bar colours)
- Test: `test/design/scaffold_ground_test.dart` (create)

**Interfaces:**
- Consumes: `IrisGlass.page` (Task 3).
- Produces: `IrisScaffold` paints `glass.page` behind its body instead of `palette.canvas`. The system navigation bar
  colour stays `palette.canvas` (Graphite canvas is the gradient's middle).

- [ ] **Step 1: Write the failing test**: pump `IrisScaffold(body: SizedBox())` in `themed()` and expect a
  `DecoratedBox` whose decoration is `IrisGlass.of(graphite dark).page`.
- [ ] **Step 2:** Run — Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run, then `flutter test test/features` — Expected: non-golden tests pass.
- [ ] **Step 5:** Commit `feat(design): glass page ground`.

---

### Task 11: The slide-in page route (Opus)

**Files:**
- Modify: `lib/design/platform/platform_feel.dart` (`IrisPageRoute`)
- Test: `test/design/page_route_test.dart` (exists; add to it)

**Interfaces:**
- Produces: `IrisPageRoute` keeps its API. Forward: the page slides in from the right; the page beneath moves 28% left
  (as today) and dims under a black overlay rising to alpha .45 (spec: list dims to about .55 brightness). The curve
  becomes the Calm move spring's shape over 550 ms forward and reverse (a `Curve` whose `transform(t)` is the
  critically damped step response with ω = 2π / 0.55 s, normalised so `transform(1) == 1`). **Edge swipe back on both
  platforms**: a horizontal drag starting within 20 px of the left edge drives the route's controller; on release,
  pop if dragged past half the width or flung right faster than 1 screen width per second, otherwise spring back.
  Reduced motion: no transition, swipe still pops on release past half.

- [ ] **Step 1: Write the failing tests** (add)

```dart
testWidgets('the page beneath dims while a page covers it', (tester) async { /* push a route; pump 600 ms; expect a
  FadeTransition/ColoredBox overlay above the first page with opacity .45 */ });

testWidgets('a short edge drag springs back', (tester) async { /* push; drag from (5, 400) by width * .3; release;
  pumpAndSettle; expect the second page still present */ });

testWidgets('a long edge drag goes back', (tester) async { /* drag by width * .6; release; pumpAndSettle; expect the
  first page only */ });

testWidgets('a fast fling goes back', (tester) async { /* tester.flingFrom(Offset(5, 400), Offset(120, 0), 1500);
  pumpAndSettle; expect the first page only */ });

test('the route curve is the calm spring: starts at 0, ends at 1, never overshoots', () {
  final c = IrisPageRoute.calmCurve;
  expect(c.transform(0), 0);
  expect(c.transform(1), 1);
  for (var t = 0.0; t <= 1; t += .01) { expect(c.transform(t), lessThanOrEqualTo(1)); }
});
```

Write the bodies in the style of the existing `page_route_test.dart` (its routes and keys); the comments above fix
what each asserts.

- [ ] **Step 2:** Run — Expected: FAIL.
- [ ] **Step 3:** Implement. Model the drag on Flutter's `CupertinoPageRoute` back gesture (a `GestureDetector` on a
  20 px left strip driving `controller.value = 1 - dx / width` with `navigator.didStartUserGesture()` /
  `didStopUserGesture()`); expose `static const Curve calmCurve`.
- [ ] **Step 4:** Run `flutter test test/design/page_route_test.dart`, then `flutter test test/features` — Expected:
  pass (screens that pump past a push may need 600 ms instead of 500; adjust the pump, not the route, and ledger it).
- [ ] **Step 5:** Commit `feat(design): slide-in route with a dimmed page beneath and edge swipe back`.

---

### Task 12: The page scaffold (Opus)

**Files:**
- Create: `lib/design/components/iris_page.dart`
- Test: `test/design/iris_page_test.dart` (create)

**Interfaces:**
- Consumes: `IrisScaffold` (Task 10), `IrisSprings.move` (Task 1).
- Produces:

```dart
/// A settings-style page: back button, a serif title, one grey line, then its sections. Sections rise in turn.
class IrisPage extends StatelessWidget {
  const IrisPage({required this.title, this.lede, required this.children, this.onBack, super.key});
  final String title;          // type.serif at 40
  final String? lede;          // type.caption, inkMuted
  final List<Widget> children; // usually IrisSettingsGroups
  final VoidCallback? onBack;  // null pops the route
}
```

Layout: 16 side margin; a frosted glass circle back button (44) at the top; title 18 below it; lede 6 below the title;
24 between children. Entry: title, lede and each child rise 14 px and fade in on `IrisSprings.move`, 35 ms apart,
starting 60 ms after the page appears; reduced motion: no entry.

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('the title is the serif line and the lede is grey', (tester) async {
  await tester.pumpWidget(themed(const IrisPage(title: 'Appearance', lede: 'How Iris looks on this phone.', children: [])));
  final title = tester.widget<Text>(find.text('Appearance'));
  expect(title.style!.fontFamily, IrisFonts.serif);
  expect(title.style!.fontSize, 40);
});

testWidgets('under reduced motion nothing animates in', (tester) async {
  await tester.pumpWidget(themed(const IrisPage(title: 'A', children: [SizedBox(height: 10)])));
  expect(SchedulerBinding.instance.transientCallbackCount, 0);
});

testWidgets('with motion, its sections rise in and settle', (tester) async {
  await tester.pumpWidget(themed(const MediaQuery(data: MediaQueryData(),
      child: IrisPage(title: 'A', children: [Text('one'), Text('two')]))));
  expect(SchedulerBinding.instance.transientCallbackCount, greaterThan(0));
  await tester.pumpAndSettle();
  expect(tester.getTopLeft(find.text('two')).dy, greaterThan(tester.getTopLeft(find.text('one')).dy));
});
```

- [ ] **Step 2:** Run — Expected: FAIL (file missing).
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run — Expected: pass; `flutter analyze`.
- [ ] **Step 5:** Commit `feat(design): page scaffold with a serif title and rising sections`.

---

### Task 13: Gallery, design language, goldens (Haiku)

**Files:**
- Modify: `lib/features/design_gallery/design_gallery.dart` (a "Glass" section after "Thinking bubble": glass box,
  frosted box, cards resting / working / needs you, a settings group with section rows and switches, the segmented
  control, primary and secondary buttons; and an "IrisPage" entry that pushes a sample page)
- Modify: `docs/design-language.md` (rewrite the four principles to the spec's: glass; colour only where state
  matters, the orb the only accent; serif for one title line and Geist for the rest; Calm springs, with continuous
  motion only for the orb, the thinking bubble and the lit edge. Keep "Load-bearing decisions" and the guarantees
  list, updating the reduced-motion line to name the lit edge)
- Modify: golden images under `test/**/goldens/` that this subphase explains

- [ ] **Step 1:** Add the gallery section and edit the doc.
- [ ] **Step 2:** `flutter test --exclude-tags live` — Expected: failures only in golden tests. Any other failure goes
  back to the task that caused it.
- [ ] **Step 3:** For each failing golden, open its `failures/*_isolatedDiff.png` and confirm the diff is Graphite,
  glass, the type change or the new gallery section; then `flutter test --update-goldens <file>`. Add no golden files.
  Delete the `failures/` images.
- [ ] **Step 4:** `flutter test --exclude-tags live` and `flutter analyze` — Expected: all pass, No issues found.
- [ ] **Step 5:** Commit `docs(design): glass design language; gallery and goldens` with each golden added by name.

---

### Task 14: Device pass (needs the user)

- [ ] Build a release APK and install it on the Moto G45 (or the Pixel 9 emulator if the phone is not connected).
- [ ] With the user, record pass or fail in the progress log for: the app opens in Graphite whatever skin was saved;
  light mode (system light) shows the light glass; home and settings scroll at 60 fps (Flutter performance overlay)
  with glass cards; a settings sub-screen slides in with the list dimming, and an edge swipe takes it back (short swipe
  springs back); a sheet is frosted; switches and buttons are ink, not violet; the orb looks exactly as before,
  including the connecting loader; reduced motion on: nothing slides, nothing breathes.
- [ ] Fix anything that fails with a test first, then commit.

### Task 15: Final review and PR (Opus)

- [ ] Read the whole branch diff against `feat/thinking-bubble` and the spec's Surfaces, Shape and space, Lettering,
  Colour and Motion sections. Fix gaps.
- [ ] `flutter test --exclude-tags live` and `flutter analyze` once more.
- [ ] Ask the user whether to push and open the PR. Do neither until they say so.

## Segments and models

| Segment | Tasks | Model | Why |
|---|---|---|---|
| FD1 | 1 to 4 | **Sonnet** | Tokens and the glass box; every value is pinned here |
| FD2 | 5 to 10 | **Sonnet** | Restyling existing components behind their current APIs |
| FD3 | 11 and 12 | **Opus** | The route's edge swipe and spring curve, and the page's staged entry: motion that is easy to get subtly wrong |
| FD4 | 13 | **Haiku** | Gallery entries, the design-language rewrite from the spec, goldens |
| FD5 | 14 | **Sonnet** | Device pass with the user |
| FD6 | 15 | **Opus** | Whole-branch review, then the PR |
