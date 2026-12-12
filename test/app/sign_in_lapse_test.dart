/// When a browser sign-in ends: who tells the person, and what the tap does.
library;

import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/app/providers.dart';
import 'package:iris/app/sign_in_lapse.dart';
import 'package:iris/data/db/database.dart';
import 'package:iris/data/net/browser_sign_in.dart';
import 'package:iris/data/net/server_config.dart';
import 'package:iris/data/net/server_connection.dart';
import 'package:iris/data/push/android_push_task.dart';
import 'package:iris/data/push/push_intents.dart';
import 'package:iris/data/repositories/server_repository.dart';

import '../support/fake_browser.dart';
import '../support/fake_http.dart';
import '../support/fakes.dart';

/// A way to get at a provider container's `Ref`, as the push host holds one.
final _refProvider = Provider<Ref>((ref) => ref);

final class _Poster implements NotificationPoster {
  final shown = <PostedNotice>[];
  final cancelled = <String>[];

  @override
  Future<void> show(PostedNotice notice) async => shown.add(notice);

  @override
  Future<void> cancel(String tag) async => cancelled.add(tag);
}

void main() {
  const server = ServerConfig(
    id: 'srv-1',
    baseUrl: 'https://h.example',
    label: 'Home',
    browserProvider: 'nous',
  );

  group('SignInLapseNotifier', () {
    late _Poster poster;
    late StreamController<ServerConfig> lapses;
    late StreamController<ServerConfig> ended;
    var resumed = false;
    var serviceCovers = false;

    setUp(() {
      poster = _Poster();
      lapses = StreamController<ServerConfig>.broadcast();
      ended = StreamController<ServerConfig>.broadcast();
      resumed = false;
      serviceCovers = false;
      final notifier = SignInLapseNotifier(
        lapses: lapses.stream,
        ended: ended.stream,
        poster: poster,
        resumed: () => resumed,
        serviceCovers: (_) => serviceCovers,
      );
      addTearDown(() async {
        notifier.dispose();
        await lapses.close();
        await ended.close();
      });
    });

    Future<void> lapse() async {
      lapses.add(server);
      await Future<void>.delayed(Duration.zero);
    }

    test('backgrounded app posts the notice, foregrounded does not', () async {
      resumed = true;
      await lapse();
      expect(poster.shown, isEmpty, reason: 'the screen already says so');

      resumed = false;
      await lapse();
      final notice = poster.shown.single;
      expect(notice.title, 'Sign in to Home again');
      expect(notice.body, "Iris can't reach Home until you sign in.");
      expect(jsonDecode(notice.payload), {
        'kind': 'sign_in',
        'server_id': 'srv-1',
      });
    });

    test('android with push on leaves the notice to the service', () async {
      serviceCovers = true;
      await lapse();
      expect(poster.shown, isEmpty);
    });

    test('signing in again cancels the notice', () async {
      await lapse();
      ended.add(server);
      await Future<void>.delayed(Duration.zero);

      expect(poster.cancelled, [poster.shown.single.tag]);
    });
  });

  group('a sign_in tap', () {
    late IrisDatabase db;
    late ServerRepository repository;
    late FakeBrowser browser;
    late ProviderContainer container;

    setUp(() async {
      db = IrisDatabase(NativeDatabase.memory());
      for (final (id, provider) in [('other', null), ('srv-1', 'nous')]) {
        await db
            .into(db.servers)
            .insert(
              ServersCompanion.insert(
                id: id,
                baseUrl: 'https://$id.example',
                label: id,
                browserProvider: Value(provider),
              ),
            );
      }
      final http = FakeHttp();
      repository = ServerRepository(
        database: db,
        credentials: FakeCredentialStore(),
        connect: (config, {required secrets}) =>
            ServerConnection.create(config, secrets: secrets, adapter: http),
      );
      browser = FakeBrowser((_, _) async => BrowserOutcome.dismissed);
      container = ProviderContainer(
        overrides: [
          serverRepositoryProvider.overrideWithValue(repository),
          browserSignInProvider.overrideWithValue(
            BrowserSignIn(browser: browser, lateCallbackWait: Duration.zero),
          ),
        ],
      );
      container.read(activeServerIdProvider.notifier).select('other');
    });

    tearDown(() async {
      container.dispose();
      repository.dispose();
      await db.close();
    });

    test('reauthorizes that server, switching to it first', () async {
      final result = await signInFromTap(
        container.read(_refProvider),
        const PushTap(kind: 'sign_in', sessionId: '', serverId: 'srv-1'),
      );

      expect(container.read(activeServerIdProvider), 'srv-1');
      expect(browser.opened.single.queryParameters['provider'], 'nous');
      expect(result?.isErr, isTrue, reason: 'this fake user gives up');
    });

    test('a server that is gone opens nothing', () async {
      final result = await signInFromTap(
        container.read(_refProvider),
        const PushTap(kind: 'sign_in', sessionId: '', serverId: 'nope'),
      );

      expect(result, isNull);
      expect(browser.opened, isEmpty);
      expect(container.read(activeServerIdProvider), 'other');
    });
  });
}
