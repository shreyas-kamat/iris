/// Signing in to a dashboard through the system browser (RFC 8252).
///
/// Hermes' native flow is PKCE plus a loopback redirect: Iris opens the
/// dashboard's authorize page in a real browser, the identity provider does its
/// own login there (passkeys, SSO, whatever it wants), and the dashboard sends
/// the browser back to `http://127.0.0.1:<port>/callback` with a one-time code.
/// Iris trades that code and the PKCE verifier for tokens.
///
/// Everything security-relevant stays here in Dart, where it is tested: the
/// verifier and `state`, the callback server and its checks. The platform side
/// only opens and closes the browser.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

import '../../core/failure.dart';
import '../../core/logging.dart';
import '../../core/result.dart';
import 'credentials.dart';
import 'dashboard_auth.dart';

/// 32 random bytes as base64url without padding: 43 characters, the shape RFC
/// 7636 asks for a verifier, and as unguessable for `state`.
String randomUrlSafe(Random random) => _base64UrlNoPad(
  List<int>.generate(32, (_) => random.nextInt(256), growable: false),
);

String _base64UrlNoPad(List<int> bytes) =>
    base64Url.encode(bytes).replaceAll('=', '');

/// A PKCE verifier and its S256 challenge. The challenge goes out in the
/// authorize address; the verifier never leaves Dart except to redeem the code,
/// so a code caught on the way back is useless to whoever caught it.
final class PkcePair {
  const PkcePair({required this.verifier, required this.challenge});

  factory PkcePair.generate(Random random) {
    final verifier = randomUrlSafe(random);
    return PkcePair(verifier: verifier, challenge: challengeFor(verifier));
  }

  final String verifier;
  final String challenge;

  /// `BASE64URL(SHA256(ASCII(verifier)))`, unpadded (RFC 7636 section 4.2).
  static String challengeFor(String verifier) =>
      _base64UrlNoPad(sha256.convert(ascii.encode(verifier)).bytes);

  @override
  String toString() => 'PkcePair(…)';
}

/// The dashboard's authorize page for one sign-in.
///
/// Appended to [base]'s path rather than replacing it, so a dashboard served
/// under a prefix (`https://host/hermes`) works.
Uri authorizeUri({
  required Uri base,
  required String provider,
  required String challenge,
  required Uri redirectUri,
  required String state,
}) {
  var prefix = base.path;
  while (prefix.endsWith('/')) {
    prefix = prefix.substring(0, prefix.length - 1);
  }
  return base.replace(
    path: '$prefix/auth/native/authorize',
    queryParameters: {
      'provider': provider,
      'code_challenge': challenge,
      'code_challenge_method': 'S256',
      'redirect_uri': redirectUri.toString(),
      'state': state,
    },
  );
}

/// What the browser brought back.
sealed class CallbackResult {
  const CallbackResult();
}

/// The one-time code to redeem.
final class CallbackCode extends CallbackResult {
  const CallbackCode(this.code);

  final String code;

  @override
  String toString() => 'CallbackCode(…)';
}

/// A callback that ends the sign-in without a code.
final class CallbackFailure extends CallbackResult {
  const CallbackFailure(this.failure);

  final IrisFailure failure;
}

const _callbackPath = '/callback';

const _securityCheck = IrisFailure(
  FailureKind.rejected,
  message: 'The sign-in response failed its security check.',
);

const _providerRefused = IrisFailure(
  FailureKind.rejected,
  message: 'The sign-in provider turned the request down.',
);

/// Reads a request to the loopback server.
///
/// Null when [requestUri] is not the callback path, so the receiver can ignore
/// a browser's favicon request. Otherwise the callback must carry exactly one
/// `state` equal to [expectedState] and exactly one non-empty `code`; an
/// `error` means the provider refused. Anything else fails the security check.
CallbackResult? parseCallback(Uri requestUri, {required String expectedState}) {
  if (requestUri.path != _callbackPath) return null;
  if (!_stateMatches(requestUri, expectedState)) {
    return const CallbackFailure(_securityCheck);
  }
  final query = requestUri.queryParametersAll;
  if (query.containsKey('error')) {
    return const CallbackFailure(_providerRefused);
  }
  final codes = query['code'] ?? const <String>[];
  if (codes.length != 1 || codes.single.isEmpty) {
    return const CallbackFailure(_securityCheck);
  }
  return CallbackCode(codes.single);
}

bool _stateMatches(Uri requestUri, String expected) {
  final states = requestUri.queryParametersAll['state'] ?? const <String>[];
  return states.length == 1 && _equalInConstantTime(states.single, expected);
}

