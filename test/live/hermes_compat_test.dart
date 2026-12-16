/// Drives the real `DashboardChat` through every control that depends on the
/// Hermes wire. Run it against each new Hermes release before updating.
///
/// It creates and deletes chats and switches nothing it does not put back:
///   IRIS_URL=… IRIS_USER=… IRIS_PW=… \
///     flutter test --tags live_write --run-skipped test/live/hermes_compat_test.dart
// check(name, passed) reads as a table of results.
// ignore_for_file: avoid_positional_boolean_parameters
@Tags(['live_write'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:iris/core/result.dart';
import 'package:iris/data/automation/cron_models.dart';
import 'package:iris/data/automation/cron_repository.dart';
import 'package:iris/data/chat/chat_backend.dart';
import 'package:iris/data/chat/chat_event.dart';
import 'package:iris/data/chat/chat_models.dart';
import 'package:iris/data/net/credentials.dart';
import 'package:iris/data/net/server_config.dart';
import 'package:iris/data/net/server_connection.dart';
import 'package:iris/data/rpc/dashboard_session.dart';
import 'package:iris/features/chat/chat_controller.dart';

void main() {
  final env = Platform.environment;

  test(
    'Iris controls work on this Hermes',
    () async {
      final connection = ServerConnection.create(
        ServerConfig(id: 'live', baseUrl: env['IRIS_URL']!, label: 'live'),
        secrets: ServerSecrets(
          username: env['IRIS_USER'],
          password: env['IRIS_PW'],
        ),
      );
      final session = DashboardSession(http: connection);
      final chat = DashboardChat(session);
      final made = <String>{};
      final failed = <String>[];
      addTearDown(() async {
        for (final id in made) {
          final gone = await chat.delete(id);
          stdout.writeln(
            'cleanup $id ${gone.isOk ? 'ok' : gone.failureOrNull}',
          );
        }
        await chat.dispose();
        await session.dispose();
        connection.close();
      });
      await session.start();
      await Future<void>.delayed(const Duration(seconds: 2));

      final events = <ChatEvent>[];
      chat.events.listen(events.add);

      Future<T?> step<T>(String name, Future<Result<T>> Function() run) async {
        final result = await run();
        stdout.writeln(
          'R| $name ${result.isOk ? 'ok' : 'FAIL ${result.failureOrNull}'}',
        );
        if (!result.isOk) failed.add(name);
        return result.valueOrNull;
      }

      void check(String name, bool passed, [Object? detail]) {
        stdout.writeln('R| $name ${passed ? 'ok' : 'FAIL $detail'}');
        if (!passed) failed.add(name);
      }

      Future<void> until(
        bool Function() done, [
        Duration limit = const Duration(seconds: 120),
      ]) async {
        final end = DateTime.now().add(limit);
        while (!done() && DateTime.now().isBefore(end)) {
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
      }

      bool ended(ChatEvent e) => e is MessageCompleted || e is TurnInterrupted;

      /// Sends [text] and waits for that turn to start and to end.
      Future<List<ChatEvent>> turn(String id, String text) async {
        final from = events.length;
        await step('submit', () => chat.submit(id, text));
        await until(() => events.skip(from).any(ended));
        await Future<void>.delayed(const Duration(seconds: 2));
        return events.skip(from).toList();
      }

      Future<int> count(String id) async {
        final page = await chat.history(id);
        return page.valueOrNull?.items.whereType<UserTurn>().length ?? -1;
      }

      final created = (await step('create', chat.create))!;
      final id = created.runtimeId;
      made.add(created.storedId);

      await turn(id, 'Reply with exactly: ALPHA');
      await turn(id, 'Reply with exactly: BRAVO');

      // Stop.
      var from = events.length;
      await chat.submit(id, 'Write a 900 word story about a lighthouse.');
      await until(() => events.skip(from).any((e) => e is MessageStarted));
      await Future<void>.delayed(const Duration(seconds: 2));
      await step('stop', () => chat.interrupt(id));
      await until(
        () => events.skip(from).any(ended),
        const Duration(seconds: 30),
      );
      check(
        'stop ends the turn',
        events.skip(from).any((e) => e is TurnInterrupted),
        events.skip(from).map((e) => e.runtimeType).toSet(),
      );
      await Future<void>.delayed(const Duration(seconds: 2));

      // Steer, then send over a running reply (interrupt mode).
      from = events.length;
      await chat.submit(id, 'Write a 900 word story about a river.');
      await until(() => events.skip(from).any((e) => e is MessageStarted));
      await Future<void>.delayed(const Duration(seconds: 2));
      final steered = await step('steer', () => chat.steer(id, 'Be brief.'));
      check('steer accepted', steered == SteerOutcome.accepted, steered);
      from = events.length;
      final queued = await chat.submit(id, 'Reply with exactly: CHARLIE');
      check(
        'mid-reply send is queued',
        queued.valueOrNull == SubmitOutcome.queued,
        queued.valueOrNull,
      );
      await step('stop to send now', () => chat.interrupt(id));
      // Another reply can finish first (an unused steer runs as its own turn).
      List<String> replies() => [
        for (final e in events.skip(from).whereType<MessageCompleted>())
          e.content ?? '',
      ];
      await until(() => replies().any((text) => text.contains('CHARLIE')));
      check(
        'the queued message ran',
        replies().any((text) => text.contains('CHARLIE')),
        replies(),
      );
      await Future<void>.delayed(const Duration(seconds: 2));

      // Model: the current one, so nothing changes.
      final options = await step(
        'model options',
        () => chat.modelOptions(runtimeId: id),
      );
      final provider = options?.usable
          .where((p) => p.models.contains(options.model))
          .firstOrNull;
      if (options != null && provider != null) {
        final switched = await step(
          'switch model',
          () => chat.switchModel(
            id,
            model: options.model!,
            provider: provider.slug,
            confirmed: false,
          ),
        );
        if (switched?.confirmRequired ?? false) {
          await step(
            'switch model confirmed',
            () => chat.switchModel(
              id,
              model: options.model!,
              provider: provider.slug,
              confirmed: true,
            ),
          );
        }
        await turn(id, 'Reply with exactly: DELTA');
      } else {
        check('switch model', false, 'no provider lists ${options?.model}');
      }

      final before = await count(id);
      final removed = await step('undo', () => chat.undo(id));
      check('undo removed an exchange', removed == 1, removed);
      check('undo shortened history', await count(id) == before - 1);

      final whole = await step('branch whole', () => chat.branchWhole(id));
      if (whole != null) made.add(whole.storedId);

      final page = await chat.history(id);
      final controller = ChatController(chat, conversationId: id);
      final prefix = ChatController.seedFrom(page.valueOrNull!.items);
      controller.dispose();
      final at = prefix.indexWhere((m) => m.role == 'assistant');
      final part = await step(
        'branch from a reply',
        () => chat.branchFrom(
          id,
          prefix.sublist(0, at + 1),
          title: 'Branch of compat check',
        ),
      );
      if (part != null) {
        made.add(part.storedId);
        check('branch stops at that reply', await count(part.storedId) == 1);
      }

      await step('compress', () => chat.compress(id));

      final mode = await step('busy mode read', chat.busyMode);
      if (mode != null) {
        final other = mode == BusyMode.queue ? BusyMode.steer : BusyMode.queue;
        await step('busy mode write', () => chat.setBusyMode(other));
        final now = (await chat.busyMode()).valueOrNull;
        check('busy mode changed', now == other, now);
        await step('busy mode restore', () => chat.setBusyMode(mode));
      }

      final retried = await step('retry', () => chat.runSlash(id, '/retry'));
      check(
        'retry hands back the prompt',
        retried?.kind == SlashKind.send && retried!.text.isNotEmpty,
        retried?.kind,
      );
      if (retried?.kind == SlashKind.send) await turn(id, retried!.text);

      final jobs = DashboardCronRepository(connection.client);
      const draft = JobDraft(schedule: 'every 24h', prompt: 'Reply with: ok');
      final job = await step('cron create', () => jobs.create(draft));
      if (job != null) {
        await step('cron edit', () => jobs.update(job.id, draft));
        await step('cron delete', () => jobs.delete(job.id));
      }

      await step('rename', () => chat.rename(id, 'Compat check'));
      await step('archive', () => chat.setArchived(id, archived: true));
      await step('unarchive', () => chat.setArchived(id, archived: false));

      expect(failed, isEmpty);
    },
    skip: env['IRIS_URL'] == null ? 'set IRIS_URL, IRIS_USER, IRIS_PW' : false,
    timeout: const Timeout(Duration(minutes: 9)),
  );
}
