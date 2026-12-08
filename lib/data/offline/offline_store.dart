/// Everything the offline cache reads and writes in the local database.
///
/// One class over the v5 tables so the rest of the offline code never sees
/// drift. Every row is scoped by server **and** profile ([ChatKey]); nothing
/// saved for one is ever returned for another.
library;

import 'package:drift/drift.dart';

import '../../core/json.dart';
import '../db/database.dart';

/// One chat on one server in one profile.
final class ChatKey {
  const ChatKey(this.serverId, this.profile, this.sessionId);

  final String serverId;
  final String profile;

  /// The stored (not runtime) session id.
  final String sessionId;

  @override
  bool operator ==(Object other) =>
      other is ChatKey &&
      other.serverId == serverId &&
      other.profile == profile &&
      other.sessionId == sessionId;

  @override
  int get hashCode => Object.hash(serverId, profile, sessionId);

  @override
  String toString() => 'ChatKey($serverId/$profile/$sessionId)';
}

/// A saved history row and its place in the chat, counted from the oldest.
final class CachedRow {
  const CachedRow(this.ordinal, this.row);

  final int ordinal;

  /// The row exactly as the server sent it.
  final Json row;
}

/// A "Server Offline" line, anchored by row count rather than time.
final class MarkerRecord {
  const MarkerRecord({
    required this.id,
    required this.chat,
    required this.at,
    required this.rowsBeforeTurn,
    this.prompt,
  });

  final String id;
  final ChatKey chat;
  final DateTime at;

  /// Saved rows the chat held when the stopped turn began.
  final int rowsBeforeTurn;

  /// The stopped turn's prompt, to find it among the rows.
  final String? prompt;
}

/// A saved response body and when it was saved.
final class SavedDoc {
  const SavedDoc(this.body, this.savedAt);

  final Json body;
  final DateTime savedAt;
}

