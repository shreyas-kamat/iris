import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/app/iris_app.dart';
import 'package:iris/app/providers.dart';
import 'package:iris/data/net/server_config.dart';

import '../support/fonts.dart';

void main() {
  test('both bars are transparent and their icons follow the theme', () {
    for (final dark in [true, false]) {
      final style = irisSystemBars(dark: dark);
      expect(style.statusBarColor, const Color(0x00000000));
      expect(style.systemNavigationBarColor, const Color(0x00000000));
      expect(style.systemNavigationBarDividerColor, const Color(0x00000000));
      expect(style.systemNavigationBarContrastEnforced, isFalse);
      expect(style.systemStatusBarContrastEnforced, isFalse);
      final icons = dark ? Brightness.light : Brightness.dark;
      expect(style.statusBarIconBrightness, icons);
      expect(style.systemNavigationBarIconBrightness, icons);
      expect(
        style.statusBarBrightness,
        dark ? Brightness.dark : Brightness.light,
      );
    }
  });

  testWidgets(
    "the app's bars are what reaches the platform, not MaterialApp's",
    (tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.runAsync(loadIrisFonts);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            serversProvider.overrideWith(
              (ref) => Stream.value(const <ServerConfig>[]),
            ),
          ],
          child: const IrisApp(),
        ),
      );
      await tester.pump();
      final dark =
          tester.platformDispatcher.platformBrightness == Brightness.dark;
      expect(SystemChrome.latestStyle, irisSystemBars(dark: dark));
      await tester.pumpWidget(const SizedBox());
    },
  );
}
