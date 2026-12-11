/// The thinking bubble: the wave's timing, both modes, reduced motion, the
/// semantics, and that the grey dots stay visible in every skin.
library;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/design/components/iris_thinking_bubble.dart';
import 'package:iris/design/tokens/palette.dart';

import '../support/harness.dart';
import 'contrast_test.dart' show contrast;

void main() {
  test('a dot peaks 30% into its cycle and rests for the last 40%', () {
    expect(IrisThinkingBubble.waveLift(.3, 0), closeTo(1, 1e-9));
    expect(IrisThinkingBubble.waveLift(0, 0), closeTo(0, 1e-9));
    expect(IrisThinkingBubble.waveLift(.6, 0), closeTo(0, 1e-9));
    expect(IrisThinkingBubble.waveLift(.8, 0), 0);
  });

  test('each dot runs 150 ms behind the one before', () {
    const lag = 150 / 1300;
    expect(IrisThinkingBubble.waveLift(.3 + lag, 1), closeTo(1, 1e-9));
    expect(IrisThinkingBubble.waveLift(.3 + 2 * lag, 2), closeTo(1, 1e-9));
  });

  testWidgets('both modes render, with and without the pill', (tester) async {
    for (final mode in ThinkingBubbleMode.values) {
      for (final bare in [false, true]) {
        await tester.pumpWidget(
          themed(
            Center(
              child: IrisThinkingBubble(mode: mode, bare: bare),
            ),
          ),
        );
        expect(tester.takeException(), isNull, reason: '$mode bare=$bare');
      }
    }
  });

  testWidgets('the pill is 30 high', (tester) async {
    await tester.pumpWidget(themed(const Center(child: IrisThinkingBubble())));
    expect(tester.getSize(find.byType(IrisThinkingBubble)).height, 30);
  });

  testWidgets('under reduced motion it schedules nothing', (tester) async {
    await tester.pumpWidget(themed(const Center(child: IrisThinkingBubble())));
    expect(SchedulerBinding.instance.transientCallbackCount, 0);
  });

  testWidgets('with motion allowed it animates, and stops when removed', (
    tester,
  ) async {
    await tester.pumpWidget(
      themed(
        const MediaQuery(
          data: MediaQueryData(),
          child: Center(child: IrisThinkingBubble()),
        ),
      ),
    );
    expect(SchedulerBinding.instance.transientCallbackCount, greaterThan(0));
    await tester.pumpWidget(themed(const SizedBox()));
    expect(SchedulerBinding.instance.transientCallbackCount, 0);
  });

  testWidgets('it says what it means, and is a button only when tappable', (
    tester,
  ) async {
    await tester.pumpWidget(themed(const Center(child: IrisThinkingBubble())));
    expect(find.bySemanticsLabel('Iris is thinking'), findsOneWidget);
    await tester.pumpWidget(
      themed(
        const Center(child: IrisThinkingBubble(mode: ThinkingBubbleMode.scan)),
      ),
    );
    expect(find.bySemanticsLabel('Iris is using a tool'), findsOneWidget);
    var taps = 0;
    await tester.pumpWidget(
      themed(Center(child: IrisThinkingBubble(onTap: () => taps++))),
    );
    await tester.tap(find.byType(IrisThinkingBubble));
    expect(taps, 1);
  });

  test('grey dots stay visible on the pill in every skin', () {
    for (final skin in IrisSkin.values) {
      for (final dark in [true, false]) {
        final p = skin.palette(isDark: dark);
        expect(
          contrast(p.inkMuted, p.surface),
          greaterThanOrEqualTo(3.0),
          reason: '${skin.name} dark=$dark',
        );
      }
    }
  });
}
