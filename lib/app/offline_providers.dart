/// Wiring for the offline copy: the store over the database, and the pieces
/// built on it.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../data/chat/chat_backend.dart';
import '../data/db/database.dart';
import '../data/offline/cached_history.dart';
import '../data/offline/file_store.dart';
import '../data/offline/history_sync.dart';
import '../data/offline/offline_store.dart';
import '../data/offline/outbox_engine.dart';
import '../data/offline/sync_engine.dart';
import '../data/rpc/dashboard_session.dart';
import '../demo/demo_mode.dart';
import '../features/chat/chat_controller.dart';
import '../features/chat/relative_time.dart';
import 'providers.dart';

/// Seen images kept on the phone. Set at startup ([openFileStore]); null in
/// tests and wherever it was not, which means images are not kept.
final fileStoreProvider = Provider<FileStore?>((ref) => null);

/// The store under the app's cache directory: the OS may clear it when space
/// runs out (a cleared file is fetched again online), and iOS never backs it
/// up.
Future<FileStore> openFileStore(IrisDatabase database) async {
  final cache = await getApplicationCacheDirectory();
  return FileStore(database, Directory(p.join(cache.path, 'iris-files')));
}

/// Every saved chat, list and answer, over the app's database.
final offlineStoreProvider = Provider<OfflineStore>(
  (ref) => OfflineStore(ref.watch(databaseProvider)),
);

/// Pages of saved history, with Server Offline lines placed.
final cachedHistoryProvider = Provider<CachedHistory>(
  (ref) => CachedHistory(ref.watch(offlineStoreProvider)),
);

/// The active server's queue of messages, renames and deletes made offline.
/// It sends them each time the link comes up. Null in the demo and with no
/// server.
final activeOutboxProvider = FutureProvider<OutboxEngine?>((ref) async {
  if (ref.watch(demoModeProvider)) return null;
  final config = ref.watch(activeServerProvider);
  if (config == null) return null;
  final session = await ref.watch(activeSessionProvider.future);
  if (session == null) return null;
  // The queue talks to the dashboard directly, one backend per profile it
  // has items for.
  final chats = <String, DashboardChat>{};
  final engine = OutboxEngine(
    ref.watch(databaseProvider),
    serverId: config.id,
    backendFor: (profile) => chats.putIfAbsent(
      profile,
      () => DashboardChat(session, profile: profile),
    ),
  );
  final link = session.states.listen((state) {
    if (state.phase == LinkPhase.live) unawaited(engine.flush());
  });
  if (session.state.phase == LinkPhase.live) unawaited(engine.flush());
  ref.onDispose(() {
    unawaited(link.cancel());
    engine.dispose();
    for (final chat in chats.values) {
      unawaited(chat.dispose());
    }
  });
  return engine;
});

/// How many messages, renames and deletes the active profile has waiting to
/// be sent. The lists read the server again when it changes: the last one
/// sent is what turns the server's answer from old to new. Zero in the demo.
final queuedCountProvider = StreamProvider<int>((ref) async* {
  final outbox = await ref.watch(activeOutboxProvider.future);
  if (outbox == null) {
    yield 0;
    return;
  }
  yield* outbox
      .watch(ref.watch(activeProfileProvider))
      .map((items) => items.length);
});

