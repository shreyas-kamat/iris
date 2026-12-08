/// When the app says it is offline, and what age it puts on the saved copy.
library;

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/app/offline_providers.dart';
import 'package:iris/app/providers.dart';
import 'package:iris/core/json.dart';
import 'package:iris/data/db/database.dart';
import 'package:iris/data/net/server_config.dart';
import 'package:iris/data/offline/offline_store.dart';
import 'package:iris/data/rpc/dashboard_session.dart';
import 'package:iris/demo/demo_mode.dart';

const _server = ServerConfig(id: 's', baseUrl: 'https://h.example', label: 'H');
final _now = DateTime.utc(2026, 12, 7, 12);

void main() {
  late IrisDatabase db;

  setUp(() async {
    db = IrisDatabase(NativeDatabase.memory());
    await db
        .into(db.servers)
        .insert(
          ServersCompanion.insert(id: 's', baseUrl: 'https://h', label: 'H'),
        );
  });
  tearDown(() => db.close());

  ProviderContainer containerOf({
    LinkPhase phase = LinkPhase.retrying,
    bool demo = false,
  }) {
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        demoModeProvider.overrideWithValue(demo),
        activeServerProvider.overrideWithValue(_server),
        clockProvider.overrideWithValue(() => _now),
        activeLinkProvider.overrideWith(
          (ref) => Stream.value(LinkState(phase)),
        ),
      ],
    );
    addTearDown(container.dispose);
    // Riverpod 3 pauses a provider nobody listens to.
    container.listen(activeLinkProvider, (_, _) {});
    container.listen(offlineLineProvider, (_, _) {});
    return container;
  }

  test('the text names the age, or says nothing was saved', () {
    expect(offlineLineText(null, _now), 'Offline · not saved yet');
    expect(
      offlineLineText(_now.subtract(const Duration(hours: 2)), _now),
      'Offline · saved 2h ago',
    );
  });

  test('online there is no line and the app is not offline', () async {
    final container = containerOf(phase: LinkPhase.live);
    await container.read(activeLinkProvider.future);
    expect(container.read(isOfflineProvider), isFalse);
    expect(await container.read(offlineLineProvider.future), isNull);
  });

  test('offline with nothing saved says so', () async {
    final container = containerOf();
    await container.read(activeLinkProvider.future);
    expect(container.read(isOfflineProvider), isTrue);
    expect(
      await container.read(offlineLineProvider.future),
      'Offline · not saved yet',
    );
  });

  test('offline names the age of the newest saved answer', () async {
    await OfflineStore(
      db,
      clock: () => _now.subtract(const Duration(minutes: 5)),
    ).putDoc('s', 'k', Json.of({}));
    final container = containerOf();
    await container.read(activeLinkProvider.future);
    expect(
      await container.read(offlineLineProvider.future),
      'Offline · saved 5m ago',
    );
  });

  test('the demo is never offline', () async {
    final container = containerOf(demo: true);
    await container.read(activeLinkProvider.future);
    expect(container.read(isOfflineProvider), isFalse);
    expect(await container.read(offlineLineProvider.future), isNull);
  });
}
