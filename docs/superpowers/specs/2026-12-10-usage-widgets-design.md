# Phase 9.5: usage alerts and home-screen widgets

Branch `feat/usage-widgets` (cut from `b79f16f`, which holds 9.1-9.4). Run book: `plans/2026-11-06-phase9-run.md`.

## Intent

The user hit a provider limit partway through a long task without warning; usage had been climbing steadily. 9.5
makes that impossible to miss: a **heads-up notification early enough to act on**, which reaches the phone with Iris
closed, and a **home-screen widget** to check usage at a glance. Alerts are the core; the widget is secondary.

Success: during a long task that is steadily using up a window, the phone says so well before the limit, once, and the
widget shows the same picture.

## Goals

1. **Forecast alert.** When the current pace will use up a usage window before it resets, notify once:
   "At this pace, OpenAI Codex runs out in about 40 min. It resets at 3:10."
2. **Hard alert at 95%** of any window, as a backstop for bursts the forecast cannot see.
3. Alerts reach **Android and iPhone with Iris closed**, through the existing push path (outbox → Android stream and
   APNs worker).
4. **Home-screen widgets**, Android and iOS: small (Main provider) and medium (Main and Secondary), drawn from a
   snapshot with an "as of" time.

## Non-goals

- Actions on the notification (switch model, pause). The user chose a plain heads-up; a tap opens Iris.
- Lock-screen widgets, a large size, interactive widgets, iOS Live Activities.
- The widget fetching from the server by itself (approach C below) or reusing the app's sign-in.
- Context-window (per-chat) alerts. This is about provider subscription windows only.

## Anti-goals

- **Noise.** An alert that fires repeatedly for one window, or on every small burst, gets switched off and then
  protects nobody. At most one forecast alert and one 95% alert per window per reset period.
- **Disagreement.** The widget, the home strip and the notification must not tell different stories about when a
  window runs out: one forecast, computed in one place (the server).
- **Leaking content.** Usage alerts and the widget snapshot carry provider names, window labels, percentages and times,
  nothing from conversations.

## How usage works today

- Usage comes from `model.options {explicit_only: true}` over the dashboard WebSocket. Signed-in providers that can
  report it carry `usage.windows: [{label, used_percent, resets_at, scope}]`; a pooled credential carries
  `usage.accounts: [{id, label, windows, state: ready|limited|unavailable|unknown, resets_at}]` instead. The server
  answers from a cache and starts a background fetch when it is cold (Hermes `hermes_cli/inventory.py::_apply_usage`;
  see `specs/2026-10-14-phase4-design.md`).
- The app reads it only while live (`lib/app/usage.dart`, `usageOptionsProvider`) for the home usage strip, whose
  providers are chosen in Settings (`usage.providers` per server: Main, Secondary, others; default `@profile`).
- The `hermes-iris` plugin already runs a daemon thread in the dashboard process (`push/worker.py`, APNs delivery),
  keeps a per-profile outbox (`push/outbox.py`), renders notices per device under per-kind settings
  (`push/render.py`, `push/devices.py`: `on`, `text`, `mode`), and streams them to Android's foreground service.

## Approaches

Considered:

- **Server forecasts, app and widgets display (chosen).** A sampler in the plugin reads usage every few minutes,
  forecasts, and appends alerts to the outbox; a `GET usage` route returns the latest numbers with the forecast. The
  app writes a widget snapshot from that route. Works with Iris closed on both phones; one forecast everywhere.
- **App computes the forecast.** Rejected: the iPhone cannot sample while Iris is closed, so alerts would be
  Android-only, and widget and notification could disagree.
- **App sends alerts on its own** (Android service, iOS background refresh). Rejected: iOS background refresh runs when
  the system chooses, not every few minutes, so it misses the case that caused this.

Widget freshness (user picked **A**):

- **A. Snapshot the app keeps current (chosen).** The app writes the latest usage to storage the widget reads, stamped
  "as of". Android's push service refreshes it every few minutes, so the Android widget is near-live; on iOS it updates
  when Iris is used, so it can be hours old, which the stamp shows. The widget never signs in.
- **C. Widget fetches itself** with a narrow read-only key (plus the Cloudflare Access service token). Fresh on both
  phones but a new credential to store and revoke and more native code. Not chosen.
- Reusing the app's sign-in in the widget was ruled out: browser sign-in refresh tokens rotate, and a second renewer
  can lapse the app's sign-in (see `specs/2026-12-08-native-oauth-design.md`).

