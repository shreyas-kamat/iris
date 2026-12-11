import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/design/components/glass.dart';
import 'package:iris/design/components/sheet.dart';
import 'package:iris/design/tokens/metrics.dart';

import '../support/harness.dart';

Widget _opener({required bool motion}) => themed(
  motion: motion,
  Builder(
    builder: (context) => TextButton(
      onPressed: () => unawaited(
        showIrisSheet<void>(
          context: context,
          builder: (_) => const IrisSheet(title: 'Pick', child: Text('inside')),
        ),
      ),
      child: const Text('open'),
    ),
  ),
);

void main() {
  testWidgets('a sheet is frosted glass with a 32 top radius', (tester) async {
    await tester.pumpWidget(_opener(motion: false));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final glass = tester.widget<IrisGlassBox>(
      find.descendant(
        of: find.byType(IrisSheet),
        matching: find.byType(IrisGlassBox),
      ),
    );
    expect(glass.frosted, isTrue);
    expect(
      glass.borderRadius,
      const BorderRadius.vertical(top: Radius.circular(32)),
    );
    expect(
      find.descendant(
        of: find.byType(IrisSheet),
        matching: find.byType(BackdropFilter),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the grabber is 40 by 5', (tester) async {
    await tester.pumpWidget(_opener(motion: false));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(
      tester.getSize(find.byKey(const Key('sheet-grabber'))),
      const Size(40, 5),
    );
  });

  testWidgets('it comes up on the move spring and stops where it belongs', (
    tester,
  ) async {
    await tester.pumpWidget(_opener(motion: true));
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 330));
    // The old 320 ms slide would be over; the spring is still arriving.
    final arriving = tester.getTopLeft(find.byType(IrisSheet)).dy;
    await tester.pumpAndSettle();
    final landed = tester.getTopLeft(find.byType(IrisSheet)).dy;

    expect(arriving, greaterThan(landed + 0.5));
    expect(tester.getBottomLeft(find.byType(IrisSheet)).dy, closeTo(600, 0.5));
    expect(IrisRadius.sheet, const Radius.circular(32));
  });
}
