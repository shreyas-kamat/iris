/// Saving a chat's history rows: whole at first, then only what is new.
library;

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/core/failure.dart';
import 'package:iris/core/json.dart';
import 'package:iris/core/result.dart';
import 'package:iris/data/db/database.dart';
import 'package:iris/data/offline/history_sync.dart';
import 'package:iris/data/offline/offline_store.dart';

/// A server holding [rows], counting what it is asked.
final class FakeRows implements HistoryRowsSource {
  FakeRows(int n) : rows = [for (var i = 0; i < n; i++) row(i)];

  static Json row(int i, {int? id}) => Json.of({
    'id': id ?? 1000 + i * 2,
    'role': i.isEven ? 'user' : 'assistant',
    'content': 'row $i',
  });

  List<Json> rows;
  int counts = 0;
  final windows = <({int start, int count})>[];
  IrisFailure? failOn;

  @override
  Future<Result<int>> messageCount(String storedId) async {
    counts++;
    return Ok(rows.length);
  }

  @override
  Future<Result<HistoryRows>> rowsFrom(
    String storedId, {
    required int start,
    required int count,
  }) async {
    windows.add((start: start, count: count));
    if (failOn case final failure? when windows.length > 1) {
      return Err(failure);
    }
    final end = (start + count).clamp(0, rows.length);
    return Ok(HistoryRows(rows.sublist(start, end), rows.length));
  }
}

void main() {
  late IrisDatabase db;
  late OfflineStore store;
  late FakeRows server;
  late ChatHistorySync sync;
  const chat = ChatKey('s1', 'default', 'abc');

  setUp(() async {
    db = IrisDatabase(NativeDatabase.memory());
    store = OfflineStore(db);
    await db
        .into(db.servers)
        .insert(
          ServersCompanion.insert(id: 's1', baseUrl: 'http://x', label: 'x'),
        );
    await store.upsertSessions('s1', 'default', [
      Json.of({'id': 'abc'}),
    ], archived: false);
    server = FakeRows(250);
    sync = ChatHistorySync(store, server, serverId: 's1', profile: 'default');
  });

  tearDown(() => db.close());

  Future<List<int>> savedIds() async => [
    for (final r in await store.rows(chat, from: 0, to: 100000))
      r.row['id'].integer(),
  ];

  List<int> serverIds() => [for (final r in server.rows) r['id'].integer()];

  test('a first refresh saves every row in 120-row requests', () async {
    final result = await sync.refresh('abc');

    expect(result.valueOrNull, 250);
    expect(server.windows, [
      (start: 0, count: 120),
      (start: 120, count: 120),
      (start: 240, count: 10),
    ]);
    expect(await savedIds(), serverIds());
    expect((await store.syncedState(chat))?.messageCount, 250);
  });

  test('an unchanged chat costs one count request', () async {
    await sync.refresh('abc');
    server.counts = 0;
    server.windows.clear();

    final result = await sync.refresh('abc');

    expect(result.valueOrNull, 250);
    expect(server.counts, 1);
    expect(server.windows, isEmpty);
  });

  test('new rows at the end are appended', () async {
    await sync.refresh('abc');
    server.windows.clear();
    server.rows = [
      ...server.rows,
      for (var i = 250; i < 260; i++) FakeRows.row(i),
    ];

    final result = await sync.refresh('abc');

    expect(result.valueOrNull, 260);
    // One request: the last saved row (to check it) and the ten new ones.
    expect(server.windows, [(start: 249, count: 11)]);
    expect(await savedIds(), serverIds());
  });

  test('a rewritten tail is fetched again in full', () async {
    await sync.refresh('abc');
    server.windows.clear();
    server.rows = [
      ...server.rows.sublist(0, 249),
      FakeRows.row(249, id: 99999),
      for (var i = 250; i < 260; i++) FakeRows.row(i),
    ];

    final result = await sync.refresh('abc');

    expect(result.valueOrNull, 260);
    expect(await savedIds(), serverIds());
    expect(server.windows.first, (start: 249, count: 11));
    expect(server.windows.length, 1 + 3, reason: 'then all 260 rows again');
  });

  test(
    'fewer rows than saved means the chat was rewritten, so refetch',
    () async {
      await sync.refresh('abc');
      server.rows = server.rows.sublist(0, 240);

      final result = await sync.refresh('abc');

      expect(result.valueOrNull, 240);
      expect(await savedIds(), serverIds());
    },
  );

  test(
    'the same count with verifyTail still notices a rewritten last row',
    () async {
      await sync.refresh('abc');
      server.rows = [
        ...server.rows.sublist(0, 249),
        FakeRows.row(249, id: 77777),
      ];

      final plain = await sync.refresh('abc');
      expect(plain.valueOrNull, 250);
      expect((await savedIds()).last, isNot(77777), reason: 'count alone');

      final checked = await sync.refresh('abc', verifyTail: true);
      expect(checked.valueOrNull, 250);
      expect((await savedIds()).last, 77777);
    },
  );

  test('a failure leaves the saved rows untouched', () async {
    await sync.refresh('abc');
    final before = await savedIds();
    server.rows = [
      ...server.rows,
      for (var i = 250; i < 500; i++) FakeRows.row(i),
    ];
    server.windows.clear();
    // The tail check passes; the next request fails.
    server.failOn = const IrisFailure.offline();

    final result = await sync.refresh('abc');

    expect(result, isA<Err<int>>());
    expect(await savedIds(), before);
    expect((await store.syncedState(chat))?.messageCount, 250);
  });

  test('a count failure is passed through and saves nothing', () async {
    final failing = _CountFails();
    final s = ChatHistorySync(
      store,
      failing,
      serverId: 's1',
      profile: 'default',
    );

    final result = await s.refresh('abc');

    expect(result, isA<Err<int>>());
    expect(await store.rowCount(chat), 0);
  });
}

final class _CountFails implements HistoryRowsSource {
  @override
  Future<Result<int>> messageCount(String storedId) async =>
      const Err(IrisFailure.offline());

  @override
  Future<Result<HistoryRows>> rowsFrom(
    String storedId, {
    required int start,
    required int count,
  }) => throw StateError('not reached');
}
