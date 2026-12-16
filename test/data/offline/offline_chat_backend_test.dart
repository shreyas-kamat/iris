/// The chat backend wrapper: history from the saved copy, and offline calls
/// that fail without touching the network.
library;

import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/core/failure.dart';
import 'package:iris/core/json.dart';
import 'package:iris/core/result.dart';
import 'package:iris/data/chat/chat_backend.dart';
import 'package:iris/data/chat/chat_event.dart';
import 'package:iris/data/chat/chat_models.dart';
import 'package:iris/data/db/database.dart';
import 'package:iris/data/net/server_config.dart';
import 'package:iris/data/net/server_connection.dart';
import 'package:iris/data/offline/file_store.dart';
import 'package:iris/data/offline/offline_chat_backend.dart';
import 'package:iris/data/offline/offline_store.dart';
import 'package:iris/data/offline/outbox_engine.dart';
import 'package:iris/data/rpc/dashboard_session.dart';

import '../../support/fake_http.dart';
import '../../support/fake_wire_socket.dart';

void main() {
  late FakeHttp http;
  late FakeWireSocket socket;
  late DashboardSession session;
  late DashboardChat inner;
  late IrisDatabase db;
  late OfflineStore store;
  late OfflineChatBackend chat;
  var live = true;
  const key = ChatKey('s', 'default', 'abc');

  /// The server's chat: [n] rows, ids 1..n, paged with `order=latest`.
  void serve(int n) {
    final all = [
      for (var i = 1; i <= n; i++)
        {'id': i, 'role': i.isOdd ? 'user' : 'assistant', 'content': 'm$i'},
    ];
    http
      ..on('GET', '/api/sessions/abc/messages', (request) {
        final q = request.uri.queryParameters;
        final limit = int.parse(q['limit']!);
        final offset = int.parse(q['offset']!);
        final end = (all.length - offset).clamp(0, all.length);
        final start = (end - limit).clamp(0, end);
        return FakeReply.json({
          'messages': all.sublist(start, end),
          'pagination': {'order': 'latest'},
        });
      })
      ..on(
        'GET',
        '/api/sessions/abc',
        (_) => FakeReply.json({'id': 'abc', 'message_count': n}),
      );
  }

  setUp(() async {
    live = true;
    http = FakeHttp()
      ..on(
        'POST',
        '/api/auth/ws-ticket',
        (_) => FakeReply.json({'ticket': 't'}),
      );
    final connection = ServerConnection.create(
      const ServerConfig(id: 's', baseUrl: 'https://h.example', label: 'H'),
      adapter: http,
    );
    session = DashboardSession(
      http: connection,
      backoff: (_) => Duration.zero,
      connector: (uri, headers) async => socket = FakeWireSocket(),
    );
    await session.start();
    inner = DashboardChat(session);
    db = IrisDatabase(NativeDatabase.memory());
    store = OfflineStore(db);
    await db
        .into(db.servers)
        .insert(
          ServersCompanion.insert(id: 's', baseUrl: 'http://x', label: 'x'),
        );
    await store.upsertSessions('s', 'default', [
      Json.of({'id': 'abc'}),
    ], archived: false);
    chat = OfflineChatBackend(
      inner,
      store: store,
      serverId: 's',
      live: () => live,
    );
    addTearDown(() async {
      await inner.dispose();
      await session.dispose();
      connection.close();
      await db.close();
    });
  });

  List<String> texts(HistoryPage page) => [
    for (final item in page.items)
      switch (item) {
        UserTurn(:final text) => text,
        AssistantTurn(:final text) => text,
        _ => '?',
      },
  ];

  test('a media image seen online is served offline from the store', () async {
    final root = await Directory.systemTemp.createTemp('iris-media-');
    addTearDown(() => root.delete(recursive: true));
    final files = FileStore(db, root);
    chat = OfflineChatBackend(
      inner,
      store: store,
      serverId: 's',
      live: () => live,
      files: files,
    );
    http.on(
      'GET',
      '/api/media',
      (_) => FakeReply.json({'data_url': 'data:image/png;base64,AQID'}),
    );

    expect(await chat.loadMediaImage('/cache/dog.png'), [1, 2, 3]);
    live = false;

    expect(await chat.loadMediaImage('/cache/dog.png'), [1, 2, 3]);
    expect(await chat.loadMediaImage('/cache/cat.png'), isNull);
    expect(http.to('/api/media'), hasLength(1));
  });

  test('online history refreshes the saved rows then serves them', () async {
    serve(5);
    final page = (await chat.history('abc')).valueOrNull!;
    expect(texts(page), ['m1', 'm2', 'm3', 'm4', 'm5']);
    expect(await store.rowCount(key), 5);
    expect(http.to('/api/sessions/abc/messages'), isNotEmpty);
  });

  test('offline history is served from saved rows without a request', () async {
    serve(5);
    await chat.history('abc');
    final before = http.requests.length;
    live = false;
    final page = (await chat.history('abc')).valueOrNull!;
    expect(texts(page), ['m1', 'm2', 'm3', 'm4', 'm5']);
    expect(http.requests.length, before);
  });

  test('an unreachable server serves the saved page', () async {
    serve(5);
    await chat.history('abc');
    http
      ..on(
        'GET',
        '/api/sessions/abc',
        (_) => FakeReply.json({'detail': 'bad gateway'}, status: 530),
      )
      ..on(
        'GET',
        '/api/sessions/abc/messages',
        (_) => FakeReply.json({'detail': 'bad gateway'}, status: 530),
      );
    final page = (await chat.history('abc')).valueOrNull!;
    expect(texts(page), hasLength(5));
  });

  test('a refusal with nothing saved is returned as is', () async {
    http.on(
      'GET',
      '/api/sessions/abc',
      (_) => FakeReply.json({'detail': 'nope'}, status: 404),
    );
    final result = await chat.history('abc');
    expect(result.failureOrNull?.kind, isNot(FailureKind.offline));
    expect(result.failureOrNull, isNotNull);
  });

  test('offline resume fails as offline', () async {
    live = false;
    final sent = socket.sent.length;
    final result = await chat.resume('abc');
    expect(result.failureOrNull?.kind, FailureKind.offline);
    expect(socket.sent.length, sent);
  });

  group(
    'offline calls outside the queue fail as offline without a request',
    () {
      late int sent;
      late int requests;

      setUp(() {
        live = false;
        sent = socket.sent.length;
        requests = http.requests.length;
      });

      void expectOffline(Result<Object?> result) {
        expect(result.failureOrNull?.kind, FailureKind.offline);
        expect(socket.sent.length, sent);
        expect(http.requests.length, requests);
      }

      test('steer', () async => expectOffline(await chat.steer('r', 'x')));
      test('undo', () async => expectOffline(await chat.undo('r')));
      test('answerApproval', () async {
        expectOffline(
          await chat.answerApproval(
            const ApprovalRequest(
              sessionId: 'r',
              command: 'ls',
              description: 'list',
              choices: ['once'],
            ),
            'once',
          ),
        );
      });
      test('switchModel', () async {
        expectOffline(
          await chat.switchModel(
            'r',
            model: 'm',
            provider: 'p',
            confirmed: false,
          ),
        );
      });
      test('search', () async => expectOffline(await chat.search('x')));
    },
  );

  test('events, reconnected and liveChanges pass through', () async {
    expect(chat.events, inner.events);
    expect(chat.reconnected, inner.reconnected);
    expect(chat.liveChanges, inner.liveChanges);
    final got = <ChatEvent>[];
    final sub = chat.events.listen(got.add);
    socket.pushEvent('message.delta', 'r', {'text': 'hi'});
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();
    expect(got, isNotEmpty);
  });

  group('a chat used live is saved when its turn ends', () {
    Future<void> resumeAbc() async {
      final future = chat.resume('abc');
      await Future<void>.delayed(Duration.zero);
      socket.replyToLast(
        result: {'session_id': 'run-1', 'info': <String, Object?>{}},
      );
      await future;
    }

    test('a finished reply saves the chat that was never read', () async {
      serve(2);
      await resumeAbc();
      expect(await store.rowCount(key), 0);

      socket.pushEvent('message.complete', 'run-1', {'text': 'm2'});
      await pumpEventQueue();

      expect(await store.rowCount(key), 2);
    });

    test('a failed or stopped turn saves too', () async {
      serve(2);
      await resumeAbc();

      socket.pushEvent('message.interrupted', 'run-1', {});
      await pumpEventQueue();
      expect(await store.rowCount(key), 2);
    });

    test('nothing is fetched while the server is away', () async {
      serve(2);
      await resumeAbc();
      live = false;

      socket.pushEvent('message.complete', 'run-1', {'text': 'm2'});
      await pumpEventQueue();

      expect(await store.rowCount(key), 0);
    });

    test('a turn of a session Iris did not open saves nothing', () async {
      serve(2);
      socket.pushEvent('message.complete', 'other', {'text': 'x'});
      await pumpEventQueue();
      expect(await store.rowCount(key), 0);
    });
  });

  group('with a queue', () {
    late OutboxEngine outbox;

    setUp(() {
      outbox = OutboxEngine(db, serverId: 's', backendFor: (_) => inner);
      chat = OfflineChatBackend(
        inner,
        store: store,
        serverId: 's',
        live: () => live,
        outbox: outbox,
      );
      addTearDown(outbox.dispose);
      http.on(
        'GET',
        '/api/profiles/sessions',
        (_) => FakeReply.json({
          'sessions': [
            {'id': 'a', 'title': 'Alpha', 'message_count': 3},
            {'id': 'b', 'title': 'Beta', 'message_count': 2},
          ],
          'total': 2,
        }),
      );
    });

    test('offline rename and delete are queued and return Ok', () async {
      live = false;
      final requests = http.requests.length;
      expect((await chat.rename('a', 'Renamed')).isOk, isTrue);
      expect((await chat.delete('b')).isOk, isTrue);
      expect(http.requests.length, requests);
      final pending = await outbox.pending('default');
      expect(pending.whereType<QueuedRename>().single.title, 'Renamed');
      expect(pending.whereType<QueuedDelete>().single.sessionId, 'b');
    });

    test('online rename goes straight to the server', () async {
      http
        ..on('GET', '/api/sessions/a', (_) => FakeReply.json({'id': 'a'}))
        ..on('PATCH', '/api/sessions/a', (_) => FakeReply.json({'ok': true}));
      expect((await chat.rename('a', 'Renamed')).isOk, isTrue);
      expect(http.to('/api/sessions/a').map((r) => r.method), ['GET', 'PATCH']);
      expect(await outbox.pending('default'), isEmpty);
    });

    test('the list shows queued renames, deletes and new chats', () async {
      await outbox.queueRename('default', 'a', 'Renamed', previous: 'Alpha');
      await outbox.queueDelete('default', 'b');
      final fresh = await outbox.queueSend(
        'default',
        null,
        'Plan a three day trip to the mountains with my family please',
      );
      final page = (await chat.conversations(0)).valueOrNull!;
      expect([for (final c in page.items) c.id], [fresh.localId, 'a']);
      expect(
        page.items.first.title,
        'Plan a three day trip to the mountains w',
      );
      expect(page.items.last.title, 'Renamed');
      expect(page.total, 2);

      final later = (await chat.conversations(50)).valueOrNull!;
      expect(
        later.items.map((c) => c.id),
        isNot(contains(fresh.localId)),
        reason: 'new chats go on the first page only',
      );
    });
  });

  test('ping offline fails as offline without a request', () async {
    live = false;
    final sent = socket.sent.length;
    expect((await chat.ping()).failureOrNull?.kind, FailureKind.offline);
    expect(socket.sent.length, sent);
  });

  test('ping online asks the gateway', () async {
    final pinged = chat.ping();
    await Future<void>.delayed(Duration.zero);
    expect(socket.lastSent['method'].string(), 'ping');
    socket.replyToLast(result: <String, Object?>{});
    expect((await pinged).isOk, isTrue);
  });
}
