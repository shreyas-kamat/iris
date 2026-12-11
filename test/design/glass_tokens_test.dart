import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/design/components/primitives.dart';
import 'package:iris/design/theme/iris_theme.dart';
import 'package:iris/design/tokens/glass.dart';
import 'package:iris/design/tokens/metrics.dart';
import 'package:iris/design/tokens/palette.dart';
import 'package:iris/design/tokens/typography.dart';

import '../support/harness.dart';
import 'contrast_test.dart' show contrast;

void main() {
  test('dark glass is the Graphite recipe', () {
    final g = IrisGlass.of(IrisSkin.graphite.palette(isDark: true));
    expect(g.fill, const Color(0x0EFFFFFF)); // white at 5.5%
    expect(g.border, const Color(0x14FFFFFF)); // 8%
    expect(g.brightFill, const Color(0x1AFFFFFF)); // 10%
    expect(g.shadow.single.blurRadius, 24);
    expect(g.blur, 26);
  });

  test('light glass is white and its shadow is tinted, not black', () {
    final g = IrisGlass.of(IrisSkin.graphite.palette(isDark: false));
    expect(g.fill.a, closeTo(.72, .01));
    expect(g.shadow.single.color, isNot(const Color(0x1A000000)));
    expect(g.shadow.single.color.b, greaterThan(g.shadow.single.color.r));
  });

  test('the theme carries the glass of its palette', () {
    final theme = IrisThemeData(skin: IrisSkin.graphite, isDark: true);
    expect(theme.glass.fill, const Color(0x0EFFFFFF));
  });

  test('grey text stays readable on glass over the page', () {
    for (final dark in [true, false]) {
      final p = IrisSkin.graphite.palette(isDark: dark);
      final g = IrisGlass.of(p);
      final ground = dark ? const Color(0xFF0E0E12) : const Color(0xFFF3F4F8);
      final under = Color.alphaBlend(g.fill, ground);
      expect(
        contrast(p.inkMuted, under),
        greaterThanOrEqualTo(4.5),
        reason: 'dark=$dark',
      );
      expect(
        contrast(p.ink, under),
        greaterThanOrEqualTo(7),
        reason: 'dark=$dark',
      );
    }
  });

  test('the redesign radii', () {
    expect(IrisRadius.card.x, 28);
    expect(IrisRadius.group.x, 26);
    expect(IrisRadius.bubble.x, 22);
    expect(IrisRadius.tile.x, 11);
    expect(IrisRadius.sheet.x, 32);
  });

  test('labels are Geist and sentence case', () {
    final t = IrisTypography.resolve(const Color(0xFF000000));
    expect(t.label.fontFamily, IrisFonts.sans);
    expect(t.labelSmall.fontFamily, IrisFonts.sans);
    expect(t.label.letterSpacing ?? 0, 0);
    expect(t.label.fontSize, 13);
    expect(t.labelSmall.fontSize, 12);
    expect(t.body.fontSize, 15);
    for (final s in [
      t.displayLarge,
      t.display,
      t.title,
      t.heading,
      t.body,
      t.caption,
      t.label,
      t.labelSmall,
    ]) {
      expect([FontWeight.w400, FontWeight.w500], contains(s.fontWeight));
    }
  });

  testWidgets('IrisLabel shows its text as written', (tester) async {
    await tester.pumpWidget(themed(const IrisLabel('Recent')));
    expect(find.text('Recent'), findsOneWidget);
  });
}
