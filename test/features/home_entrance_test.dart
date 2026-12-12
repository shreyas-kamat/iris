/// Home's launch sequence: plays once, staged 45 ms apart, never under
/// reduced motion.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/app/providers.dart';
import 'package:iris/data/chat/chat_models.dart';
import 'package:iris/data/net/server_config.dart';
import 'package:iris/data/rpc/dashboard_session.dart';
import 'package:iris/features/chat/conversation_list_screen.dart';
import 'package:iris/features/home/home_entrance.dart';

import '../support/fake_chat_backend.dart';
import '../support/harness.dart';

void main() {
  late FakeChatBackend backend;
  setUp(() => backend = FakeChatBackend());
  tearDown(() => backend.close());

  Widget home({bool motion = true}) => ProviderScope(
    overrides: [
      activeServerProvider.overrideWithValue(
        const ServerConfig(
          id: 's',
          baseUrl: 'https://h.example',
          label: 'Home',
        ),
      ),
      activeLinkProvider.overrideWith(
        (ref) => Stream.value(const LinkState(LinkPhase.live)),
      ),
      activeChatProvider.overrideWith((ref) async => backend),
      conversationsProvider.overrideWith(
        (ref) async => ConversationPage(
          items: [
            for (var i = 0; i < 6; i++)
              ConversationSummary(id: 'c$i', title: 'Chat $i'),
          ],
          total: 6,
        ),
      ),
      profilesProvider.overrideWith((ref) async => const []),
    ],
    child: themed(const ConversationListScreen(), motion: motion),
  );

  Finder rise(int index) =>
      find.byWidgetPredicate((w) => w is EntranceRise && w.index == index);
  double opacityOf(WidgetTester tester, Finder item) => tester
      .widget<FadeTransition>(
        find.descendant(of: item, matching: find.byType(FadeTransition)).first,
      )
      .opacity
      .value;
  double offsetOf(WidgetTester tester, Finder item) => tester
      .widget<Transform>(
        find.descendant(of: item, matching: find.byType(Transform)).first,
      )
      .transform
      .getTranslation()
      .y;
  double orbScale(WidgetTester tester) => tester
      .widget<ScaleTransition>(
        find.descendant(
          of: find.byType(EntranceOrb),
          matching: find.byType(ScaleTransition),
        ),
      )
      .scale
      .value;

  testWidgets('home rises in on first build', (tester) async {
    await tester.pumpWidget(home());
    expect(opacityOf(tester, rise(7)), lessThan(.05));
    expect(offsetOf(tester, rise(7)), closeTo(26, 1e-6));
    expect(orbScale(tester), closeTo(.4, 1e-6));
    await tester.pump(const Duration(milliseconds: 1100));
    for (final i in [0, 1, 3, 4, 5, 6, 7]) {
      expect(opacityOf(tester, rise(i)), 1, reason: 'slot $i');
      expect(offsetOf(tester, rise(i)), 0, reason: 'slot $i');
    }
    expect(orbScale(tester), 1);
  });

  testWidgets('the items start 45 ms apart', (tester) async {
    await tester.pumpWidget(home());
    // Slot 3 starts at 255 ms, slot 4 at 300 and slot 5 at 345.
    await tester.pump(const Duration(milliseconds: 120 + 45 * 3 + 20));
    expect(offsetOf(tester, rise(3)), lessThan(26));
    expect(offsetOf(tester, rise(5)), closeTo(26, 1e-6));
  });

  testWidgets('under reduced motion nothing animates and no ticker runs', (
    tester,
  ) async {
    await tester.pumpWidget(home(motion: false));
    expect(opacityOf(tester, rise(7)), 1);
    expect(offsetOf(tester, rise(7)), 0);
    expect(orbScale(tester), 1);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('coming back from a chat and a refresh do not replay it', (
    tester,
  ) async {
    await tester.pumpWidget(home());
    await tester.pump(const Duration(milliseconds: 1100));

    await tester.tap(find.text('Chat 0'));
    await tester.pump(const Duration(milliseconds: 600));
    unawaited(
      Navigator.of(
        tester.element(find.byType(ConversationListScreen)),
      ).maybePop(),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(opacityOf(tester, rise(7)), 1);
    expect(offsetOf(tester, rise(3)), 0);

    ProviderScope.containerOf(
      tester.element(find.byType(ConversationListScreen)),
    ).invalidate(conversationsProvider);
    await tester.pump();
    expect(opacityOf(tester, rise(7)), 1);
    await tester.pump(const Duration(milliseconds: 50));
    expect(opacityOf(tester, rise(7)), 1);
    expect(offsetOf(tester, rise(3)), 0);
  });
}
