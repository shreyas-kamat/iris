# 9.3 Offline Cache Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans (the Phase 9 run book forbids subagents) to
> implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking. Run book:
> `docs/superpowers/plans/2026-11-06-phase9-run.md`; log: `2026-11-06-phase9-progress.md`.

**Goal:** Iris shows every chat, file it has seen, and settings screen from a saved copy when the Hermes server is down,
queues messages, renames and deletes for when it is back, and writes a lasting **Server Offline** line into a chat whose
reply the server dropped.

**Architecture:** Approach B of the spec, realised at the boundaries that already exist. Read-mostly GETs and three RPC
reads are saved and answered by a `ReadCache` that `ApiClient.get` and `DashboardSession.call` consult. Chat history is
saved as raw rows in `CachedMessages` by `ChatHistorySync`, and `OfflineChatBackend` (wrapping `DashboardChat`) serves
history pages from those rows, with Server Offline markers spliced in, online and offline alike. Writes made offline go
to an `OutboxEngine` over the existing `Outbox` table. A `SyncEngine` downloads every chat while the app is open, and a
`FileStore` keeps seen images under a 500 MB LRU cap.

**Tech Stack:** Flutter 3.41.6 stable / Dart 3.11, flutter_riverpod 3.3, drift 2.34 (present), dio 5.11 (present),
path_provider (add only if not already a dependency).

**Spec:** `docs/superpowers/specs/2026-11-23-offline-cache-design.md`

## Global Constraints

- Branch `feat/offline-cache` (cut from `feat/push`). Flutter must stay on `stable` 3.41.6.
- Commits under the user's name only: no `Co-Authored-By`, no `Claude-Session` line. Add files by name; never `git add -A`;
  never commit `android/gradle.properties`, `store/screenshots/`, or regenerated `windows/flutter/*` files.
- Nothing throws past `lib/data`. Every wire read goes through `Json`; never cast decoded JSON.
- Phase 3 profile scoping holds for every cached route: a named profile is sent, `default` is not, except
  `/api/profiles/sessions`, which always sends `profile`. Cache keys include the query, so scoping carries into the cache.
- Every cached row is scoped by **server and profile**. Nothing from one server or profile is ever returned for another.
- Code style: `library;` doc comment per file, `///` docs that say why, single quotes, relative imports in `lib/`,
  `package:iris/...` in `test/`, sorted imports, `const` wherever possible. Never `dart format` whole `lib`/`test`.
- At the end of every task: `flutter analyze lib test` shows only the 3 pre-existing infos, and
  `flutter test --exclude-tags live` passes.
- Values from the spec: silence before a check **45 s**; ping timeout **10 s**; one marker per outage per chat; history
  rows **120** per request; conversation pages **50**; sync **two chats at a time**, paused while a turn runs; file cap
  **500 MB** per device across servers; marker text **Server Offline**; offline line **"Offline · saved <age>"** (or
  **"Offline · not saved yet"**); disabled-control note **"Needs your server"**; queued user turn **"Waiting to send"**.
- Not queued offline (controls disabled): settings changes, approvals and every prompt card, undo, branch, compress,
  steer, slash commands, interrupt, archive, voice, dictation, search.
- Demo mode is never cached and never wrapped.
- Database stays in the app sandbox; iOS cache directories are excluded from backup (Android already has
  `allowBackup="false"`).

## Review Focus

1. **App killed mid-flush.** A queued message whose submit was sent but not confirmed must not be sent again on the next
   launch if Hermes already stored it. Pinned in Task 6: `a submit that timed out is not resent when history has it`.
2. **Tunnel down answers with an HTTP error, not a socket error.** Cloudflare answers 502/530 when the origin is gone;
   reads must still fall back to the saved copy. Pinned in Task 3: `a 530 from the proxy serves the saved copy`.
3. **A slow but live server never gets a marker.** A three-minute tool step with pings answering must not mark. Pinned
   in Task 8: `pings that answer keep waiting without a marker`.
4. **A chat deleted on the server while messages wait for it.** The queue must drop them with a notice, not retry
   forever. Pinned in Task 6: `a refusal drops the item, restores the screen and says why`.
5. **A marker in an older page.** After paging back, the marker must appear in the page that holds its anchor, once.
   Pinned in Task 5: `a marker lands in the earlier page that holds its anchor`.

---

## File map

| File | Responsibility |
|---|---|
| `lib/data/db/database.dart` (modify) | v5 schema: `profile` columns, `OfflineMarkers`, `CachedFiles`, keys; `forgetServer` extended |
| `lib/data/offline/offline_store.dart` | All cache reads/writes over the database (`OfflineStore`, `ChatKey`, `CachedRow`, `MarkerRecord`) |
| `lib/data/offline/read_cache.dart` | Saves allow-listed GET bodies and RPC reads; answers them when unreachable |
| `lib/data/offline/history_sync.dart` | `HistoryRowsSource`, `HistoryRows`, `ChatHistorySync.refresh` (incremental) |
| `lib/data/offline/cached_history.dart` | Builds `HistoryPage`s from saved rows with markers spliced in |
| `lib/data/offline/offline_chat_backend.dart` | `ChatBackend` wrapper: history from cache, offline failures, list overlays, outbox writes |
| `lib/data/offline/outbox_engine.dart` | Queue, flush per chat, id mapping, cancel, rollback |
| `lib/data/offline/sync_engine.dart` | Download every chat; change detection; push priority; pacing |
| `lib/data/offline/file_store.dart` | Seen images on disk, LRU 500 MB |
| `lib/data/chat/chat_backend.dart` (modify) | `DashboardChat` implements `HistoryRowsSource`; `ping()` |
| `lib/data/chat/chat_models.dart` (modify) | `OfflineMarker` item; `UserTurn.sendState`, `outboxId` |
| `lib/data/net/api_client.dart`, `lib/data/rpc/dashboard_session.dart` (modify) | consult `ReadCache` |
| `lib/data/repositories/server_repository.dart` (modify) | create and feed `ReadCache` per server |
| `lib/features/chat/server_offline_watch.dart` | silence → ping → marker decision |
| `lib/features/chat/chat_controller.dart`, `chat_state.dart`, `transcript_view.dart`, `chat_screen.dart` (modify) | offline open, waiting turns, marker |
| `lib/app/offline_providers.dart` | providers for store, engines, file store, offline line |
| `lib/app/providers.dart` (modify) | wrap the chat backend; list providers no longer gated on live |
| `lib/design/components/offline_line.dart` | the shared "Offline · saved …" line |
| `lib/features/settings/storage_section.dart` | Settings → Storage |
| `test/live/offline_probe_live_test.dart` | Task 1 probe (read-only) |

