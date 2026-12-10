# 9.5 Usage Alerts and Home-Screen Widgets Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans (the Phase 9 run book forbids subagents) to
> implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking. Run book:
> `docs/superpowers/plans/2026-11-06-phase9-run.md`; log: `2026-11-06-phase9-progress.md`.

**Goal:** Warn the person, with Iris closed, before a provider usage window runs out (a pace forecast plus a 95%
backstop), and show usage on small and medium home-screen widgets on Android and iOS.

**Architecture:** A sampler thread in the `hermes-iris` plugin reads provider usage every 5 minutes, keeps a short
per-window history, forecasts the run-out, and appends `usage` events to the existing push outbox (so the Android
stream and the APNs worker deliver them unchanged). A `GET usage` route returns the latest numbers with the forecast.
Iris reads that route, shows the forecast on the home strip, and writes a display-ready widget snapshot through
`home_widget`. Android's push service refreshes the snapshot every 5 minutes. The native widgets only lay it out.

**Tech Stack:** Python 3 plugin (FastAPI routes, daemon threads, pytest), Flutter 3.41.6 / Dart 3.11, riverpod 3,
flutter_foreground_task 10.0.0, flutter_local_notifications 22.3.3 (all present). Add **`home_widget`**: the newest
version whose constraints resolve with this Flutter and AGP. Pin it exactly, as other native packages are pinned. Android
widget: `AppWidgetProvider` (via `home_widget`'s `HomeWidgetProvider`) with RemoteViews XML. iOS: WidgetKit + SwiftUI
extension.

**Spec:** `docs/superpowers/specs/2026-12-10-usage-widgets-design.md`

## Global Constraints

- Branch `feat/usage-widgets` (from `b79f16f`). Flutter stays on `stable` 3.41.6.
- Commits under the user's name only: no `Co-Authored-By`, no `Claude-Session`. Add files by name; never `git add -A`;
  never commit `android/gradle.properties`, `store/screenshots/`, or regenerated `windows/flutter/*`.
- End of every task that touches Dart: `flutter analyze lib test` prints **No issues found**, and
  `flutter test --exclude-tags live` passes. Every task that touches the plugin:
  `server/hermes-iris/.venv/Scripts/python -m pytest` passes.
- Plugin rules: every route is behind dashboard auth and takes `?profile=` (`tests/test_auth.py` audits this). Logs
  carry failure types only: no provider credentials, no content.
- Usage events and the snapshot carry provider names, window and account labels, percentages and times only.
- Values (exact):
  - sample every **300 s**
  - forecast pace window: **1800 s**, or **21600 s** when the window resets more than **24 h** from now
  - a forecast needs **≥ 3 samples** spanning **≥ 600 s**
  - floor **used ≥ 50%**
  - hard alert at **95%**
  - forecast re-arms after **1800 s** inactive
  - a new period starts when `resets_at` moves forward by **> 60 s**, or `used_percent` drops by **> 5** points
  - widget stale after **3600 s**
  - App Group `group.com.iflotech.iris`
- Copy (exact; `<n>` per `_relative()` in Task 3):
  - notification title (content mode): **"<provider name> usage"**, or **"<provider name> usage (<account label>)"**
  - forecast body: **"At this pace it runs out in about <n>. Resets in about <n>."** (drop the second sentence when
    `resets_at` is unknown)
  - limit body: **"<p>% of the <window> window used. Resets in about <n>."**
  - limited-account body: **"<account label> has hit its limit. Resets in about <n>."**
  - widget: **"<p>% used"**, **"resets <clock>"** (today) or **"resets <weekday>"** (later), **"runs out ~<clock> at
    this pace"**, **"as of <clock>"**, empty **"Open Iris to load usage"**
  - home strip forecast line: **"Runs out ~<clock> at this pace"**
  - settings group: **"Usage alerts"**, subtitle **"When a provider is about to run out"**; plugin too old: **"Usage
    alerts need a newer Iris plugin."**
  - Android channel: id `iris_usage`, label **"Usage alerts"**, description **"A provider's usage is about to run
    out."**, default importance (not urgent)
- Ruling against the spec: Android shows the server's rendered body (relative times), the same as iOS. This drops the
  spec's "clock times on Android", to keep one copy path. The widget and the home strip do use clock times.
- Ruling against the spec: the 6 h pace window applies when the window resets more than 24 h from now, not "windows
  longer than 24 h". Hermes reports no window length, and late in a weekly window the 30 min pace is the right one.
- Demo mode writes no snapshot and shows no forecast.

## Review Focus

1. **A window resets while a forecast alert is armed off.** The next period must be able to alert again. Pinned in Task
   2: `a new period re-arms both alerts`.
2. **The sampler can't read usage** (provider signed out, Hermes error, cold cache returning nothing). No alert, no
   crash, the history kept, and the route still answers with the last good sample. Pinned in Task 3:
   `a failed read keeps the last sample and sends nothing`.
3. **A usage notice with no chat.** `PushNotice.fromJson` and `PushTap` used to require a session, so a usage notice
   could be silently dropped on Android or a tap ignored. Pinned in Task 4:
   `a usage notice without a session is kept` and `a usage tap opens home`.
4. **Signing out, removing the server, or switching server** must not leave another server's numbers on the home screen.
   Pinned in Task 6: `switching server rewrites the snapshot and removing it clears it`.
5. **The widget's run-out time passes** while the snapshot is old. It must not show "runs out ~2:50" at 4:00. Native
   code hides it when `runs_out_at` is past (Task 8 and Task 9 read the same field); the snapshot test pins that the
   field is present: `the snapshot carries runs_out_at as epoch ms`.

## File map

| File | Responsibility |
|---|---|
| `server/hermes-iris/usage/__init__.py`, `forecast.py` (new) | Pure: `Reading`, `Track`, `forecast()`, `step()` and alert decisions |
| `server/hermes-iris/usage/source.py` (new) | `read_usage(profile) -> list[Reading] \| None` over Hermes' usage call (Task 1 decides which) |
| `server/hermes-iris/usage/sampler.py` (new) | History file, `run_once`, daemon thread, outbox append |
| `server/hermes-iris/push/devices.py`, `push/render.py` (modify) | `usage` settings kind with `muted`; usage notice copy |
| `server/hermes-iris/dashboard/plugin_api.py`, `plugin.yaml`, `README.md` (modify) | `GET usage`, feature `usage`, start the sampler, version **0.5.0** |
| `lib/data/usage/usage_models.dart`, `usage_api.dart` (new) | `UsageReport` and `DashboardUsageApi` |
| `lib/data/usage/widget_snapshot.dart` (new) | `WidgetSnapshot`, `buildSnapshot`, `WidgetSink`, `HomeWidgetSink` |
| `lib/data/push/push_models.dart`, `push_intents.dart`, `android_push_task.dart`, `foreground_driver.dart` (modify) | `PushEvent.usage`, `muted`, session-less notices, `PushChannel.usage`, tap, service refresh |
| `lib/app/usage.dart`, `lib/app/usage_widget_host.dart` (new) (modify) | `usageReportProvider`, forecast lookup, snapshot writing |
| `lib/features/home/usage_strip.dart`, `lib/features/settings/notifications_settings_screen.dart` (modify) | Forecast line; usage group with provider switches |
| `android/app/src/main/kotlin/.../UsageWidget*.kt`, `res/layout/usage_widget_*.xml`, `res/xml/usage_widget_*_info.xml`, `AndroidManifest.xml` (new/modify) | Android widgets |
| `ios/IrisUsageWidget/*` (new), `docs/superpowers/plans/ios-deferred.md` (modify) | iOS widget source and the Mac setup checklist |

## Segments

| Segment | Tasks | Model | Why |
|---|---|---|---|
| WB1 | 1–3: probe, forecast core, sampler/route/render | **Opus** | Live server source, forecast and alert-noise rules |
| WB2 | 4–6: app data, settings and tap, strip, snapshot | **Sonnet** | Wiring and UI against fixed interfaces |
| WB3 | 7–9: Android service refresh, Android widget, iOS widget | **Opus** | Native code, background isolate |
| WB4 | 10: live install and device pass (Moto G45) | **Sonnet** | Needs the user, the server and a phone |
| WB5 | 11: final review, PR | **Opus** | Whole branch, then PR only with the user's yes |

Copy and README edits ride along in their tasks; there is no separate Haiku segment.

---

### Task 1: Read-only probe of Hermes' usage source

**Files:** none in the repo apart from the log.

- [x] **Step 1:** With the user's yes in the chat (read-only; SSH `root@hermes` from PowerShell's OpenSSH), find in
  the installed hermes-agent (record its version from `GET /api/status`) where `model.options` gets usage:
  `hermes_cli/inventory.py::_apply_usage` and its caller. Record the following:
  - The public function or class the dashboard calls, and its arguments, including how a profile's home is chosen.
  - Whether a call reads a cache, and its TTL, or whether it calls the provider each time.
  - Whether it can run in the dashboard process from a plugin thread (imports, event loop, locks).
