/// Android push from the app's side: starts and stops the service's push connection with the person's switch, keeps
/// the server's registration fresh, relays the connection state to Settings, tells the service which chat is on
/// screen, and opens what a tapped notification is about.
///
/// The service's isolate does the rest on its own (`android_push_task.dart`), so notifications keep coming with the
/// app closed.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/logging.dart';
import '../data/net/server_config.dart';
import '../data/push/android_push_task.dart';
import '../data/push/foreground_arbiter.dart';
import '../data/push/foreground_driver.dart';
import '../data/push/ios_push_channel.dart';
import '../data/push/push_intents.dart';
import '../data/push/push_stream_client.dart';
import '../data/rpc/dashboard_session.dart';
import '../demo/demo_mode.dart';
import 'offline_providers.dart';
import 'providers.dart';
import 'push_providers.dart';
import 'push_router.dart';
import 'sign_in_lapse.dart';

/// What the service should do. [unknown] while the app cannot tell yet (no server chosen, the demo): the service is
/// left as it is, so a cold start does not stop and restart a connection that was fine.
sealed class PushWanted {
  const PushWanted();

  static const unknown = PushUnknown();
  static const off = PushOff();
}

final class PushUnknown extends PushWanted {
  const PushUnknown();
}

final class PushOff extends PushWanted {
  const PushOff();
}

final class PushOn extends PushWanted {
  const PushOn(this.config);

  final PushTaskConfig config;

  @override
  bool operator ==(Object other) => other is PushOn && other.config == config;

  @override
  int get hashCode => config.hashCode;
}

final pushWantedProvider = Provider<PushWanted>((ref) {
  if (ref.watch(demoModeProvider)) return PushWanted.unknown;
  final server = ref.watch(activeServerProvider);
  if (server == null) return PushWanted.unknown;
  if (!ref.watch(pushEnabledProvider)) return PushWanted.off;
  return PushOn(
    PushTaskConfig(
      server: server.toJson(),
      profile: ref.watch(activeProfileProvider),
      deviceId: ref.read(pushDeviceIdProvider),
    ),
  );
});

/// Read once by the app shell; does nothing off Android.
final pushHostProvider = Provider<PushHost>((ref) {
  final host = PushHost(ref);
  ref.onDispose(host.dispose);
  host.start();
  return host;
});

class PushHost {
  PushHost(this._ref);

  static const _log = IrisLog('push');

  final Ref _ref;
  PushWanted _applied = PushWanted.unknown;
  AppLifecycleListener? _lifecycle;
  bool _resumed = true;
  bool _started = false;
  SignInLapseNotifier? _lapseNotifier;

  /// The arbiter's push notice follows the state the service reports.
  ForegroundArbiter get _arbiter => foregroundArbiter;

  bool get _ios => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  void start() {
    if (_ios) return _startIos();
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    _started = true;
    try {
      FlutterForegroundTask.initCommunicationPort();
      FlutterForegroundTask.addTaskDataCallback(_onData);
    } on Object catch (error) {
      _log.warn('service messages unavailable', data: error.runtimeType);
    }
    _lifecycle = AppLifecycleListener(onStateChange: _onLifecycle);
    _ref
      ..listen<PushWanted>(
        pushWantedProvider,
        (_, next) => unawaited(_apply(next)),
        fireImmediately: true,
      )
      ..listen<String?>(foregroundChatProvider, (_, _) => _sendForeground())
      ..listen<AsyncValue<LinkState>>(activeLinkProvider, _onLink);
    unawaited(_listenForTaps());
  }

  /// iOS: APNs delivers, iOS shows. Iris asks for permission when push is on, keeps the token registered, and tells
  /// the native side which chat is on screen (`willPresent` hides that one's banner).
  void _startIos() {
    final channel = _ref.read(iosPushChannelProvider);
    if (channel == null) return;
    _lifecycle = AppLifecycleListener(onStateChange: _onLifecycle);
    unawaited(channel.attach());
    _ref
      ..listen<PushWanted>(
        pushWantedProvider,
        (_, next) => unawaited(_applyIos(channel, next)),
        fireImmediately: true,
      )
      ..listen<String?>(foregroundChatProvider, (_, _) => _sendForeground());
  }

  Future<void> _applyIos(IosPushChannel channel, PushWanted wanted) async {
    if (wanted is! PushOn || wanted == _applied) {
      if (wanted is PushOff) _applied = wanted;
      return;
    }
    _applied = wanted;
    // The system asks only the first time; after that this just registers with APNs, and the token arrives through
    // the channel (which registers it with the server).
    if (!await channel.requestPermission()) {
      _log.warn('notifications not allowed on this iPhone');
    }
    final controller = await _ref.read(pushControllerProvider.future);
    unawaited(controller?.sync());
  }

  void dispose() {
    _lifecycle?.dispose();
    _lapseNotifier?.dispose();
    if (!_started) return;
    FlutterForegroundTask.removeTaskDataCallback(_onData);
  }

