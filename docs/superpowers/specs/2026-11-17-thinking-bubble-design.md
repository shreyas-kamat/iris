# Thinking bubble: design

Date: 2026-11-17. Phase 10.1 (see `plans/2026-11-17-next-phases-run.md`). Status: approach and look approved by the
user in conversation; this document awaits their read.

## Intent

The user finds the transcript's thinking indicator too colourful: a spinning purple orb, the word "thinking" and a
purple-bordered "Thinking…" card that opens by itself. They want something minimalistic: a small bubble that animates
while the agent thinks or uses tools. They picked option B from four animated mockups
(`.superpowers/brainstorm/1188-1794871657/content/thinking-bubble.html`): the three-dot typing bubble, in one muted grey.

## Goals

- One small grey bubble says "the agent is working" in the transcript. Dots wave while it thinks; a bar scans while a
  tool runs.
- The model's reasoning text is hidden until the person taps for it.
- The transcript loses its state colours, except where the person must act or something failed.

## Non-goals

- The orb on the home screen, conversation list, chat header, composer and voice screens. Unchanged.
- The wider motion pass (message send, screen changes, voice). Those are Phases 10.2 to 10.4.
- Showing the tool's name beside the bubble. The tool card directly beside it already names the tool.

## Anti-goals

- A bubble that keeps a ticker running under reduced motion, or in finished turns scrolled off screen.
- Any new colour. If it needs a hue to be understood, it has failed.

## Constraints

- No new package. Drawn in Flutter with one `AnimationController`.
- Colours come from palette roles only (`inkMuted`, `surface`, `line`), so all ten skins and both brightnesses work.
- Reduced motion (`context.reduceMotion`) shows a still frame and schedules no frames, as `IrisOrb` does.
- `docs/design-language.md` says the orb is the only element allowed continuous motion. This change amends that line:
  inside the transcript the bubble takes over that role.

## Approaches

1. **Hand-drawn Flutter widget on one animation loop (chosen).** Follows the skins automatically, no dependency, testable
   like the orb.
2. Rive or Lottie file. Rejected: a dependency and an asset pipeline for three dots, and it cannot read the palette.
3. Recolour the existing orb grey. Rejected: still a ring, not the bubble the user asked for.

## What the user decided

- Look: option B, three dots in a pill, one muted grey.
- Reasoning: hidden behind a tap, not shown while it thinks.

## Design (my calls unless marked)

### The widget

`IrisThinkingBubble` in `lib/design/components/iris_thinking_bubble.dart`.

| Property | Value |
|---|---|
| Pill | height 30, horizontal padding 12, radius 16, fill `palette.surface`, border `palette.line` at `IrisStroke.hairline` |
| Dots | three, 6 px circles, 5 px apart, `palette.inkMuted` |
| Wave (thinking) | period 1300 ms; each dot lifts 4 px and goes from opacity .4 to 1 during the first 60% of its cycle, peaking at 30%, on a sine ease; dots start 150 ms apart |
| Scan (tool) | a 12 x 6 bar, radius 3, travelling 16 px inside a 28 x 6 track; 1100 ms each way, reversing; curve `Cubic(.4, 0, .2, 1)` |
| Bare variant | no pill, just the dots or bar, for the 28 px tile on a tool card |
| Entry | scale .6 to 1 and opacity 0 to 1 on `IrisSprings.snappy`; can be switched off |
| Reduced motion | three still dots at full opacity (wave) or the bar centred (scan); no ticker; no entry |
| Semantics | "Iris is thinking" or "Iris is using a tool"; a button when tappable |

### Where it appears

The app removes an empty live reply whenever a message is sent or a tool starts (`ChatState._settled`), so there are
stretches where the agent is working and no transcript entry says so. Two places cover every case:

1. **In the live reply** (`_AssistantBlock`, when `live` is non-null):
   - thinking, or writing with no text yet: the wave bubble under the "Iris" name, below any text already written.
   - writing with text: no bubble. The caret shows it, and the caret turns `palette.inkMuted` (was teal).
   - using a tool, or waiting for the person: no bubble (the tool card or the needs-you card carries it).
2. **A trailing row** after the newest entry, drawn by the chat screen, when no live reply exists:
   - thinking: "Iris" and the wave bubble, with the entry animation.
   - using a tool with no running tool card on screen (a generated display): "Iris" and the scan bubble.

The trailing row and the live reply draw the same header and bubble in the same place, so one hands over to the other
without a jump. The live reply's bubble skips the entry animation for that reason.

### What it replaces

- The 20 px orb and the state word beside "Iris" in every assistant header. The header is the name alone.
- The auto-opening purple thoughts card.
- The 24 px amber orb on a running tool card: now the bare scan bar. The card's "running" word turns `inkMuted` and its
  done tick turns `inkFaint`. The failed cross keeps its colour.

### Reasoning

- While the bubble shows and the turn has reasoning text, tapping the bubble opens the text beneath it.
- Otherwise, a turn with reasoning shows a small "Thought process" line (12.5 px, `inkFaint`, chevron) that toggles it.
- The text keeps today's style (13 px, 1.55, italic, `inkMuted`) with no card or border. It always starts closed.
  Height animates over 450 ms on `IrisCurves.standard`, skipped under reduced motion (existing behaviour).

### Colour that stays

"Needs you" cards, failed cards and the failed tool cross keep their colours. Nothing else in the transcript is tinted
by state.

## Left to the builder

- How the wave and scan are painted (three widgets or one `CustomPaint`).
- The exact list-index arithmetic for the trailing row in the reversed `ListView`.
- A known small seam: the wave restarts its cycle when the trailing row hands over to the live reply. Acceptable.

## Verification

- Widget tests: both modes render; reduced motion schedules nothing; tap reveals reasoning; the trailing row's rule.
- Existing golden images that include a transcript or the design gallery are regenerated, each diff looked at.
- A device pass: a real turn with thinking, a tool call and a reply, in dark and light, and once with reduced motion on.