- [x] **Step 2:** In the Hermes venv, run a one-off Python call of that function for the default profile. Print only
  the shape: slugs, window labels, `used_percent`, `resets_at`, account states. Never print credentials.
  - Expected: the same shape as `UsageParser.providerUsage` reads.
  - If the call needs the agent process, or each call hits the provider, stop and tell the user. The fallbacks are a
    600 s period, or sampling only profiles with a session active in the last hour.
- [x] **Step 3:** Log the findings as `WB1 Task 1`, with the exact call Task 3's `source.py` will make. Commit the log.

### Task 2: Forecast and alert rules (pure)

**Files:** Create `server/hermes-iris/usage/__init__.py`, `usage/forecast.py`; Test
`server/hermes-iris/tests/test_usage_forecast.py`.

**Interfaces:**
- Produces:
  - `@dataclass(frozen=True) class Reading: provider: str; provider_name: str; window_label: str; used_percent: float;
    resets_at: float | None; account_id: str | None = None; account_label: str | None = None;
    account_state: str | None = None` (epoch seconds), with `key` property
    `f"{provider}/{account_id or '-'}/{window_label}"`.
  - `@dataclass class Track: samples: list[tuple[float, float]]; resets_at: float | None; forecast_sent: bool;
    limit_sent: bool; inactive_since: float | None` and `Track.to_json()` / `Track.from_json(obj) -> Track`.
  - `def forecast(samples, used: float, resets_at: float | None, now: float) -> float | None`: the run-out epoch when
    active, else `None`.
  - `@dataclass(frozen=True) class Alert: alert: Literal["forecast", "limit"]; reading: Reading;
    runs_out_at: float | None`.
  - `def step(track: Track | None, reading: Reading, now: float) -> tuple[Track, list[Alert]]`.
