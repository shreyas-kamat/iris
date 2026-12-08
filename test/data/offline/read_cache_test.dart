/// The read cache: saves allow-listed answers, serves them when the server is
/// unreachable, and never hides a real refusal.
library;

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/core/failure.dart';
import 'package:iris/core/json.dart';
import 'package:iris/core/result.dart';
import 'package:iris/data/db/database.dart';
import 'package:iris/data/offline/offline_store.dart';
import 'package:iris/data/offline/read_cache.dart';

void main() {
  late IrisDatabase db;
  late OfflineStore store;
  late ReadCache cache;
  var fetches = 0;

  Future<Result<Json>> Function() answer(Object? body) => () async {
    fetches++;
    return Ok(Json.of(body));
  };

  Future<Result<Json>> Function() fail(IrisFailure failure) => () async {
    fetches++;
    return Err(failure);
  };

  setUp(() {
    fetches = 0;
    db = IrisDatabase(NativeDatabase.memory());
    store = OfflineStore(db);
    cache = ReadCache(store, 's1');
  });

  tearDown(() => db.close());

  test('a fresh answer is saved and returned', () async {
    final first = await cache.get(
      '/api/cron/jobs',
      null,
      answer({'jobs': <Object?>[]}),
    );
    expect(first.valueOrNull?['jobs'].isList, isTrue);

    cache.live = false;
    final second = await cache.get('/api/cron/jobs', null, answer('unused'));
    expect(second.valueOrNull?['jobs'].isList, isTrue);
  });

  group('a fresh read', () {
    const path = '/api/profiles/sessions';
    const query = {'profile': 'ananta', 'offset': 0};

    test('asks the server and keeps the answer for offline', () async {
      await cache.get(path, query, answer({'n': 1}));
      fetches = 0;

      final fresh = await cache.fresh(path, query, answer({'n': 2}));
      expect(fresh.valueOrNull?['n'].integer(), 2);
      expect(fetches, 1);

      cache.live = false;
      final saved = await cache.get(path, query, answer({'n': 3}));
      expect(saved.valueOrNull?['n'].integer(), 2);
    });

    test('that fails is never answered from the saved copy', () async {
      await cache.get(path, query, answer({'n': 1}));

      final fresh = await cache.fresh(
        path,
        query,
        fail(const IrisFailure(FailureKind.server, statusCode: 530)),
      );
      expect(fresh, isA<Err<Json>>());
    });
  });

  test('offline with a saved copy answers at once without fetching', () async {
    await cache.get('/api/cron/jobs', null, answer({'n': 1}));
    fetches = 0;
    cache.live = false;

    final result = await cache.get('/api/cron/jobs', null, answer({'n': 2}));

    expect(result.valueOrNull?['n'].integer(), 1);
    expect(fetches, 0);
  });

  test(
    'offline without a saved copy fails as offline without fetching',
    () async {
      cache.live = false;

      final result = await cache.get('/api/cron/jobs', null, answer({'n': 2}));

      expect(result, isA<Err<Json>>());
      expect((result as Err<Json>).failure.kind, FailureKind.offline);
      expect(fetches, 0);
    },
  );

  test('a 530 from the proxy serves the saved copy', () async {
    await cache.get('/api/cron/jobs', null, answer({'n': 1}));
    final events = <DateTime?>[];
    final sub = cache.servedFromCache.listen(events.add);

    final result = await cache.get(
      '/api/cron/jobs',
      null,
      fail(const IrisFailure(FailureKind.server, statusCode: 530)),
    );
    await pumpEventQueue();
    await sub.cancel();

    expect(result.valueOrNull?['n'].integer(), 1);
    expect(events, hasLength(1));
    expect(events.single, isNotNull);
  });

  test('a fresh answer after a cached one clears the offline note', () async {
    await cache.get('/api/cron/jobs', null, answer({'n': 1}));
    final events = <DateTime?>[];
    final sub = cache.servedFromCache.listen(events.add);

    await cache.get('/api/cron/jobs', null, answer({'n': 2}));
    await pumpEventQueue();
    await sub.cancel();

    expect(events, [null]);
  });

  test('a timeout and an offline failure serve the saved copy too', () async {
    await cache.get('/api/cron/jobs', null, answer({'n': 1}));
    for (final kind in [FailureKind.timeout, FailureKind.offline]) {
      final result = await cache.get(
        '/api/cron/jobs',
        null,
        fail(IrisFailure(kind)),
      );
      expect(result.valueOrNull?['n'].integer(), 1, reason: kind.name);
    }
  });

  test(
    'an unauthorized answer is passed through, not hidden by the cache',
    () async {
      await cache.get('/api/cron/jobs', null, answer({'n': 1}));

      final result = await cache.get(
        '/api/cron/jobs',
        null,
        fail(const IrisFailure(FailureKind.unauthorized, statusCode: 401)),
      );

      expect((result as Err<Json>).failure.kind, FailureKind.unauthorized);
    },
  );

  test('a plain 500 is passed through', () async {
    await cache.get('/api/cron/jobs', null, answer({'n': 1}));

    final result = await cache.get(
      '/api/cron/jobs',
      null,
      fail(const IrisFailure(FailureKind.server, statusCode: 500)),
    );

    expect(result, isA<Err<Json>>());
  });

  test('uncacheable paths are never saved', () async {
    for (final path in const [
      '/api/status',
      '/api/sessions/x/messages',
      '/api/sessions/search',
      '/api/auth/ws-ticket',
      '/api/media',
    ]) {
      await cache.get(path, null, answer({'n': 1}));
      cache.live = false;
      final result = await cache.get(
        path,
        null,
        fail(const IrisFailure.offline()),
      );
      cache.live = true;
      expect(result, isA<Err<Json>>(), reason: path);
    }
  });

  test('the cached paths are the ones the plan lists', () {
    for (final path in const [
      '/api/profiles',
      '/api/profiles/sessions',
      '/api/cron/jobs',
      '/api/cron/delivery-targets',
      '/api/plugins/kanban/board',
      '/api/plugins/kanban/tasks/t1',
      '/api/plugins/iris/capabilities',
      '/api/config',
      '/api/audio/voice-live/status',
      '/api/profiles/work/soul',
      '/api/sessions/abc',
    ]) {
      expect(ReadCache.cacheableGet(path), isTrue, reason: path);
    }
    for (final path in const [
      '/api/status',
      '/api/auth/login',
      '/api/media',
      '/api/sessions/search',
      '/api/sessions/abc/messages',
    ]) {
      expect(ReadCache.cacheableGet(path), isFalse, reason: path);
    }
  });

  test('a named profile has its own saved copy', () async {
    await cache.get('/api/cron/jobs', {
      'profile': 'work',
    }, answer({'p': 'work'}));
    await cache.get('/api/cron/jobs', null, answer({'p': 'default'}));
    cache.live = false;

    final work = await cache.get('/api/cron/jobs', {
      'profile': 'work',
    }, answer(0));
    final none = await cache.get('/api/cron/jobs', null, answer(0));
    final other = await cache.get('/api/cron/jobs', {
      'profile': 'x',
    }, answer(0));

    expect(work.valueOrNull?['p'].string(), 'work');
    expect(none.valueOrNull?['p'].string(), 'default');
    expect(other, isA<Err<Json>>());
  });

  test('model.options key ignores the session id', () async {
    await cache.call('model.options', {
      'session_id': 'one',
    }, answer({'providers': <Object?>[]}));
    cache.live = false;

    final result = await cache.call('model.options', {
      'session_id': 'two',
    }, answer('unused'));

    expect(result.valueOrNull?['providers'].isList, isTrue);
  });

  test('config.set is cached only for the busy status read', () async {
    await cache.call('config.set', {
      'key': 'busy_input_mode',
      'value': 'status',
    }, answer({'value': 'queue'}));
    await cache.call('config.set', {
      'key': 'busy_input_mode',
      'value': 'steer',
    }, answer({'value': 'steer'}));
    cache.live = false;

    final read = await cache.call('config.set', {
      'key': 'busy_input_mode',
      'value': 'status',
    }, answer('unused'));
    final write = await cache.call('config.set', {
      'key': 'busy_input_mode',
      'value': 'steer',
    }, fail(const IrisFailure.offline()));

    expect(read.valueOrNull?['value'].string(), 'queue');
    expect(write, isA<Err<Json>>());
  });

  test('an RPC that failed to connect serves the saved copy', () async {
    await cache.call('commands.catalog', null, answer({'pairs': <Object?>[]}));

    final result = await cache.call(
      'commands.catalog',
      null,
      fail(const IrisFailure.offline()),
    );

    expect(result.valueOrNull?['pairs'].isList, isTrue);
  });

  test('other RPC methods are never saved', () async {
    await cache.call('session.list', null, answer({'n': 1}));
    cache.live = false;

    final result = await cache.call(
      'session.list',
      null,
      fail(const IrisFailure.offline()),
    );

    expect(result, isA<Err<Json>>());
  });

  test('keys are scoped by server', () async {
    final other = ReadCache(store, 's2');
    await cache.get('/api/cron/jobs', null, answer({'n': 1}));
    other.live = false;

    final result = await other.get('/api/cron/jobs', null, answer(0));

    expect(result, isA<Err<Json>>());
  });

  test('unreachable() names the gateway failures', () {
    bool u(FailureKind k, [int? status]) =>
        ReadCache.unreachable(IrisFailure(k, statusCode: status));
    expect(u(FailureKind.offline), isTrue);
    expect(u(FailureKind.timeout), isTrue);
    for (final s in [502, 503, 504, 520, 524, 530]) {
      expect(u(FailureKind.server, s), isTrue, reason: '$s');
    }
    expect(u(FailureKind.server, 500), isFalse);
    expect(u(FailureKind.server), isFalse);
    expect(u(FailureKind.unauthorized, 401), isFalse);
    expect(u(FailureKind.rejected, 422), isFalse);
  });
}
