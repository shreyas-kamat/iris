/// Signing out asks first, then removes the server and its saved sign-in.
library;

import 'package:drift/native.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/app/preferences.dart';
import 'package:iris/app/providers.dart';
import 'package:iris/data/db/database.dart';
import 'package:iris/data/net/credentials.dart';
import 'package:iris/data/net/server_config.dart';
import 'package:iris/data/repositories/server_repository.dart';
import 'package:iris/features/servers/sign_out.dart';

import '../support/fakes.dart';
import '../support/harness.dart';

void main() {
  const server = ServerConfig(
    id: 'srv',
    baseUrl: 'https://h.example',
    label: 'Home',
  );

  testWidgets('cancel keeps the server, confirming removes it', (tester) async {
    final db = IrisDatabase(NativeDatabase.memory());
    final credentials = FakeCredentialStore();
    final repository = ServerRepository(database: db, credentials: credentials);
    await db
        .into(db.servers)
        .insert(
          ServersCompanion.insert(
            id: server.id,
            baseUrl: server.baseUrl,
            label: server.label,
          ),
        );
    await credentials.write(server.id, const ServerSecrets(password: 'p'));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          serverRepositoryProvider.overrideWithValue(repository),
          initialPreferencesProvider.overrideWithValue(const {}),
        ],
        child: themed(
          Builder(
            builder: (context) => GestureDetector(
              onTap: () => confirmSignOut(context, server),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tap('open');
    await tap('Cancel');
    expect(await repository.listServers(), hasLength(1));

    await tap('open');
    await tap('Sign out');
    expect(await repository.listServers(), isEmpty);
    expect((await credentials.read(server.id)).valueOrNull?.password, isNull);

    repository.dispose();
    await db.close();
  });
}
