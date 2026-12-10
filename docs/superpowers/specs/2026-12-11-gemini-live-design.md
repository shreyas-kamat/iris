# Gemini Live voice calls (Phase 9.7)

Status: draft for the user's review, 2026-12-11. Branch `feat/voice-extras` (from `feat/usage-widgets` at `4f71d8b`,
which is `feat/push` plus two log commits).

## Intent

People whose Hermes server has a Gemini key get a live voice call in Iris on **Gemini Live**, just as people with an
OpenAI key get one on GPT-Live today. Parity, not a new kind of call: same call screen, orb, captions, delegation to
Hermes, decision cards, background service and notification. Each person picks the live engine on their phone.

The iOS Live Activity and Dynamic Island (design frame D2), first planned for 9.7, are **split out** by the user's
choice: they wait for a Mac session where they can be compiled and seen. Not in this spec.

## What exists today (recon, 2026-12-10)

- Hermes (the user's server: build `0e427d788d`, 2026-10-13) has one live engine. `tools/voice_live.py` knows
  `voice.voice_chat_mode` = `chained` | `gpt-live`; any other value is read as `chained`. Hermes has **no Gemini Live**
  mode. Gemini Live exists only as community Desktop-app plugins (`hermes-gemini-live`, `livetalk`), which Iris does not
  use.
- Hermes's GPT-Live session route (`POST /api/audio/voice-live/session`) checks only that an OpenAI key resolves; it
  does **not** require `voice_chat_mode: gpt-live`. So GPT-Live can be offered per phone too.
- `prompt.submit` accepts `surface: "voice-live"` with `voice_context` (≤ 6,000 chars) and adds Hermes's own per-turn
  note ("your reply will be spoken by a voice model that paraphrases it"). That note is engine-neutral; Gemini
  delegations use the same surface.
- Iris: `VoiceEngine { chained, gptLive }` in `lib/data/voice/voice_capabilities.dart`, chosen from the server's mode;
  `GptLiveEngine` (`lib/features/voice/gpt_live_engine.dart`) turns OpenAI delegations into `voice-live` turns and
  reports results back as commentary; `AudioOut` streams PCM (default 24 kHz); `MicCapture` gives PCM for chained STT.

## Goals

1. A Gemini Live call from Iris on Android and iOS, with Hermes doing the real work through delegation.
2. Each person chooses the live engine on their phone (per server and profile), among those the server can run.
3. The Gemini key never reaches the phone.
4. Nothing changes for chained or GPT-Live calls except where the engine is chosen.

## Non-goals

- iOS Live Activity / Dynamic Island (split out, above).
- Camera or screen input to Gemini; video.
- Gemini Live in Hermes's own apps, or a Hermes core change.
- Vertex AI credentials (Google AI Studio keys only). *My call:* Vertex needs a service-account flow the plugin does
  not have; add later if asked.
- Client-direct keys (a Gemini key typed into Iris).

## Anti-goals (a failure even if it works)

- The Gemini API key, or a token usable beyond one call, on the phone or in logs.
- Writing `voice.voice_chat_mode` (or any Hermes config) to pick the engine: that would change every client of the
  profile.
- A Gemini call that feels worse than GPT-Live in the ways people notice: silence while Hermes works with no word
  from the voice, a call that drops after ten minutes, the voice talking over a person who interrupts.

## Approaches considered

| | Approach | Trade-off | Verdict |
|---|---|---|---|
| **A** | `hermes-iris` mints a single-use Gemini token; the phone opens the Gemini Live socket itself; Iris hands tool calls to Hermes as `voice-live` turns | Same shape as GPT-Live: key on the server, audio phone ↔ vendor, lowest latency. New client engine; privacy policy names Google | **Chosen by the user** |
| B | `hermes-iris` relays the audio and owns the Gemini socket | Google never sees the phone, but every call's audio crosses the VM and Cloudflare: more delay, more drops on mobile data, server load | Rejected |
| C | Depend on a community Gemini plugin | No server work, but users install someone else's plugin, built for the Desktop app (livetalk polls base64 audio over HTTP); its routes can change | Rejected |

## Design

### Server: `hermes-iris` 0.6.0

- **Key:** read through Hermes's own secret lookup as `GEMINI_API_KEY`, then `GOOGLE_API_KEY` (the names Hermes already
  documents for its Gemini provider). Never returned, never logged.
- **Capabilities:** `features` gains `gemini-live`.
- **`GET /api/plugins/iris/gemini-live/status?profile=`** → `{available, reason, model, voices: [..], default_voice}`.
  Non-secret, like Hermes's GPT-Live status. `available` = a key resolves.
- **`POST /api/plugins/iris/gemini-live/session?profile=`** `{voice, history?, resume_handle?}` →
  `{token, expires_at, model, ws_url}`. The plugin creates a Gemini **ephemeral token**: one use, a short window to start
  the session (about a minute), and **locked** to the model and the call setup (system instruction, voice, the one
  delegation tool, transcription on, session resumption on). Because the setup is locked into the token, the phone
  cannot use it for anything else. `voice` must be in the plugin's voice list. A `resume_handle` mints a token for
  reconnecting the same call. 503 with a reason when no key; 502 with Google's status when Google refuses.
