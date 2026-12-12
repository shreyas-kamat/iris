/// Wraps a widget in the theme and window every Iris screen expects.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/design/components/offline_line.dart';
import 'package:iris/design/theme/iris_theme.dart';
import 'package:iris/design/tokens/palette.dart';

/// [offline] puts the app in the state of a server that cannot be reached, above
/// the navigator as in the app, so pushed sheets and routes see it too.
///
/// [motion] turns reduced motion off for the whole app, routes included.
Widget themed(Widget child, {bool offline = false, bool motion = false}) {
  final theme = IrisThemeData(skin: IrisSkin.graphite, isDark: true);
  return MediaQuery(
    data: MediaQueryData(
      size: const Size(390, 844),
      disableAnimations: !motion,
    ),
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

/// Opens home's search: taps the bar's Search button, so the field is in the bar.
Future<void> openSearch(WidgetTester tester) async {
  await tester.tap(find.bySemanticsLabel('Search'));
  await tester.pumpAndSettle();
}
