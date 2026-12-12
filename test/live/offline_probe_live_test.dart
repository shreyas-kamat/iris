/// Offline cache plan Task 1: a read-only probe of the history and list routes
/// on the user's Hermes. GETs only; no sessions are created or changed.
///   flutter test --tags live --run-skipped test/live/offline_probe_live_test.dart
/// Prints key names, counts and orderings only, never message content.
@Tags(['live'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:iris/core/json.dart';
import 'package:iris/data/net/credentials.dart';
import 'package:iris/data/net/server_config.dart';
import 'package:iris/data/net/server_connection.dart';
import 'package:iris/data/rpc/dashboard_session.dart';

Json _live() => Json.decode(
  File(
    '${Platform.environment['USERPROFILE'] ?? Platform.environment['HOME']}'
    '/.iris-live.json',
  ).readAsStringSync(),
);

ServerConnection _connect() {
  final json = _live();
  return ServerConnection.create(
    ServerConfig(
      id: 'live',
      baseUrl: ServerConfig.normaliseBaseUrl(
        Platform.environment['IRIS_LIVE_BASE_URL'] ?? json['base_url'].string(),
      ),
      label: 'live',
    ),
    secrets: ServerSecrets(
      username: json['username'].stringOrNull,
      password: json['password'].stringOrNull,
      accessClientId: json['cf_client_id'].stringOrNull,
      accessClientSecret: json['cf_client_secret'].stringOrNull,
    ),
  );
}

List<String> _keys(Object? v) =>
    v is Map ? (v.keys.map((k) => '$k').toList()..sort()) : const [];

List<Map<Object?, Object?>> _maps(Object? v) => v is List
    ? [
        for (final e in v)
          if (e is Map) e,
      ]
    : const [];

void main() {
  test('offline probe F1-F5 (read-only)', () async {
    final connection = _connect();
    final session = DashboardSession(http: connection);
    addTearDown(() async {
      await session.dispose();
      connection.close();
    });
    await session.start();
    final api = connection.client;

    Future<Map<Object?, Object?>?> get(
      String path, [
      Map<String, Object?>? query,
    ]) async {
      final r = await api.get(path, query: query);
      final raw = r.valueOrNull?.raw;
      stdout.writeln(
        'GET $path ${query ?? ''} -> ${r.isOk ? 'ok' : r.failureOrNull}',
      );
      return raw is Map ? raw : null;
    }

    final profiles = await get('/api/profiles');
    final names = <String>[
      for (final p in _maps(profiles?['profiles'] ?? profiles?['items']))
        '${p['name'] ?? p['id']}',
    ];
    stdout.writeln(
      'profiles: ${names.length} (keys of first: '
      '${_keys(_maps(profiles?['profiles']).firstOrNull)})',
    );

    // F3: list rows per profile; pick the best candidate chat for F1.
    String? bigId;
    String? bigProfile;
    String? namedId;
    String? namedProfile;
    for (final name in names.isEmpty ? ['default'] : names) {
      final list = await get('/api/profiles/sessions', {
        'profile': name,
        'limit': 50,
        'offset': 0,
        'min_messages': 1,
        'archived': 'exclude',
        'order': 'recent',
      });
      stdout.writeln('top-level keys: ${_keys(list)}');
      final rows = _maps(list?['sessions'] ?? list?['items']);
      stdout.writeln(
        'F3 [$name] rows=${rows.length} keys=${_keys(rows.firstOrNull)}',
      );
      for (final r in rows) {
        final count = (r['message_count'] as num?)?.toInt() ?? 0;
        final id = '${r['id']}';
        if (name == 'default' && count > 120 && bigId == null) {
          bigId = id;
          bigProfile = name;
        }
        if (name != 'default' && namedId == null && count > 0) {
          namedId = id;
          namedProfile = name;
        }
      }
    }
    stdout.writeln('chosen: big=${bigId != null} named=${namedId != null}');

    Future<void> history(String label, String id, String profile) async {
      final scope = profile == 'default'
          ? <String, Object?>{}
          : {'profile': profile};
      final path = '/api/sessions/${Uri.encodeComponent(id)}';
      // F4
      final one = await get(path, scope);
      stdout.writeln(
        'F4 [$label] keys=${_keys(one)} '
        'message_count=${one?['message_count']} '
        'session keys=${_keys(one?['session'] is Map ? one!['session'] as Map : null)}',
      );
      // F1 / F2 / F5
      final p1 = await get('$path/messages', {
        ...scope,
        'order': 'latest',
        'offset': 0,
        'limit': 5,
      });
      final m1 = _maps(p1?['messages']);
      stdout.writeln(
        'F1 [$label] page keys=${_keys(p1)} pagination=${p1?['pagination']} '
        'rows=${m1.length}',
      );
      stdout.writeln('F2 [$label] row keys=${_keys(m1.firstOrNull)}');
      List<Object?> ids(List<Map<Object?, Object?>> m, String k) => [
        for (final r in m) r[k],
      ];
      stdout.writeln(
        'F1 [$label] page1 ids=${ids(m1, 'id')} '
        'ts=${ids(m1, 'timestamp')} created=${ids(m1, 'created_at')}',
      );
      final p2 = await get('$path/messages', {
        ...scope,
        'order': 'latest',
        'offset': 5,
        'limit': 5,
      });
      final m2 = _maps(p2?['messages']);
      stdout.writeln(
        'F1 [$label] page2 ids=${ids(m2, 'id')} '
        'ts=${ids(m2, 'timestamp')} pagination=${p2?['pagination']}',
      );
      final plain = await get('$path/messages', {
        ...scope,
        'offset': 0,
        'limit': 5,
      });
      stdout.writeln(
        'F1 [$label] no order: pagination=${plain?['pagination']} '
        'ids=${ids(_maps(plain?['messages']), 'id')}',
      );
    }

    if (bigId != null) await history('big', bigId, bigProfile!);
    if (namedId != null) await history('named', namedId, namedProfile!);
    expect(bigId ?? namedId, isNotNull, reason: 'no chat found to probe');
  }, timeout: const Timeout(Duration(minutes: 3)));
}