  Future<void> _apply(PushWanted wanted) async {
    if (wanted is PushUnknown || wanted == _applied) return;
    _applied = wanted;
    switch (wanted) {
      case PushOn(:final config):
        await FlutterForegroundTask.saveData(
          key: PushTaskKeys.config,
          value: config.encode(),
        );
        // Registered again on every start: the server may have dropped the device, or its settings moved on.
        final controller = await _ref.read(pushControllerProvider.future);
        unawaited(controller?.sync());
        final state = _ref.read(pushConnectionProvider);
        await _arbiter.need(
          ServiceOwner.push,
          _noticeFor(
            state == PushConnection.off ? PushConnection.connecting : state,
          ),
        );
        FlutterForegroundTask.sendDataToTask({PushTaskMessages.reload: true});
      case PushOff():
        await FlutterForegroundTask.removeData(key: PushTaskKeys.config);
        FlutterForegroundTask.sendDataToTask({PushTaskMessages.reload: true});
        await _arbiter.release(ServiceOwner.push);
        _ref.read(pushConnectionProvider.notifier).set(PushConnection.off);
      case PushUnknown():
        return;
    }
  }

  void _onData(Object data) {
    if (data is! Map) return;
    if (data[PushTaskMessages.hello] == true) {
      FlutterForegroundTask.sendDataToTask({
        PushTaskMessages.holder: (_arbiter.shown ?? ServiceOwner.push).name,
        PushTaskMessages.foreground: _foreground,
      });
    }
    if (data[PushTaskMessages.notice] case final String sessionId) {
      unawaited(prioritiseSync(_ref, sessionId));
    }
    final state = PushConnection.fromWire(data[PushTaskMessages.state]);
    if (state != null) {
      _ref.read(pushConnectionProvider.notifier).set(state);
      if (state != PushConnection.off) {
        _arbiter.remember(ServiceOwner.push, _noticeFor(state));
      }
    }
  }

  /// The permanent notification's words, naming the server a sign-in prompt is about.
  ServiceNotice _noticeFor(PushConnection state) => serviceNoticeFor(
    state,
    server: _ref.read(activeServerProvider)?.label ?? 'your server',
  );

  /// The service stops its stream when the sign-in lapses. Once the link is live again the person has signed in, so
  /// it is told to start over (it reads the new tokens from the keystore).
  void _onLink(AsyncValue<LinkState>? _, AsyncValue<LinkState> next) {
    if (next.value?.phase == LinkPhase.live &&
        _ref.read(pushConnectionProvider) == PushConnection.needsSignIn) {
      FlutterForegroundTask.sendDataToTask({PushTaskMessages.reload: true});
    }
  }

  /// Push is on for [server]: the service holds its stream and posts the sign-in notice itself.
  bool _serviceCovers(ServerConfig server) {
    final wanted = _applied;
    return wanted is PushOn && wanted.config.serverConfig.id == server.id;
  }

  /// The chat on screen, only while the app itself is.
  String? get _foreground =>
      _resumed ? _ref.read(foregroundChatProvider) : null;

  void _sendForeground() {
    if (_ios) {
      unawaited(
        _ref.read(iosPushChannelProvider)?.setForegroundChat(_foreground),
      );
      return;
    }
    FlutterForegroundTask.sendDataToTask({
      PushTaskMessages.foreground: _foreground,
    });
  }

  void _onLifecycle(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (resumed == _resumed) return;
    _resumed = resumed;
    _sendForeground();
    if (resumed && !_ios) unawaited(_arbiter.resumed());
  }

  Future<void> _listenForTaps() async {
    final plugin = FlutterLocalNotificationsPlugin();
    try {
      await plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings(LocalNotificationPoster.icon),
        ),
        onDidReceiveNotificationResponse: (response) =>
            _open(tapFromResponse(response.payload, response.actionId)),
      );
      // The plugin is initialised here, with the tap callback; the poster only needs its channels.
      final poster = LocalNotificationPoster(plugin);
      await poster.createChannels();
      final repository = _ref.read(serverRepositoryProvider);
      _lapseNotifier = SignInLapseNotifier(
        lapses: repository.lapses,
        ended: repository.lapsesEnded,
        poster: poster,
        resumed: () => _resumed,
        serviceCovers: _serviceCovers,
      );
      final launch = await plugin.getNotificationAppLaunchDetails();
      final response = launch?.notificationResponse;
      if ((launch?.didNotificationLaunchApp ?? false) && response != null) {
        _open(tapFromResponse(response.payload, response.actionId));
      }
    } on Object catch (error) {
      _log.warn('notification taps unavailable', data: error.runtimeType);
    }
  }

  void _open(PushTap? tap) {
    if (tap == null) return;
    if (tap.kind == PushTap.signIn) {
      unawaited(signInFromTap(_ref, tap));
      return;
    }
    _ref.read(pushRouterProvider).openWhenReady(tap);
  }
}
