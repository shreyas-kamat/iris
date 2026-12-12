# 9.3 Offline cache — design

Status: draft for the user's review (2026-11-23). Branch `feat/offline-cache`, cut from `feat/push` (PRs #42 GenUI and
#43 push are still open; this PR stacks on #43 the same way).

## Why

The user wants to read their Iris history when the Hermes server is down: open any old chat, see where a conversation
last stopped, and look at their settings, models and the rest as they last were. Today every screen comes live from the
server and is held in memory, so with the server down Iris shows nothing.

Second, mid-reply outages are invisible today. If the server stops answering during a turn, Iris just waits. The user
wants Iris to notice, check whether the server is still there, and if it is not, write **Server Offline** into the chat
at that point. The marker stays in that chat's history for good.

Third, they want to keep working while offline: type messages, rename or delete chats, and have Iris send them when the
server is back.

## Goals

1. **Every chat is on the phone.** All conversations in every profile on every added server are downloaded in the
   background while the app is open and online, then kept current by fetching only the chats that changed.
2. **Everything else you look at is on the phone:** the conversation lists (active and archived), profiles, models and
   model options, slash commands, busy mode, cron jobs and their runs, Kanban tasks, usage, plugin status, server
   capabilities, voice capabilities, and GenUI displays (surfaces) with templates.
3. **Files you have seen are on the phone,** up to 500 MB. Past that, the oldest-used files are cleared from the phone
   only; the message shows a placeholder offline and fetches the file again when opened online.
4. **Offline, every screen shows its saved copy at once,** with a thin line saying it is offline and how old the copy is
   ("Offline · saved 2 h ago"), instead of a spinner or an error.
5. **Server Offline marker.** During a running turn, a stretch of silence makes Iris check the server. If the check
   fails (or the link drops), Iris writes a **Server Offline** line into the chat at that point. It is stored on the
   phone and shown in that chat every time it opens, in the same place.
6. **Offline writes:** sending a message (with attachments), starting a new chat with a first message, renaming a chat,
   and deleting a chat are queued, shown at once, survive an app kill, and are sent in order when the server is back.
7. **Settings → Storage:** space used (history, files), last synced time, **Sync now**, **Clear saved files**.
8. **Push helps sync:** a notification about a chat marks that chat to be synced first the next time the app is open.

## Non-goals

- Changing settings while offline (model switch, reasoning/fast, busy mode, cron and Kanban edits, profile edits,
  plugin install, GenUI switch). Those controls are disabled offline with "Needs your server". Reason: applied hours
  later they can surprise the user and some depend on the server's state at the time.
- Answering approvals, clarify, sudo/secret, login or connection prompts offline. An approval sent late could approve
  something the user would no longer agree to. Offline, the card says it can be answered once the server is back.
- Undo, branch, compress, steer, slash commands, interrupt, archive/unarchive, voice calls and dictation while offline.
  Disabled with the same note. (Archive is a settings-like change on the server; it can be added to the queue later.)
- Syncing while the app is closed. No background job; sync runs while Iris is open.
- Pre-downloading files the user has never opened.
- Showing the marker anywhere but this phone. Hermes's history never contains it, so the web UI and other devices do
  not show it.
- Full-text search offline. Search stays a server call; offline the search box says it needs the server. (A local
  search over the saved copy is a possible later step.)
- "Saved copy first, then refresh" for online opens (approach A below). Online, screens open as fast as today.

## Anti-goals (a failure even if it technically works)

- A queued message is sent twice, sent to the wrong chat, or lost after an app kill.
- A queued write goes out after the user cancelled it.
- A slow but healthy server gets a Server Offline marker. The marker means the check actually failed.
- Offline data from one server or profile shows under another.
- Removing a server leaves its history, files or queue on the phone.
- The first full sync makes live chatting slow or drains the server.
- The file store grows past the cap without the user seeing it.
- Anything in the cache leaves the phone: no cloud backup of the database or files.

## Constraints

- Flutter 3.41.6 **stable** (the repo cannot build on `main`), Riverpod 3, drift 2.34 (already a dependency). New
  packages only if needed; `path_provider` for the file store directory if not already present.
