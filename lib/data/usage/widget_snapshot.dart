/// What the home-screen widgets show: Main and Secondary from the home strip, each at its tightest window, with the
/// text already written. Native code only lays the snapshot out, hides a run-out time once it has passed, and turns the
/// "as of" stamp red when the snapshot is old.
///
/// The snapshot carries provider names, window and account labels, percentages and times only.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';

import '../../app/usage.dart';
import '../../core/logging.dart';
import '../chat/chat_models.dart';
import 'usage_api.dart';
import 'usage_models.dart';

@immutable
final class WidgetEntry {
  const WidgetEntry({
    required this.name,
    required this.window,
    required this.fraction,
    required this.usedText,
    required this.resetsText,
    this.runsOutAtMs,
    this.runsOutText,
  });

  /// The provider's name.
  final String name;

  /// The window shown, `<account> · <window>` for a pooled provider.
  final String window;

  /// Used, from 0 to 1.
  final double fraction;

  /// "73% used".
  final String usedText;

  /// "resets 4:30 PM" (today) or "resets Sat"; empty when the reset is unknown.
  final String resetsText;

  /// When the window runs out at this pace, epoch milliseconds. Native code hides [runsOutText] once it has passed.
  final int? runsOutAtMs;

  /// "runs out ~2:50 PM at this pace".
  final String? runsOutText;

  Map<String, Object?> toJson() => {
    'name': name,
    'window': window,
    'fraction': fraction,
    'used_text': usedText,
    'resets_text': resetsText,
    'runs_out_at': runsOutAtMs,
    'runs_out_text': runsOutText,
  };
}

@immutable
final class WidgetSnapshot {
  const WidgetSnapshot({
    required this.asOfMs,
    required this.asOfText,
    required this.entries,
  });

  static const version = 1;

  /// When the numbers were read, epoch milliseconds. Native code marks the snapshot stale an hour after it.
  final int asOfMs;

  /// "as of 1:55 PM".
  final String asOfText;

  final List<WidgetEntry> entries;

  Map<String, Object?> toJson() => {
    'v': version,
    'as_of': asOfMs,
    'as_of_text': asOfText,
    'entries': [for (final entry in entries) entry.toJson()],
  };
}

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// [time] on the phone's clock: "2:50 PM", or "14:50" on a 24-hour phone.
String widgetClock(DateTime time, {bool use24HourClock = false}) {
  final local = time.toLocal();
  final minutes = local.minute.toString().padLeft(2, '0');
  if (use24HourClock) {
    return '${local.hour.toString().padLeft(2, '0')}:$minutes';
  }
  final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
  return '$hour:$minutes ${local.hour < 12 ? 'AM' : 'PM'}';
}

/// The highest-used window of [usage], with the pooled account it belongs to.
(UsageWindow, String?)? _tightest(ProviderUsage usage) {
  (UsageWindow, String?)? best;
  void consider(UsageWindow window, String? account) {
    if (best == null || window.usedPercent > best!.$1.usedPercent) {
      best = (window, account);
    }
  }

  for (final window in usage.windows) {
    consider(window, null);
  }
  for (final account in usage.accounts) {
    for (final window in account.windows) {
      consider(window, account.label);
    }
  }
  return best;
}

/// The snapshot for [rows] (the home strip's, in order: Main first), at most two of them.
WidgetSnapshot buildSnapshot({
  required List<UsageRow> rows,
  UsageReport? report,
  required DateTime asOf,
  required DateTime now,
  bool use24HourClock = false,
}) {
  String clock(DateTime time) =>
      widgetClock(time, use24HourClock: use24HourClock);
  final today = now.toLocal();
  final entries = <WidgetEntry>[];
  for (final row in rows.take(2)) {
    final tightest = _tightest(row.usage);
    if (tightest == null) continue;
    final (window, account) = tightest;
    final reset = window.resetsAt?.toLocal();
    final resetsText = reset == null
        ? ''
        : reset.year == today.year &&
              reset.month == today.month &&
              reset.day == today.day
        ? 'resets ${clock(reset)}'
        : 'resets ${_weekdays[reset.weekday - 1]}';
    final forecast = forecastFor(
      report,
      row.slug,
      window.label,
      accountLabel: account,
    );
    final runsOut = forecast != null && forecast.isAfter(now) ? forecast : null;
    entries.add(
      WidgetEntry(
        name: row.name,
        window: account == null ? window.label : '$account · ${window.label}',
        fraction: (window.usedPercent / 100).clamp(0.0, 1.0),
        usedText: '${window.usedPercent.round()}% used',
        resetsText: resetsText,
        runsOutAtMs: runsOut?.millisecondsSinceEpoch,
        runsOutText: runsOut == null
            ? null
            : 'runs out ~${clock(runsOut)} at this pace',
      ),
    );
  }
  return WidgetSnapshot(
    asOfMs: asOf.millisecondsSinceEpoch,
    asOfText: 'as of ${clock(asOf)}',
    entries: entries,
  );
}

/// Where the snapshot goes. `null` clears it, and the widgets say "Open Iris to load usage".
// ignore: one_member_abstracts
abstract interface class WidgetSink {
  Future<void> write(WidgetSnapshot? snapshot);
}

/// [WidgetSink] over `home_widget`: shared preferences on Android, the App Group on iOS.
final class HomeWidgetSink implements WidgetSink {
  HomeWidgetSink();

  static const appGroup = 'group.com.iflotech.iris';
  static const key = 'iris.usage.snapshot';
  static const androidSmall = 'com.iflotech.iris.UsageWidgetSmall';
  static const androidMedium = 'com.iflotech.iris.UsageWidgetMedium';
  static const iosKind = 'IrisUsageWidget';