- Rules (`forecast`):
  - Pace window: 1800 s, or 21600 s when `resets_at - now > 86400`. Only samples inside it count.
  - At least 3 samples spanning at least 600 s, otherwise `None`.
  - Rate is the least-squares slope in percent per second; `None` unless the rate is > 0.
  - Run-out = `now + (100 - used) / rate`. Active only if `used >= 50`, `resets_at` is not `None`, and run-out is
    before `resets_at`.
- Rules (`step`):
  - Start a new period when `resets_at` moves forward by more than 60 s, or `used_percent` drops by more than 5 points.
    A new period clears the samples and both sent flags.
  - Append the sample; keep samples from the last 21600 s only.
  - `limit`: once per period, when `used_percent >= 95` or `account_state == "limited"`.
  - `forecast`: once per period while not limit-sent and `used_percent < 95`.
  - Re-arm: once `forecast_sent` is set and the forecast goes inactive, record `inactive_since`. After 1800 s inactive,
    clear `forecast_sent`. A forecast that is active again before then clears `inactive_since` and does not alert.

- [x] **Step 1: Write the failing tests** in `test_usage_forecast.py`:
  - `test_steady_climb_forecasts_run_out`:
    - Samples every 300 s at 50, 55, 60, 65 over 900 s; `resets_at = now + 7200`.
    - `forecast` returns `now + 35/ (5/300)` (= now + 2100) within 1 s.
  - `test_needs_three_samples_over_ten_minutes`: 2 samples gives `None`; 3 samples within 400 s gives `None`.
  - `test_below_fifty_percent_never_forecasts`: the same slope at 30–45 gives `None`.
  - `test_run_out_after_reset_is_not_active`: `resets_at = now + 600` and the run-out is 2100 s away, so `None`.
  - `test_long_window_uses_six_hour_pace`: `resets_at = now + 3 days`; samples 5 h old count, samples 7 h old do not.
  - `test_forecast_alerts_once_per_period`: 10 steady steps give exactly one `forecast` alert.
  - `test_limit_at_95_and_no_forecast_after`: crossing 95 gives one `limit`; later steps give no `forecast`.
  - `test_limited_account_sends_limit`: `account_state="limited"` at 70% gives `limit`.
  - `test_new_period_rearms_both_alerts`: after both alerts, `resets_at` moves forward 5 h and used drops to 3; climbing
    again alerts again.
  - `test_forecast_rearms_after_thirty_minutes_inactive`:
    - Active and alerted, then flat for 1800 s (inactive), then climbing again gives a second `forecast`.
    - Flat for only 1200 s, then climbing, gives none.
  - `test_track_round_trips_json`.
