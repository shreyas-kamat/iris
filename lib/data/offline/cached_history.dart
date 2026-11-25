/// Builds transcript pages from a chat's saved rows, with Server Offline lines
/// spliced in where the stopped turn was.
///
/// Every page is read from the saved copy, online and offline alike, so a
/// marker lands in the same place either way and paging back never needs the
/// network.
library;

import 'dart:math' as math;

import '../../core/json.dart';
import '../chat/chat_backend.dart';
import '../chat/chat_models.dart';
import '../chat/history_parser.dart';
import '../genui/genui_parser.dart';
import 'offline_store.dart';

/// Pages of saved history.
final class CachedHistory {
  CachedHistory(this._store);

  /// Rows per page, as the live history uses.
  static const pageRows = 120;

  final OfflineStore _store;

  /// The newest page of [chat], or the page before [before].
  ///
  /// Cursors handed out here count from the oldest row. A cursor counted from
  /// the newest (from a page the server built) is converted against the saved
  /// row count.
  Future<HistoryPage> page(ChatKey chat, {HistoryCursor? before}) async {
    final count = await _store.rowCount(chat);
    final end = switch (before) {
      null => count,
      HistoryCursor(fromNewest: true, :final offset) => count - offset,
      HistoryCursor(:final offset) => offset,
    }.clamp(0, count);
    final start = math.max(0, end - pageRows);
    final rows = await _store.rows(chat, from: start, to: end);

    // Each marker's anchor: the row it follows, or -1 for the very top.
    final anchors = <int, List<OfflineMarker>>{};
    for (final marker in await _store.markers(chat)) {
      final anchor = await _anchor(chat, marker, count);
      final inPage = anchor < 0 ? start == 0 : anchor >= start && anchor < end;
      if (!inPage) continue;
      anchors
          .putIfAbsent(anchor, () => [])
          .add(OfflineMarker(id: marker.id, at: marker.at));
    }

    final items = <TranscriptItem>[...?anchors[-1]];
    // Rows between markers are parsed together, so a tool call and its result
    // still pair up.
    var run = <Object?>[];
    void flush() {
      if (run.isEmpty) return;
      items.addAll(HistoryParser.transcript(Json.of({'messages': run})));
      run = [];
    }

    for (final saved in rows) {
      run.add(_withId(saved));
      if (anchors[saved.ordinal] case final here?) {
        flush();
        items.addAll(here);
      }
    }
    flush();
    return HistoryPage(
      items: items,
      earlier: start == 0
          ? null
          : HistoryCursor(offset: start, fromNewest: false),
    );
  }

  /// The ordinal of the row [marker] follows: the stopped turn's prompt if
  /// Hermes stored it, else the last row saved when the turn began. Clamped to
  /// the rows that exist now, so a marker survives an undo.
  Future<int> _anchor(ChatKey chat, MarkerRecord marker, int count) async {
    final from = marker.rowsBeforeTurn;
    final prompt = marker.prompt == null ? null : _text(marker.prompt!);
    if (prompt != null && prompt.isNotEmpty && from < count) {
      for (final saved in await _store.rows(chat, from: from, to: count)) {
        if (saved.row['role'].string().trim().toLowerCase() == 'user' &&
            _text(HistoryParser.contentOf(saved.row)) == prompt) {
          return saved.ordinal;
        }
      }
    }
    return math.min(from, count) - 1;
  }

  /// What the person wrote, without a display's hidden envelope.
  static String _text(String raw) => IrisActionEnvelope.strip(raw).trim();

  /// The row's raw map, given an id from its ordinal when the server sent
  /// none, so items stay distinct across runs and pages.
  static Object? _withId(CachedRow saved) {
    final raw = saved.row.raw;
    if (raw is! Map || saved.row['id'].hasValue) return raw;
    return <String, Object?>{
      for (final e in raw.entries) '${e.key}': e.value,
      'id': 'row-${saved.ordinal}',
    };
  }
}
