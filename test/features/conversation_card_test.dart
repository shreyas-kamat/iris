/// The home chat card: glass, a grey line, the lit edge when a reply is running.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/data/chat/chat_models.dart';
import 'package:iris/design/components/iris_orb.dart';
import 'package:iris/design/components/primitives.dart';
import 'package:iris/design/theme/iris_theme.dart';
import 'package:iris/design/tokens/palette.dart';
import 'package:iris/design/tokens/typography.dart';
import 'package:iris/features/chat/conversation_row.dart';

import '../support/harness.dart';

LiveStatus _s(String status) =>
    LiveStatus(runtimeId: 'r', storedId: 's', status: status);

Widget _row({
  LiveStatus? live,
  bool pinned = false,
  bool lifted = false,
  double scale = 1,
  String title = 'Fix the build',
}) => themed(
  Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(scale)),
      child: Scaffold(
        body: Center(
          child: SizedBox(
            width: 320,
            child: ConversationRow(
              title: title,
              subtitle: '2h ago · telegram',
              live: live,
              pinned: pinned,
              lifted: lifted,
            ),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  test('running states have a word and a state colour', () {
    expect(liveWordOf(_s('working')), (
      word: 'Working',
      state: AgentState.working,
    ));
    expect(liveWordOf(_s('waiting')), (
      word: 'Needs you',
      state: AgentState.waiting,
    ));
    expect(liveWordOf(_s('starting')), (
      word: 'Starting',
      state: AgentState.loading,
    ));
    expect(liveWordOf(_s('idle')), isNull);
  });

  testWidgets(
    'a card is glass with a title, a grey line and a chevron, no orb',
    (tester) async {
      await tester.pumpWidget(_row());
      final palette = tester.element(find.byType(ConversationRow)).palette;
      expect(find.byType(IrisCard), findsOneWidget);
      expect(find.byType(IrisOrb), findsNothing);
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
      final title = tester.widget<Text>(find.text('Fix the build')).style!;
      expect(title.fontSize, 16);
      expect(title.fontWeight, FontWeight.w500);
      final sub = tester.widget<Text>(find.text('2h ago · telegram')).style!;
      expect(sub.fontSize, 13);
      expect(sub.color, palette.inkMuted);
      expect(sub.fontFamily, isNot(IrisFonts.mono));
    },
  );

  testWidgets(
    'a running card lights its edge and says Working before the chevron',
    (tester) async {
      await tester.pumpWidget(_row(live: _s('working')));
      final palette = tester.element(find.byType(ConversationRow)).palette;
      expect(
        tester.widget<IrisCard>(find.byType(IrisCard)).live,
        AgentState.working,
      );
      final word = tester.widget<Text>(find.text('Working')).style!;
      expect(word.color, palette.colorFor(AgentState.working));
      expect(word.fontSize, 12);
      expect(
        tester.getTopLeft(find.text('Working')).dx,
        lessThan(tester.getTopLeft(find.byIcon(Icons.chevron_right)).dx),
      );
      expect(
        tester.widget<IrisPressable>(find.byType(IrisPressable)).semanticLabel,
        'Fix the build, Working',
      );
    },
  );

  testWidgets('a pinned card shows a pin instead of the chevron', (
    tester,
  ) async {
    await tester.pumpWidget(_row(pinned: true));
    expect(find.byIcon(Icons.push_pin_outlined), findsOneWidget);
    expect(find.byIcon(Icons.chevron_right), findsNothing);
  });

  testWidgets('a held card grows to 101.5% with a brighter edge', (
    tester,
  ) async {
    await tester.pumpWidget(_row(lifted: true));
    expect(
      tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale,
      1.015,
    );
    expect(tester.widget<IrisCard>(find.byType(IrisCard)).bright, isTrue);
  });

  testWidgets('a long title stays on one line at 200% text', (tester) async {
    await tester.pumpWidget(
      _row(
        scale: 2,
        title: 'A very long title that cannot fit on one line at all',
      ),
    );
    expect(tester.takeException(), isNull);
    final t = tester.widget<Text>(find.textContaining('A very long title'));
    expect(t.maxLines, 1);
  });
}
