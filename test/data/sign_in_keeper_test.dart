/// One owner renews a server's sign-in, by password or refresh token.
///
/// The refresh token rotates and the server treats a replayed one as theft, so
/// the cases that matter are the ones where two holders (the app and Android's
/// push service) race, and where a renewal fails for a reason that is not a
/// lapse.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:iris/core/failure.dart';
import 'package:iris/core/result.dart';
import 'package:iris/data/net/credentials.dart';
import 'package:iris/data/net/server_config.dart';
import 'package:iris/data/net/server_connection.dart';
import 'package:iris/data/net/sign_in_keeper.dart';

import '../support/fake_http.dart';
import '../support/fakes.dart';

void main() {
  final now = DateTime.utc(2026, 6, 1, 12);
  const access = ServerSecrets(
    accessClientId: 'id.access',
    accessClientSecret: 'shh',
  );

  TokenSet tokens(String n, {Duration life = const Duration(hours: 1)}) =>
      TokenSet(
        accessToken: 'at$n',
        refreshToken: 'rt$n',
        expiresAt: now.add(life),
        provider: 'nous',
      );

  Map<String, Object?> wire(String n) => {
    'access_token': 'at$n',
    'refresh_token': 'rt$n',
    'token_type': 'Bearer',
    'expires_at':
        now.add(const Duration(hours: 1)).millisecondsSinceEpoch / 1000,
    'provider': 'nous',
  };

  late FakeHttp http;
  late FakeCredentialStore store;

  setUp(() {
    http = FakeHttp();
    store = FakeCredentialStore();
  });

  ServerConnection connect(
    ServerSecrets secrets, {
    String baseUrl = 'https://h.example',
  }) {
    final connection = ServerConnection.create(
      ServerConfig(id: 's1', baseUrl: baseUrl, label: 'H'),
      secrets: secrets,
      adapter: http,
      store: store,
      clock: () => now,
    );
    addTearDown(connection.close);
    return connection;
  }

  test('bearer renews when the token expires within 60 s', () async {
    http.on('POST', '/auth/native/refresh', (_) => FakeReply.json(wire('2')));
    final keeper = connect(
      access.withTokens(tokens('1', life: const Duration(seconds: 59))),
    ).keeper;
    expect(await keeper.bearer(), 'at2');
    expect(http.to('/auth/native/refresh'), hasLength(1));
  });

  test('bearer does not renew a token valid for longer', () async {
    final keeper = connect(
      access.withTokens(tokens('1', life: const Duration(seconds: 90))),
    ).keeper;
    expect(await keeper.bearer(), 'at1');
    expect(http.to('/auth/native/refresh'), isEmpty);
  });

  test('a server without tokens has no bearer', () async {
    expect(await connect(access).keeper.bearer(), isNull);
  });

  test('concurrent renewals send one refresh', () async {
    http.on('POST', '/auth/native/refresh', (_) => FakeReply.json(wire('2')));
    final keeper = connect(access.withTokens(tokens('1'))).keeper;
    final results = await Future.wait([
      keeper.renew(),
      keeper.renew(),
      keeper.renew(),
    ]);
    expect(results, everyElement(Renewal.renewed));
    expect(http.to('/auth/native/refresh'), hasLength(1));
  });

  test('a second keeper adopts the stored set instead of refreshing', () async {
    http.on('POST', '/auth/native/refresh', (_) => FakeReply.json(wire('2')));
    final old = access.withTokens(tokens('1'));
    await store.write('s1', old);
    final a = connect(old).keeper;
    final b = connect(old).keeper;

    expect(await a.renew(), Renewal.renewed);
    expect(store.entries['s1']?.tokens?.refreshToken, 'rt2');

    expect(await b.renew(), Renewal.renewed);
    expect(http.to('/auth/native/refresh'), hasLength(1));
    expect(await b.bearer(), 'at2');
  });

  test('the new set is in the keystore before it is used', () async {
    late SignInKeeper keeper;
    final store = _WatchingStore(() => keeper.secrets);
    http.on('POST', '/auth/native/refresh', (_) => FakeReply.json(wire('2')));
    final connection = ServerConnection.create(
      const ServerConfig(id: 's1', baseUrl: 'https://h.example', label: 'H'),
      secrets: access.withTokens(tokens('1')),
      adapter: http,
      store: store,
      clock: () => now,
    );
    addTearDown(connection.close);
    keeper = connection.keeper;

    expect(await keeper.renew(), Renewal.renewed);
    expect(store.written?.tokens?.accessToken, 'at2');
    // At the moment of the write the keeper still used the old set.
    expect(store.inUseAtWrite?.tokens?.accessToken, 'at1');
    expect(keeper.secrets.tokens?.accessToken, 'at2');
  });

  test(
    'a 503 or offline refresh keeps the tokens and reports unavailable',
    () async {
      final set = access.withTokens(tokens('1'));
      await store.write('s1', set);
      http.on(
        'POST',
        '/auth/native/refresh',
        (_) => FakeReply.json({'detail': 'busy'}, status: 503),
      );
      final keeper = connect(set).keeper;
      final lapses = <Renewal>[];
      keeper.lapses.listen(lapses.add);

      expect(await keeper.renew(), Renewal.unavailable);
      expect(keeper.secrets, set);
      expect(store.entries['s1'], set);

      final offline = connect(set).keeper;
      http.on('POST', '/auth/native/refresh', (_) => throw const _Offline());
      expect(await offline.renew(), Renewal.unavailable);
      expect(offline.secrets, set);
      await Future<void>.delayed(Duration.zero);
      expect(lapses, isEmpty);
    },
  );

  test(
    'session_expired clears tokens, keeps the Access token and emits one lapse',
    () async {
      http.on(
        'POST',
        '/auth/native/refresh',
        (_) => FakeReply.json({'error': 'session_expired'}, status: 401),
      );
      final keeper = connect(access.withTokens(tokens('1'))).keeper;
      final lapses = <Renewal>[];
      keeper.lapses.listen(lapses.add);

      expect(await keeper.renew(), Renewal.lapsed);
      expect(keeper.secrets.hasTokens, isFalse);
      expect(keeper.secrets.hasAccessToken, isTrue);
      expect(store.entries['s1'], access);

      expect(await keeper.renew(), Renewal.lapsed);
      await Future<void>.delayed(Duration.zero);
      expect(lapses, [Renewal.lapsed]);
      expect(http.to('/auth/native/refresh'), hasLength(1));
    },
  );

  test('a password server renews by signing in again', () async {
    http.on(
      'POST',
      '/auth/password-login',
      (_) => FakeReply.json({'ok': true}),
    );
    final keeper = connect(
      const ServerSecrets(username: 'me', password: 'pw'),
    ).keeper;
    expect(await keeper.renew(), Renewal.renewed);
    expect(http.to('/auth/password-login').single.data, {
      'provider': 'basic',
      'username': 'me',
      'password': 'pw',
    });
  });

  test('a refused password is a lapse, no network is not', () async {
    http.on(
      'POST',
      '/auth/password-login',
      (_) => FakeReply.json({'detail': 'bad'}, status: 401),
    );
    final keeper = connect(
      const ServerSecrets(username: 'me', password: 'pw'),
    ).keeper;
    expect(await keeper.renew(), Renewal.lapsed);
    http.on(
      'POST',
      '/auth/password-login',
      (_) => FakeReply.json({'detail': 'down'}, status: 503),
    );
    expect(await keeper.renew(), Renewal.unavailable);
  });

  test('a server with neither has lapsed', () async {
    expect(await connect(ServerSecrets.none).keeper.renew(), Renewal.lapsed);
  });

  test('a 401 renews once and retries the request once', () async {
    http
      ..on(
        'GET',
        '/api/x',
        (_) => FakeReply.json({'detail': 'no'}, status: 401),
      )
      ..on('POST', '/auth/native/refresh', (_) => FakeReply.json(wire('2')));
    final connection = connect(access.withTokens(tokens('1')));
    final result = await connection.client.get('/api/x');

    expect(result.failureOrNull?.kind, FailureKind.unauthorized);
    expect(http.to('/auth/native/refresh'), hasLength(1));
    final attempts = http.to('/api/x');
    expect(attempts, hasLength(2));
    expect(attempts.first.headers['Authorization'], 'Bearer at1');
    expect(attempts.last.headers['Authorization'], 'Bearer at2');
  });

  test('a 401 that renews and then succeeds returns the answer', () async {
    var calls = 0;
    http
      ..on(
        'GET',
        '/api/x',
        (_) => calls++ == 0
            ? FakeReply.json({'detail': 'no'}, status: 401)
            : FakeReply.json({'ok': true}),
      )
      ..on('POST', '/auth/native/refresh', (_) => FakeReply.json(wire('2')));
    final result = await connect(
      access.withTokens(tokens('1')),
    ).client.get('/api/x');
    expect(result.valueOrNull?['ok'].boolOrNull, isTrue);
  });

  test('the refresh call carries no Bearer', () async {
    http.on('POST', '/auth/native/refresh', (_) => FakeReply.json(wire('2')));
    final keeper = connect(
      access.withTokens(tokens('1', life: const Duration(seconds: 5))),
    ).keeper;
    await keeper.bearer();
    final refresh = http.to('/auth/native/refresh').single;
    expect(refresh.headers.containsKey('Authorization'), isFalse);
  });

  test('Access headers and Bearer travel together over https', () async {
    http.on('GET', '/api/x', (_) => FakeReply.json({'ok': true}));
    await connect(access.withTokens(tokens('1'))).client.get('/api/x');
    final headers = http.to('/api/x').single.headers;
    expect(headers['Authorization'], 'Bearer at1');
    expect(headers['CF-Access-Client-Id'], 'id.access');
    expect(headers['CF-Access-Client-Secret'], 'shh');
  });

  group('ticket', () {
    test(
      'a token server whose ticket is refused renews through the request',
      () async {
        var renewed = false;
        http
          ..on(
            'POST',
            '/api/auth/ws-ticket',
            (r) => r.headers['Authorization'] == 'Bearer at2'
                ? FakeReply.json({'ticket': 't1'})
                : FakeReply.json({'detail': 'no'}, status: 401),
          )
          ..on('POST', '/auth/native/refresh', (_) {
            renewed = true;
            return FakeReply.json(wire('2'));
          });
        final ticket = await connect(access.withTokens(tokens('1'))).ticket();
        expect(renewed, isTrue);
        expect(ticket.valueOrNull, 't1');
        expect(http.to('/auth/native/refresh'), hasLength(1));
      },
    );

    test('a lapsed token server is asked to sign in again', () async {
      http
        ..on(
          'POST',
          '/api/auth/ws-ticket',
          (_) => FakeReply.json({'detail': 'no'}, status: 401),
        )
        ..on(
          'POST',
          '/auth/native/refresh',
          (_) => FakeReply.json({'error': 'session_expired'}, status: 401),
        );
      final ticket = await connect(access.withTokens(tokens('1'))).ticket();
      expect(ticket.failureOrNull?.kind, FailureKind.unauthorized);
      expect(ticket.failureOrNull?.message, 'Sign in again.');
      expect(http.to('/auth/native/refresh'), hasLength(1));
    });

    test('a password server signs in again and mints once more', () async {
      var signedIn = false;
      http
        ..on('POST', '/auth/password-login', (_) {
          signedIn = true;
          return FakeReply.json({'ok': true});
        })
        ..on(
          'POST',
          '/api/auth/ws-ticket',
          (_) => signedIn
              ? FakeReply.json({'ticket': 't2'})
              : FakeReply.json({'detail': 'no'}, status: 401),
        );
      final ticket = await connect(
        const ServerSecrets(username: 'me', password: 'pw'),
      ).ticket();
      expect(ticket.valueOrNull, 't2');
    });

    test('an unavailable renewal returns the original failure', () async {
      http
        ..on(
          'POST',
          '/api/auth/ws-ticket',
          (_) => FakeReply.json({'detail': 'Not authenticated'}, status: 401),
        )
        ..on(
          'POST',
          '/auth/password-login',
          (_) => FakeReply.json({'detail': 'down'}, status: 503),
        );
      final ticket = await connect(
        const ServerSecrets(username: 'me', password: 'pw'),
      ).ticket();
      expect(ticket.failureOrNull?.message, 'Not authenticated');
    });
  });
}

final class _Offline implements Exception {
  const _Offline();
}

/// Records what was written and what the keeper was using at that moment.
final class _WatchingStore implements CredentialStore {
  _WatchingStore(this._inUse);

  final ServerSecrets Function() _inUse;
  ServerSecrets? written;
  ServerSecrets? inUseAtWrite;

  @override
  Future<Result<ServerSecrets>> read(String serverId) async =>
      Ok(written ?? ServerSecrets.none);

  @override
  Future<Result<void>> write(String serverId, ServerSecrets secrets) async {
    inUseAtWrite = _inUse();
    written = secrets;
    return const Ok(null);
  }

  @override
  Future<void> delete(String serverId) async {}

  @override
  Future<void> deleteAll() async {}
}
