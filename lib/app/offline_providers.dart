/// Wiring for the offline copy: the store over the database, and the pieces
/// built on it.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/offline/cached_history.dart';
import '../data/offline/offline_store.dart';
import 'providers.dart';

/// Every saved chat, list and answer, over the app's database.
final offlineStoreProvider = Provider<OfflineStore>(
  (ref) => OfflineStore(ref.watch(databaseProvider)),
);

/// Pages of saved history, with Server Offline lines placed.
final cachedHistoryProvider = Provider<CachedHistory>(
  (ref) => CachedHistory(ref.watch(offlineStoreProvider)),
);
