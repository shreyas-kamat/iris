/// Wraps a widget in the theme and window every Iris screen expects.
library;

import 'package:flutter/material.dart';
import 'package:iris/design/components/offline_line.dart';
import 'package:iris/design/theme/iris_theme.dart';
import 'package:iris/design/tokens/palette.dart';

/// [offline] puts the app in the state of a server that cannot be reached, above
/// the navigator as in the app, so pushed sheets and routes see it too.
Widget themed(Widget child, {bool offline = false}) {
  final theme = IrisThemeData(skin: IrisSkin.aperture, isDark: true);
  return MediaQuery(
    data: const MediaQueryData(size: Size(390, 844), disableAnimations: true),
    child: MaterialApp(
      theme: theme.materialTheme,
      // Above the Navigator, as in the app, so pushed routes get the theme
      // and a Material ancestor too.
      builder: (context, navigator) => IrisTheme(
        data: theme,
        child: OfflineScope(
          offline: offline,
          line: offline ? 'Offline · saved 2h ago' : null,
          child: Material(type: MaterialType.transparency, child: navigator),
        ),
      ),
      home: child,
    ),
  );
}
