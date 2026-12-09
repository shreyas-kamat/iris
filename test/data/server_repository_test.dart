/// Server lifecycle, against an in-memory database and a stubbed server.
///
/// The cases that matter here are the ones involving credentials: that a
/// password is never written before it is known to work, and that forgetting a
/// server actually removes it. A leaked credential is not something a user can
/// discover by using the app, so it has to be asserted.
library;

import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/core/failure.dart';
import 'package:iris/data/db/database.dart';
import 'package:iris/data/net/browser_sign_in.dart';
import 'package:iris/data/net/capabilities.dart';
import 'package:iris/data/net/connection_mode.dart';
import 'package:iris/data/net/credentials.dart';
import 'package:iris/data/net/server_config.dart';
import 'package:iris/data/net/server_connection.dart';
import 'package:iris/data/offline/file_store.dart';
import 'package:iris/data/repositories/server_repository.dart';

import '../support/fake_browser.dart';
import '../support/fake_http.dart';
import '../support/fakes.dart';

void main() {
  late IrisDatabase db;
  late FakeCredentialStore credentials;
  late ServerRepository repository;
  late FakeHttp http;

  setUp(() {
    db = IrisDatabase(NativeDatabase.memory());
    credentials = FakeCredentialStore();
    http = FakeHttp();
    repository = ServerRepository(
      database: db,
      credentials: credentials,
      connect: (config, {required secrets}) =>
          ServerConnection.create(config, secrets: secrets, adapter: http),
    );
  });

  tearDown(() async {
    repository.dispose();
    await db.close();
  });

  /// Inserts a server directly, bypassing the network that `addServer` needs.
  Future<String> seedServer({
    String label = 'Home',
    String baseUrl = 'https://hermes.example.com',
    bool requiresPassword = false,
    String? password,
  }) async {
    final id = 'srv-${label.toLowerCase()}';
    await db
        .into(db.servers)
        .insert(
          ServersCompanion.insert(
            id: id,
            baseUrl: baseUrl,
            label: label,
            requiresPassword: Value(requiresPassword),
          ),
        );
    if (password != null) {
      await credentials.write(id, ServerSecrets(password: password));
    }
    return id;
  }

  test('the connection mode is saved with the server', () async {
    http.on(
      'POST',
      '/api/auth/ws-ticket',
      (_) => FakeReply.json({'ticket': 't'}),
    );
    final added = await repository.addServer(
      baseUrl: 'http://100.101.102.103:9119',
      label: 'Box',
      mode: ConnectionMode.tailscale,
    );
    expect(added.isOk, isTrue);
    final saved = (await repository.listServers()).single;
    expect(saved.mode, ConnectionMode.tailscale);
  });

  test('browserProvider survives listServers', () async {
    await db
        .into(db.servers)
        .insert(
          ServersCompanion.insert(
            id: 'srv-oidc',
            baseUrl: 'https://oidc.example.com',
            label: 'Oidc',
            browserProvider: const Value('nous'),
          ),
        );
    await seedServer();
    final servers = await repository.listServers();
    expect(servers.first.browserProvider, 'nous');
    expect(servers.last.browserProvider, null);
  });

  group('url normalisation', () {
    test('a bare host gets https, not http', () {
      // Defaulting to http on a guessed address would silently put a password
      // on the wire in the clear.
      expect(
        ServerConfig.normaliseBaseUrl('hermes.example.com'),
        'https://hermes.example.com',
      );
    });

    test('an explicit scheme is respected', () {
      expect(
        ServerConfig.normaliseBaseUrl('http://192.168.1.10:8787'),
        'http://192.168.1.10:8787',
      );
    });

    test('trailing slashes are stripped so paths do not double up', () {
      expect(
        ServerConfig.normaliseBaseUrl('https://example.com///'),
        'https://example.com',
      );
    });

    test('whitespace from a paste is removed', () {
      expect(
        ServerConfig.normaliseBaseUrl('  https://example.com  '),
        'https://example.com',
      );
    });
  });

  group('listing', () {
    test('an empty install has no servers', () async {
      expect(await repository.listServers(), isEmpty);
    });

    test('servers are returned in their stored order', () async {
      await seedServer();
      await seedServer(label: 'Work', baseUrl: 'https://work.example.com');
      final servers = await repository.listServers();
      expect(servers.map((s) => s.label), ['Home', 'Work']);
    });

    test('the watch stream emits on change', () async {
      final emissions = repository.watchServers();
      await seedServer();
      await expectLater(
        emissions,
        emitsThrough(
          predicate<List<Object?>>(
            (list) => list.length == 1,
            'a list containing the new server',
          ),
        ),
      );
    });
  });

  group('adding', () {
    test('an empty address is rejected before any network call', () async {
      final result = await repository.addServer(baseUrl: '  ', label: 'x');
      expect(result.failureOrNull?.kind, FailureKind.rejected);
      expect(await repository.listServers(), isEmpty);
    });

    test('a rejected login is never saved', () async {
      http.on(
        'POST',
        '/auth/password-login',
        (_) => FakeReply.json({'detail': 'Invalid credentials'}, status: 401),
      );
      final result = await repository.addServer(
        baseUrl: 'https://h.example',
        label: 'H',
        secrets: const ServerSecrets(username: 'me', password: 'wrong'),
      );
      expect(result.failureOrNull?.kind, FailureKind.unauthorized);
      expect(credentials.entries, isEmpty);
      expect(await repository.listServers(), isEmpty);
    });

    test('secrets are saved only after a ticket proves them', () async {
      http
        ..on(
          'POST',
          '/auth/password-login',
          (_) => FakeReply.json(
            {'ok': true},
            headers: {'set-cookie': 'hermes_session=abc; Path=/'},
          ),
        )
        ..on(
          'POST',
          '/api/auth/ws-ticket',
          (_) => FakeReply.json({'ticket': 't1'}),
        );
      const secrets = ServerSecrets(
        username: 'me',
        password: 'right',
        accessClientId: 'id.access',
        accessClientSecret: 'shh',
      );
      final result = await repository.addServer(
        baseUrl: 'https://h.example',
        label: 'H',
        secrets: secrets,
      );
      final config = result.valueOrNull!;
      expect(credentials.entries[config.id], secrets);
      expect(config.requiresPassword, isTrue);
      expect(config.usesAccessToken, isTrue);
    });

    test(
      'an access-gated server without a token is refused as gated',
      () async {
        http.on(
          'POST',
          '/api/auth/ws-ticket',
          (_) => FakeReply.cloudflareLogin(),
        );
        final result = await repository.addServer(
          baseUrl: 'https://h.example',
          label: 'H',
        );
        expect(result.failureOrNull?.kind, FailureKind.accessGate);
        expect(await repository.listServers(), isEmpty);
      },
    );

    test('a duplicate address is refused', () async {
      await seedServer();
      final result = await repository.addServer(
        baseUrl: 'hermes.example.com',
        label: 'Again',
      );
      expect(result.failureOrNull?.kind, FailureKind.rejected);
      expect(
        result.failureOrNull?.message,
        contains('already'),
        reason: 'the message must say why, not just fail',
      );
    });

    test('a duplicate is caught after normalisation, not before', () async {
      // "example.com" and "https://example.com/" are the same server; a naive
      // string compare would let the second one through.
      await seedServer();
      final result = await repository.addServer(
        baseUrl: 'https://hermes.example.com/',
        label: 'Again',
      );
      expect(result.isErr, isTrue);
    });
  });

  group('browser sign-in', () {
    /// A set that outlives the test, so the keeper never renews on its own.
    final far = DateTime.utc(2100).millisecondsSinceEpoch ~/ 1000;

    TokenSet tokens(String access, {String refresh = 'rt'}) => TokenSet(
      accessToken: access,
      refreshToken: refresh,
      expiresAt: DateTime.utc(2100),
      provider: 'nous',
    );

    void dashboardOk({String access = 'at1'}) => http
      ..on(
        'POST',
        '/auth/native/token',
        (_) => FakeReply.json({
          'access_token': access,
          'refresh_token': 'rt1',
          'token_type': 'Bearer',
          'expires_at': far,
          'provider': 'nous',
        }),
      )
      ..on(
        'POST',
        '/api/auth/ws-ticket',
        (_) => FakeReply.json({'ticket': 't1'}),
      );

    Future<String> seedBrowserServer({String access = 'old'}) async {
      final id = await seedServer(label: 'Nous');
      await (db.update(db.servers)..where((s) => s.id.equals(id))).write(
        const ServersCompanion(browserProvider: Value('nous')),
      );
      await credentials.write(
        id,
        ServerSecrets(tokens: tokens(access, refresh: 'rt0')),
      );
      return id;
    }

    test('adding with the browser saves tokens and the provider', () async {
      dashboardOk();
      final result = await repository.addServerWithBrowser(
        baseUrl: 'https://h.example',
        label: 'H',
        provider: 'nous',
        access: const ServerSecrets(
          accessClientId: 'id.access',
          accessClientSecret: 'shh',
        ),
        browser: BrowserSignIn(browser: FakeBrowser.returning()),
      );

      final config = result.valueOrNull!;
      expect(config.browserProvider, 'nous');
      expect(config.requiresPassword, isFalse);
      expect(config.usesAccessToken, isTrue);
      expect((await repository.listServers()).single.browserProvider, 'nous');
      final saved = credentials.entries[config.id]!;
      expect(saved.tokens?.accessToken, 'at1');
      expect(saved.accessClientId, 'id.access');
      expect(saved.hasLogin, isFalse);
      expect(
        http.to('/api/auth/ws-ticket').single.headers['Authorization'],
        'Bearer at1',
        reason: 'the proof must go out signed in, or it proves nothing',
      );
    });

    test('a failed browser sign-in saves nothing', () async {
      dashboardOk();
      final result = await repository.addServerWithBrowser(
        baseUrl: 'https://h.example',
        label: 'H',
        provider: 'nous',
        browser: BrowserSignIn(
          browser: FakeBrowser((_, _) async => BrowserOutcome.dismissed),
          lateCallbackWait: Duration.zero,
        ),
      );

      expect(result.failureOrNull?.message, 'Sign-in was cancelled.');
      expect(await repository.listServers(), isEmpty);
      expect(credentials.entries, isEmpty);
    });

    test('tokens the dashboard will not use are not saved', () async {
      dashboardOk();
      http.on(
        'POST',
        '/api/auth/ws-ticket',
        (_) => FakeReply.json({'detail': 'no'}, status: 401),
      );
      final result = await repository.addServerWithBrowser(
        baseUrl: 'https://h.example',
        label: 'H',
        provider: 'nous',
        browser: BrowserSignIn(browser: FakeBrowser.returning()),
      );

      expect(result.isErr, isTrue);
      expect(await repository.listServers(), isEmpty);
      expect(credentials.entries, isEmpty);
    });

    test('reauthorize replaces tokens and reconnects', () async {
      final id = await seedBrowserServer();
      dashboardOk(access: 'at2');
      final reconnecting = ServerRepository(
        database: db,
        credentials: credentials,
        connect: (config, {required secrets}) =>
            ServerConnection.create(config, secrets: secrets, adapter: http),
        connector: (_, _) async => throw const SocketException('no socket'),
      );
      addTearDown(reconnecting.dispose);
      final config = (await reconnecting.listServers()).single;
      await reconnecting.sessionFor(config);

      final result = await reconnecting.reauthorize(
        config,
        browser: BrowserSignIn(browser: FakeBrowser.returning()),
      );

      expect(result.isOk, isTrue);
      expect(credentials.entries[id]?.tokens?.accessToken, 'at2');
      final connection = (await reconnecting.connectionFor(config)).valueOrNull;
      expect(connection?.secrets.tokens?.accessToken, 'at2');
      expect(
        http.to('/api/auth/ws-ticket').last.headers['Authorization'],
        'Bearer at2',
        reason: 'the live link must try again with the new sign-in',
      );
    });

    test('reauthorize refuses a password server', () async {
      await seedServer(requiresPassword: true, password: 'pw');
      final config = (await repository.listServers()).single;
      final browser = FakeBrowser.returning();
      final result = await repository.reauthorize(
        config,
        browser: BrowserSignIn(browser: browser),
      );

      expect(result.failureOrNull?.kind, FailureKind.rejected);
      expect(browser.opened, isEmpty);
    });

    test('a cancelled reauthorize keeps what was stored', () async {
      final id = await seedBrowserServer();
      final config = (await repository.listServers()).single;
      final result = await repository.reauthorize(
        config,
        browser: BrowserSignIn(
          browser: FakeBrowser((_, _) async => BrowserOutcome.dismissed),
          lateCallbackWait: Duration.zero,
        ),
      );

      expect(result.isErr, isTrue);
      expect(credentials.entries[id]?.tokens?.accessToken, 'old');
    });

    test('reauthorize and forgetting both end the lapse', () async {
      final id = await seedBrowserServer();
      dashboardOk(access: 'at2');
      final config = (await repository.listServers()).single;
      final ended = <String>[];
      final sub = repository.lapsesEnded.listen((s) => ended.add(s.id));
      addTearDown(sub.cancel);

      await repository.reauthorize(
        config,
        browser: BrowserSignIn(browser: FakeBrowser.returning()),
      );
      await repository.forget(config);
      await Future<void>.delayed(Duration.zero);

      expect(ended, [id, id]);
    });

    test('a cancelled reauthorize does not end the lapse', () async {
      await seedBrowserServer();
      final config = (await repository.listServers()).single;
      final ended = <String>[];
      final sub = repository.lapsesEnded.listen((s) => ended.add(s.id));
      addTearDown(sub.cancel);

      await repository.reauthorize(
        config,
        browser: BrowserSignIn(
          browser: FakeBrowser((_, _) async => BrowserOutcome.dismissed),
          lateCallbackWait: Duration.zero,
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(ended, isEmpty);
    });

    test('forget deletes the tokens', () async {
      final id = await seedBrowserServer();
      await repository.forget((await repository.listServers()).single);

      expect(credentials.entries, isNot(contains(id)));
    });

    test('a keeper lapse appears on lapses with its server', () async {
      final id = await seedBrowserServer();
      http.on(
        'POST',
        '/auth/native/refresh',
        (_) => FakeReply.json({'error': 'session_expired'}, status: 401),
      );
      final config = (await repository.listServers()).single;
      final connection = (await repository.connectionFor(config)).valueOrNull!;
      final lapsed = repository.lapses.first;

      await connection.keeper.renew();

      expect((await lapsed).id, id);
    });
  });

  group('credentials', () {
    test('forgetting a server removes its secrets', () async {
      final id = await seedServer(requiresPassword: true, password: 'hunter2');
      expect(credentials.entries, contains(id));

      final config = (await repository.listServers()).single;
      await repository.forget(config);

      expect(
        credentials.entries,
        isNot(contains(id)),
        reason: 'a credential for a deleted server is residue',
      );
      expect(await repository.listServers(), isEmpty);
    });

    test('forgetting a server removes its cached conversations', () async {
      final id = await seedServer();
      await db
          .into(db.cachedSessions)
          .insert(
            CachedSessionsCompanion.insert(serverId: id, sessionId: 'abc'),
          );
      expect(await db.select(db.cachedSessions).get(), hasLength(1));

      await repository.forget((await repository.listServers()).single);
      expect(
        await db.select(db.cachedSessions).get(),
        isEmpty,
        reason: 'disconnecting a server must not leave its history on disk',
      );
    });
  });

  test('forgetting a server removes its saved files from the phone', () async {
    final root = await Directory.systemTemp.createTemp('iris-files-');
    addTearDown(() => root.delete(recursive: true));
    final files = FileStore(db, root);
    repository = ServerRepository(
      database: db,
      credentials: credentials,
      connect: (config, {required secrets}) =>
          ServerConnection.create(config, secrets: secrets, adapter: http),
      files: files,
    );
    final id = await seedServer();
    await files.write('media:$id:/a.png', id, Uint8List.fromList([1, 2]));
    expect(root.listSync(), hasLength(1));

    await repository.forget((await repository.listServers()).single);

    expect(root.listSync(), isEmpty);
  });

  group('capabilities', () {
    test('an unprobed server reports unknown, not empty', () async {
      // The distinction matters: unknown means "try it", empty means "this
      // server does not have that feature".
      final id = await seedServer();
      final capabilities = await repository.cachedCapabilities(id);
      expect(capabilities.hasProbed, isFalse);
      expect(capabilities.has(ServerCapability.cronJobs), isTrue);
    });

    test('a stored probe is read back by name', () async {
      final id = await seedServer();
      await (db.update(db.servers)..where((s) => s.id.equals(id))).write(
        ServersCompanion(
          capabilitiesJson: const Value('["cronJobs","skills"]'),
          probedAt: Value(DateTime.now()),
        ),
      );

      final capabilities = await repository.cachedCapabilities(id);
      expect(capabilities.hasProbed, isTrue);
      expect(capabilities.confirmed(ServerCapability.cronJobs), isTrue);
      expect(capabilities.confirmed(ServerCapability.skills), isTrue);
      expect(capabilities.confirmed(ServerCapability.kanban), isFalse);
    });

    test('a capability name this build does not know is ignored', () async {
      // A newer server reporting a feature Iris has never heard of must not
      // crash the read.
      final id = await seedServer();
      await (db.update(db.servers)..where((s) => s.id.equals(id))).write(
        ServersCompanion(
          capabilitiesJson: const Value('["cronJobs","time_travel"]'),
          probedAt: Value(DateTime.now()),
        ),
      );
      final capabilities = await repository.cachedCapabilities(id);
      expect(capabilities.confirmed(ServerCapability.cronJobs), isTrue);
    });

    test('a probe stores names, version and time', () async {
      http
        ..on('GET', '/api/status', (_) => FakeReply.json({'version': '0.9.1'}))
        ..on(
          'GET',
          '/api/profiles',
          (_) => FakeReply.json({'profiles': <Object>[]}),
        )
        ..on(
          'GET',
          '/api/skills',
          (_) => FakeReply.json({'skills': <Object>[]}),
        );
      await seedServer();
      final config = (await repository.listServers()).single;

      await repository.refreshCapabilities(config);

      final capabilities = await repository.cachedCapabilities(config.id);
      expect(capabilities.serverVersion, '0.9.1');
      expect(capabilities.confirmed(ServerCapability.profiles), isTrue);
      expect(capabilities.confirmed(ServerCapability.skills), isTrue);
      expect(
        capabilities.confirmed(ServerCapability.kanban),
        isFalse,
        reason: 'the fake answers 404 for routes it was not given',
      );
    });
  });
}