/// Compares without stopping at the first difference, so how long a refused
/// guess takes says nothing about how close it was.
bool _equalInConstantTime(String a, String b) {
  final x = utf8.encode(a);
  final y = utf8.encode(b);
  if (x.length != y.length) return false;
  var diff = 0;
  for (var i = 0; i < x.length; i++) {
    diff |= x[i] ^ y[i];
  }
  return diff == 0;
}

/// The one-shot `127.0.0.1` server the browser is sent back to.
///
/// Any app on the phone can reach this port, so it answers as little as it
/// can: only `GET /callback`, and only a request carrying this sign-in's
/// `state` counts. Everything else is refused and the flow keeps waiting, so a
/// stray request can neither end the sign-in nor pose as its callback. The
/// first request with the right `state` ends it, code or not, and the server
/// closes.
final class LoopbackReceiver {
  LoopbackReceiver._(this._server, this._state, this._returnLink)
    : _port = _server.port {
    _subscription = _server.listen(
      _handle,
      onError: (Object _) {},
      cancelOnError: false,
    );
  }

  /// Binds a free port on the IPv4 loopback address. Never `localhost`: the
  /// dashboard refuses it, and it could resolve to another interface.
  static Future<LoopbackReceiver> bind({
    required String state,
    required bool returnLink,
  }) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return LoopbackReceiver._(server, state, returnLink);
  }

  final HttpServer _server;

  /// Kept so [redirectUri] still answers after the server has closed.
  final int _port;
  final String _state;
  final bool _returnLink;
  final _result = Completer<CallbackResult>();
  late final StreamSubscription<HttpRequest> _subscription;
  bool _closed = false;

  /// Where the dashboard must send the browser back.
  Uri get redirectUri => Uri(
    scheme: 'http',
    host: InternetAddress.loopbackIPv4.address,
    port: _port,
    path: _callbackPath,
  );

  /// Completes with the first callback that carries this sign-in's `state`.
  /// Never completes if [close] comes first.
  Future<CallbackResult> get result => _result.future;

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    final parsed = request.method == 'GET'
        ? parseCallback(request.uri, expectedState: _state)
        : null;
    if (_closed || parsed == null) {
      await _answer(response, HttpStatus.notFound, null);
      return;
    }
    if (!_stateMatches(request.uri, _state)) {
      await _answer(response, HttpStatus.badRequest, null);
      return;
    }
    _closed = true;
    final signedIn = parsed is CallbackCode;
    await _answer(
      response,
      signedIn ? HttpStatus.ok : HttpStatus.badRequest,
      signedIn ? _signedInPage : _notSignedInPage,
    );
    if (!_result.isCompleted) _result.complete(parsed);
    // The answer is already sent, so forcing drops only connections the
    // browser (or anyone else) kept open hoping to send another request.
    await _shutDown();
  }

  Future<void> _answer(HttpResponse response, int status, String? page) async {
    try {
      response
        ..statusCode = status
        ..persistentConnection = false
        ..headers.set(HttpHeaders.cacheControlHeader, 'no-store')
        ..headers.contentType = page == null
            ? ContentType.text
            : ContentType.html;
      if (page != null) response.write(page);
      await response.close();
    } on Object {
      // The browser went away mid-answer; nothing to tell it.
    }
  }

  String get _signedInPage =>
      _page('Signed in. You can return to Iris.', returnLink: _returnLink);

  String get _notSignedInPage => _page(
    "Sign-in didn't finish. You can return to Iris.",
    returnLink: _returnLink,
  );

  /// The pages carry no code, token or `state`: the browser keeps its history.
  static String _page(String message, {required bool returnLink}) {
    final link = returnLink
        ? '<p><a href="iris://signed-in">Return to Iris</a></p>'
        : '';
    return '<!doctype html><html><head><meta charset="utf-8">'
        '<meta name="viewport" content="width=device-width, initial-scale=1">'
        '<title>Iris</title></head>'
        '<body style="font-family: sans-serif; text-align: center; '
        'padding: 3em 1em;"><p>$message</p>$link</body></html>';
  }

  /// Stops listening and frees the port. The [result] stays pending if no
  /// callback came; the flow decides what that means.
  Future<void> close() async {
    _closed = true;
    await _shutDown();
  }

  Future<void> _shutDown() async {
    await _subscription.cancel();
    await _server.close(force: true);
  }
}

/// How the browser went away.
enum BrowserOutcome {
  /// The user closed it (or the platform reports it so).
  dismissed,

  /// Iris closed it.
  closed,
}

/// Opens and closes the system browser for one sign-in. The only part of the
/// flow that is native; see `PlatformBrowserPresenter`.
abstract interface class BrowserPresenter {
  /// Shows [url] and completes when the browser goes away. Throws (a
  /// `PlatformException`, typically) if it cannot be shown at all.
  Future<BrowserOutcome> open(Uri url);

