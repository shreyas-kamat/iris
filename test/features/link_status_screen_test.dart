/// The Phase 1 home tells the truth about the link.
library;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/app/providers.dart';
import 'package:iris/core/failure.dart';
import 'package:iris/data/db/database.dart';
import 'package:iris/data/net/browser_sign_in.dart';
import 'package:iris/data/net/capabilities.dart';
import 'package:iris/data/net/server_config.dart';
import 'package:iris/data/net/server_connection.dart';
import 'package:iris/data/repositories/server_repository.dart';
import 'package:iris/data/rpc/dashboard_session.dart';
import 'package:iris/design/theme/iris_theme.dart';
import 'package:iris/design/tokens/palette.dart';
import 'package:iris/features/home/link_status_screen.dart';

import '../support/fake_browser.dart';
import '../support/fake_http.dart';
import '../support/fakes.dart';

void main() {
  Widget harness(
    LinkState link, {
    ServerCapabilities? capabilities,
    ServerConfig server = const ServerConfig(
      id: 's',
      baseUrl: 'https://h.example',
      label: 'Home',
    ),
    ServerRepository? repository,
    BrowserSignIn? browser,
  }) {
    final theme = IrisThemeData(skin: IrisSkin.aperture, isDark: true);
    return ProviderScope(
      overrides: [
        activeServerProvider.overrideWithValue(server),
        if (repository != null)
          serverRepositoryProvider.overrideWithValue(repository),
        if (browser != null) browserSignInProvider.overrideWithValue(browser),
        activeLinkProvider.overrideWith((ref) => Stream.value(link)),
        activeCapabilitiesProvider.overrideWith(
          (ref) =>
              Stream.value(capabilities ?? const ServerCapabilities.unknown()),
        ),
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
            child: IrisTheme(data: theme, child: const LinkStatusScreen()),
          ),
        ),
      ),
    );
  }

  testWidgets('live shows connected and the version', (tester) async {
    await tester.pumpWidget(
      harness(
        const LinkState(LinkPhase.live),
        capabilities: ServerCapabilities(
          available: const {ServerCapability.profiles},
          probedAt: DateTime(2026),
          serverVersion: '0.9.1',
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Connected'), findsOneWidget);
    expect(find.textContaining('0.9.1'), findsOneWidget);
    // IrisChip renders its label through IrisLabel, which is upper-cased.
    expect(find.text('Profiles'), findsOneWidget);
  });

  testWidgets('an access gate is named', (tester) async {
    await tester.pumpWidget(
      harness(
        const LinkState(
          LinkPhase.blocked,
          failure: IrisFailure(FailureKind.accessGate),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Blocked by Cloudflare Access'), findsOneWidget);
    expect(find.text('Try again now'), findsOneWidget);
  });

  const lapsed = LinkState(LinkPhase.needsSignIn);

  testWidgets('a lapsed browser server shows Sign in, which reauthorizes', (
    tester,
  ) async {
    final db = IrisDatabase(NativeDatabase.memory());
    final http = FakeHttp();
    final repository = ServerRepository(
      database: db,
      credentials: FakeCredentialStore(),
      connect: (config, {required secrets}) =>
          ServerConnection.create(config, secrets: secrets, adapter: http),
    );
    addTearDown(() async {
      repository.dispose();
      await db.close();
    });
    final browser = FakeBrowser((_, _) async => BrowserOutcome.dismissed);
    await tester.pumpWidget(
      harness(
        lapsed,
        server: const ServerConfig(
          id: 's',
          baseUrl: 'https://h.example',
          label: 'Home',
          browserProvider: 'nous',
        ),
        repository: repository,
        browser: BrowserSignIn(
          browser: browser,
          lateCallbackWait: Duration.zero,
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Sign-in needed'), findsOneWidget);
    expect(
      find.text('Your sign-in to Home has ended. Sign in again to reconnect.'),
      findsOneWidget,
    );
    expect(find.text('Try again now'), findsNothing);

    await tester.runAsync(() async {
      await tester.tap(find.text('Sign in'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();

    expect(browser.opened.single.path, '/auth/native/authorize');
    expect(browser.opened.single.queryParameters['provider'], 'nous');
    expect(
      find.text('Sign-in was cancelled.'),
      findsOneWidget,
      reason: 'a sign-in that does not finish says why',
    );
  });

  testWidgets("a lapsed password server keeps today's text", (tester) async {
    await tester.pumpWidget(harness(lapsed));
    await tester.pump();

    expect(
      find.textContaining('Remove this server and add it again'),
      findsOneWidget,
    );
    expect(find.text('Try again now'), findsOneWidget);
    expect(find.text('Sign in'), findsNothing);
  });
}
