import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/design/components/glass.dart';
import 'package:iris/design/components/primitives.dart';
import 'package:iris/design/components/settings_list.dart';
import 'package:iris/design/tokens/metrics.dart';
import 'package:iris/design/tokens/typography.dart';

import '../support/harness.dart';

void main() {
  testWidgets('a section row has its icon tile, title, summary and chevron', (
    tester,
  ) async {
    await tester.pumpWidget(
      themed(
        IrisSettingsGroup(
          children: [
            IrisSettingsRow(
              icon: Icons.notifications_none,
              label: 'Notifications',
              sub: 'Replies and approvals',
              onTap: () {},
            ),
          ],
        ),
      ),
    );

    expect(find.byIcon(Icons.notifications_none), findsOneWidget);
    expect(find.text('Notifications'), findsOneWidget);
    expect(find.text('Replies and approvals'), findsOneWidget);
    expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    expect(
      tester.widget<IrisGlassBox>(find.byType(IrisGlassBox)).borderRadius,
      const BorderRadius.all(IrisRadius.group),
    );
  });

  testWidgets('a value is in the interface face, not mono', (tester) async {
    await tester.pumpWidget(
      themed(
        const IrisSettingsGroup(
          children: [IrisSettingsRow(label: 'Model', value: 'default')],
        ),
      ),
    );

    expect(
      tester.widget<Text>(find.text('default')).style!.fontFamily,
      IrisFonts.sans,
    );
  });

  testWidgets('the divider starts after the icon tile', (tester) async {
    await tester.pumpWidget(
      themed(
        const IrisSettingsGroup(
          children: [
            IrisSettingsRow(icon: Icons.tune, label: 'One'),
            IrisSettingsRow(icon: Icons.tune, label: 'Two'),
            IrisSettingsRow(label: 'Three'),
          ],
        ),
      ),
    );

    expect(
      tester
          .widgetList<IrisDivider>(find.byType(IrisDivider))
          .map((d) => d.indent),
      [62, 16],
    );
  });

  testWidgets('a group without a title draws no label', (tester) async {
    await tester.pumpWidget(
      themed(
        const IrisSettingsGroup(children: [IrisSettingsRow(label: 'About')]),
      ),
    );

    expect(find.byType(IrisLabel), findsNothing);
  });

  testWidgets('at 200% text a section row wraps instead of overflowing', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(320, 640)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      themed(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 640),
            textScaler: TextScaler.linear(2),
          ),
          child: IrisSettingsGroup(
            title: 'Look and feel',
            children: [
              IrisSettingsRow(
                icon: Icons.tune,
                label: 'Generated displays',
                sub: 'On · Study my work',
                value: 'On',
                onTap: () {},
              ),
            ],
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
  });
}