- [x] **Step 2:** Run `server/hermes-iris/.venv/Scripts/python -m pytest tests/test_usage_forecast.py`. Expected: FAIL
  (module missing).
- [x] **Step 3:** Implement `usage/forecast.py` to the rules above. No I/O, no clock reads (`now` is passed in).
- [x] **Step 4:** Run the file again (PASS), then the whole suite (PASS).
- [x] **Step 5:** Commit: `feat(plugin): usage forecast and alert rules`.

### Task 3: Sampler, history, outbox, render, settings, route

**Files:** Create `server/hermes-iris/usage/source.py`, `usage/sampler.py`. Modify `push/devices.py`, `push/render.py`,
`dashboard/plugin_api.py`, `plugin.yaml` (0.5.0), `README.md`. Test: `tests/test_usage_sampler.py`,
`tests/test_usage_route.py`, `tests/test_push_render.py`, `tests/test_push_devices.py`, `tests/test_auth.py`.

**Interfaces:**
- Consumes: Task 2's `Reading`, `Track`, `step`, `forecast`; `push.outbox.append(push_dir, event, now)`;
  `Store(root).profile(name).push_dir`.
- Produces:
  - `source.read_usage(profile: str) -> list[Reading] | None` (`None` = read failed), per Task 1.
  - `sampler.run_once(root: Path, now: float, read: Callable[[str], list[Reading] | None]) -> int` (alerts appended).
  - `sampler.start(root: Path) -> threading.Thread` (idempotent like `worker.start`); `SAMPLE_S = 300.0`.
  - History: `<root>/<profile>/usage/history.json`, `{sampled_at, readings: [...], tracks: {key: Track}}`, written
    atomically (`_atomic_write`).
  - `sampler.report(root: Path, profile: str, now: float) -> dict`: the route body.
  - Outbox event:
    - `{kind: "usage", session_id: "", alert, provider, provider_name, account_label?, window_label, used_percent,
      resets_at?, runs_out_at?}`. Times are epoch seconds.
    - Collapse `usage-<alert>-<key>`.
  - Settings kind `usage`, default `{"on": True, "text": DEFAULT_TEXT, "mode": "content", "muted": []}`.
    - `muted`: up to 50 strings, each matching `[A-Za-z0-9._:-]{1,100}`; anything else is dropped.
    - Add `"usage"` to `EVENTS`.
  - `render.notice` for `usage`:
    - Return `None` if off, or if the provider is in `muted`.
    - Otherwise `{event_id, kind: "usage", session_id: "", title, body, category: None, collapse}`, with title and body
      per the Global Constraints copy (content mode), or the person's text and no body (text mode).
    - `_relative(seconds) -> str`: under 3600 s, `"<m> min"` (rounded to 5, at least 5); under 86400 s, `"<h> h"`
      (rounded to whole hours, at least 1); else `"<d> days"` (`"1 day"` for one).
  - Route `GET /api/plugins/iris/usage?profile=`, returning:

    ```
    {sampled_at: ISO-8601 UTC | null, providers: [{slug, name, windows: [{label, account_label?, used_percent,
    resets_at?, runs_out_at?, forecast_active}]}]}
    ```

    - Providers and windows keep Hermes' order.
    - `runs_out_at` is present only when `forecast_active` is true.
    - With no history yet: `{sampled_at: null, providers: []}`.
  - `FEATURES` gains `"usage"`. `plugin_api.py` starts the sampler beside `worker_mod.start`.

- [x] **Step 1: Write the failing tests.**
  - `test_usage_sampler.py`, with a fake `read`:
    - `test_alert_reaches_outbox_with_collapse`: a steady climb over the run gives one outbox event with the fields
      above.
    - `test_history_survives_restart`: a new `run_once` with fresh module state continues the same tracks.
    - `test_a_failed_read_keeps_the_last_sample_and_sends_nothing`: `read` returns `None` and then raises. No events;
      the history is unchanged; `report` still shows the last `sampled_at`.
    - `test_only_profiles_with_push_dir_are_sampled`.
  - `test_push_render.py`:
    - `test_usage_forecast_copy`:
      - Codex, 40 min to run-out, 2 h to reset.
      - Title "OpenAI Codex usage"; body "At this pace it runs out in about 40 min. Resets in about 2 h."
    - `test_usage_limit_copy_and_account_title`.
    - `test_usage_text_mode_has_no_body`.
    - `test_usage_muted_provider_is_not_rendered`.
    - `test_relative_rounding` (cases: 3 min → "5 min", 62 min → "1 h", 26 h → "1 day", 50 h → "2 days").
  - `test_push_devices.py`: `test_usage_settings_default_and_muted_normalised` (bad slugs dropped, cap 50).
  - `test_usage_route.py`: `test_route_shape`, `test_route_empty_before_first_sample`, and the capability lists
    `usage`. `test_auth.py` picks up the new route automatically; confirm it does.
