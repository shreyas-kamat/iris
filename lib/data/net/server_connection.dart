/// One server's HTTP identity: its cookie jar, its secrets, and the client
/// built from them.
///
/// Each server gets its own jar. Sharing one across servers would send a
/// session cookie issued by a home server to a work server, which at best fails
/// and at worst leaks a token to a host that should never see it.
library;

import 'dart:async';
import 'dart:io';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';

import '../../core/failure.dart';
import '../../core/result.dart';
import 'api_client.dart';
import 'credentials.dart';
import 'dashboard_auth.dart';
import 'server_config.dart';
import 'sign_in_keeper.dart';

final class ServerConnection {
  ServerConnection._(this.config, this.client, this._jar, this.keeper);

  /// Builds the connection. [adapter] replaces the network, for tests.
  ///
  /// [store] is where renewed tokens are written and, before each renewal,
  /// re-read (another isolate may have renewed first); without it renewals
  /// live in memory only.
  factory ServerConnection.create(
    ServerConfig config, {
    ServerSecrets secrets = ServerSecrets.none,
    HttpClientAdapter? adapter,
    CredentialStore? store,
    DateTime Function()? clock,
  }) {
    final jar = CookieJar();
    final dio = Dio()..interceptors.add(CookieManager(jar));
    if (adapter != null) {
      dio.httpClientAdapter = adapter;
    } else if (config.allowSelfSignedCertificate) {
      final io = dio.httpClientAdapter;
      if (io is IOHttpClientAdapter) {
        io.createHttpClient = () => _trusting(config);
      }
    }
    final client = ApiClient(server: config, dio: dio, secrets: secrets);
    final keeper = SignInKeeper(
      serverId: config.id,
      secrets: secrets,
      auth: DashboardAuth(client),
      store: store,
      clock: clock,
    );
    dio.interceptors.add(_BearerInterceptor(dio, keeper));
    return ServerConnection._(config, client, jar, keeper);
  }

  final ServerConfig config;
  final ApiClient client;
  final CookieJar _jar;

  /// Renews this server's sign-in; the only thing that does.
  final SignInKeeper keeper;

  /// The secrets as they stand now, including renewed tokens.
  ServerSecrets get secrets => keeper.secrets;

  DashboardAuth get auth => DashboardAuth(client);

  /// The Access headers for a request to [uri]: none over cleartext.
  Map<String, String> accessHeadersFor(Uri uri) =>
      (uri.scheme == 'https' || uri.scheme == 'wss')
      ? secrets.accessHeaders
      : const {};

  /// An `HttpClient` for the WebSocket upgrade, with the same certificate
  /// policy as REST, so a self-signed server that works for sign-in does not
  /// then fail on the live connection.
  HttpClient socketHttpClient() =>
      config.allowSelfSignedCertificate ? _trusting(config) : HttpClient();

  /// Accepts a certificate that does not chain to a trusted root, for this
  /// connection's host only. A global override would disable validation for
  /// every request the app makes.
  static HttpClient _trusting(ServerConfig config) =>
      HttpClient()
        ..badCertificateCallback = (cert, host, port) =>
            host == config.uri.host;

  /// A single-use ticket for one WebSocket connect, renewing the sign-in once
  /// if the dashboard refuses.
  ///
  /// A browser sign-in's ticket request already renewed and retried in the
  /// Bearer interceptor, so it is not renewed twice here; this only turns a
  /// lapse into "Sign in again." A password server signs in again and mints
  /// once more.
  Future<Result<String>> ticket() async {
    final hadTokens = keeper.secrets.hasTokens;
    final first = await auth.mintTicket();
    if (first case Err(
      :final failure,
    ) when failure.kind == FailureKind.unauthorized) {
      if (hadTokens) {
        return keeper.secrets.hasTokens ? first : _signInAgain;
      }
      return switch (await keeper.renew()) {
        Renewal.renewed => auth.mintTicket(),
        Renewal.lapsed => _signInAgain,
        Renewal.unavailable => first,
      };
    }
    return first;
  }

  static const _signInAgain = Err<String>(
    IrisFailure(
      FailureKind.unauthorized,
      message: 'Sign in again.',
      endpoint: '/api/auth/ws-ticket',
    ),
  );

  Future<void> clearSession() => _jar.deleteAll();

  void close() {
    client.close();
    unawaited(keeper.close());
  }
}

/// Puts the browser sign-in's access token on every request and, when the
/// dashboard answers 401 to one, renews once and retries it once.
///
/// `/auth/` paths are skipped: they are the sign-in calls themselves, and the
/// refresh call must neither carry a token nor recurse into a renewal.
final class _BearerInterceptor extends Interceptor {
  _BearerInterceptor(this._dio, this._keeper);

  static const _carried = 'iris.bearer';
  static const _retried = 'iris.bearer.retried';

  final Dio _dio;
  final SignInKeeper _keeper;

  static bool _skips(RequestOptions options) =>
      options.path.startsWith('/auth/');

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    if (!_skips(options)) {
      final token = await _keeper.bearer();
      if (token != null) {
        options.headers['Authorization'] = 'Bearer $token';
        options.extra[_carried] = true;
      } else {
        options.headers.remove('Authorization');
        options.extra.remove(_carried);
      }
    }
    handler.next(options);
  }

  @override
  Future<void> onResponse(
    Response<dynamic> response,
    ResponseInterceptorHandler handler,
  ) async {
    final options = response.requestOptions;
    if (response.statusCode != 401 ||
        options.extra[_carried] != true ||
        options.extra[_retried] == true) {
      handler.next(response);
      return;
    }
    if (await _keeper.renew() != Renewal.renewed) {
      handler.next(response);
      return;
    }
    // A copy, so the first attempt's options stay as they were sent.
    final retry = options.copyWith(
      headers: Map.of(options.headers),
      extra: {...options.extra, _retried: true},
    );
    try {
      handler.resolve(await _dio.fetch<dynamic>(retry));
    } on DioException catch (error) {
      handler.reject(error);
    }
  }
}
