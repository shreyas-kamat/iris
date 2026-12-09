/// The security core of browser sign-in: PKCE values, the authorize address,
/// and the one-shot loopback server the browser returns to.
///
/// The loopback port is reachable by every app on the phone, so the receiver
/// cases matter most: a stray or hostile request must neither end the flow nor
/// be taken for the real callback.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/core/failure.dart';
import 'package:iris/data/net/browser_sign_in.dart';
import 'package:iris/data/net/server_config.dart';
import 'package:iris/data/net/server_connection.dart';

import '../support/fake_http.dart';

void main() {
  group('PKCE', () {
    test('the challenge of the RFC 7636 example verifier', () {
      expect(
        PkcePair.challengeFor('dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk'),
        'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM',
      );
    });

    test('random values are 43 url-safe characters', () {
      final random = Random(7);
      final pair = PkcePair.generate(random);
      final state = randomUrlSafe(random);
      final urlSafe = RegExp(r'^[A-Za-z0-9_-]{43}$');
      expect(pair.verifier, matches(urlSafe));
      expect(pair.challenge, matches(urlSafe));
      expect(state, matches(urlSafe));
      expect(pair.challenge, PkcePair.challengeFor(pair.verifier));
      expect(state, isNot(pair.verifier));
    });
  });

  test('the authorize uri carries every parameter and keeps a path prefix', () {
    final redirect = Uri.parse('http://127.0.0.1:5123/callback');
    final uri = authorizeUri(
      base: Uri.parse('https://h.example/hermes'),
      provider: 'nous',
      challenge: 'ch',
      redirectUri: redirect,
      state: 'st',
    );
    expect(uri.scheme, 'https');
    expect(uri.host, 'h.example');
    expect(uri.path, '/hermes/auth/native/authorize');
    expect(uri.queryParameters, {
      'provider': 'nous',
      'code_challenge': 'ch',
      'code_challenge_method': 'S256',
      'redirect_uri': 'http://127.0.0.1:5123/callback',
      'state': 'st',
    });
    expect(
      authorizeUri(
        base: Uri.parse('https://h.example/'),
        provider: 'nous',
        challenge: 'ch',
        redirectUri: redirect,
        state: 'st',
      ).path,
      '/auth/native/authorize',
    );
  });

  group('parseCallback', () {
    const securityCheck = 'The sign-in response failed its security check.';

    IrisFailure failureOf(CallbackResult? result) =>
        (result! as CallbackFailure).failure;

    test('a matching state and one code is the code', () {
      final result = parseCallback(
        Uri.parse('/callback?code=abc&state=s1'),
        expectedState: 's1',
      );
      expect(result, isA<CallbackCode>());
      expect((result! as CallbackCode).code, 'abc');
    });

    test('a wrong state fails the security check', () {
      final result = parseCallback(
        Uri.parse('/callback?code=abc&state=other'),
        expectedState: 's1',
      );
      expect(failureOf(result).message, securityCheck);
    });

    test('an error parameter means the provider turned it down', () {
      final result = parseCallback(
        Uri.parse('/callback?error=access_denied&state=s1'),
        expectedState: 's1',
      );
      expect(
        failureOf(result).message,
        'The sign-in provider turned the request down.',
      );
    });

    test('a repeated code fails the security check', () {
      final result = parseCallback(
        Uri.parse('/callback?code=a&code=b&state=s1'),
        expectedState: 's1',
      );
      expect(failureOf(result).message, securityCheck);
    });

    test('a repeated state fails the security check', () {
      final result = parseCallback(
        Uri.parse('/callback?code=a&state=s1&state=s1'),
        expectedState: 's1',
      );
      expect(failureOf(result).message, securityCheck);
    });

    test('an empty code fails the security check', () {
      final result = parseCallback(
        Uri.parse('/callback?code=&state=s1'),
        expectedState: 's1',
      );
      expect(failureOf(result).message, securityCheck);
    });

    test('another path is not the callback', () {
      expect(
        parseCallback(Uri.parse('/favicon.ico'), expectedState: 's1'),
        isNull,
      );
    });
  });

  group('receiver', () {
    late HttpClient client;

    setUp(() => client = HttpClient());
    tearDown(() => client.close(force: true));

    Future<(int, String)> send(Uri uri, {String method = 'GET'}) async {
      final request = await client.openUrl(method, uri);
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      return (response.statusCode, body);
    }

    test(
      'the receiver redirect uri is 127.0.0.1 with a port and /callback',
      () async {
        final receiver = await LoopbackReceiver.bind(
          state: 's1',
          returnLink: false,
        );
        addTearDown(receiver.close);
        final uri = receiver.redirectUri;
        expect(uri.scheme, 'http');
        expect(uri.host, '127.0.0.1');
        expect(uri.port, greaterThan(0));
        expect(uri.path, '/callback');
        expect(uri.query, isEmpty);
      },
    );

    test(
      'a valid GET completes with the code and answers the signed-in page',
      () async {
        final receiver = await LoopbackReceiver.bind(
          state: 's1',
          returnLink: true,
        );
        addTearDown(receiver.close);
        final (status, body) = await send(
          receiver.redirectUri.replace(
            queryParameters: {'code': 'the-code', 'state': 's1'},
          ),
        );
        expect(status, 200);
        expect(body, contains('Signed in. You can return to Iris.'));
        expect(body, contains('<a href="iris://signed-in">Return to Iris</a>'));
        expect(body, isNot(contains('the-code')));
        final result = await receiver.result;
        expect((result as CallbackCode).code, 'the-code');
      },
    );

    test('the page has no return link unless asked', () async {
      final receiver = await LoopbackReceiver.bind(
        state: 's1',
        returnLink: false,
      );
      addTearDown(receiver.close);
      final (_, body) = await send(
        receiver.redirectUri.replace(
          queryParameters: {'code': 'c', 'state': 's1'},
        ),
      );
      expect(body, contains('Signed in. You can return to Iris.'));
      expect(body, isNot(contains('iris://')));
    });

    test(
      'wrong path and wrong method are ignored and the flow keeps waiting',
      () async {
        final receiver = await LoopbackReceiver.bind(
          state: 's1',
          returnLink: false,
        );
        addTearDown(receiver.close);
        var done = false;
        unawaited(receiver.result.then((_) => done = true));
        final valid = receiver.redirectUri.replace(
          queryParameters: {'code': 'c', 'state': 's1'},
        );

        expect((await send(valid, method: 'POST')).$1, 404);
        expect((await send(valid.replace(path: '/x'))).$1, 404);
        // A wrong state on the right path is someone else's request, not the
        // browser's: refused, and the real callback can still arrive.
        expect(
          (await send(
            valid.replace(queryParameters: {'code': 'evil', 'state': 'guess'}),
          )).$1,
          400,
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(done, isFalse);

        expect((await send(valid)).$1, 200);
        expect(((await receiver.result) as CallbackCode).code, 'c');
      },
    );

    test(
      'a provider error with the right state ends the flow as a failure',
      () async {
        final receiver = await LoopbackReceiver.bind(
          state: 's1',
          returnLink: false,
        );
        addTearDown(receiver.close);
        final (_, body) = await send(
          receiver.redirectUri.replace(
            queryParameters: {'error': 'access_denied', 'state': 's1'},
          ),
        );
        expect(body, isNot(contains('Signed in.')));
        final result = await receiver.result;
        expect(
          (result as CallbackFailure).failure.message,
          'The sign-in provider turned the request down.',
        );
      },
    );

    test('a second callback after completion is refused', () async {
      final receiver = await LoopbackReceiver.bind(
        state: 's1',
        returnLink: false,
      );
      addTearDown(receiver.close);
      final valid = receiver.redirectUri.replace(
        queryParameters: {'code': 'c', 'state': 's1'},
      );
      expect((await send(valid)).$1, 200);
      await receiver.result;
      await expectLater(send(valid), throwsA(isA<SocketException>()));
    });

    test(
      'close before a callback completes nothing and frees the port',
      () async {
        final receiver = await LoopbackReceiver.bind(
          state: 's1',
          returnLink: false,
        );
        var done = false;
        unawaited(
          receiver.result.then((_) => done = true, onError: (_) => done = true),
        );
        final port = receiver.redirectUri.port;
        await receiver.close();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(done, isFalse);
        final again = await ServerSocket.bind(
          InternetAddress.loopbackIPv4,
          port,
        );
        await again.close();
      },
    );
  });

  group('flow', () {
    late FakeHttp http;
    late ServerConnection connection;
    late HttpClient client;
    final base = Uri.parse('https://h.example');

    setUp(() {
      http = FakeHttp();
      connection = ServerConnection.create(
        const ServerConfig(id: 's', baseUrl: 'https://h.example', label: 'H'),
        adapter: http,
      );
      client = HttpClient();
    });

    tearDown(() {
      connection.close();
      client.close(force: true);
    });

    void tokensOk({void Function()? onRedeem}) =>
        http.on('POST', '/auth/native/token', (_) {
          onRedeem?.call();
          return FakeReply.json({
            'access_token': 'at1',
            'refresh_token': 'rt1',
            'token_type': 'Bearer',
            'expires_at': 1767225600,
            'provider': 'nous',
          });
        });

    /// What the dashboard does at the end of the provider's login: sends the
    /// browser to the redirect address with a code and the same state.
    Future<void> returnFromProvider(
      Uri authorize, {
      String code = 'gw1',
    }) async {
      final redirect = Uri.parse(authorize.queryParameters['redirect_uri']!);
      final request = await client.getUrl(
        redirect.replace(
          queryParameters: {
            'code': code,
            'state': authorize.queryParameters['state'],
          },
        ),
      );
      await (await request.close()).drain<void>();
    }

    test('a code redeems and returns the token set', () async {
      tokensOk();
      final browser = FakeBrowser((url, self) async {
        await returnFromProvider(url);
        return self.untilClosed;
      });
      final result = await BrowserSignIn(
        browser: browser,
      ).run(auth: connection.auth, base: base, provider: 'nous');

      expect(result.valueOrNull?.accessToken, 'at1');
      final authorize = browser.opened.single;
      expect(authorize.path, '/auth/native/authorize');
      expect(authorize.queryParameters['provider'], 'nous');
      final sent = http.to('/auth/native/token').single.data as Map;
      expect(sent['code'], 'gw1');
      expect(
        PkcePair.challengeFor(sent['code_verifier'] as String),
        authorize.queryParameters['code_challenge'],
      );
    });

    test('the browser is closed when the code arrives', () async {
      var closesAtRedeem = -1;
      late FakeBrowser browser;
      tokensOk(onRedeem: () => closesAtRedeem = browser.closes);
      browser = FakeBrowser((url, self) async {
        await returnFromProvider(url);
        return self.untilClosed;
      });
      await BrowserSignIn(
        browser: browser,
      ).run(auth: connection.auth, base: base, provider: 'nous');
      expect(closesAtRedeem, 1);
    });

    test('a dismissal after the code still signs in', () async {
      tokensOk();
      // iOS reports the sheet as cancelled while the callback is still on
      // its way: the browser says "dismissed" before the receiver has the
      // code.
      final browser = FakeBrowser((url, self) async {
        unawaited(returnFromProvider(url));
        return BrowserOutcome.dismissed;
      });
      final result = await BrowserSignIn(
        browser: browser,
      ).run(auth: connection.auth, base: base, provider: 'nous');
      expect(result.valueOrNull?.accessToken, 'at1');
    });

    test('a dismissal with no code is cancelled after the wait', () async {
      tokensOk();
      final browser = FakeBrowser(
        (url, self) async => BrowserOutcome.dismissed,
      );
      final watch = Stopwatch()..start();
      final result = await BrowserSignIn(
        browser: browser,
        lateCallbackWait: const Duration(milliseconds: 200),
      ).run(auth: connection.auth, base: base, provider: 'nous');
      expect(watch.elapsedMilliseconds, greaterThanOrEqualTo(190));
      expect(result.failureOrNull?.kind, FailureKind.cancelled);
      expect(result.failureOrNull?.message, 'Sign-in was cancelled.');
      expect(http.to('/auth/native/token'), isEmpty);
    });

    test('the late-callback wait is 2 s by default', () {
      expect(
        BrowserSignIn(
          browser: FakeBrowser((_, s) => s.untilClosed),
        ).lateCallbackWait,
        const Duration(seconds: 2),
      );
    });

    test(
      'running out of time fails, closes the browser and the receiver',
      () async {
        late LoopbackReceiver receiver;
        final browser = FakeBrowser((url, self) => self.untilClosed);
        final result = await BrowserSignIn(
          browser: browser,
          timeout: const Duration(milliseconds: 150),
          bind: ({required state, required returnLink}) async => receiver =
              await LoopbackReceiver.bind(state: state, returnLink: returnLink),
        ).run(auth: connection.auth, base: base, provider: 'nous');

        expect(result.failureOrNull?.kind, FailureKind.timeout);
        expect(
          result.failureOrNull?.message,
          'Sign-in took too long. Try again.',
        );
        expect(browser.closes, 1);
        await expectLater(
          client.getUrl(receiver.redirectUri),
          throwsA(isA<SocketException>()),
        );
      },
    );

    test('the flow waits ten minutes by default', () {
      expect(
        BrowserSignIn(browser: FakeBrowser((_, s) => s.untilClosed)).timeout,
        const Duration(minutes: 10),
      );
    });

    test(
      'a browser that will not open fails with "The sign-in page couldn\'t open."',
      () async {
        final browser = FakeBrowser(
          (url, self) => throw PlatformException(code: 'no_browser'),
        );
        final result = await BrowserSignIn(
          browser: browser,
        ).run(auth: connection.auth, base: base, provider: 'nous');
        expect(
          result.failureOrNull?.message,
          "The sign-in page couldn't open.",
        );
      },
    );

    test('a rejected code fails and stores nothing', () async {
      http.on(
        'POST',
        '/auth/native/token',
        (_) => FakeReply.json({'detail': 'invalid'}, status: 400),
      );
      final browser = FakeBrowser((url, self) async {
        await returnFromProvider(url);
        return self.untilClosed;
      });
      final result = await BrowserSignIn(
        browser: browser,
      ).run(auth: connection.auth, base: base, provider: 'nous');
      expect(
        result.failureOrNull?.message,
        "The dashboard didn't accept the sign-in. Try again.",
      );
      expect(http.to('/auth/native/token'), hasLength(1));
    });

    test('a provider refusal ends the flow without redeeming', () async {
      final browser = FakeBrowser((url, self) async {
        final redirect = Uri.parse(url.queryParameters['redirect_uri']!);
        final request = await client.getUrl(
          redirect.replace(
            queryParameters: {
              'error': 'access_denied',
              'state': url.queryParameters['state'],
            },
          ),
        );
        await (await request.close()).drain<void>();
        return self.untilClosed;
      });
      final result = await BrowserSignIn(
        browser: browser,
      ).run(auth: connection.auth, base: base, provider: 'nous');
      expect(
        result.failureOrNull?.message,
        'The sign-in provider turned the request down.',
      );
      expect(browser.closes, 1);
      expect(http.to('/auth/native/token'), isEmpty);
    });
  });
}

/// A browser driven by the test: [onOpen] plays the user and the provider.
final class FakeBrowser implements BrowserPresenter {
  FakeBrowser(this.onOpen);

  final Future<BrowserOutcome> Function(Uri url, FakeBrowser self) onOpen;
  final List<Uri> opened = [];
  int closes = 0;
  final _closed = Completer<BrowserOutcome>();

  /// Completes when Iris closes the browser, as the real sheet does.
  Future<BrowserOutcome> get untilClosed => _closed.future;

  @override
  Future<BrowserOutcome> open(Uri url) {
    opened.add(url);
    return onOpen(url, this);
  }

  @override
  Future<void> close() async {
    closes++;
    if (!_closed.isCompleted) _closed.complete(BrowserOutcome.closed);
  }
}
