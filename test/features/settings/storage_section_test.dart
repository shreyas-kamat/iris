/// Settings → Storage: what the phone keeps, when it last synced, and the two
/// things a person can do about it.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/app/offline_providers.dart';
import 'package:iris/app/providers.dart';
import 'package:iris/core/json.dart';
import 'package:iris/core/result.dart';
import 'package:iris/data/chat/chat_models.dart';
import 'package:iris/data/db/database.dart';
import 'package:iris/data/net/server_config.dart';
import 'package:iris/data/offline/file_store.dart';
import 'package:iris/data/offline/history_sync.dart';
import 'package:iris/data/offline/offline_store.dart';
import 'package:iris/data/offline/sync_engine.dart';
import 'package:iris/demo/demo_mode.dart';
import 'package:iris/features/settings/storage_section.dart';

import '../../support/harness.dart';

const _server = ServerConfig(id: 's', baseUrl: 'https://h.example', label: 'H');
const _chat = ChatKey('s', 'default', 'a');

/// A server with no chats that counts how often it is asked.
final class _EmptyServer implements SyncSource, HistoryRowsSource {
  int lists = 0;

  @override
  Future<Result<List<AgentProfile>>> profiles() async =>
      const Ok([AgentProfile(name: 'default', isDefault: true)]);

  @override
  Future<Result<SessionRows>> sessionRows(
    int offset, {
    required bool archived,
  }) async {
    lists++;
    return const Ok(SessionRows([], 0));
  }

  @override
  Future<Result<int>> messageCount(String storedId) async => const Ok(0);

  @override
  Future<Result<HistoryRows>> rowsFrom(
    String storedId, {
    required int start,
    required int count,
  }) async => const Ok(HistoryRows([], 0));
}

void main() {
  late IrisDatabase db;
  late OfflineStore store;
  late Directory root;
  late FileStore files;
  late _EmptyServer server;
  late Stream<SyncProgress?> status;

  setUp(() async {
    db = IrisDatabase(NativeDatabase.memory());
    store = OfflineStore(db);
    await db
        .into(db.servers)
        .insert(
          ServersCompanion.insert(id: 's', baseUrl: 'https://h', label: 'H'),
        );
    root = await Directory.systemTemp.createTemp('iris-storage-');
    files = FileStore(db, root);
    server = _EmptyServer();
    status = Stream.value(
      SyncProgress(
        0,
        0,
        DateTime.now().subtract(const Duration(hours: 2)),
        running: false,
      ),
    );
  });

  tearDown(() async {
    await db.close();
    await root.delete(recursive: true);
  });

  Future<void> show(WidgetTester tester, {bool demo = false}) async {
    await tester.runAsync(() async {
      await files.write('web:u', '', Uint8List(3 * 1024 * 1024));
      await store.appendRows(_chat, 0, [
        Json.of({'id': 1, 'role': 'user', 'content': 'hi'}),
      ]);
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          fileStoreProvider.overrideWithValue(files),
          demoModeProvider.overrideWithValue(demo),
          activeServerProvider.overrideWithValue(_server),
          syncStatusProvider.overrideWith((ref) => status),
          activeSyncProvider.overrideWith(
            (ref) => SyncEngine(
              sourceFor: (_) => server,
              historyFor: (profile) => ChatHistorySync(
                store,
                server,
                serverId: 's',
                profile: profile,
              ),
              store: store,
              serverId: 's',
              turnRunning: () => false,
              pause: Duration.zero,
            ),
          ),
        ],
        child: themed(
          const SingleChildScrollView(child: StorageSettingsSection()),
        ),
      ),
    );
    // Real file and database work: let it finish, then draw.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
  }

  testWidgets('shows sizes, last synced and both buttons', (tester) async {
    await show(tester);

    expect(find.text('Storage'.toUpperCase()), findsWidgets);
    expect(find.text('Saved chats'), findsOneWidget);
    expect(find.text('3.0 MB of 500 MB'), findsOneWidget);
    expect(find.text('2h ago'), findsOneWidget);
    expect(find.text('Sync now'), findsOneWidget);
    expect(find.text('Clear saved files'), findsOneWidget);
  });

  testWidgets('a pass in progress shows how far it is', (tester) async {
    status = Stream.value(const SyncProgress(12, 140, null));
    await show(tester);

    expect(find.text('Syncing 12 of 140'), findsOneWidget);
  });

  testWidgets('Sync now starts a pass', (tester) async {
    await show(tester);

    await tester.tap(find.text('Sync now'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );

    expect(server.lists, greaterThan(0));
  });

  testWidgets('Clear saved files asks first and keeps history', (tester) async {
    await show(tester);

    await tester.tap(find.text('Clear saved files'));
    await tester.pumpAndSettle();
    expect(find.text('Clear saved files?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(await tester.runAsync(files.totalBytes), 3 * 1024 * 1024);

    await tester.tap(find.text('Clear saved files'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear'));
    // The sheet closes, the files go, then the size is read again.
    for (var i = 0; i < 3; i++) {
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
    }
    await tester.pump();

    expect(await tester.runAsync(files.totalBytes), 0);
    expect(await tester.runAsync(() => store.rowCount(_chat)), 1);
    expect(find.text('0 B of 500 MB'), findsOneWidget);
  });

  testWidgets('hidden in the demo', (tester) async {
    await show(tester, demo: true);

    expect(find.text('Saved chats'), findsNothing);
    expect(find.text('Sync now'), findsNothing);
  });
}
