/// Saves the answers of read-mostly routes and serves them when the server
/// cannot be reached.
///
/// It sits at the two places every read already passes through
/// (`ApiClient.get` and `DashboardSession.call`), so no repository changes.
/// Only an allow-list is saved: history has its own store, and anything that
/// changes server state or must be fresh (status, auth, search) is left alone.
///
/// A saved copy is only ever used when the server is unreachable. A refusal
/// (401, 404, 422, a plain 500) is passed through untouched, so the cache never
/// hides a real answer.
library;

import 'dart:async';
import 'dart:convert';

import '../../core/failure.dart';
import '../../core/json.dart';
import '../../core/result.dart';
import 'offline_store.dart';

/// One server's read cache.
final class ReadCache {
  ReadCache(this._store, this._serverId);

  final OfflineStore _store;
  final String _serverId;

  /// Whether the link to the server is believed to be up. While false, a
  /// cacheable read is answered from the saved copy without trying the
  /// network. Starts true: nothing is assumed down until the link says so.
  bool live = true;

  final _served = StreamController<DateTime?>.broadcast();

  /// The saved time of each answer that came from the cache, and `null` each
  /// time a fresh answer arrived. Feeds the "Offline · saved …" line.
  Stream<DateTime?> get servedFromCache => _served.stream;

  void dispose() => unawaited(_served.close());

  // --- What is cached -------------------------------------------------------

  static const _getPrefixes = [
    '/api/profiles/sessions',
    '/api/cron/jobs',
    '/api/cron/delivery-targets',
    '/api/plugins/kanban/board',
    '/api/plugins/kanban/tasks/',
    '/api/plugins/iris/',
    '/api/config',
    '/api/audio/voice-live/status',
  ];

  static final _soul = RegExp(r'^/api/profiles/[^/]+/soul$');
  static final _sessionRow = RegExp(r'^/api/sessions/([^/]+)$');

  /// Whether a GET of [path] is saved and served from the cache.
  static bool cacheableGet(String path) {
    if (path == '/api/profiles') return true;
    for (final prefix in _getPrefixes) {
      if (path.startsWith(prefix)) return true;
    }
    if (_soul.hasMatch(path)) return true;
    // The session row, but not search and not history (which has its own
    // store).
    final row = _sessionRow.firstMatch(path);
    return row != null && row.group(1) != 'search';
  }

  /// Whether an RPC [method] with [params] is a read worth saving.
  static bool cacheableCall(String method, Map<String, Object?>? params) =>
      switch (method) {
        'commands.catalog' || 'model.options' => true,
        // `config.set` with `status` reads the busy-input mode; any other
        // value writes a setting and must never be replayed from a copy.
        'config.set' => params?['value'] == 'status',
        _ => false,
      };

  /// Whether [failure] means the server could not be reached, as opposed to
  /// having answered. Cloudflare answers 502/530 when the tunnel's origin is
  /// gone, which is not a socket error but is the same thing to a person.
  static bool unreachable(IrisFailure failure) => switch (failure.kind) {
    FailureKind.offline || FailureKind.timeout => true,
    FailureKind.server => switch (failure.statusCode) {
      502 || 503 || 504 => true,
      final int s when s >= 520 && s <= 530 => true,
      _ => false,
    },
    _ => false,
  };

  // --- Reads ----------------------------------------------------------------

  /// GET [path]: [fetch] does the real request.
  Future<Result<Json>> get(
    String path,
    Map<String, Object?>? query,
    Future<Result<Json>> Function() fetch,
  ) {
    if (!cacheableGet(path)) return fetch();
    return _through(_getKey(path, query), path, fetch);
  }

  /// GET [path] from the server only, never from the saved copy, but keeping
  /// what it answers: the sync pages through every profile's list this way,
  /// so a profile never opened online still has its list offline.
  Future<Result<Json>> fresh(
    String path,
    Map<String, Object?>? query,
    Future<Result<Json>> Function() fetch,
  ) async {
    final result = await fetch();
    if (result case Ok(:final value) when cacheableGet(path)) {
      await _write(_getKey(path, query), value);
    }
    return result;
  }

  /// RPC [method]: [fetch] does the real call.
  Future<Result<Json>> call(
    String method,
    Map<String, Object?>? params,
    Future<Result<Json>> Function() fetch,
  ) {
    if (!cacheableCall(method, params)) return fetch();
    return _through(_callKey(method, params), method, fetch);
  }

  Future<Result<Json>> _through(
    String key,
    String what,
    Future<Result<Json>> Function() fetch,
  ) async {
    if (!live) {
      final saved = await _read(key);
      if (saved != null) return _fromSaved(saved);
      return Err(
        IrisFailure(
          FailureKind.offline,
          message: 'Offline, and nothing is saved for this yet.',
          endpoint: what,
        ),
      );
    }
    final result = await fetch();
    switch (result) {
      case Ok(:final value):
        await _write(key, value);
        _announce(null);
        return result;
      case Err(:final failure) when unreachable(failure):
        final saved = await _read(key);
        return saved == null ? result : _fromSaved(saved);
      case Err():
        return result;
    }
  }

  Result<Json> _fromSaved(SavedDoc saved) {
    _announce(saved.savedAt);
    return Ok(saved.body);
  }

  void _announce(DateTime? savedAt) {
    if (!_served.isClosed) _served.add(savedAt);
  }

  // Storage trouble must never fail a read that otherwise worked.
  Future<SavedDoc?> _read(String key) async {
    try {
      return await _store.doc(_serverId, key);
    } on Object {
      return null;
    }
  }

  Future<void> _write(String key, Json body) async {
    try {
      await _store.putDoc(_serverId, key, body);
    } on Object {
      // Not saved; the answer itself is still good.
    }
  }

  // --- Keys -----------------------------------------------------------------

  /// `<profile or ->:<path>?<sorted query>`. The profile is part of the query
  /// Iris sends, so scoping carries into the cache without a second source of
  /// truth.
  static String _getKey(String path, Map<String, Object?>? query) {
    final params = <String, String>{
      if (query != null)
        for (final e in query.entries)
          if (e.value != null) e.key: '${e.value}',
    };
    final sorted = params.keys.toList()..sort();
    final profile = params['profile'] ?? '-';
    final tail = sorted.map((k) => '$k=${params[k]}').join('&');
    return '$profile:$path?$tail';
  }

  /// `rpc:<method>:<sorted params minus session_id>`. A session id names a
  /// chat, not the answer (model options are the same for every chat).
  static String _callKey(String method, Map<String, Object?>? params) {
    final kept = <String, Object?>{
      if (params != null)
        for (final e in params.entries)
          if (e.key != 'session_id' && e.value != null) e.key: e.value,
    };
    final sorted = kept.keys.toList()..sort();
    return 'rpc:$method:${jsonEncode({for (final k in sorted) k: kept[k]})}';
  }
}
