/// Downloading every chat of every profile while the app is open.
library;

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/core/failure.dart';
import 'package:iris/core/json.dart';
import 'package:iris/core/result.dart';
import 'package:iris/data/chat/chat_models.dart';
import 'package:iris/data/db/database.dart';
import 'package:iris/data/offline/history_sync.dart';
import 'package:iris/data/offline/offline_store.dart';
import 'package:iris/data/offline/sync_engine.dart';

/// One chat on the fake server.
final class FakeChat {
  FakeChat(this.id, int rows, {this.archived = false, this.lastActive = '1.0'})
    : rows = [for (var i = 0; i < rows; i++) row(id, i)];

  static Json row(String id, int i) =>
      Json.of({'id': 1000 + i, 'role': 'user', 'content': '$id $i'});

  final String id;
  final bool archived;
  List<Json> rows;
  Object? lastActive;

  void addRow() => rows = [...rows, row(id, rows.length)];
}

/// A server with profiles of chats, counting what it is asked.
final class FakeServer {
  FakeServer(this.chats);

  final Map<String, List<FakeChat>> chats;

  /// Session ids in the order their history was first asked for.
  final asked = <String>[];
  final listed = <String>[];

  /// Lists and history requests in the order they came.
  final events = <String>[];
  bool failArchived = false;
  Duration delay = Duration.zero;
  Duration listDelay = Duration.zero;
  int running = 0;
  int mostRunning = 0;

  FakeChat chat(String profile, String id) =>
      chats[profile]!.firstWhere((c) => c.id == id);

  ProfileSource source(String profile) => ProfileSource(this, profile);
}

final class ProfileSource implements SyncSource, HistoryRowsSource {
  ProfileSource(this.server, this.profile);

  final FakeServer server;
  final String profile;

  @override
  Future<Result<List<AgentProfile>>> profiles() async => Ok([
    for (final name in server.chats.keys)
      AgentProfile(name: name, isDefault: name == 'default'),
  ]);

  @override
  Future<Result<SessionRows>> sessionRows(
    int offset, {
    required bool archived,
  }) async {
    server.listed.add('$profile:${archived ? 'archived' : 'active'}:$offset');
    server.events.add('list:$profile:${archived ? 'archived' : 'active'}');
    await Future<void>.delayed(server.listDelay);
    if (archived && server.failArchived) {
      return const Err(IrisFailure.offline());
    }
    final all = [
      for (final c in server.chats[profile]!)
        if (c.archived == archived)
          Json.of({
            'id': c.id,
            'title': c.id,
            'message_count': c.rows.length,
            'last_active': c.lastActive,
          }),
    ];
    final end = (offset + SyncEngine.pageSize).clamp(0, all.length);
    final page = offset >= all.length ? <Json>[] : all.sublist(offset, end);
    return Ok(SessionRows(page, all.length));
  }

  @override
  Future<Result<int>> messageCount(String storedId) async {
    server.asked.add(storedId);
    server.events.add('ask:$storedId');
    server.running++;
    if (server.running > server.mostRunning) {
      server.mostRunning = server.running;
    }
    await Future<void>.delayed(server.delay);
    return Ok(server.chat(profile, storedId).rows.length);
  }

  @override
  Future<Result<HistoryRows>> rowsFrom(
    String storedId, {
    required int start,
    required int count,
  }) async {
    await Future<void>.delayed(server.delay);
    final rows = server.chat(profile, storedId).rows;
    final end = (start + count).clamp(0, rows.length);
    if (end >= rows.length) server.running--;
    return Ok(HistoryRows(rows.sublist(start, end), rows.length));
  }
}