/// The active server's background download of every chat. A pass runs when
/// the app comes to the front with the link live and each time the link comes
/// back; it stops when the app goes to the background. Switching server
/// rebuilds this, which stops the old one. Null in the demo and with no server.
final activeSyncProvider = FutureProvider<SyncEngine?>((ref) async {
  if (ref.watch(demoModeProvider)) return null;
  final config = ref.watch(activeServerProvider);
  if (config == null) return null;
  final session = await ref.watch(activeSessionProvider.future);
  if (session == null) return null;
  final store = ref.watch(offlineStoreProvider);
  final chats = <String, DashboardChat>{};
  DashboardChat chatFor(String profile) => chats.putIfAbsent(
    profile,
    () => DashboardChat(session, profile: profile),
  );
  final engine = SyncEngine(
    sourceFor: chatFor,
    historyFor: (profile) => ChatHistorySync(
      store,
      chatFor(profile),
      serverId: config.id,
      profile: profile,
    ),
    store: store,
    serverId: config.id,
    turnRunning: () => ChatController.runningTurns.value > 0,
    activeProfile: () => ref.read(activeProfileProvider),
  );

  var resumed = switch (WidgetsBinding.instance.lifecycleState) {
    null || AppLifecycleState.resumed || AppLifecycleState.inactive => true,
    _ => false,
  };
  void start() {
    if (resumed && session.state.phase == LinkPhase.live) {
      unawaited(engine.run());
    }
  }

  var phase = session.state.phase;
  final link = session.states.listen((state) {
    final cameUp = state.phase == LinkPhase.live && phase != LinkPhase.live;
    phase = state.phase;
    if (cameUp) start();
  });
  final lifecycle = AppLifecycleListener(
    onResume: () {
      resumed = true;
      start();
    },
    onPause: () {
      resumed = false;
      engine.stop();
    },
  );
  start();
  ref.onDispose(() {
    unawaited(link.cancel());
    lifecycle.dispose();
    unawaited(engine.dispose());
    for (final chat in chats.values) {
      unawaited(chat.dispose());
    }
  });
  return engine;
});

/// Whether the active server cannot be reached: the link is trying again.
/// Signed out or blocked still reach the server to say so, so they are not
/// "offline". Never in the demo, which has no server.
final isOfflineProvider = Provider<bool>((ref) {
  if (ref.watch(demoModeProvider)) return false;
  return ref.watch(activeLinkProvider).value?.unreachable ?? false;
});

/// "Offline · saved 2h ago", or "Offline · not saved yet" when the phone
/// holds nothing from this server.
String offlineLineText(DateTime? savedAt, DateTime now) => savedAt == null
    ? 'Offline · not saved yet'
    : 'Offline · saved ${relativeTime(savedAt, now)}';

/// The words under every header while offline; null while online. The age is
/// that of the newest answer saved from the active server.
final offlineLineProvider = FutureProvider<String?>((ref) async {
  if (!ref.watch(isOfflineProvider)) return null;
  final server = ref.watch(activeServerProvider);
  if (server == null) return null;
  final savedAt = await ref.watch(offlineStoreProvider).newestSave(server.id);
  return offlineLineText(savedAt, ref.read(clockProvider)());
});

/// The size of the saved chats, for Settings → Storage.
final savedChatsBytesProvider = FutureProvider.autoDispose<int>(
  (ref) => ref.watch(offlineStoreProvider).databaseBytes(),
);

/// The size of the saved images, for Settings → Storage.
final savedFilesBytesProvider = FutureProvider.autoDispose<int>(
  (ref) async => await ref.watch(fileStoreProvider)?.totalBytes() ?? 0,
);

/// When the last full sync ended, then each step of the pass that is running.
/// Null with no sync (the demo, no server).
final syncStatusProvider = StreamProvider.autoDispose<SyncProgress?>((
  ref,
) async* {
  final engine = await ref.watch(activeSyncProvider.future);
  if (engine == null) {
    yield null;
    return;
  }
  final idle = SyncProgress(0, 0, await engine.lastSynced(), running: false);
  yield engine.current ?? idle;
  yield* engine.progress;
});

/// A notification named [sessionId] (a chat or a job's run) on the active
/// server and profile: the next sync fetches it first. Does nothing in the
/// demo, with no server, or for a chat not saved yet.
Future<void> prioritiseSync(Ref ref, String sessionId) async {
  if (ref.read(demoModeProvider) || sessionId.isEmpty) return;
  final config = ref.read(activeServerProvider);
  if (config == null) return;
  try {
    await ref
        .read(offlineStoreProvider)
        .setSyncPriority(
          ChatKey(config.id, ref.read(activeProfileProvider), sessionId),
        );
  } on Object {
    // Only an ordering hint: a failed write changes nothing that matters.
  }
}