/// The offline cache's view of the database.
final class OfflineStore {
  OfflineStore(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final IrisDatabase _db;
  final DateTime Function() _clock;

  // --- History rows ---------------------------------------------------------

  Expression<bool> _messagesOf(CachedMessages t, ChatKey chat) =>
      t.serverId.equals(chat.serverId) &
      t.profile.equals(chat.profile) &
      t.sessionId.equals(chat.sessionId);

  Future<int> rowCount(ChatKey chat) async {
    final count = _db.cachedMessages.ordinal.count();
    final query = _db.selectOnly(_db.cachedMessages)
      ..addColumns([count])
      ..where(_messagesOf(_db.cachedMessages, chat));
    return (await query.getSingle()).read(count) ?? 0;
  }

  /// Rows with ordinals in `[from, to)`, oldest first.
  Future<List<CachedRow>> rows(
    ChatKey chat, {
    required int from,
    required int to,
  }) async {
    final query = _db.select(_db.cachedMessages)
      ..where(
        (t) =>
            _messagesOf(t, chat) &
            t.ordinal.isBiggerOrEqualValue(from) &
            t.ordinal.isSmallerThanValue(to),
      )
      ..orderBy([(t) => OrderingTerm.asc(t.ordinal)]);
    return [
      for (final r in await query.get())
        CachedRow(r.ordinal, Json.decode(r.rawJson)),
    ];
  }

  CachedMessagesCompanion _message(ChatKey chat, int ordinal, Json row) {
    return CachedMessagesCompanion.insert(
      serverId: chat.serverId,
      profile: Value(chat.profile),
      sessionId: chat.sessionId,
      ordinal: ordinal,
      role: row['role'].string(),
      content: Value(row['content'].string()),
      rawJson: Value(row.encode()),
    );
  }

  /// Saves [rows] at ordinals starting from [fromOrdinal], replacing any row
  /// already there.
  Future<void> appendRows(ChatKey chat, int fromOrdinal, List<Json> rows) =>
      _db.batch((b) {
        for (var i = 0; i < rows.length; i++) {
          b.insert(
            _db.cachedMessages,
            _message(chat, fromOrdinal + i, rows[i]),
            mode: InsertMode.insertOrReplace,
          );
        }
      });

  /// Replaces the whole saved history with [rows], numbered from zero.
  Future<void> replaceRows(ChatKey chat, List<Json> rows) =>
      _db.transaction(() async {
        await (_db.delete(
          _db.cachedMessages,
        )..where((t) => _messagesOf(t, chat))).go();
        await appendRows(chat, 0, rows);
      });

  // --- Chats ----------------------------------------------------------------

  Expression<bool> _sessionOf(CachedSessions t, ChatKey chat) =>
      t.serverId.equals(chat.serverId) &
      t.profile.equals(chat.profile) &
      t.sessionId.equals(chat.sessionId);

  Expression<bool> _markersOf(OfflineMarkers t, ChatKey chat) =>
      t.serverId.equals(chat.serverId) &
      t.profile.equals(chat.profile) &
      t.sessionId.equals(chat.sessionId);

  /// Removes a chat's rows, markers and list row.
  Future<void> forgetChat(ChatKey chat) => _db.transaction(() async {
    await (_db.delete(
      _db.cachedMessages,
    )..where((t) => _messagesOf(t, chat))).go();
    await (_db.delete(
      _db.offlineMarkers,
    )..where((t) => _markersOf(t, chat))).go();
    await (_db.delete(
      _db.cachedSessions,
    )..where((t) => _sessionOf(t, chat))).go();
  });

  Future<void> addMarker(MarkerRecord marker) => _db
      .into(_db.offlineMarkers)
      .insertOnConflictUpdate(
        OfflineMarkersCompanion.insert(
          serverId: marker.chat.serverId,
          profile: Value(marker.chat.profile),
          sessionId: marker.chat.sessionId,
          id: marker.id,
          at: marker.at,
          rowsBeforeTurn: marker.rowsBeforeTurn,
          prompt: Value(marker.prompt),
        ),
      );

  Future<List<MarkerRecord>> markers(ChatKey chat) async {
    final query = _db.select(_db.offlineMarkers)
      ..where((t) => _markersOf(t, chat))
      ..orderBy([(t) => OrderingTerm.asc(t.at)]);
    return [
      for (final m in await query.get())
        MarkerRecord(
          id: m.id,
          chat: chat,
          at: m.at,
          rowsBeforeTurn: m.rowsBeforeTurn,
          prompt: m.prompt,
        ),
    ];
  }

  /// Gives a chat created offline its real id once the server has made it.
  Future<void> moveChat(ChatKey from, String newSessionId) =>
      _db.transaction(() async {
        await (_db.update(_db.cachedMessages)
              ..where((t) => _messagesOf(t, from)))
            .write(CachedMessagesCompanion(sessionId: Value(newSessionId)));
        await (_db.update(_db.offlineMarkers)
              ..where((t) => _markersOf(t, from)))
            .write(OfflineMarkersCompanion(sessionId: Value(newSessionId)));
        final session = await (_db.select(
          _db.cachedSessions,
        )..where((t) => _sessionOf(t, from))).getSingleOrNull();
        if (session == null) return;
        // The list row's own `id` must change too: it is what the list shows.
        final raw = Json.decode(session.rawJson).raw;
        final body = <String, Object?>{
          if (raw is Map)
            for (final e in raw.entries) '${e.key}': e.value,
          'id': newSessionId,
        };
        await (_db.update(
          _db.cachedSessions,
        )..where((t) => _sessionOf(t, from))).write(
          CachedSessionsCompanion(
            sessionId: Value(newSessionId),
            rawJson: Value(Json.of(body).encode()),
          ),
        );
      });

  // --- Chat lists -----------------------------------------------------------

  /// Saves list rows (the server's objects, each with an `id`).
  ///
  /// [offset] is the first row's place in the server's list, so a second page
  /// continues after the first. Sync state and priority are left as they were.
  Future<void> upsertSessions(
    String serverId,
    String profile,
    List<Json> rows, {
    required bool archived,
    int offset = 0,
  }) => _db.batch((b) {
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      final id = row['id'].string();
      if (id.isEmpty) continue;
      final companion = CachedSessionsCompanion.insert(
        serverId: serverId,
        profile: Value(profile),
        sessionId: id,
        title: Value(row['title'].string()),
        model: Value(row['model'].stringOrNull),
        archived: Value(archived),
        rawJson: Value(row.encode()),
        position: Value(offset + i),
      );
      b.insert(
        _db.cachedSessions,
        companion,
        onConflict: DoUpdate((_) => companion),
      );
    }
  });

  /// The saved title of [chat], for messages about it; null when unsaved or
  /// untitled.
  Future<String?> chatTitle(ChatKey chat) async {
    final row = await (_db.select(
      _db.cachedSessions,
    )..where((t) => _sessionOf(t, chat))).getSingleOrNull();
    final title = row?.title.trim();
    return title == null || title.isEmpty ? null : title;
  }