- Nothing throws past `lib/data`. Every wire read goes through `Json`.
- Profile scoping rules from Phase 3 hold for every cached route (named profile sent, `default` not).
- Rows are scoped by server **and profile** (the existing tables are scoped by server only; profile is added).
- The database stays inside the app sandbox. Android already has `allowBackup="false"`; iOS must mark the database and
  file store directories excluded from iCloud backup.
- `IrisDatabase.forgetServer` must also clear the new tables and the server's files.
- Demo mode keeps working: the demo backends are not wrapped (or are wrapped with a no-op store), and demo data never
  enters the cache.
- Tests: existing suite stays green. Wrappers are tested against fake inner backends and an in-memory drift database.

## Approaches

**A. Saved copy first, everywhere.** Every screen watches the database; the network only writes into it. Instant
screens online and offline, one source of truth. Rejected for now: it rewrites how most screens get data (chat, lists,
archived, displays, settings panels, cron, tasks) under about 1,950 tests, and live streaming text would either go
through the database token by token or sit in memory beside it anyway.

**B. A saving layer in front of the existing interfaces. Chosen by the user.** Each data interface (`ChatBackend`,
`MediaImageBackend`, `SurfaceBackend`, `CronRepository`, `KanbanRepository`, `ProfileRepository`, `GenUiApi`, the usage
and capability reads) gets a caching wrapper. Online it calls the server and saves what comes back; offline it answers
from the saved copy at once; writes go to the outbox. Sync, file store and markers sit beside it. Screens change
little. Online opens stay as fast as today, not faster. Moving towards A later stays possible.

**C. Caching raw HTTP responses** (a dio cache interceptor). Dropped: it cannot queue writes, place markers or walk every
chat, and live chat runs over the WebSocket it cannot see.

## Design

### Offline state

"Offline" means the active server's link is not `LinkPhase.live` (already known through `activeLinkProvider`), so a
wrapper never waits for a timeout to fall back. A call that fails with `FailureKind.offline` or `timeout` while the link
reads live also falls back to the saved copy for reads.

`conversationsProvider`, `profilesProvider` and similar providers today return null until the link is live. They change
to read through the wrappers whatever the link state, so offline they get the saved copy.

