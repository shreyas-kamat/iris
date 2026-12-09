/// The native half of browser sign-in: open and close the system browser.
///
/// iOS shows an `ASWebAuthenticationSession`, Android a Custom Tab. Neither
/// side sees the code, the verifier or the tokens; those stay in Dart
/// (`browser_sign_in.dart`).
library;

import 'package:flutter/services.dart';

import 'browser_sign_in.dart';

/// [BrowserPresenter] over the `iris/browser_sign_in` channel.
final class PlatformBrowserPresenter implements BrowserPresenter {
  const PlatformBrowserPresenter([
    this._channel = const MethodChannel('iris/browser_sign_in'),
  ]);

  final MethodChannel _channel;

  /// `open {url}` answers `closed` when Iris closed the browser and
  /// `dismissed` when the user did; anything else counts as dismissed, which
  /// the flow treats as cancelled unless a code is already arriving.
  @override
  Future<BrowserOutcome> open(Uri url) async {
    final answer = await _channel.invokeMethod<String>('open', {
      'url': url.toString(),
    });
    return answer == 'closed'
        ? BrowserOutcome.closed
        : BrowserOutcome.dismissed;
  }

  @override
  Future<void> close() => _channel.invokeMethod<void>('close');
}