- [x] **Step 2:** Run the new and changed test files. Expected: FAIL.
- [x] **Step 3:** Implement as specified.
  - `source.read_usage` wraps Task 1's call in `try/except Exception`, logging the type only.
  - The sampler thread loops `run_once` every `SAMPLE_S`, catching and logging by type, like `worker._loop`.
  - Bump `plugin.yaml` to 0.5.0 and add a README section, "Usage alerts".
- [x] **Step 4:** Run the full plugin suite. Expected: PASS. Also run `tools/build_skill_refs.py --check`, which should
  be clean (unchanged).
- [x] **Step 5:** Commit: `feat(plugin): usage sampler, alerts and usage route (0.5.0)`. Log `segment WB1 complete`
  (next: WB2, Sonnet, Task 4).

### Task 4: App data, push kind, settings, tap

**Files:**
- Create: `lib/data/usage/usage_models.dart`, `lib/data/usage/usage_api.dart`.
- Modify:
  - `lib/data/push/push_models.dart`, `push_intents.dart`, `android_push_task.dart` (channel and `forKind` only).
  - `lib/app/push_host.dart` (open home for `usage`), `lib/app/usage.dart`.
  - `lib/features/settings/notifications_settings_screen.dart`.
- Test: `test/data/usage_api_test.dart`, `test/data/push_models_test.dart`, `test/data/push_intents_test.dart`,
  `test/features/settings/notifications_settings_test.dart`, plus the existing settings goldens if the screen changes
  visibly.

**Interfaces:**
- Consumes: Task 3's route body and notice.
- Produces:
  - `final class UsageReport { DateTime? sampledAt; List<ReportedProvider> providers; static UsageReport?
    fromJson(Json json); }`
  - `final class ReportedProvider { String slug; String name; List<ReportedWindow> windows; }`
  - `final class ReportedWindow { String label; String? accountLabel; double usedPercent; DateTime? resetsAt;
    DateTime? runsOutAt; bool forecastActive; }`
  - `abstract interface class UsageApi { Future<Result<UsageReport>> report(); }`;
    `final class DashboardUsageApi implements UsageApi { DashboardUsageApi(ApiClient client, {String profile =
    'default'}); }` (GET `/api/plugins/iris/usage`, `profile` query as in `DashboardGenUiApi`).
  - `PushEvent.usage`. `PushEventSettings` gains `final List<String> muted` (default `const []`), written to JSON only
    when not empty. `PushSettings.defaults` gains usage `{on: true, text: defaultText, mode: content}`.
  - `PushNotice.fromJson` accepts an empty `session_id` when `kind == 'usage'`. `PushTap.usage = 'usage'`, and a usage
    tap parses without a session.
  - `PushChannel.usage` per the Global Constraints; `forKind('usage')` returns it.
  - `usageReportProvider`: a `FutureProvider<UsageReport?>` that is null unless the link is live and
    `genUiPluginProvider` has `'usage'`. It refreshes when `usageOptionsProvider` does (home appearing,
    pull-to-refresh).
  - `DateTime? forecastFor(UsageReport? report, String slug, String windowLabel, {String? accountLabel})`.
- [x] **Step 1: Write the failing tests:**
  - `usage_api_test.dart`: `parses the usage route`, `an empty report has no providers`,
    `runs_out_at only with forecast_active`.
  - `push_models_test.dart`: `usage settings default on in content mode`, `muted round-trips and is omitted when
    empty`, `a usage notice without a session is kept`.
  - `push_intents_test.dart`: `a usage tap opens home`.
  - `notifications_settings_test.dart`:
    - `usage group lists providers that report usage and saves muted`.
    - `usage group shows the plugin-too-old line without the usage feature`.
- [x] **Step 2:** Run them. Expected: FAIL (missing types and members).
- [x] **Step 3:** Implement. The settings screen keeps its per-event loop. For `PushEvent.usage`:
  - It adds a provider list below the mode controls: one switch per provider in `usageOptionsProvider` whose `usage` is
    non-null. A switch turned off adds the slug to `muted`.
  - The whole group is replaced by the "Usage alerts need a newer Iris plugin." line when the plugin lacks `usage`.
