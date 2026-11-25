/// Pages of a chat built from its saved rows, with Server Offline lines placed
/// where the stopped turn was.
library;

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/core/json.dart';
import 'package:iris/data/chat/chat_backend.dart';
import 'package:iris/data/chat/chat_models.dart';
import 'package:iris/data/db/database.dart' show IrisDatabase, ServersCompanion;
import 'package:iris/data/offline/cached_history.dart';
import 'package:iris/data/offline/offline_store.dart';

void main() {
  late IrisDatabase db;
  late OfflineStore store;
  late CachedHistory history;
  const chat = ChatKey('s1', 'default', 'abc');

  /// Row [i]: even rows are the person's (`prompt <i>`), odd the agent's.
  Json row(int i) => Json.of({
    'id': 5000 + i * 3,
    'role': i.isEven ? 'user' : 'assistant',
    'content': i.isEven ? 'prompt $i' : 'reply $i',
  });

  Future<void> save(int n) =>
      store.replaceRows(chat, [for (var i = 0; i < n; i++) row(i)]);

  setUp(() async {
    db = IrisDatabase(NativeDatabase.memory());
    store = OfflineStore(db);
    await db
        .into(db.servers)
        .insert(
          ServersCompanion.insert(id: 's1', baseUrl: 'http://x', label: 'x'),
        );
    history = CachedHistory(store);
  });

  tearDown(() => db.close());

  List<String> texts(HistoryPage page) => [
    for (final item in page.items)
      switch (item) {
        UserTurn(:final text) => text,
        AssistantTurn(:final text) => text,
        OfflineMarker() => 'MARKER',
        _ => '?',
      },
  ];

  test('the newest page is the last 120 rows with an earlier cursor', () async {
    await save(300);
    final page = await history.page(chat);
    expect(page.items, hasLength(120));
    expect(texts(page).first, 'prompt 180');
    expect(texts(page).last, 'reply 299');
    expect(page.earlier?.offset, 180);
    expect(page.earlier?.fromNewest, isFalse);
  });

  test('the earlier page ends where the newer one began', () async {
    await save(300);
    final newest = await history.page(chat);
    final earlier = await history.page(chat, before: newest.earlier);
    expect(texts(earlier).first, 'prompt 60');
    expect(texts(earlier).last, 'reply 179');
    final first = await history.page(chat, before: earlier.earlier);
    expect(first.items, hasLength(60));
    expect(texts(first).first, 'prompt 0');
    expect(first.earlier, isNull);
  });

  test('a server cursor counted from the newest is converted', () async {
    await save(300);
    // An older server page said "120 back from the newest".
    final page = await history.page(
      chat,
      before: const HistoryCursor(offset: 120, fromNewest: true),
    );
    expect(texts(page).first, 'prompt 60');
    expect(texts(page).last, 'reply 179');
    expect(page.earlier?.offset, 60);
  });

  test('a marker sits after the prompt of the turn it stopped', () async {
    await save(10);
    // The turn began with 6 rows saved and Hermes stored its prompt as row 6;
    // rows 7–9 came after the server was back.
    await store.addMarker(
      MarkerRecord(
        id: 'm1',
        chat: chat,
        at: DateTime(2026, 11, 26, 14, 2),
        rowsBeforeTurn: 6,
        prompt: 'prompt 6',
      ),
    );
    final page = await history.page(chat);
    expect(texts(page), [
      for (var i = 0; i < 7; i++) i.isEven ? 'prompt $i' : 'reply $i',
      'MARKER',
      'reply 7',
      'prompt 8',
      'reply 9',
    ]);
    final marker = page.items.whereType<OfflineMarker>().single;
    expect(marker.id, 'm1');
    expect(marker.at, DateTime(2026, 11, 26, 14, 2));
  });

  test('a marker without its prompt sits after the last row known', () async {
    await save(6);
    await store.addMarker(
      MarkerRecord(
        id: 'm1',
        chat: chat,
        at: DateTime(2026, 11, 26, 14, 2),
        rowsBeforeTurn: 4,
        prompt: 'never stored',
      ),
    );
    await store.addMarker(
      MarkerRecord(
        id: 'm0',
        chat: chat,
        at: DateTime(2026, 11, 26, 9),
        rowsBeforeTurn: 0,
      ),
    );
    final page = await history.page(chat);
    expect(texts(page), [
      'MARKER',
      'prompt 0',
      'reply 1',
      'prompt 2',
      'reply 3',
      'MARKER',
      'prompt 4',
      'reply 5',
    ]);
    expect(
      [for (final m in page.items.whereType<OfflineMarker>()) m.id],
      ['m0', 'm1'],
    );
  });

  test('a marker lands in the earlier page that holds its anchor', () async {
    await save(300);
    await store.addMarker(
      MarkerRecord(
        id: 'm1',
        chat: chat,
        at: DateTime(2026, 11, 26, 14, 2),
        rowsBeforeTurn: 100,
        prompt: 'prompt 100',
      ),
    );
    final newest = await history.page(chat);
    final earlier = await history.page(chat, before: newest.earlier);
    expect(newest.items.whereType<OfflineMarker>(), isEmpty);
    expect(earlier.items.whereType<OfflineMarker>(), hasLength(1));
    final at = texts(earlier).indexOf('MARKER');
    expect(texts(earlier)[at - 1], 'prompt 100');
    expect(texts(earlier)[at + 1], 'reply 101');
  });

  test('rows without an id keep distinct items across pages', () async {
    await store.replaceRows(chat, [
      for (var i = 0; i < 4; i++)
        Json.of({'role': 'user', 'content': 'no id $i'}),
    ]);
    await store.addMarker(
      MarkerRecord(
        id: 'm1',
        chat: chat,
        at: DateTime(2026, 11, 26),
        rowsBeforeTurn: 2,
      ),
    );
    final page = await history.page(chat);
    final ids = [for (final item in page.items) item.id];
    expect(ids.toSet(), hasLength(ids.length));
  });
}
