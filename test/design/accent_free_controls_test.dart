import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/design/components/controls.dart';
import 'package:iris/design/components/sheet.dart';
import 'package:iris/design/components/toast.dart';
import 'package:iris/design/theme/iris_theme.dart';
import 'package:iris/design/tokens/palette.dart';

import '../support/harness.dart';

/// The accent is the orb's colour. Shared controls are grey and ink.
void main() {
  final palette = IrisPalette.graphiteDark;

  testWidgets('a focused field is edged and lit in ink, not the accent', (
    tester,
  ) async {
    await tester.pumpWidget(themed(const IrisField(autofocus: true)));
    await tester.pump();

    final edges = tester
        .widgetList<AnimatedContainer>(
          find.descendant(
            of: find.byType(IrisField),
            matching: find.byType(AnimatedContainer),
          ),
        )
        .map((c) => (c.decoration! as BoxDecoration).border! as Border)
        .map((b) => b.top.color);
    expect(edges, contains(palette.ink));
    expect(edges, isNot(contains(palette.accent)));

    final text = tester.widget<EditableText>(find.byType(EditableText));
    expect(text.cursorColor, palette.ink);
    expect(text.selectionColor, isNot(palette.accent.withValues(alpha: 0.28)));
  });

  testWidgets('a selected list row is a grey wash, not the accent', (
    tester,
  ) async {
    await tester.pumpWidget(
      themed(const IrisListRow(title: 'Graphite', selected: true)),
    );
    final row = tester.widget<Container>(
      find
          .descendant(
            of: find.byType(IrisListRow),
            matching: find.byType(Container),
          )
          .first,
    );
    expect(
      (row.decoration! as BoxDecoration).color,
      palette.ink.withValues(alpha: 0.08),
    );
  });

  testWidgets('a toast action is ink, not the accent', (tester) async {
    late BuildContext captured;
    await tester.pumpWidget(
      themed(
        Builder(
          builder: (context) {
            captured = context;
            return const SizedBox.expand();
          },
        ),
      ),
    );
    showIrisToast(captured, message: 'Archived', actionLabel: 'Undo');
    await tester.pump();
    final undo = tester.widget<Text>(find.text('Undo'));
    expect(undo.style!.color, palette.ink);
    expect(captured.palette, palette);
  });
}
