/// The Android service's refresh of the usage widget, with Iris closed: it reads the plugin's usage route for the push
/// server and rewrites the snapshot from the report alone.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:iris/core/failure.dart';
import 'package:iris/core/result.dart';
import 'package:iris/data/usage/usage_api.dart';
import 'package:iris/data/usage/usage_models.dart';
import 'package:iris/data/usage/widget_snapshot.dart';

final _now = DateTime(2026, 12, 10, 14);
final _sampled = DateTime(2026, 12, 10, 13, 55);

final class _FakeApi implements UsageApi {
  _FakeApi(this.answer);

  final Result<UsageReport> answer;
  int calls = 0;

  @override
  Future<Result<UsageReport>> report() async {
    calls++;
    return answer;
  }
}

final class _FakeSink implements WidgetSink {
  final writes = <WidgetSnapshot?>[];

  @override
  Future<void> write(WidgetSnapshot? snapshot) async => writes.add(snapshot);
}

final _report = UsageReport(
  sampledAt: _sampled,
  providers: [
    ReportedProvider(
      slug: 'anthropic',
      name: 'Anthropic',
      windows: [
        ReportedWindow(
          label: 'Current session',
          usedPercent: 52,
          forecastActive: false,
          resetsAt: _now.add(const Duration(hours: 2)),
        ),
        ReportedWindow(
          label: 'Current week',
          usedPercent: 81,
          forecastActive: true,
          resetsAt: _now.add(const Duration(days: 3)),
          runsOutAt: _now.add(const Duration(minutes: 50)),
        ),
      ],
    ),
    const ReportedProvider(
      slug: 'openai-codex',
      name: 'OpenAI Codex',
      windows: [
        ReportedWindow(label: 'Session', usedPercent: 1, forecastActive: false),
        ReportedWindow(label: 'Weekly', usedPercent: 24, forecastActive: false),
      ],
    ),
    const ReportedProvider(
      slug: 'gemini',
      name: 'Gemini',
      windows: [
        ReportedWindow(
          label: 'Daily',
          accountLabel: 'Work',
          usedPercent: 40,
          forecastActive: false,
        ),
        ReportedWindow(
          label: 'Daily',
          accountLabel: 'Home',
          usedPercent: 65,
          forecastActive: false,
        ),
      ],
    ),
  ],
);

const _config = WidgetRefreshConfig(
  serverId: 'srv-1',
  profile: 'default',
  slugs: ['anthropic', 'openai-codex'],
);

void main() {
  late _FakeSink sink;

  setUp(() => sink = _FakeSink());

  UsageRefresher refresher(_FakeApi api) =>
      UsageRefresher(api: () => api, sink: sink, clock: () => _now);

  test('refreshes for the push server only', () async {
    final api = _FakeApi(Ok(_report));

    await refresher(api).refresh(_config, pushServerId: 'srv-2');
    expect(api.calls, 0);
    expect(sink.writes, isEmpty);

    await refresher(api).refresh(_config, pushServerId: 'srv-1');
    expect(api.calls, 1);
    expect(sink.writes, hasLength(1));
    final entries = sink.writes.single!.entries;
    expect([for (final e in entries) e.name], ['Anthropic', 'OpenAI Codex']);
    // The tightest window, with its forecast from the same report.
    expect(entries[0].window, 'Current week');
    expect(entries[0].usedText, '81% used');
    expect(
      entries[0].runsOutAtMs,
      _now.add(const Duration(minutes: 50)).millisecondsSinceEpoch,
    );
    expect(entries[1].window, 'Weekly');
    expect(entries[1].runsOutText, isNull);
  });

  test('a pooled provider reads its accounts from the report', () async {
    final api = _FakeApi(Ok(_report));
    await refresher(api).refresh(
      const WidgetRefreshConfig(
        serverId: 'srv-1',
        profile: 'default',
        slugs: ['gemini'],
      ),
      pushServerId: 'srv-1',
    );
    final entry = sink.writes.single!.entries.single;
    expect(entry.window, 'Home · Daily');
    expect(entry.usedText, '65% used');
  });

  test('a failed read leaves the snapshot alone', () async {
    await refresher(
      _FakeApi(const Err(IrisFailure.offline())),
    ).refresh(_config, pushServerId: 'srv-1');
    expect(sink.writes, isEmpty);

    // Before the sampler's first pass there is nothing to show either.
    await refresher(
      _FakeApi(Ok(UsageReport.empty)),
    ).refresh(_config, pushServerId: 'srv-1');
    expect(sink.writes, isEmpty);

    // Nor when none of the chosen providers came back.
    await refresher(
      _FakeApi(Ok(UsageReport(sampledAt: _sampled, providers: const []))),
    ).refresh(_config, pushServerId: 'srv-1');
    expect(sink.writes, isEmpty);
  });

  test('as of is the server\'s sample time', () async {
    await refresher(
      _FakeApi(Ok(_report)),
    ).refresh(_config, pushServerId: 'srv-1');
    final snapshot = sink.writes.single!;
    expect(snapshot.asOfMs, _sampled.millisecondsSinceEpoch);
    expect(snapshot.asOfText, 'as of 1:55 PM');
  });
}
