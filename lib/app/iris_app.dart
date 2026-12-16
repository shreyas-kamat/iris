/// The app shell.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/net/web_image.dart';
import '../demo/demo_mode.dart';
import '../design/components/image_host_scope.dart';
import '../design/components/keyboard_dismiss.dart';
import '../design/components/offline_line.dart';
import '../design/components/saved_image_scope.dart';
import '../design/platform/platform_feel.dart';
import '../design/theme/iris_theme.dart';
import '../features/chat/conversation_list_screen.dart';
import '../features/plugin/plugin_onboarding_host.dart';
import '../features/servers/server_gate.dart';
import 'device_state.dart';
import 'offline_providers.dart';
import 'push_host.dart';
import 'push_router.dart';
import 'theme_controller.dart';
import 'usage_widget_host.dart';

/// Both bars transparent so the page draws behind them; icons follow the resolved theme, not the platform's.
/// The contrast flags off stop Android drawing its own scrim.
SystemUiOverlayStyle irisSystemBars({required bool dark}) {
  final icons = dark ? Brightness.light : Brightness.dark;
  return SystemUiOverlayStyle(
    statusBarColor: const Color(0x00000000),
    statusBarIconBrightness: icons,
    statusBarBrightness: dark ? Brightness.dark : Brightness.light,
    systemNavigationBarColor: const Color(0x00000000),
    systemNavigationBarDividerColor: const Color(0x00000000),
    systemNavigationBarIconBrightness: icons,
    systemNavigationBarContrastEnforced: false,
    systemStatusBarContrastEnforced: false,
  );
}

class IrisApp extends ConsumerWidget {
  const IrisApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preference = ref.watch(themeControllerProvider);
    // Android push: the service's connection follows the person's switch; taps open their chat.
    ref
      ..watch(pushHostProvider)
      // Home-screen widgets: the usage snapshot follows the home strip for the active server.
      ..watch(usageWidgetHostProvider)
      // Offline copy: every chat downloads while the app is open. Listened, not watched, so a pass never rebuilds
      // the app.
      ..listen(activeSyncProvider, (_, _) {});

    return Builder(
      builder: (context) {
        final theme = preference.resolve(
          MediaQuery.platformBrightnessOf(context),
        );

        return MaterialApp(
          title: 'Iris',
          // For a tap on a notification, which opens a screen from outside any widget.
          navigatorKey: irisNavigatorKey,
          debugShowCheckedModeBanner: false,
          theme: theme.materialTheme,
          // Applied once at the root so no individual list has to remember to
          // bounce on iOS and clamp on Android.
          scrollBehavior: const IrisScrollBehavior(),
          // Above the Navigator, so pushed routes (the chat screen, the link
          // status screen) get both, not only the home route.
          //
          // Iris draws its own surfaces, but Flutter still requires a Material
          // ancestor for text to render normally — without one every Text gets
          // the yellow "missing material" underline. Transparent, so it
          // contributes nothing but that.
          // The bars are declared as a region, not set from build: MaterialApp calls
          // SystemChrome itself on every build and would win.
          builder: (context, navigator) =>
              AnnotatedRegion<SystemUiOverlayStyle>(
                value: irisSystemBars(dark: theme.isDark),
                child: AnimatedIrisTheme(
                  data: theme,
                  // Hosts the person said to load images from without asking.
                  child: ImageHostScope(
                    hosts: ref.watch(imageHostsProvider),
                    onAllow: ref.read(imageHostsProvider.notifier).allow,
                    child: _SavedImages(
                      child: _OfflineHost(
                        child: Material(
                          type: MaterialType.transparency,
                          child: KeyboardDismiss(child: navigator!),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          home: ServerGate(
            // Conversations are home; the link status screen opens from the
            // list's header.
            connected: (context) =>
                const PluginOnboardingHost(child: ConversationListScreen()),
          ),
        );
      },
    );
  }
}

/// Web images a reply links to are kept on the phone once seen, and shown
/// from there offline. Without a file store (tests) or in the demo, images
/// load as they always did.
class _SavedImages extends ConsumerWidget {
  const _SavedImages({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final files = ref.watch(fileStoreProvider);
    if (files == null || ref.watch(demoModeProvider)) return child;
    final offline = ref.watch(isOfflineProvider);
    return SavedImageScope(
      offline: offline,
      saved: (url) => files.read('web:$url'),
      load: (url) => files.remember(
        'web:$url',
        '',
        () => fetchWebImage(url),
        live: !offline,
      ),
      child: child,
    );
  }
}

/// Tells every screen when the server cannot be reached and what the phone
/// holds, so each can show its "Offline · saved …" line and turn off what
/// needs the server.
class _OfflineHost extends ConsumerWidget {
  const _OfflineHost({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) => OfflineScope(
    offline: ref.watch(isOfflineProvider),
    line: ref.watch(offlineLineProvider).value,
    child: child,
  );
}
