/// Keeps the home-screen widgets' snapshot in step with the home strip, for the active server only.
///
/// The snapshot is written whenever fresh numbers arrive (from the gateway's usage or the plugin's forecast). Another
/// server, or none, empties it at once: the widget never shows one server's numbers while Iris is on another. The demo
/// writes nothing. Alongside, the Android service is told whose usage to refresh while Iris is closed.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/logging.dart';
import '../data/push/android_push_task.dart';
import '../data/usage/usage_models.dart';
import '../data/usage/widget_snapshot.dart';
import '../demo/demo_mode.dart';
import 'providers.dart';
import 'usage.dart';

final widgetSinkProvider = Provider<WidgetSink>((ref) => HomeWidgetSink());

/// Stores the Android service's [WidgetRefreshConfig] (null removes it). Does nothing off Android.
final widgetConfigSaverProvider =
    Provider<Future<void> Function(WidgetRefreshConfig?)>((ref) {
      const log = IrisLog('usage.widget');
      return (config) async {
        if (defaultTargetPlatform != TargetPlatform.android) return;
        try {
          if (config == null) {
            await FlutterForegroundTask.removeData(key: PushTaskKeys.widget);
          } else {
            await FlutterForegroundTask.saveData(
              key: PushTaskKeys.widget,
              value: config.encode(),
            );
          }
        } on Object catch (error) {
          log.warn(
            'could not store the widget config',
            data: error.runtimeType,
          );
        }
      };
    });

/// Mounted by the app shell for its whole life.
final usageWidgetHostProvider = Provider<UsageWidgetHost>((ref) {
  final host = UsageWidgetHost(
    sink: ref.read(widgetSinkProvider),
    saveConfig: ref.read(widgetConfigSaverProvider),
  );
  void sync({bool fresh = false}) => host.update(
    demo: ref.read(demoModeProvider),
    serverId: ref.read(activeServerIdProvider),
    profile: ref.read(activeProfileProvider),
    rows: ref.read(providerUsageProvider),
    report: ref.read(usageReportProvider).value,
    now: ref.read(clockProvider)(),
    use24HourClock: PlatformDispatcher.instance.alwaysUse24HourFormat,
    fresh: fresh,
  );
  ref
    ..listen(demoModeProvider, (_, _) => sync())
    ..listen(activeServerIdProvider, (_, _) => sync())
    ..listen(activeProfileProvider, (_, _) => sync())
    ..listen(providerUsageProvider, (_, _) => sync(fresh: true))
    ..listen(usageReportProvider, (_, _) => sync(fresh: true));
  sync();
  return host;
});

/// What was last written, so the same numbers are not written twice and a change of server clears first.
final class UsageWidgetHost {
  UsageWidgetHost({required this.sink, required this.saveConfig});

  final WidgetSink sink;
  final Future<void> Function(WidgetRefreshConfig?) saveConfig;

  /// The server and profile the app is on (`<server>/<profile>`); null before the first is chosen and after the last
  /// is gone.
  String? _scope;

  /// Identical numbers are written again once the last write is this old, so the "as of" stamp follows what Iris has
  /// confirmed and never turns stale while the app keeps reading the same numbers.
  static const restamp = Duration(minutes: 5);

  /// What the widget shows apart from the stamp; null once cleared or before the first write.
  String? _shown;

  /// When [_shown] was last written.
  DateTime? _writtenAt;
  WidgetRefreshConfig? _config;

  /// Set when the server or profile changed: rows already on hand belong to the old one, so wait for new ones.
  bool _waiting = false;

  void update({
    required bool demo,
    required String? serverId,
    required String profile,
    required AsyncValue<List<UsageRow>> rows,
    required UsageReport? report,
    required DateTime now,
    bool use24HourClock = false,
    bool fresh = false,
  }) {
    if (demo) return;
    final scope = serverId == null ? null : '$serverId/$profile';
    if (scope != _scope) {
      // The server starts unset on every launch: only leaving a known one clears what the widget shows.
      if (_scope != null) _clear();
      _scope = scope;
      _waiting = true;
    }
    if (serverId == null) return;
    if (_waiting && !fresh) return;
    // A refresh in flight keeps the previous rows; wait for its answer.
    if (rows.isLoading || !rows.hasValue) return;
    final list = rows.value!;
    if (list.isEmpty) return;
    _waiting = false;
    final snapshot = buildSnapshot(
      rows: list,
      report: report,
      asOf: now,
      now: now,
      use24HourClock: use24HourClock,
    );
    // The stamp moves every time; compare what the widget would show apart from it, and restamp now and then.
    final shown = jsonEncode([for (final e in snapshot.entries) e.toJson()]);
    final writtenAt = _writtenAt;
    if (shown != _shown ||
        writtenAt == null ||
        now.difference(writtenAt) >= restamp) {
      _shown = shown;
      _writtenAt = now;
      unawaited(sink.write(snapshot));
    }
    final config = WidgetRefreshConfig(
      serverId: serverId,
      profile: profile,
      slugs: [for (final row in list.take(2)) row.slug],
    );
    if (config != _config) {
      _config = config;
      unawaited(saveConfig(config));
    }
  }

  /// Always, even with nothing written in this run: the widget may still hold a snapshot from an earlier one.
  void _clear() {
    _shown = null;
    _writtenAt = null;
    _config = null;
    unawaited(sink.write(null));
    unawaited(saveConfig(null));
  }
}
