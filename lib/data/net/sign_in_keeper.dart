/// The one place a server's sign-in is renewed.
///
/// Before this, three callers each signed in again with the saved password on
/// an unauthorized answer. A browser sign-in makes that unsafe as well as
/// repetitive: its refresh token rotates on every use and the dashboard treats
/// a replayed one as theft, so two renewals racing would end the sign-in. One
/// keeper per connection renews, by password or refresh token, and everyone
/// else asks it.
library;

import 'dart:async';

import '../../core/failure.dart';
import '../../core/logging.dart';
import '../../core/result.dart';
import 'credentials.dart';
import 'dashboard_auth.dart';

/// How a renewal ended.
enum Renewal {
  /// Signed in again; retry what failed.
  renewed,

  /// The sign-in has ended and only the user can bring it back.
  lapsed,

  /// Could not ask (no network, the dashboard busy). The sign-in may still be
  /// good; try again later, as the link does after any failure.
  unavailable,
}

/// Owns one server's secrets in memory and renews them.
final class SignInKeeper {
  SignInKeeper({
    required this.serverId,
    required ServerSecrets secrets,
    required DashboardAuth auth,
    CredentialStore? store,
    DateTime Function()? clock,
  }) : _secrets = secrets,
       _auth = auth,
       _store = store,
       _clock = clock ?? DateTime.now;

  static const _log = IrisLog('auth');

  /// Renew this long before the access token expires, so a request is not
  /// sent with a token that dies on the way.
  static const renewWithin = Duration(seconds: 60);

  final String serverId;
  final DashboardAuth _auth;
  final CredentialStore? _store;
  final DateTime Function() _clock;
  final _lapses = StreamController<Renewal>.broadcast();

  ServerSecrets _secrets;
  Future<Renewal>? _renewing;

  /// The secrets as they stand now, renewed tokens included.
  ServerSecrets get secrets => _secrets;

  /// Emits [Renewal.lapsed] once each time a browser sign-in ends.
  Stream<Renewal> get lapses => _lapses.stream;

  /// Replaces the secrets after the user signs in again.
  void adopt(ServerSecrets secrets) => _secrets = secrets;

  /// The access token for a request, renewed first if it is about to expire;
  /// null for a server without a browser sign-in (or one that just lapsed).
  Future<String?> bearer() async {
    final tokens = _secrets.tokens;
    if (tokens == null) return null;
    if (tokens.expiresWithin(renewWithin, _clock())) await renew();
    return _secrets.tokens?.accessToken;
  }

  /// Signs in again by whatever method this server uses. Calls made while a
  /// renewal is running share it.
  Future<Renewal> renew() =>
      _renewing ??= _renew().whenComplete(() => _renewing = null);

  Future<Renewal> _renew() async {
    final tokens = _secrets.tokens;
    if (tokens != null) return _refresh(tokens);
    if (_secrets.hasLogin) return _signIn();
    return Renewal.lapsed;
  }

  Future<Renewal> _refresh(TokenSet current) async {
    // Another isolate (Android's push service, or the app) may have renewed
    // already, spending the refresh token this keeper holds. Presenting it
    // again would look like theft to the dashboard, so take theirs instead.
    final stored = await _readStored();
    final storedTokens = stored?.tokens;
    if (storedTokens != null &&
        storedTokens.refreshToken != current.refreshToken) {
      _secrets = _secrets.withTokens(storedTokens);
      _log.info('adopted tokens renewed elsewhere');
      return Renewal.renewed;
    }

    switch (await _auth.refresh(current)) {
      case Ok(:final value):
        // Stored before use: once the dashboard has answered, the old refresh
        // token is spent, and a crash between the two must not leave only the
        // spent one behind.
        final next = _secrets.withTokens(value);
        await _write(next);
        _secrets = next;
        _log.info('renewed, expires ${value.expiresAt.toIso8601String()}');
        return Renewal.renewed;
      case Err(:final failure) when failure.kind == FailureKind.unauthorized:
        final lapsed = _secrets.withTokens(null);
        await _write(lapsed);
        _secrets = lapsed;
        _log.info('browser sign-in lapsed');
        _lapses.add(Renewal.lapsed);
        return Renewal.lapsed;
      case Err(:final failure):
        _log.info('renewal unavailable: ${failure.kind.name}');
        return Renewal.unavailable;
    }
  }

  Future<Renewal> _signIn() async {
    _log.info('session expired; signing in again');
    final result = await _auth.signIn(
      username: _secrets.username!.trim(),
      password: _secrets.password!,
    );
    return switch (result) {
      Ok() => Renewal.renewed,
      Err(:final failure) when failure.kind == FailureKind.unauthorized =>
        Renewal.lapsed,
      Err() => Renewal.unavailable,
    };
  }

  Future<ServerSecrets?> _readStored() async {
    final store = _store;
    if (store == null) return null;
    return (await store.read(serverId)).valueOrNull;
  }

  Future<void> _write(ServerSecrets secrets) async {
    final store = _store;
    if (store == null) return;
    if (await store.write(serverId, secrets) case Err()) {
      // Still used: the dashboard has already rotated the token, so the new
      // set is the only one that works, saved or not.
      _log.warn('renewed sign-in could not be saved');
    }
  }

  Future<void> close() => _lapses.close();
}
