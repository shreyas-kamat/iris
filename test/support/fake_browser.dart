/// A stand-in for the system browser in browser sign-in tests.
library;

import 'dart:async';
import 'dart:io';

import 'package:iris/data/net/browser_sign_in.dart';

/// The default `dart:io` behaviour, for use inside a test binding's mock.
final class _RealHttp extends HttpOverrides {}

/// A browser driven by the test: [onOpen] plays the user and the provider.
final class FakeBrowser implements BrowserPresenter {
  FakeBrowser(this.onOpen);

  /// A user who signs in at once: the browser goes back to the redirect
  /// address with [code] and the state it was given, then stays until Iris
  /// closes it.
  FakeBrowser.returning({String code = 'gw1'})
    : onOpen = ((url, self) async {
        final redirect = Uri.parse(url.queryParameters['redirect_uri']!);
        // The loopback server is real, and a widget test's binding turns every
        // `HttpClient` into one that answers 400, so ask for an unmocked one.
        await HttpOverrides.runWithHttpOverrides(() async {
          final client = HttpClient();
          try {
            final request = await client.getUrl(
              redirect.replace(
                queryParameters: {
                  'code': code,
                  'state': url.queryParameters['state'],
                },
              ),
            );
            await (await request.close()).drain<void>();
          } finally {
            client.close(force: true);
          }
        }, _RealHttp());
        return self.untilClosed;
      });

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
