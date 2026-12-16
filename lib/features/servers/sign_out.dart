/// Signing out of a server: what stops, and what is removed from this phone.
library;

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/preferences.dart';
import '../../app/providers.dart';
import '../../app/push_providers.dart';
import '../../core/logging.dart';
import '../../core/result.dart';
import '../../data/net/server_config.dart';
import '../../data/prefs/preferences_store.dart';
import '../../data/push/push_api.dart';
import '../../design/components/controls.dart';
import '../../design/components/sheet.dart';
import '../../design/components/toast.dart';

const _log = IrisLog('signout');

/// How long an unreachable server may hold up leaving it.
const _serverGrace = Duration(seconds: 5);

/// Asks, then removes [server], its saved sign-in and its cached data from this
/// phone. Nothing is deleted on the server itself.
Future<void> confirmSignOut(BuildContext context, ServerConfig server) async {
  final confirmed = await showIrisSheet<bool>(
    context: context,
    builder: (sheet) => IrisSheet(
      title: 'Sign out of ${server.label}?',
      subtitle:
          'Its saved sign-in and offline copies are removed from this phone. '
          'Your chats stay on the server.',
      actions: IrisSheetActions(
        secondary: IrisButton(
          label: 'Cancel',
          onPressed: () => Navigator.of(sheet).pop(false),
        ),
        primary: IrisButton(
          label: 'Sign out',
          tone: IrisButtonTone.danger,
          onPressed: () => Navigator.of(sheet).pop(true),
        ),
      ),
      child: const SizedBox.shrink(),
    ),
  );
  if (confirmed != true || !context.mounted) return;

  // Held from here on: the screen that asked is gone before this finishes.
  final container = ProviderScope.containerOf(context, listen: false);
  final navigator = Navigator.of(context);
  try {
    await _stopNotifications(container, server);
    await container.read(serverRepositoryProvider).forget(server);
  } on Object catch (error) {
    _log.warn('could not sign out', data: error.runtimeType);
    if (context.mounted) {
      showIrisToast(context, message: 'Could not sign out. Try again.');
    }
    return;
  }
  // The gate then picks what is left: the only other server, a choice, or
  // the welcome screen.
  container.read(activeServerIdProvider.notifier).select(null);
  navigator.popUntil((route) => route.isFirst);
}

/// Turns push off for every profile of [server] that had it on, while this
/// phone can still tell the server. Best effort: an unreachable server must not
/// keep someone signed in.
Future<void> _stopNotifications(
  ProviderContainer container,
  ServerConfig server,
) async {
  final prefix = '${server.id}/';
  final profiles = [
    for (final MapEntry(key: (scope, key), :value)
        in container.read(preferencesProvider).entries)
      if (scope.startsWith(prefix) &&
          key == PreferenceKeys.push &&
          value == 'true')
        scope.substring(prefix.length),
  ];
  if (profiles.isEmpty) return;
  final active = container.read(activeProfileProvider);
  try {
    // The active profile goes through its switch, which also stops the
    // Android background service.
    if (profiles.remove(active)) {
      await container
          .read(pushEnabledProvider.notifier)
          .set(enabled: false)
          .timeout(_serverGrace);
    }
    if (profiles.isEmpty) return;
    final connection = await container
        .read(serverRepositoryProvider)
        .connectionFor(server);
    if (connection case Ok(:final value)) {
      final deviceId = container.read(pushDeviceIdProvider);
      await Future.wait([
        for (final profile in profiles)
          DashboardPushApi(value.client, profile: profile).unregister(deviceId),
      ]).timeout(_serverGrace);
    }
  } on Object catch (error) {
    _log.warn('could not stop notifications', data: error.runtimeType);
  }
}