void main() {
  late IrisDatabase db;
  late OfflineStore store;
  late FakeServer server;
  late bool turn;

  SyncEngine engineFor(FakeServer server, {String active = 'default'}) {
    final sources = <String, ProfileSource>{};
    ProfileSource sourceOf(String profile) =>
        sources.putIfAbsent(profile, () => server.source(profile));
    return SyncEngine(
      sourceFor: sourceOf,
      historyFor: (profile) => ChatHistorySync(
        store,
        sourceOf(profile),
        serverId: 's1',
        profile: profile,
      ),
      store: store,
      serverId: 's1',
      turnRunning: () => turn,
      activeProfile: () => active,
      pause: Duration.zero,
    );
  }

  setUp(() async {
    db = IrisDatabase(NativeDatabase.memory());
    store = OfflineStore(db);
    await db
        .into(db.servers)
        .insert(
          ServersCompanion.insert(id: 's1', baseUrl: 'http://x', label: 'x'),
        );
    turn = false;
    server = FakeServer({
      'default': [
        FakeChat('a', 3),
        FakeChat('b', 130),
        FakeChat('c', 2, archived: true),
      ],
      'ananta': [FakeChat('n', 4)],
    });
  });

  tearDown(() => db.close());

  Future<int> saved(String profile, String id) =>
      store.rowCount(ChatKey('s1', profile, id));

  Future<List<String>> listedIds(
    String profile, {
    bool archived = false,
  }) async => [
    for (final row in await store.sessionRows(
      's1',
      profile,
      archived: archived,
    ))
      row['id'].string(),
  ];

  test('a first sync saves every chat in every profile', () async {
    final engine = engineFor(server);
    final progress = <SyncProgress>[];
    final sub = engine.progress.listen(progress.add);

    await engine.run();

    expect(await saved('default', 'a'), 3);
    expect(await saved('default', 'b'), 130);
    expect(await saved('default', 'c'), 2);
    expect(await saved('ananta', 'n'), 4);
    expect(await listedIds('default'), ['a', 'b']);
    expect(await listedIds('default', archived: true), ['c']);
    expect(await listedIds('ananta'), ['n']);
    expect(progress.last.done, 4);
    expect(progress.last.total, 4);
    expect(progress.last.lastSynced, isNotNull);
    expect(progress.last.running, isFalse);
    expect(progress.where((p) => p.running), isNotEmpty);
    // A restart reads the last full pass back.
    expect(await engineFor(server).lastSynced(), progress.last.lastSynced);
    await sub.cancel();
    engine.stop();
  });

  test('a pass says it is running while it still lists the chats', () async {
    server.listDelay = const Duration(milliseconds: 40);
    final engine = engineFor(server);
    final progress = <SyncProgress>[];
    final sub = engine.progress.listen(progress.add);

    final pass = engine.run();
    await Future<void>.delayed(const Duration(milliseconds: 10));

    // Nothing is fetched yet, but Settings already has "Syncing" to show.
    expect(server.asked, isEmpty);
    expect(progress, isNotEmpty);
    expect(progress.last.running, isTrue);
    expect(progress.last.total, 0);

    // Settings opened later has no event to wait for: it asks.
    expect(engine.current?.running, isTrue);

    await pass;
    await Future<void>.delayed(Duration.zero);
    expect(engine.current?.running, isFalse);
    await sub.cancel();
  });

  test(
    'a profile is saved before the next one is listed, active first',
    () async {
      await engineFor(server, active: 'ananta').run();

      final events = server.events;
      // ananta's chat is saved before default is even listed.
      expect(
        events.indexOf('ask:n'),
        lessThan(events.indexOf('list:default:active')),
      );
      // Nothing of ananta comes after default starts.
      expect(events.indexOf('list:ananta:active'), 0);
      expect(await saved('default', 'b'), 130);
    },
  );

  test('the default profile first when it is the active one', () async {
    await engineFor(server).run();

    final events = server.events;
    expect(
      events.indexOf('ask:b'),
      lessThan(events.indexOf('list:ananta:active')),
    );
  });

  test('a profile with a push-flagged chat is saved first', () async {
    await engineFor(server).run();
    server.chat('ananta', 'n').addRow();
    server.chat('default', 'a').addRow();
    await store.setSyncPriority(const ChatKey('s1', 'ananta', 'n'));
    server.events.clear();

    await engineFor(server).run();

    // default is the active profile, but ananta holds the flagged chat.
    expect(server.events.first, 'list:ananta:active');
    expect(
      server.events.indexOf('ask:n'),
      lessThan(server.events.indexOf('ask:a')),
    );
    expect(await store.prioritySessions('s1', 'ananta'), isEmpty);
  });

  test('a second sync fetches only changed chats', () async {
    await engineFor(server).run();
    server.chat('default', 'a').addRow();
    server.chat('ananta', 'n').lastActive = '2.0';
    server.asked.clear();

    await engineFor(server).run();

    expect(server.asked, unorderedEquals(['a', 'n']));
    expect(await saved('default', 'a'), 4);
  });

  test('chats gone from the server are forgotten', () async {
    await engineFor(server).run();
    server.chats['default']!.removeWhere((c) => c.id == 'b');

    await engineFor(server).run();

    expect(await listedIds('default'), ['a']);
    expect(await saved('default', 'b'), 0);
    expect(await saved('default', 'a'), 3);
  });

  test('a list page that fails forgets nothing', () async {
    await engineFor(server).run();
    server.chats['default']!.removeWhere((c) => c.id == 'b');
    server.failArchived = true;

    final engine = engineFor(server);
    final before = await engine.lastSynced();
    await engine.run();

    expect(await listedIds('default'), containsAll(['a', 'b']));
    expect(await saved('default', 'b'), 130);
    expect(await saved('default', 'c'), 2);
    // An incomplete pass is not a full sync.
    expect(await engine.lastSynced(), before);
  });

  test('a pass that ends early still reports that it is over', () async {
    server.failArchived = true;
    final engine = engineFor(server);
    final progress = <SyncProgress>[];
    final sub = engine.progress.listen(progress.add);

    await engine.run();
    await Future<void>.delayed(Duration.zero);

    expect(progress.last.running, isFalse);
    expect(progress.last.lastSynced, isNull);
    await sub.cancel();
  });

  test('push-flagged chats go first', () async {
    await engineFor(server).run();
    for (final chats in server.chats.values) {
      for (final c in chats) {
        c.addRow();
      }
    }
    await store.setSyncPriority(const ChatKey('s1', 'ananta', 'n'));
    server.asked.clear();

    await engineFor(server).run();

    expect(server.asked.first, 'n');
    expect(server.asked, hasLength(4));
    expect(await store.prioritySessions('s1', 'ananta'), isEmpty);
  });

  test('sync waits while a turn is running', () async {
    turn = true;
    final pass = engineFor(server).run();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(server.asked, isEmpty);

    turn = false;
    await pass;

    expect(server.asked, hasLength(4));
  });

  test('never more than two chats at once', () async {
    server.chats['default']!.addAll([
      for (var i = 0; i < 5; i++) FakeChat('x$i', 2),
    ]);
    server.delay = const Duration(milliseconds: 5);

    await engineFor(server).run();

    expect(server.asked, hasLength(9));
    expect(server.mostRunning, 2);
  });
}
