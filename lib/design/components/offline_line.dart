/// The one quiet line every screen shows while the server cannot be reached,
/// and the wrapper that turns off controls which need the server.
///
/// The app root provides [OfflineScope] (it knows the link and what was saved);
/// design code only reads it. Absent (tests, the gallery, the demo) means
/// online, so nothing here appears.
library;

import 'package:flutter/widgets.dart';

import '../platform/adaptive.dart';
import '../theme/iris_theme.dart';
import '../tokens/metrics.dart';

/// What the person is told about the link, provided once at the app root.
class OfflineScope extends InheritedWidget {
  const OfflineScope({
    required this.offline,
    required this.line,
    required super.child,
    super.key,
  });

  /// The server cannot be reached.
  final bool offline;

  /// The words under each header while [offline], such as
  /// "Offline · saved 2h ago". Null online.
  final String? line;

  static OfflineScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<OfflineScope>();

  /// Whether the server cannot be reached, for a widget that has no scope
  /// above it (false).
  static bool isOffline(BuildContext context) =>
      maybeOf(context)?.offline ?? false;

  @override
  bool updateShouldNotify(OfflineScope old) =>
      old.offline != offline || old.line != line;
}

/// "Offline · saved 2h ago", under a screen's header. Nothing while online.
class OfflineLine extends StatelessWidget {
  const OfflineLine({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = OfflineScope.maybeOf(context);
    final line = scope?.line;
    if (scope == null || !scope.offline || line == null) {
      return const SizedBox.shrink();
    }
    final theme = context.iris;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        context.window.gutter,
        0,
        context.window.gutter,
        IrisSpace.xs,
      ),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          line,
          style: theme.typography.labelSmall.copyWith(
            color: theme.palette.inkMuted,
          ),
        ),
      ),
    );
  }
}

/// Disables [child] while the server cannot be reached, and tells a screen
/// reader why. For things that only the server can do: settings, approvals,
/// undo, branch, compress, steer, slash commands, interrupt, archive, voice,
/// dictation and search.
class NeedsServer extends StatelessWidget {
  const NeedsServer({required this.child, super.key});

  static const hint = 'Needs your server';

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!OfflineScope.isOffline(context)) return child;
    return Semantics(
      hint: hint,
      child: IgnorePointer(child: Opacity(opacity: 0.4, child: child)),
    );
  }
}
