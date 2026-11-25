/// Wiring for the offline copy: the store over the database, and the pieces
/// built on it.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/chat/chat_backend.dart';
import '../data/offline/cached_history.dart';
import '../data/offline/offline_store.dart';
import '../data/offline/outbox_engine.dart';
import '../data/rpc/dashboard_session.dart';
import '../demo/demo_mode.dart';
import 'providers.dart';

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
