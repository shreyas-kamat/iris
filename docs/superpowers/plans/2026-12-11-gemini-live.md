# 9.7 Gemini Live Voice Calls Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans (the Phase 9 run book forbids subagents) to
> implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking. Run book:
> `docs/superpowers/plans/2026-11-06-phase9-run.md`; log: `2026-11-06-phase9-progress.md`.

**Goal:** A Gemini Live voice call in Iris, on par with GPT-Live, with each person choosing the live engine per server
and profile.

**Architecture:** `hermes-iris` 0.6.0 gains two routes: a non-secret status and a session route. The session route mints
a single-use Gemini ephemeral token, with the model, persona, recent history, voice and the one delegation tool locked
into it. Iris opens the Gemini Live WebSocket with that token. It streams the microphone up and Gemini's voice down, and
hands each `ask_hermes` tool call to Hermes as a `voice-live` turn. That turn logic is shared with GPT-Live after a
refactor that pulls it out of `GptLiveEngine`. Settings › Voice gains a per-profile Live engine choice and a Gemini voice
picker.

**Tech Stack:** Python 3 plugin (FastAPI routes, `urllib` for Google's REST call, pytest), Flutter 3.41.6 / Dart 3.11,
riverpod 3, the existing `dart:io` `AudioSocket` seam, `MicCapture` (PCM16, 16 kHz mono) and `AudioOut` (streamed
PCM). **No new package** on either side.

**Spec:** `docs/superpowers/specs/2026-12-11-gemini-live-design.md`

## Global Constraints

- Branch `feat/voice-extras` (from `4f71d8b`). Flutter stays on `stable` 3.41.6.
- Commits under the user's name only: no `Co-Authored-By`, no `Claude-Session`. Add files by name; never `git add -A`;
  never commit `android/gradle.properties`, `store/screenshots/`, or regenerated `windows/flutter/*`.
- End of every task that touches Dart: `flutter analyze lib test` prints **No issues found** (infos count), and
  `flutter test --exclude-tags live` passes. Every task that touches the plugin:
  `server/hermes-iris/.venv/Scripts/python -m pytest` passes.
- Plugin rules:
  - Every route is behind dashboard auth and takes `?profile=` (`tests/test_auth.py` walks every route).
  - Logs carry failure types and HTTP statuses only: never the key, the token, a transcript or the history.
  - Hermes internals are imported only inside guarded functions. The key lookup's private Hermes helpers must degrade to
    "not available", never raise at import (0.5.0 broke on exactly this).
- The Gemini API key never leaves the server. The token goes only to the caller of the session route, is never stored,
  and never appears in an app log or the progress log.
- Values (exact unless the probe, Task 1, replaces them; Task 1 records any replacement in the spec and here):
  - key lookup: `GEMINI_API_KEY`, then `GOOGLE_API_KEY`, in the profile's scope
  - token: `uses` **1**; session must start within **60 s**; token expires after **30 min**
  - tool: name **`ask_hermes`**, one string parameter **`request`**, behaviour **NON_BLOCKING**. Its response is sent
    once, when Hermes's turn ends, with scheduling **WHEN_IDLE**.
  - result sent to Gemini: at most **4,000** characters, cut between sentences (the first piece of
    `chunkForCommentary(text, limit: 4000)`)
  - history: the chat's last **10** turns (`liveHistory`) as plain "Person:/Iris:" lines appended to the system
    instruction, at most **6,000** characters, oldest dropped first
  - audio up: PCM16 **16 kHz** mono, `audio/pcm;rate=16000`; audio down: PCM16 **24 kHz**
  - reconnect after `goAway`: within **10 s**, else the call ends with VoiceCall's existing lost copy
  - preferences, per `<server>/<profile>`: `voice.engine` (`chained` | `gpt-live` | `gemini-live`), `voice.geminiVoice`
- Copy (exact):
  - call header: **"VOICE · GEMINI LIVE · GOOGLE"**
  - preflight failure: **"Gemini Live couldn't start: <reason>"**
  - Settings › Voice: row **"Live engine"**; options **"Standard"** (chained), **"GPT-Live"**, **"Gemini Live"**
  - disabled reasons: **"Needs a Gemini key on <server>"**, **"Needs the Iris plugin 0.6"**,
    **"Needs an OpenAI key on <server>"**
  - fallback note: **"<engine> isn't available on <server> now, so calls use <server engine>."**
  - plugin 503 reason: **"no Gemini API key (set GEMINI_API_KEY)"**
- Demo mode: the engine row shows all three options enabled; calls stay scripted.
- Rulings against the spec:
  - **History goes in the token's locked system instruction**, not as turns sent after connecting. The setup is locked
    by the token, and the token is minted per call anyway. Cost if wrong: none the person sees.
  - **No separate "still working" message.** A NON_BLOCKING tool call lets Gemini keep talking while Hermes works, and
    the one response is sent when the turn ends. If the device pass finds Gemini goes silent during long delegations,
    add a `geminiText` nudge in Task 11.
  - **The spec's reuse of `chunkForCommentary` becomes a single cut piece.** Gemini accepts one function response per
    call id, so a result is cut to 4,000 characters, not split into several messages.

## Review Focus

1. **The stored engine stops being available** (key removed, plugin downgraded, another server selected). The call must
   use the server's engine and Settings must say why, not fail at preflight. Pinned in Task 4:
   `a stored engine the server cannot run falls back to the server's mode`.
2. **Gemini calls `ask_hermes` while an earlier delegation is still running.** Both must be answered, each with its own
   call id, and the second must not be lost. Pinned in Task 7:
   `a second ask_hermes while one runs is queued and answered with its own id`.
3. **The person interrupts the voice.** Queued playback must stop at once when `interrupted` arrives. Pinned in Task 7:
   `interrupted flushes playback`.
4. **`goAway` arrives mid-delegation.** The reconnect must keep the pending call id, and the answer must go to the new
   socket. Pinned in Task 7: `a reconnect keeps pending delegations and answers on the new link`.
5. **The token or key leaks into logs or responses** (Google's error bodies can echo request parts). Pinned in Task 2:
   `no key or token in logs or error details`.

## Segments

| Segment | Tasks | Model | Why |
|---|---|---|---|
| GB1 | 1 | **Opus** | Live probe of Google's API from the user's server; findings may change values above |
| GB2 | 2–3 | **Opus** | Token minting and key handling (security-sensitive), plugin routes |
| GB3 | 4 | **Sonnet** | App data: engine enum, status, choice and fallback |
| GB4 | 5–7 | **Opus** | Shared live-turn refactor, Gemini wire codec and link, the engine (audio, barge-in, reconnect) |
| GB5 | 8 | **Sonnet** | Settings UI, voice picker, demo, goldens |
| GB6 | 9 | **Haiku** | Release doc and privacy copy |
| GB7 | 10 | **Sonnet** | Plugin 0.6.0 release, live install, device pass (needs the user, server key, Moto G45) |
| GB8 | 11 | **Opus** | Final review, PR on the user's yes |

---

### Task 1: Live probe of Gemini Live from the server

Needs the user: a Gemini key in the server's Hermes `.env`, and a yes in the chat before anything runs on the server.
No file on the server changes except a throwaway script in `/tmp`, deleted afterwards.

**Files:**
- Create (scratchpad only, not committed): `gemini_probe.py`
- Modify: `docs/superpowers/specs/2026-12-11-gemini-live-design.md` (a "Probe findings" section)
- Create: `server/hermes-iris/tests/fixtures/gemini/*.json`: recorded server messages, with tokens and audio redacted
  (audio `data` replaced by 4 bytes of base64)

**Interfaces:**
- Produces: the confirmed token request and response shape, WebSocket URL, setup message, and server message shapes
  (`setupComplete`, `serverContent` with audio parts, `inputTranscription`, `outputTranscription`, `interrupted`,
  `turnComplete`; `toolCall`; `goAway`; `sessionResumptionUpdate`), as fixtures Tasks 2 and 6 test against.

- [ ] **Step 1:** Ask the user to add the key and to say yes to the probe. Log `GB1 — blocked` if not yet.
- [ ] **Step 2:** Under the dashboard's Python, in a profile scope (reuse `usage/source.py`'s `_profile_scope`), confirm
  which of `agent.secret_scope.get_secret("GEMINI_API_KEY")` and `os.environ` sees the key. Record the outcome only,
  never the value.
- [ ] **Step 3:** Mint a token over REST (`POST https://generativelanguage.googleapis.com/v1alpha/auth_tokens`, key in the
  `x-goog-api-key` header), with `uses: 1`, the expiry values above, and `liveConnectConstraints` holding the model,
  system instruction, voice, `ask_hermes` tool, input and output transcription, and session resumption. List the Live
  models (`GET v1beta/models`) and pick the newest native-audio Live model.
- [ ] **Step 4:** From the server, open the constrained WebSocket with the token and send the setup. Send a text turn
  asking it to "ask Hermes what time it is" and record the `toolCall`. Answer late (after 20 s) and confirm the model
  speaks the result. Check that a second use of the token is refused, and that a setup naming another model is refused
  or overridden. Record the `sessionResumptionUpdate` handle. Mint a token with that handle and resume. Record
  everything as fixtures.
- [ ] **Step 5:** Write "Probe findings" into the spec. Update Global Constraints here wherever a value changed (model
  id, default voice, voice list, URL). Delete `/tmp/gemini_probe.py` on the server.
- [ ] **Step 6:** Commit the fixtures, spec and plan: `docs(gemini): live probe findings and recorded messages`.

### Task 2: Plugin: Gemini Live status and token minting

**Files:**
- Create: `server/hermes-iris/hermes_scope.py`: move `_profile_scope` here from `usage/source.py`, renamed
  `profile_scope`, and re-import it in `source.py` (behaviour unchanged; usage tests must stay green)
- Create: `server/hermes-iris/gemini/__init__.py`, `server/hermes-iris/gemini/live.py`
- Test: `server/hermes-iris/tests/test_gemini_live.py`

**Interfaces:**
- Produces (in `gemini/live.py`):
  - `DEFAULT_MODEL: str`, `VOICES: tuple[str, ...]`, `DEFAULT_VOICE: str`, `PERSONA: str`, `TOOL: dict`
  - `class NoKey(Exception)`, `class Refused(Exception)` (carries `status: int`)
  - `api_key(profile: str) -> str | None`: guarded; `None` on any failure
  - `status(profile: str) -> dict`: returns `{"available": bool, "reason": str | None, "model": str, "voices": list[str],
    "default_voice": str}`
  - `system_instruction(history: list[dict]) -> str`: `PERSONA` plus the history lines, capped at 6,000 characters of
    history
  - `mint(profile: str, *, voice: str, history: list[dict], resume_handle: str | None, now: float,
    post: Callable[[str, dict, dict], dict] = _post) -> dict`: returns `{"token", "expires_at" (ISO 8601 UTC), "model",
    "ws_url"}`. Raises `NoKey`, `Refused`, or `ValueError` (unknown voice)

- [ ] **Step 1: Write the failing tests** (fake `post` records its arguments):
  - `status without a key is unavailable with the reason`: `reason == "no Gemini API key (set GEMINI_API_KEY)"`
  - `status with a key lists model and voices`
  - `mint locks model, voice, tool and persona into the constraints`: the recorded body's
    `liveConnectConstraints.model == DEFAULT_MODEL`, the voice is set, `tools[0].functionDeclarations[0].name ==
    "ask_hermes"` with `behavior == "NON_BLOCKING"`, `uses == 1`, and the expiries are `now + 60 s` and `now + 1800 s`
  - `mint passes the resume handle`
  - `history goes into the system instruction, oldest dropped past 6000 chars`
  - `an unknown voice is a ValueError`
  - `a refused mint raises Refused with the status`
  - `no key or token in logs or error details`: with `caplog`, a refusal whose body echoes the key and token leaves
    neither string in any record or in `str(Refused)`
- [ ] **Step 2:** Run `python -m pytest tests/test_gemini_live.py`. Expected: FAIL (module missing).
- [ ] **Step 3:** Move the scope to `hermes_scope.py`. Implement `gemini/live.py`. `_post` uses `urllib.request` with a
  15 s timeout, sends the key in the `x-goog-api-key` header, and logs only `type(e).__name__` and the HTTP status.
  `api_key` tries `agent.secret_scope.get_secret` under `profile_scope`, then `os.environ`, for both names. Write
  `PERSONA` as a short voice-layer persona: brief and conversational; hands any real work, lookups or actions to
  `ask_hermes`; says it has passed something on; never claims to have done the work itself; reads Hermes's answers
  naturally.
- [ ] **Step 4:** Run the full plugin suite. Expected: all pass, usage tests included.
- [ ] **Step 5:** Commit: `feat(plugin): Gemini Live status and single-use token minting`.

### Task 3: Plugin routes

**Files:**
- Modify: `server/hermes-iris/dashboard/plugin_api.py` (append routes after `/usage`, and add `"gemini-live"` to
  `FEATURES`)
- Test: `server/hermes-iris/tests/test_gemini_routes.py`

**Interfaces:**
- Consumes: Task 2's `status`, `mint`, `NoKey`, `Refused`
- Produces: `GET /api/plugins/iris/gemini-live/status?profile=` → `status()`; `POST
  /api/plugins/iris/gemini-live/session?profile=` with body `{voice?: str, history?: list, resume_handle?: str}` → the
  `mint()` dict. `voice` defaults to `DEFAULT_VOICE`. Errors: 503 with `detail` = the no-key reason; 502 with
  `detail` = `"Google refused the session (<status>)"`; 400 for an unknown voice or an unsafe profile.

- [ ] **Step 1: Write the failing tests:** `status route answers`, `session route returns the token fields`,
  `no key is 503 with the reason`, `refusal is 502 without the body`, `unknown voice is 400`,
  `capabilities lists gemini-live`. The `test_auth.py` walk must pick up the new routes without edits; confirm it fails
  if a route is made public.
- [ ] **Step 2:** Run the tests. Expected: FAIL (404).
- [ ] **Step 3:** Add the routes. `mint` runs off the event loop (`run_in_executor`, as Hermes's audio routes do).
- [ ] **Step 4:** Full plugin suite and `tools/build_skill_refs.py --check`. Expected: pass, clean.
- [ ] **Step 5:** Commit: `feat(plugin): Gemini Live routes`.

### Task 4: App data: engines, status, choice and fallback

**Files:**
- Modify: `lib/data/voice/voice_capabilities.dart`, `lib/data/voice/voice_backend.dart`,
  `lib/data/voice/voice_catalog.dart`, `lib/data/prefs/preferences_store.dart`, `lib/app/voice_providers.dart`,
  `lib/demo/demo_voice.dart`
- Test: `test/data/voice_capabilities_test.dart`, `test/data/voice_backend_test.dart`,
  `test/app/voice_engine_choice_test.dart` (new)

**Interfaces:**
- Produces:
  - `enum VoiceEngine { chained, gptLive, geminiLive }`, with `String get key` = `chained` | `gpt-live` | `gemini-live`
    and `static VoiceEngine? fromKey(String?)`
  - `final class GeminiLiveStatus { bool available; String? reason; String model; List<String> voices; String
    defaultVoice; factory fromJson(Json) }`
  - `final class GeminiLiveTicket { String token; DateTime expiresAt; String model; Uri wsUrl; factory fromJson(Json) }`
  - `VoiceCapabilities` gains `serverEngine: VoiceEngine` (today's `engine` logic), `gptLiveAvailable: bool`,
    `gemini: GeminiLiveStatus?` (null = plugin absent or older than 0.6), and `String? whyNot(VoiceEngine e, String
    server)`, which returns the exact disabled copy, or null when `e` can run. `engine` stays and now means the effective
    engine (see `resolve`).
  - `VoiceCapabilities resolve(VoiceEngine? stored)`: a copy whose `engine` is `stored` when `whyNot(stored)` is null,
    otherwise `serverEngine`, and whose `fellBackFrom` is set to `stored` in the fallback case
  - `VoiceBackend.startGeminiLive({required String voice, required List<Map<String, Object?>> history, String?
    resumeHandle}) -> Future<Result<GeminiLiveTicket>>`
  - `DashboardVoice.capabilities()` also reads `GET /api/plugins/iris/gemini-live/status`. A 404 means `gemini: null`;
    any other failure also means `gemini: null` (voice must not break when the plugin is unhealthy).
  - `PreferenceKeys.voiceEngine = 'voice.engine'`, `PreferenceKeys.geminiVoice = 'voice.geminiVoice'`, per
    `<server>/<profile>` (reuse the scope helper `device_state.dart` uses)
  - `voiceEngineChoiceProvider`: a `Notifier<VoiceEngine?>` with `set(VoiceEngine?)`; `geminiVoiceProvider`: a
    `Notifier<String?>` with `set(String)`
  - `voiceCapabilitiesProvider` returns `caps.resolve(choice)`
  - `builtInVoices(VoiceEngine.geminiLive, _)` returns the plugin's list; `voiceConfigKey(geminiLive, _)` returns null
    (Gemini voices are not written to Hermes)

- [ ] **Step 1: Write the failing tests:**
  - `gemini status parses and a 404 means no gemini`
  - `GPT-Live is available per phone even when the server mode is chained` (live status `available: true`, mode
    `chained`)
  - `whyNot gives the exact disabled copy for each engine`
  - `a stored engine the server cannot run falls back to the server's mode` (stored `geminiLive`, `gemini: null` →
    `engine == serverEngine`, `fellBackFrom == geminiLive`)
  - `the engine choice is kept per server and profile` (two scopes, two values)
  - `startGeminiLive posts voice, history and handle and parses the ticket`
- [ ] **Step 2:** Run them. Expected: FAIL (compile errors).
- [ ] **Step 3:** Implement. Keep every existing `engine` reader compiling: `VoiceCall`, the settings section and the
  demo read the resolved `engine`.
- [ ] **Step 4:** Analyze and run the full suite. Expected: clean, all pass.
- [ ] **Step 5:** Commit: `feat(voice): per-profile live engine choice and Gemini Live status`.

### Task 5: Share the live-turn logic between GPT-Live and Gemini Live

A refactor with no behaviour change. `test/features/gpt_live_test.dart` is the guard and is not edited, except for
imports.

**Files:**
- Create: `lib/features/voice/live_turns.dart`
- Modify: `lib/features/voice/gpt_live_engine.dart`
- Test: `test/features/live_turns_test.dart`

**Interfaces:**
- Produces: `final class LiveTurns`, built with `(CallHost host, {required ChatController chat, required ChatBackend
  backend, required void Function(String text) say, required void Function() onChange})`. It owns what
  `GptLiveEngine` holds today for transcripts, context, delegation, chat events and decisions:
  - `void heard(String role, String? delta)`: today's `_append`; for role `user` it also runs the hearing timer
  - `bool get turnActive`, `CallDecision? get decision`, `bool get hearing`
  - `Future<void> delegate(String text, {Object? tag})`: today's `_delegate`; `tag` is handed back on completion
  - `Stream<({Object? tag, String reply})> get finished`: one event per delegation end (reply, failure text or empty
    on interrupt)
  - `void start()` / `void stop()`: subscribe to and unsubscribe from chat events and chat state
  - static `matchApproval` / `matchChoice` use stays as is
  - GPT-Live passes `say` = commentary append, and on `finished` it calls `say(reply)`, as today
- Delegations are queued: one Hermes turn at a time, FIFO. Today a second delegation during a turn is sent at once; keep
  that for GPT-Live if the guard tests require it, and log the ruling.

- [ ] **Step 1:** Write `live_turns_test.dart`: `a delegation sends a voice-live turn with context`,
  `finished carries the tag and the reply`, `a decision asks through say and the next words answer it`,
  `queued delegations run in order`.
- [ ] **Step 2:** Run it. Expected: FAIL (missing file).
- [ ] **Step 3:** Move the logic, then rewire `GptLiveEngine` onto `LiveTurns`.
- [ ] **Step 4:** Run `flutter test test/features/gpt_live_test.dart test/features/live_turns_test.dart`, then the full
  suite. Expected: all pass, GPT-Live tests unchanged.
- [ ] **Step 5:** Commit: `refactor(voice): share live-turn handling between live engines`.

### Task 6: Gemini Live wire codec and link

**Files:**
- Create: `lib/features/voice/gemini_wire.dart` (pure codec), `lib/features/voice/gemini_link.dart`
- Test: `test/features/gemini_wire_test.dart`, reading Task 1's fixtures from `server/hermes-iris/tests/fixtures/gemini/`

**Interfaces:**
- Produces:
  - `sealed class GeminiEvent`, with subclasses `GeminiReady`, `GeminiAudio(Uint8List pcm)`, `GeminiHeard(String
    text)` (input transcription), `GeminiSaid(String text)` (output transcription), `GeminiInterrupted`,
    `GeminiTurnDone`, `GeminiToolCall(String id, String name, String request)`, `GeminiGoAway(Duration? timeLeft)`,
    `GeminiResumable(String handle)`, `GeminiError(String message)`
  - `List<GeminiEvent> decodeGemini(Json message)` (one message can carry several)
  - `Map<String, Object?> geminiSetup(String model)`, `geminiAudio(Uint8List pcm)`, `geminiAudioEnd()`,
    `geminiText(String text)`, `geminiToolResponse(String id, String name, String result)` (scheduling `WHEN_IDLE`)
  - `abstract interface class GeminiLink { Stream<GeminiEvent> get events; void send(Map<String, Object?> m); Future<void>
    close(); }` and `IoGeminiLink.connect(GeminiLiveTicket ticket, {AudioConnector? connector})`, built on
    `IoAudioSocket` (the URL carries the token, as the probe found)

- [ ] **Step 1: Write the failing tests:** each fixture decodes to the expected events; `an audio part decodes to PCM
  bytes`; `toolCall with two calls gives two events`; `the tool response carries id, name, result and WHEN_IDLE`;
  `audio is base64 with the 16 kHz mime type`.
- [ ] **Step 2:** Run them. Expected: FAIL.
- [ ] **Step 3:** Implement both files. Unknown message types decode to nothing, never throw.
- [ ] **Step 4:** Analyze and run the tests. Expected: pass.
- [ ] **Step 5:** Commit: `feat(voice): Gemini Live wire codec and link`.

### Task 7: `GeminiLiveEngine`

**Files:**
- Create: `lib/features/voice/gemini_live_engine.dart`
- Modify: `lib/features/voice/voice_call.dart` (engine choice, `title`, `PreflightStep.geminiLive`),
  `lib/features/voice/voice_host.dart` (an injectable `GeminiLink Function(GeminiLiveTicket)` for tests), the preflight
  step copy wherever `PreflightStep.gptLive` is shown
- Test: `test/features/gemini_live_test.dart`

**Interfaces:**
- Consumes: `LiveTurns` (Task 5), `GeminiLink` and the codec (Task 6), `VoiceBackend.startGeminiLive` and
  `geminiVoiceProvider` (Task 4), `MicCapture`, `AudioOut`
- Produces: `final class GeminiLiveEngine implements CallEngine`, built with `(CallHost host, {required ChatController
  chat, required ChatBackend backend, required VoiceBackend voice, required MicCapture mic, required AudioOut out,
  required String voiceName, GeminiLink Function(GeminiLiveTicket)? link, String server, Duration budget})`

Behaviour:
- Preflight: agent check, then `PreflightStep.geminiLive`: mint, connect, wait for `GeminiReady` within `budget`.
  Failure copy: `"Gemini Live couldn't start: <reason>"`.
- Mic PCM goes out as `geminiAudio` while live, unmuted, and (hands-free or holding). Muting sends `geminiAudioEnd()`
  once.
- `GeminiAudio` goes to `out.addPcm` (`startPcm(24000)` on the first chunk of a turn, `endPcm` on `GeminiTurnDone`).
  `GeminiInterrupted` calls `out.stop()` at once and ends speaking mode.
- `GeminiHeard` / `GeminiSaid` go to `LiveTurns.heard`.
- `GeminiToolCall(name: ask_hermes)` goes to `turns.delegate(request, tag: id)`. On `finished`, send
  `geminiToolResponse(id, 'ask_hermes', first piece of chunkForCommentary(reply, limit: 4000))`. Decisions use `say` =
  `send(geminiText("Ask the person exactly this: <prompt>"))`.
- Levels: the orb follows `out.level`. Speaking mode is on while it is above the threshold GPT-Live uses (0.05).
- `GeminiResumable` keeps the latest handle. `GeminiGoAway` mints with the handle, connects a new link, and swaps it in
  once ready. Pending tool-call ids survive the swap, and their responses go to the new link. If no new link is ready
  within 10 s, call `host.finish(failure: <lost copy>)`.
- `linkChanged`, `pause`, `resume` and `end` mirror `GptLiveEngine`.

- [ ] **Step 1: Write the failing tests** with a fake link, mic, out and backend:
  - `preflight mints, connects and waits for ready`
  - `preflight failure shows the Gemini copy`
  - `mic audio is sent only while live and unmuted; mute sends audio end once`
  - `interrupted flushes playback`
  - `a tool call becomes a voice-live turn and the reply returns with its id`
  - `a second ask_hermes while one runs is queued and answered with its own id`
  - `a long reply is cut to 4000 characters between sentences`
  - `a reconnect keeps pending delegations and answers on the new link`
  - `no ready link within 10 s after goAway ends the call`
  - `the call header reads VOICE · GEMINI LIVE · GOOGLE`
- [ ] **Step 2:** Run them. Expected: FAIL.
- [ ] **Step 3:** Implement, and wire `VoiceCall` to construct the engine when `capabilities.engine ==
  VoiceEngine.geminiLive`, with the voice from `geminiVoiceProvider` or else `gemini.defaultVoice`.
- [ ] **Step 4:** Analyze and run the full suite. Expected: clean, all pass.
- [ ] **Step 5:** Commit: `feat(voice): Gemini Live call engine`.

### Task 8: Settings › Voice: Live engine and Gemini voices

**Files:**
- Modify: `lib/features/settings/voice_settings_section.dart`, `lib/demo/demo_voice.dart`
- Test: `test/features/voice_settings_test.dart`, plus the settings goldens (light and dark)

**Interfaces:**
- Consumes: `voiceEngineChoiceProvider`, `geminiVoiceProvider`, `VoiceCapabilities.whyNot`, `fellBackFrom`,
  `GeminiLiveStatus.voices`

- [ ] **Step 1: Write the failing tests:** `the Live engine row lists three options with disabled reasons`,
  `choosing Gemini Live stores it for this profile only`, `the fallback note shows when the stored engine is
  unavailable`, `the voice picker lists Gemini voices and stores the choice locally without writing the server`,
  `demo shows all three enabled`.
- [ ] **Step 2:** Run them. Expected: FAIL.
- [ ] **Step 3:** Implement, using the exact copy from Global Constraints. Follow the section's existing row and picker
  patterns (no new visual style).
- [ ] **Step 4:** Regenerate the settings goldens that changed, open them and look at them (light and dark). Then analyze
  and run the full suite.
- [ ] **Step 5:** Commit: `feat(voice): choose the live engine and Gemini voice in Settings`.

### Task 9: Release doc and privacy copy

**Files:**
- Modify: `docs/release.md` (the voice data paragraph and the store-form checklist: Gemini Live audio goes between the
  phone and Google; the server only sets the call up)
- Create: `docs/superpowers/plans/2026-12-11-gemini-live-privacy.md`: the exact paragraph for `site/privacy-policy` on
  the `docs/privacy-support` branch, applied there in Task 11 on the user's yes (that branch is not this one)

- [ ] **Step 1:** Write both. Match the GPT-Live wording already in `docs/release.md`.
- [ ] **Step 2:** Commit: `docs(gemini): release and privacy notes for Gemini Live`.

### Task 10: Plugin 0.6.0 release, live install and device pass

Needs the user: their yes for the tag, push and server install, the server key (Task 1), and the Moto G45.

- [ ] **Step 0:** Bump `plugin.yaml` and `__version__` to `0.6.0`, and update the app's pinned plugin ref the way
  earlier releases did. On the user's yes, tag `hermes-iris-v0.6.0` and push the branch and tag (no PR).
- [ ] **Step 1:** Install on the server (`hermes plugins install ... --force --ref <tag sha>`), restart the dashboard,
  and check: the status route is 401 without login and 200 with it; capabilities list `gemini-live`; a session mint
  answers 200 (discard the token); there are no plugin errors in the log.
- [ ] **Step 2:** Build `flutter build apk --release --split-per-abi --target-platform android-arm64` and install it on
  the Moto G45.
- [ ] **Step 3: Device pass**, recorded in `docs/superpowers/plans/2026-12-11-gemini-live-device.md`:
  - one call on each engine
  - a Gemini delegation that takes minutes
  - interrupting the voice
  - a decision card answered by voice
  - a locked screen mid-call
  - a call held past one `goAway` (or past 10 minutes)
  - switching engines in Settings, and the fallback when the key is removed and then restored by the user
- [ ] **Step 4:** Commit the device record and the version bump.

### Task 11: Final review and PR

- [ ] **Step 1:** Review the whole branch against the spec and Global Constraints. Fix each finding test-first.
- [ ] **Step 2:** Run analyze, the full suite, the plugin suite and `tools/build_skill_refs.py --check`, then a release
  APK build.
- [ ] **Step 3:** On the user's yes: apply the privacy paragraph on `docs/privacy-support`, push, and open the PR (base
  `feat/push`, as 9.2–9.5 did). Merge only when the user says so.
