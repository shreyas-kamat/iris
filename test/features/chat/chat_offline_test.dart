/// A chat while the server is away: saved history, waiting messages, and the
/// controls that need the server.
library;

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/core/failure.dart';
import 'package:iris/core/json.dart';
import 'package:iris/core/result.dart';
import 'package:iris/data/chat/chat_backend.dart';
import 'package:iris/data/chat/chat_event.dart';
import 'package:iris/data/chat/chat_models.dart';
import 'package:iris/data/db/database.dart' show IrisDatabase, ServersCompanion;
import 'package:iris/data/net/server_config.dart';
import 'package:iris/data/net/server_connection.dart';
import 'package:iris/data/offline/offline_chat_backend.dart';
import 'package:iris/data/offline/offline_store.dart';
import 'package:iris/data/offline/outbox_engine.dart';
import 'package:iris/data/rpc/dashboard_session.dart';
import 'package:iris/features/chat/chat_controller.dart';
import 'package:iris/features/chat/chat_screen.dart';
import 'package:iris/features/chat/decision_cards.dart';

import '../../support/fake_chat_backend.dart';
import '../../support/fake_http.dart';
import '../../support/fake_wire_socket.dart';
import '../../support/harness.dart';

void main() {
  late FakeChatBackend backend;

  setUp(() => backend = FakeChatBackend());
  tearDown(() => backend.close());

  group('controller', () {
    late IrisDatabase db;
    late OutboxEngine outbox;
    var live = false;

    setUp(() async {
      live = false;
      db = IrisDatabase(NativeDatabase.memory());
      await db
          .into(db.servers)
          .insert(
            ServersCompanion.insert(id: 's', baseUrl: 'http://x', label: 'x'),
          );
      outbox = OutboxEngine(db, serverId: 's', backendFor: (_) => backend);
      addTearDown(() async {
        outbox.dispose();
        await db.close();
      });
    });

    ChatController controllerFor(String? id) {
      final chat = ChatController(
        backend,
        conversationId: id,
        outbox: outbox,
        live: () => live,
      );
      addTearDown(chat.dispose);
      return chat;
    }

    List<UserTurn> turns(ChatController chat) =>
        chat.value.items.whereType<UserTurn>().toList();

    test(
      'opening a chat offline shows its saved history and no error',
      () async {
        backend.historyResult = const Ok([
          UserTurn(id: '1', text: 'hi'),
          AssistantTurn(id: '2', text: 'hello'),
        ]);
        final chat = controllerFor('abc');
        await chat.open();
        expect(chat.value.items, hasLength(2));
        expect(chat.value.items.whereType<Notice>(), isEmpty);
        expect(backend.calls, isNot(contains('resume abc')));
        expect(chat.value.offline, isTrue);
      },
    );

    test('a message typed offline appears as Waiting to send', () async {
      final chat = controllerFor('abc');
      await chat.open();
      await chat.send('hello there');
      await pumpEventQueue();
      final turn = turns(chat).single;
      expect(turn.text, 'hello there');
      expect(turn.sendState, SendState.waiting);
      expect(turn.outboxId, isNotNull);
      expect(backend.submitted, isEmpty);
      expect(chat.value.running, isFalse);
      final queued = (await outbox.pending('default')).single as QueuedSend;
      expect(queued.sessionId, 'abc');
    });

    test('a new chat started offline queues its first message', () async {
      final chat = controllerFor(null);
      await chat.open();
      await chat.send('plan my week');
      await chat.send('and the weekend');
      await pumpEventQueue();
      expect(backend.calls, isNot(contains('create')));
      final queued = (await outbox.pending('default')).cast<QueuedSend>();
      expect(queued.first.newChat, isTrue);
      expect(queued.last.sessionId, queued.first.localId);
      expect(turns(chat).map((t) => t.sendState), [
        SendState.waiting,
        SendState.waiting,
      ]);
    });

    test('cancelling a waiting message removes it', () async {
      final chat = controllerFor('abc');
      await chat.open();
      await chat.send('never mind');
      await pumpEventQueue();
      await chat.cancelWaiting(turns(chat).single.outboxId!);
      await pumpEventQueue();
      expect(turns(chat), isEmpty);
      expect(await outbox.pending('default'), isEmpty);
    });

    test('when the link returns the chat resumes and the waiting message is '
        'sent', () async {
      final chat = controllerFor('abc');
      await chat.open();
      await chat.send('hello');
      await pumpEventQueue();

      live = true;
      backend.linkUp();
      await pumpEventQueue(times: 50);

      expect(backend.calls, contains('resume abc'));
      expect(backend.submitted, [('run-1', 'hello')]);
      expect(turns(chat).single.sendState, SendState.sent);
      expect(chat.value.offline, isFalse);
      expect(
        backend.calls.where((c) => c == 'history abc').length,
        greaterThanOrEqualTo(2),
        reason: 'history is read again on the way back',
      );
    });

    test('a queued new chat adopts its stored id once made', () async {
      final chat = controllerFor(null);
      await chat.open();
      await chat.send('plan my week');
      await pumpEventQueue();
      live = true;
      backend.linkUp();
      await outbox.flush();
      await pumpEventQueue(times: 50);
      expect(chat.conversationId, 'stored-new');
    });

    test('a refused message is taken away and the reason shown', () async {
      backend.resumeResult = const Err(
        IrisFailure(FailureKind.notFound, message: 'no such session'),
      );
      final chat = controllerFor('abc');
      await chat.open();
      await chat.send('hello');
      await pumpEventQueue();
      await outbox.flush();
      await pumpEventQueue();
      expect(turns(chat), isEmpty);
      expect(
        chat.value.items.whereType<Notice>().single.text,
        contains('no such session'),
      );
    });

    test('a slash command offline is not queued', () async {
      final chat = controllerFor('abc');
      await chat.open();
      await chat.send('/compress');
      await pumpEventQueue();
      expect(await outbox.pending('default'), isEmpty);
      expect(
        chat.value.items.whereType<Notice>().single.text,
        contains('Needs your server'),
      );
    });
  });

  group('marker', () {
    late FakeHttp http;
    late FakeWireSocket socket;
    late DashboardSession session;
    late DashboardChat inner;
    late IrisDatabase db;
    late OfflineStore store;
    late OfflineChatBackend offline;
    const chat = ChatKey('s', 'default', 'abc');

    setUp(() async {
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
        // A dropped link stays down for the test.
        backoff: (_) => const Duration(hours: 1),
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
      await store.replaceRows(chat, [
        for (var i = 0; i < 4; i++)
          Json.of({
            'id': 10 + i,
            'role': i.isEven ? 'user' : 'assistant',
            'content': 'row $i',
          }),
      ]);
      // Saved rows are read as they are: the server is not asked.
      offline = OfflineChatBackend(
        inner,
        store: store,
        serverId: 's',
        live: () => false,
      );
      addTearDown(() async {
        await inner.dispose();
        await session.dispose();
        connection.close();
        await db.close();
      });
    });

    test('a marker survives reopening the chat', () async {
      final first = ChatController(offline, conversationId: 'abc');
      await first.open();
      // A reply is under way when the link drops.
      socket.pushEvent('message.start', 'abc', {});
      await pumpEventQueue();
      expect(first.value.running, isTrue);
      await socket.serverCloses();
      await pumpEventQueue(times: 30);

      final live = first.value.items.whereType<OfflineMarker>().single;
      expect(first.value.running, isFalse);
      first.dispose();

      final saved = (await store.markers(chat)).single;
      expect(saved.id, live.id);
      expect(saved.rowsBeforeTurn, 4);

      final again = ChatController(offline, conversationId: 'abc');
      addTearDown(again.dispose);
      await again.open();
      final items = again.value.items;
      expect(items.last, isA<OfflineMarker>());
      expect(items.whereType<OfflineMarker>().single.id, live.id);
    });
  });

  group('screen', () {
    Future<void> settle(WidgetTester tester) =>
        tester.pump(const Duration(milliseconds: 50));

    testWidgets('offline, the header says Offline, not Ready', (tester) async {
      await tester.pumpWidget(
        themed(ChatScreen(backend: backend, live: () => false)),
      );
      await settle(tester);
      await settle(tester);
      expect(find.text('Offline'), findsOneWidget);
      expect(find.text('Ready'), findsNothing);
    });

    testWidgets('offline, the controls outside the queue show Needs your '
        'server', (tester) async {
      backend.modelOptionsResult = const Ok(
        ModelOptions(model: 'gpt-5', provider: 'openai'),
      );
      await tester.pumpWidget(
        themed(ChatScreen(backend: backend, live: () => false)),
      );
      await settle(tester);
      await settle(tester);
      // The model chip and the mic.
      expect(find.byTooltip('Needs your server'), findsAtLeastNWidgets(2));
      await tester.tap(find.text('gpt-5'), warnIfMissed: false);
      await settle(tester);
      expect(find.text('Now: gpt-5'), findsNothing, reason: 'no picker');
    });

    testWidgets('an approval card offline says it can be answered once the '
        'server is back', (tester) async {
      await tester.pumpWidget(
        themed(
          ChatScreen(
            backend: backend,
            conversationId: 'abc',
            live: () => false,
          ),
        ),
      );
      await settle(tester);
      backend.emit(
        ApprovalAsked(
          const ApprovalRequest(
            sessionId: 'abc',
            command: 'rm -rf build',
            description: 'clean the build',
            choices: ['once', 'deny'],
          ),
        ),
      );
      await settle(tester);
      expect(find.byType(ApprovalCard), findsOneWidget);
      expect(
        find.text('You can answer this once your server is back.'),
        findsOneWidget,
      );
      await tester.tap(find.byType(ApprovalCard), warnIfMissed: false);
      await settle(tester);
      expect(backend.approvals, isEmpty);
    });
  });
}
