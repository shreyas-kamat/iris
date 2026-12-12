/// The send and arrive motion: a sent message rises, a reply's blocks fade up.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/design/components/arrive.dart';

import '../support/harness.dart';

void main() {
  const box = SizedBox(key: ValueKey('box'), width: 100, height: 40);

  Transform transformIn(WidgetTester tester, Type of) => tester.widget<Transform>(
    find.descendant(of: find.byType(of), matching: find.byType(Transform)).first,
  );
  double opacityIn(WidgetTester tester, Type of) => tester
      .widget<Opacity>(
        find.descendant(of: find.byType(of), matching: find.byType(Opacity)).first,
      )
      .opacity;

  testWidgets('SendRise rises from 70 below at .9 and opens its height', (
    tester,
  ) async {
    await tester.pumpWidget(themed(const Center(child: SendRise(child: box)), motion: true));
    var t = transformIn(tester, SendRise);
    expect(t.transform.getTranslation().y, closeTo(70, .01));
    expect(t.transform.entry(0, 0), closeTo(.9, .001));
    expect(t.alignment, Alignment.bottomRight);
    expect(tester.getSize(find.byType(SendRise)).height, closeTo(0, .01));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 300));
    t = transformIn(tester, SendRise);
    expect(t.transform.getTranslation().y, closeTo(0, .5));
    expect(t.transform.entry(0, 0), closeTo(1, .005));
    expect(tester.getSize(find.byType(SendRise)).height, closeTo(40, .5));
    expect(opacityIn(tester, SendRise), closeTo(1, .01));
  });

  testWidgets('RiseIn fades up 6 px after its delay', (tester) async {
    await tester.pumpWidget(
      themed(
        const Center(
          child: RiseIn(delay: Duration(milliseconds: 90), child: box),
        ),
        motion: true,
      ),
    );
    await tester.pump(const Duration(milliseconds: 80));
    expect(opacityIn(tester, RiseIn), 0);
    expect(transformIn(tester, RiseIn).transform.getTranslation().y, closeTo(6, .01));
    await tester.pump(const Duration(milliseconds: 360));
    expect(opacityIn(tester, RiseIn), 1);
    expect(transformIn(tester, RiseIn).transform.getTranslation().y, 0);
  });

  testWidgets('both are cuts under reduced motion and leave no ticker', (
    tester,
  ) async {
    await tester.pumpWidget(
      themed(
        const Column(
          children: [
            SendRise(child: box),
            RiseIn(delay: Duration(milliseconds: 90), child: SizedBox(height: 10)),
          ],
        ),
      ),
    );
    expect(transformIn(tester, SendRise).transform.getTranslation().y, 0);
    expect(transformIn(tester, SendRise).transform.entry(0, 0), 1);
    expect(tester.getSize(find.byType(SendRise)).height, 40);
    expect(opacityIn(tester, RiseIn), 1);
    // One frame for the app's own first-frame work; nothing of ours asks for more.
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
