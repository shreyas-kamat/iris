/// What the hermes-iris plugin's usage sampler last saw: per provider and window, the percentage used, the reset and,
/// while a pace forecast is active, when the window runs out. Read from `GET /api/plugins/iris/usage`.
library;

import 'package:flutter/foundation.dart';

import '../../core/json.dart';

@immutable
final class ReportedWindow {
  const ReportedWindow({
    required this.label,
    required this.usedPercent,
    required this.forecastActive,
    this.accountLabel,
    this.resetsAt,
    this.runsOutAt,
  });

  final String label;

  /// The pooled account this window belongs to; null for a provider with one account.
  final String? accountLabel;
  final double usedPercent;
  final DateTime? resetsAt;

  /// When the window runs out at the current pace. Only while [forecastActive].
  final DateTime? runsOutAt;
  final bool forecastActive;

  static ReportedWindow? fromJsonOrNull(Json json) {
    final label = json['label'].stringOrNull;
    final used = json['used_percent'].doubleOrNull;
    if (label == null || label.isEmpty || used == null) return null;
    final active = json['forecast_active'].boolean();
    final account = json['account_label'].stringOrNull;
    return ReportedWindow(
      label: label,
      accountLabel: account == null || account.isEmpty ? null : account,
      usedPercent: used,
      resetsAt: json['resets_at'].dateTimeOrNull,
      runsOutAt: active ? json['runs_out_at'].dateTimeOrNull : null,
      forecastActive: active,
    );
  }
}

@immutable
final class ReportedProvider {
  const ReportedProvider({
    required this.slug,
    required this.name,
    required this.windows,
  });

  final String slug;
  final String name;

  /// In Hermes' order.
  final List<ReportedWindow> windows;

  static ReportedProvider? fromJsonOrNull(Json json) {
    final slug = json['slug'].stringOrNull;
    if (slug == null || slug.isEmpty) return null;
    return ReportedProvider(
      slug: slug,
      name: json['name'].stringOrNull ?? slug,
      windows: [
        for (final window in json['windows'].list)
          ?ReportedWindow.fromJsonOrNull(window),
      ],
    );
  }
}

@immutable
final class UsageReport {
  const UsageReport({required this.sampledAt, required this.providers});

  /// When the sampler last read usage; null before its first pass.
  final DateTime? sampledAt;

  /// In Hermes' order.
  final List<ReportedProvider> providers;

  static const empty = UsageReport(sampledAt: null, providers: []);

  /// Null when [json] is not an object.
  static UsageReport? fromJson(Object? json) {
    final body = json is Json ? json : Json.of(json);
    if (!body.isMap) return null;
    return UsageReport(
      sampledAt: body['sampled_at'].dateTimeOrNull,
      providers: [
        for (final provider in body['providers'].list)
          ?ReportedProvider.fromJsonOrNull(provider),
      ],
    );
  }
}
