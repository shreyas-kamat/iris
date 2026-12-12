import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/design/components/controls.dart';
import 'package:iris/design/components/glass.dart';
import 'package:iris/design/tokens/metrics.dart';
import 'package:iris/design/tokens/palette.dart';

import '../support/harness.dart';

final _palette = IrisSkin.graphite.palette(isDark: true);

Iterable<BoxDecoration> _decorations(WidgetTester tester, Type of) => tester
    .widgetList<DecoratedBox>(
      find.descendant(of: find.byType(of), matching: find.byType(DecoratedBox)),
    )
    .map((b) => b.decoration as BoxDecoration);

Widget _button(IrisButtonTone tone) =>
    IrisButton(label: 'Go', tone: tone, onPressed: () {});

/// The knob is the switch's one circle.
Finder get _knob => find.byKey(const Key('switch-knob'));

Widget _switching({required bool motion}) {
  var on = false;
  final body = StatefulBuilder(
    builder: (context, set) => Center(
      child: IrisSwitch(value: on, onChanged: (v) => set(() => on = v)),
    ),
  );
  return themed(
    motion ? MediaQuery(data: const MediaQueryData(), child: body) : body,
  );
}

void main() {
  testWidgets('a primary button is an ink pill, not accent', (tester) async {
    await tester.pumpWidget(themed(_button(IrisButtonTone.primary)));

    final fill = _decorations(
      tester,
      IrisButton,
    ).singleWhere((d) => d.color == _palette.ink);
    expect(fill.borderRadius, const BorderRadius.all(IrisRadius.full));
    expect(
      tester.widget<Text>(find.text('Go')).style!.color,
      _palette.inkInverse,
    );
  });

  testWidgets('a secondary button is a glass pill', (tester) async {
    await tester.pumpWidget(themed(_button(IrisButtonTone.secondary)));

    expect(
      tester.widget<IrisGlassBox>(find.byType(IrisGlassBox)).borderRadius,
      const BorderRadius.all(IrisRadius.full),
    );
    expect(tester.widget<Text>(find.text('Go')).style!.color, _palette.ink);
    expect(
      tester.getSize(find.byType(IrisButton)).height,
      greaterThanOrEqualTo(44),
    );
  });

  testWidgets('a switch that is on is ink with an inverse knob', (
    tester,
  ) async {
    await tester.pumpWidget(
      themed(Center(child: IrisSwitch(value: true, onChanged: (_) {}))),
    );

    final fills = _decorations(tester, IrisSwitch).map((d) => d.color);
    expect(fills, contains(_palette.ink));
    expect(fills, contains(_palette.inkInverse));
    expect(tester.getSize(find.byType(IrisSwitch)), const Size(52, 32));
    expect(tester.getSize(_knob), const Size(26, 26));
  });

  testWidgets('the knob stretches as it travels and settles round', (
    tester,
  ) async {
    await tester.pumpWidget(_switching(motion: true));
    final start = tester.getTopLeft(_knob).dx;

    await tester.tap(find.byType(IrisSwitch));
    await tester.pump();
    var widest = 0.0;
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final width = tester.getSize(_knob).width;
      if (width > widest) widest = width;
    }
    await tester.pumpAndSettle();

    expect(widest, greaterThan(29));
    expect(widest, lessThanOrEqualTo(32.5));
    expect(tester.getSize(_knob).width, closeTo(26, 0.1));
    expect(tester.getTopLeft(_knob).dx - start, closeTo(20, 0.1));
  });

  testWidgets('under reduced motion the knob is there at once', (tester) async {
    await tester.pumpWidget(_switching(motion: false));
    final start = tester.getTopLeft(_knob).dx;

    await tester.tap(find.byType(IrisSwitch));
    await tester.pump();

    expect(tester.getSize(_knob), const Size(26, 26));
    expect(tester.getTopLeft(_knob).dx - start, closeTo(20, 0.1));
  });

  testWidgets('a circle button is frosted glass, unless told not to be', (
    tester,
  ) async {
    await tester.pumpWidget(
      themed(
        Column(
          children: [
            IrisCircleButton(
              icon: Icons.add,
              semanticLabel: 'Add',
              onPressed: () {},
            ),
          ],
        ),
      ),
    );
    expect(find.byType(BackdropFilter), findsOneWidget);

    await tester.pumpWidget(
      themed(
        IrisCircleButton(
          icon: Icons.add,
          semanticLabel: 'Add',
          frosted: false,
          onPressed: () {},
        ),
      ),
    );
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('a circle button takes its diameter, 40 by default', (
    tester,
  ) async {
    await tester.pumpWidget(
      themed(
        Column(
          children: [
            IrisCircleButton(
              icon: Icons.add,
              semanticLabel: 'A',
              onPressed: () {},
            ),
            IrisCircleButton(
              icon: Icons.add,
              semanticLabel: 'B',
              diameter: 44,
              onPressed: () {},
            ),
          ],
        ),
      ),
    );
    // The press area is at least 44 either way; the glass itself takes the diameter.
    final glass = find.byType(IrisGlassBox);
    expect(tester.getSize(glass.at(0)), const Size(40, 40));
    expect(tester.getSize(glass.at(1)), const Size(44, 44));
  });
}