  static const _log = IrisLog('usage.widget');

  bool _grouped = false;
  bool _warned = false;

  @override
  Future<void> write(WidgetSnapshot? snapshot) async {
    try {
      if (!_grouped) {
        await HomeWidget.setAppGroupId(appGroup);
        _grouped = true;
      }
      await HomeWidget.saveWidgetData<String>(
        key,
        snapshot == null ? null : jsonEncode(snapshot.toJson()),
      );
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        await HomeWidget.updateWidget(iOSName: iosKind);
      } else {
        await HomeWidget.updateWidget(qualifiedAndroidName: androidSmall);
        await HomeWidget.updateWidget(qualifiedAndroidName: androidMedium);
      }
    } on Object catch (error) {
      // No widget placed, an older build without the receivers, or no App Group yet: nothing for the person to do.
      if (_warned) return;
      _warned = true;
      _log.warn('could not update the usage widget', data: error.runtimeType);
    }
  }
}

/// The home strip's rows for [slugs] (in order) from [report] alone, for the Android service, which has no `ModelOptions`: windows
/// without an account are the provider's own, the rest are grouped by account in the order they first appear.
List<UsageRow> rowsFromReport(UsageReport report, List<String> slugs) {
  final bySlug = {for (final p in report.providers) p.slug: p};
  final rows = <UsageRow>[];
  for (final slug in {...slugs}) {
    final provider = bySlug[slug];
    if (provider == null) continue;
    final own = <UsageWindow>[];
    final pooled = <String, List<UsageWindow>>{};
    for (final reported in provider.windows) {
      final window = UsageWindow(
        label: reported.label,
        usedPercent: reported.usedPercent,
        resetsAt: reported.resetsAt,
      );
      final account = reported.accountLabel;
      if (account == null) {
        own.add(window);
      } else {
        (pooled[account] ??= []).add(window);
      }
    }
    if (own.isEmpty && pooled.isEmpty) continue;
    rows.add(
      UsageRow(
        slug: slug,
        name: provider.name,
        usage: ProviderUsage(
          windows: own,
          accounts: [
            for (final MapEntry(:key, :value) in pooled.entries)
              UsageAccount(
                label: key,
                // The route does not say; only the windows are shown.
                state: UsageAccountState.unknown,
                windows: value,
              ),
          ],
        ),
      ),
    );
  }
  return rows;
}

/// The Android service's refresh of the snapshot, every 5 minutes with Iris closed. It reads the plugin's usage route
/// and writes a snapshot stamped with the server's sample time. A failed read writes nothing, so the old snapshot and
/// its stamp stay (and turn stale after an hour).
final class UsageRefresher {
  UsageRefresher({
    required UsageApi Function() api,
    required WidgetSink sink,
    required DateTime Function() clock,
    bool use24HourClock = false,
  }) : _api = api,
       _sink = sink,
       _clock = clock,
       _use24HourClock = use24HourClock;

  static const _log = IrisLog('usage.refresh');

  final UsageApi Function() _api;
  final WidgetSink _sink;
  final DateTime Function() _clock;
  final bool _use24HourClock;

  /// Refreshes for [config] when it names the server the service streams from ([pushServerId]): the service holds a
  /// login for that server only.
  Future<void> refresh(
    WidgetRefreshConfig config, {
    required String pushServerId,
  }) async {
    if (config.serverId != pushServerId) return;
    final result = await _api().report();
    final report = result.valueOrNull;
    if (report == null) {
      _log.debug('usage read failed', data: result.failureOrNull?.kind);
      return;
    }
    final sampled = report.sampledAt;
    if (sampled == null) return;
    final snapshot = buildSnapshot(
      rows: rowsFromReport(report, config.slugs),
      report: report,
      asOf: sampled,
      now: _clock(),
      use24HourClock: _use24HourClock,
    );
    // Nothing chosen came back: keep what the widget shows rather than blank it.
    if (snapshot.entries.isEmpty) return;
    await _sink.write(snapshot);
  }
}

/// What the Android service needs to refresh the snapshot with Iris closed (Task 7): whose usage, and which providers
/// are Main and Secondary. Stored with `FlutterForegroundTask.saveData` under `PushTaskKeys.widget`.
@immutable
final class WidgetRefreshConfig {
  const WidgetRefreshConfig({
    required this.serverId,
    required this.profile,
    required this.slugs,
  });

  final String serverId;
  final String profile;

  /// The resolved Main and Secondary slugs, in order.
  final List<String> slugs;

  String encode() =>
      jsonEncode({'server_id': serverId, 'profile': profile, 'slugs': slugs});

  static WidgetRefreshConfig? decode(String? stored) {
    if (stored == null) return null;
    try {
      final json = jsonDecode(stored);
      if (json is! Map) return null;
      final server = json['server_id'];
      final profile = json['profile'];
      final slugs = json['slugs'];
      if (server is! String || profile is! String || slugs is! List) {
        return null;
      }
      return WidgetRefreshConfig(
        serverId: server,
        profile: profile,
        slugs: [for (final slug in slugs) ?(slug is String ? slug : null)],
      );
    } on FormatException {
      return null;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is WidgetRefreshConfig &&
      other.serverId == serverId &&
      other.profile == profile &&
      listEquals(other.slugs, slugs);

  @override
  int get hashCode => Object.hash(serverId, profile, Object.hashAll(slugs));

  @override
  String toString() => 'WidgetRefreshConfig($serverId, $profile, $slugs)';
}
