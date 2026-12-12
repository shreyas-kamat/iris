/// Decides when a running reply has stopped because the server went away.
///
/// Long tool steps are silent, so silence alone proves nothing: after
/// [ServerOfflineWatch.silence] with no event, the gateway is pinged, and only
/// a failed or unanswered ping marks the chat. A dropped link during a reply
/// marks at once. One mark per outage: nothing more until the link is back.
library;

import 'dart:async';

import '../../core/failure.dart';
import '../../core/result.dart';

final class ServerOfflineWatch {
  ServerOfflineWatch({
    required Future<Result<void>> Function() ping,
    required void Function() onOffline,
    this.silence = const Duration(seconds: 45),
    this.pingTimeout = const Duration(seconds: 10),
  }) : _ping = ping,
       _onOffline = onOffline;

  final Future<Result<void>> Function() _ping;
  final void Function() _onOffline;

  /// How long a reply may be quiet before the server is asked.
  final Duration silence;

  /// How long the server has to answer that.
  final Duration pingTimeout;

  /// Between a turn starting and ending: the only time anything is checked.
  bool _armed = false;

  /// Marked for this outage; nothing more until the link is back.
  bool _marked = false;
  bool _disposed = false;
  Timer? _timer;

  /// Bumped whenever an in-flight ping's answer stops mattering.
  int _generation = 0;

  /// A reply began (sent, or found running on resume).
  void turnStarted() {
    _armed = true;
    _restart();
  }

  /// Something arrived for the reply: the server is there.
  void eventSeen() {
    if (!_armed) return;
    _generation++;
    _restart();
  }

  void turnEnded() {
    _armed = false;
    _generation++;
    _timer?.cancel();
  }

  /// The live link dropped. Mid-reply that is an outage in itself.
  void linkLost() {
    if (_armed) _mark();
  }

  void linkBack() => _marked = false;

  void dispose() {
    _disposed = true;
    _generation++;
    _timer?.cancel();
  }

  void _restart() {
    _timer?.cancel();
    if (!_armed || _marked || _disposed) return;
    _timer = Timer(silence, () => unawaited(_check()));
  }

  Future<void> _check() async {
    final generation = ++_generation;
    // Widened first: a ping may hand back a future of `Ok` or `Err` alone,
    // which could not then complete with the timeout's failure.
    final answer = await _ping()
        .then<Result<void>>((result) => result)
        .timeout(
          pingTimeout,
          onTimeout: () => const Err(IrisFailure(FailureKind.timeout)),
        );
    // A turn that ended, or an event that arrived, while asking settles it.
    if (generation != _generation || !_armed || _disposed) return;
    if (answer.isOk) {
      _restart();
    } else {
      _mark();
    }
  }

  void _mark() {
    if (_marked || _disposed) return;
    _marked = true;
    _generation++;
    _timer?.cancel();
    _onOffline();
  }
}
