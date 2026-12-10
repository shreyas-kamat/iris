/// The app keeps the home-screen widget's snapshot current for the active server, clears it when there is none, and
/// leaves it alone in the demo.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/app/preferences.dart';
import 'package:iris/app/providers.dart';
import 'package:iris/app/usage.dart';
import 'package:iris/app/usage_widget_host.dart';
import 'package:iris/data/chat/chat_models.dart';
import 'package:iris/data/prefs/preferences_store.dart';
import 'package:iris/data/usage/widget_snapshot.dart';
import 'package:iris/demo/demo_mode.dart';

final _now = DateTime(2026, 12, 10, 14);

final class _FakeSink implements WidgetSink {
  final writes = <WidgetSnapshot?>[];

  @override
  Future<void> write(WidgetSnapshot? snapshot) async => writes.add(snapshot);
}

/// The rows the home strip would show, set by the test. An [AsyncNotifier], so a loading state keeps the rows before it
/// as the real provider's refresh does.
final _rows = AsyncNotifierProvider<_Rows, List<UsageRow>>(_Rows.new);

class _Rows extends AsyncNotifier<List<UsageRow>> {
  @override
  Future<List<UsageRow>> build() => Completer<List<UsageRow>>().future;

  void set(AsyncValue<List<UsageRow>> value) => state = value;
}

UsageRow _row(String slug, String name, double percent) => UsageRow(
  slug: slug,
  name: name,
  usage: ProviderUsage(
    windows: [UsageWindow(label: 'Week', usedPercent: percent)],
  ),
);

void main() {
  late _FakeSink sink;
  late List<WidgetRefreshConfig?> configs;
  late DateTime now;

  setUp(() {
    sink = _FakeSink();
    configs = [];
    now = _now;
  });

  ProviderContainer container({bool demo = false}) {
    final c = ProviderContainer(
      overrides: [
        preferencesStoreProvider.overrideWithValue(MemoryPreferencesStore()),
        demoModeProvider.overrideWithValue(demo),
        clockProvider.overrideWithValue(() => now),
        providerUsageProvider.overrideWith((ref) => ref.watch(_rows)),
        usageReportProvider.overrideWith((ref) async => null),
        widgetSinkProvider.overrideWithValue(sink),
        widgetConfigSaverProvider.overrideWithValue(
          (config) async => configs.add(config),
        ),
      ],
    );
    addTearDown(c.dispose);
    // Listened, as the app shell watches it: an unlistened provider is paused and hears nothing.
    c.listen(usageWidgetHostProvider, (_, _) {});
    return c;
  }

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('writes after usage arrives', () async {
    final c = container();
    c.read(activeServerIdProvider.notifier).select('s1');
    await settle();
    final before = sink.writes.whereType<WidgetSnapshot>();
    expect(before, isEmpty);

    c.read(_rows.notifier).set(AsyncData([_row('openai-codex', 'Codex', 40)]));
    await settle();
    final snapshot = sink.writes.last!;
    expect(snapshot.entries.single.name, 'Codex');
    expect(snapshot.asOfMs, _now.millisecondsSinceEpoch);

    // The same numbers again are not written twice.
    final count = sink.writes.length;
    c.read(_rows.notifier).set(AsyncData([_row('openai-codex', 'Codex', 40)]));
    await settle();
    expect(sink.writes.length, count);
  });

  test('the same numbers later move the stamp on', () async {
    final c = container();
    c.read(activeServerIdProvider.notifier).select('s1');
    c.read(_rows.notifier).set(AsyncData([_row('openai-codex', 'Codex', 40)]));
    await settle();
    final count = sink.writes.length;

    // Confirmed again ten minutes later: the widget must not age towards its stale colour while Iris has fresh numbers.
    now = _now.add(const Duration(minutes: 10));
    c.read(_rows.notifier).set(AsyncData([_row('openai-codex', 'Codex', 40)]));
    await settle();
    expect(sink.writes.length, count + 1);
    expect(sink.writes.last!.asOfMs, now.millisecondsSinceEpoch);
  });

  test(
    'switching server rewrites the snapshot and removing it clears it',
    () async {
      final c = container();
      c.read(activeServerIdProvider.notifier).select('s1');
      c
          .read(_rows.notifier)
          .set(AsyncData([_row('openai-codex', 'Codex', 40)]));
      await settle();
      expect(sink.writes.last?.entries.single.name, 'Codex');

      // Another server: its numbers are not known yet, so the widget empties at once rather than keep s1's.
      c.read(activeServerIdProvider.notifier).select('s2');
      await settle();
      expect(sink.writes.last, isNull);
      expect(configs.last, isNull);

      // A refresh still in flight (the old rows kept while loading) writes nothing.
      c.read(_rows.notifier).set(const AsyncLoading());
      expect(c.read(_rows).value, isNotEmpty);
      await settle();
      expect(sink.writes.last, isNull);

      c
          .read(_rows.notifier)
          .set(AsyncData([_row('anthropic', 'Anthropic', 70)]));
      await settle();
      expect(sink.writes.last?.entries.single.name, 'Anthropic');
      expect(configs.last?.serverId, 's2');

      c.read(activeServerIdProvider.notifier).select(null);
      await settle();
      expect(sink.writes.last, isNull);
      expect(configs.last, isNull);
    },
  );

  test('demo mode writes nothing', () async {
    final c = container(demo: true);
    c.read(activeServerIdProvider.notifier).select('s1');
    c.read(_rows.notifier).set(AsyncData([_row('openai-codex', 'Codex', 40)]));
    await settle();
    c.read(activeServerIdProvider.notifier).select(null);
    await settle();
    expect(sink.writes, isEmpty);
    expect(configs, isEmpty);
  });

  test('saves the refresh config with resolved slugs', () async {
    final c = container();
    c.read(activeServerIdProvider.notifier).select('s1');
    c.read(activeProfileProvider.notifier).select('ananta');
    c
        .read(_rows.notifier)
        .set(
          AsyncData([
            _row('openai-codex', 'Codex', 40),
            _row('anthropic', 'Anthropic', 70),
            _row('gemini', 'Gemini', 5),
          ]),
        );
    await settle();
    expect(
      configs.last,
      const WidgetRefreshConfig(
        serverId: 's1',
        profile: 'ananta',
        slugs: ['openai-codex', 'anthropic'],
      ),
    );
    expect(sink.writes.last?.entries.length, 2);
  });
}
