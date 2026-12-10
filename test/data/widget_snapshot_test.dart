/// The home-screen widget's snapshot: Main and Secondary, each at its tightest window, with display-ready text.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:iris/app/usage.dart';
import 'package:iris/data/chat/chat_models.dart';
import 'package:iris/data/usage/usage_models.dart';
import 'package:iris/data/usage/widget_snapshot.dart';

// A Thursday, 14:00 local time.
final _now = DateTime(2026, 12, 10, 14);

UsageRow _row(
  String slug,
  String name, {
  List<UsageWindow> windows = const [],
  List<UsageAccount> accounts = const [],
}) => UsageRow(
  slug: slug,
  name: name,
  usage: ProviderUsage(windows: windows, accounts: accounts),
);

UsageReport _forecast(
  String slug,
  String window,
  DateTime runsOut, {
  String? account,
}) => UsageReport(
  sampledAt: _now,
  providers: [
    ReportedProvider(
      slug: slug,
      name: slug,
      windows: [
        ReportedWindow(
          label: window,
          accountLabel: account,
          usedPercent: 80,
          forecastActive: true,
          runsOutAt: runsOut,
        ),
      ],
    ),
  ],
);

void main() {
  final codex = _row(
    'openai-codex',
    'OpenAI Codex',
    windows: [
      UsageWindow(
        label: 'Session',
        usedPercent: 73,
        resetsAt: _now.add(const Duration(hours: 2, minutes: 30)),
      ),
      UsageWindow(
        label: 'Weekly',
        usedPercent: 24,
        resetsAt: _now.add(const Duration(days: 4)),
      ),
    ],
  );

  WidgetSnapshot build(List<UsageRow> rows, {UsageReport? report}) =>
      buildSnapshot(rows: rows, report: report, asOf: _now, now: _now);

  test('picks the tightest window across accounts', () {
    final pool = _row(
      'anthropic',
      'Anthropic',
      windows: const [UsageWindow(label: 'Plan', usedPercent: 50)],
      accounts: const [
        UsageAccount(
          label: 'home',
          state: UsageAccountState.ready,
          windows: [UsageWindow(label: 'Week', usedPercent: 40)],
        ),
        UsageAccount(
          label: 'work',
          state: UsageAccountState.limited,
          windows: [UsageWindow(label: 'Week', usedPercent: 91.6)],
        ),
      ],
    );
    final entry = build([pool]).entries.single;
    expect(entry.name, 'Anthropic');
    expect(entry.window, 'work · Week');
    expect(entry.fraction, closeTo(.916, 1e-9));
    expect(entry.usedText, '92% used');
    expect(build([codex]).entries.single.window, 'Session');
  });

  test('main and secondary only', () {
    final snapshot = build([
      codex,
      _row(
        'anthropic',
        'Anthropic',
        windows: const [UsageWindow(label: 'Week', usedPercent: 10)],
      ),
      _row(
        'gemini',
        'Gemini',
        windows: const [UsageWindow(label: 'Day', usedPercent: 5)],
      ),
    ]);
    expect(snapshot.entries.map((e) => e.name), ['OpenAI Codex', 'Anthropic']);
  });

  test('the snapshot carries runs_out_at as epoch ms', () {
    final runsOut = DateTime(2026, 12, 10, 14, 50);
    final entry = build([
      codex,
    ], report: _forecast('openai-codex', 'Session', runsOut)).entries.single;
    expect(entry.runsOutAtMs, runsOut.millisecondsSinceEpoch);
    expect(entry.runsOutText, 'runs out ~2:50 PM at this pace');
    expect(entry.toJson()['runs_out_at'], runsOut.millisecondsSinceEpoch);
  });

  test('no forecast means no run-out text', () {
    final entry = build([codex]).entries.single;
    expect(entry.runsOutAtMs, isNull);
    expect(entry.runsOutText, isNull);
    // A forecast for a window that is not the tightest one is not shown.
    final other = build(
      [codex],
      report: _forecast(
        'openai-codex',
        'Weekly',
        _now.add(const Duration(hours: 1)),
      ),
    );
    expect(other.entries.single.runsOutText, isNull);
    // Nor is one already past.
    final past = build(
      [codex],
      report: _forecast(
        'openai-codex',
        'Session',
        _now.subtract(const Duration(minutes: 1)),
      ),
    );
    expect(past.entries.single.runsOutAtMs, isNull);
    expect(past.entries.single.runsOutText, isNull);
  });

  test('a pooled account finds its own forecast', () {
    final pool = _row(
      'gemini',
      'Gemini',
      accounts: const [
        UsageAccount(
          label: 'work',
          state: UsageAccountState.ready,
          windows: [UsageWindow(label: 'Daily', usedPercent: 80)],
        ),
      ],
    );
    final runsOut = DateTime(2026, 12, 10, 16, 5);
    final entry = build(
      [pool],
      report: _forecast('gemini', 'Daily', runsOut, account: 'work'),
    ).entries.single;
    expect(entry.runsOutText, 'runs out ~4:05 PM at this pace');
  });

  test('resets today shows a clock, later a weekday', () {
    final entries = build([
      codex,
      _row(
        'anthropic',
        'Anthropic',
        windows: [
          UsageWindow(
            label: 'Week',
            usedPercent: 10,
            resetsAt: DateTime(2026, 12, 12, 9),
          ),
        ],
      ),
    ]).entries;
    expect(entries.first.resetsText, 'resets 4:30 PM');
    expect(entries.last.resetsText, 'resets Sat');
    final none = build([
      _row('p', 'P', windows: const [UsageWindow(label: 'W', usedPercent: 1)]),
    ]).entries.single;
    expect(none.resetsText, '');
  });

  test('a 24-hour phone gets a 24-hour clock', () {
    final snapshot = buildSnapshot(
      rows: [codex],
      report: _forecast(
        'openai-codex',
        'Session',
        DateTime(2026, 12, 10, 14, 50),
      ),
      asOf: DateTime(2026, 12, 10, 9, 5),
      now: _now,
      use24HourClock: true,
    );
    expect(snapshot.asOfText, 'as of 09:05');
    expect(snapshot.entries.single.resetsText, 'resets 16:30');
    expect(snapshot.entries.single.runsOutText, 'runs out ~14:50 at this pace');
  });

  test('json matches the v1 shape', () {
    final runsOut = DateTime(2026, 12, 10, 14, 50);
    final snapshot = buildSnapshot(
      rows: [codex],
      report: _forecast('openai-codex', 'Session', runsOut),
      asOf: DateTime(2026, 12, 10, 13, 55),
      now: _now,
    );
    expect(snapshot.toJson(), {
      'v': 1,
      'as_of': DateTime(2026, 12, 10, 13, 55).millisecondsSinceEpoch,
      'as_of_text': 'as of 1:55 PM',
      'entries': [
        {
          'name': 'OpenAI Codex',
          'window': 'Session',
          'fraction': .73,
          'used_text': '73% used',
          'resets_text': 'resets 4:30 PM',
          'runs_out_at': runsOut.millisecondsSinceEpoch,
          'runs_out_text': 'runs out ~2:50 PM at this pace',
        },
      ],
    });
    final plain = build([codex]).toJson()['entries']! as List;
    expect((plain.single as Map)['runs_out_at'], isNull);
    expect((plain.single as Map)['runs_out_text'], isNull);
  });

  test('the refresh config round-trips', () {
    const config = WidgetRefreshConfig(
      serverId: 's1',
      profile: 'ananta',
      slugs: ['openai-codex', 'anthropic'],
    );
    expect(WidgetRefreshConfig.decode(config.encode()), config);
    expect(WidgetRefreshConfig.decode('nope'), isNull);
    expect(WidgetRefreshConfig.decode(null), isNull);
  });
}