---

### Task 1: Live probe of the history and list routes (read-only)

Tell the user first: read-only GETs on their server with the live config (`~/.iris-live.json`); no writes, no sessions
created. Wait for a yes.

**Files:**
- Create: `test/live/offline_probe_live_test.dart` (tag `live`)

**Interfaces:**
- Produces: a "Probe findings" section appended to this plan, answering F1–F5. Later tasks read it.

- [x] **Step 1: Write the probe** — for the user's newest conversation with more than 120 rows (default profile) and one
  conversation in a named profile, print (never log content, only shapes and counts):
  - F1: `GET /api/sessions/{id}/messages?order=latest&offset=0&limit=5` — is `pagination.order == "latest"`; are rows
    oldest-first or newest-first inside the page; at `offset=5` do they continue backwards?
  - F2: each message row's keys: is there a stable `id`, and a `timestamp`/`created_at`?
  - F3: `/api/profiles/sessions?profile=…&limit=3` row keys: is there `last_active`/`updated_at`/`message_count`?
  - F4: `GET /api/sessions/{id}` keys (`message_count`).
  - F5: the named profile's history over REST with `?profile=` answers 200 without any `session.resume`.
- [x] **Step 2: Run** `flutter test --tags live --run-skipped test/live/offline_probe_live_test.dart` — expected: passes
  and prints F1–F5.
- [x] **Step 3: Write "Probe findings"** at the end of this plan. If F1 shows newest-first rows inside a page, or F2 has
  no stable id, the rule in Task 4 Step 3 changes as written there; anything else that contradicts this plan is a stop
  (run book rule 7).
- [x] **Step 4: Commit** `test(offline): read-only probe of history and list routes` with the plan.

---

### Task 2: Schema v5 and `OfflineStore`

**Files:**
- Modify: `lib/data/db/database.dart` (then `dart run build_runner build --delete-conflicting-outputs`)
- Create: `lib/data/offline/offline_store.dart`
- Test: `test/data/offline/offline_store_test.dart`, `test/data/db/migration_v5_test.dart`

**Interfaces:**
- Produces:
  - `final class ChatKey { const ChatKey(this.serverId, this.profile, this.sessionId); }` with `==`/`hashCode`.
  - `final class CachedRow { final int ordinal; final Json row; }`
  - `final class MarkerRecord { String id; ChatKey chat; DateTime at; int rowsBeforeTurn; String? prompt; }`
  - `final class SavedDoc { final Json body; final DateTime savedAt; }`
  - `OfflineStore(IrisDatabase db)`:
    - `Future<int> rowCount(ChatKey chat)`
    - `Future<List<CachedRow>> rows(ChatKey chat, {required int from, required int to})` (ordinals `[from, to)`, oldest first)
    - `Future<void> appendRows(ChatKey chat, int fromOrdinal, List<Json> rows)` (upsert by ordinal)
    - `Future<void> replaceRows(ChatKey chat, List<Json> rows)` (delete all, insert 0..n-1)
    - `Future<void> forgetChat(ChatKey chat)` (rows, markers, session row)
    - `Future<void> addMarker(MarkerRecord marker)`; `Future<List<MarkerRecord>> markers(ChatKey chat)`
    - `Future<void> moveChat(ChatKey from, String newSessionId)` (rows, markers, session row; for offline-created chats)
    - `Future<void> upsertSessions(String serverId, String profile, List<Json> rows, {required bool archived})`
    - `Future<List<Json>> sessionRows(String serverId, String profile, {required bool archived})` (server order)
    - `Future<void> removeSessionsNotIn(String serverId, String profile, Set<String> keep)` (cascades `forgetChat`)
    - `Future<void> setSynced(ChatKey chat, {required int messageCount, String? lastActive})`;
      `Future<({int messageCount, String? lastActive})?> syncedState(ChatKey chat)`
    - `Future<void> setSyncPriority(ChatKey chat)`; `Future<List<String>> prioritySessions(String serverId, String profile)`;
      `Future<void> clearSyncPriority(ChatKey chat)`
    - `Future<void> putDoc(String serverId, String key, Json body)`; `Future<SavedDoc?> doc(String serverId, String key)`
    - `Future<int> databaseBytes()`

