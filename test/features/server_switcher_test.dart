/// The server list offers "Sign in" only where it can work.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/app/providers.dart';
import 'package:iris/data/net/server_config.dart';
import 'package:iris/data/repositories/server_repository.dart';
import 'package:iris/design/theme/iris_theme.dart';
import 'package:iris/design/tokens/palette.dart';
import 'package:iris/features/servers/server_switcher.dart';

void main() {
  const browserServer = ServerConfig(
    id: 'b',
    baseUrl: 'https://b.example',
    label: 'Browser',
    browserProvider: 'nous',
  );
  const passwordServer = ServerConfig(
    id: 'p',
    baseUrl: 'https://p.example',
    label: 'Password',
  );

  Future<void> open(
    WidgetTester tester, {
    required String active,
    required ServerHealth health,
  }) async {
    final theme = IrisThemeData(skin: IrisSkin.aperture, isDark: true);
    const servers = [browserServer, passwordServer];
    final config = servers.firstWhere((s) => s.id == active);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          serversProvider.overrideWith((ref) => Stream.value(servers)),
          activeServerIdProvider.overrideWith(() => _Active(active)),
          activeServerStateProvider.overrideWithValue(
            AsyncData(ServerState(config: config, health: health)),
          ),
        ],
        child: MediaQuery(
          data: const MediaQueryData(
            size: Size(390, 844),
            disableAnimations: true,
          ),
          child: MaterialApp(
            theme: theme.materialTheme,
            // The sheet is a route above `home`, so the theme wraps the app.
            builder: (context, child) => IrisTheme(data: theme, child: child!),
            home: Material(
              type: MaterialType.transparency,
              child: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showServerSwitcher(context),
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
  }

  testWidgets('a lapsed browser server shows Sign in', (tester) async {
    await open(tester, active: 'b', health: ServerHealth.unauthorized);
    expect(find.text('Sign in'), findsOneWidget);
  });

  testWidgets('a lapsed password server has no Sign in', (tester) async {
    await open(tester, active: 'p', health: ServerHealth.unauthorized);
    expect(find.text('Sign in'), findsNothing);
  });

  testWidgets('a healthy browser server has no Sign in', (tester) async {
    await open(tester, active: 'b', health: ServerHealth.online);
    expect(find.text('Sign in'), findsNothing);
  });
}

class _Active extends ActiveServerId {
  _Active(this._id);

  final String _id;

  @override
  String? build() => _id;
}
