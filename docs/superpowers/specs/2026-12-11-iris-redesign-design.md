# Iris redesign: design

Date: 2026-12-11. Phase 10 (replaces "Fluid Iris"; see `plans/2026-11-17-next-phases-run.md`). Status: written after a
brainstorm with browser mockups; approved by the user on 2026-12-11.

Mockups (local, git-ignored): `.superpowers/brainstorm/186-1796934171/content/` — `home-direction.html`,
`glass-dark.html`, `motion-feel.html`, `back-anim.html`, `card-status.html`, `type.html`, `settings-pages.html`. Values
below are taken from them.

## Intent

The user finds Iris cluttered and too colourful. They want the whole app, not just the chat, to look **simple but
beautiful** and to **feel smooth**: generous space, rounded containers in Apple's current rounded style, every chat in
the history as its own rounded card, and motion that is calm and physical when the app opens, when screens open and
close, when messages arrive, and when you scroll and tap. They asked for the standards in the `mobile-app-ui-design`
skill (installed 2026-12-11) to be the bar: one family (two at most), few sizes and weights, 8-point spacing, colour
used sparingly so it means something, soft tinted shadows, primary actions in the thumb zone.

## Goals

- One visual system, **glass**, used by every screen: translucent rounded surfaces on a quiet page.
- Less on every screen: fewer typefaces, almost no mono, no state colour except where state matters.
- Smooth: Calm springs everywhere, a launch sequence, a chat card that grows into its chat, a quiet way back, taps that
  give, messages that rise and replies that arrive.
- A running chat is visible from the list at a glance.
- Settings becomes a short list of sections, each its own page.

## Non-goals

- Themes. The ten skins stay in the code but the UI offers only Graphite (dark) and its light counterpart until a
  later themes phase, which the user wants and will design separately.
- New features or server work. Everything here uses data the app already has. In particular the list does not say
  which tool a running chat is using (the user: "Working is enough").
- Changing the orb (see Constraints).
- Home-screen widgets, notifications' own look, tablets.

## Anti-goals

- Blurring every card in a scrolling list. It is the costliest thing Flutter draws, and on a plain background it looks
  no different from translucency. Smoothness is the point; glass that stutters has failed.
- Colour creeping back in as decoration. If a colour does not say "working", "needs you", "starting" or "failed", it is
  grey.
- Motion that bounces, or that makes the person wait. Calm means it settles, quickly.
- A screen that looks new next to one that looks old for longer than one subphase.

## Constraints

- **The orb is untouched.** Its look, its glow and the circular loader that runs round it while connecting stay exactly
  as today, on home and wherever else it appears (`lib/design/components/iris_orb.dart`).
- **The thinking bubble (10.1, B1, built)** is kept: grey wave and scan, reasoning behind a tap. It sits inside the
  new look; its pill becomes a glass pill.
- Reduced motion is honoured everywhere: every transition becomes an immediate cut or a short fade, and no continuous
  animation runs (orb, bubble, lit edge all hold still).
- Accessibility guarantees in `docs/design-language.md` (contrast, 44 pt targets, 200% text, insets, screen readers,
  320 pt) still hold and their tests still pass.
- Android and iOS, phones only. Performance is checked on the Moto G45 (the weakest target).
- No new packages unless a plan shows the platform cannot do it.

## What the user decided

| Topic | Decision |
|---|---|
| Overall look | **B · Glass**: frosted, translucent rounded surfaces |
| Dark | **Graphite**: charcoal page, smoked neutral glass, the orb the only colour |
| Themes | Later, a separate phase; Graphite for now |
| Home | Keep the orb (unchanged) and the top bar; each chat its own rounded card |
| Motion | **Calm**: springs settle with no overshoot |
| Going back from a chat | **Step back**: the chat eases down and fades, home comes forward |
| Running chat on a card | **Lit edge**: the card's edge glows softly in the state colour and breathes, with the word on the right; "Working" is enough |
| Lettering | **Serif for the one title line, Geist for everything else**; mono leaves the interface |
| Settings | Each section a button in a list, opening **its own page**, which **slides in** |
| How to build it | **Foundation first, then area by area** |

## Approaches considered

1. **Foundation first, then area by area (chosen).** Tokens and shared components first, then each area adopts them.
   Every step ships finished; later steps reuse the pieces, so the app stays consistent.