- [ ] **Step 1: Write the failing tests** (in-memory `NativeDatabase.memory()`):
  - `rows are scoped by server and profile`: append to `ChatKey('s1','default','a')`; `rows(ChatKey('s1','work','a'))`
    and `rows(ChatKey('s2','default','a'))` are empty.
  - `appendRows upserts by ordinal and rows returns oldest first`.
  - `replaceRows renumbers from zero`.
  - `forgetChat removes rows, markers and the session row`.
  - `moveChat carries rows and markers to the new id`.
  - `removeSessionsNotIn forgets the chats that went`.
  - `forgetServer clears every offline table for that server only` (extends the existing behaviour to `OfflineMarkers`,
    `CachedFiles`).
  - Migration test `v4 database with servers and preferences opens as v5 with data kept`.
- [ ] **Step 2: Run** `flutter test test/data/offline/offline_store_test.dart test/data/db/migration_v5_test.dart` —
  expected FAIL (missing members).
- [ ] **Step 3: Implement.** Schema v5: add `profile` (text, default `'default'`) to `CachedSessions`, `CachedMessages`,
  `CachedDocuments`, `Outbox` and make it part of the first three's primary keys (drift: recreate those three tables in
  `onUpgrade` with `migrator.alterTable(TableMigration(...))`; they hold no data before v5). `CachedSessions` gains
  `syncPriority` (bool), `lastActive` (text, nullable; the server's raw value). New tables:
  `OfflineMarkers(serverId, profile, sessionId, id, at, rowsBeforeTurn, prompt?)` key `{serverId, id}`;
  `CachedFiles(key, serverId, fileName, bytes, lastUsed, contentType, pinned)` key `{key}` (`pinned` = queued attachment,
  exempt from the cap). `CachedDocuments` key text stays the full cache key (Task 3). `forgetServer` also clears
  `OfflineMarkers` and `CachedFiles` rows (file deletion on disk is Task 10's `FileStore.forgetServer`).
- [ ] **Step 4: Run the tests** — expected PASS; then the full suite.
- [ ] **Step 5: Commit** `feat(offline): schema v5 and the offline store`.

---

### Task 3: `ReadCache` for GETs and RPC reads

**Files:**
- Create: `lib/data/offline/read_cache.dart`
- Modify: `lib/data/net/api_client.dart` (`get` consults `readCache`), `lib/data/rpc/dashboard_session.dart` (`call`
  consults the same cache), `lib/data/repositories/server_repository.dart` (one `ReadCache` per server; `live` follows
  the session's `LinkState`)
- Test: `test/data/offline/read_cache_test.dart`

**Interfaces:**
- Consumes: `OfflineStore.putDoc/doc`.
- Produces:
  - `final class ReadCache { ReadCache(OfflineStore store, String serverId, {DateTime Function() clock}); bool live; }`
  - `Future<Result<Json>> get(String path, Map<String, Object?>? query, Future<Result<Json>> Function() fetch)`
  - `Future<Result<Json>> call(String method, Map<String, Object?>? params, Future<Result<Json>> Function() fetch)`
  - `static bool unreachable(IrisFailure f)`: `offline`, `timeout`, or `server` with HTTP status 502, 503, 504 or 520–530.
  - `Stream<DateTime?> get servedFromCache` — emits the saved time each time an answer came from the cache, null when
    a fresh answer arrived (feeds the offline line).
  - `ApiClient.readCache` and `DashboardSession.readCache`: nullable settable fields.
- Cacheable GET paths (prefix match): `/api/profiles/sessions`, `/api/profiles` (exact), `/api/cron/jobs`,
  `/api/cron/delivery-targets`, `/api/plugins/kanban/board`, `/api/plugins/kanban/tasks/`, `/api/plugins/iris/`
  (GETs only), `/api/config`, `/api/audio/voice-live/status`, `/api/profiles/*/soul`, `/api/sessions/*` without
  `/messages` (the session row). Not cached: `/api/status`, `/api/auth/*`, `/api/media`, `/api/sessions/search`,
  `/api/sessions/*/messages` (Task 4 owns history).
- Cacheable RPC: `commands.catalog`; `model.options` (key drops `session_id`; it also carries provider usage, so this
  covers the usage screen); `config.set` only when `params.value == 'status'`. Server capabilities and the plugin
  version are already kept in `Servers.capabilitiesJson` and `/api/plugins/iris/capabilities` is in the GET list.
- Cache key: `'$profileOrDash:$path?${sorted query}'` for GETs, `'rpc:$method:${sorted params minus session_id}'`.

- [ ] **Step 1: Write the failing tests:**
  - `a fresh answer is saved and returned`.
  - `offline with a saved copy answers at once without fetching` (`live = false`; fetch counter stays 0).
  - `offline without a saved copy fails as offline without fetching`.
  - `a 530 from the proxy serves the saved copy` (Review Focus 2): `live = true`, fetch returns
    `Err(IrisFailure.server(status: 530))` → result is the saved body; `servedFromCache` emitted the saved time.
  - `an unauthorized answer is passed through, not hidden by the cache`.
  - `uncacheable paths are never saved` (`/api/status`, `/api/sessions/x/messages`).
  - `model.options key ignores the session id`.
  - `config.set is cached only for the busy status read`.
  - `keys are scoped by server` (two caches over one store).
- [ ] **Step 2: Run** `flutter test test/data/offline/read_cache_test.dart` — expected FAIL.
- [ ] **Step 3: Implement** and wire: in `ServerRepository.sessionFor`, create `ReadCache(store, config.id)`, set it on
  `connection.client.readCache` and `session.readCache`, and set `cache.live` in the existing `session.states` listener.
  Use `IrisFailure`'s existing status field; if it has none, add `int? status` to the `server` failure in `api_client.dart`.
- [ ] **Step 4: Run** the tests, then the full suite — expected PASS.
- [ ] **Step 5: Commit** `feat(offline): save read-mostly answers and serve them when the server is unreachable`.

---

### Task 4: Raw history rows and `ChatHistorySync`

**Files:**
- Create: `lib/data/offline/history_sync.dart`
- Modify: `lib/data/chat/chat_backend.dart` (`DashboardChat implements HistoryRowsSource`)
- Test: `test/data/offline/history_sync_test.dart`

**Interfaces:**
- Produces:
  - `final class HistoryRows { final List<Json> rows; /* oldest first */ final int total; }`
  - `abstract interface class HistoryRowsSource { Future<Result<int>> messageCount(String storedId); Future<Result<HistoryRows>> rowsFrom(String storedId, {required int start, required int count}); }`
    (`start` counts from the **oldest** row.)
  - `ChatHistorySync(OfflineStore store, HistoryRowsSource source, {required String serverId, required String profile})`
    with `Future<Result<int>> refresh(String storedId)` returning the saved row count.

- [ ] **Step 1: Write the failing tests** against a fake `HistoryRowsSource` holding N rows with ids:
  - `a first refresh saves every row in 120-row requests` (N = 250 → 3 requests, 250 rows saved in order).
  - `an unchanged chat costs one count request`.
  - `new rows at the end are appended` (saved 250, server 260 with the same row 249 → one request for 10 rows).
  - `a rewritten tail is fetched again in full` (undo: row 249's id changed → `replaceRows` with all rows).
  - `a failure leaves the saved rows untouched`.
- [ ] **Step 2: Run** `flutter test test/data/offline/history_sync_test.dart` — expected FAIL.
- [ ] **Step 3: Implement.** `DashboardChat.messageCount` reads `message_count` from `GET /api/sessions/{id}` (as
  `history` does today). `rowsFrom` maps an oldest-based window onto the server's ordering: with
  `pagination.order == "latest"`, `offset = total - start - count`, then reverse the page if Task 1 F1 found rows
  newest-first inside a page; otherwise use `offset = start` directly. `refresh` algorithm:
  1. `total = messageCount`; `saved = rowCount`.
  2. If `saved > 0 && saved <= total`: fetch `rowsFrom(start: saved - 1, count: 1)`; if its id (F2's id key; if F2 found
     none, compare the row's role + content) equals the saved last row's → fetch `[saved, total)` in 120-row requests and
     `appendRows`; done.
  3. Otherwise fetch `[0, total)` in 120-row requests and `replaceRows`.
  Then `setSynced(messageCount: total)`.
- [ ] **Step 4: Run** the tests, then the full suite — expected PASS.
- [ ] **Step 5: Commit** `feat(offline): save chat history rows incrementally`.

---

### Task 5: `CachedHistory`, the marker item, and `OfflineChatBackend` reads

**Files:**
- Create: `lib/data/offline/cached_history.dart`, `lib/data/offline/offline_chat_backend.dart`
- Modify: `lib/data/chat/chat_models.dart` (`OfflineMarker`), `lib/features/chat/transcript_view.dart` (draws it),
  `lib/app/providers.dart` (wrap; un-gate list providers), `lib/app/offline_providers.dart` (new)
- Test: `test/data/offline/cached_history_test.dart`, `test/data/offline/offline_chat_backend_test.dart`

**Interfaces:**
- Consumes: Tasks 2–4.
- Produces:
  - `final class OfflineMarker extends TranscriptItem { const OfflineMarker({required String id, required this.at}); final DateTime at; }`
  - `CachedHistory(OfflineStore store)`: `Future<HistoryPage> page(ChatKey chat, {HistoryCursor? before})`. Saved-row
    cursors are `HistoryCursor(offset: startOrdinal, fromNewest: false)`; a `fromNewest: true` cursor handed in from an
    older server page is converted with `start = rowCount - offset`.
  - `OfflineChatBackend implements ChatBackend, MediaImageBackend, SurfaceBackend`:
    `OfflineChatBackend(DashboardChat inner, {required OfflineStore store, required String serverId, required bool Function() live, OutboxEngine? outbox, FileStore? files})`
    (`outbox` arrives in Task 6 and `files` in Task 10; until then offline writes fail as offline and media passes through)
    plus `Future<Result<void>> ping()` (delegates to a new `DashboardChat.ping()` → `RpcClient.ping(timeout: 10 s)`;
    offline → `Err(offline)`).
  - Providers in `offline_providers.dart`: `offlineStoreProvider`, `cachedHistoryProvider`.

Marker splice rule (Task 8 writes markers; this task places them): for a marker with `rowsBeforeTurn = r` and
`prompt = p`, its anchor is the first saved row at ordinal ≥ `r` whose role is `user` and whose text (envelope stripped)
equals `p`; the marker goes right after that row. With no such row (Hermes never stored the prompt, or `p` is null), it
goes after ordinal `r - 1` (at the top when `r == 0`). Markers sort by `at` when two share an anchor. This refines the
spec's "ordinal of the last stored row": a prompt stored after the last refresh would otherwise land after the marker.

- [ ] **Step 1: Write the failing tests:**
  - `cached_history`: `the newest page is the last 120 rows with an earlier cursor`;
    `the earlier page ends where the newer one began`; `a server cursor counted from the newest is converted`;
    `a marker sits after the prompt of the turn it stopped`; `a marker without its prompt sits after the last row known`;
    `a marker lands in the earlier page that holds its anchor` (Review Focus 5; it appears once across both pages).
  - `offline_chat_backend`: `online history refreshes the saved rows then serves them`;
    `offline history is served from saved rows without a request`; `offline resume fails as offline`;
    `offline calls outside the queue fail as offline without a request` (one each: `steer`, `undo`, `answerApproval`,
    `switchModel`, `search`); `events, reconnected and liveChanges pass through`.
- [ ] **Step 2: Run** both test files — expected FAIL.
- [ ] **Step 3: Implement.** `history` online: `ChatHistorySync.refresh` then `CachedHistory.page`; if the refresh fails
  with an unreachable failure, serve the saved page; if it fails otherwise and nothing is saved, return the failure.
  Build items with `HistoryParser.transcript({'messages': rows})` per contiguous run between markers, so tool rows keep
  their pairing. `OfflineMarker` renders in `transcript_view.dart` as a quiet centred divider: "Server Offline · 14:02"
  (time in the device's format), `palette.inkMuted`, semantics label "Server offline at 14:02". Add the new case to every
  exhaustive `switch` over `TranscriptItem` (analyzer lists them). In `providers.dart`, `activeChatProvider` wraps the
  `DashboardChat`; `conversationsProvider` and `profilesProvider` no longer return null when the link is not live (their
  reads go through the `ReadCache`).
- [ ] **Step 4: Run** the tests, then the full suite — expected PASS (update tests that expected null lists offline).
- [ ] **Step 5: Commit** `feat(offline): serve chat history and lists from the saved copy`.

---

### Task 6: `OutboxEngine`

**Files:**
- Create: `lib/data/offline/outbox_engine.dart`
- Modify: `lib/data/db/database.dart` only if a column is missing (prefer the existing `Outbox` columns)
- Test: `test/data/offline/outbox_engine_test.dart`

**Interfaces:**
- Consumes: `ChatBackend` (the inner `DashboardChat`), `OfflineStore`, `FileStore.pin/unpin` (Task 10; until then a
  `FileStore` fake in tests and the attachment bytes in `payloadJson` as base64 — Task 10 moves them to the store).
- Produces:
  - `sealed class OutboxItem { int id; String serverId; String profile; String? sessionId; String localId; DateTime createdAt; int attempts; String? lastError; }`
    with `QueuedSend(text, attachments, newChat)`, `QueuedRename(title, previousTitle)`, `QueuedDelete()`.
  - `OutboxEngine(IrisDatabase db, {required String serverId, required ChatBackend Function(String profile) backendFor, DateTime Function() clock})`
    - `Future<QueuedSend> queueSend(String profile, String? storedId, String text, {List<Attachment> attachments})`
      (`storedId == null` → new chat; `localId` becomes the chat's id until created: `local-<uuid>`)
    - `Future<QueuedRename> queueRename(String profile, String storedId, String title, {String? previous})`
    - `Future<QueuedDelete> queueDelete(String profile, String storedId)` (also cancels that chat's queued sends)
    - `Future<void> cancel(int id)`
    - `Stream<List<OutboxItem>> watch(String profile)`; `Future<List<OutboxItem>> pending(String profile)`
    - `Future<void> flush()` — called when the link goes live; no-op if already flushing.
    - `Stream<OutboxNotice> get notices` (`OutboxNotice(String text, String? sessionId)`) for refusals.
    - `Stream<({String localId, String storedId})> get created` for id mapping.

Flush rules: chats flush independently; within a chat items go in `id` order. A send: if `newChat`, `create()`, map
`localId → storedId` (`OfflineStore.moveChat`, update later rows' `sessionId`), emit `created`; else `resume(storedId)`.
Stage attachments with `attach`, `submit` the prompt with `promptWithReferences`, then wait for that runtime session's
`MessageCompleted`, `TurnFailed` or `TurnInterrupted` before the next send in that chat. Delete the row only after
`submit` returned Ok. Rename/delete: call, then delete the row. Unreachable failure: `attempts += 1`,
`nextAttemptAt = now + min(2^attempts, 300) s`, keep. Any other failure (refused): delete the row, emit a notice
("Couldn't send to <title>: <reason>"), and for a rename the caller restores the previous title.
Double-send guard (Review Focus 1): before submitting an item with `attempts > 0`, refresh history and skip the submit if
a user row with the same text (envelope stripped) exists at an ordinal ≥ the count recorded when the item was first
tried (store it in `payloadJson` as `rowsAtFirstTry`).

- [ ] **Step 1: Write the failing tests** (fake backend with scripted results and an event controller):
  - `sends in order, one at a time per chat` (second submit only after the first's `MessageCompleted`).
  - `two chats flush independently`.
  - `a queued new chat is created, mapped, then its message is sent`.
  - `attachments are staged before the prompt`.
  - `an unreachable failure keeps the item and backs off`.
  - `a refusal drops the item, restores the screen and says why` (Review Focus 4: send to a deleted chat → notice; rename
    refused → notice carries the previous title).
  - `a submit that timed out is not resent when history has it` (Review Focus 1).
  - `items survive a new engine over the same database` (app kill).
  - `cancel removes a waiting item and it is never sent`.
  - `queueDelete cancels that chat's waiting sends`.
- [ ] **Step 2: Run** `flutter test test/data/offline/outbox_engine_test.dart` — expected FAIL.
- [ ] **Step 3: Implement** per the rules above. `OfflineChatBackend`: offline `rename`/`delete` → queue and return Ok;
  `conversations`/`archivedConversations` overlay pending items (renamed titles, deleted rows removed, new chats on top
  with their first message's first 40 characters as the title until the server names them).
- [ ] **Step 4: Run** the tests, then the full suite — expected PASS.
- [ ] **Step 5: Commit** `feat(offline): queue sends, renames and deletes for when the server is back`.

---

### Task 7: Chat screen offline

**Files:**
- Modify: `lib/data/chat/chat_models.dart` (`UserTurn.sendState`, `outboxId`), `lib/features/chat/chat_controller.dart`,
  `chat_state.dart`, `chat_screen.dart`, `transcript_view.dart`; `lib/app/offline_providers.dart` (`outboxEngineProvider`,
  flush on link live)
- Test: `test/features/chat/chat_offline_test.dart`

**Interfaces:**
- Consumes: `OfflineChatBackend`, `OutboxEngine`.
- Produces: `enum SendState { sent, waiting, retrying }`; `UserTurn({..., this.sendState = SendState.sent, this.outboxId})`;
  `ChatController.cancelWaiting(int outboxId)`; `ChatController({..., OutboxEngine? outbox, bool Function()? live})`.

- [ ] **Step 1: Write the failing tests** (widget + controller, fake backend offline):
  - `opening a chat offline shows its saved history and no error`.
  - `a message typed offline appears as Waiting to send`.
  - `a new chat started offline queues its first message`.
  - `cancelling a waiting message removes it`.
  - `when the link returns the chat resumes and the waiting message is sent` (state goes `waiting` → `sent`, history
    reloaded).
  - `offline, the controls outside the queue show Needs your server` (model chip, effort, attach-from-camera if any,
    mic, approval buttons: disabled with that tooltip/semantics hint).
  - `an approval card offline says it can be answered once the server is back`.
- [ ] **Step 2: Run** the test file — expected FAIL.
- [ ] **Step 3: Implement.** `open()` offline: history (served from cache) and no resume error notice; `send()` offline:
  `queueSend`, add a `UserTurn(sendState: waiting, outboxId: …)`; the controller listens to `outbox.watch(profile)` to
  move turns to `retrying`/drop cancelled ones, and to `created` to adopt a new chat's stored id. On `reconnected`, the
  existing `_reattach` runs, then `outbox.flush()` (the engine owns flushing; the controller only reflects it). Waiting
  turns show "Waiting to send" under the bubble; long-press → Cancel.
- [ ] **Step 4: Run** the tests, then the full suite — expected PASS.
- [ ] **Step 5: Commit** `feat(offline): read and write a chat while the server is offline`.

---

### Task 8: Server Offline marker

**Files:**
- Create: `lib/features/chat/server_offline_watch.dart`
- Modify: `lib/features/chat/chat_controller.dart`, `chat_state.dart` (`withMarker`)
- Test: `test/features/chat/server_offline_watch_test.dart`, add to `test/features/chat/chat_offline_test.dart`

**Interfaces:**
- Produces: `ServerOfflineWatch({required Future<Result<void>> Function() ping, required void Function() onOffline, Duration silence = const Duration(seconds: 45), Duration pingTimeout = const Duration(seconds: 10)})`
  with `void turnStarted()`, `void eventSeen()`, `void turnEnded()`, `void linkLost()`, `void linkBack()`, `void dispose()`.
  Uses `Timer` (tests use `fake_async`).

Rules: armed only between `turnStarted` and `turnEnded`. After `silence` with no `eventSeen`, call `ping` (bounded by
`pingTimeout`). Ok → re-arm for another `silence`. Err or timeout → `onOffline`. `linkLost` while armed → `onOffline` at
once. After `onOffline`, no second call until `linkBack`. The controller's `onOffline`: append
`OfflineMarker(id: 'offline-<ms>', at: clock())` to the transcript and `OfflineStore.addMarker(MarkerRecord(…,
rowsBeforeTurn: <saved row count when the turn started>, prompt: <the turn's user text, envelope stripped>))`.

- [ ] **Step 1: Write the failing tests:**
  - `silence then a failed ping marks once`.
  - `pings that answer keep waiting without a marker` (Review Focus 3: 3 minutes of silence, every ping Ok → no call).
  - `a ping that does not answer in 10 s marks`.
  - `a link drop during a turn marks at once`.
  - `no second marker until the link has come back`.
  - `idle chats are never checked` (no ping without `turnStarted`).
  - controller: `a marker survives reopening the chat` (marker written, controller disposed, new controller opens the
    same chat from cache → `OfflineMarker` present after the prompt).
- [ ] **Step 2: Run** both test files — expected FAIL.
- [ ] **Step 3: Implement** and wire into `ChatController`: `turnStarted` when a submit returns Ok (and on resume of a
  running turn), `eventSeen` in `_onEvent` for this session, `turnEnded` when `running` goes false, `linkLost`/`linkBack`
  from `backend.liveChanges`.
- [ ] **Step 4: Run** the tests, then the full suite — expected PASS.
- [ ] **Step 5: Commit** `feat(offline): mark a chat Server Offline when the server goes quiet mid-reply`.

---

### Task 9: `SyncEngine` and push priority

**Files:**
- Create: `lib/data/offline/sync_engine.dart`
- Modify: `lib/app/offline_providers.dart` (`syncEngineProvider`, started while the app is resumed and the link live),
  the push code that handles an incoming event or tap (`lib/data/push/push_controller.dart` or `push_intents.dart`:
  call `OfflineStore.setSyncPriority`)
- Test: `test/data/offline/sync_engine_test.dart`

**Interfaces:**
- Produces: `SyncEngine({required ChatBackend Function(String profile) backendFor, required ChatHistorySync Function(String profile) historyFor, required OfflineStore store, required String serverId, required bool Function() turnRunning, Duration pause = const Duration(milliseconds: 250)})`
  with `Future<void> run()`, `void stop()`, `Stream<SyncProgress> get progress`
  (`SyncProgress(int done, int total, DateTime? lastSynced)`), `Future<void> syncNow()`.

Algorithm per profile from `profiles()`: page `conversations(offset)` and `archivedConversations(offset)` (50 per page)
until a short page; `upsertSessions`; `removeSessionsNotIn` with every id seen (only if every page loaded). Chats to
fetch: priority first, then never synced, then `message_count` or `last_active` (F3) differs, then (no `last_active`
field) chats in the first page. Fetch two at a time with `ChatHistorySync.refresh`, `pause` between requests; while
`turnRunning()` is true, wait. Progress is stored with `putDoc(serverId, 'sync:state', …)` so a restart resumes: chats
already refreshed are skipped by the change check. `lastSynced` = the end time of the last full pass.

- [x] **Step 1: Write the failing tests:**
  - `a first sync saves every chat in every profile`.
  - `a second sync fetches only changed chats`.
  - `chats gone from the server are forgotten`.
  - `a list page that fails forgets nothing`.
  - `push-flagged chats go first`.
  - `sync waits while a turn is running`.
  - `never more than two chats at once`.
- [x] **Step 2: Run** the test file — expected FAIL.
- [x] **Step 3: Implement** and wire: run on app resume when the link is live, and on each `reconnected`; stop on pause
  or server switch. Push: when the push layer handles a reply/approval/job event or tap naming a stored session, call
  `setSyncPriority`.
- [x] **Step 4: Run** the tests, then the full suite — expected PASS.
- [x] **Step 5: Commit** `feat(offline): download every chat while the app is open`.

---

### Task 10: `FileStore`

**Files:**
- Create: `lib/data/offline/file_store.dart`
- Modify: `OfflineChatBackend.loadMediaImage`; `lib/design/components/markdown_image.dart` (load through the store);
  GenUI `Image` in `lib/features/genui/render/` (same); `OutboxEngine` (attachments pinned in the store); iOS
  `AppDelegate.swift` or a Dart call that sets `NSURLIsExcludedFromBackupKey` on the cache directory
- Test: `test/data/offline/file_store_test.dart`

**Interfaces:**
- Produces: `FileStore(IrisDatabase db, Directory root, {int capBytes = 500 * 1024 * 1024, DateTime Function() clock})`
  with `Future<Uint8List?> read(String key)` (touches `lastUsed`), `Future<void> write(String key, String serverId, Uint8List bytes, {String? contentType, bool pinned = false})`,
  `Future<void> unpin(String key)`, `Future<int> totalBytes()`, `Future<void> clear()` (keeps pinned),
  `Future<void> forgetServer(String serverId)`. Keys: `media:<serverId>:<path>`, `web:<url>`, `outbox:<id>:<n>`.
  Root: `<application support>/iris-files/`.
- `Future<Uint8List?> loadWebImage(String url)` helper used by `MarkdownImage` (via `Image.memory` once loaded; the
  existing tap-to-load consent is unchanged and still required before a first network fetch).

- [ ] **Step 1: Write the failing tests** (temp directory):
  - `a write then read returns the bytes`.
  - `going over the cap removes the least recently used first` (cap 1000 bytes; writes of 400 ×3, read #1, write #4 →
    #2 removed).
  - `pinned files are never evicted`.
  - `clear keeps pinned files`.
  - `forgetServer removes that server's files only`.
  - widget: `an image seen online shows offline from the store`; `an image never seen shows the placeholder offline`
    ("Saved copy cleared; open online to load" when a row was evicted, the existing tap card otherwise).
- [ ] **Step 2: Run** — expected FAIL.
- [ ] **Step 3: Implement** and wire. `forgetServer` in `ServerRepository.remove` (or wherever `IrisDatabase.forgetServer`
  is called) also calls `FileStore.forgetServer`.
- [ ] **Step 4: Run** the tests, then the full suite — expected PASS.
- [ ] **Step 5: Commit** `feat(offline): keep seen images on the phone under a 500 MB cap`.

---

### Task 11: Offline line, disabled controls, Settings → Storage

**Files:**
- Create: `lib/design/components/offline_line.dart`, `lib/features/settings/storage_section.dart`
- Modify: the screens that show server data (conversation list, archived, chat, displays, cron, tasks, settings model
  and profile rows, voice settings), `lib/features/settings/settings_screen.dart`
- Test: `test/design/offline_line_test.dart`, `test/features/settings/storage_section_test.dart`, updates to screen tests

**Interfaces:**
- Produces: `OfflineLine()` (reads `offlineLineProvider`: null online; else `(savedAt: DateTime?)` from the newest
  `ReadCache.servedFromCache` value or the server's `lastConnectedAt`), text "Offline · saved 2 h ago" with the app's
  existing relative-time helper, or "Offline · not saved yet". `NeedsServer` wrapper: disables its child offline and
  adds the hint "Needs your server".
- Storage section: rows "Saved chats" (database size), "Saved files" (`FileStore.totalBytes` of 500 MB), "Last synced"
  (`SyncProgress.lastSynced`, or "Syncing 12 of 140" during a pass), buttons **Sync now** and **Clear saved files**
  (confirm sheet; history stays). Hidden in demo mode.

- [ ] **Step 1: Write the failing tests:** `the line shows the saved age offline and nothing online`;
  `not saved yet when nothing was saved`; `needs-server controls are disabled offline with the hint`;
  storage: `shows sizes, last synced and both buttons`; `Clear saved files asks first and keeps history`;
  `hidden in the demo`.
- [ ] **Step 2: Run** — expected FAIL.
- [ ] **Step 3: Implement** and place `OfflineLine` under each screen's header; wrap the Non-goal controls in
  `NeedsServer`. Regenerate only the goldens whose screens changed, and look at each (light and dark) before committing.
- [ ] **Step 4: Run** the tests, then the full suite — expected PASS.
- [ ] **Step 5: Commit** `feat(offline): offline line, disabled controls and Settings storage`.

---

### Task 12: Demo mode and phase check

**Files:** `test/demo/` (as needed)

- [ ] **Step 1: Write the failing test** `demo mode writes nothing to the offline tables` (run the demo flow test, then
  assert `CachedMessages`, `CachedSessions`, `CachedDocuments`, `Outbox`, `OfflineMarkers`, `CachedFiles` are empty).
- [ ] **Step 2: Run** — expected PASS if the providers already skip the demo; if FAIL, gate the offended provider on
  `demoModeProvider`.
- [ ] **Step 3: Phase check:** `flutter analyze lib test` (3 old infos only), `flutter test --exclude-tags live` (all
  pass), `flutter build apk --debug --target-platform android-arm64` (builds).
- [ ] **Step 4: Commit** `test(offline): demo mode stays out of the cache` and log.

---

### Task 13: Device pass (Moto G45, with the user)

- [ ] **Step 1:** Install the debug APK over the existing data. Settings → Storage → Sync now; wait for "Last synced".
- [ ] **Step 2:** Airplane mode. Open the chat list (both profiles), an old long chat (Show earlier messages works), a
  chat with images seen before, Displays, Scheduled, Tasks, Settings. Each shows its saved copy with the offline line.
- [ ] **Step 3:** Offline: send a message in an old chat, start a new chat with a message, rename one chat, delete one
  throwaway chat. Force-stop Iris, reopen, all still waiting. Airplane off: each lands on the server (check in the
  Hermes web UI), in order, the new chat gets its server id.
- [ ] **Step 4:** With the user's yes: send a prompt that runs a long tool step, then `systemctl stop hermes-dashboard`
  on the server mid-reply. Within about a minute the chat shows "Server Offline". Start it again; the reply (if Hermes
  finished it) appears after the marker; reopen the chat: the marker is still there.
- [ ] **Step 5:** Record results and Iris-only screenshots in `docs/superpowers/plans/2026-11-23-offline-device/`; log.

---

### Task 14: Final review, PR

- [ ] **Step 1:** Review the whole branch inline (`feat/push...HEAD`) against the spec and this plan's Review Focus.
  Fix defects test-first.
- [ ] **Step 2:** Full suite, analyze, APK build.
- [ ] **Step 3:** With the user's yes only: push `feat/offline-cache`, open the PR (base `feat/push`, or `main` once #42
  and #43 are merged).

---

## Segments and models

| Segment | Tasks | Model | Why |
|---|---|---|---|
| CB1 | 1 | **Sonnet** | Read-only probe; findings may adjust Task 4's rule |
| CB2 | 2–4 | **Sonnet** | Schema, read cache, incremental history: test-first, well specified |
| CB3 | 5–8 | **Opus** | History splice, outbox ordering and double-send guard, offline chat flow, marker timing: subtle correctness |
| CB4 | 9–10 | **Sonnet** | Sync engine and file store |
| CB5 | 11–12 | **Sonnet** | UI, goldens, demo check, phase check |
| CB6 | 13 | **Sonnet** | Device pass with the user and the Moto G45 |
| CB7 | 14 | **Opus** | Whole-branch review, then PR when the user says so |

## Probe findings

Probed 2026-11-25 with `test/live/offline_probe_live_test.dart`, read-only, against the dashboard over the tailnet
(`IRIS_LIVE_BASE_URL=http://100.106.91.101:9119`; the public host answered Cloudflare 502 that day, see the log).
Seven profiles on the server; a default chat with 290 rows and a named-profile (`ananta`) chat were probed.

- **F1 passes.** `order=latest` is honoured: `pagination.order == "latest"`. Rows are **oldest-first inside a page**;
  `offset=5` is the block just before `offset=0` (continues backwards). Without `order` the route says `oldest` and
  `offset=0` is the oldest block. So the plan's Task 4 rule stands as written (no change to Step 3).
- **F2 passes.** Every row has an integer `id` that rises through the chat but is **not contiguous** (53518, 53519,
  53520, 53523, 53580), and a float `timestamp` (epoch seconds). `created_at` is absent. Also `message_uid`, `role`,
  `content`, `tool_calls`, `tool_name`, `reasoning`, `finish_reason`. Use `id` as the stable key, never `id + 1`.
- **F3 passes.** `/api/profiles/sessions` rows carry `last_active`, `message_count`, `started_at`, `ended_at`,
  `archived`, `title`, `preview`, `model`, `source`. The envelope is `{sessions, total, limit, offset, profile_totals,
  errors, storage}`. So change detection can compare `message_count` and the raw `last_active` (Task 9); the
  `ConversationSummary` model just does not carry them yet, so the sync must read the raw row.
- **F4 passes, with a gap.** `GET /api/sessions/{id}` has `message_count` (290) but **no `last_active`**; it has
  `started_at` and `ended_at`. Rows come back flat, not under a `session` key.
- **F5 passes.** A named profile's history answers 200 over REST with `?profile=ananta` and no `session.resume`; the
  page carries `profile` and `session_id` next to `messages` and `pagination`.
