/// Finding out what a dashboard wants, signing in, and minting tickets.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:iris/core/failure.dart';
import 'package:iris/data/net/credentials.dart';
import 'package:iris/data/net/dashboard_auth.dart';
import 'package:iris/data/net/server_config.dart';
import 'package:iris/data/net/server_connection.dart';

import '../support/fake_http.dart';

void _providers(FakeHttp http, List<Map<String, Object?>> providers) => http.on(
  'GET',
  '/api/auth/providers',
  (_) => FakeReply.json({'providers': providers}),
);

/// What a Hermes with the native flow answers to a bare authorize request.
void _nativeFlow(FakeHttp http) => http.on(
  'GET',
  '/auth/native/authorize',
  (_) => FakeReply.json({
    'detail': 'code_challenge_method must be S256',
  }, status: 400),
);

void main() {
  late FakeHttp http;
  late ServerConnection connection;

  setUp(() {
    http = FakeHttp();
    connection = ServerConnection.create(
      const ServerConfig(id: 's', baseUrl: 'https://h.example', label: 'H'),
      adapter: http,
    );
  });

  tearDown(() => connection.close());

  group('probe', () {
    test('a password provider means a login is needed', () async {
      http
        ..on(
          'GET',
          '/api/auth/providers',
          (_) => FakeReply.json({
            'providers': [
              {'name': 'basic', 'supports_password': true},
            ],
          }),
        )
        ..on('GET', '/api/status', (_) => FakeReply.json({'version': '0.9.1'}));
      final probe = await connection.auth.probe();
      expect(probe.access, DashboardAccess.password);
      expect(probe.version, '0.9.1');
    });

    test('Cloudflare Access in front reads as an access gate', () async {
      http.on('GET', '/api/auth/providers', (_) => FakeReply.cloudflareLogin());
      expect(
        (await connection.auth.probe()).access,
        DashboardAccess.accessGate,
      );
    });

    test('a same-origin redirect means browser-only sign-in', () async {
      http.on(
        'GET',
        '/api/auth/providers',
        (_) => const FakeReply(302, headers: {'location': '/login'}),
      );
      expect(
        (await connection.auth.probe()).access,
        DashboardAccess.browserOnly,
      );
    });

    test('no providers means an open dashboard', () async {
      http.on(
        'GET',
        '/api/auth/providers',
        (_) => FakeReply.json({'providers': <Object>[]}),
      );
      expect((await connection.auth.probe()).access, DashboardAccess.open);
    });

    test('browser providers with the flow are browser', () async {
      _providers(http, [
        {
          'name': 'nous',
          'display_name': 'Nous Portal',
          'supports_password': false,
        },
      ]);
      _nativeFlow(http);
      final probe = await connection.auth.probe();
      expect(probe.access, DashboardAccess.browser);
      expect(probe.browserSignIn, isTrue);
      expect(probe.providers.single.name, 'nous');
      expect(probe.providers.single.takesPassword, isFalse);
    });

    test('browser providers on an old Hermes need an update', () async {
      _providers(http, [
        {
          'name': 'nous',
          'display_name': 'Nous Portal',
          'supports_password': false,
        },
      ]);
      final probe = await connection.auth.probe();
      expect(probe.access, DashboardAccess.browserNeedsUpdate);
      expect(probe.browserSignIn, isFalse);
    });

    test(
      'password plus a browser provider is password and lists both',
      () async {
        _providers(http, [
          {
            'name': 'basic',
            'display_name': 'Username & Password',
            'supports_password': true,
          },
          {
            'name': 'nous',
            'display_name': 'Nous Portal',
            'supports_password': false,
          },
        ]);
        _nativeFlow(http);
        final probe = await connection.auth.probe();
        expect(probe.access, DashboardAccess.password);
        expect(probe.browserSignIn, isTrue);
        expect(probe.providers.map((p) => p.name), ['basic', 'nous']);
        expect(probe.providers.map((p) => p.takesPassword), [true, false]);
      },
    );

    test('display names come from the provider list', () async {
      _providers(http, [
        {
          'name': 'nous',
          'display_name': 'Nous Portal',
          'supports_password': false,
        },
        {'name': 'okta', 'supports_password': false},
      ]);
      _nativeFlow(http);
      final probe = await connection.auth.probe();
      expect(probe.providers.map((p) => p.displayName), [
        'Nous Portal',
        'okta',
      ]);
    });

    test('a redirect is still browserOnly with no providers', () async {
      http.on(
        'GET',
        '/api/auth/providers',
        (_) => const FakeReply(302, headers: {'location': '/login'}),
      );
      final probe = await connection.auth.probe();
      expect(probe.access, DashboardAccess.browserOnly);
      expect(probe.providers, isEmpty);
      expect(probe.browserSignIn, isFalse);
    });

    test('an HTML page is not a dashboard', () async {
      http.on(
        'GET',
        '/api/auth/providers',
        (_) => FakeReply.html('<html>router admin</html>'),
      );
      expect((await connection.auth.probe()).access, DashboardAccess.notHermes);
    });

    test('an older dashboard without auth routes is open', () async {
      http.on('GET', '/api/status', (_) => FakeReply.json({'version': '0.7'}));
      final probe = await connection.auth.probe();
      expect(probe.access, DashboardAccess.open);
      expect(probe.version, '0.7');
    });

    test('a host answering 404 everywhere is not a dashboard', () async {
      final probe = await connection.auth.probe();
      expect(probe.access, DashboardAccess.notHermes);
    });
  });

  group('supportsBrowserSignIn', () {
    test('a 400 from the authorize route means the flow exists', () async {
      _nativeFlow(http);
      expect(await connection.auth.supportsBrowserSignIn(), isTrue);
    });

    test('a missing route means it does not', () async {
      expect(await connection.auth.supportsBrowserSignIn(), isFalse);
    });

    test('a server error or a redirect does not count', () async {
      http.on('GET', '/auth/native/authorize', (_) => const FakeReply(500));
      expect(await connection.auth.supportsBrowserSignIn(), isFalse);
    });
  });

  group('signIn', () {
    test('sends the basic provider with both fields', () async {
      http.on(
        'POST',
        '/auth/password-login',
        (_) => FakeReply.json({'ok': true}),
      );
      final result = await connection.auth.signIn(
        username: 'me',
        password: 'pw',
      );
      expect(result.isOk, isTrue);
      expect(http.requests.single.data, {
        'provider': 'basic',
        'username': 'me',
        'password': 'pw',
      });
    });

    test('a same-origin redirect after login is a success', () async {
      http.on(
        'POST',
        '/auth/password-login',
        (_) => const FakeReply(303, headers: {'location': '/'}),
      );
      expect(
        (await connection.auth.signIn(username: 'me', password: 'pw')).isOk,
        isTrue,
      );
    });

    test('a 401 is an unauthorized failure', () async {
      http.on(
        'POST',
        '/auth/password-login',
        (_) => FakeReply.json({'detail': 'Invalid credentials'}, status: 401),
      );
      final result = await connection.auth.signIn(
        username: 'me',
        password: 'no',
      );
      expect(result.failureOrNull?.kind, FailureKind.unauthorized);
    });

    test('the session cookie rides the ticket request', () async {
      http
        ..on(
          'POST',
          '/auth/password-login',
          (_) => FakeReply.json(
            {'ok': true},
            headers: {'set-cookie': 'hermes_session=abc; Path=/; HttpOnly'},
          ),
        )
        ..on(
          'POST',
          '/api/auth/ws-ticket',
          (_) => FakeReply.json({'ticket': 't1'}),
        );
      await connection.auth.signIn(username: 'me', password: 'pw');
      final ticket = await connection.auth.mintTicket();
      expect(ticket.valueOrNull, 't1');
      final cookie = http.to('/api/auth/ws-ticket').single.headers['cookie'];
      expect('$cookie', contains('hermes_session=abc'));
    });
  });

  group('mintTicket', () {
    test('an empty ticket is malformed', () async {
      http.on(
        'POST',
        '/api/auth/ws-ticket',
        (_) => FakeReply.json({'ticket': '  '}),
      );
      expect(
        (await connection.auth.mintTicket()).failureOrNull?.kind,
        FailureKind.malformed,
      );
    });

    test('a redirect to the login page means the session expired', () async {
      http.on(
        'POST',
        '/api/auth/ws-ticket',
        (_) => const FakeReply(302, headers: {'location': '/login'}),
      );
      expect(
        (await connection.auth.mintTicket()).failureOrNull?.kind,
        FailureKind.unauthorized,
      );
    });

    test('an access gate stays an access gate', () async {
      http.on(
        'POST',
        '/api/auth/ws-ticket',
        (_) => FakeReply.cloudflareLogin(),
      );
      expect(
        (await connection.auth.mintTicket()).failureOrNull?.kind,
        FailureKind.accessGate,
      );
    });
  });

  group('native tokens', () {
    Map<String, Object?> tokenBody({String access = 'at2'}) => {
      'access_token': access,
      'refresh_token': 'rt2',
      'token_type': 'Bearer',
      'expires_at': 1767225600,
      'provider': 'nous',
      'user_id': 'u1',
    };

    test('redeem posts code and verifier', () async {
      http.on('POST', '/auth/native/token', (_) => FakeReply.json(tokenBody()));
      final result = await connection.auth.redeem(code: 'gw', verifier: 'v');
      expect(result.valueOrNull?.accessToken, 'at2');
      final sent = http.to('/auth/native/token').single.data as Map;
      expect(sent, {'code': 'gw', 'code_verifier': 'v'});
    });

    test('redeem 400 is not accepted', () async {
      http.on(
        'POST',
        '/auth/native/token',
        (_) => FakeReply.json({'detail': 'invalid code'}, status: 400),
      );
      final result = await connection.auth.redeem(code: 'gw', verifier: 'v');
      expect(
        result.failureOrNull?.message,
        "The dashboard didn't accept the sign-in. Try again.",
      );
    });

    test('redeem without both tokens is malformed', () async {
      http.on(
        'POST',
        '/auth/native/token',
        (_) => FakeReply.json({'access_token': 'a'}),
      );
      final result = await connection.auth.redeem(code: 'gw', verifier: 'v');
      expect(result.failureOrNull?.kind, FailureKind.malformed);
    });

    final current = TokenSet(
      accessToken: 'at1',
      refreshToken: 'rt1',
      expiresAt: DateTime.utc(2026),
      provider: 'nous',
    );

    test('refresh returns the rotated set', () async {
      http.on(
        'POST',
        '/auth/native/refresh',
        (_) => FakeReply.json(tokenBody(access: 'at3')),
      );
      final result = await connection.auth.refresh(current);
      expect(result.valueOrNull?.accessToken, 'at3');
      expect(result.valueOrNull?.refreshToken, 'rt2');
      final sent = http.to('/auth/native/refresh').single.data as Map;
      expect(sent, {'refresh_token': 'rt1', 'provider': 'nous'});
    });

    test('refresh 401 session_expired is unauthorized', () async {
      http.on(
        'POST',
        '/auth/native/refresh',
        (_) => FakeReply.json({'error': 'session_expired'}, status: 401),
      );
      final result = await connection.auth.refresh(current);
      expect(result.failureOrNull?.kind, FailureKind.unauthorized);
    });

    test('refresh 503 is a server failure', () async {
      http.on(
        'POST',
        '/auth/native/refresh',
        (_) => FakeReply.json({'detail': 'try later'}, status: 503),
      );
      final result = await connection.auth.refresh(current);
      expect(result.failureOrNull?.kind, FailureKind.server);
    });
  });
}
