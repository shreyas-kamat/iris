import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/design/components/glass.dart';
import 'package:iris/design/components/iris_orb.dart';
import 'package:iris/design/components/needs_you_card.dart';
import 'package:iris/design/components/primitives.dart';
import 'package:iris/design/theme/iris_theme.dart';
import 'package:iris/design/tokens/metrics.dart';
import 'package:iris/design/tokens/palette.dart';

import '../support/harness.dart';

void main() {
  testWidgets('the card shows eyebrow, title, body and actions', (
    tester,
  ) async {
    await tester.pumpWidget(
      themed(
        const NeedsYouCard(
          eyebrow: 'Needs you · unlock',
          title: '1Password is locked',
          subtitle: 'Hermes needs your github.com login to carry on.',
          actions: Text('actions'),
          child: Text('body'),
        ),
      ),
    );
    expect(find.text('Needs you · unlock'), findsOneWidget);
    expect(find.text('1Password is locked'), findsOneWidget);
    expect(
      find.text('Hermes needs your github.com login to carry on.'),
      findsOneWidget,
    );
    expect(find.text('body'), findsOneWidget);
    expect(find.text('actions'), findsOneWidget);
  });

  testWidgets('a settled line names the outcome, never a value', (
    tester,
  ) async {
    for (final outcome in SettledOutcome.values) {
      await tester.pumpWidget(
        themed(
          SettledLine(
            title: 'Unlocked 1Password',
            detail: 'answered · 14:02',
            outcome: outcome,
          ),
        ),
      );
      expect(
        find.text('Unlocked 1Password'),
        findsOneWidget,
        reason: outcome.name,
      );
      expect(find.text('answered · 14:02'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('the card does not overflow at 320pt wide and 200% text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      themed(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 640),
            textScaler: TextScaler.linear(2),
            disableAnimations: true,
          ),
          child: const SingleChildScrollView(
            child: NeedsYouCard(
              eyebrow: 'Needs you · one-time code',
              title: 'Code for GitHub',
              child: Text('6 digits from your authenticator app.'),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('glass with a needs-you edge, a coloured label and no orb', (
    tester,
  ) async {
    await tester.pumpWidget(
      themed(
        const NeedsYouCard(
          eyebrow: 'Needs you · unlock',
          title: '1Password is locked',
          child: Text('body'),
        ),
      ),
    );
    final palette = tester.element(find.text('body')).palette;
    final needs = palette.colorFor(AgentState.waiting);
    final card = tester.widget<IrisCard>(find.byType(IrisCard));
    expect(card.accent, needs);
    expect(card.radius, IrisRadius.card);
    expect(
      tester.widget<IrisGlassBox>(find.byType(IrisGlassBox)).border,
      needs.withValues(alpha: .55),
    );
    expect(find.byType(IrisOrb), findsNothing);
    final label = tester.widget<Text>(find.text('Needs you · unlock')).style!;
    expect(label.fontSize, 13);
    expect(label.fontWeight, FontWeight.w500);
    expect(label.color, needs);
    expect(label.fontFamily, isNot(contains('Mono')));
    final title = tester.widget<Text>(find.text('1Password is locked')).style!;
    expect(title.fontSize, 16);
    expect(title.fontWeight, FontWeight.w500);
  });

  testWidgets('the primary action is ink and Skip is glass', (tester) async {
    await tester.pumpWidget(
      themed(
        NeedsYouActions(
          skipLabel: 'Skip',
          primaryLabel: 'Unlock',
          onSkip: () {},
          onPrimary: () {},
        ),
      ),
    );
    final palette = tester.element(find.text('Skip')).palette;
    final fill = tester.widget<Container>(
      find
          .ancestor(of: find.text('Unlock'), matching: find.byType(Container))
          .first,
    );
    expect((fill.decoration! as BoxDecoration).color, palette.ink);
    expect(
      tester.widget<Text>(find.text('Unlock')).style!.color,
      palette.inkInverse,
    );
    expect(
      find.ancestor(of: find.text('Skip'), matching: find.byType(IrisGlassBox)),
      findsOneWidget,
    );
    expect(
      tester.widget<Text>(find.text('Skip')).style!.color,
      palette.inkMuted,
    );
  });
}
