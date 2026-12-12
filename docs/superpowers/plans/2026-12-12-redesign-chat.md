# Redesign Chat (10.4) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task,
> inline. Do not spawn subagents (the user's global rule). Steps use checkbox (\`- [ ]\`) syntax for tracking.

**Goal:** Give the chat screen the approved glass look and motion: a frosted header pill and a frosted composer that
the transcript scrolls under, glass bubbles, tool cards and decision cards, the new composer (one action button that is
dictation or send, the model and context under the pill), and the send, think and arrive motion. Folds in 10.1's
goldens and device checks, and 10.3's deferred device items.

**Architecture:** \`ChatScreen\` (\`lib/features/chat/chat_screen.dart\`) keeps its state and data flow; only what it draws
changes. \`IrisScaffold\` grows \`overlayFooter\` (the mirror of 10.3's \`overlayHeader\`) so the transcript fills the
screen and pads for both floating ends. Every surface is the 10.2 glass (\`IrisGlassBox\`, \`IrisCard\`). The composer
keeps its constructor; its build becomes a pill plus a row under it. The motion is one "arriving" flag per transcript
entry, set by the screen for entries that appear after it is ready, never for history.

**Tech Stack:** Flutter (existing), no new packages. Tests with \`flutter_test\` and \`themed()\` in
\`test/support/harness.dart\` (\`motion: true\` turns animations on); the chat harness is \`pumpChat\` in
\`test/features/chat_screen_test.dart\`; composer and transcript widgets are tested in
\`test/features/chat_widgets_test.dart\`.

**Spec:** \`docs/superpowers/specs/2026-12-11-iris-redesign-design.md\`, section Chat (with "Approved in mockups"), and
Surfaces, Lettering, Colour, Motion. Reference mockups (local, approved 2026-12-12):
\`.superpowers/brainstorm/1897-1797065937/content/chat-v1.html\` (every state, motion player) and \`chat-v3.html\` (the
composer).

**Run book:** \`docs/superpowers/plans/2026-11-17-next-phases-run.md\` (Phase 10.4). Branch \`feat/redesign-chat\`.

## Global Constraints

- No new package in \`pubspec.yaml\`.
- The orb is untouched: \`iris_orb.dart\` does not change. The header's orb is size 26; the new chat's is 110.
- Side margin 16. Card and tool-card radius 28; code blocks 20; the person's bubble 22, 22, 8, 22; icon tiles 11; pills
  full. Gaps on the 8-point grid (multiples of 4 for small gaps); transcript entries 24 apart.
- Type: Instrument Serif italic only for the new chat's "What should we work on?" (30). Geist 400/500 only, sizes 16
  (decision questions), 15 (messages, header title, field), 13 ("Iris", labels, model name, "Thought process"), 12
  (state words, tags, meta, percentage). **Mono only for code, tool names, tool arguments and output, commands and slash
  command names.** No tracked capitals anywhere.
- Colour: grey by default. State colour only in the header's state word (not when Ready), the needs-you and failed
  cards' edge and label, the failed tool's cross and word, the context ring and percentage at 90% or more (needs you),
  and the recording dot. **Nothing in the chat screen uses \`palette.accent\`** (the orb draws its own): send, stop,
  queue, steer and done are \`palette.ink\` circles with \`palette.inkInverse\` glyphs; links, "Copy", "Send next",
  "Branch" and the steer outline are ink or grey.
- Glass: plain glass for what sits in the transcript; **frosted** (\`frosted: true\` or \`IrisPlane.overlay\`) only for
  the header pill, the composer pill, the recording bar, the queue tray, the slash suggestions and a decision card in
  the footer.
- Motion values (from the mockup): send: the bubble rises from 70 px below at scale .9, anchored bottom right, on
  \`IrisSprings.move\` (about 550 ms), its height opening from 0 on the same spring so the entries above glide up;
  thinking pill pops from .6 on \`IrisSprings.pop\`; reply: the bubble fades out over 220 ms and each block of the reply
  fades up 6 px over 350 ms on \`IrisCurves.standard\`, blocks that mount together 90 ms apart.
- Reduced motion: send, think and arrive are cuts; the bubble and scan hold still; no ticker runs.
- Accessibility: 44 pt targets (the 40 pt action circle keeps a 44 hit area), 200% text and 320 pt with no overflow,
  every control keeps its semantics label.
- Commits under the user's name only: no \`Co-Authored-By\` trailer, no session line. Add files by name; never
  \`git add -A\`; never commit \`android/gradle.properties\`, \`store/screenshots/\`, \`.impeccable/\`, \`windows/flutter/\`
  or \`docs/superpowers/plans/2026-11-23-offline-device/04-progress.png\`.
- After each task: \`flutter analyze\` reports **No issues found** (CI fails on infos).
- Goldens are regenerated only in Task 10. Golden failures in Tasks 1 to 9 are expected and not fixed there.

## Not in this plan

The voice call screen (10.7), settings sheets' own look beyond what 10.2 gave them (10.5), the model and context
sheets' contents (they already use the 10.2 sheet), GenUI components inside a display (only its outer frame changes),
the reply-kit dock's contents.

## Review Focus

1. **Keyboard up:** the composer rides on the keyboard and the newest entry stays visible above it, not under it. Test
   in Task 1.
2. **A growing footer** (a decision card, the queue tray, attachment chips, five lines of text, 200% text): the newest
   entry is never hidden under the floating footer; the transcript's padding follows the footer's height. Tests in
   Tasks 1 and 6.
3. **History must not animate:** opening a chat, "Show earlier messages", a resumed run and a reconnect's re-resume
   draw their entries at rest; only entries that appear after the screen is ready rise or fade in, and each only once
   (a rebuild does not replay it). Tests in Task 9.
4. **The one action button follows the field:** empty shows the mic (or a disabled send when there is no dictation),
   typed shows send, a dictation result written into the field shows send, sending clears it back to the mic; offline
   with an empty field shows a disabled mic saying "Needs your server", not send. Tests in Task 5.
5. **A long title or model name at 320 pt and 200% text** in the header pill and under the composer: one line,
   ellipsised, and back, More, the percentage and the ring keep their places. Tests in Tasks 1 and 6.

---

### Task 1: Floating ends, and the header pill

**Files:**
- Modify: \`lib/design/platform/iris_scaffold.dart\` (\`IrisScaffold\`), \`lib/features/chat/chat_screen.dart\`
  (\`build\`, \`_ChatHeader\`, \`_body\`'s list padding), \`lib/features/chat/branched_header.dart\` (\`BranchedHeader\`)
- Test: \`test/design/iris_scaffold_overlay_test.dart\` (create), \`test/features/chat_screen_test.dart\`

**Interfaces:**
- Produces: \`IrisScaffold.overlayFooter\` (\`bool\`, default false) and \`IrisScaffold.footerExtent\`
  (\`ValueNotifier<double>?\`): with it the body fills the screen to the bottom and the footer (still lifted by the
  keyboard or the home-indicator inset) floats over it; \`footerExtent\` receives the footer's height including that
  inset. \`ChatScreen\` holds \`_headerExtent\` and \`_footerExtent\` notifiers and pads the reversed list by
  \`footerExtent + 12\` at the bottom and \`headerExtent + 12\` at the top.

- [ ] **Step 1: Write the failing tests**

\`\`\`dart
// iris_scaffold_overlay_test.dart
testWidgets('an overlaid footer floats over a body that fills the screen', ...);
  // IrisScaffold(overlayFooter: true, footerExtent: n, body: Container(key: body), footer: SizedBox(height: 80))
  // getBottomLeft(body).dy == screen height; n.value == 80 + safe-area bottom after pump
testWidgets('the footer rides on the keyboard and reports its new extent', ...);
  // set viewInsets.bottom 300: footer bottom == height - 300; n.value == 80 + 300
testWidgets('header and footer can both float', ...);

// chat_screen_test.dart
testWidgets('the header is a frosted pill: back, a 26 orb, title over state word, More', ...);
  // one IrisGlassBox(frosted: true) ancestor of find.text(title); its rect left 16, right width-16, height 56;
  // IrisOrb size 26; title fontSize 15 w500 maxLines 1; 'Ready' fontSize 12 colour palette.inkMuted;
  // semantics 'Back' and 'More' each >= 44x44
testWidgets('the state word takes the state colour when not ready', ...);
  // a running turn: 'Working' colour == palette.colorFor(AgentState.working); offline: 'Offline' in its colour
testWidgets('the transcript scrolls under the header and stops above the composer', ...);
  // a long transcript: the newest entry's bottom <= composer pill's top - 12;
  // scrolled to the oldest: its top >= header pill's bottom + 12
testWidgets('with the keyboard up the newest entry stays above the composer', ...);   // Review Focus 1
testWidgets('a branched chat says so in one grey line under the pill', ...);
  // find.textContaining('Branched from') fontSize 12 inkMuted, not mono; the parent's span underlined;
  // tapping it opens the parent (the existing branch test's expectation); target >= 44 high
testWidgets('a long title at 320 pt and 200% text stays on one line', ...);           // Review Focus 5
\`\`\`

- [ ] **Step 2:** Run both files - FAIL.
- [ ] **Step 3:** \`IrisScaffold\`: \`overlayFooter\` puts the body in a \`Positioned.fill\` and the footer (through
  \`_footer\`, so the keyboard padding is kept) in a \`Positioned(bottom: 0)\` wrapped in the existing \`_ExtentReporter\`
  with \`footerExtent\`. Combine with \`overlayHeader\` in the same \`Stack\`. \`ChatScreen.build\` passes
  \`overlayHeader: true, overlayFooter: true\` with its two notifiers. \`_ChatHeader\`: \`Padding(EdgeInsets.fromLTRB(16,
  safeArea.top + 8, 16, 0))\` around \`IrisGlassBox(frosted: true, borderRadius: full)\` of height 56 (min height 56,
  grows with text scale): a 44 transparent back target (\`Icons.arrow_back_ios_new\`, 18, ink), the orb at 26, 10, the
  title (15, w500, ink, one line) over the state word (12, w500; \`palette.inkMuted\` when the state is \`idle\` or
  \`done\`, else \`palette.colorFor(state)\`, still animated with \`AnimatedDefaultTextStyle\`), and a 44 More target
  (\`Icons.more_horiz\`). No hairline under it. \`BranchedHeader\`: no tile, no icon; \`Text.rich\` "Branched from "
  plus the parent's title underlined, Geist 12 inkMuted, one line, padded 16 across and 8 above, inside a 44-high
  \`IrisPressable\`; it sits under the pill. \`_body\`: the list padding is
  \`EdgeInsets.fromLTRB(16, headerExtent + 12, 16, footerExtent + 12)\` read through \`ValueListenableBuilder\`s,
  separator 24.
- [ ] **Step 4:** Run both files - PASS. \`flutter analyze\` - No issues found.
- [ ] **Step 5: Commit** \`feat(chat): frosted header pill; the transcript scrolls under both ends\`

### Task 2: Bubbles and the reply

**Files:**
- Modify: \`lib/features/chat/transcript_view.dart\` (\`_UserBubble\`, \`_FromQueueTag\`, \`_IrisName\`,
  \`_AssistantBlock\`'s redirected line, \`_ThoughtsLink\`), \`lib/design/components/markdown.dart\` (\`_gptTheme\`,
  \`_CodeBlock\`), \`lib/features/chat/attachment_chip.dart\`
- Test: \`test/features/chat_widgets_test.dart\`, \`test/design/markdown_test.dart\`

- [ ] **Step 1: Write the failing tests**

\`\`\`dart
testWidgets('your message is bright glass, 22 22 8 22, at most 78% wide', ...);
  // IrisGlassBox(bright: true) around the text; borderRadius == BorderRadius.only(topLeft: 22, topRight: 22,
  // bottomRight: 8, bottomLeft: 22); padding (16, 12); a long message's box width <= .78 * column width
testWidgets('a steer is a dashed outline with no fill and grey sentence-case tags', ...);
  // no IrisGlassBox; DashedRRectPainter colour palette.inkMuted; find.text('Steered'),
  // 'Steered · picked up at step 3', 'Waiting for next step' each fontSize 12, inkMuted, not mono
testWidgets('a queued message says From queue in grey', ...);   // 'From queue', 12, inkMuted
testWidgets('Iris is named in 13 medium grey and replies sit on the page', ...);
  // 'Iris' fontSize 13 w500 inkMuted; no IrisGlassBox ancestor of the reply text
testWidgets('the thought process link is grey 13', ...);        // 'Thought process' 13 inkMuted + chevron
testWidgets('a redirected reply says so in grey Geist', ...);   // 'Stopped · redirected', 12, not mono
testWidgets('attachment chips are glass', ...);                 // AttachmentChip has an IrisGlassBox, radius 16
// markdown_test.dart
testWidgets('links and inline code are ink, not the accent', ...);
  // the link span colour == palette.ink, underlined; inline code style colour ink, mono, background non-null
  // and != palette.accent-based
testWidgets('a code block is glass with its language and Copy in grey Geist 12', ...);
  // IrisGlassBox radius 20; 'yaml' and 'Copy' fontSize 12, inkMuted, not mono; plain code text colour ink, 12.5 mono
\`\`\`

- [ ] **Step 2:** Run - FAIL.
- [ ] **Step 3:** Restyle to those values. The bubble: \`IrisGlassBox(bright: true, borderRadius: ..., padding:
  EdgeInsets.symmetric(horizontal: 16, vertical: 12))\`, text 15 ink, height 1.45. Steer shape 22, 8, 22, 22 (its
  pulled-in corner stays top right); the steer glyph in inkMuted at 13. Tag copy, sentence case: "Steered",
  "Steered · picked up at step N", "Waiting for next step", "From queue", "Stopped · redirected". \`_gptTheme\`: link
  and hover colour ink, underline; inline code ink on \`palette.ink.withValues(alpha: .08)\`; checkbox checked colour
  ink; source tag inkMuted; body text 15 at \`palette.ink.withValues(alpha: .9)\`. \`_CodeBlock\`: \`IrisGlassBox\`
  radius 20 (no sunken fill, no rule under the header row), language and "detected" and Copy in Geist 12 inkMuted
  (copy icon inkMuted), plain code in ink. Attachment chip: \`IrisGlassBox\` radius 16, thumbnail 32 radius 10, name 12.
- [ ] **Step 4:** Run both files, then \`flutter test test/features/genui_transcript_test.dart\` (Markdown is shared) -
  PASS apart from goldens. \`flutter analyze\` clean.
- [ ] **Step 5: Commit** \`feat(chat): glass bubbles, the reply in ink, glass code blocks\`

### Task 3: Tool cards and the thinking pill

**Files:**
- Modify: \`lib/features/chat/transcript_view.dart\` (\`ToolCard\`), \`lib/design/components/iris_thinking_bubble.dart\`
  (the pill and its entry spring), \`lib/features/genui/surface_block.dart\` (the outer frame only)
- Test: \`test/features/chat_widgets_test.dart\`, \`test/design/iris_thinking_bubble_test.dart\`

- [ ] **Step 1: Write the failing tests**

\`\`\`dart
testWidgets('a tool card is glass, 28, with a 32 grey tile, mono name and arguments, a Geist word', ...);
  // IrisGlassBox radius 28 padding (16, 12); tile 32x32 radius 11; name mono 13 ink; arguments mono 11.5 inkMuted
  // maxLines 1; 'Done' fontSize 12 inkMuted; semantics '<name>, Done'
testWidgets('running scans and says Running; failed shows the cross and Failed in the failed colour', ...);
  // replaces 'a running tool card scans; a failed one shows its cross' (same expectations, new words)
testWidgets('tapping a tool card still opens its output', ...);  // existing expectation kept
// iris_thinking_bubble_test.dart
testWidgets('the pill is frosted-free glass, fully round', ...); // IrisGlassBox, frosted false, radius full, height 30
testWidgets('it pops in from .6 on the pop spring', ...);        // at pump(0) scale .6; settled by 400 ms
testWidgets('bare mode draws no pill', ...);                     // existing, kept
// a generated display's frame:
testWidgets('a display sits in a glass frame, radius 28', ...);  // in genui_transcript_test.dart
\`\`\`

- [ ] **Step 2:** Run - FAIL.
- [ ] **Step 3:** \`ToolCard\`: \`IrisGlassBox(borderRadius: 28, padding: EdgeInsets.symmetric(horizontal: 16,
  vertical: 12))\`; tile \`palette.ink.withValues(alpha: .06)\`, radius 11, check 16 inkMuted, cross 16 in
  \`colorFor(AgentState.failed)\`, the bare scan when running; words "Running", "Done", "Failed" (Geist 12; the first
  two inkMuted). Output when open: mono 11.5 ink, as today. \`IrisThinkingBubble\`: the non-bare pill becomes
  \`IrisGlassBox(borderRadius: full)\` at height 30 with 12 across; the entry \`SpringBuilder\` uses \`IrisSprings.pop\`.
  \`SurfaceBlock\`: its outermost decoration becomes \`IrisGlassBox\` radius 28; nothing inside changes.
- [ ] **Step 4:** Run the three files - PASS apart from goldens. \`flutter analyze\` clean.
- [ ] **Step 5: Commit** \`feat(chat): glass tool cards, the thinking pill in glass\`

### Task 4: Decision, failed and offline; the queue tray and the context strip

**Files:**
- Modify: \`lib/design/components/needs_you_card.dart\` (\`NeedsYouCard\`, \`NeedsYouActions\`),
  \`lib/features/chat/decision_cards.dart\` (\`ApprovalCard\`, \`ClarifyCard\`), \`lib/design/components/primitives.dart\`
  (\`IrisCard\` accent alpha), \`lib/features/chat/transcript_view.dart\` (\`_FailedCard\`, \`_OfflineMarkerLine\`),
  \`lib/features/chat/queue_tray.dart\`, \`lib/features/chat/composer.dart\` (\`ContextStrip\` only),
  \`lib/features/chat/chat_screen.dart\` (\`_decisionCard\`: the card in the footer is \`IrisPlane.overlay\`)
- Test: \`test/design/needs_you_card_test.dart\`, \`test/features/chat_widgets_test.dart\`, \`test/features/queue_tray_test.dart\`,
  \`test/features/context_ring_test.dart\`

- [ ] **Step 1: Write the failing tests**

\`\`\`dart
testWidgets('a needs-you card is glass with a needs-you edge, a coloured label and an ink primary', ...);
  // IrisCard radius 28; its border colour == colorFor(waiting).withValues(alpha: .55); no IrisOrb;
  // eyebrow 'Needs you · unlock' fontSize 13 w500 colorFor(waiting), not mono; title 16 w500 ink;
  // primary action fill palette.ink, label inkInverse; skip is glass with an ink-muted label
testWidgets('an approval card: label, question, command chip, ink buttons, deny not red', ...);
  // 'Approval needed' 13 w500 waiting colour; the command mono on a chip radius 11;
  // primary IrisButton tone primary; deny tone secondary (no IrisButtonTone.danger in the card)
testWidgets('a failed turn: failed edge, the cross and The turn stopped in the failed colour, ink Retry', ...);
  // no IrisOrb, no _Shake; Retry fill palette.ink; Details glass; the existing retry and retrying expectations kept
testWidgets('the offline marker is a grey 12 line between hairlines', ...);
  // 'Server offline · 10:02' fontSize 12 inkMuted; semantics 'Server offline at 10:02' unchanged
testWidgets('the queue tray is a frosted card, Send next in ink', ...);   // queue_tray_test.dart
testWidgets('the context strip is glass with a needs-you edge and Branch in ink', ...);  // context_ring_test.dart
\`\`\`

- [ ] **Step 2:** Run - FAIL.
- [ ] **Step 3:** \`IrisCard\`'s accent edge alpha .45 -> .55 (home's cards do not use \`accent\`, so this reaches only
  state cards). \`NeedsYouCard\` becomes an \`IrisCard(accent: needs)\` with the label, title and subtitle (15,
  inkMuted) and no orb; \`NeedsYouActions\` keeps 48 high targets, primary \`palette.ink\` fill with \`inkInverse\`
  text (disabled: \`palette.ink.withValues(alpha: .12)\` with inkMuted), skip \`IrisGlassBox\` radius full.
  \`ApprovalCard\`: label 13 w500, question 16 w500, command chip \`palette.ink.withValues(alpha: .06)\` radius 11, deny
  \`secondary\`. \`ClarifyCard\`'s choices: ink primary, glass rest. \`_FailedCard\`: \`IrisCard(accent: failed)\`; a row
  of \`Icons.close\` 16 and "The turn stopped" (13 w500, failed colour), then the cause (15, ink at .9); details on an
  ink-.06 chip; Retry \`palette.ink\` fill, Details glass; retrying keeps the loading orb (22) and grey glass edge.
  \`_OfflineMarkerLine\`: "Server offline · <time>" 12 inkMuted; rules \`palette.ink.withValues(alpha: .12)\`.
  \`QueueTray\`: \`IrisGlassBox(frosted: true)\` radius 28; label 13 inkMuted; "Send next" ink. \`ContextStrip\`:
  \`IrisCard(accent: needs, radius: full)\`, text 13 ink, "Branch" 13 w500 ink.
- [ ] **Step 4:** Run the four files - PASS apart from goldens. \`flutter analyze\` clean.
- [ ] **Step 5: Commit** \`feat(chat): decision and failed cards as glass with a coloured edge\`

### Task 5: The composer pill and its one action

**Files:**
- Modify: \`lib/features/chat/composer.dart\` (\`Composer.build\`, \`_SendButton\`, \`_StopButton\`, \`_ModeButton\`,
  \`_MicButton\`, \`_VoiceButton\`, \`_AttachButton\`, \`_VoiceTags\` carets)
- Test: \`test/features/chat_widgets_test.dart\`, \`test/features/voice_entry_test.dart\`,
  \`test/features/dictation_ui_test.dart\` (the mic tests only)

**Interfaces:**
- Consumes: nothing new. \`Composer\`'s constructor is unchanged, so \`ChatScreen\` needs no edit here.
- Produces: \`enum ComposerAction { mic, send, stop, busy }\` and
  \`ComposerAction composerActionFor({required bool running, required bool canSend, required bool busyGlyph,
  required bool hasMic})\` in \`composer.dart\` (pure, so the rule is tested without pumping).

The action rule (\`busyGlyph\` is today's \`busyKind != null\`):

| running | canSend | result |
|---|---|---|
| no | no | \`mic\` when there is dictation, else \`send\` (disabled) |
| no | yes | \`send\` |
| yes | no, or a slash command that is not /queue or /steer | \`stop\` |
| yes | yes | \`busy\` (the queue, steer or interrupt glyph, its word before it) |

- [ ] **Step 1: Write the failing tests**

\`\`\`dart
test('the action follows the field and the turn', () {
  expect(composerActionFor(running: false, canSend: false, busyGlyph: false, hasMic: true), ComposerAction.mic);
  expect(composerActionFor(running: false, canSend: false, busyGlyph: false, hasMic: false), ComposerAction.send);
  expect(composerActionFor(running: false, canSend: true, busyGlyph: false, hasMic: true), ComposerAction.send);
  expect(composerActionFor(running: true, canSend: false, busyGlyph: false, hasMic: true), ComposerAction.stop);
  expect(composerActionFor(running: true, canSend: true, busyGlyph: false, hasMic: true), ComposerAction.stop);
  expect(composerActionFor(running: true, canSend: true, busyGlyph: true, hasMic: true), ComposerAction.busy);
});
testWidgets('the pill: frosted, 56 high, radius 28, + then the field then voice then the action', ...);
  // IrisGlassBox(frosted: true) borderRadius circular(28); height 56 at one line; left 16 and right width-16;
  // getCenter order: 'Attach' < field < 'Talk hands-free' < 'Dictate'; hint 'Message Iris…' 15 inkMuted
testWidgets('the empty action is the mic; typing makes it send and moves voice aside', ...);  // Review Focus 4
  // empty: semantics 'Dictate' on a 40 ink circle (44 hit), no 'Send'; enterText: 'Send', no 'Dictate',
  // no 'Talk hands-free'; clear the field: 'Dictate' and 'Talk hands-free' back
testWidgets('a dictation result in the field shows send; sending clears back to the mic', ...);
testWidgets('offline and empty: a disabled mic that says Needs your server', ...);              // Review Focus 4
testWidgets('without dictation the empty action is a disabled send', ...);
testWidgets('while running: Stop, then the mode glyph with its word in grey Geist', ...);
  // stop: semantics 'Stop', ink circle; typed with BusyMode.queue: 'Queue' text fontSize 12 inkMuted not mono,
  // the glyph's colour palette.inkInverse on palette.ink; replaces the 'typed text shows the $label glyph and tag'
  // expectations (the word is now 'Queue', 'Steer', 'Interrupt')
testWidgets('no accent anywhere in the composer', ...);
  // walk every Icon, Text, DecoratedBox and SendGlyph under Composer in each state: none uses palette.accent
\`\`\`

  Update the existing tests that assert the old layout ("text turns it into Send, with the mic still to its left",
  "the mic is a 44 pt square that sits left of the action", "voice button when voice mode and empty", "the mic shows
  while the field is empty", "the busy-mode button is a 44 pt target") to the new rule; keep their names where the
  behaviour they name still holds.
- [ ] **Step 2:** Run the three files - FAIL.
- [ ] **Step 3:** Build the pill: \`IrisGlassBox(frosted: true, borderRadius: BorderRadius.circular(28))\` (round at
  one line, the approved radius-28 box when the field grows), min height 56, \`Row(crossAxisAlignment: end)\` so the
  buttons stay on the last line: the 44 "+" (inkMuted 20), the field (\`Expanded\`, 15, 1 to 5 lines, cursor ink), the
  44 voice-mode target (\`Icons.graphic_eq\` 20 inkMuted, shown while the field is empty, there are no attachments, the
  turn is idle, voice mode is on and online; it fades out over 220 ms when typing starts), then one action circle (40,
  \`palette.ink\`, glyph \`inkInverse\`: \`Icons.mic_none\` 20 for mic, \`SendGlyph\` send, stop or the busy kind) in the
  existing \`AnimatedSwitcher\` slot. \`_MicButton\`, \`_SendButton\`, \`_StopButton\`, \`_ModeButton\` collapse into one
  private \`_ActionButton(kind, onTap)\`; semantics labels stay "Dictate", "Send", "Stop" and the busy hints. The
  "+" stays hidden while running or recording, as today. The first-run tags now point at the action (right,
  "Tap to dictate", caret 23 from the right) and the voice button ("Talk hands-free", caret 67). Delete the old border
  that took the state colour.
- [ ] **Step 4:** Run the three files - PASS. \`flutter analyze\` clean.
- [ ] **Step 5: Commit** \`feat(chat): the composer pill; one action button for dictation and send\`

### Task 6: Under the pill, and the composer's other states

**Files:**
- Modify: \`lib/features/chat/composer.dart\` (\`_ModelChip\`, \`_ContextRing\`, the attachments row, the slash
  suggestions, offline dimming)
- Test: \`test/features/chat_widgets_test.dart\`, \`test/features/context_ring_test.dart\`, \`test/features/attachment_ui_test.dart\`,
  \`test/features/chat_screen_test.dart\`

- [ ] **Step 1: Write the failing tests**

\`\`\`dart
testWidgets('under the pill: the model on the left, the percentage then the ring on the right', ...);
  // a row 32 high below the pill's bottom, outside any IrisGlassBox; model text 13 inkMuted, not mono, with
  // Icons.keyboard_arrow_down; '34%' fontSize 12 inkMuted left of an IrisRing (size 20, colour inkMuted);
  // tapping the model opens the model sheet; tapping the ring opens the context sheet (each >= 44 hit)
testWidgets('the percentage always shows; at 90% it and the ring take the needs-you colour', ...);
  // replaces 'the percentage stays hidden under 50%' and 'from 50% the label shows in mono'
testWidgets('attachments sit as glass chips just above the pill', ...);
  // chips' bottom <= pill top - 8; not inside the pill; '5 / 5 files' in 12 inkMuted at the limit
testWidgets('slash suggestions float in a frosted card above the pill', ...);
testWidgets('offline: the pill dims; model, voice and dictation say Needs your server', ...);
  // pill Opacity .6; model tap does nothing and has hint 'Needs your server'
testWidgets('five lines of text: the pill grows, the newest entry stays above it', ...);   // Review Focus 2
testWidgets('a long model name at 320 pt and 200% text ellipsises; the ring keeps its place', ...);  // Review Focus 5
\`\`\`

- [ ] **Step 2:** Run - FAIL.
- [ ] **Step 3:** \`Composer.build\` returns \`Padding(EdgeInsets.fromLTRB(16, 8, 16, 4))\` around a column: the slash
  suggestions (in \`IrisGlassBox(frosted: true)\` radius 20, rows as today with the name in mono), the attachment chips
  (a 52-high horizontal list, 8 above the pill), the first-run tags, the pill or the recording bar, then the under-row:
  \`SizedBox(height: 32)\` with 12 inset, the model selector (\`Flexible\`, Geist 13 inkMuted, one line, chevron) left and
  the context (percentage 12, 6, \`IrisRing\` 20) right. Ring and percentage \`inkMuted\` under 90%,
  \`colorFor(AgentState.waiting)\` from 90%. Offline: the pill at opacity .6; the existing tooltips and hints stay.
  The under-row shows while recording too (the mockup keeps it).
- [ ] **Step 4:** Run the four files - PASS apart from goldens. \`flutter analyze\` clean.
- [ ] **Step 5: Commit** \`feat(chat): model and context under the composer; chips, suggestions, offline\`

### Task 7: The recording bar

**Files:**
- Modify: \`lib/features/chat/composer.dart\` (\`_RecordingBar\`)
- Test: \`test/features/dictation_ui_test.dart\`

- [ ] **Step 1: Write the failing tests** (replacing the 72-high bar and 46 orb tests)

\`\`\`dart
testWidgets('dictating turns the pill into the recording bar: cancel, red dot, time, level, done', ...);
  // the same frosted pill, 56 high; left to right: 'Cancel recording' (44, Icons.close inkMuted), an 8 pt dot
  // coloured colorFor(AgentState.failed), '0:07 / 2:00' Geist 13 inkMuted (tabular figures), a level meter
  // (key 'recording-level'), 'Stop recording' as a 40 ink circle with Icons.check in inkInverse
testWidgets('the level meter follows the level, held in range', ...);         // the existing range test, new widget
testWidgets('under reduced motion the level changes at most four times a second', ...);
testWidgets('transcribing: Transcribing… in grey, the done slot empty', ...);
testWidgets('320 pt and 200% text: nothing overflows', ...);
\`\`\`

- [ ] **Step 2:** Run - FAIL.
- [ ] **Step 3:** The level meter is a \`CustomPaint\` of 18 bars (3 wide, 3 apart, heights 4 to 20, inkMuted) inside a
  \`RepaintBoundary\`, repainting from the existing \`_level\` notifier (\`repaint: _level\`): the newest level enters at
  the right and the rest shift left. The listening voice orb leaves the bar. The cap and reduced-motion throttling stay.
- [ ] **Step 4:** Run - PASS. \`flutter analyze\` clean.
- [ ] **Step 5: Commit** \`feat(chat): the recording bar in the pill\`

### Task 8: A new chat

**Files:**
- Modify: \`lib/features/chat/chat_screen.dart\` (\`_EmptyConversation\`)
- Test: \`test/features/chat_screen_test.dart\`

- [ ] **Step 1: Write the failing test**

\`\`\`dart
testWidgets('a new chat: the orb at 110, the serif line, three glass suggestions', ...);
  // IrisOrb size 110; 'What should we\nwork on?' serif 30; each suggestion an IrisCard radius 28 with text 15 ink
  // and Icons.north_east inkMuted; tapping one sends it (existing expectation); the block sits between the header
  // pill and the composer at 320 pt and 200% text without overflow
\`\`\`

- [ ] **Step 2:** Run - FAIL.
- [ ] **Step 3:** Suggestions become \`IrisPressable(scale: .97)\` around \`IrisCard\`; 12 apart, 24 under the serif
  line; the scroll view pads by the two extents from Task 1.
- [ ] **Step 4:** Run - PASS. \`flutter analyze\` clean.
- [ ] **Step 5: Commit** \`feat(chat): a new chat in glass\`

### Task 9: Send, think, arrive

**Files:**
- Modify: \`lib/features/chat/chat_screen.dart\` (\`_ChatScreenState\`: the settled set, \`_body\`),
  \`lib/features/chat/transcript_view.dart\` (\`TranscriptEntry.arriving\`, \`_AssistantBlock\`'s bubble exit),
  \`lib/design/components/markdown.dart\` (\`IrisMarkdown.riseIn\`)
- Create: \`lib/design/components/arrive.dart\` (\`SendRise\`, \`RiseIn\`)
- Test: \`test/design/arrive_test.dart\` (create), \`test/features/chat_screen_test.dart\`

**Interfaces:**
- Produces: \`class SendRise extends StatefulWidget { const SendRise({required Widget child}); }\` (height opens from 0
  while the child rises 70 px from .9 anchored bottom right and fades in, on \`IrisSprings.move\`; a cut under reduced
  motion); \`class RiseIn extends StatefulWidget { const RiseIn({required Widget child, Duration delay = Duration.zero}); }\`
  (opacity 0 to 1 and 6 px up over 350 ms on \`IrisCurves.standard\` after \`delay\`; a cut under reduced motion);
  \`TranscriptEntry.arriving\` (\`bool\`, default false); \`IrisMarkdown.riseIn\` (\`bool\`, default false).

- [ ] **Step 1: Write the failing tests**

\`\`\`dart
// arrive_test.dart
testWidgets('SendRise rises from 70 below at .9 and opens its height', ...);
  // pump(0): Transform dy 70, scale .9, alignment bottomRight; height factor 0; by 600 ms dy 0, scale 1, full height
testWidgets('RiseIn fades up 6 px after its delay', ...);       // delay 90 ms: at 80 ms opacity 0; at 440 ms 1, dy 0
testWidgets('both are cuts under reduced motion and leave no ticker', ...);
  // themed(motion: true) with MediaQuery(disableAnimations: true): rests at pump(0); tester.binding.hasScheduledFrame false
// chat_screen_test.dart
testWidgets('your sent message rises; the rest of the transcript does not', ...);
  // open a chat with history (pumpAndSettle), send 'hi': exactly one SendRise, around 'hi'
testWidgets('opening a chat, Show earlier messages and a re-resume draw everything at rest', ...);  // Review Focus 3
  // no SendRise or RiseIn after open; tap 'Show earlier messages': still none; simulate reconnect (the
  // chat_offline_test helper) and re-resume: none
testWidgets('a rebuild does not replay an arrival', ...);
  // send, settle, trigger a rebuild (state change): the bubble has no SendRise now
testWidgets('the reply's blocks fade up 90 ms apart; the thinking pill fades out', ...);
  // a reply arriving in one event with two paragraphs: two RiseIn, delays 0 and 90 ms; the bubble's Opacity
  // goes to 0 over 220 ms
testWidgets('a streamed reply's later blocks fade up as they arrive', ...);  // a second paragraph streamed later: delay 0
\`\`\`

- [ ] **Step 2:** Run - FAIL.
- [ ] **Step 3:** \`_ChatScreenState\` keeps \`final Set<String> _settled\`: when the chat first reaches
  \`ChatPhase.ready\`, and whenever \`loadEarlier\`, a re-resume or a reopen replaces the items, every current id is
  added before the frame that draws them. In \`_body\`, an item whose id is not in \`_settled\` is built with
  \`arriving: true\` and its id is added in a post-frame callback (so the next build draws it at rest).
  \`TranscriptEntry\` wraps an arriving \`UserTurn\` in \`SendRise\` and passes \`riseIn: arriving\` to the reply's
  \`IrisMarkdown\`. A reply that is arriving keeps \`riseIn\` for its whole life on screen, so blocks streamed later rise
  too. \`IrisMarkdown\` wraps each block it builds in \`RiseIn\` when \`riseIn\` is set, keyed by block index so an existing
  block never remounts; the delay is 90 ms times the number of blocks that mounted before it in the same frame
  (count per frame with \`SchedulerBinding.instance.currentFrameTimeStamp\`). The thinking bubble's exit in
  \`_AssistantBlock\`: an \`AnimatedSwitcher\` with a 220 ms fade out and no fade in (the text is the incoming child).
  \`PendingTurn\`'s pop comes from Task 3. Nothing here touches the route (10.3's open and Step back stay).
- [ ] **Step 4:** Run both files, then \`flutter test --exclude-tags live\` - only goldens fail. \`flutter analyze\` clean.
- [ ] **Step 5: Commit** \`feat(chat): send rises, replies fade up\`

### Task 10: Goldens, gallery, design language

**Files:**
- Modify: \`test/design/screens_golden_test.dart\` (chat cases), \`test/design/welcome_demo_golden_test.dart\` (demo
  chat), \`test/features/genui/\` goldens that show a transcript, \`lib/features/design_gallery/\` (a "Chat" entry: your
  bubble, a steer, a reply with a code block, tool cards running, done and failed, the thinking pill, an approval
  card, the composer empty, typed and running), \`docs/design-language.md\` (the chat: glass bubbles, one action, the
  send and arrive motion; continuous motion only in the orb, the thinking bubble and the lit edge; confirm 10.1's
  sentence about the bubble carrying motion in the transcript is there, and add it if not)
- [ ] Run \`flutter test --exclude-tags live\` and note every failing golden.
- [ ] \`flutter test --update-goldens\` on those files; open each changed chat golden and check it against
  \`chat-v1.html\` and \`chat-v3.html\` (frosted header pill, glass bubbles, no accent, no mono outside code, the pill
  and the row under it). Delete the \`failures/\` images. Add no golden the files did not have, except the gallery's.
- [ ] \`flutter test --exclude-tags live\` - all pass; \`flutter analyze\` - No issues found.
- [ ] **Commit** \`test(chat): goldens, gallery and design language for the new chat\`

### Task 11: Device pass

With the user, on the Moto G45 (release APK; see FD5's journal for installing over the debug-signed build), and the
Pixel 9 emulator if the phone is not to hand. Frame times from \`adb shell dumpsys gfxinfo com.iflotech.iris framestats\`
(or \`SurfaceFlinger --latency\` as in HM5). Record pass or fail for each in the log:

- [ ] Scroll a long thread under the frosted header and composer: no frame over 17.5 ms. (The blur over moving content
  is new here; if it drops frames, record the numbers and stop: the fix is a decision for the user.)
- [ ] Send: the bubble rises and the transcript glides; the reply's lines fade up; nothing replays on reopening.
- [ ] 10.1's checks (its Task 6): the bubble pops in under "Iris" and waves; a tool turn shows the scan in the tool
  card; the reply takes over from the bubble and the caret follows; reasoning opens only on tap, then "Thought
  process" toggles it; light mode shows the bubble; reduced motion holds three still dots; an approval keeps its colour.
- [ ] Composer: the mic becomes send as you type and back when cleared; voice mode steps aside and returns; dictation
  shows the recording bar and its level; long text grows the pill; the keyboard carries it.
- [ ] **Carried from 10.3:** card-to-chat open and Step back on the G45: no frame over 17.5 ms. If still over, stop and
  log \`blocked\`: the next step is a \`SnapshotWidget\` over home while the route moves, on **Opus**.
- [ ] **Carried from 10.3:** the lit edge's repaint cost with a running chat on home (raster time with and without it).
- [ ] Light and dark; 200% text; TalkBack reads the header, the action button and the under-row.
- [ ] Fix anything that fails with a test first, then commit (\`fix(chat): ...\`).

### Task 12: Final review and PR

- [ ] Read \`git diff origin/feat/push...HEAD -- lib\` against the spec's Chat section and this plan's Global
  Constraints and Review Focus, inline (no subagents). Fix gaps, each with a test that fails first.
- [ ] \`flutter test --exclude-tags live\` and \`flutter analyze\` once more.
- [ ] Ask the user whether to push and open the PR (into \`feat/push\`, as #51 was). Do neither until they say so.

## Segments and models

| Segment | Tasks | Model | Why |
|---|---|---|---|
| CH1 | 1 to 4 | **Sonnet** | The floating ends, header, bubbles, tool and decision cards: restyling with every value pinned here |
| CH2 | 5 to 8 | **Sonnet** | The composer's pill, action rule, under-row, recording bar and the new chat |
| CH3 | 9 | **Opus** | Send, think and arrive in a reversed list: motion that must never replay on history (run book: Opus for what the plan marks delicate) |
| CH4 | 10 | **Haiku** | Goldens, gallery entry, design-language lines (10.1's B2 folded in) |
| CH5 | 11 | **Sonnet** | Device pass with the user (10.1's B3 and 10.3's carried items folded in) |
| CH6 | 12 | **Opus** | Whole-branch review, then the PR |