Every cached answer carries its saved time. Screens showing cached data show one shared offline line ("Offline · saved
2 h ago"; "Offline · not saved yet" when there is nothing).

### Storage

Existing tables, now used: `CachedSessions` (list rows), `CachedMessages` (history rows, `rawJson` kept so the
history parser can rebuild items, including tool rows and GenUI surface references), `CachedDocuments` (everything
read-mostly, keyed by API path plus profile), `Outbox`.

Schema changes (migration to v5):

- `profile` column on `CachedSessions`, `CachedMessages`, `CachedDocuments`, `Outbox` (default `'default'`), part of
  the keys.
- `CachedSessions`: `messageCount`, `archived` already present, `syncPriority` (set by push), `serverUpdatedAt` for
  the change check.
- New `OfflineMarkers` table: server, profile, stored session id, marker id, created time, anchor (see below).
- New `CachedFiles` table: server, key (media path, attachment id or surface image URL), local file name, byte size,
  last used time, content type.
- New `SyncState` table (or `Preferences` keys): last full sync per server and profile, progress.

Files live in an app-support directory `iris-files/<serverId>/`, not in the database.

### Chat wrapper (`CachingChatBackend`)

Wraps `DashboardChat` and implements `ChatBackend`, `MediaImageBackend`, `SurfaceBackend`.

- `conversations`, `archivedConversations`, `conversation`, `profiles`, `modelOptions`, `commands`, `busyMode`: online
  call through and save; offline answer from saved.
- `history`: online call through, save the rows, return as today. Offline, rebuild pages from `CachedMessages` with the
  same `HistoryCursor` shape, so the "Show earlier messages" button works offline.
- `events`, `reconnected`, `liveChanges`: passed through.
- `resume` offline: returns an offline failure the chat controller handles by showing the saved history (see below).
- `submit`, `create` (with a first message), `rename`, `delete`, `attach` offline: go to the outbox (see Outbox).
- Everything in Non-goals returns an offline failure, as today, and the UI disables its control while offline.
- Live turns: when a turn completes (`message.complete` or the reconnect resume), the wrapper refreshes that chat's
  newest page in the cache, so a chat used live is saved without waiting for the next sync.

### Chat screen offline

Opening a chat offline shows its saved history with the offline line, the composer enabled ("Will send when your server
is back" hint), and queued messages shown in place. When the link comes back, the controller resumes the session as it
does after a reconnect today, then the outbox flushes.

### Server Offline marker

Watcher in the chat controller, active only while a turn is running (sent and not yet completed, interrupted or failed):

- No event for that session for **45 s** → ask the server if it is there: `RpcClient.ping` on the live socket, with a
  10 s timeout. `DashboardSession` does not expose the ping today; the builder adds a `ping()` there and on
  `ChatBackend` (the demo backend answers ok).
- Ping answers → keep waiting; check again after another 45 s of silence. A slow but healthy server never gets a marker.
- Ping fails, or the link drops (leaves `live`) during the turn → write a marker.
- One marker per outage per chat: no second marker until the link has been live again.

The marker is a transcript item (a `Notice` variant, or a new `OfflineMarker` item; the builder chooses) reading
**Server Offline** with the time, styled as a quiet divider, not as an error with Retry.

Anchoring: the marker is stored with the stored session id, the time, and the ordinal of the last stored history row
known at that moment (or −1 when none). When the chat is rebuilt from history (server or cache), each marker is inserted
after the row with that ordinal, before anything with a later ordinal. Text that was streaming when the marker fired is
not stored by Iris; if Hermes completes and stores the reply after the outage, it appears after the marker. So the
history reads: your message, the part of the reply Hermes stored (if any), Server Offline, then what came after.

Markers are deleted with their chat (delete, server removal, chat gone on the server at sync).

### Outbox

Uses the existing `Outbox` table. Kinds used: `sendMessage` (with a `newChat` flag for a chat created offline),
`renameSession`, `deleteSession`.

- Queued items appear at once: a user turn with a "Waiting to send" state; a rename shows the new title; a delete
  removes the row from the list. A new chat appears in the list with its first message.
- Order: by id, per chat. Messages in one chat go one at a time: the next is submitted only after the previous turn
  completes (the Phase 6 queue behaviour). Different chats flush independently.
- Attachments: the file bytes are written to the file store at queue time (exempt from the cap until sent) and staged
  with `attach` at flush time, then the prompt is submitted with the returned references.
- A chat created offline gets a local id; at flush, `create` runs, then the first message is sent, and the local id is
  mapped to the real stored id in the cache, markers and remaining outbox rows.
- Flush starts when the link goes live and the chat has been resumed. Each item is removed only after the server
  confirms it, so an app kill mid-flush resends at most the one unconfirmed item. To avoid a double send, a
  `sendMessage` whose submit timed out is checked against the chat's newest history before resending (same text, after
  the queue time) .
- Failures: a refused write (chat deleted elsewhere, rename refused) is dropped from the queue, the shown state is put
  back, and a notice says why. A transient failure backs off (`attempts`, `nextAttemptAt`) and keeps the item; the
  item shows "Retrying" with `lastError` on tap.
- The user can cancel any queued item (long-press or the item's menu); cancel removes it from the outbox and the
  screen.
- Delete of a chat with queued messages cancels those messages.

### Background sync

Runs while the app is in the foreground and the active server's link is live. Only the active server is reachable
(only it holds a socket), so other added servers sync when they are active; their saved copies stay readable.

1. For each profile of the server (from `profiles()`): page through `conversations` and `archivedConversations` (50 per
   page), upserting list rows and removing rows no longer on the server (with their messages, markers and queued
   items).
2. Pick chats to fetch: never fetched, or the change check says it changed. `ConversationSummary` today carries only
   `messageCount` and `startedAt`, so the check is: message count differs, or the list row's raw JSON carries a
   last-activity field (`last_active` or similar; confirm against the live server in the plan's first task) that
   differs from the saved one. An undo followed by a new message keeps the count, so without a last-activity field the
   newest page of any chat active since the last sync (by the conversations list order) is re-fetched as well.
   Push-flagged chats go first, then newest first.
3. Fetch each chat's full history, 120 rows per request, replacing its saved rows.
4. Limit: two chats at a time, a short pause between requests, and pause sync entirely while a turn is running in the
   app. Resume where it left off after an app restart.

Settings → Storage shows "Last synced …" (or progress during the first sync) and **Sync now**.

The REST history route works without a live runtime session, so sync does not resume or attach to sessions.

### Push → sync priority

When a push event (Android stream or iOS tap) names a stored session, set its `syncPriority` in the cache. The next sync
fetches it first. Cheap and does not depend on push working on a given platform.

Priority is per profile: a push for one profile's chat does not make another profile's queue wait.

### File store

- `MediaImageBackend.loadMediaImage`, attachment previews and GenUI images go through the store: a hit returns the local
  bytes and touches `lastUsed`; a miss online fetches, saves and returns; a miss offline returns null and the widget
  shows its placeholder ("Saved copy cleared; open online to load").
- Cap 500 MB per device (all servers). After each save, if over the cap, delete least-recently-used files until under.
  Queued attachments are exempt until sent.
- Settings → Storage: history size (database file) and files size, **Clear saved files** (history stays).

### Other panels

`CronRepository`, `KanbanRepository`, `ProfileRepository`, `GenUiApi` (surfaces, templates, capabilities), usage and
voice capabilities get wrappers that save reads into `CachedDocuments` and answer from it offline. Their writes fail
offline as today and their controls are disabled with "Needs your server".

### Removing data

`forgetServer` also deletes markers, cached files rows and the server's file directory. Deleting a chat (online or
queued) deletes its saved rows, markers and files referenced only by it (files may simply age out instead; builder's
call).

## Decided by the user

- Scope: everything is readable offline — chats, messages, files, settings, models, the rest.
- The Server Offline marker: ping after silence, mark only when the server is really gone, kept in the chat's history.
- Offline writes: messages, rename, delete, sent when back.
- Files: option B, keep what was seen, 500 MB cap, oldest cleared from the phone only (the server keeps its copy).
- All chats are downloaded, not only opened ones.
- Approach B (saving layer in front of the existing interfaces).

## My calls (the user can override)

- Branch from `feat/push`, stacked PR.
- Settings changes, approvals and prompts are not queued offline (Non-goals).
- Starting a new chat offline (with its first message) is allowed; attachments can be queued.
- Sync runs only while the app is open; files are saved only once seen.
- Silence threshold 45 s, ping timeout 10 s, one marker per outage per chat; marker anchored after the last stored row.
- The marker is local to this phone.
- Sync two chats at a time and pause during a running turn.
- Search is not offline in this phase.
- Cap is per device, across servers.

## Left to the builder

- Exact transcript type for the marker and its look (quiet divider with time; light and dark).
- How wrappers learn the link state (pass a `Stream<bool>`/getter in, mirroring `liveChanges`).
- Whether usage and voice capability reads get their own wrapper or share a small `CachedRead` helper.
- The double-send check after a timed-out submit.
- Where the Storage row sits in Settings and its copy.
- How sync progress is shown during the first sync.
- iOS backup exclusion mechanics.

## Testing

- Wrapper tests with a fake inner backend and an in-memory database: online saves, offline answers, scoping by server
  and profile, history paging rebuilt from saved rows in both server orderings.
- Outbox tests: order, one-at-a-time per chat, app kill mid-flush (no double send), cancel, refusal rollback, new chat id
  mapping, attachments.
- Marker tests with a fake clock: silence then ping ok (no marker), ping fails (marker), link drop (marker), one per
  outage, anchoring on rebuild with and without later rows.
- Sync tests: first sync, change detection, removal of chats gone from the server, push priority, pause during a turn.
- File store tests: cap and LRU eviction, queued attachments exempt, clear.
- Migration test v4 → v5 on a populated database.
- Device pass (Moto G45): sync a real server, turn on airplane mode, read old chats and panels, queue a message, rename,
  delete, return online and see them land; stop `hermes-dashboard` mid-reply and see the marker, then restart it.
