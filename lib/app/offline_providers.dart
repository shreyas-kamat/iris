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
