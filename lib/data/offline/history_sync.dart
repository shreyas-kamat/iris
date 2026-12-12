/// Keeps a saved copy of a chat's history rows up to date, fetching only what
/// is new.
///
/// Rows are saved exactly as the server sent them, oldest first, so the app can
/// rebuild any page of the transcript with no network. A chat only ever grows
/// at the end, except when the person undoes a turn or the chat is compressed;
/// those show up as a changed last row or a smaller count, and the whole chat is
/// fetched again.
library;

import '../../core/failure.dart';
import '../../core/json.dart';
import '../../core/result.dart';
import 'offline_store.dart';

/// A window of history rows, oldest first.
final class HistoryRows {
  const HistoryRows(this.rows, this.total);

  final List<Json> rows;

  /// How many rows the whole chat had.
  final int total;
}

/// Where history rows come from (the dashboard, or a fake in tests).
abstract interface class HistoryRowsSource {
  /// How many rows the chat has.
  Future<Result<int>> messageCount(String storedId);

  /// [count] rows starting [start] rows from the **oldest**.
  Future<Result<HistoryRows>> rowsFrom(
    String storedId, {
    required int start,
    required int count,
  });
}

/// Downloads one profile's chat history into the [OfflineStore].
final class ChatHistorySync {
  ChatHistorySync(
    this._store,
    this._source, {
    required this.serverId,
    required this.profile,
  });

  /// Rows per request, as the live history uses.
  static const requestRows = 120;

  final OfflineStore _store;
  final HistoryRowsSource _source;
  final String serverId;
  final String profile;

  /// Brings the saved rows of [storedId] level with the server and returns how
  /// many are saved. A failure leaves everything saved as it was.
  ///
  /// With the same count as last time nothing is fetched, unless [verifyTail]
  /// asks for the last row to be compared (the sync engine sets it when the
  /// chat's `last_active` moved without its count changing).
  Future<Result<int>> refresh(
    String storedId, {
    String? lastActive,
    bool verifyTail = false,
  }) async {
    final chat = ChatKey(serverId, profile, storedId);
    final counted = await _source.messageCount(storedId);
    final int total;
    switch (counted) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        total = value;
    }

    final saved = await _store.rowCount(chat);
    final state = await _store.syncedState(chat);

    if (saved == total && state?.messageCount == total && !verifyTail) {
      // Remember the newest `last_active` so the next check compares to it.
      await _store.setSynced(chat, messageCount: total, lastActive: lastActive);
      return Ok(total);
    }

    if (saved > 0 && saved <= total) {
      // One request carries the last saved row (to prove the saved rows are
      // still the start of the chat) and everything after it.
      final tail = await _fetch(storedId, saved - 1, total);
      switch (tail) {
        case Err(:final failure):
          return Err(failure);
        case Ok(value: final rows):
          if (_same(rows.first, await _lastSaved(chat, saved))) {
            if (rows.length > 1) {
              await _store.appendRows(chat, saved, rows.sublist(1));
            }
            await _store.setSynced(
              chat,
              messageCount: total,
              lastActive: lastActive,
            );
            return Ok(total);
          }
      }
    }

    final all = await _fetch(storedId, 0, total);
    switch (all) {
      case Err(:final failure):
        return Err(failure);
      case Ok(value: final rows):
        await _store.replaceRows(chat, rows);
        await _store.setSynced(
          chat,
          messageCount: total,
          lastActive: lastActive,
        );
        return Ok(total);
    }
  }

  Future<Json?> _lastSaved(ChatKey chat, int saved) async {
    final rows = await _store.rows(chat, from: saved - 1, to: saved);
    return rows.isEmpty ? null : rows.single.row;
  }

  /// Rows `[from, to)` in [requestRows]-row requests. All or nothing.
  Future<Result<List<Json>>> _fetch(String storedId, int from, int to) async {
    final out = <Json>[];
    var start = from;
    while (start < to) {
      final want = to - start < requestRows ? to - start : requestRows;
      final page = await _source.rowsFrom(storedId, start: start, count: want);
      switch (page) {
        case Err(:final failure):
          return Err(failure);
        case Ok(:final value):
          if (value.rows.length != want) {
            // The chat changed while it was being read; keep what was saved
            // and try again next time rather than save a torn copy.
            return const Err(
              IrisFailure.malformed(message: 'History changed while reading.'),
            );
          }
          out.addAll(value.rows);
          start += want;
      }
    }
    return Ok(out);
  }

  /// Whether two rows are the same row. The server's `id` is stable but not
  /// contiguous; a row without one is compared by role and content.
  static bool _same(Json a, Json? b) {
    if (b == null) return false;
    final idA = a['id'].intOrNull;
    final idB = b['id'].intOrNull;
    if (idA != null && idB != null) return idA == idB;
    return a['role'].string() == b['role'].string() &&
        a['content'].string() == b['content'].string();
  }
}
