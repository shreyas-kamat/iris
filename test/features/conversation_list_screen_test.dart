/// Home: the profile's conversations, the way into one, more of them, and
/// which profile.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/app/device_state.dart';
import 'package:iris/app/providers.dart';
import 'package:iris/core/failure.dart';
import 'package:iris/core/result.dart';
import 'package:iris/data/chat/chat_models.dart';
import 'package:iris/data/net/server_config.dart';
import 'package:iris/data/rpc/dashboard_session.dart';
import 'package:iris/demo/demo_mode.dart';
import 'package:iris/design/components/controls.dart';
import 'package:iris/design/components/glass.dart';
import 'package:iris/design/components/iris_orb.dart';
import 'package:iris/design/components/primitives.dart';
import 'package:iris/design/components/send_glyph.dart';
import 'package:iris/design/components/settings_list.dart';
import 'package:iris/design/theme/iris_theme.dart';
import 'package:iris/design/tokens/palette.dart';
import 'package:iris/design/tokens/typography.dart';
import 'package:iris/features/chat/chat_screen.dart';
import 'package:iris/features/chat/conversation_list_screen.dart';
import 'package:iris/features/chat/conversation_search.dart';
import 'package:iris/features/home/link_status_screen.dart';

import '../support/fake_chat_backend.dart';
import '../support/harness.dart';

