import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/data/chat/chat_models.dart';
import 'package:iris/design/components/controls.dart';
import 'package:iris/design/components/primitives.dart';
import 'package:iris/design/theme/iris_theme.dart';
import 'package:iris/design/tokens/metrics.dart';
import 'package:iris/design/tokens/palette.dart';
import 'package:iris/features/chat/composer.dart';

import '../support/harness.dart';

void main() {
  Future<void> pump(
    WidgetTester tester,
    double percent, {
    VoidCallback? onContext,
  }) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      themed(
        Align(
          alignment: Alignment.bottomCenter,
          child: Composer(
            controller: controller,
            running: false,
            onSend: () {},
            onStop: () {},
            contextUsage: ContextUsage(percent: percent),
            onContext: onContext,
          ),
        ),
      ),
    );
  }

  testWidgets('the percentage always shows; from 90% it needs you', (
    tester,
  ) async {
    for (final percent in [18.0, 89.0, 90.0]) {
      await pump(tester, percent);
      await tester.pumpAndSettle();
      final palette = tester.element(find.byType(Composer)).palette;
      final expected = percent >= 90
          ? palette.colorFor(AgentState.waiting)
          : palette.inkMuted;
      final text = tester.widget<Text>(find.text('${percent.round()}%'));
      expect(text.style!.fontSize, 12);
      expect(text.style!.color, expected);
      final ring = tester.widget<IrisRing>(find.byType(IrisRing));
      expect(ring.size, 20);
      expect(ring.color, expected);
      expect(
        tester.getCenter(find.text('${percent.round()}%')).dx,
        lessThan(tester.getCenter(find.byType(IrisRing)).dx),
      );
    }
  });

  testWidgets('the ring has a 44 point hit area', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, 62, onContext: () {});
    final box = tester.getSize(
      find.bySemanticsLabel('Context window, 62 percent').first,
    );
    expect(box.width, greaterThanOrEqualTo(44));
    expect(box.height, greaterThanOrEqualTo(44));
    semantics.dispose();
  });

  testWidgets('at 95% the strip offers Branch', (tester) async {
    var branched = false;
    await tester.pumpWidget(
      themed(ContextStrip(onBranch: () => branched = true)),
    );
    expect(
      find.text('Context is nearly full. Older turns will be summarised.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Branch'));
    expect(branched, isTrue);
  });

  testWidgets('the strip is glass with a needs-you edge and Branch in ink', (
    tester,
  ) async {
    await tester.pumpWidget(themed(ContextStrip(onBranch: () {})));
    final palette = tester.element(find.text('Branch')).palette;
    final card = tester.widget<IrisCard>(find.byType(IrisCard));
    expect(card.accent, palette.colorFor(AgentState.waiting));
    expect(card.radius, IrisRadius.full);
    expect(tester.widget<Text>(find.text('Branch')).style!.color, palette.ink);
  });
}
