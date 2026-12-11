import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/design/components/glass.dart';
import 'package:iris/design/tokens/glass.dart';
import 'package:iris/design/tokens/metrics.dart';
import 'package:iris/design/tokens/palette.dart';

import '../support/harness.dart';

BoxDecoration _decoration(WidgetTester tester) =>
    tester
            .widget<DecoratedBox>(
              find
                  .descendant(
                    of: find.byType(IrisGlassBox),
                    matching: find.byType(DecoratedBox),
                  )
                  .first,
            )
            .decoration
        as BoxDecoration;

IrisGlass _glass() => IrisGlass.of(IrisSkin.aperture.palette(isDark: true));

void main() {
  testWidgets('plain glass never blurs', (tester) async {
    await tester.pumpWidget(themed(const IrisGlassBox(child: Text('a'))));
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('frosted glass blurs what is behind it', (tester) async {
    await tester.pumpWidget(
      themed(const IrisGlassBox(frosted: true, child: Text('a'))),
    );
    expect(find.byType(BackdropFilter), findsOneWidget);
    // Clipped to the corners, or the blur spills past them.
    expect(
      find.ancestor(
        of: find.byType(BackdropFilter),
        matching: find.byType(ClipRRect),
      ),
      findsOneWidget,
    );
  });

  testWidgets('it uses the glass fill and the card radius', (tester) async {
    await tester.pumpWidget(themed(const IrisGlassBox(child: Text('a'))));
    final d = _decoration(tester);
    expect(d.borderRadius, const BorderRadius.all(IrisRadius.card));
    expect(d.color, _glass().fill);
  });

  testWidgets('the shadow falls outside the glass, not through it', (
    tester,
  ) async {
    // Flutter's own BoxShadow paints under the whole box, which a translucent
    // fill lets show through as a dark smudge.
    await tester.pumpWidget(themed(const IrisGlassBox(child: Text('a'))));
    expect(_decoration(tester).boxShadow, isNull);
    expect(
      find
          .descendant(
            of: find.byType(IrisGlassBox),
            matching: find.byType(CustomPaint),
          )
          .first,
      paints
        ..save()
        ..clipPath()
        ..rrect(color: _glass().shadow.single.color),
    );
  });

  testWidgets('bright glass is the brighter fill, and border overrides', (
    tester,
  ) async {
    await tester.pumpWidget(
      themed(const IrisGlassBox(bright: true, child: Text('a'))),
    );
    expect(_decoration(tester).color, _glass().brightFill);

    const lit = Color(0xFFFFB547);
    await tester.pumpWidget(
      themed(const IrisGlassBox(border: lit, child: Text('a'))),
    );
    final box = tester
        .widgetList<DecoratedBox>(
          find.descendant(
            of: find.byType(IrisGlassBox),
            matching: find.byType(DecoratedBox),
          ),
        )
        .map((w) => w.decoration)
        .whereType<BoxDecoration>()
        .firstWhere((d) => d.border != null);
    expect((box.border! as Border).top.color, lit);
  });
}
