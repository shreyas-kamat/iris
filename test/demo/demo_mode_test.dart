/// The demo replaces the active server, link and chat, and nothing else.
library;

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/app/offline_providers.dart';
import 'package:iris/app/preferences.dart';
import 'package:iris/app/providers.dart';
import 'package:iris/data/db/database.dart';
import 'package:iris/data/prefs/preferences_store.dart';
import 'package:iris/data/rpc/dashboard_session.dart';
import 'package:iris/demo/demo_chat_backend.dart';
import 'package:iris/demo/demo_mode.dart';

import '../support/fakes.dart';

void main() {
  late IrisDatabase db;
  late ProviderContainer container;

  setUp(() {
    db = IrisDatabase(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        credentialStoreProvider.overrideWithValue(FakeCredentialStore()),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await db.close();
  });

  test('off by default: no server, an idle link, no chat', () async {
    final link = container.listen(activeLinkProvider, (_, _) {});
    addTearDown(link.close);
    final chat = container.listen(activeChatProvider, (_, _) {});
    addTearDown(chat.close);
    expect(container.read(demoModeProvider), isFalse);
    expect(container.read(activeServerProvider), isNull);
    expect(
      (await container.read(activeLinkProvider.future)).phase,
      LinkPhase.idle,
    );
    expect(await container.read(activeChatProvider.future), isNull);
  });

  test(
    'on: the demo server, a live link, a demo chat and no session',
    () async {
      container.read(demoSessionProvider.notifier).enter();
      final link = container.listen(activeLinkProvider, (_, _) {});
      addTearDown(link.close);
      final chat = container.listen(activeChatProvider, (_, _) {});
      addTearDown(chat.close);
      final session = container.listen(activeSessionProvider, (_, _) {});
      addTearDown(session.close);

      expect(container.read(demoModeProvider), isTrue);
      expect(container.read(activeServerProvider), demoServer);
      expect(
        (await container.read(activeLinkProvider.future)).phase,
        LinkPhase.live,
      );
      expect(
        await container.read(activeChatProvider.future),
        isA<DemoChatBackend>(),
      );
      expect(await container.read(activeSessionProvider.future), isNull);
    },
  );

  test('leaving puts everything back', () async {
    final notifier = container.read(demoSessionProvider.notifier)..enter();
    final chat = container.listen(activeChatProvider, (_, _) {});
    addTearDown(chat.close);
    await container.read(activeChatProvider.future);
    notifier.leave();
    expect(container.read(demoModeProvider), isFalse);
    expect(container.read(activeServerProvider), isNull);
    expect(await container.read(activeChatProvider.future), isNull);
  });

  test('choices made in the demo are never written to the store', () async {
    final store = MemoryPreferencesStore();
    final scoped = ProviderContainer(
      overrides: [preferencesStoreProvider.overrideWithValue(store)],
    );
    addTearDown(scoped.dispose);
    final prefs = scoped.read(preferencesProvider.notifier);
    prefs.set(demoServer.id, PreferenceKeys.profile, 'homelab');
    prefs.set('real-server', PreferenceKeys.profile, 'ananta');
    await Future<void>.delayed(Duration.zero);
    // Kept in memory for the session, but nothing reaches the store.
    expect(prefs.get(demoServer.id, PreferenceKeys.profile), 'homelab');
    expect(store.values.keys.map((key) => key.$1), ['real-server']);
  });

  test('demo mode writes nothing to the offline tables', () async {
    container.read(demoSessionProvider.notifier).enter();
    for (final provider in [
      activeChatProvider,
      activeOutboxProvider,
      activeSyncProvider,
      offlineLineProvider,
    ]) {
      container.listen(provider, (_, _) {});
    }
    final chat = (await container.read(activeChatProvider.future))!;
    final page = (await chat.conversations(0)).valueOrNull!;
    await chat.history(page.items.first.id);
    expect(await container.read(activeOutboxProvider.future), isNull);
    expect(await container.read(activeSyncProvider.future), isNull);
    expect(await container.read(offlineLineProvider.future), isNull);

    expect(await db.select(db.cachedMessages).get(), isEmpty);
    expect(await db.select(db.cachedSessions).get(), isEmpty);
    expect(await db.select(db.cachedDocuments).get(), isEmpty);
    expect(await db.select(db.outbox).get(), isEmpty);
    expect(await db.select(db.offlineMarkers).get(), isEmpty);
    expect(await db.select(db.cachedFiles).get(), isEmpty);
  });
}
