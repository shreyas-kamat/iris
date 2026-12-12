# Design language

**Aperture.** Iris is the Greek messenger who travels on light — Hermes' counterpart, which is
exactly this app's relationship to the server it talks to. The agent works on a machine in another
room; this is the opening you watch it through.

- **Glass is the surface.** Cards, groups, bubbles, segmented controls and icon tiles are a faint
  white glass on a quiet page, with no blur, because nothing moves underneath them. Anything that
  floats over moving content (sheets, the composer, the header pill while content scrolls) is
  frosted. Depth says what floats above the page, not what decorates it.
- **Colour only where state matters, and the orb is the only accent.** The page is grey (Graphite
  in the dark, a pale wash in the light). State colour appears in four places only: the lit edge of
  a running card, a "needs you" decision, a failed card, and a failed tool's cross. Primary buttons,
  switches and the send button are ink, never the accent. Every colour is derived in OKLCH
  (`lib/design/tokens/oklch.dart`), so a later theme retunes the state roles without touching
  components.
- **Serif for one line, Geist for the rest.** Each screen has one title line in Instrument Serif
  italic. Everything else is Geist, at two weights (regular and medium). Mono appears only inside
  the transcript, for code and tool output, so what the agent *said* reads as prose and what the
  machine *printed* reads as machine output. Labels are sentence case, not tracked capitals.
- **Calm springs, and motion in three places only.** Every transition runs on one critically damped
  spring at three speeds: move for screens and lists, pop for things appearing, press for touch.
  Springs carry their velocity into a new target, so an interrupted gesture continues from where
  the finger left it. Continuous motion is allowed only for the orb, the thinking bubble and the
  lit edge of a running card. Home's launch (items rising in turn), a card growing into its chat and
  Step back are move and pop transitions, cut under reduced motion.
- **The chat moves on arrival only.** On send, your message rises from the composer and the transcript
  glides up to make room; a reply's blocks fade up 90 ms apart while the thinking pill fades out. History and
  anything replayed on reconnect draw at rest. The composer's one action button is dictation when the field is
  empty and send when it holds text.

## Load-bearing decisions

**Tolerant decoding.** The Hermes dashboard ships fast and every user runs a different build, so no wire
field is trusted to exist or to have the type it had last week. Everything is read through
`core/json.dart`, which never throws and coerces across the representations the server actually
uses. An event the app does not recognise is ignored rather than crashing
the transcript.

**Capability probing, not version pinning.** Features are gated on whether an endpoint answers,
not on a version string — version numbers lie about backported and locally-patched builds, and
pinning would let an app update declare a user's own machine unsupported.

**Reconnection is normal.** A phone loses its connection constantly while the agent keeps working.
`DashboardSession` mints a fresh single-use ticket and reopens the socket with backoff,
signing in again first if the session cookie expired. An access-proxy refusal or an untrusted
certificate stops it instead, because retrying cannot fix either.

## What the design system guarantees

These are asserted by tests, not by intention. Each one failed at least once before it held.

- **Contrast.** Every foreground/background pair in all ten skins in both appearances is measured
  against WCAG AA (`test/design/contrast_test.dart`, 13 assertions across 20 palettes). This caught
  placeholder text sitting at 2.84:1, below even the large-text floor.
- **Touch targets.** Anything tappable reserves at least 44pt in both axes, without changing how it
  looks. Non-interactive chips are not padded out.
- **Text scaling.** The whole gallery renders without overflow at 200% text, in portrait and in
  landscape. Buttons grow rather than clipping their labels; labels follow the text size.
- **Insets.** The composer rises above the keyboard and sits above the home indicator, never both.
  Headers clear the notch. Scroll views end above the home bar.
- **Screen readers.** Fields announce what they are for rather than only their contents; errors are
  live regions so they are spoken when they appear.
- **Windows.** Portrait, landscape, and a 320pt iPhone SE all render without overflow. Size classes
  are separate for width and height, because a phone in landscape has plenty of width and almost no
  height.
- **Reduced motion.** Honoured everywhere. The orb's ambient animation stops rather than slowing,
  and every new spring is skipped (its value set directly) with no ticker running. This includes the
  thinking bubble and the lit edge of a running card.