  /// Saved list rows in the order the server gave them.
  Future<List<Json>> sessionRows(
    String serverId,
    String profile, {
    required bool archived,
  }) async {
    final query = _db.select(_db.cachedSessions)
      ..where(
        (t) =>
            t.serverId.equals(serverId) &
            t.profile.equals(profile) &
            t.archived.equals(archived),
      )
      ..orderBy([(t) => OrderingTerm.asc(t.position)]);
    return [for (final r in await query.get()) Json.decode(r.rawJson)];
  }

  /// Forgets every chat of this profile that is not in [keep]. [keep] must
  /// hold the active **and** archived ids from a complete listing.
  Future<void> removeSessionsNotIn(
    String serverId,
    String profile,
    Set<String> keep,
  ) async {
    final all =
        await (_db.select(_db.cachedSessions)..where(
              (t) => t.serverId.equals(serverId) & t.profile.equals(profile),
            ))
            .get();
    for (final s in all) {
      if (!keep.contains(s.sessionId)) {
        await forgetChat(ChatKey(serverId, profile, s.sessionId));
      }
    }
  }

  // --- Sync state -----------------------------------------------------------

  Future<void> setSynced(
    ChatKey chat, {
    required int messageCount,
    String? lastActive,
  }) =>
      (_db.update(_db.cachedSessions)..where((t) => _sessionOf(t, chat))).write(
        CachedSessionsCompanion(
          syncedMessageCount: Value(messageCount),
          lastActive: Value(lastActive),
          syncedAt: Value(_clock()),
        ),
      );

  Future<({int messageCount, String? lastActive})?> syncedState(
    ChatKey chat,
  ) async {
    final row = await (_db.select(
      _db.cachedSessions,
    )..where((t) => _sessionOf(t, chat))).getSingleOrNull();
    final count = row?.syncedMessageCount;
    if (row == null || count == null) return null;
    return (messageCount: count, lastActive: row.lastActive);
  }

  Future<void> setSyncPriority(ChatKey chat) =>
      (_db.update(_db.cachedSessions)..where((t) => _sessionOf(t, chat))).write(
        const CachedSessionsCompanion(syncPriority: Value(true)),
      );

  Future<void> clearSyncPriority(ChatKey chat) =>
      (_db.update(_db.cachedSessions)..where((t) => _sessionOf(t, chat))).write(
        const CachedSessionsCompanion(syncPriority: Value(false)),
      );

  Future<List<String>> prioritySessions(String serverId, String profile) async {
    final rows =
        await (_db.select(_db.cachedSessions)..where(
              (t) =>
                  t.serverId.equals(serverId) &
                  t.profile.equals(profile) &
                  t.syncPriority.equals(true),
            ))
            .get();
    return [for (final r in rows) r.sessionId];
  }

  // --- Saved answers --------------------------------------------------------

  Future<void> putDoc(String serverId, String key, Json body) => _db
      .into(_db.cachedDocuments)
      .insertOnConflictUpdate(
        CachedDocumentsCompanion.insert(
          serverId: serverId,
          key: key,
          bodyJson: body.encode(),
          fetchedAt: _clock(),
        ),
      );

  Future<SavedDoc?> doc(String serverId, String key) async {
    final row =
        await (_db.select(_db.cachedDocuments)..where(
              (t) =>
                  t.serverId.equals(serverId) &
                  t.profile.equals('default') &
                  t.key.equals(key),
            ))
            .getSingleOrNull();
    if (row == null) return null;
    return SavedDoc(Json.decode(row.bodyJson), row.fetchedAt);
  }

  /// When [serverId]'s newest saved answer was written, for the "Offline ·
  /// saved 2h ago" line. Every read the cache keeps and the end of every sync
  /// pass leave a document, so this is the age of the copy on the phone. Null
  /// when nothing was saved yet.
  Future<DateTime?> newestSave(String serverId) async {
    final newest = _db.cachedDocuments.fetchedAt.max();
    final row =
        await (_db.selectOnly(_db.cachedDocuments)
              ..addColumns([newest])
              ..where(_db.cachedDocuments.serverId.equals(serverId)))
            .getSingle();
    return row.read(newest);
  }

  /// The database file's size, for Settings → Storage.
  Future<int> databaseBytes() async {
    final pages = await _db.customSelect('PRAGMA page_count').getSingle();
    final size = await _db.customSelect('PRAGMA page_size').getSingle();
    final pageCount = pages.data.values.first as int;
    final pageSize = size.data.values.first as int;
    return pageCount * pageSize;
  }
}
