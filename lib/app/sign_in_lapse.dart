/// What the app does when a browser sign-in ends: tells the person if it can, and starts the new sign-in when they
/// tap the notification.
///
/// The Android push service posts its own notice while it holds the stream, so this posts only where nothing else
/// will: with the app in the background and push off. With the app on screen, the link-status screen already says
/// it and has the button.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/logging.dart';
import '../core/result.dart';
import '../data/net/server_config.dart';
import '../data/push/android_push_task.dart';
import '../data/push/push_intents.dart';
import 'providers.dart';

/// Posts and withdraws the "sign in again" notification for the servers the repository reports.
final class SignInLapseNotifier {
  SignInLapseNotifier({
    required Stream<ServerConfig> lapses,
    required Stream<ServerConfig> ended,
    required NotificationPoster poster,
    required bool Function() resumed,
    required bool Function(ServerConfig server) serviceCovers,
  }) : _poster = poster,
       _resumed = resumed,
       _serviceCovers = serviceCovers {
    _subscriptions = [lapses.listen(_onLapse), ended.listen(_onEnded)];
  }

  static const _log = IrisLog('auth');

  final NotificationPoster _poster;
  final bool Function() _resumed;

  /// Whether the push service has the stream for this server, and so posts the notice itself.
  final bool Function(ServerConfig server) _serviceCovers;
  late final List<StreamSubscription<ServerConfig>> _subscriptions;

  Future<void> _onLapse(ServerConfig server) async {
    if (_resumed() || _serviceCovers(server)) return;
    try {
      await _poster.show(signInPost(server));
    } on Object catch (error) {
      _log.warn('could not post the sign-in notice', data: error.runtimeType);
    }
  }

  /// Withdrawn whoever posted it: the service and this share a tag.
  Future<void> _onEnded(ServerConfig server) async {
    try {
      await _poster.cancel(signInTag(server));
    } on Object catch (error) {
      _log.warn(
        'could not withdraw the sign-in notice',
        data: error.runtimeType,
      );
    }
  }

  void dispose() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
  }
}

/// A tap on the "sign in again" notification: switch to that server and open the browser. Null when the tap names
/// nothing Iris still has.
Future<Result<void>?> signInFromTap(Ref ref, PushTap tap) async {
  final id = tap.serverId;
  if (id == null) return null;
  final repository = ref.read(serverRepositoryProvider);
  final servers = await repository.listServers();
  final server = servers.where((s) => s.id == id).firstOrNull;
  if (server == null) return null;
  if (ref.read(activeServerIdProvider) != id) {
    ref.read(activeServerIdProvider.notifier).select(id);
  }
  return repository.reauthorize(
    server,
    browser: ref.read(browserSignInProvider),
  );
}
