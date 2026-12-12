/// The Dart side of `iris/browser_sign_in` (native side mocked): what each
/// answer from the platform means to the sign-in flow, and that closing asks
/// the platform to close.
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/data/net/browser_channel.dart';
import 'package:iris/data/net/browser_sign_in.dart';

const _channel = MethodChannel('iris/browser_sign_in');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final calls = <MethodCall>[];
  late Object? Function(MethodCall call) answer;

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
          calls.add(call);
          return answer(call);
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  const presenter = PlatformBrowserPresenter();
  final url = Uri.parse(
    'https://hermes.example/auth/native/authorize?provider=github&state=s',
  );

  test('open maps closed, dismissed and browser_failed', () async {
    answer = (_) => 'closed';
    expect(await presenter.open(url), BrowserOutcome.closed);
    expect(calls.single.method, 'open');
    expect(calls.single.arguments, {'url': url.toString()});

    answer = (_) => 'dismissed';
    expect(await presenter.open(url), BrowserOutcome.dismissed);

    // Anything the flow does not know counts as the user leaving.
    answer = (_) => null;
    expect(await presenter.open(url), BrowserOutcome.dismissed);

    answer = (_) => throw PlatformException(code: 'browser_failed');
    await expectLater(
      presenter.open(url),
      throwsA(
        isA<PlatformException>().having(
          (e) => e.code,
          'code',
          'browser_failed',
        ),
      ),
    );
  });

  test('close invokes close', () async {
    answer = (_) => null;
    await presenter.close();
    expect(calls.single.method, 'close');
    expect(calls.single.arguments, isNull);
  });
}