- [x] **Step 4:** Run the tests, `flutter analyze lib test`, and `flutter test --exclude-tags live`. Look at any
  regenerated golden before committing it.
- [x] **Step 5:** Commit: `feat(usage): usage report, alert settings and the usage notification kind`.

### Task 5: Forecast line on the home strip

**Files:** Modify `lib/features/home/usage_strip.dart`. Test `test/features/home/usage_strip_test.dart` and its goldens.

**Interfaces:** Consumes `usageReportProvider` and `forecastFor` (Task 4).

- [x] **Step 1: Write the failing tests:**
  - `a window with an active forecast shows the run-out line`: the expected text is "Runs out ~2:50 at this pace", in
    the warning hue.
  - `no report means no line`.
  - `a run-out time already past is not shown`.
- [x] **Step 2:** Run them. Expected: FAIL.
- [x] **Step 3:** Implement. Use the clock format the strip already uses (`relative_time.dart` / `clockProvider`).
  Demo mode shows no line, because the demo has no report.
- [x] **Step 4:** Tests and analyze PASS. Regenerate the strip goldens (expanded, light and dark), look at them, and
  commit them.
- [x] **Step 5:** Commit: `feat(usage): show the run-out forecast on the home strip`.

### Task 6: Widget snapshot and the app writing it

**Files:**
- Create: `lib/data/usage/widget_snapshot.dart`, `lib/app/usage_widget_host.dart`.
- Modify: `pubspec.yaml` (+ `pubspec.lock`), `lib/app/app.dart` (or wherever app-wide hosts such as `PushHost` are
  mounted).
- Test: `test/data/widget_snapshot_test.dart`, `test/app/usage_widget_host_test.dart`.

**Interfaces:**
- Consumes: `UsageReport`, `ModelOptions`, `usageSelectionProvider`, `resolveUsageRows`, `activeServerIdProvider`,
  demo flag.
- Produces:
  - `final class WidgetEntry { String name; String window; double fraction; String usedText; String resetsText (may be
    empty); int? runsOutAtMs; String? runsOutText; }`
  - `final class WidgetSnapshot { int asOfMs; String asOfText; List<WidgetEntry> entries; Map<String, Object?>
    toJson(); }`. The JSON uses keys `v` (1), `as_of`, `as_of_text`, `entries[{name, window, fraction, used_text,
    resets_text, runs_out_at, runs_out_text}]`.
  - `WidgetSnapshot buildSnapshot({required List<UsageRow> rows, UsageReport? report, required DateTime asOf, required
    DateTime now})`:
    - Takes at most the first 2 rows (Main, Secondary).
    - For each row it picks the tightest window, meaning the highest `usedPercent` across `windows` and every
      account's `windows`.
    - The forecast for that window comes from `forecastFor`.
    - Texts follow the Global Constraints copy, formatted in the phone's locale and time zone.
  - `abstract interface class WidgetSink { Future<void> write(WidgetSnapshot? snapshot); }` (null clears).
  - `final class HomeWidgetSink implements WidgetSink`:
    - Sets the App Group `group.com.iflotech.iris`.
    - Saves the JSON under key `iris.usage.snapshot` (or removes the key).
    - Updates Android `UsageWidgetSmall`/`UsageWidgetMedium` and iOS kind `IrisUsageWidget`.
    - Catches every error and logs its type once.
  - `final class WidgetRefreshConfig { String serverId; String profile; List<String> slugs; }`, saved with
    `FlutterForegroundTask.saveData(key: PushTaskKeys.widget)`. `slugs` holds the resolved Main and Secondary. This is
    what Task 7 reads.
  - `usageWidgetHostProvider` (kept alive by the app). It writes on every change of `providerUsageProvider` or
    `usageReportProvider` for the active server, writes `null` when no server is active, and writes nothing in demo
    mode.
- [x] **Step 1:** Add `home_widget` (exact version, per Tech Stack). Run `flutter pub get`, then
  `flutter build apk --debug --target-platform android-arm64` to prove it resolves and builds (use the
  `JAVA_TOOL_OPTIONS` unix-socket tmpdir workaround from NB3 if Gradle fails to start).
- [x] **Step 2: Write the failing tests:**
  - `widget_snapshot_test.dart`:
    - `picks the tightest window across accounts`.
    - `main and secondary only`.
    - `the snapshot carries runs_out_at as epoch ms`.
    - `no forecast means no run-out text`.
    - `resets today shows a clock, later a weekday`.
    - `json matches the v1 shape`.
  - `usage_widget_host_test.dart` (fake `WidgetSink`):
    - `writes after usage arrives`.
    - `switching server rewrites the snapshot and removing it clears it`.
    - `demo mode writes nothing`.
    - `saves the refresh config with resolved slugs`.
