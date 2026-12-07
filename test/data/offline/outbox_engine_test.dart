/// The queue of sends, renames and deletes made while the server was away.
library;

import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/core/failure.dart';
import 'package:iris/core/json.dart';
import 'package:iris/core/result.dart';
import 'package:iris/data/chat/attachment.dart';
import 'package:iris/data/chat/chat_event.dart';
import 'package:iris/data/db/database.dart' show IrisDatabase, ServersCompanion;
import 'package:iris/data/offline/offline_store.dart';
import 'package:iris/data/offline/outbox_engine.dart';

import '../../support/fake_chat_backend.dart';

void main() {
  late IrisDatabase db;
  late FakeChatBackend backend;
  late OutboxEngine engine;
  late DateTime now;

  OutboxEngine newEngine() => OutboxEngine(
    db,
    serverId: 's',
    backendFor: (_) => backend,
    clock: () => now,
  );

  setUp(() async {
    now = DateTime(2026, 11, 26, 12);
    db = IrisDatabase(NativeDatabase.memory());
    await db
        .into(db.servers)
        .insert(
          ServersCompanion.insert(id: 's', baseUrl: 'http://x', label: 'x'),
        );
    backend = FakeChatBackend();
    engine = newEngine();
    addTearDown(() async {
      engine.dispose();
      await backend.close();
      await db.close();
    });
  });

  List<String> sentTexts() => [for (final (_, text) in backend.submitted) text];

  test('sends in order, one at a time per chat', () async {
    await engine.queueSend('default', 'abc', 'first');
    await engine.queueSend('default', 'abc', 'second');
    final flushing = engine.flush();
    await pumpEventQueue();
    expect(sentTexts(), ['first'], reason: 'the second waits for the reply');

    backend.emit(const MessageCompleted('run-1'));
    await flushing;
    expect(sentTexts(), ['first', 'second']);
    expect(await engine.pending('default'), isEmpty);
  });

  test('two chats flush independently', () async {
    await engine.queueSend('default', 'a', 'a1');
    await engine.queueSend('default', 'a', 'a2');
    await engine.queueSend('default', 'b', 'b1');
    final flushing = engine.flush();
    await pumpEventQueue();
    expect(sentTexts(), unorderedEquals(['a1', 'b1']));

    backend.emit(const MessageCompleted('run-1'));
    await flushing;
    expect(sentTexts(), containsAll(['a1', 'a2', 'b1']));
    expect(sentTexts().indexOf('a1'), lessThan(sentTexts().indexOf('a2')));
  });

  test(
    'a queued new chat is created, mapped, then its message is sent',
    () async {
      final first = await engine.queueSend('default', null, 'hello');
      expect(first.newChat, isTrue);
      expect(first.localId, startsWith('local-'));
      // A second message typed into the same new chat names it by its local id.
      await engine.queueSend('default', first.localId, 'and more');
      final created = <({String localId, String storedId})>[];
      final sub = engine.created.listen(created.add);
      addTearDown(sub.cancel);

      final flushing = engine.flush();
      await pumpEventQueue();
      expect(backend.calls, contains('create'));
      expect(created.single, (localId: first.localId, storedId: 'stored-new'));
      expect(backend.submitted.first, ('run-new', 'hello'));

      backend.emit(const MessageCompleted('run-new'));
      await flushing;
      expect(backend.submitted.last, ('run-new', 'and more'));
      expect(
        backend.calls.where((c) => c.startsWith('create')),
        hasLength(1),
        reason: 'the chat is created once',
      );
    },
  );

  test('attachments are staged before the prompt', () async {
    await engine.queueSend(
      'default',
      'abc',
      'look',
      attachments: [
        Attachment(name: 'notes.txt', bytes: Uint8List.fromList([1, 2, 3])),
      ],
    );
    await engine.flush();
    expect(backend.attached, [('run-1', 'notes.txt')]);
    expect(sentTexts(), ['@file:/s/notes.txt\n\nlook']);
  });

  test('an unreachable failure keeps the item and backs off', () async {
    backend.submitQueue.add(const Err(IrisFailure(FailureKind.timeout)));
    await engine.queueSend('default', 'abc', 'hello');
    await engine.flush();

    final waiting = (await engine.pending('default')).single;
    expect(waiting.attempts, 1);
    expect(waiting.nextAttemptAt, now.add(const Duration(seconds: 2)));
    expect(waiting.lastError, isNotNull);

    await engine.flush();
    expect(sentTexts(), hasLength(1), reason: 'not due yet');

    now = now.add(const Duration(seconds: 3));
    await engine.flush();
    expect(sentTexts(), ['hello', 'hello']);
    expect(await engine.pending('default'), isEmpty);
  });

  test('a link that is not signed in yet keeps every kind of item', () async {
    final notices = <OutboxNotice>[];
    final sub = engine.notices.listen(notices.add);
    addTearDown(sub.cancel);

    // While the link is still signing in (or the cookie has to be renewed)
    // the server did not refuse anything: the items wait.
    for (final kind in [
      FailureKind.unauthorized,
      FailureKind.accessGate,
      FailureKind.tls,
      FailureKind.cancelled,
    ]) {
      backend.resumeResult = Err(IrisFailure(kind));
      backend.renameResult = Err(IrisFailure(kind));
      backend.deleteResult = Err(IrisFailure(kind));
      await engine.queueSend('default', 'abc', 'hello $kind');
      await engine.queueRename('default', 'abc', 'New', previous: 'Old');
      await engine.queueDelete('default', 'zzz');
      await engine.flush();
      await Future<void>.delayed(Duration.zero);

      expect(notices, isEmpty, reason: '$kind');
      expect(await engine.pending('default'), hasLength(3), reason: '$kind');
      for (final item in await engine.pending('default')) {
        await engine.cancel(item.id);
      }
    }
  });

  test('a refusal drops the item, restores the screen and says why', () async {
    final notices = <OutboxNotice>[];
    final sub = engine.notices.listen(notices.add);
    addTearDown(sub.cancel);

    // The chat was deleted on the server while the message waited.
    backend.resumeResult = const Err(
      IrisFailure(FailureKind.notFound, message: 'no such session'),
    );
    await engine.queueSend('default', 'gone', 'hello');
    // A rename the server refuses.
    backend.renameResult = const Err(
      IrisFailure(FailureKind.rejected, message: 'title too long'),
    );
    await engine.queueRename(
      'default',
      'abc',
      'New title',
      previous: 'Old title',
    );

    await engine.flush();
    expect(await engine.pending('default'), isEmpty);
    expect(sentTexts(), isEmpty);
    final send = notices.singleWhere((n) => n.sessionId == 'gone');
    expect(send.text, contains("Couldn't send"));
    expect(send.text, contains('no such session'));
    final rename = notices.singleWhere((n) => n.sessionId == 'abc');
    expect(rename.text, contains('Old title'));
    expect(rename.text, contains('title too long'));
  });

  test('a submit that timed out is not resent when history has it', () async {
    backend.serverRows = [
      Json.of({'id': 1, 'role': 'user', 'content': 'hello'}),
      Json.of({'id': 2, 'role': 'assistant', 'content': 'hi'}),
    ];
    backend.submitQueue.add(const Err(IrisFailure(FailureKind.timeout)));
    await engine.queueSend('default', 'abc', 'hello');
    await engine.flush();
    expect(sentTexts(), ['hello']);

    // Hermes had in fact stored it.
    backend.serverRows = [
      ...backend.serverRows,
      Json.of({'id': 7, 'role': 'user', 'content': 'hello'}),
    ];
    now = now.add(const Duration(minutes: 1));
    await engine.flush();
    expect(sentTexts(), ['hello'], reason: 'sent once');
    expect(await engine.pending('default'), isEmpty);
  });

  test('items survive a new engine over the same database', () async {
    await engine.queueSend('default', 'abc', 'hello');
    await engine.queueRename('default', 'abc', 'Renamed');
    engine.dispose();

    engine = newEngine();
    final pending = await engine.pending('default');
    expect(pending.whereType<QueuedSend>().single.text, 'hello');
    expect(pending.whereType<QueuedRename>().single.title, 'Renamed');

    final flushing = engine.flush();
    await pumpEventQueue();
    backend.emit(const MessageCompleted('run-1'));
    await flushing;
    expect(sentTexts(), ['hello']);
    expect(backend.renames, [('abc', 'Renamed')]);
  });

  test('cancel removes a waiting item and it is never sent', () async {
    final item = await engine.queueSend('default', 'abc', 'hello');
    await engine.cancel(item.id);
    await engine.flush();
    expect(sentTexts(), isEmpty);
    expect(await engine.pending('default'), isEmpty);
  });

  test("queueDelete cancels that chat's waiting sends", () async {
    await engine.queueSend('default', 'abc', 'hello');
    await engine.queueSend('default', 'other', 'kept');
    await engine.queueDelete('default', 'abc');
    final pending = await engine.pending('default');
    expect(pending.whereType<QueuedSend>().single.text, 'kept');
    expect(pending.whereType<QueuedDelete>().single.sessionId, 'abc');

    await engine.flush();
    expect(backend.deletes, ['abc']);
    expect(sentTexts(), ['kept']);
  });

  test('watch reports the queue as it changes', () async {
    final seen = <int>[];
    final sub = engine
        .watch('default')
        .listen((items) => seen.add(items.length));
    addTearDown(sub.cancel);
    await pumpEventQueue();
    await engine.queueSend('default', 'abc', 'hello');
    await pumpEventQueue();
    expect(seen.last, 1);
  });

  test(
    'a queued new chat deleted before it was made is just forgotten',
    () async {
      final first = await engine.queueSend('default', null, 'hello');
      await engine.queueDelete('default', first.localId);
      expect(await engine.pending('default'), isEmpty);
      await engine.flush();
      expect(backend.calls, isNot(contains('create')));
      expect(backend.deletes, isEmpty);
    },
  );

  test('a moved chat keeps its saved rows under the new id', () async {
    final store = OfflineStore(db);
    final first = await engine.queueSend('default', null, 'hello');
    await store.upsertSessions('s', 'default', [
      Json.of({'id': first.localId, 'title': 'hello'}),
    ], archived: false);
    await engine.flush();
    final rows = await store.sessionRows('s', 'default', archived: false);
    expect(rows.single['id'].string(), 'stored-new');
  });

  test(
    'a send waits for the turn to end before the next, even across failures',
    () async {
      await engine.queueSend('default', 'abc', 'first');
      await engine.queueSend('default', 'abc', 'second');
      final flushing = engine.flush();
      await pumpEventQueue();
      backend.emit(const TurnFailed('run-1', 'boom'));
      await flushing;
      expect(sentTexts(), ['first', 'second']);
    },
  );

  test('flush is a no-op while one is running', () async {
    await engine.queueSend('default', 'abc', 'first');
    await engine.queueSend('default', 'abc', 'second');
    final one = engine.flush();
    await pumpEventQueue();
    await engine.flush();
    expect(sentTexts(), ['first']);
    backend.emit(const MessageCompleted('run-1'));
    await one;
    expect(sentTexts(), ['first', 'second']);
  });
}
