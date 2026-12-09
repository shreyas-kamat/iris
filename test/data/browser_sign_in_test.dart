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

import 'package:flutter_test/flutter_test.dart';
import 'package:iris/core/failure.dart';
import 'package:iris/data/net/browser_sign_in.dart';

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
}