- [x] **Step 3:** Run them. Expected: FAIL.
- [x] **Step 4:** Implement, then run the tests, `flutter analyze lib test` and the full suite. Expected: PASS.
- [x] **Step 5:** Commit: `feat(usage): widget snapshot written by the app`. Log `segment WB2 complete` (next: WB3,
  Opus, Task 7).

### Task 7: Android service refreshes the snapshot

**Files:** Modify `lib/data/push/android_push_task.dart`, `lib/data/push/foreground_driver.dart`. Test
`test/data/usage_refresh_test.dart`.

**Interfaces:**
- Consumes: `WidgetRefreshConfig`, `DashboardUsageApi`, `buildSnapshot`, `WidgetSink`, the service's
  `ServerConnection`.
- Produces: `final class UsageRefresher { UsageRefresher({required UsageApi Function() api, required WidgetSink sink,
  required DateTime Function() clock}); Future<void> refresh(WidgetRefreshConfig config, {required String
  pushServerId}); }`
  - It does nothing when `config.serverId != pushServerId`.
  - It builds `UsageRow`s from the report alone. The service has no `ModelOptions`, so it takes the windows from the
    report, and `as_of` is the report's `sampledAt`.
  - It writes nothing when the read fails, so the old snapshot and its stamp stay.

- [x] **Step 1: Write the failing tests:**
  - `refreshes for the push server only`.
  - `a failed read leaves the snapshot alone`.
  - `as of is the server's sample time`.
- [x] **Step 2:** Run them. Expected: FAIL.
- [x] **Step 3:** Implement `UsageRefresher` in `lib/data/usage/widget_snapshot.dart`.
  - In `foreground_driver.dart`, set `eventAction: ForegroundTaskEventAction.repeat(300000)`.
  - `IrisServiceTask.onRepeatEvent` reads the config with `FlutterForegroundTask.getData`. When a connection exists, it
    calls `refresh` with a `DashboardUsageApi(_connection!.client, profile: config.profile)`.
- [x] **Step 4:** Tests, analyze and the full suite PASS. `flutter build apk --debug` builds.
- [x] **Step 5:** Commit: `feat(usage): the push service refreshes the usage widget`.

### Task 8: Android widgets

**Files:**
- Create:
  - `android/app/src/main/kotlin/<package path>/UsageWidget.kt`, holding `UsageWidgetSmall` and `UsageWidgetMedium`
    (both `HomeWidgetProvider`) and a shared renderer.
  - Layouts `res/layout/usage_widget_small.xml` and `usage_widget_medium.xml`.
  - Provider info `res/xml/usage_widget_small_info.xml` and `usage_widget_medium_info.xml`.
  - Colours `res/values/usage_widget_colors.xml` and `res/values-night/usage_widget_colors.xml`.
- Modify: `AndroidManifest.xml` (two `<receiver>`s).
- No Dart tests: Kotlin has no test seam here. Checked on the device in Task 10.

- [x] **Step 1:** Write the renderer. It reads the `iris.usage.snapshot` JSON from `HomeWidgetPlugin.getData(context)`
  and handles these cases:
  - Missing, or not `v` 1: show "Open Iris to load usage".
  - Otherwise: per entry, the name, window, a `ProgressBar` (`fraction`), `used_text`, and `resets_text`.
    - Show `runs_out_text` only while `runs_out_at` is in the future.
    - Show `as_of_text` in the muted failure colour when `now - as_of > 3_600_000`.
  - Small shows entry 0; medium shows entries 0 and 1.
  - Tapping launches `MainActivity` through `HomeWidgetLaunchIntent`.
- [x] **Step 2:** Provider info:
  - Small: min 2×2 cells. Medium: min 4×2 cells.
  - `updatePeriodMillis = 1800000`, so the stale colour appears without a snapshot write.
  - Preview layouts point at the same files.
  - The colours use the Iris palette's surface, ink, inkMuted, accent, and warning and failure hues, light and night.
- [x] **Step 3:** `flutter build apk --debug --target-platform android-arm64` builds. `flutter analyze lib test` is
  clean.
- [x] **Step 4:** Commit: `feat(usage): Android usage widgets`.

### Task 9: iOS widget extension (source only)

