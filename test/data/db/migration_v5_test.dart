/// Opening a v4 database as v5 keeps what the person set up.
library;

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/data/db/database.dart';

void main() {
  test(
    'v4 database with servers and preferences opens as v5 with data kept',
    () async {
      final db = IrisDatabase(
        NativeDatabase.memory(
          setup: (raw) {
            // The v4 shape of the tables the migration touches or must leave be.
            raw.execute('''
            CREATE TABLE servers (
              id TEXT NOT NULL, base_url TEXT NOT NULL, label TEXT NOT NULL,
              requires_password INTEGER NOT NULL DEFAULT 0,
              allow_self_signed INTEGER NOT NULL DEFAULT 0,
              uses_access_token INTEGER NOT NULL DEFAULT 0,
              connection_mode TEXT NULL, server_version TEXT NULL,
              capabilities_json TEXT NOT NULL DEFAULT '[]',
              probed_at INTEGER NULL, last_connected_at INTEGER NULL,
              position INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (id));
            CREATE TABLE cached_sessions (
              server_id TEXT NOT NULL REFERENCES servers (id),
              session_id TEXT NOT NULL, title TEXT NOT NULL DEFAULT '',
              workspace TEXT NULL, model TEXT NULL, project_id TEXT NULL,
              created_at INTEGER NULL, updated_at INTEGER NULL,
              pinned INTEGER NOT NULL DEFAULT 0,
              archived INTEGER NOT NULL DEFAULT 0,
              tags_json TEXT NOT NULL DEFAULT '[]',
              has_full_history INTEGER NOT NULL DEFAULT 0,
              synced_at INTEGER NULL, raw_json TEXT NOT NULL DEFAULT '{}',
              PRIMARY KEY (server_id, session_id));
            CREATE TABLE cached_messages (
              server_id TEXT NOT NULL, session_id TEXT NOT NULL,
              ordinal INTEGER NOT NULL, role TEXT NOT NULL,
              content TEXT NOT NULL DEFAULT '', reasoning TEXT NULL,
              attachments_json TEXT NOT NULL DEFAULT '[]',
              tool_calls_json TEXT NOT NULL DEFAULT '[]',
              created_at INTEGER NULL, raw_json TEXT NOT NULL DEFAULT '{}',
              PRIMARY KEY (server_id, session_id, ordinal));
            CREATE TABLE outbox (
              id INTEGER PRIMARY KEY AUTOINCREMENT, server_id TEXT NOT NULL,
              session_id TEXT NULL, kind TEXT NOT NULL,
              payload_json TEXT NOT NULL, local_id TEXT NOT NULL,
              created_at INTEGER NOT NULL,
              attempts INTEGER NOT NULL DEFAULT 0,
              next_attempt_at INTEGER NULL, last_error TEXT NULL);
            CREATE TABLE stream_cursors (
              server_id TEXT NOT NULL, session_id TEXT NOT NULL,
              last_event_id TEXT NOT NULL, stream_id TEXT NULL,
              updated_at INTEGER NOT NULL,
              PRIMARY KEY (server_id, session_id));
            CREATE TABLE cached_documents (
              server_id TEXT NOT NULL, "key" TEXT NOT NULL,
              body_json TEXT NOT NULL, fetched_at INTEGER NOT NULL,
              PRIMARY KEY (server_id, "key"));
            CREATE TABLE preferences (
              scope TEXT NOT NULL, "key" TEXT NOT NULL, value TEXT NOT NULL,
              PRIMARY KEY (scope, "key"));
            INSERT INTO servers (id, base_url, label) VALUES ('s1', 'http://x', 'X');
            INSERT INTO preferences (scope, "key", value) VALUES ('', 'theme', 'dark');
            INSERT INTO outbox (server_id, kind, payload_json, local_id, created_at)
              VALUES ('s1', 'sendMessage', '{}', 'l1', 1);
            PRAGMA user_version = 4;
          ''');
          },
        ),
      );
      addTearDown(db.close);

      final servers = await db.select(db.servers).get();
      expect(servers.single.id, 's1');
      final prefs = await db.select(db.preferences).get();
      expect(prefs.single.value, 'dark');
      final queued = await db.select(db.outbox).get();
      expect(queued.single.profile, 'default');

      // The new tables and keys work.
      await db
          .into(db.cachedSessions)
          .insert(
            CachedSessionsCompanion.insert(serverId: 's1', sessionId: 'a'),
          );
      await db
          .into(db.cachedSessions)
          .insert(
            CachedSessionsCompanion.insert(
              serverId: 's1',
              sessionId: 'a',
              profile: const Value('work'),
            ),
          );
      expect(await db.select(db.cachedSessions).get(), hasLength(2));
      expect(await db.select(db.offlineMarkers).get(), isEmpty);
      expect(await db.select(db.cachedFiles).get(), isEmpty);
    },
  );
}
