import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/design/components/glass.dart';
import 'package:iris/design/components/primitives.dart';
import 'package:iris/design/theme/iris_theme.dart';
import 'package:iris/design/tokens/metrics.dart';
import 'package:iris/design/tokens/palette.dart';

import '../support/harness.dart';

IrisGlassBox _glass(WidgetTester tester) =>
    tester.widget<IrisGlassBox>(find.byType(IrisGlassBox));

void main() {
  testWidgets('a card is glass, with the card radius', (tester) async {
    await tester.pumpWidget(themed(const IrisCard(child: Text('a'))));

    expect(
      _glass(tester).borderRadius,
      const BorderRadius.all(IrisRadius.card),
    );
    expect(
      _glass(tester).padding,
      const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
    );
    expect(_glass(tester).frosted, isFalse);
  });

  testWidgets('only an overlay card is frosted', (tester) async {
    await tester.pumpWidget(
      themed(const IrisCard(plane: IrisPlane.overlay, child: Text('a'))),
    );

    expect(_glass(tester).frosted, isTrue);
  });

  testWidgets('a running card breathes, and stops under reduced motion', (
    tester,
  ) async {
    await tester.pumpWidget(
      themed(
        const MediaQuery(
          data: MediaQueryData(),
          child: IrisCard(live: AgentState.working, child: Text('a')),
        ),
      ),
    );
    expect(SchedulerBinding.instance.transientCallbackCount, greaterThan(0));
    final start = _glass(tester).border!.a;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1200));
    expect(start, closeTo(.60, .01));
    expect(_glass(tester).border!.a, closeTo(.20, .01));

    await tester.pumpWidget(
      themed(const IrisCard(live: AgentState.working, child: Text('a'))),
    );
    await tester.pump();
    expect(SchedulerBinding.instance.transientCallbackCount, 0);
    expect(_glass(tester).border!.a, closeTo(.60, .01));
  });

  testWidgets('the lit edge is the state colour', (tester) async {
    await tester.pumpWidget(
      themed(const IrisCard(live: AgentState.waiting, child: Text('a'))),
    );
    final palette = tester.element(find.byType(IrisCard)).palette;

    expect(
      _glass(tester).border!.withValues(alpha: 1),
      palette.colorFor(AgentState.waiting).withValues(alpha: 1),
    );
  });

  testWidgets('an accent card tints its edge and holds still', (tester) async {
    await tester.pumpWidget(
      themed(const IrisCard(accent: Color(0xFFFF0000), child: Text('a'))),
    );

    expect(
      _glass(tester).border,
      const Color(0xFFFF0000).withValues(alpha: .55),
    );
  });
}
