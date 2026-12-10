/// The connect flow asks for exactly what the dashboard wants.
library;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/app/providers.dart';
import 'package:iris/data/db/database.dart';
import 'package:iris/data/net/browser_sign_in.dart';
import 'package:iris/data/net/connection_mode.dart';
import 'package:iris/data/net/server_config.dart';
import 'package:iris/data/net/server_connection.dart';
import 'package:iris/data/repositories/server_repository.dart';
import 'package:iris/design/theme/iris_theme.dart';
import 'package:iris/design/tokens/palette.dart';
import 'package:iris/features/servers/connect_screen.dart';

import '../support/fake_browser.dart';
import '../support/fake_http.dart';
import '../support/fakes.dart';

void main() {
  late FakeHttp http;
  late IrisDatabase db;
  late ServerRepository repository;

  setUp(() {
    http = FakeHttp();
    db = IrisDatabase(NativeDatabase.memory());
    repository = ServerRepository(
      database: db,
      credentials: FakeCredentialStore(),
      connect: (config, {required secrets}) =>
          ServerConnection.create(config, secrets: secrets, adapter: http),
    );
  });

  tearDown(() async {
    repository.dispose();
    await db.close();
  });

  Widget harness({
    ConnectionMode mode = ConnectionMode.cloudflare,
    bool debugBrowserSignIn = false,
    BrowserSignIn? browser,
    ValueChanged<ServerConfig>? onConnected,
  }) {
    final theme = IrisThemeData(skin: IrisSkin.aperture, isDark: true);
    return ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        serverRepositoryProvider.overrideWithValue(repository),
        if (browser != null) browserSignInProvider.overrideWithValue(browser),
      ],
      child: MediaQuery(
        data: const MediaQueryData(
          size: Size(390, 844),
          disableAnimations: true,
        ),
        child: MaterialApp(
          theme: theme.materialTheme,
          home: Material(
            type: MaterialType.transparency,
            child: IrisTheme(
              data: theme,
              child: ConnectScreen(
                mode: mode,
                onConnected: onConnected,
                debugBrowserSignIn: debugBrowserSignIn,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> submitAddress(WidgetTester tester, String address) async {
    await tester.enterText(find.byType(EditableText).first, address);
    await tester.runAsync(() async {
      await tester.tap(find.text('Continue'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
  }

  void dashboard({
    required List<Map<String, Object?>> providers,
    bool nativeFlow = true,
  }) {
    http
      ..on(
        'GET',
        '/api/auth/providers',
        (_) => FakeReply.json({'providers': providers}),
      )
      ..on('GET', '/api/status', (_) => FakeReply.json({'version': '1.2'}));
    if (nativeFlow) {
      http.on(
        'GET',
        '/auth/native/authorize',
        (_) => FakeReply.json({'detail': 'S256 only'}, status: 400),
      );
    }
  }

  const basic = {
    'name': 'basic',
    'display_name': 'Username & Password',
    'supports_password': true,
  };
  const nous = {
    'name': 'nous',
    'display_name': 'Nous Portal',
    'supports_password': false,
  };
  const okta = {
    'name': 'okta',
    'display_name': 'Okta SSO',
    'supports_password': false,
  };

  group('browser sign-in', () {
    testWidgets('a browser-only dashboard shows one button per provider', (
      tester,
    ) async {
      dashboard(providers: [nous, okta]);
      await tester.pumpWidget(harness());
      await submitAddress(tester, 'https://h.example');

      expect(find.text('Sign in with Nous Portal'), findsOneWidget);
      expect(find.text('Sign in with Okta SSO'), findsOneWidget);
      expect(find.text('Username'), findsNothing);
    });

    testWidgets('password plus browser shows the form and the button', (
      tester,
    ) async {
      dashboard(providers: [basic, nous]);
      await tester.pumpWidget(harness());
      await submitAddress(tester, 'https://h.example');

      expect(find.text('Username'), findsOneWidget);
      expect(find.text('Password'), findsOneWidget);
      expect(find.text('Sign in with Nous Portal'), findsOneWidget);
    });

    testWidgets('an old Hermes shows the update note and no button', (
      tester,
    ) async {
      dashboard(providers: [nous], nativeFlow: false);
      await tester.pumpWidget(harness());
      await submitAddress(tester, 'https://h.example');

      expect(
        find.text(
          'This dashboard signs in through the browser, which needs a newer '
          'Hermes. Update Hermes and try again.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Sign in with'), findsNothing);
    });

    testWidgets(
      'the debug button appears only in debug builds for a password dashboard',
      (tester) async {
        dashboard(providers: [basic]);
        await tester.pumpWidget(harness());
        await submitAddress(tester, 'https://h.example');
        expect(find.text('Sign in in the browser (debug)'), findsNothing);

        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(harness(debugBrowserSignIn: true));
        await submitAddress(tester, 'https://h.example');
        expect(find.text('Sign in in the browser (debug)'), findsOneWidget);
      },
    );

    testWidgets('no debug button when the dashboard lacks the flow', (
      tester,
    ) async {
      dashboard(providers: [basic], nativeFlow: false);
      await tester.pumpWidget(harness(debugBrowserSignIn: true));
      await submitAddress(tester, 'https://h.example');

      expect(find.text('Sign in in the browser (debug)'), findsNothing);
    });

    testWidgets('a cancelled sign-in shows "Sign-in was cancelled."', (
      tester,
    ) async {
      dashboard(providers: [nous]);
      await tester.pumpWidget(
        harness(
          browser: BrowserSignIn(
            browser: FakeBrowser((_, _) async => BrowserOutcome.dismissed),
            lateCallbackWait: Duration.zero,
          ),
        ),
      );
      await submitAddress(tester, 'https://h.example');
      await tester.runAsync(() async {
        await tester.tap(find.text('Sign in with Nous Portal'));
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pump();

      expect(find.text('Sign-in was cancelled.'), findsOneWidget);
      expect(find.text('Sign in with Nous Portal'), findsOneWidget);
    });

    testWidgets('a finished sign-in saves the server and connects', (
      tester,
    ) async {
      dashboard(providers: [nous]);
      http
        ..on(
          'POST',
          '/auth/native/token',
          (_) => FakeReply.json({
            'access_token': 'at1',
            'refresh_token': 'rt1',
            'token_type': 'Bearer',
            'expires_at': DateTime.utc(2100).millisecondsSinceEpoch ~/ 1000,
            'provider': 'nous',
          }),
        )
        ..on(
          'POST',
          '/api/auth/ws-ticket',
          (_) => FakeReply.json({'ticket': 't1'}),
        );
      ServerConfig? connected;
      await tester.pumpWidget(
        harness(
          browser: BrowserSignIn(browser: FakeBrowser.returning()),
          onConnected: (config) => connected = config,
        ),
      );
      await submitAddress(tester, 'https://h.example');
      await tester.runAsync(() async {
        await tester.tap(find.text('Sign in with Nous Portal'));
        await Future<void>.delayed(const Duration(milliseconds: 500));
      });
      await tester.pump();

      expect(connected?.browserProvider, 'nous');
      expect(await repository.listServers(), hasLength(1));
    });
  });

  testWidgets('each mode shows its own example and help', (tester) async {
    await tester.pumpWidget(harness(mode: ConnectionMode.lan));
    expect(find.text('Same Wi-Fi'), findsOneWidget);
    expect(find.text('http://192.168.1.20:9119'), findsOneWidget);
    expect(find.textContaining('ip addr'), findsOneWidget);

    await tester.pumpWidget(harness(mode: ConnectionMode.tailscale));
    expect(find.text('http://100.101.102.103:9119'), findsOneWidget);
    expect(find.textContaining('Tailscale app'), findsOneWidget);
  });

  testWidgets(
    'a public address over plain http is refused before any request',
    (tester) async {
      await tester.pumpWidget(harness(mode: ConnectionMode.lan));
      await submitAddress(tester, 'http://hermes.example.com');
      expect(
        find.text('Use https for an address on the internet.'),
        findsOneWidget,
      );
      expect(http.requests, isEmpty);
    },
  );

  testWidgets('a bare LAN address goes out over http', (tester) async {
    await tester.pumpWidget(harness(mode: ConnectionMode.lan));
    await submitAddress(tester, '192.168.1.20:9119');
    expect(http.requests, isNotEmpty);
    expect(http.requests.first.uri.scheme, 'http');
    expect(http.requests.first.uri.host, '192.168.1.20');
  });

  testWidgets('Change goes back', (tester) async {
    final theme = IrisThemeData(skin: IrisSkin.aperture, isDark: true);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          serverRepositoryProvider.overrideWithValue(repository),
        ],
        child: MediaQuery(
          data: const MediaQueryData(
            size: Size(390, 844),
            disableAnimations: true,
          ),
          child: MaterialApp(
            theme: theme.materialTheme,
            builder: (context, navigator) => IrisTheme(
              data: theme,
              child: Material(
                type: MaterialType.transparency,
                child: navigator,
              ),
            ),
            home: Builder(
              builder: (context) => Center(
                child: TextButton(
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) =>
                          const ConnectScreen(mode: ConnectionMode.lan),
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(ConnectScreen), findsOneWidget);
    await tester.tap(find.text('Change'));
    await tester.pumpAndSettle();
    expect(find.byType(ConnectScreen), findsNothing);
  });

  testWidgets('an access-gated address asks for a service token', (
    tester,
  ) async {
    http.on('GET', '/api/auth/providers', (_) => FakeReply.cloudflareLogin());
    await tester.pumpWidget(harness());
    await submitAddress(tester, 'https://h.example');
    expect(find.text('Client ID'), findsOneWidget);
    expect(find.text('Client secret'), findsOneWidget);
    expect(find.textContaining('did not accept'), findsNothing);
  });

  testWidgets('a rejected token says so', (tester) async {
    http.on('GET', '/api/auth/providers', (_) => FakeReply.cloudflareLogin());
    await tester.pumpWidget(harness());
    await submitAddress(tester, 'https://h.example');
    await tester.enterText(find.byType(EditableText).at(1), 'id.access');
    await tester.enterText(find.byType(EditableText).at(2), 'wrong');
    // The default test view is 800x600, and the button sits below its edge
    // once the token fields are shown; scroll it into view before tapping.
    await tester.ensureVisible(find.text('Continue'));
    await tester.runAsync(() async {
      await tester.tap(find.text('Continue'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    expect(find.textContaining('did not accept'), findsOneWidget);
  });

  testWidgets('a password dashboard asks for a username and password', (
    tester,
  ) async {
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
    await tester.pumpWidget(harness());
    await submitAddress(tester, 'https://h.example');
    expect(find.text('Username'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.textContaining('0.9.1'), findsOneWidget);
  });

  testWidgets('a non-Hermes address explains the port', (tester) async {
    http.on('GET', '/api/auth/providers', (_) => FakeReply.html('<html/>'));
    await tester.pumpWidget(harness());
    await submitAddress(tester, 'https://h.example');
    // IrisLabel renders titles in capitals.
    expect(find.text('Not a Hermes dashboard'), findsOneWidget);
  });
}