Snapshot hand-off (user picked **`home_widget`**): the `home_widget` package writes to the shared store (iOS App
Group, Android shared preferences) and asks the widgets to redraw, instead of a hand-written platform channel.

## Design

### 1. Server: the usage sampler (`hermes-iris`)

- A daemon thread beside the APNs worker, started from `plugin_api.py` the same way. Every **5 minutes** it reads usage
  for each profile that has a `push` directory (the profiles with registered devices), using the same source as
  `model.options` (`_apply_usage` or its public caller; **Task 1 probes which call works in-process** and whether a
  read keeps the cache warm or triggers a provider fetch each time).
- It keeps a short history per window (window key = provider slug + account id, if any + window label) in
  `<iris root>/<profile>/usage/history.json`: samples `(t, used_percent, resets_at)` for the current period only.
  **A new period** starts when `resets_at` moves forward or `used_percent` drops by more than 5 points. The history is
  cleared and both alerts re-armed.
- **Forecast** (my call; defaults the builder may tune with tests):
  - Rate = least-squares slope of `used_percent` over the last 30 minutes for windows of 24 h or less, over the last
    6 hours for longer ones; at least 3 samples spanning at least 10 minutes, else no forecast.
  - Run-out time = now + (100 − used) / rate, only for a positive rate.
  - A forecast is **active** when run-out comes before `resets_at` and used ≥ 50% (early in a window a small burst
    projects wildly; 50% cuts that noise).
- **Alerts**, appended to the outbox as a new event kind `usage`:
  - `forecast`: first time a window's forecast becomes active in a period. It re-arms only after the forecast has been
    inactive for 30 minutes (the pace eased) **and** becomes active again.
  - `limit`: first time a window reaches 95% in a period. An account whose `state` turns `limited` also sends `limit`
    (it is already at its cap).
  - Event fields: `kind: usage`, `alert: forecast|limit`, `provider`, `provider_name`, `account_label?`,
    `window_label`, `used_percent`, `resets_at`, `runs_out_at?`. Collapse key per window and alert, so a late
    duplicate replaces rather than stacks.
- **Copy** (rendered in `push/render.py`):
  - forecast: title "OpenAI Codex usage", body "At this pace it runs out in about 40 min. Resets at 3:10."
  - limit: body "95% of the 5h window used. Resets at 3:10."
  - Times are rendered on the phone where it can (Android); APNs bodies are rendered on the server, so they say
    relative times ("in about 40 min", "resets in 2 h") rather than clock times in the server's time zone.
