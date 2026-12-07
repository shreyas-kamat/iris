/// The offline store: every saved row is scoped by server and profile, and
/// forgetting a chat or a server leaves nothing behind.
library;

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/core/json.dart';
import 'package:iris/data/db/database.dart';
import 'package:iris/data/offline/offline_store.dart';

Json _row(int id, [String content = 'hi']) =>
    Json.of({'id': id, 'role': 'user', 'content': content});

void main() {
  late IrisDatabase db;
  late OfflineStore store;

  Future<void> seedServer(String id) => db
      .into(db.servers)
      .insert(
        ServersCompanion.insert(id: id, baseUrl: 'http://$id', label: id),
      );

  setUp(() async {
    db = IrisDatabase(NativeDatabase.memory());
    store = OfflineStore(db);
    await seedServer('s1');
    await seedServer('s2');
  });

  tearDown(() => db.close());

  const a = ChatKey('s1', 'default', 'a');

  test('rows are scoped by server and profile', () async {
    await store.appendRows(a, 0, [_row(1), _row(2)]);

    expect(await store.rowCount(a), 2);
    expect(
      await store.rows(const ChatKey('s1', 'work', 'a'), from: 0, to: 10),
      isEmpty,
    );
    expect(
      await store.rows(const ChatKey('s2', 'default', 'a'), from: 0, to: 10),
      isEmpty,
    );
    expect(await store.rowCount(const ChatKey('s1', 'work', 'a')), 0);
  });

  test('appendRows upserts by ordinal and rows returns oldest first', () async {
    await store.appendRows(a, 0, [_row(1), _row(2), _row(3)]);
    await store.appendRows(a, 2, [_row(30, 'changed'), _row(4)]);

    final rows = await store.rows(a, from: 0, to: 10);
    expect([for (final r in rows) r.ordinal], [0, 1, 2, 3]);
    expect([for (final r in rows) r.row['id'].integer()], [1, 2, 30, 4]);
    expect(rows[2].row['content'].string(), 'changed');

    final window = await store.rows(a, from: 1, to: 3);
    expect([for (final r in window) r.ordinal], [1, 2]);
  });

  test('replaceRows renumbers from zero', () async {
    await store.appendRows(a, 0, [_row(1), _row(2), _row(3)]);
    await store.replaceRows(a, [_row(7), _row(8)]);

    final rows = await store.rows(a, from: 0, to: 10);
    expect([for (final r in rows) r.ordinal], [0, 1]);
    expect([for (final r in rows) r.row['id'].integer()], [7, 8]);
  });

  test('forgetChat removes rows, markers and the session row', () async {
    await store.appendRows(a, 0, [_row(1)]);
    await store.addMarker(
      MarkerRecord(
        id: 'm1',
        chat: a,
        at: DateTime(2026, 11, 26),
        rowsBeforeTurn: 1,
        prompt: 'hello',
      ),
    );
    await store.upsertSessions('s1', 'default', [
      Json.of({'id': 'a', 'title': 'One'}),
    ], archived: false);

    await store.forgetChat(a);

    expect(await store.rowCount(a), 0);
    expect(await store.markers(a), isEmpty);
    expect(await store.sessionRows('s1', 'default', archived: false), isEmpty);
  });

  test('markers round trip with their anchor', () async {
    final at = DateTime(2026, 11, 26, 3, 4, 5);
    await store.addMarker(
      MarkerRecord(id: 'm1', chat: a, at: at, rowsBeforeTurn: 4),
    );
    final markers = await store.markers(a);
    expect(markers, hasLength(1));
    expect(markers.single.id, 'm1');
    expect(markers.single.rowsBeforeTurn, 4);
    expect(markers.single.prompt, isNull);
    expect(markers.single.at, at);
  });

  test('moveChat carries rows and markers to the new id', () async {
    await store.appendRows(a, 0, [_row(1), _row(2)]);
    await store.addMarker(
      MarkerRecord(
        id: 'm1',
        chat: a,
        at: DateTime(2026, 11, 26),
        rowsBeforeTurn: 2,
      ),
    );
    await store.upsertSessions('s1', 'default', [
      Json.of({'id': 'a', 'title': 'One'}),
    ], archived: false);

    await store.moveChat(a, 'b');

    const b = ChatKey('s1', 'default', 'b');
    expect(await store.rowCount(a), 0);
    expect(await store.rowCount(b), 2);
    expect(await store.markers(a), isEmpty);
    expect((await store.markers(b)).single.id, 'm1');
    final sessions = await store.sessionRows('s1', 'default', archived: false);
    expect(sessions.single['id'].string(), 'b');
  });

  test('session rows come back in server order', () async {
    await store.upsertSessions('s1', 'default', [
      Json.of({'id': 'z', 'title': 'Z'}),
      Json.of({'id': 'a', 'title': 'A'}),
      Json.of({'id': 'm', 'title': 'M'}),
    ], archived: false);

    final rows = await store.sessionRows('s1', 'default', archived: false);
    expect([for (final r in rows) r['id'].string()], ['z', 'a', 'm']);
    expect(
      await store.sessionRows('s1', 'default', archived: true),
      isEmpty,
      reason: 'archived and active lists are separate',
    );
  });

  test('a later page continues after an earlier one', () async {
    await store.upsertSessions('s1', 'default', [
      Json.of({'id': 'a'}),
      Json.of({'id': 'b'}),
    ], archived: false);
    await store.upsertSessions(
      's1',
      'default',
      [
        Json.of({'id': 'c'}),
      ],
      archived: false,
      offset: 2,
    );

    final rows = await store.sessionRows('s1', 'default', archived: false);
    expect([for (final r in rows) r['id'].string()], ['a', 'b', 'c']);
  });

  test('removeSessionsNotIn forgets the chats that went', () async {
    await store.upsertSessions('s1', 'default', [
      Json.of({'id': 'a'}),
      Json.of({'id': 'b'}),
    ], archived: false);
    await store.appendRows(const ChatKey('s1', 'default', 'a'), 0, [_row(1)]);
    await store.appendRows(const ChatKey('s1', 'default', 'b'), 0, [_row(2)]);

    await store.removeSessionsNotIn('s1', 'default', {'a'});

    final rows = await store.sessionRows('s1', 'default', archived: false);
    expect([for (final r in rows) r['id'].string()], ['a']);
    expect(await store.rowCount(const ChatKey('s1', 'default', 'a')), 1);
    expect(await store.rowCount(const ChatKey('s1', 'default', 'b')), 0);
  });

  test('sync state and priority are remembered per chat', () async {
    await store.upsertSessions('s1', 'default', [
      Json.of({'id': 'a'}),
    ], archived: false);

    expect(await store.syncedState(a), isNull);
    await store.setSynced(a, messageCount: 42, lastActive: '1711.5');
    final state = await store.syncedState(a);
    expect(state?.messageCount, 42);
    expect(state?.lastActive, '1711.5');

    expect(await store.prioritySessions('s1', 'default'), isEmpty);
    await store.setSyncPriority(a);
    expect(await store.prioritySessions('s1', 'default'), ['a']);
    expect(await store.prioritySessions('s1', 'work'), isEmpty);
    await store.clearSyncPriority(a);
    expect(await store.prioritySessions('s1', 'default'), isEmpty);
  });

  test('documents are saved per server with the time', () async {
    expect(await store.doc('s1', 'k'), isNull);
    await store.putDoc('s1', 'k', Json.of({'x': 1}));

    final saved = await store.doc('s1', 'k');
    expect(saved?.body['x'].integer(), 1);
    expect(
      saved?.savedAt.difference(DateTime.now()).inSeconds.abs(),
      lessThan(5),
    );
    expect(await store.doc('s2', 'k'), isNull);
  });

  test(
    'forgetServer clears every offline table for that server only',
    () async {
      for (final key in const [
        ChatKey('s1', 'default', 'a'),
        ChatKey('s2', 'default', 'a'),
      ]) {
        await store.appendRows(key, 0, [_row(1)]);
        await store.addMarker(
          MarkerRecord(
            id: 'm-${key.serverId}',
            chat: key,
            at: DateTime(2026, 11, 26),
            rowsBeforeTurn: 1,
          ),
        );
        await store.putDoc(key.serverId, 'k', Json.of({'x': 1}));
        await db
            .into(db.cachedFiles)
            .insert(
              CachedFilesCompanion.insert(
                key: 'f-${key.serverId}',
                serverId: key.serverId,
                fileName: 'a.png',
                bytes: 10,
                lastUsed: DateTime(2026, 11, 26),
              ),
            );
      }

      await db.forgetServer('s1');

      expect(await store.rowCount(const ChatKey('s1', 'default', 'a')), 0);
      expect(await store.markers(const ChatKey('s1', 'default', 'a')), isEmpty);
      expect(await store.doc('s1', 'k'), isNull);
      expect(
        await (db.select(
          db.cachedFiles,
        )..where((t) => t.serverId.equals('s1'))).get(),
        isEmpty,
      );

      expect(await store.rowCount(const ChatKey('s2', 'default', 'a')), 1);
      expect(
        await store.markers(const ChatKey('s2', 'default', 'a')),
        hasLength(1),
      );
      expect(await store.doc('s2', 'k'), isNotNull);
      expect(await db.select(db.cachedFiles).get(), hasLength(1));
    },
  );

  test('the database size is reported', () async {
    expect(await store.databaseBytes(), greaterThan(0));
  });

  test('the newest save is the latest saved answer of that server', () async {
    expect(await store.newestSave('s1'), isNull);

    final early = OfflineStore(db, clock: () => DateTime.utc(2026, 12));
    final late = OfflineStore(db, clock: () => DateTime.utc(2026, 12, 3));
    await early.putDoc('s1', 'a', Json.of({}));
    await late.putDoc('s1', 'b', Json.of({}));
    await late.putDoc('s2', 'c', Json.of({}));

    expect((await store.newestSave('s1'))?.toUtc(), DateTime.utc(2026, 12, 3));
    await db.delete(db.cachedDocuments).go();
    await early.putDoc('s1', 'a', Json.of({}));
    expect((await store.newestSave('s1'))?.toUtc(), DateTime.utc(2026, 12));
  });
}