void main() {
  late FakeChatBackend backend;

  setUp(() => backend = FakeChatBackend());
  tearDown(() => backend.close());

  Widget home(
    List<ConversationSummary> conversations, {
    int? total,
    List<AgentProfile> profiles = const [],
    List<Override> overrides = const [],
    bool loading = false,
    LinkPhase phase = LinkPhase.live,
    bool motion = false,
  }) => ProviderScope(
    overrides: [
      activeServerProvider.overrideWithValue(
        const ServerConfig(
          id: 's',
          baseUrl: 'https://h.example',
          label: 'Home',
        ),
      ),
      activeLinkProvider.overrideWith((ref) => Stream.value(LinkState(phase))),
      activeChatProvider.overrideWith((ref) async => backend),
      conversationsProvider.overrideWith(
        (ref) async => loading
            ? Completer<ConversationPage?>().future
            : ConversationPage(
                items: conversations,
                total: total ?? conversations.length,
              ),
      ),
      profilesProvider.overrideWith((ref) async => profiles),
      ...overrides,
    ],
    child: themed(const ConversationListScreen(), motion: motion),
  );

  Future<void> settle(WidgetTester tester) =>
      tester.pump(const Duration(milliseconds: 50));

  group('a chat opened from a card', () {
    Transform behind(WidgetTester tester) =>
        tester.widget<Transform>(find.byKey(const ValueKey('home-behind')));
    Future<void> popChat(WidgetTester tester) async {
      unawaited(
        Navigator.of(tester.element(find.byType(ChatScreen))).maybePop(),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    }

    testWidgets('home shrinks behind it, and returns', (tester) async {
      await tester.pumpWidget(
        home(const [
          ConversationSummary(id: 'a', title: 'Fix the build'),
        ], motion: true),
      );
      await tester.pump(const Duration(milliseconds: 1100));
      expect(behind(tester).transform.entry(0, 0), 1);

      await tester.tap(find.text('Fix the build'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 550));
      expect(behind(tester).transform.entry(0, 0), closeTo(.94, 1e-6));

      await popChat(tester);
      expect(behind(tester).transform.entry(0, 0), 1);
    });

    testWidgets('home is held as a picture only while the chat moves', (
      tester,
    ) async {
      // Repainting home's glass every frame of the open and Step back dropped
      // frames on the Moto G45.
      bool frozen() => tester
          .widget<SnapshotWidget>(
            find.descendant(
              // Home is offstage once the chat covers it.
              of: find.byKey(const ValueKey('home-behind'), skipOffstage: false),
              matching: find.byType(SnapshotWidget, skipOffstage: false),
              skipOffstage: false,
            ),
          )
          .controller
          .allowSnapshotting;
      await tester.pumpWidget(
        home(const [
          ConversationSummary(id: 'a', title: 'Fix the build'),
        ], motion: true),
      );
      await tester.pump(const Duration(milliseconds: 1100));
      expect(frozen(), isFalse);

      await tester.tap(find.text('Fix the build'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(frozen(), isTrue);
      await tester.pump(const Duration(milliseconds: 400));
      expect(frozen(), isFalse);

      unawaited(
        Navigator.of(tester.element(find.byType(ChatScreen))).maybePop(),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(frozen(), isTrue);
      await tester.pump(const Duration(milliseconds: 400));
      expect(frozen(), isFalse);
    });

    testWidgets('archived from the chat menu, it still steps back cleanly', (
      tester,
    ) async {
      final items = [
        const ConversationSummary(id: 'a', title: 'Fix the build'),
      ];
      await tester.pumpWidget(home(items, motion: true));
      await tester.pump(const Duration(milliseconds: 1100));
      await tester.tap(find.text('Fix the build'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      final menu = tester.widget<ChatScreen>(find.byType(ChatScreen)).menu!;
      expect(await menu.onArchive(), isTrue);
      items.clear();
      await popChat(tester);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));

      expect(tester.takeException(), isNull);
      expect(find.byType(ChatScreen), findsNothing);
      expect(find.text('Fix the build'), findsNothing);
    });
  });

  testWidgets('the archive toast stays five seconds', (tester) async {
    await tester.pumpWidget(
      home(const [
        ConversationSummary(id: 'stored-1', title: 'Weekly planning'),
      ]),
    );
    await settle(tester);
    await tester.longPress(find.text('Weekly planning'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Archive'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    // "Undo" is the toast's own action; the word "Archived" is also a list row.
    await tester.pump(const Duration(milliseconds: 4200));
    expect(find.text('Undo'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1000));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets(
    'a profile whose list fails never shows the last profile\'s chats',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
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
            profilesProvider.overrideWith((ref) async => const []),
            conversationsProvider.overrideWith((ref) async {
              if (ref.watch(activeProfileProvider) == 'default') {
                return const ConversationPage(
                  items: [ConversationSummary(id: 'd', title: 'Default chat')],
                  total: 836,
                );
              }
              throw const IrisFailure.offline(
                message: 'Offline, and nothing is saved for this yet.',
              );
            }),
          ],
          child: themed(const ConversationListScreen()),
        ),
      );
      await settle(tester);
      expect(find.text('Default chat'), findsOneWidget);

      ProviderScope.containerOf(
        tester.element(find.byType(ConversationListScreen)),
      ).read(activeProfileProvider.notifier).select('ananta');
      await settle(tester);

      expect(find.text('Default chat'), findsNothing);
      expect(find.text('Could not load conversations'), findsOneWidget);
      expect(find.textContaining('836'), findsNothing);
    },
  );

  testWidgets('the header names the server and the link', (tester) async {
    await tester.pumpWidget(home(const []));
    await settle(tester);
    // One grey line: ready when the link is up, with the host.
    expect(find.text('Iris is ready · h.example'), findsOneWidget);
  });

  testWidgets('lists conversations with when and where they started', (
    tester,
  ) async {
    await tester.pumpWidget(
      home([
        ConversationSummary(
          id: 'a',
          title: 'Fix the build',
          startedAt: DateTime.now().subtract(const Duration(hours: 3)),
          messageCount: 12,
          source: 'telegram',
        ),
      ]),
    );
    await settle(tester);
    expect(find.text('Fix the build'), findsOneWidget);
    expect(find.text('3h ago · telegram'), findsOneWidget);
  });

  testWidgets('an empty profile invites a first conversation', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(home(const []));
    await settle(tester);
    expect(find.text('No conversations yet'), findsOneWidget);
    expect(find.bySemanticsLabel('New conversation'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('tapping a conversation opens it', (tester) async {
    backend.historyResult = const Ok([UserTurn(id: '1', text: 'earlier')]);
    await tester.pumpWidget(
      home(const [ConversationSummary(id: 'a', title: 'Fix the build')]),
    );
    await settle(tester);
    await tester.tap(find.text('Fix the build'));
    // The route transition, then the history load.
    await tester.pump(const Duration(milliseconds: 600));
    await settle(tester);
    expect(backend.calls, contains('history a'));
    expect(find.text('earlier'), findsOneWidget);
  });

  testWidgets('more conversations load at the end of the list', (tester) async {
    backend.conversationsResult = const Ok([
      ConversationSummary(id: 'b', title: 'Second'),
    ]);
    await tester.pumpWidget(
      home(const [ConversationSummary(id: 'a', title: 'First')], total: 2),
    );
    await settle(tester);
    await tester.tap(find.text('Show more'));
    await settle(tester);
    await settle(tester);
    expect(backend.calls, contains('conversations 1'));
    expect(find.text('Second'), findsOneWidget);
    expect(find.text('Show more'), findsNothing);
  });

  testWidgets('with several profiles, the pill switches profile', (
    tester,
  ) async {
    await tester.pumpWidget(
      home(
        const [],
        profiles: const [
          AgentProfile(name: 'default', isDefault: true),
          AgentProfile(name: 'ananta', model: 'gpt-6-luna'),
        ],
      ),
    );
    await settle(tester);
    // The pill shows the profile name as it is stored.
    await tester.tap(find.text('default'));
    await tester.pump(const Duration(milliseconds: 400));
    await settle(tester);
    await tester.tap(find.text('ananta'));
    await tester.pump(const Duration(milliseconds: 400));
    await settle(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ConversationListScreen)),
    );
    expect(container.read(activeProfileProvider), 'ananta');
    expect(find.text('ananta'), findsOneWidget);
  });

  testWidgets('a single profile shows no picker', (tester) async {
    await tester.pumpWidget(
      home(
        const [],
        profiles: const [AgentProfile(name: 'default', isDefault: true)],
      ),
    );
    await settle(tester);
    // No picker means no chevron: the pill is a label only.
    expect(find.byIcon(Icons.keyboard_arrow_down), findsNothing);
  });

  testWidgets('home shows no usage rows even when a provider reports', (
    tester,
  ) async {
    backend.modelOptionsResult = const Ok(
      ModelOptions(
        provider: 'openai-codex',
        providers: [
          ModelProvider(
            slug: 'openai-codex',
            name: 'OpenAI Codex',
            models: ['m'],
            isCurrent: true,
            usage: ProviderUsage(
              windows: [UsageWindow(label: 'Session', usedPercent: 10)],
            ),
          ),
        ],
      ),
    );
    await tester.pumpWidget(home(const []));
    await tester.pumpAndSettle();
    expect(find.text('OpenAI Codex'), findsNothing);
  });

  test('the hero line says ready and the host when live, else the link', () {
    expect(
      homeLinkLine(live: true, headline: 'Connected', host: 'h.example'),
      'Iris is ready · h.example',
    );
    expect(
      homeLinkLine(live: false, headline: 'Reconnecting', host: 'h.example'),
      'Reconnecting · h.example',
    );
    expect(
      homeLinkLine(live: true, headline: 'Connected', host: ''),
      'Iris is ready',
    );
  });

  testWidgets('the hero has the orb, the serif greeting at 34 and no mono', (
    tester,
  ) async {
    await tester.pumpWidget(home(const []));
    await settle(tester);
    expect(tester.getSize(find.byType(IrisOrb)).width, 84);
    final greeting = tester.widget<Text>(find.textContaining(RegExp('^Good ')));
    expect(greeting.style!.fontSize, 34);
    expect(greeting.style!.fontFamily, IrisFonts.serif);
    final mono = find.byWidgetPredicate(
      (w) => w is Text && w.style?.fontFamily == IrisFonts.mono,
    );
    expect(mono, findsNothing);
    expect(find.textContaining(RegExp(r'\d+ conversations')), findsNothing);
  });

  testWidgets(
    'the top bar has search and settings at 44, and a grey Demo chip',
    (tester) async {
      await tester.pumpWidget(
        home(const [], overrides: [demoModeProvider.overrideWithValue(true)]),
      );
      await settle(tester);
      for (final icon in [Icons.search, Icons.tune]) {
        final button = find.ancestor(
          of: find.byIcon(icon),
          matching: find.byType(IrisCircleButton),
        );
        expect(tester.getSize(button), const Size(44, 44));
      }
      final palette = tester.element(find.text('Demo')).palette;
      expect(
        tester.widget<Text>(find.text('Demo')).style!.color,
        palette.inkMuted,
      );
    },
  );

  testWidgets(
    'the profile pill reads Profile over the name, chevron with several',
    (tester) async {
      await tester.pumpWidget(
        home(
          const [],
          profiles: const [
            AgentProfile(name: 'default', isDefault: true),
            AgentProfile(name: 'ananta'),
          ],
        ),
      );
      await settle(tester);
      final palette = tester.element(find.text('Profile')).palette;
      expect(tester.widget<Text>(find.text('Profile')).style!.fontSize, 12);
      final name = tester.widget<Text>(find.text('default')).style!;
      expect(name.fontSize, 15);
      expect(name.fontWeight, FontWeight.w500);
      expect(find.byIcon(Icons.keyboard_arrow_down), findsOneWidget);
      final tinted = find.byWidgetPredicate(
        (w) =>
            w is Container &&
            w.decoration is BoxDecoration &&
            (w.decoration! as BoxDecoration).color == palette.accentQuiet,
      );
      expect(tinted, findsNothing);
    },
  );

  testWidgets('a link in trouble colours its word; connecting does not', (
    tester,
  ) async {
    Future<Color?> lineColour(LinkPhase phase) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(home(const [], phase: phase));
      await settle(tester);
      return tester.widget<Text>(find.textContaining('h.example')).style?.color;
    }

    final retrying = await lineColour(LinkPhase.retrying);
    final connecting = await lineColour(LinkPhase.connecting);
    final palette = tester.element(find.byType(ConversationListScreen)).palette;
    expect(retrying, palette.colorFor(AgentState.offline));
    expect(connecting, palette.inkMuted);
  });

  testWidgets('pull to refresh spins in ink, not the accent', (tester) async {
    await tester.pumpWidget(
      home(const [ConversationSummary(id: 'a', title: 'Fix the build')]),
    );
    await settle(tester);
    final palette = tester.element(find.byType(RefreshIndicator)).palette;
    expect(
      tester.widget<RefreshIndicator>(find.byType(RefreshIndicator)).color,
      palette.ink,
    );
  });

  group('the bar folds in the hero', () {
    final rows = [
      for (var i = 0; i < 20; i++)
        ConversationSummary(id: '$i', title: 'Conversation $i'),
    ];

    double offset(WidgetTester tester) => tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .pixels;

    testWidgets('scrolling the hero away shows the link in the bar', (
      tester,
    ) async {
      await tester.pumpWidget(home(rows));
      await settle(tester);
      // The bar's own link is not built while the hero is in view.
      expect(find.text('Connected'), findsNothing);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(find.text('Connected'), findsOneWidget);
      // Back to the top, and it leaves again.
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 600));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();
      expect(find.text('Connected'), findsNothing);
    });

    testWidgets('a short pull settles back to the full hero', (tester) async {
      await tester.pumpWidget(home(rows));
      await settle(tester);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -30));
      await tester.pumpAndSettle();
      expect(offset(tester), 0);
      expect(find.text('Connected'), findsNothing);
    });

    testWidgets('past halfway, it settles into the compact bar', (
      tester,
    ) async {
      await tester.pumpWidget(home(rows));
      await settle(tester);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -100));
      await tester.pumpAndSettle();
      // Fully folded: the bar's link at full strength, not partway in.
      final link = tester.widget<Opacity>(
        find
            .ancestor(
              of: find.text('Connected'),
              matching: find.byType(Opacity),
            )
            .first,
      );
      expect(link.opacity, 1);
    });

    testWidgets('the compact link opens the link detail', (tester) async {
      await tester.pumpWidget(home(rows));
      await settle(tester);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -400));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Connected'));
      // The push, then the route transition.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(LinkStatusScreen), findsOneWidget);
    });
  });

  group('the list passes under the bar', () {
    final rows = [
      for (var i = 0; i < 20; i++)
        ConversationSummary(id: '$i', title: 'Conversation $i'),
    ];

    testWidgets(
      'the bar is clear at rest and frosted once the hero is under it',
      (tester) async {
        await tester.pumpWidget(home(rows));
        await settle(tester);
        expect(find.byKey(const Key('home-bar-frost')), findsNothing);
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -400));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('home-bar-frost')), findsOneWidget);
      },
    );

    testWidgets('at 200% text the hero starts below the bar', (tester) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(390, 844),
            disableAnimations: true,
            textScaler: TextScaler.linear(2),
          ),
          child: home(rows),
        ),
      );
      await settle(tester);
      await tester.pump();
      final bar = tester.getBottomLeft(find.byType(IrisCircleButton).first).dy;
      expect(
        tester.getTopLeft(find.byType(IrisOrb)).dy,
        greaterThanOrEqualTo(bar),
      );
    });

    testWidgets('offline, the line sits under the bar and the hero below it', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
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
              (ref) async => ConversationPage(items: rows, total: rows.length),
            ),
            profilesProvider.overrideWith(
              (ref) async => const <AgentProfile>[],
            ),
          ],
          child: themed(const ConversationListScreen(), offline: true),
        ),
      );
      await settle(tester);
      await tester.pump();
      final line = find.text('Offline · saved 2h ago');
      expect(line, findsOneWidget);
      final bar = tester.getBottomLeft(find.byType(IrisCircleButton).first).dy;
      expect(tester.getTopLeft(line).dy, greaterThanOrEqualTo(bar));
      expect(
        tester.getTopLeft(find.byType(IrisOrb)).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(line).dy),
      );
    });
  });

  group('the composer', () {
    final rows = [
      for (var i = 0; i < 12; i++)
        ConversationSummary(id: '$i', title: 'Conversation $i'),
    ];
    final palette = IrisThemeData(
      skin: IrisSkin.graphite,
      isDark: true,
    ).palette;

    Finder pill() => find.ancestor(
      of: find.text('Ask Iris anything…'),
      matching: find.byType(IrisGlassBox),
    );

    testWidgets('is a frosted pill with a near-white send circle', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(390, 844)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(home(rows));
      await settle(tester);
      final box = tester.widget<IrisGlassBox>(pill());
      expect(box.frosted, isTrue);
      final rect = tester.getRect(pill());
      expect(rect.height, 56);
      expect(rect.left, 16);
      expect(rect.right, 390 - 16);
      expect(rect.bottom, 844 - 22);
      final circle = find.ancestor(
        of: find.byType(SendGlyph),
        matching: find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox &&
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).color == palette.ink,
        ),
      );
      expect(circle, findsOneWidget);
      expect(tester.getSize(circle), const Size(40, 40));
      expect(
        tester.widget<SendGlyph>(find.byType(SendGlyph)).color,
        palette.inkInverse,
      );
      expect(
        tester.widget<Text>(find.text('Ask Iris anything…')).style!.color,
        palette.inkMuted,
      );
      expect(find.bySemanticsLabel('New conversation'), findsOneWidget);
    });

    testWidgets('is half there while the link is not up', (tester) async {
      await tester.pumpWidget(home(rows, phase: LinkPhase.connecting));
      await settle(tester);
      final opacity = tester.widget<Opacity>(
        find.ancestor(of: pill(), matching: find.byType(Opacity)).first,
      );
      expect(opacity.opacity, .5);
    });

    testWidgets('the last card scrolls clear of the composer', (tester) async {
      tester.view
        ..physicalSize = const Size(390, 844)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(home(rows));
      await settle(tester);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -6000));
      await tester.pumpAndSettle();
      expect(
        tester.getBottomLeft(find.text('Archived')).dy,
        lessThanOrEqualTo(tester.getTopLeft(pill()).dy - 12),
      );
    });
  });

  group('managing conversations', () {
    final rows = [
      const ConversationSummary(id: 'a', title: 'Fix the build'),
      const ConversationSummary(id: 'b', title: 'Plan the week'),
    ];

    testWidgets('rename from a long press', (tester) async {
      await tester.pumpWidget(home(rows));
      await settle(tester);
      await tester.longPress(find.text('Fix the build'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText).last, 'Fix CI');
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(backend.renames, [('a', 'Fix CI')]);
      expect(find.text('Fix CI'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('a refused rename puts the old title back', (tester) async {
      backend.renameResult = const Err(
        IrisFailure(FailureKind.rejected, message: 'nope'),
      );
      await tester.pumpWidget(home(rows));
      await settle(tester);
      await tester.longPress(find.text('Fix the build'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText).last, 'Fix CI');
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Fix the build'), findsOneWidget);
      expect(find.textContaining('Could not rename'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('archive hides the row; undo brings it back', (tester) async {
      await tester.pumpWidget(home(rows));
      await settle(tester);
      await tester.longPress(find.text('Fix the build'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Archive'));
      await tester.pumpAndSettle();
      expect(backend.archives, [('a', true)]);
      expect(find.text('Fix the build'), findsNothing);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(backend.archives, [('a', true), ('a', false)]);
      expect(find.text('Fix the build'), findsOneWidget);
    });

    testWidgets('a refused archive brings the row back', (tester) async {
      backend.archiveResult = const Err(IrisFailure(FailureKind.offline));
      await tester.pumpWidget(home(rows));
      await settle(tester);
      await tester.longPress(find.text('Fix the build'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Archive'));
      await tester.pumpAndSettle();
      expect(find.text('Fix the build'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('show more skips past the rows archived here', (tester) async {
      // The server no longer counts 'a', so the next page starts one earlier.
      backend.conversationsResult = const Ok([
        ConversationSummary(id: 'c', title: 'Third'),
      ]);
      await tester.pumpWidget(home(rows, total: 3));
      await settle(tester);
      await tester.longPress(find.text('Fix the build'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Archive'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Show more'));
      await tester.pumpAndSettle();
      expect(backend.calls, contains('conversations 1'));
      expect(find.text('Third'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets(
      'a refresh in flight keeps archived and renamed rows as they were',
      (tester) async {
        final reload = Completer<void>();
        var asks = 0;
        await tester.pumpWidget(
          ProviderScope(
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
              conversationsProvider.overrideWith((ref) async {
                if (asks++ > 0) await reload.future;
                return ConversationPage(items: rows, total: rows.length);
              }),
              profilesProvider.overrideWith((ref) async => const []),
            ],
            child: themed(const ConversationListScreen()),
          ),
        );
        await settle(tester);
        await tester.longPress(find.text('Fix the build'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Archive'));
        await tester.pumpAndSettle();
        // The archive toast is over the lower rows of the next menu (it is
        // taller now, with a Delete row); let the toast go first.
        await tester.pump(const Duration(seconds: 6));
        await tester.longPress(find.text('Plan the week'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Rename'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byType(EditableText).last,
          'Plan next week',
        );
        await tester.pump();
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        // Pull down: the list starts loading again, still holding the old rows.
        await tester.fling(find.byType(ListView), const Offset(0, 300), 1000);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(asks, 2);
        expect(find.text('Fix the build'), findsNothing);
        expect(find.text('Plan next week'), findsOneWidget);
        reload.complete();
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 5));
      },
    );

    testWidgets('undo after a refresh brings the conversation back', (
      tester,
    ) async {
      var served = List.of(rows);
      backend.onArchived = (id, {required archived}) {
        if (archived) {
          served = [
            for (final r in served)
              if (r.id != id) r,
          ];
        } else {
          served = List.of(rows);
        }
      };
      await tester.pumpWidget(
        ProviderScope(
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
              (ref) async =>
                  ConversationPage(items: served, total: served.length),
            ),
            profilesProvider.overrideWith((ref) async => const []),
          ],
          child: themed(const ConversationListScreen()),
        ),
      );
      await settle(tester);
      await tester.longPress(find.text('Fix the build'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Archive'));
      await tester.pumpAndSettle();
      // The list is fetched again before Undo is tapped: it no longer holds 'a'.
      await tester.fling(find.byType(ListView), const Offset(0, 300), 1000);
      await tester.pumpAndSettle();
      expect(served.length, 1);
      expect(find.text('Fix the build'), findsNothing);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(find.text('Fix the build'), findsOneWidget);
    });

    testWidgets('Archived opens the archived screen', (tester) async {
      backend.archivedResult = const Ok([
        ConversationSummary(id: 'z', title: 'Old notes'),
      ]);
      await tester.pumpWidget(home(rows));
      await settle(tester);
      await tester.scrollUntilVisible(
        find.text('Archived'),
        200,
        // The list, not the search field's own scrollable.
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Archived'));
      await tester.pumpAndSettle();
      expect(find.text('Old notes'), findsOneWidget);
    });
  });

  group('search in the bar', () {
    final rows = [
      const ConversationSummary(id: 'a', title: 'Fix the build'),
      const ConversationSummary(id: 'b', title: 'Plan the week'),
    ];

    testWidgets('the search button swaps the bar for a field and Cancel', (
      tester,
    ) async {
      await tester.pumpWidget(home(rows));
      await settle(tester);
      expect(find.byType(SearchField), findsNothing);
      await openSearch(tester);
      expect(find.byType(SearchField), findsOneWidget);
      final editable = tester.widget<EditableText>(find.byType(EditableText));
      expect(editable.focusNode.hasFocus, isTrue);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.bySemanticsLabel('Settings'), findsNothing);
      expect(find.byType(IrisOrb), findsNothing);
      expect(find.text('Recent'), findsNothing);
    });

    testWidgets(
      'Cancel clears the query, closes search and restores the list',
      (tester) async {
        await tester.pumpWidget(home(rows));
        await settle(tester);
        await openSearch(tester);
        await tester.enterText(find.byType(EditableText), 'plan');
        await tester.pump();
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.byType(SearchField), findsNothing);
        expect(find.text('Recent'), findsOneWidget);
        final container = ProviderScope.containerOf(
          tester.element(find.byType(ConversationListScreen)),
        );
        expect(container.read(searchScopeProvider), SearchScope.here);
      },
    );

    testWidgets('system back closes search before it leaves home', (
      tester,
    ) async {
      await tester.pumpWidget(home(rows));
      await settle(tester);
      await openSearch(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(SearchField), findsNothing);
      expect(find.byType(ConversationListScreen), findsOneWidget);
    });

    testWidgets('recent searches are glass chips and Clear is grey', (
      tester,
    ) async {
      await tester.pumpWidget(
        home(
          rows,
          overrides: [
            recentSearchesProvider.overrideWith(
              () => _RecentAlready(['heartbeat']),
            ),
          ],
        ),
      );
      await settle(tester);
      await openSearch(tester);
      expect(
        find.ancestor(
          of: find.text('heartbeat'),
          matching: find.byType(IrisGlassBox),
        ),
        findsOneWidget,
      );
      final clear = tester.widget<Text>(find.text('Clear'));
      final palette = IrisThemeData(
        skin: IrisSkin.graphite,
        isDark: true,
      ).palette;
      expect(clear.style!.color, palette.inkMuted);
    });

    testWidgets('hits are cards and the match is underlined, not coloured', (
      tester,
    ) async {
      backend.searchResult = const Ok([
        SearchHit(
          storedId: 'c',
          title: 'Build notes',
          snippet: [SnippetRun('the '), SnippetRun('build', matched: true)],
        ),
      ]);
      await tester.pumpWidget(home(rows));
      await settle(tester);
      await openSearch(tester);
      await tester.enterText(find.byType(EditableText), 'build');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(SearchHitRow),
          matching: find.byType(IrisCard),
        ),
        findsOneWidget,
      );
      final title = tester.widget<Text>(
        find.descendant(
          of: find.byType(SearchHitRow),
          matching: find.byWidgetPredicate(
            (w) =>
                w is Text &&
                w.textSpan != null &&
                w.textSpan!.toPlainText() == 'Build notes',
          ),
        ),
      );
      final spans = (title.textSpan! as TextSpan).children!.cast<TextSpan>();
      final match = spans.firstWhere(
        (s) => s.style?.decoration == TextDecoration.underline,
      );
      expect(match.style!.color, isNull);
    });
  });

  group('search', () {
    final rows = [
      const ConversationSummary(id: 'a', title: 'Fix the build'),
      const ConversationSummary(id: 'b', title: 'Plan the week'),
    ];

    Future<void> search(WidgetTester tester, String query) async {
      if (find.byType(SearchField).evaluate().isEmpty) await openSearch(tester);
      await tester.enterText(
        find.descendant(
          of: find.byType(SearchField),
          matching: find.byType(EditableText),
        ),
        query,
      );
      await tester.pump();
    }

    testWidgets('typing filters at once, then the server answers', (
      tester,
    ) async {
      backend.searchResult = const Ok([
        SearchHit(
          storedId: 'c',
          title: 'Deploy notes',
          snippet: [
            SnippetRun('the '),
            SnippetRun('build', matched: true),
            SnippetRun(' broke'),
          ],
        ),
      ]);
      await tester.pumpWidget(home(rows));
      await settle(tester);
      await search(tester, 'build');
      // Local first: the loaded row whose title matches.
      expect(find.text('Fix the build'), findsOneWidget);
      expect(find.text('Plan the week'), findsNothing);
      // After the pause, the server's hits replace it.
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(backend.searches, ['build']);
      expect(find.text('Deploy notes'), findsOneWidget);
      expect(find.text('the build broke', findRichText: true), findsOneWidget);
    });

    testWidgets('archived hits are left out', (tester) async {
      backend.searchResult = const Ok([
        SearchHit(storedId: 'c', title: 'Old one', archived: true),
      ]);
      await tester.pumpWidget(home(rows));
      await settle(tester);
      await search(tester, 'old');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('Old one'), findsNothing);
      expect(find.text('No chats mention \u2018old\u2019.'), findsOneWidget);
    });

    testWidgets('a failed server search keeps the local matches', (
      tester,
    ) async {
      backend.searchResult = const Err(IrisFailure(FailureKind.offline));
      await tester.pumpWidget(home(rows));
      await settle(tester);
      await search(tester, 'week');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('Plan the week'), findsOneWidget);
      expect(find.text("Couldn't search the server"), findsOneWidget);
    });

    testWidgets('a conversation archived here is left out of the matches', (
      tester,
    ) async {
      backend.searchResult = const Ok([
        SearchHit(storedId: 'a', title: 'Fix the build'),
        SearchHit(storedId: 'c', title: 'Build notes'),
      ]);
      await tester.pumpWidget(home(rows));
      await settle(tester);
      await tester.longPress(find.text('Fix the build'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Archive'));
      await tester.pumpAndSettle();
      await search(tester, 'build');
      // Local matches first, then the server's hits (which still list 'a').
      expect(find.text('Fix the build'), findsNothing);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Build notes'), findsOneWidget);
      expect(find.text('Fix the build'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('a title changed here is what search matches and shows', (
      tester,
    ) async {
      await tester.pumpWidget(home(rows));
      await settle(tester);
      await tester.longPress(find.text('Fix the build'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText).last, 'Ship the app');
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      await search(tester, 'ship');
      expect(find.text('Ship the app'), findsOneWidget);
      await search(tester, 'build');
      expect(find.text('Ship the app'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('Cancel clears the query and brings the list back', (
      tester,
    ) async {
      await tester.pumpWidget(home(rows));
      await settle(tester);
      await search(tester, 'week');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byType(SearchField), findsNothing);
      expect(find.text('Fix the build'), findsOneWidget);
      expect(find.text('Plan the week'), findsOneWidget);
    });
  });

  test('local matches compare case-insensitively on the title', () {
    final rows = [
      const ConversationSummary(id: 'a', title: 'Fix The Build'),
      const ConversationSummary(id: 'b', title: 'Plan'),
    ];
    expect(localMatches(rows, 'the b').map((r) => r.id), ['a']);
    expect(localMatches(rows, '  '), rows);
  });

  Future<void> openDelete(WidgetTester tester) async {
    await tester.pumpWidget(
      home(const [
        ConversationSummary(id: 'stored-1', title: 'Weekly planning'),
      ]),
    );
    await settle(tester);
    await tester.longPress(find.text('Weekly planning'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'long-press, Delete, confirm removes the row and tells the server',
    (tester) async {
      await openDelete(tester);
      // The confirm sheet's button is now the only "Delete" on screen.
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(backend.deletes, ['stored-1']);
      expect(find.text('Weekly planning'), findsNothing);
    },
  );

  testWidgets('a live chat refuses to delete and the row stays', (
    tester,
  ) async {
    backend.deleteResult = const Err(
      IrisFailure(
        FailureKind.rejected,
        message: 'cannot delete an active session',
      ),
    );
    await openDelete(tester);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Weekly planning'), findsOneWidget);
    expect(
      find.text('Stop the reply before deleting this chat.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'a chat home knows is replying is not deleted, even if the server would',
    (tester) async {
      // The user's server accepts a REST delete of a live chat.
      backend.activeResult = const Ok([
        LiveStatus(runtimeId: 'run-1', storedId: 'stored-1', status: 'working'),
      ]);
      await openDelete(tester);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(backend.deletes, isEmpty);
      expect(find.text('Weekly planning'), findsWidgets);
      expect(
        find.text('Stop the reply before deleting this chat.'),
        findsOneWidget,
      );
      expect(find.text('Open'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    },
  );

  testWidgets('cancelling the confirm deletes nothing', (tester) async {
    await openDelete(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(backend.deletes, isEmpty);
    expect(find.text('Weekly planning'), findsOneWidget);
  });

  const twoChats = [
    ConversationSummary(id: 'stored-1', title: 'Weekly planning'),
    ConversationSummary(id: 'stored-2', title: 'Runbook'),
  ];

  testWidgets('Pinned sits above Recent and is hidden when nothing is pinned', (
    tester,
  ) async {
    await tester.pumpWidget(home(twoChats));
    await settle(tester);
    expect(find.text('Pinned'), findsNothing);
    await tester.longPress(find.text('Runbook'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pin'));
    await tester.pumpAndSettle();
    expect(find.text('Pinned'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Pinned')).dy,
      lessThan(tester.getTopLeft(find.text('Recent')).dy),
    );
    expect(
      find.text('Runbook'),
      findsOneWidget,
      reason: 'listed once, not twice',
    );
  });

  testWidgets(
    'the menu offers Unpin for a pinned chat, and unpinning hides the section',
    (tester) async {
      await tester.pumpWidget(
        home(
          twoChats,
          overrides: [
            pinsProvider.overrideWith(() => _PinnedAlready(['stored-2'])),
          ],
        ),
      );
      await settle(tester);
      expect(find.text('Pinned'), findsOneWidget);
      await tester.longPress(find.text('Runbook'));
      await tester.pumpAndSettle();
      expect(find.text('Pin'), findsNothing);
      await tester.tap(find.text('Unpin'));
      await tester.pumpAndSettle();
      expect(find.text('Pinned'), findsNothing);
    },
  );

  testWidgets(
    'a running chat stays in its section, lit, with no Live section',
    (tester) async {
      await tester.pumpWidget(
        home(
          twoChats,
          overrides: [
            liveChatsProvider.overrideWith(
              (ref) => Stream.value({
                'stored-1': const LiveStatus(
                  runtimeId: 'r1',
                  storedId: 'stored-1',
                  status: 'working',
                ),
              }),
            ),
          ],
        ),
      );
      await settle(tester);
      await settle(tester);
      expect(find.text('Live'), findsNothing);
      expect(find.text('Recent'), findsOneWidget);
      expect(find.text('Working'), findsOneWidget);
      expect(find.text('Weekly planning'), findsOneWidget);
    },
  );

  testWidgets('sections are 24 below what is above and cards 12 apart', (
    tester,
  ) async {
    await tester.pumpWidget(home(twoChats));
    await settle(tester);
    final cards = find.byType(IrisCard);
    expect(
      tester.getTopLeft(cards.at(1)).dy - tester.getBottomLeft(cards.at(0)).dy,
      12,
    );
    expect(
      tester.getTopLeft(cards.first).dy -
          tester.getBottomLeft(find.text('Recent')).dy,
      closeTo(10, 4), // the label's line box sits inside its 10 px gap
    );
  });

  testWidgets('Archived is a glass row with an icon tile', (tester) async {
    await tester.pumpWidget(home(twoChats));
    await settle(tester);
    expect(find.widgetWithText(IrisSettingsRow, 'Archived'), findsOneWidget);
  });

  testWidgets('loading shows glass cards with grey bars', (tester) async {
    await tester.pumpWidget(home(const [], loading: true));
    await settle(tester);
    expect(find.byType(IrisCard), findsNWidgets(4));
    expect(
      find.descendant(
        of: find.byType(IrisCard).first,
        matching: find.byType(IrisSkeleton),
      ),
      findsNWidgets(2),
    );
  });

  testWidgets('an empty list is a glass card', (tester) async {
    await tester.pumpWidget(home(const []));
    await settle(tester);
    expect(
      find.descendant(
        of: find.byType(IrisCard),
        matching: find.text('No conversations yet'),
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'a pin on a chat outside the loaded page is read once and shown',
    (tester) async {
      backend.conversationResult = const Ok(
        ConversationSummary(id: 'old-1', title: 'Old notes'),
      );
      await tester.pumpWidget(
        home(
          twoChats,
          overrides: [
            pinsProvider.overrideWith(() => _PinnedAlready(['old-1'])),
          ],
        ),
      );
      await settle(tester);
      await settle(tester);
      expect(backend.conversationReads, ['old-1']);
      expect(find.text('Old notes'), findsOneWidget);
      expect(find.text('Pinned'), findsOneWidget);
    },
  );

  testWidgets('a pin on a chat that no longer exists is dropped quietly', (
    tester,
  ) async {
    await tester.pumpWidget(
      home(
        twoChats,
        overrides: [
          pinsProvider.overrideWith(() => _PinnedAlready(['gone-1'])),
        ],
      ),
    );
    await settle(tester);
    await settle(tester);
    expect(backend.conversationReads, ['gone-1']);
    expect(find.text('Pinned'), findsNothing);
  });

  testWidgets(
    'Branch from the menu copies the chat, remembers the parent and opens the child',
    (tester) async {
      await tester.pumpWidget(
        home(const [
          ConversationSummary(id: 'stored-1', title: 'Weekly planning'),
        ]),
      );
      await settle(tester);
      await tester.longPress(find.text('Weekly planning'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Branch'));
      await tester.pumpAndSettle();
      expect(backend.branches, ['stored-1']);
      expect(find.textContaining('Branched from'), findsOneWidget);
    },
  );

  group('search results', () {
    const threeChats = [
      ConversationSummary(id: 'a', title: 'Nightly backup to cold storage'),
      ConversationSummary(id: 'b', title: 'Investigate worker heartbeat gaps'),
      ConversationSummary(id: 'c', title: 'Hermes server runbook'),
    ];

    List<SearchHit> threeHits() => [
      SearchHit(
        storedId: 'a',
        title: 'Nightly backup to cold storage',
        matches: 4,
        lastActive: DateTime.now(),
        snippet: const [
          SnippetRun('…the '),
          SnippetRun('backup', matched: true),
          SnippetRun(' at 02:00 saturates the disk…'),
        ],
      ),
      SearchHit(
        storedId: 'b',
        title: 'Investigate worker heartbeat gaps',
        matches: 2,
        lastActive: DateTime.now(),
        snippet: const [
          SnippetRun('move the '),
          SnippetRun('backup', matched: true),
          SnippetRun(' to 04:30'),
        ],
      ),
      SearchHit(
        storedId: 'c',
        title: 'Hermes server runbook',
        lastActive: DateTime.now(),
        snippet: const [
          SnippetRun('Restore from the cold '),
          SnippetRun('backup', matched: true),
        ],
      ),
    ];

    /// Types [query] and lets the 200 ms debounce and the server answer land.
    Future<void> type(WidgetTester tester, String query) async {
      if (find.byType(SearchField).evaluate().isEmpty) await openSearch(tester);
      await tester.enterText(find.byType(EditableText), query);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    bool marked(InlineSpan span) {
      var found = false;
      span.visitChildren((s) {
        if (s is TextSpan && s.style?.decoration == TextDecoration.underline) {
          found = true;
        }
        return true;
      });
      return found;
    }

    testWidgets(
      'results are headed by chats and matches, with each hit’s own count',
      (tester) async {
        backend.searchResult = Ok(threeHits());
        await tester.pumpWidget(home(threeChats));
        await settle(tester);
        await type(tester, 'backup');
        expect(find.text('3 chats · 7 matches'), findsOneWidget);
        expect(find.textContaining('4 matches'), findsOneWidget);
        expect(find.textContaining('1 match'), findsOneWidget);
      },
    );

    testWidgets('coming back from a hit\'s chat asks the server again', (
      tester,
    ) async {
      backend.searchResult = Ok(threeHits());
      await tester.pumpWidget(home(threeChats));
      await settle(tester);
      await type(tester, 'backup');
      expect(find.text('3 chats · 7 matches'), findsOneWidget);

      await tester.tap(find.text('Hermes server runbook').last);
      await tester.pump(const Duration(milliseconds: 600));
      await settle(tester);
      // Deleted from the chat's own menu: the server no longer has it.
      backend.searchResult = Ok(threeHits().take(2).toList());
      Navigator.of(tester.element(find.byType(ChatScreen))).pop();
      await tester.pump(const Duration(milliseconds: 600));
      await settle(tester);

      expect(find.text('2 chats · 6 matches'), findsOneWidget);
    });

    testWidgets('matched words are highlighted in the snippet', (tester) async {
      backend.searchResult = Ok(threeHits());
      await tester.pumpWidget(home(threeChats));
      await settle(tester);
      await type(tester, 'backup');
      expect(
        find.byWidgetPredicate(
          (w) => w is Text && w.textSpan != null && marked(w.textSpan!),
        ),
        findsWidgets,
      );
    });

    testWidgets('an empty focused field shows recent searches, newest first', (
      tester,
    ) async {
      await tester.pumpWidget(
        home(
          threeChats,
          overrides: [
            recentSearchesProvider.overrideWith(
              () => _RecentAlready(['heartbeat', 'passkey']),
            ),
          ],
        ),
      );
      await settle(tester);
      await openSearch(tester);
      expect(find.text('Recent searches'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('heartbeat')).dx,
        lessThan(tester.getTopLeft(find.text('passkey')).dx),
      );
      await tester.tap(find.text('passkey'));
      await tester.pump();
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        'passkey',
      );
    });

    testWidgets('recent searches never take the list\'s place unfocused', (
      tester,
    ) async {
      await tester.pumpWidget(
        home(
          threeChats,
          overrides: [
            recentSearchesProvider.overrideWith(
              () => _RecentAlready(['heartbeat']),
            ),
          ],
        ),
      );
      await settle(tester);
      expect(find.text('Recent searches'), findsNothing);
      expect(find.text(threeChats.first.title), findsOneWidget);
    });

    testWidgets('Clear forgets the recent searches', (tester) async {
      await tester.pumpWidget(
        home(
          threeChats,
          overrides: [
            recentSearchesProvider.overrideWith(
              () => _RecentAlready(['heartbeat']),
            ),
          ],
        ),
      );
      await settle(tester);
      await openSearch(tester);
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(find.text('heartbeat'), findsNothing);
    });

    testWidgets(
      'a search that finds nothing says what was searched and how to retry',
      (tester) async {
        backend.searchResult = const Ok([]);
        await tester.pumpWidget(home(threeChats));
        await settle(tester);
        await type(tester, 'kubernetes');
        expect(
          find.text('No chats mention \u2018kubernetes\u2019.'),
          findsOneWidget,
        );
        expect(
          find.text('Try fewer words or a different spelling.'),
          findsOneWidget,
        );
      },
    );

    testWidgets('a search that found something is remembered once', (
      tester,
    ) async {
      backend.searchResult = Ok(threeHits());
      await tester.pumpWidget(home(threeChats));
      await settle(tester);
      await type(tester, 'backup');
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ConversationListScreen)),
      );
      expect(container.read(recentSearchesProvider), ['backup']);
      await type(tester, '');
      await type(tester, 'backup');
      expect(container.read(recentSearchesProvider), ['backup']);
    });

    testWidgets('a search that found nothing is not remembered', (
      tester,
    ) async {
      backend.searchResult = const Ok([]);
      await tester.pumpWidget(home(threeChats));
      await settle(tester);
      await type(tester, 'kubernetes');
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ConversationListScreen)),
      );
      expect(container.read(recentSearchesProvider), isEmpty);
    });
  });
}

class _PinnedAlready extends Pins {
  _PinnedAlready(this.ids);

  final List<String> ids;

  @override
  List<String> build() => ids;
}

class _RecentAlready extends RecentSearches {
  _RecentAlready(this.queries);

  final List<String> queries;

  @override
  List<String> build() => queries;
}
