/// The hermes-iris plugin's `GET usage` route: the latest sampled numbers with the run-out forecast.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:iris/app/usage.dart';
import 'package:iris/data/net/server_config.dart';
import 'package:iris/data/net/server_connection.dart';
import 'package:iris/data/usage/usage_api.dart';
import 'package:iris/data/usage/usage_models.dart';

import '../support/fake_http.dart';

void main() {
  late FakeHttp http;

  setUp(() => http = FakeHttp());

  DashboardUsageApi api({String profile = 'default'}) {
    final connection = ServerConnection.create(
      const ServerConfig(id: 's', baseUrl: 'https://h.example', label: 'S'),
      adapter: http,
    );
    addTearDown(connection.close);
    return DashboardUsageApi(connection.client, profile: profile);
  }

  const path = '/api/plugins/iris/usage';

  test('parses the usage route', () async {
    http.on(
      'GET',
      path,
      (_) => FakeReply.json({
        'sampled_at': '2026-12-10T10:00:00Z',
        'providers': [
          {
            'slug': 'openai-codex',
            'name': 'OpenAI Codex',
            'windows': [
              {
                'label': 'Session',
                'used_percent': 82.5,
                'resets_at': '2026-12-10T12:00:00Z',
                'runs_out_at': '2026-12-10T10:40:00Z',
                'forecast_active': true,
              },
              {'label': 'Weekly', 'used_percent': 24, 'forecast_active': false},
            ],
          },
          {
            'slug': 'gemini',
            'name': 'Gemini',
            'windows': [
              {
                'label': 'Daily',
                'account_label': 'work',
                'used_percent': 10,
                'forecast_active': false,
              },
            ],
          },
        ],
      }),
    );

    final report = (await api(profile: 'ananta').report()).valueOrNull!;

    expect(http.to(path).single.uri.queryParameters, {'profile': 'ananta'});
    expect(report.sampledAt?.toUtc(), DateTime.utc(2026, 12, 10, 10));
    expect(report.providers.map((p) => p.slug), ['openai-codex', 'gemini']);
    final codex = report.providers.first;
    expect(codex.name, 'OpenAI Codex');
    expect(codex.windows.map((w) => w.label), ['Session', 'Weekly']);
    final session = codex.windows.first;
    expect(session.usedPercent, 82.5);
    expect(session.resetsAt?.toUtc(), DateTime.utc(2026, 12, 10, 12));
    expect(session.runsOutAt?.toUtc(), DateTime.utc(2026, 12, 10, 10, 40));
    expect(session.forecastActive, isTrue);
    expect(session.accountLabel, isNull);
    expect(codex.windows.last.resetsAt, isNull);
    expect(report.providers.last.windows.single.accountLabel, 'work');
  });

  test('the default profile sends no query', () async {
    http.on(
      'GET',
      path,
      (_) => FakeReply.json({'sampled_at': null, 'providers': <Object>[]}),
    );
    await api().report();
    expect(http.to(path).single.uri.queryParameters, isEmpty);
  });

  test('an empty report has no providers', () async {
    http.on(
      'GET',
      path,
      (_) => FakeReply.json({'sampled_at': null, 'providers': <Object>[]}),
    );
    final report = (await api().report()).valueOrNull!;
    expect(report.sampledAt, isNull);
    expect(report.providers, isEmpty);
  });

  test('runs_out_at only with forecast_active', () {
    final report = UsageReport.fromJson({
      'sampled_at': '2026-12-10T10:00:00Z',
      'providers': [
        {
          'slug': 'anthropic',
          'name': 'Anthropic',
          'windows': [
            {
              'label': 'Current session',
              'used_percent': 60,
              'runs_out_at': '2026-12-10T10:40:00Z',
              'forecast_active': false,
            },
            {
              'label': 'Current week',
              'used_percent': 90,
              'runs_out_at': '2026-12-10T11:00:00Z',
              'forecast_active': true,
            },
          ],
        },
      ],
    })!;
    final windows = report.providers.single.windows;
    expect(windows.first.runsOutAt, isNull);
    expect(windows.last.runsOutAt?.toUtc(), DateTime.utc(2026, 12, 10, 11));
  });

  test('a window without a label or a percentage is left out', () {
    final report = UsageReport.fromJson({
      'sampled_at': '2026-12-10T10:00:00Z',
      'providers': [
        {
          'slug': 'anthropic',
          'name': 'Anthropic',
          'windows': [
            {'used_percent': 60, 'forecast_active': false},
            {'label': 'Week', 'forecast_active': false},
            {'label': 'Day', 'used_percent': 5, 'forecast_active': false},
          ],
        },
        {'name': 'No slug', 'windows': <Object>[]},
      ],
    })!;
    expect(report.providers.single.windows.single.label, 'Day');
  });

  test('a body that is not a report is malformed', () async {
    expect(UsageReport.fromJson(['nope']), isNull);
    http.on('GET', path, (_) => FakeReply.json(['nope']));
    expect((await api().report()).isErr, isTrue);
  });

  test(
    'forecastFor finds the active window by provider, label and account',
    () {
      final report = UsageReport.fromJson({
        'sampled_at': '2026-12-10T10:00:00Z',
        'providers': [
          {
            'slug': 'gemini',
            'name': 'Gemini',
            'windows': [
              {
                'label': 'Daily',
                'account_label': 'work',
                'used_percent': 80,
                'runs_out_at': '2026-12-10T11:00:00Z',
                'forecast_active': true,
              },
              {
                'label': 'Daily',
                'account_label': 'home',
                'used_percent': 10,
                'forecast_active': false,
              },
            ],
          },
        ],
      });
      expect(
        forecastFor(report, 'gemini', 'Daily', accountLabel: 'work')?.toUtc(),
        DateTime.utc(2026, 12, 10, 11),
      );
      expect(
        forecastFor(report, 'gemini', 'Daily', accountLabel: 'home'),
        isNull,
      );
      expect(forecastFor(report, 'gemini', 'Daily'), isNull);
      expect(forecastFor(report, 'codex', 'Daily'), isNull);
      expect(forecastFor(null, 'gemini', 'Daily'), isNull);
    },
  );
}