- **Persona:** the plugin owns a short system instruction for the voice layer (conversational, brief, says when it hands
  work to Hermes, never claims to have done work itself). *My call:* not imported from Hermes's `tools/voice_live.py`,
  because importing Hermes internals broke the usage sampler in 0.5.0.
- **Model and voice list:** a plugin constant for the current Gemini Live native-audio model, overridable by a plugin
  setting; the voice list copied from Google's docs. Both confirmed in the probe task.
- Every route behind dashboard auth, as the existing ones (`test_auth.py` walks them).

### App

- **Engine choice.** Settings › Voice gains **Live engine**: Chained, GPT-Live, Gemini Live. Each live option is
  enabled only when the server can run it (GPT-Live: Hermes's live status `available`; Gemini Live: plugin ≥ 0.6.0 with
  `gemini-live` and its status `available`); a disabled option says why ("Needs a Gemini key on {server}", "Needs the
  Iris plugin 0.6"). Stored per `<server>/<profile>` (key `voice.engine`). With nothing stored, the engine is the
  server's `voice_chat_mode`, as today. A stored choice the server can no longer run falls back to the server's mode,
  and Settings says so. Dictation (the mic button) is unaffected: it stays chained speech-to-text on every engine.
- **Voice picker.** For Gemini Live it lists the plugin's voices and stores the choice on the phone (per
  `<server>/<profile>`), sent with each session request. *Difference from the others, on purpose:* chained and GPT-Live
  voices live in Hermes config and the picker writes them there; Gemini has no Hermes config to write.
- **`GeminiLiveEngine`** next to `GptLiveEngine`, behind the same call interface:
  - Preflight: the agent check (as today), then the session route, then the socket reaching "setup complete".
  - Audio up: `MicCapture` PCM 16-bit, 16 kHz mono, streamed as realtime input; mute stops sending (and tells Gemini
    the stream paused).
  - Audio down: Gemini's PCM (24 kHz) into `AudioOut`; on Gemini's "interrupted" signal, flush playback at once (that is
    the barge-in; Gemini's own voice detection decides it).
  - Captions: Gemini's input and output transcriptions feed the existing captions layer (C1), as GPT-Live's do.
  - Delegation: one function tool (named for the person's words, e.g. `ask_hermes {request}`), declared non-blocking so
    the voice keeps talking. Each call becomes `prompt.submit {text, surface: "voice-live", voice_context}` on the open
    chat, exactly as GPT-Live delegations do; the tool call is answered "started" at once, and Hermes's result is sent
    back as the function response when the turn ends (cut to Gemini's limits, sentence-aware, reusing
    `chunkForCommentary`). Decision cards and approvals work as in GPT-Live calls: where GPT-Live appends the question
    as commentary so the voice asks it, Gemini gets it as a text turn, and the person's next words are matched the
    same way. While Hermes works, Gemini is told it is still working (as GPT-Live's `session.thinking.append`), so it
    can say so rather than go silent.
  - History: the chat's recent turns (same `liveHistory` window, 10) go into the session at start.
  - Long calls: Gemini ends a connection after a while and warns first ("go away"). Iris asks the plugin for a new token
    with the last resumption handle and reconnects without the person noticing beyond a short gap. If that fails, the
    call ends with the usual "call dropped" state.
  - Levels for the orb: computed from the PCM in and out (as chained does), not WebRTC stats.
- **Call screen source line:** "VOICE · GEMINI LIVE · GOOGLE" (as GPT-Live shows "VOICE · GPT-LIVE · OPENAI").
- **Demo mode:** the engine list shows all three; demo calls stay scripted as today.

### Privacy and release

- Privacy policy (`site/privacy-policy`, on `docs/privacy-support`), `docs/release.md`, Play data-safety form and App
  Store labels: a Gemini Live call sends audio directly between the phone and Google; the server only sets the call up.
- No new Android permission or iOS key (a WebSocket needs none).

## Prerequisites from the user

- A Gemini API key added to the server's Hermes `.env` before the probe and the device pass.
- Installing plugin 0.6.0 on the server, as with earlier releases (tag and pin on the user's yes).

## Testing

- **Probe first** (read-only for the app; uses the user's key on the server): mint a token, open the socket from a
  script, confirm the token-locked setup, the non-blocking tool call and late function response, transcription events,
  the interrupted signal, the go-away and resumption, and the current model and voice names. Findings go back into
  this spec before building.
- Plugin: pytest with Google's token endpoint faked; routes behind auth; key never in a response or log.
- App: engine choice and fallback (unit and widget), `GeminiLiveEngine` against a fake socket (setup, audio framing,
  barge-in flush, delegation round trip, resumption), settings goldens light and dark.
- Device pass on the Moto G45: a call on each engine, a delegation that takes minutes, interrupting the voice, locked
  screen, a call past the reconnect point, switching engines in Settings.

## Left to the builder

- Exact tool name and description wording, the persona text, chunk size for results, and the reconnect gap handling.
- Whether the ephemeral token is minted with Google's Python SDK or a plain HTTP call (no new heavy dependency on the
  server if a plain call is enough).
- The phone's WebSocket: reuse the `dart:io` `WebSocket` seam in `lib/data/voice/audio_socket.dart` (Phase 8's audio
  sockets); no new package.
