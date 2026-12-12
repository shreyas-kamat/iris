/// A settings-style page: back button, serif title, a grey line, then its
/// sections, which rise in turn when motion is on.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/design/components/iris_page.dart';
import 'package:iris/design/platform/platform_feel.dart';
import 'package:iris/design/theme/iris_theme.dart';
import 'package:iris/design/tokens/typography.dart';

import '../support/harness.dart';

void main() {
  testWidgets('the title is the serif line and the lede is grey', (
    tester,
  ) async {
    await tester.pumpWidget(
      themed(
        const IrisPage(
          title: 'Appearance',
          lede: 'How Iris looks on this phone.',
          children: [],
        ),
      ),
    );
    final title = tester.widget<Text>(find.text('Appearance'));
    expect(title.style!.fontFamily, IrisFonts.serif);
    expect(title.style!.fontSize, 40);
    final lede = tester.widget<Text>(
      find.text('How Iris looks on this phone.'),
    );
    final context = tester.element(find.text('Appearance'));
    expect(lede.style!.color, context.palette.inkMuted);
    expect(lede.style!.fontFamily, IrisFonts.sans);
  });

  testWidgets('the title sits under a back button, the lede under the title', (
    tester,
  ) async {
    await tester.pumpWidget(
      themed(
        const IrisPage(
          title: 'Appearance',
          lede: 'How Iris looks.',
          children: [Text('one'), Text('two')],
        ),
      ),
    );
    final back = tester.getRect(find.bySemanticsLabel('Back'));
    final title = tester.getRect(find.text('Appearance'));
    final lede = tester.getRect(find.text('How Iris looks.'));
    final one = tester.getRect(find.text('one'));
    final two = tester.getRect(find.text('two'));
    expect(title.left, 16);
    expect(title.top - back.bottom, closeTo(18, .5));
    expect(lede.top - title.bottom, closeTo(6, .5));
    expect(one.top - lede.bottom, closeTo(24, .5));
    expect(two.top - one.bottom, closeTo(24, .5));
  });

  testWidgets('back pops the route unless the page is given onBack', (
    tester,
  ) async {
    await tester.pumpWidget(themed(const SizedBox()));
    final app = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(
      app.push(
        IrisPageRoute<void>(
          builder: (_) => const IrisPage(title: 'Pushed', children: []),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Pushed'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Pushed'), findsNothing);

    // With no onBack, the edge swipe still takes the page back.
    unawaited(
      app.push(
        IrisPageRoute<void>(
          builder: (_) => const IrisPage(title: 'Swiped', children: []),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final width = tester.getSize(find.byType(Navigator)).width;
    await tester.dragFrom(const Offset(5, 400), Offset(width * .7, 0));
    await tester.pumpAndSettle();
    expect(find.text('Swiped'), findsNothing);

    var backs = 0;
    await tester.pumpWidget(
      themed(IrisPage(title: 'Own', onBack: () => backs++, children: const [])),
    );
    await tester.tap(find.bySemanticsLabel('Back'));
    await tester.pump();
    expect(backs, 1);
  });

  testWidgets('under reduced motion nothing animates in', (tester) async {
    await tester.pumpWidget(
      themed(const IrisPage(title: 'A', children: [SizedBox(height: 10)])),
    );
    expect(SchedulerBinding.instance.transientCallbackCount, 0);
  });

  testWidgets('with motion, its sections rise in turn and settle', (
    tester,
  ) async {
    await tester.pumpWidget(
      themed(
        motion: true,
        const IrisPage(title: 'A', children: [Text('one'), Text('two')]),
      ),
    );
    expect(SchedulerBinding.instance.transientCallbackCount, greaterThan(0));
    // Partway in, the later section is further from its place than the
    // earlier one: they rise in turn, not together.
    await tester.pump(const Duration(milliseconds: 150));
    double opacityOf(String text) => tester
        .widget<FadeTransition>(
          find
              .ancestor(
                of: find.text(text),
                matching: find.byType(FadeTransition),
              )
              .first,
        )
        .opacity
        .value;
    expect(opacityOf('one'), greaterThan(opacityOf('two')));
    await tester.pumpAndSettle();
    expect(opacityOf('one'), 1);
    expect(opacityOf('two'), 1);
    expect(
      tester.getTopLeft(find.text('two')).dy,
      greaterThan(tester.getTopLeft(find.text('one')).dy),
    );
  });
}
