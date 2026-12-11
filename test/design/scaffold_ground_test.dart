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

  testWidgets('an overlay header floats over a body that fills the screen', (
    tester,
  ) async {
    const key = Key('body');
    await tester.pumpWidget(
      themed(
        const IrisScaffold(
          overlayHeader: true,
          header: SizedBox(height: 60),
          body: ColoredBox(key: key, color: Color(0xFF000000)),
        ),
      ),
    );
    expect(tester.getTopLeft(find.byKey(key)).dy, 0);
  });

  testWidgets('the overlay reports its height', (tester) async {
    final extent = ValueNotifier<double>(0);
    await tester.pumpWidget(
      themed(
        IrisScaffold(
          overlayHeader: true,
          headerExtent: extent,
          header: const SizedBox(height: 60),
          body: const SizedBox(),
        ),
      ),
    );
    await tester.pump();
    expect(extent.value, 60);
  });
}
