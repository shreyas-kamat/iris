/// A sheet opened over a pushed page must not nudge that page sideways: the
/// drift belongs to page pushes only.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/design/components/sheet.dart';
import 'package:iris/design/platform/platform_feel.dart';
import 'package:iris/design/theme/iris_theme.dart';
import 'package:iris/design/tokens/palette.dart';

void main() {
  final theme = IrisThemeData(skin: IrisSkin.aperture, isDark: false);
  late GlobalKey<NavigatorState> navigator;
  setUp(() => navigator = GlobalKey<NavigatorState>());

  Future<void> pump(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      navigatorKey: navigator,
      theme: theme.materialTheme,
      builder: (context, child) => IrisTheme(
        data: theme,
        child: Material(type: MaterialType.transparency, child: child),
      ),
      home: const SizedBox(),
    ),
  );

  testWidgets('a sheet over a pushed page leaves the page where it is', (
    tester,
  ) async {
    await pump(tester);
    unawaited(
      navigator.currentState!.push(
        IrisPageRoute<void>(
          builder: (_) => const Align(
            alignment: Alignment.topLeft,
            child: Text('page', key: Key('page')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final before = tester.getTopLeft(find.byKey(const Key('page')));

    unawaited(
      showIrisSheet<void>(
        context: navigator.currentContext!,
        builder: (_) => const SizedBox(height: 80, child: Text('sheet')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('sheet'), findsOneWidget);
    expect(tester.getTopLeft(find.byKey(const Key('page'))), before);
  });

  Future<void> pushTwo(WidgetTester tester) async {
    unawaited(
      navigator.currentState!.push(
        IrisPageRoute<void>(builder: (_) => const Text('first')),
      ),
    );
    await tester.pumpAndSettle();
    unawaited(
      navigator.currentState!.push(
        IrisPageRoute<void>(builder: (_) => const Text('second')),
      ),
    );
    await tester.pumpAndSettle();
  }

  double width(WidgetTester tester) =>
      tester.getSize(find.byType(Navigator)).width;

  testWidgets('the page beneath dims while a page covers it', (tester) async {
    await pump(tester);
    await pushTwo(tester);
    final dims = tester
        .widgetList<FadeTransition>(
          find.ancestor(
            of: find.byKey(IrisPageRoute.dimKey),
            matching: find.byType(FadeTransition),
          ),
        )
        .toList();
    expect(dims, isNotEmpty);
    expect(dims.first.opacity.value, closeTo(.45, 1e-9));
    final dim = tester.widget<ColoredBox>(
      find.descendant(
        of: find.byKey(IrisPageRoute.dimKey),
        matching: find.byType(ColoredBox),
      ),
    );
    expect(dim.color, const Color(0xFF000000));
  });

  testWidgets('a short edge drag springs back', (tester) async {
    await pump(tester);
    await pushTwo(tester);
    final gesture = await tester.startGesture(const Offset(5, 300));
    await gesture.moveBy(const Offset(30, 0));
    await gesture.moveBy(Offset(width(tester) * .3, 0));
    await tester.pump();
    // The page follows the finger while it is down.
    expect(tester.getTopLeft(find.text('second')).dx, greaterThan(100));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('second'), findsOneWidget);
    expect(tester.getTopLeft(find.text('second')).dx, 0);
  });

  testWidgets('a long edge drag goes back', (tester) async {
    await pump(tester);
    await pushTwo(tester);
    await tester.dragFrom(const Offset(5, 300), Offset(width(tester) * .6, 0));
    await tester.pumpAndSettle();
    expect(find.text('second'), findsNothing);
    expect(find.text('first'), findsOneWidget);
  });

  testWidgets('a fast fling goes back', (tester) async {
    await pump(tester);
    await pushTwo(tester);
    await tester.flingFrom(const Offset(5, 300), const Offset(120, 0), 1500);
    await tester.pumpAndSettle();
    expect(find.text('second'), findsNothing);
    expect(find.text('first'), findsOneWidget);
  });

  testWidgets('a drag that starts away from the edge does nothing', (
    tester,
  ) async {
    await pump(tester);
    await pushTwo(tester);
    await tester.dragFrom(const Offset(60, 300), Offset(width(tester) * .6, 0));
    await tester.pumpAndSettle();
    expect(find.text('second'), findsOneWidget);
  });

  testWidgets('under reduced motion a long edge drag still goes back', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        theme: theme.materialTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: IrisTheme(
            data: theme,
            child: Material(type: MaterialType.transparency, child: child),
          ),
        ),
        home: const SizedBox(),
      ),
    );
    await pushTwo(tester);
    await tester.dragFrom(const Offset(5, 300), Offset(width(tester) * .3, 0));
    await tester.pumpAndSettle();
    expect(find.text('second'), findsOneWidget);
    expect(tester.getTopLeft(find.text('second')).dx, 0);
    await tester.dragFrom(const Offset(5, 300), Offset(width(tester) * .6, 0));
    await tester.pumpAndSettle();
    expect(find.text('second'), findsNothing);
  });

  test('the route curve is the calm spring: starts at 0, ends at 1, never '
      'overshoots', () {
    const c = IrisPageRoute.calmCurve;
    expect(c.transform(0), 0);
    expect(c.transform(1), 1);
    var last = 0.0;
    for (var t = 0.0; t <= 1; t += .01) {
      final v = c.transform(t);
      expect(v, lessThanOrEqualTo(1));
      expect(v, greaterThanOrEqualTo(last));
      last = v;
    }
    // The critically damped step response with w = 2pi / 0.55 s over 550 ms,
    // normalised to end at 1: halfway it is at (1 - (1 + pi)e^-pi) / end.
    double x(double wt) => 1 - (1 + wt) * math.exp(-wt);
    expect(c.transform(.5), closeTo(x(math.pi) / x(2 * math.pi), 1e-9));
  });

  test('only another page pushes a page aside', () {
    final page = IrisPageRoute<void>(builder: (_) => const SizedBox());
    expect(
      page.canTransitionTo(
        IrisPageRoute<void>(builder: (_) => const SizedBox()),
      ),
      isTrue,
    );
    expect(
      page.canTransitionTo(
        PageRouteBuilder<void>(pageBuilder: (_, _, _) => const SizedBox()),
      ),
      isFalse,
    );
  });
}
