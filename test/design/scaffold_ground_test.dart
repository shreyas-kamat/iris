import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/design/platform/iris_scaffold.dart';
import 'package:iris/design/tokens/glass.dart';
import 'package:iris/design/tokens/palette.dart';

import '../support/harness.dart';

void main() {
  testWidgets('a screen stands on the glass page, not a flat canvas', (
    tester,
  ) async {
    await tester.pumpWidget(themed(const IrisScaffold(body: SizedBox())));
    final page = IrisGlass.of(IrisSkin.graphite.palette(isDark: true)).page;

    expect(
      find.descendant(
        of: find.byType(IrisScaffold),
        matching: find.byWidgetPredicate(
          (w) => w is DecoratedBox && w.decoration == page,
        ),
      ),
      findsOneWidget,
    );
  });
}