  /// Closes the browser if it is still showing.
  Future<void> close();
}

/// Opens a [LoopbackReceiver]; replaceable so a test can hold the receiver.
typedef LoopbackBinder =
    Future<LoopbackReceiver> Function({
      required String state,
      required bool returnLink,
    });

/// One browser sign-in, from opening the authorize page to a token set.
///
/// Nothing is stored here: the caller proves the tokens (a ticket mint) and
/// only then keeps them.
final class BrowserSignIn {
  BrowserSignIn({
    required BrowserPresenter browser,
    Random? random,
    this.timeout = const Duration(minutes: 10),
    this.lateCallbackWait = const Duration(seconds: 2),
    LoopbackBinder? bind,
  }) : _browser = browser,
       _random = random ?? Random.secure(),
       _bind = bind ?? LoopbackReceiver.bind;

  static const _log = IrisLog('auth');

  final BrowserPresenter _browser;
  final Random _random;
  final LoopbackBinder _bind;

  /// How long the user has to finish signing in: the dashboard's own pending
  /// window, after which the code could not be redeemed anyway.
  final Duration timeout;

  /// How long to keep listening after the browser goes away without a code.
  /// The redirect and the close race: iOS reports the sheet cancelled as Iris
  /// closes it, and the callback can land a moment after.
  final Duration lateCallbackWait;

  static const _couldNotOpen = "The sign-in page couldn't open.";

  /// Signs in to the dashboard at [base] with [provider] and returns the
  /// tokens, or a failure in words the connect screen can show as they are.
  Future<Result<TokenSet>> run({
    required DashboardAuth auth,
    required Uri base,
    required String provider,
  }) async {
    final pkce = PkcePair.generate(_random);
    final state = randomUrlSafe(_random);
    final LoopbackReceiver receiver;
    try {
      receiver = await _bind(state: state, returnLink: Platform.isAndroid);
    } on Object catch (error, stackTrace) {
      _log.warn('loopback bind failed');
      return Err(
        IrisFailure(
          FailureKind.unknown,
          message: _couldNotOpen,
          cause: error,
          stackTrace: stackTrace,
        ),
      );
    }
    try {
      final code = await _code(
        receiver,
        authorizeUri(
          base: base,
          provider: provider,
          challenge: pkce.challenge,
          redirectUri: receiver.redirectUri,
          state: state,
        ),
      );
      if (code case Err(:final failure)) {
        _log.info('browser sign-in ended: ${failure.kind.name}');
        return Err(failure);
      }
      return auth.redeem(code: code.valueOrNull!, verifier: pkce.verifier);
    } finally {
      await receiver.close();
    }
  }

  /// Opens the browser and waits for whichever comes first: the callback, the
  /// browser going away, or the timeout. Closes the browser unless it is
  /// already gone.
  Future<Result<String>> _code(LoopbackReceiver receiver, Uri url) async {
    final done = Completer<Result<String>>();
    var browserGone = false;
    void finish(Result<String> result) {
      if (!done.isCompleted) done.complete(result);
    }

    Result<String> fromCallback(CallbackResult callback) => switch (callback) {
      CallbackCode(:final code) => Ok(code),
      CallbackFailure(:final failure) => Err(failure),
    };

    unawaited(
      receiver.result.then((callback) => finish(fromCallback(callback))),
    );
    unawaited(
      Future.sync(() => _browser.open(url)).then(
        (_) async {
          browserGone = true;
          // Gone without a code yet: it may still be on its way.
          final late = await Future.any<CallbackResult?>([
            receiver.result,
            Future<CallbackResult?>.delayed(lateCallbackWait),
          ]);
          finish(
            late == null
                ? const Err(
                    IrisFailure(
                      FailureKind.cancelled,
                      message: 'Sign-in was cancelled.',
                    ),
                  )
                : fromCallback(late),
          );
        },
        onError: (Object error, StackTrace stackTrace) {
          browserGone = true;
          _log.warn('browser did not open');
          finish(
            Err(
              IrisFailure(
                FailureKind.unknown,
                message: _couldNotOpen,
                cause: error,
                stackTrace: stackTrace,
              ),
            ),
          );
        },
      ),
    );
    final timer = Timer(
      timeout,
      () => finish(
        const Err(
          IrisFailure(
            FailureKind.timeout,
            message: 'Sign-in took too long. Try again.',
          ),
        ),
      ),
    );
    try {
      return await done.future;
    } finally {
      timer.cancel();
      if (!browserGone) {
        try {
          await _browser.close();
        } on Object {
          _log.warn('browser did not close');
        }
      }
    }
  }
}