**Files:**
- Create: `ios/IrisUsageWidget/IrisUsageWidget.swift`, `IrisUsageWidgetBundle.swift`, `Info.plist`,
  `IrisUsageWidget.entitlements`.
- Modify: `docs/superpowers/plans/ios-deferred.md`.

- [x] **Step 1:** Write the extension:
  - A `TimelineProvider` reading `UserDefaults(suiteName: "group.com.iflotech.iris")?.string(forKey:
    "iris.usage.snapshot")`, decoded with `Codable` structs mirroring the v1 JSON.
  - One entry now, and a reload policy of `.after(now + 30 min)`.
  - SwiftUI views for `.systemSmall` and `.systemMedium` with the same content, run-out and stale rules as Task 8.
  - `widgetURL` nil, so a tap opens the app.
  - `containerBackground` for iOS 17+, with a fallback for the deployment target.
  - Kind `IrisUsageWidget`.
- [x] **Step 2:** Add `I6` to `ios-deferred.md`, the Mac checklist:
  - Create the Widget Extension target `IrisUsageWidget` in Xcode and add these files.
  - Enable the App Group `group.com.iflotech.iris` on Runner and the extension, adding it to `Runner.entitlements` then,
    not before, so a Mac build without the profile keeps working.
  - Regenerate the provisioning profiles.
  - Build, then check that the small and medium widgets draw a snapshot written by the app.
- [x] **Step 3:** Commit: `feat(usage): iOS usage widget source (not compiled; see ios-deferred I6)`. Log `segment WB3
  complete` (next: WB4, Sonnet, Task 10). Record "Swift not compiled".

### Task 10: Live install and device pass

**Files:** Create `docs/superpowers/plans/2026-12-10-usage-widgets-device/RESULTS.md` (screenshots alongside).

Needs the user, the server and the Moto G45. Every server step needs a yes in the chat first.

- [x] **Step 0: Release 0.5.0** (user's ruling, WB2: bump and pin in one step, as 0.4.0 and 0.4.1 were). Bump
  `__init__.py`, `plugin.yaml`, `dashboard/manifest.json` and the README example from 0.4.1 to 0.5.0; commit; tag
  `hermes-iris-v0.5.0` (annotated) on the user's yes; pin it in `lib/data/plugin/plugin_release.dart` with the tag's
  commit; the plugin suite and `flutter test` (`PluginRelease is never behind`) pass.
- [ ] **Step 1: Install plugin 0.5.0.** Use the in-app installer (Settings → plugin row), or copy it over SSH and
  restart `hermes-dashboard`.
  - The journal shows no plugin errors.
  - `GET usage` gives 401 without a login and 200 with one.
  - Capabilities list `usage`.
  - After 10 minutes `sampled_at` is set, and the windows match the home strip.
- [ ] **Step 2: Forced alert.** Write a test history on the server that makes the next sample alert. One way: copy
  `history.json`, then append three synthetic samples for one window that climb 5 points per 300 s from 60%.
  - The Moto G45 shows "<provider> usage" with the forecast body within one sample.
  - Tapping it opens home.
  - Restore the copied history afterwards.
  - Muting that provider in Settings and repeating gives no notification.
  - Record the commands used, without any credentials.
- [ ] **Step 3: Widgets.**
  - Add the small and medium widgets. They show Main and Secondary, with "as of" matching the strip.
  - Close Iris (service running) and wait 10 minutes: "as of" moves on without opening the app.
  - Stop push and wait more than an hour (or note that this was skipped): the stamp turns red.
  - Switching server in Iris rewrites the widget. Signing out clears it to "Open Iris to load usage".
- [ ] **Step 4:** Write RESULTS.md. Fix findings in their owning task's files, with a test first. Log, commit, then
  `segment WB4 complete` (next: WB5, Opus).

### Task 11: Final review and PR

- [ ] **Step 1:** Review `b79f16f..HEAD` against the spec, the Global Constraints and the Review Focus.
  - Grep that no credential or conversation text reaches a usage event, the snapshot, a log line or the route.
  - Check that every new route sits behind auth (`test_auth.py`).
- [ ] **Step 2:** Run the checks:
  - `flutter analyze lib test` → No issues found.
  - `flutter test --exclude-tags live` passes.
  - The plugin's pytest passes.
  - `flutter build apk --release --split-per-abi --target-platform android-arm64` succeeds.
- [ ] **Step 3:** With the user's yes only, push and open the PR. The base is `feat/push` unless the user says
  otherwise (it holds 9.1–9.4). Log `done` with the sha.
