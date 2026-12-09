/// What a server's secrets look like, and that they never print themselves.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:iris/core/json.dart';
import 'package:iris/data/net/credentials.dart';

void main() {
  const full = ServerSecrets(
    username: 'me',
    password: 'pw',
    accessClientId: 'abc.access',
    accessClientSecret: 'shh',
  );

  test('round-trips through JSON', () {
    expect(ServerSecrets.fromJson(Json.of(full.toJson())), full);
  });

  test('toString never contains a value', () {
    final text = full.toString();
    for (final secret in ['me', 'pw', 'abc.access', 'shh']) {
      expect(text, isNot(contains(secret)));
    }
  });

  test('a login needs both a username and a password', () {
    expect(const ServerSecrets(username: 'me').hasLogin, isFalse);
    expect(const ServerSecrets(password: 'pw').hasLogin, isFalse);
    expect(full.hasLogin, isTrue);
  });

  test('an Access token needs both halves, and yields both headers', () {
    expect(const ServerSecrets(accessClientId: 'a').hasAccessToken, isFalse);
    expect(full.accessHeaders, {
      'CF-Access-Client-Id': 'abc.access',
      'CF-Access-Client-Secret': 'shh',
    });
    expect(ServerSecrets.none.accessHeaders, isEmpty);
  });

  group('token set', () {
    final set = TokenSet(
      accessToken: 'at-secret',
      refreshToken: 'rt-secret',
      expiresAt: DateTime.utc(2026),
      provider: 'nous',
      userId: 'u1',
    );

    test('a token set round-trips through the keystore JSON', () {
      expect(TokenSet.fromJson(Json.of(set.toJson())), set);
      final secrets = ServerSecrets(
        accessClientId: 'abc.access',
        accessClientSecret: 'shh',
        tokens: set,
      );
      expect(ServerSecrets.fromJson(Json.of(secrets.toJson())), secrets);
    });

    test('fromWire reads epoch seconds as UTC', () {
      final read = TokenSet.fromWire(
        Json.of({
          'access_token': 'a',
          'refresh_token': 'r',
          'token_type': 'Bearer',
          'expires_at': 1767225600,
          'provider': 'nous',
          'user_id': 'u1',
        }),
      );
      expect(read!.expiresAt, DateTime.utc(2026));
      expect(read.expiresAt.isUtc, isTrue);
      expect(read.provider, 'nous');
      expect(read.userId, 'u1');
    });

    test('fromWire is null without a refresh token', () {
      expect(
        TokenSet.fromWire(
          Json.of({
            'access_token': 'a',
            'expires_at': 1767225600,
            'provider': 'nous',
          }),
        ),
        isNull,
      );
    });

    test('toString never prints a token', () {
      expect(set.toString(), isNot(contains('at-secret')));
      expect(set.toString(), isNot(contains('rt-secret')));
      expect(
        ServerSecrets(tokens: set).toString(),
        isNot(contains('at-secret')),
      );
    });

    test('expiresWithin compares against the given time', () {
      final now = DateTime.utc(2025, 12, 31, 23, 59);
      expect(set.expiresWithin(const Duration(seconds: 60), now), isTrue);
      expect(set.expiresWithin(const Duration(seconds: 30), now), isFalse);
    });

    test('withTokens drops the login and keeps the Access token', () {
      final next = full.withTokens(set);
      expect(next.tokens, set);
      expect(next.hasTokens, isTrue);
      expect(next.hasLogin, isFalse);
      expect(next.username, isNull);
      expect(next.password, isNull);
      expect(next.hasAccessToken, isTrue);
    });

    test('withLogin drops tokens', () {
      final next = full.withTokens(set).withLogin('me2', 'pw2');
      expect(next.tokens, isNull);
      expect(next.hasTokens, isFalse);
      expect(next.username, 'me2');
      expect(next.password, 'pw2');
      expect(next.hasAccessToken, isTrue);
    });

    test('tokens alone are not empty', () {
      expect(ServerSecrets(tokens: set).isEmpty, isFalse);
    });
  });
}