- **Settings:** a new per-device kind `usage` (`on`, default **on**; `mode`/`text` as for the other kinds: in `text`
  mode the notice shows only the user's text, as for replies). Per-provider switches: `usage.muted: [slug, ...]` in the
  device's settings; the sampler still samples muted providers (the widget and strip need them), render skips them.
- **Route:** `GET /api/plugins/iris/usage?profile=` returns
  `{sampled_at, providers: [{slug, name, windows: [{label, account_label?, used_percent, resets_at, runs_out_at?,
  forecast_active}]}]}`, behind dashboard auth like every plugin route. Capabilities add feature `usage`.
- The sampler logs failures by type only, and never reads or logs credentials itself.

### 2. App

- **Data:** `DashboardUsageApi` (REST, beside `DashboardGenUiApi`) reads the route when `ServerCapability` reports
  `usage`; otherwise the app keeps today's `model.options` path and the widget shows numbers without a forecast.
- **Home usage strip** (my call): when a window's forecast is active, its row adds "Runs out ~2:50 at this pace" in
  the warning hue. Same source as the widget, so they agree.
- **Notifications settings:** a "Usage alerts" switch with the same per-kind controls as the others, and a list of
  providers that report usage, each with its own switch (writes `usage.muted`). Hidden when the plugin lacks `usage`;
  then a line says the plugin needs updating (the existing installer row handles the update).
- **Tap** on a usage notification opens Iris on home (`PushTap` kind `usage`, no session).
- **Widget snapshot**, written with `home_widget`:
  - Contents: `as_of` (the server's `sampled_at`, or the time of the `model.options` read), and up to two entries
    (Main, Secondary from `usage.providers`, with `@profile` resolved by the app): provider name; its **tightest**
    window (highest `used_percent`): label, percent, `resets_at`, `runs_out_at` if forecast active.
  - Written by the app after every usage read while in the foreground, for the **active server** only. Switching server
    rewrites it; removing the last server or signing out clears it.
  - The app also writes the selected slugs and the resolved Main/Secondary into the snapshot's config so the
    **Android push service** (which cannot read Riverpod) can refresh the snapshot itself: every 5 minutes while it
    runs, it reads the route for the active server with the credentials it already uses for the stream, writes the
    snapshot, and asks the widget to redraw.
  - Demo mode writes nothing.

### 3. Widgets

- **Small:** Main provider: name, tightest window label and gauge, "62% used", "resets 3:10", "as of 2:40".
- **Medium:** Main and Secondary, one row each; a warning line "runs out ~2:50 at this pace" under a provider whose
  forecast is active; "as of" bottom right.

```
 Small                     Medium
┌──────────────┐          ┌───────────────────────────────┐
│ OpenAI Codex │          │ OpenAI Codex        62% used  │
│ 5h  ▓▓▓▓▓░░  │          │ 5h  ▓▓▓▓▓▓░░░░  resets 3:10    │
│ 62% used     │          │ ⚠ runs out ~2:50 at this pace │
│ resets 3:10  │          │ Anthropic           18% used  │
│ as of 2:40   │          │ week ▓▓░░░░░░░░  resets Mon    │
└──────────────┘          │                    as of 2:40  │
                          └───────────────────────────────┘
```

- **Stale:** "as of" turns the muted failure hue after 1 hour. A run-out time already in the past is not shown.
- **Empty:** "Open Iris to load usage".
- **Tap:** opens Iris on home.
- **Android:** an `AppWidgetProvider` with RemoteViews XML layouts (not Jetpack Glance, which would bring in Compose for
  one widget), two sizes via `provider_info` min sizes. Colours from the Iris palette, light and dark via resource
  qualifiers.
- **iOS:** a WidgetKit extension (SwiftUI, `.systemSmall` and `.systemMedium`) reading the App Group the `home_widget`
  setup names. The timeline asks for a reload every 30 minutes so the stale state appears on time; the app also asks
  for a reload after each snapshot write. Needs an App Group entitlement on Runner and the extension, and a new
  provisioning profile: the user does that on a Mac. Swift is not compiled on this Windows machine (as in 9.2 and 9.4):
  it goes into `ios-deferred.md` until a Mac build.

## Constraints

- Commits under the user's name only; no subagents; `flutter analyze` must report zero issues (CI fails on infos).
- The plugin's security rules hold: every route behind dashboard auth with `?profile=`; logs carry no content,
  tokens or provider credentials.
- The snapshot stores nothing secret (no tokens, no server URL credentials); the server URL is not needed by the
  widget at all.
- Android: no new permission. The widget refresh rides the existing foreground service; widgets themselves do not
  schedule `updatePeriodMillis` work beyond the minimum.
- Live checks against `hermes.shreyaskamat.in` need the user's yes first; installing the updated plugin on the server
  is the user's or done over SSH with their yes.

## Risks

- **Reading usage may hit the provider each time** rather than a cache. Task 1 measures it; if each read is a provider
  call, the sampler stretches to 10 minutes or only samples while a session is active in the last hour.
- **Forecast quality.** Steady climbs (the user's case) forecast well; bursty use will produce occasional early or late
  warnings. The 95% alert is the backstop; the thresholds are tested in Python with recorded-shape series.
- **iOS widget staleness** is accepted (approach A); the stamp is the mitigation.
- **Profiles sharing a provider** may alert once per profile with devices. Acceptable for one user; noted for later.

## Testing

- Python: sampler period detection, slope and run-out, the 50% floor, once-per-period and re-arm rules, `limited`
  state, render copy and `text` mode, muted providers, the route's shape and auth audit, outbox integration.
- Dart: route parsing, capability gating, the strip's forecast line, settings switches writing `usage`/`usage.muted`,
  snapshot contents (tightest window, `@profile` resolution, active server only, cleared on sign-out, none in demo),
  the Android service's refresh step where it is testable in Dart.
- Widgets: layout goldens are not possible for native widgets; checked on the Moto G45 in the device pass. iOS waits
  for a Mac (`ios-deferred.md`).
- Live: plugin installed on the user's server, then an alert forced by a test hook (a debug-only route or a test
  history file) rather than by really using up a subscription.

## Left to the builder

- Exact names of files, classes and settings keys beyond those above; the segment split (Opus for the sampler and
  forecast, the Android service change and the native widgets; Sonnet for app UI; Haiku for copy and docs).
- How the debug-only forced alert is triggered, as long as it is off in release.
- The `home_widget` version (latest that supports the app's Flutter and AGP) and the App Group identifier
  (`group.com.iflotech.iris` unless that clashes with provisioning).