2. Screen by screen without a shared foundation. Faster first screen, but each screen invents its own glass and
   spacing, and the early ones get redone. Works against the consistency the user wants.
3. Everything at once. Never half old, half new, but one enormous change that is hard to test or check on a phone, and
   nothing ships until all of it does.

## Design

### Surfaces (glass)

Two kinds of glass, because blur only shows when something moves underneath:

- **Glass** (cards, groups, bubbles, segmented controls, icon tiles, tool cards): no blur. Graphite values: fill white
  at 5.5%, 1 px border white at 8%, a 1 px inner top highlight white at 8%, and a soft drop shadow (0, 8, blur 24, black
  at 35%). The person's message bubble is a little brighter: fill and border white at 10%.
- **Frosted glass** (anything that floats over moving content: the composer, the chat header pill, the home top bar's
  pills and button when content scrolls under them, sheets, the settings page's top area while scrolled): the same
  fill and edge plus a background blur of about 26. Few of these are on screen at once.

The page behind is Graphite: a top-to-bottom fall from `#17171C` to `#0E0E12`.

**Light (approved 2026-12-11 in `foundation-sheet.html`):** the light glass from the first mockup: a pale page with a
faint, cool grey-blue wash (not violet, so the orb stays the only colour), white glass cards, soft shadows tinted to
the page's hue rather than grey.

These become tokens: a new glass surface type in `lib/design/tokens/` (fill, border, highlight, shadow, blur flag) read
by every component, replacing ad-hoc `BoxDecoration`s. `IrisDepth` and its rule ("depth says what can be dismissed")
are rewritten to match; `docs/design-language.md` is rewritten for the new system.

### Shape and space

- Radii: chat cards and tool cards 28; settings groups 26; segmented controls and pills full; icon tiles 11; the
  person's bubble 22, 22, 8, 22 (steer keeps its dashed outline); sheets 32.
- 8-point spacing (multiples of 4 for small gaps): page side margin 16, gap between cards 12, card padding 20 by 16,
  section label to content 8 to 12, between sections 24.
- Primary actions stay in the thumb zone: the composer floats at the bottom of home and chat.

### Lettering

- **Instrument Serif italic** for the one title line of a screen: the home greeting ("Good evening.", about 34) and
  each page's title ("Settings", "Appearance", about 40).
- **Geist** for everything else, two weights only (regular and medium) and four sizes: 16 (card titles, row titles),
  15 (body, messages), 13 (secondary lines, section labels, sentence case, not tracked capitals), 12 (state words,
  small meta).
- **Mono** only inside the transcript, for code, tool names and tool output. Everything the app says on its own
  behalf (times, counts, model names in settings, the server name) is Geist.

### Colour

- Grey by default. Text hierarchy by opacity: 100% titles, about 90% body, 50 to 60% secondary.
- The orb keeps its own colours.
- State colour appears in exactly these places: the lit edge on a running chat card (amber Working, red Needs you,
  cool blue Starting), the "needs you" decision cards, failed cards and the failed tool cross. All from the palette's
  existing state roles, so a later theme can retune them.
- The send button is the brightest thing on the composer (near-white on Graphite), not coloured.

### Motion

One spring, **Calm**: critically damped (no overshoot). Three speeds, from the mockups' settle times: **move** about
0.55 s (screens, cards, lists), **pop** about 0.35 s (things appearing), **press** about 0.25 s (touch feedback). These
replace or retune `IrisSprings` in `lib/design/tokens/motion.dart`.

| Moment | Motion |
|---|---|
| App opens | Home fades in; the orb grows in from 40% (pop); the greeting rises 14 px; then the top bar, section label, cards and composer rise 26 px in turn, about 45 ms apart |
| Tap anything | Presses to 96 to 97% and springs back on release |
| Open a chat | The card grows into the chat screen: the chat is revealed from the card's rectangle and corner radius out to the full screen, while home scales to 94% and blurs a little behind it |
| Back from a chat | **Step back**: the chat drops 40 px, scales to 96% and fades; home returns from 94% and un-blurs |
| Send | The person's bubble rises from the composer (from 70 px below, 90% scale, anchored bottom right); everything above glides up to make room |
| Agent working | The thinking bubble pops in (pop, from 60%) |
| Reply arrives | The bubble fades out; the reply's lines fade up 6 px into place in turn, about 90 ms apart |
| Settings page | **Slides in** from the right over the list, which moves 28% left and dims; back reverses it and follows the edge swipe |
| Inside a settings page | Its title, line and groups rise in turn as it opens; segmented thumbs spring to the choice; switch knobs stretch about 25% as they travel |
| Running chat card | The lit edge breathes over 2.4 s |
| Scroll | Native: bounce on iOS, stretch on Android |

Continuous motion is allowed in three places only: the orb, the thinking bubble, and the lit edge.
`docs/design-language.md` says so.

### Home

From the top: status bar; the top bar (profile pill and the settings button, in glass); the orb (unchanged) and the
serif greeting with one grey line under it ("Iris is ready · demo.iris"); the Sessions, Scheduled and Tasks control
(when the server has automations) as a glass segmented control like the settings one; "Recent"; the chat cards; an
Archived entry at the end; the floating frosted composer.

- **Chat card:** title (16, medium), one grey line (time and source, e.g. "2h ago · Telegram"), a chevron. No orb on
  the card, no message count.
- **Running card:** the lit edge in its state colour and the word (Working, Needs you, Starting) on the right, in
  place of nothing; the time line stays.
- **Removed from home:** the usage bar (moves to Settings, Usage), mono text.
- **Search (my call):** a search button in the top bar beside settings opens the search field in place, instead of a
  permanent search bar taking a row.

**Approved in mockups (HM-mock, 2026-12-12, `home-v3.html`).** Values for the 10.3 plan:

- **Top bar:** the profile pill (glass, grey initial avatar, "Profile" 12 over the name 15 medium, a chevron when there
  are several profiles), then in demo mode a grey glass "Demo" chip (not coloured), then on the right two 44 pt glass
  circle buttons: search and settings. Side margin 16.
- **Hero:** the orb (unchanged) at its current size beside the serif greeting (about 34) and one grey 13 line:
  "Iris is ready · <server host>" (the user chose the server name; the conversation count leaves home). Tapping the
  line still opens the connection details.
- **Tabs:** Sessions, Scheduled, Tasks as the glass segmented control, under the hero, as today.
- **Sections:** "Pinned" then "Recent", labels 13 medium grey, 24 above and 10 below; cards 12 apart. **No Live
  section** (the user's choice): a running chat stays where it is in its section and only the lit edge and its word
  mark it.
- **Card:** glass, radius 28, padding 16 by 20; title 16 medium on one line; grey 13 line (time and source, no message
  count); a chevron, or a pin icon on a pinned card. Running: the lit edge breathing over 2.4 s and the state word (12
  medium, state colour: Working amber, Needs you red, Starting blue) before the chevron. Press: 96.5%. Held under its
  action sheet: 101.5% with a brighter edge.
- **Archived:** a glass row at the end, 24 above, a grey archive icon on an 11-radius tile, "Archived", a chevron.
- **Composer:** frosted, fully rounded, 56 high, 16 from the sides and 22 above the bottom inset: a grey plus, "Ask Iris
  anything…" in grey, and a 40 pt near-white send circle (near-black on light). The whole bar opens a new chat, as
  today.
- **Scrolled:** once the hero has scrolled under it, the top bar turns frosted with a hairline under it and the
  connection folds into its middle as a dot and word, both grey unless the link is in trouble (then its state colour).
- **Search:** the search button replaces the top bar's row with a frosted field (search icon, query, clear) and
  "Cancel". Under it, the profile scope (This profile, All profiles) as a two-part segmented control when there are
  several profiles; recent searches as glass chips with "Clear"; results as the same cards, the match underlined, not
  coloured.
- **Loading:** glass cards with grey bars where the title and line will be. **Empty and error:** a glass card holding
  the title and message (and Try again for the error).
- **Motion:** launch, card-to-chat open and Step back as in the Motion table, played in the mockup and approved.
- **System bars** (carried from 10.2's device pass): transparent status and navigation bars, icons following light and
  dark.

### Chat

- Header: a frosted pill with back, the small orb, the title and the state's word under it.
- The person's messages: brighter glass bubbles on the right.
- Iris's replies: text on the page under the name "Iris", as built in B1 (no bubble).
- Thinking bubble, scan bar on tool cards, grey caret: as built in B1, the pill in glass.
- Tool cards, attachment chips, generated displays' outer frame: glass.
- Needs-you and failed cards keep their colour.
- Composer: frosted, floating, rounded fully; the model chip and buttons inside it in quiet glass.

**Approved in mockups (CH-mock, 2026-12-12, `chat-v1.html` and `chat-v3.html`).** Values for the 10.4 plan:

- **Header:** a frosted pill floating over the transcript, 16 from the sides, 56 high: back (44 pt), the small orb
  (unchanged, about 26), the title (15 medium, one line) over the state word (12 medium; grey when Ready, the state
  colour when Working, Needs you, Starting, Failed or Offline), and the More button. The transcript scrolls under it. A
  branched chat says "Branched from <parent>" in one grey 12 line under the pill, the parent's name underlined.
- **Your bubble:** brighter glass (Graphite: fill and border white at 10%; light: white with the page-tinted shadow),
  radius 22, 22, 8, 22, padding 12 by 16, at most 78% wide. A steer keeps its dashed outline with no fill; its tag
  ("Steered", "From queue", "Waiting for next step") is Geist 12 grey in sentence case, not mono capitals.
- **Iris's reply:** "Iris" (13 medium grey) then text on the page, 15 at about 90% ink. Links and inline code are ink,
  not the accent: links underlined in a faint line, inline code mono on a faint grey chip. Code blocks are glass,
  radius 20, the language and Copy in Geist 12 grey above mono 12.5. "Thought process ›" is a grey 13 link.
- **Tool card:** glass, radius 28, padding 12 by 16; an 11-radius grey tile (32) holding the check, the scan (running)
  or the cross; the tool name in mono 13 over its arguments in mono 11.5 grey, one line; the status word in Geist 12:
  "Running", "Done" grey, "Failed" and the cross in the failed colour. Tap to open the output, as today.
- **Thinking bubble:** B1's wave and scan unchanged, in a glass pill.
- **Needs-you and failed cards** (the user's choice: coloured edge): glass, radius 28, padding 16 by 20, the edge in the
  state colour at about 55% (home's lit edge without the breathing); the label ("Approval needed", "Needs you · sudo",
  "The turn stopped" with its cross) in the state colour; the question 16 medium; a command in mono on a faint grey
  chip; buttons in ink (primary near-white on Graphite, near-black on light; the rest grey glass).
- **Offline marker:** a grey 12 line between two hairlines ("Server offline · 10:02").
- **Composer** (the user's layout, replacing the two-row box):
  - A frosted pill, fully rounded, 56 high, 16 from the sides: **+** (attach), the field ("Message Iris…"), the
    **voice-mode button** (an equaliser icon; starts a call), and **one action button** (40 pt, near-white on Graphite,
    near-black on light).
  - The action button is **dictation (mic) while the field is empty and send once there is text**. There is no
    separate mic button.
  - **Under the pill**, outside the glass, one row 32 high: the **model selector** on the left (grey 13, the model name
    and a chevron; taps open the model sheet) and the **context usage** on the right: the **percentage, then the ring**
    (grey 12; taps open the context sheet).
  - Typing: the voice-mode button steps aside and comes back when the field is empty. Long text: the pill grows into a
    radius-28 box, the buttons stay on the last line. While Iris replies: the action is Stop; once you type, it is the
    queue or steer glyph with its word ("Queue", "Steer", Geist 12 grey) before it. Dictating: the pill becomes the
    recording bar (cancel, red dot, time, level, done). Attachments: glass chips just above the pill. Offline: the pill
    dims; model, voice mode and dictation are disabled, as today. The queue tray is a frosted card above the composer.
- **New chat:** the orb (unchanged, 110), the serif "What should we work on?" (about 30), three suggestions as glass
  cards, radius 28.
- **Motion:** send, think and arrive as in the Motion table, played in `chat-v1.html` and approved: the bubble rises
  from 70 px below at 90%, anchored bottom right; the thinking pill pops from 60%; the reply's lines fade up 6 px about
  90 ms apart; reduced motion cuts all of it.
- **Carried from 10.3** (device-pass items for 10.4): re-measure card-to-chat open and Step back on the G45 (try a
  `SnapshotWidget` over home while the route moves if still over 17.5 ms); measure the lit edge's repaint with a
  running chat.

### Settings

The root page: the serif title, the connection card (the orb and "Connected"), then section buttons in glass groups.
Each button has a grey icon on a glass tile, its name, a one-line summary of what is set inside, and a chevron.

| Group | Sections |
|---|---|
| Iris | Agent, Voice, Notifications |
| Look and feel | Appearance, Usage, Generated displays |
| Server | Server, Iris plugin, Storage |
| (last) | About |

Each section opens its own page that slides in: the serif title, one grey line saying what the page is for, then its
controls in glass groups. Existing settings move as they are (only their look changes):

- **Agent:** profile, default model, effort, what sending does while Iris replies.
- **Voice, Notifications, Generated displays, Storage, Iris plugin:** today's sections, one page each.
- **Appearance:** theme (Graphite only for now), brightness (Light, Dark, System). "Match browser skin" is hidden until
  themes exist (my call).
- **Usage:** today's "Usage on home" screen plus the usage bar that leaves home.
- **Server:** servers, connection details; **Demo** (leave demo) sits here while in demo mode.
- **About:** version, licences, source code.

Sheets (pickers, confirmations) become frosted glass sheets with radius 32.

### Everything else

Voice, onboarding and welcome, connect, profiles, servers, scheduled jobs, tasks, generated displays and their study
screens all adopt the same surfaces, lettering, colour and motion. Each area gets its own browser mockups for the user
to approve before it is built, as this brainstorm did; the voice screen's motion (mic button opening the call, orb mode
changes, call end, captions) is designed in its own subphase.

## Order of work (subphases)

1. **Foundation:** glass, radii, spacing, type and Calm motion tokens; the shared components (glass card, glass group,
   section button row, frosted bar, glass segmented control, switch, sheet, page scaffold with the serif title and the
   slide-in route); light mode; the design gallery shows them all; design language rewritten.
2. **Home and the chat list:** cards, lit edge, launch sequence, the card-to-chat open and Step back.
3. **Chat:** header, bubbles, composer, send and arrive motion, tool cards; folds in the rest of 10.1 (its goldens and
   device pass) and drops the old 10.2 "bubble depth" (its question is answered by glass).
4. **Settings as pages.**
5. **The other screens:** profiles, servers, scheduled, tasks, displays, study, archive, search.
6. **Voice.**
7. **Onboarding:** welcome, connect, plugin install, demo.

Themes follow as their own phase.

## Calls made while writing (the user can overrule any)

- **A skin chosen before this ships** is kept in preferences but not drawn: the app renders Graphite (or its light
  counterpart) until the themes phase gives skins back a meaning.
- **The accent colour** appears only in the orb. Primary buttons, switches and the send button are near-white on
  Graphite (near-black on light), not violet.
- **The rest of 10.1** (B2 goldens, B3 device pass, B4 review) is not run on its own: those goldens would be redrawn by
  the redesign anyway. It is folded into the Chat subphase, which re-runs the bubble's device checks in the new look.
- **The old 10.2 "Bubble depth"** is dropped: its question (a soft shadow round the bubbles) is answered by glass.
- **Home-screen widgets** (Android and iOS) keep their current look; restyling them is not in this phase.
- **Light mode's wash** is grey-blue, not violet (see Surfaces), so the orb stays the only colour; shown for approval in
  the foundation's mockups.

## Left to the builder

- Exact token names and how the glass type is wired through `IrisThemeData`.
- Whether the card-to-chat open uses a custom route with a clip transition or a hero-style shared element, as long as
  it looks like the mockup and holds 60 fps on the Moto G45.
- How the lit edge animates without rebuilding the card each frame.
- Light mode's exact values, shown in the foundation's mockups for approval.
- Icon choices for the settings sections (Material symbols outlined, grey).

## Verification

- Widget tests for every new component, including reduced motion (no ticker) and 200% text.
- The contrast test extended to glass text on Graphite and light.
- Goldens regenerated per subphase, each diff looked at.
- A device pass per subphase on the Moto G45 (and the Pixel 9 emulator): scrolling a long chat list and a long thread
  at 60 fps, the launch, open and back, reduced motion on.
