/// A whole conversation screen against a scripted backend.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/app/device_state.dart';
import 'package:iris/core/failure.dart';
import 'package:iris/core/json.dart';
import 'package:iris/core/result.dart';
import 'package:iris/data/chat/attachment.dart';
import 'package:iris/data/chat/chat_backend.dart';
import 'package:iris/data/chat/chat_event.dart';
import 'package:iris/data/chat/chat_models.dart';
import 'package:iris/data/chat/connection_models.dart';
import 'package:iris/design/components/arrive.dart';
import 'package:iris/design/components/glass.dart';
import 'package:iris/design/components/iris_orb.dart';
import 'package:iris/design/components/iris_thinking_bubble.dart';
import 'package:iris/design/components/primitives.dart';
import 'package:iris/design/theme/iris_theme.dart';
import 'package:iris/design/tokens/palette.dart';
import 'package:iris/features/chat/attachment_picker.dart';
import 'package:iris/features/chat/branched_header.dart';
import 'package:iris/features/chat/chat_screen.dart';
import 'package:iris/features/chat/composer.dart';
import 'package:iris/features/chat/decision_cards.dart';
import 'package:iris/features/chat/transcript_view.dart';
import 'package:iris/features/chat/voice_recorder.dart';

import '../support/fake_chat_backend.dart';
import '../support/harness.dart';

void main() {
  late FakeChatBackend backend;

  setUp(() => backend = FakeChatBackend());
  tearDown(() => backend.close());

  Future<void> settle(WidgetTester tester) =>
      tester.pump(const Duration(milliseconds: 50));

  testWidgets('opens a stored conversation and shows its transcript', (
    tester,
  ) async {
    backend.historyResult = const Ok([
      UserTurn(id: '1', text: 'hi'),
      AssistantTurn(id: '2', text: 'hello'),
    ]);
    await tester.pumpWidget(
      themed(
        ChatScreen(
          backend: backend,
          conversationId: 'stored-1',
          title: 'Greetings',
        ),
      ),
    );
    await settle(tester);
    await settle(tester);
    expect(find.text('Greetings'), findsOneWidget);
    expect(find.text('hi'), findsOneWidget);
    expect(find.text('hello'), findsOneWidget);
  });

  testWidgets('five lines of text: the newest entry stays above the pill', (
    tester,
  ) async {
    backend.historyResult = Ok([
      for (var i = 0; i < 12; i++) AssistantTurn(id: '$i', text: 'reply $i'),
    ]);
    await tester.pumpWidget(
      themed(ChatScreen(backend: backend, conversationId: 'stored-1')),
    );
    await settle(tester);
    await settle(tester);
    final pill = find.byKey(const ValueKey('composer-pill'));
    final before = tester.getSize(pill).height;
    await tester.enterText(find.byType(EditableText), 'a\nb\nc\nd\ne');
    await settle(tester);
    await settle(tester);
    expect(tester.getSize(pill).height, greaterThan(before));
    expect(
      tester.getRect(find.text('reply 11')).bottom,
      lessThanOrEqualTo(tester.getRect(pill).top),
    );
  });

  testWidgets('a streamed reply appears as it arrives', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      themed(ChatScreen(backend: backend, conversationId: 'stored-1')),
    );
    await settle(tester);
    backend
      ..emit(const MessageStarted('run-1'))
      ..emit(const TextDelta('run-1', 'Hel'))
      ..emit(const TextDelta('run-1', 'lo'));
    await settle(tester);
    expect(find.text('Hello'), findsOneWidget);
    expect(find.bySemanticsLabel('Stop'), findsOneWidget);
    backend.emit(const MessageCompleted('run-1'));
    await settle(tester);
    // An empty composer offers the mic in Send's place.
    expect(find.bySemanticsLabel('Dictate'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('sending puts the message in the transcript and submits it', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      themed(ChatScreen(backend: backend, conversationId: 'stored-1')),
    );
    await settle(tester);
    await tester.enterText(find.byType(EditableText), 'Run the tests');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Send'));
    await settle(tester);
    expect(backend.submitted.single, ('run-1', 'Run the tests'));
    expect(find.text('Run the tests'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('after sending, a bubble waits where the reply will be', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      themed(ChatScreen(backend: backend, conversationId: 'stored-1')),
    );
    await settle(tester);
    await tester.enterText(find.byType(EditableText), 'Run the tests');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Send'));
    await settle(tester);
    expect(find.byType(PendingTurn), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('the waiting bubble goes once the reply starts', (tester) async {
    await tester.pumpWidget(
      themed(ChatScreen(backend: backend, conversationId: 'stored-1')),
    );
    await settle(tester);
    backend
      ..emit(const MessageStarted('run-1'))
      ..emit(const TextDelta('run-1', 'Hel'));
    await settle(tester);
    expect(find.text('Hel'), findsOneWidget);
    expect(find.byType(PendingTurn), findsNothing);
  });

  testWidgets(
    'a chat resumed mid-run with nothing loaded shows the bubble, not the empty state',
    (tester) async {
      backend.resumeResult = const Ok(
        ResumedConversation(runtimeId: 'run-1', running: true),
      );
      await tester.pumpWidget(
        themed(ChatScreen(backend: backend, conversationId: 'stored-1')),
      );
      await settle(tester);
      await settle(tester);
      expect(find.byType(PendingTurn), findsOneWidget);
    },
  );

  testWidgets(
    'in queue mode, sending mid-reply fills the tray, which can be emptied',
    (tester) async {
      final semantics = tester.ensureSemantics();
      backend.busyModeResult = const Ok(BusyMode.queue);
      await tester.pumpWidget(
        themed(ChatScreen(backend: backend, conversationId: 'stored-1')),
      );
      await settle(tester);
      await settle(tester);
      backend.emit(const MessageStarted('run-1'));
      await settle(tester);
      await tester.enterText(find.byType(EditableText), 'Also check node-4');
      await tester.pump();
      expect(find.text('Queue'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel(RegExp('^Queue')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(backend.submits, isEmpty);
      expect(find.text('Also check node-4'), findsOneWidget);
      expect(
        find.text('Queued messages are held on this phone'),
        findsOneWidget,
      );
      await tester.tap(find.bySemanticsLabel('Remove message 1'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Queued messages are held on this phone'), findsNothing);
      await tester.pump(const Duration(seconds: 6));
      semantics.dispose();
    },
  );

  // With the keyboard up (typing a credential) there is far less room.
  for (final keyboard in [0.0, 260.0]) {
    testWidgets(
      'a connection card with eight rows scrolls and leaves the composer on screen'
      '${keyboard > 0 ? ', keyboard up' : ''}',
      (tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        // The harness pins a larger phone; this one is the smallest supported.
        await tester.pumpWidget(
          themed(
            MediaQuery(
              data: MediaQueryData(
                size: const Size(320, 568),
                viewInsets: EdgeInsets.only(bottom: keyboard),
                disableAnimations: true,
              ),
              child: ChatScreen(backend: backend, conversationId: 'stored-1'),
            ),
          ),
        );
        await settle(tester);
        backend.emit(
          ConnectionAsked(
            ConnectionRequest.parse(
              Json.of({
                'op_id': 'op1',
                'timeout_seconds': 300,
                'targets': [
                  for (var i = 0; i < 8; i++)
                    {
                      'name': 'server-$i',
                      'kind': 'mcp',
                      'action': 'enable',
                      'state': 'pending',
                    },
                ],
              }),
              sessionId: 'run-1',
            )!,
          ),
        );
        await tester.pump(const Duration(milliseconds: 500));
        expect(tester.takeException(), isNull);
        expect(find.text('Connect · 8 items'), findsOneWidget);
        final composer = tester.getRect(find.byType(Composer));
        expect(composer.bottom, lessThanOrEqualTo(568));
        expect(composer.top, lessThan(568));
        // The card goes before the test ends, so its countdown stops.
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('an approval shows above the composer and is answered', (
    tester,
  ) async {
    backend.resumeResult = Ok(
      ResumedConversation(
        runtimeId: 'run-1',
        running: true,
        pending: [
          ApprovalAsked(
            const ApprovalRequest(
              sessionId: 'run-1',
              command: 'git push',
              description: 'Push to origin',
              choices: ['once', 'deny'],
              serverRequestId: 'srq-1',
            ),
          ),
        ],
      ),
    );
    await tester.pumpWidget(
      themed(ChatScreen(backend: backend, conversationId: 'stored-1')),
    );
    await settle(tester);
    expect(find.text('git push'), findsOneWidget);
    await tester.tap(find.text('Allow once'));
    await settle(tester);
    expect(backend.approvals, ['once']);
    expect(find.text('git push'), findsNothing);
  });

  testWidgets('a conversation that cannot be read offers a retry', (
    tester,
  ) async {
    backend.historyResult = const Err(
      IrisFailure(FailureKind.notFound, message: 'Session not found'),
    );
    await tester.pumpWidget(
      themed(ChatScreen(backend: backend, conversationId: 'stored-1')),
    );
    await settle(tester);
    expect(find.text('Could not open this conversation'), findsOneWidget);
    expect(find.text('Session not found'), findsOneWidget);
    backend.historyResult = const Ok([UserTurn(id: '1', text: 'back')]);
    await tester.tap(find.text('Try again'));
    await settle(tester);
    await settle(tester);
    expect(find.text('back'), findsOneWidget);
  });

  testWidgets('a new chat: the orb, the serif line, three glass suggestions', (
    tester,
  ) async {
    await tester.pumpWidget(themed(ChatScreen(backend: backend)));
    await settle(tester);
    await settle(tester);
    expect(
      tester.widgetList<IrisOrb>(find.byType(IrisOrb)).map((o) => o.size),
      contains(110),
    );
    final line = tester.widget<Text>(find.text('What should we\nwork on?'));
    expect(line.style!.fontSize, 30);
    final palette = tester.element(find.byType(ChatScreen)).palette;
    final cards = find.ancestor(
      of: find.byIcon(Icons.north_east),
      matching: find.byType(IrisCard),
    );
    expect(cards, findsNWidgets(3));
    for (final card in tester.widgetList<IrisCard>(cards)) {
      expect(card.radius, const Radius.circular(28));
    }
    for (final icon in tester.widgetList<Icon>(find.byIcon(Icons.north_east))) {
      expect(icon.color, palette.inkMuted);
    }
    final label = tester.widget<Text>(
      find.descendant(of: cards.first, matching: find.byType(Text)),
    );
    expect(label.style!.fontSize, 15);
    expect(label.style!.color, palette.ink);
    expect(
      tester.getRect(cards.at(1)).top - tester.getRect(cards.at(0)).bottom,
      12,
    );
  });

  testWidgets('a new chat at 320 pt and 200% text stays between the ends', (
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
          child: ChatScreen(backend: backend),
        ),
      ),
    );
    await settle(tester);
    await settle(tester);
    expect(tester.takeException(), isNull);
    final view = find.ancestor(
      of: find.text('What should we\nwork on?'),
      matching: find.byType(SingleChildScrollView),
    );
    expect(tester.getRect(view).top, greaterThan(0));
    // The end of the content still scrolls clear of the composer.
    await tester.drag(view, const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byIcon(Icons.north_east).last).bottom,
      lessThan(tester.getRect(find.byKey(const ValueKey('composer-pill'))).top),
    );
  });

  testWidgets(
    'the status bar is shaded so the transcript never meets the clock',
    (tester) async {
      await tester.pumpWidget(
        themed(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(390, 844),
              padding: EdgeInsets.only(top: 40),
              viewPadding: EdgeInsets.only(top: 40),
              disableAnimations: true,
            ),
            child: ChatScreen(backend: backend),
          ),
        ),
      );
      await settle(tester);
      final shade = tester.getRect(find.byKey(const ValueKey('status-shade')));
      expect(shade.top, 0);
      expect(shade.bottom, greaterThanOrEqualTo(40));
      final pill = tester.getRect(find.byKey(const ValueKey('header-pill')));
      expect(shade.bottom, lessThanOrEqualTo(pill.center.dy));
    },
  );

  testWidgets('the row under the composer is shaded down to the screen edge', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    backend.historyResult = const Ok([AssistantTurn(id: '1', text: 'hi')]);
    await tester.pumpWidget(
      themed(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(390, 844),
            padding: EdgeInsets.only(bottom: 24),
            viewPadding: EdgeInsets.only(bottom: 24),
            disableAnimations: true,
          ),
          child: ChatScreen(backend: backend, conversationId: 'stored-1'),
        ),
      ),
    );
    await settle(tester);
    await settle(tester);
    final shade = tester.getRect(find.byKey(const ValueKey('under-shade')));
    final pill = tester.getRect(find.byKey(const ValueKey('composer-pill')));
    expect(shade.bottom, 844);
    expect(shade.top, closeTo(pill.center.dy, 1));
  });

  testWidgets(
    'a new chat with the keyboard up: only the composer rises over it',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        themed(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(390, 844),
              viewInsets: EdgeInsets.only(bottom: 320),
              disableAnimations: true,
            ),
            child: ChatScreen(backend: backend),
          ),
        ),
      );
      await settle(tester);
      await settle(tester);
      // No shade and no cut edge riding up with the pill.
      expect(find.byKey(const ValueKey('under-shade')), findsNothing);
      final view = find.ancestor(
        of: find.text('What should we\nwork on?'),
        matching: find.byType(SingleChildScrollView),
      );
      expect(tester.getRect(view).bottom, 844);
      // The last suggestion can still be scrolled clear of the composer.
      // From above the composer, which now lies over the view's middle.
      await tester.dragFrom(const Offset(195, 300), const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.byIcon(Icons.north_east).last).bottom,
        lessThan(
          tester.getRect(find.byKey(const ValueKey('composer-pill'))).top,
        ),
      );
    },
  );

  testWidgets('a new chat starts empty and is created on send', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(themed(ChatScreen(backend: backend)));
    await settle(tester);
    expect(find.text('What should we\nwork on?'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), 'hi');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Send'));
    await settle(tester);
    expect(backend.calls, contains('create'));
    expect(backend.submitted.single, ('run-new', 'hi'));
    semantics.dispose();
  });

  testWidgets('replies sit at the left edge and the person at the right', (
    tester,
  ) async {
    // On the emulator, short replies were centred: each entry shrank to its
    // own width inside the centred readable column.
    // A phone-sized surface; the default test surface is 800 wide.
    tester.view
      ..physicalSize = const Size(390 * 3, 844 * 3)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    backend.historyResult = const Ok([
      UserTurn(id: '1', text: 'hi'),
      AssistantTurn(id: '2', text: 'ok'),
    ]);
    await tester.pumpWidget(
      themed(ChatScreen(backend: backend, conversationId: 'stored-1')),
    );
    await settle(tester);
    await settle(tester);
    expect(tester.getTopLeft(find.text('ok')).dx, lessThan(60));
    expect(tester.getTopRight(find.text('hi')).dx, greaterThan(300));
  });

  testWidgets('earlier messages load above when asked', (tester) async {
    backend
      ..historyResult = const Ok([UserTurn(id: '65', text: 'newest')])
      ..historyEarlier = const HistoryCursor(offset: 64, fromNewest: false)
      ..earlierResult = const Ok(
        HistoryPage(
          items: [UserTurn(id: '1', text: 'oldest')],
        ),
      );
    await tester.pumpWidget(
      themed(ChatScreen(backend: backend, conversationId: 'stored-1')),
    );
    await settle(tester);
    await settle(tester);
    await tester.tap(find.text('Show earlier messages'));
    await settle(tester);
    await settle(tester);
    expect(backend.calls, contains('earlier stored-1 64'));
    expect(find.text('oldest'), findsOneWidget);
    expect(find.text('Show earlier messages'), findsNothing);
  });

  group('send, think, arrive', () {
    Future<void> openChat(WidgetTester tester, {bool motion = false}) async {
      await tester.pumpWidget(
        themed(
          ChatScreen(backend: backend, conversationId: 'stored-1'),
          motion: motion,
        ),
      );
      await settle(tester);
      await settle(tester);
    }

    Future<void> send(WidgetTester tester, String text) async {
      await tester.enterText(find.byType(EditableText), text);
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('send')));
      await settle(tester);
    }

    testWidgets(
      'your sent message rises; the rest of the transcript does not',
      (tester) async {
        backend.historyResult = const Ok([
          UserTurn(id: '1', text: 'old'),
          AssistantTurn(id: '2', text: 'answer'),
        ]);
        await openChat(tester);
        expect(find.byType(SendRise), findsNothing);
        await send(tester, 'hi');
        expect(find.byType(SendRise), findsOneWidget);
        expect(
          find.ancestor(of: find.text('hi'), matching: find.byType(SendRise)),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'opening a chat, Show earlier messages and a re-resume draw everything at rest',
      (tester) async {
        backend
          ..historyResult = const Ok([
            UserTurn(id: '65', text: 'newest'),
            AssistantTurn(id: '66', text: 'reply'),
          ])
          ..historyEarlier = const HistoryCursor(offset: 64, fromNewest: false)
          ..earlierResult = const Ok(
            HistoryPage(
              items: [UserTurn(id: '1', text: 'oldest')],
            ),
          );
        await openChat(tester);
        expect(find.byType(SendRise), findsNothing);
        expect(find.byType(RiseIn), findsNothing);
        await tester.tap(find.text('Show earlier messages'));
        await settle(tester);
        await settle(tester);
        expect(find.text('oldest'), findsOneWidget);
        expect(find.byType(SendRise), findsNothing);
        expect(find.byType(RiseIn), findsNothing);
        backend
          ..historyResult = const Ok([
            UserTurn(id: '65', text: 'newest'),
            AssistantTurn(id: '66', text: 'reply'),
            UserTurn(id: '67', text: 'while away'),
          ])
          ..resumeResult = const Ok(
            ResumedConversation(
              runtimeId: 'run-2',
              running: true,
              pending: [
                MessageStarted('run-2'),
                TextDelta('run-2', 'still going'),
              ],
            ),
          );
        // History is drawn before the resume answers, as on a real network.
        final gate = backend.resumeGate = Completer<void>();
        backend.reconnect();
        await settle(tester);
        expect(find.text('while away'), findsOneWidget);
        gate.complete();
        await settle(tester);
        await settle(tester);
        expect(find.text('while away'), findsOneWidget);
        expect(find.text('still going'), findsOneWidget);
        expect(find.byType(SendRise), findsNothing);
        expect(find.byType(RiseIn), findsNothing);
      },
    );

    testWidgets('a rebuild does not replay an arrival', (tester) async {
      await openChat(tester);
      await send(tester, 'hi');
      expect(find.byType(SendRise), findsOneWidget);
      backend.emit(const MessageStarted('run-1'));
      await settle(tester);
      expect(find.text('hi'), findsOneWidget);
      expect(find.byType(SendRise), findsNothing);
    });

    testWidgets(
      "the reply's blocks fade up 90 ms apart; the thinking pill fades out",
      (tester) async {
        await openChat(tester, motion: true);
        backend.emit(const MessageStarted('run-1'));
        await settle(tester);
        expect(find.byType(IrisThinkingBubble), findsOneWidget);
        backend.emit(const TextDelta('run-1', 'First part.\n\nSecond part.'));
        await tester.pump();
        await tester.pump();
        final rises = tester.widgetList<RiseIn>(find.byType(RiseIn)).toList();
        expect(rises.map((r) => r.delay), const [
          Duration.zero,
          Duration(milliseconds: 90),
        ]);
        double bubbleOpacity() => tester
            .widget<FadeTransition>(
              find
                  .ancestor(
                    of: find.byType(IrisThinkingBubble),
                    matching: find.byType(FadeTransition),
                  )
                  .first,
            )
            .opacity
            .value;
        await tester.pump(const Duration(milliseconds: 110));
        expect(bubbleOpacity(), inExclusiveRange(0, 1));
        await tester.pump(const Duration(milliseconds: 150));
        expect(find.byType(IrisThinkingBubble), findsNothing);
      },
    );

    testWidgets("a streamed reply's later blocks fade up as they arrive", (
      tester,
    ) async {
      await openChat(tester, motion: true);
      backend
        ..emit(const MessageStarted('run-1'))
        ..emit(const TextDelta('run-1', 'First part.'));
      await settle(tester);
      expect(find.byType(RiseIn), findsOneWidget);
      backend.emit(const TextDelta('run-1', '\n\nSecond part.'));
      await settle(tester);
      final rises = tester.widgetList<RiseIn>(find.byType(RiseIn)).toList();
      expect(rises, hasLength(2));
      expect(rises.last.delay, Duration.zero);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Second part.'), findsOneWidget);
    });
  });

  group('the model', () {
    void scriptModels() {
      backend
        ..resumeResult = const Ok(
          ResumedConversation(
            runtimeId: 'run-1',
            model: 'gpt-6.1-sol',
            provider: 'openai-codex',
          ),
        )
        ..modelOptionsResult = const Ok(
          ModelOptions(
            model: 'gpt-6.1-sol',
            providers: [
              ModelProvider(
                slug: 'openai-codex',
                name: 'OpenAI Codex',
                models: ['gpt-6.1-sol', 'gpt-6-luna'],
              ),
            ],
          ),
        );
    }

    Future<void> pickLuna(WidgetTester tester) async {
      await tester.pumpWidget(
        themed(ChatScreen(backend: backend, conversationId: 'stored-1')),
      );
      await settle(tester);
      await settle(tester);
      await tester.tap(find.bySemanticsLabel('Model: gpt-6.1-sol'));
      await tester.pump(const Duration(milliseconds: 400));
      await settle(tester);
      // IrisLabel upper-cases its text.
      expect(find.text('OpenAI Codex'), findsOneWidget);
      await tester.tap(find.text('gpt-6-luna'));
      await tester.pump(const Duration(milliseconds: 400));
      await settle(tester);
    }

    testWidgets('the header shows it, and the picker switches it', (
      tester,
    ) async {
      scriptModels();
      backend.switchResult = const Ok(ModelSwitch(model: 'gpt-6-luna'));
      await pickLuna(tester);
      expect(backend.switches, ['gpt-6-luna@openai-codex']);
      expect(find.bySemanticsLabel('Model: gpt-6-luna'), findsOneWidget);
      expect(find.text('Now using gpt-6-luna.'), findsOneWidget);
    });

    testWidgets('a switch Hermes wants confirmed asks first', (tester) async {
      scriptModels();
      backend.switchResult = const Ok(
        ModelSwitch(
          model: 'gpt-6-luna',
          confirmRequired: true,
          confirmMessage: 'This model is expensive.',
        ),
      );
      await pickLuna(tester);
      expect(find.text('This model is expensive.'), findsOneWidget);
      expect(backend.switches, ['gpt-6-luna@openai-codex']);
      expect(find.bySemanticsLabel('Model: gpt-6.1-sol'), findsOneWidget);
      backend.switchResult = const Ok(ModelSwitch(model: 'gpt-6-luna'));
      await tester.tap(find.text('Switch'));
      await tester.pump(const Duration(milliseconds: 400));
      await settle(tester);
      expect(backend.switches, [
        'gpt-6-luna@openai-codex',
        'gpt-6-luna@openai-codex confirmed',
      ]);
      expect(find.bySemanticsLabel('Model: gpt-6-luna'), findsOneWidget);
    });
  });

  testWidgets('a slash command is suggested, runs, and its output shows', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    backend
      ..commandsResult = const Ok([
        SlashCommand(name: '/usage', description: 'Token usage'),
      ])
      ..slashResult = const Ok(
        SlashOutcome(kind: SlashKind.exec, text: 'Tokens: 12k'),
      );
    await tester.pumpWidget(
      themed(ChatScreen(backend: backend, conversationId: 'stored-1')),
    );
    await settle(tester);
    await tester.enterText(find.byType(EditableText), '/us');
    await settle(tester);
    expect(backend.calls, contains('commands'));
    expect(find.text('Token usage'), findsOneWidget);
    await tester.tap(find.text('/usage'));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Send'));
    await settle(tester);
    expect(backend.slashes, ['/usage']);
    expect(find.text('Tokens: 12k'), findsOneWidget);
    expect(find.bySemanticsLabel('Dictate'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a prefill puts its text in the composer', (tester) async {
    final semantics = tester.ensureSemantics();
    backend.slashResult = const Ok(
      SlashOutcome(kind: SlashKind.prefill, text: 'Write a plan for '),
    );
    await tester.pumpWidget(
      themed(ChatScreen(backend: backend, conversationId: 'stored-1')),
    );
    await settle(tester);
    await tester.enterText(find.byType(EditableText), '/plan');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Send'));
    await settle(tester);
    expect(find.text('Write a plan for '), findsOneWidget);
    semantics.dispose();
  });

  testWidgets(
    'a sudo prompt shows its card and the answer reaches the backend',
    (tester) async {
      await tester.pumpWidget(
        themed(ChatScreen(backend: backend, conversationId: 'stored-1')),
      );
      await settle(tester);
      await settle(tester);
      backend.emit(
        InputAsked(
          const InputRequest(
            requestId: 'srq-1',
            sessionId: 'run-1',
            kind: InputKind.sudo,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Run this as root?'), findsOneWidget);
      await tester.enterText(
        find.descendant(
          of: find.byType(InputCard),
          matching: find.byType(EditableText),
        ),
        'pw',
      );
      await tester.pump();
      await tester.tap(find.text('Run'));
      await tester.pumpAndSettle();
      expect(backend.inputAnswers, [('srq-1', 'pw')]);
      expect(find.byType(InputCard), findsNothing);
    },
  );

  testWidgets('sending in an archived chat asks to unarchive first', (
    tester,
  ) async {
    await tester.pumpWidget(
      themed(
        ChatScreen(
          backend: backend,
          conversationId: 'stored-1',
          archived: true,
        ),
      ),
    );
    await settle(tester);
    await settle(tester);
    await tester.enterText(find.byType(EditableText).last, 'hello');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Send'));
    await tester.pumpAndSettle();
    expect(find.text('Unarchive this chat?'), findsOneWidget);
    await tester.tap(find.text('Unarchive and send'));
    await tester.pumpAndSettle();
    expect(backend.archives, [('stored-1', false)]);
    expect(backend.submitted.single.$2, 'hello');
  });

  testWidgets('declining to unarchive keeps the text and sends nothing', (
    tester,
  ) async {
    await tester.pumpWidget(
      themed(
        ChatScreen(
          backend: backend,
          conversationId: 'stored-1',
          archived: true,
        ),
      ),
    );
    await settle(tester);
    await settle(tester);
    await tester.enterText(find.byType(EditableText).last, 'hello');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Send'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(backend.submitted, isEmpty);
    expect(find.text('hello'), findsOneWidget);
  });

  testWidgets('picked files show as chips and go with the message', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      themed(
        ChatScreen(
          backend: backend,
          conversationId: 'stored-1',
          pickFiles: (_) async => [
            Attachment(name: 'n.txt', bytes: Uint8List(1)),
          ],
        ),
      ),
    );
    await settle(tester);
    await settle(tester);
    await tester.tap(find.bySemanticsLabel('Attach'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Files'));
    await tester.pumpAndSettle();
    expect(find.text('n.txt'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'read it');
    await tester.tap(find.bySemanticsLabel('Send'));
    await tester.pump();
    await settle(tester);
    expect(backend.attached.single.$2, 'n.txt');
    // The draft chip clears once sent; the bubble keeps its own.
    expect(find.bySemanticsLabel('Remove n.txt'), findsNothing);
    semantics.dispose();
  });

  testWidgets('a file over 20 MB is refused before upload', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      themed(
        ChatScreen(
          backend: backend,
          conversationId: 'stored-1',
          pickFiles: (_) async => [
            Attachment(
              name: 'big.bin',
              bytes: Uint8List(Attachment.maxBytes + 1),
            ),
          ],
        ),
      ),
    );
    await settle(tester);
    await settle(tester);
    await tester.tap(find.bySemanticsLabel('Attach'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Files'));
    await tester.pumpAndSettle();
    expect(find.text('big.bin'), findsNothing);
    expect(
      find.text('big.bin is too large. Files can be up to 20 MB.'),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('dictation puts the words in the composer', (tester) async {
    final semantics = tester.ensureSemantics();
    final recorder = FakeRecorder();
    await tester.pumpWidget(
      themed(ChatScreen(backend: backend, recorder: recorder)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Dictate'));
    await tester.pump();
    expect(recorder.recording, isTrue);
    await tester.tap(find.bySemanticsLabel('Stop recording'));
    await tester.pumpAndSettle();
    expect(find.text('dictated words'), findsOneWidget);
    // Nothing sends until the person does.
    expect(backend.submitted, isEmpty);
    semantics.dispose();
  });

  testWidgets('a refused mic says how to fix it', (tester) async {
    final semantics = tester.ensureSemantics();
    final recorder = FakeRecorder()..allowed = false;
    await tester.pumpWidget(
      themed(ChatScreen(backend: backend, recorder: recorder)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Dictate'));
    await tester.pumpAndSettle();
    expect(find.textContaining('microphone'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('Hermes without speech-to-text leaves the draft alone', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    backend.transcribeResult = const Err(
      IrisFailure(
        FailureKind.server,
        message: 'No speech-to-text provider is configured',
      ),
    );
    await tester.pumpWidget(
      themed(ChatScreen(backend: backend, recorder: FakeRecorder())),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Dictate'));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Stop recording'));
    await tester.pumpAndSettle();
    expect(find.textContaining('speech-to-text'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
    semantics.dispose();
  });

  Future<void> pumpChat(WidgetTester tester, {BranchRecord? branch}) async {
    // The surface the harness's MediaQuery describes, so a menu placed by one
    // can be tapped on the other.
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    backend.historyResult = const Ok([
      UserTurn(id: '1', text: 'Why?'),
      AssistantTurn(id: '2', text: 'Because.'),
      UserTurn(id: '3', text: 'Draft the fix.'),
      AssistantTurn(id: '4', text: 'Done.'),
    ]);
    await tester.pumpWidget(
      themed(
        ChatScreen(
          backend: backend,
          conversationId: 'stored-1',
          title: 'Greetings',
          branch: branch,
        ),
      ),
    );
    await settle(tester);
    await settle(tester);
  }

  testWidgets(
    'long-press on your latest message offers Copy and Undo; older ones Copy only',
    (tester) async {
      await pumpChat(tester);
      await tester.longPress(find.text('Draft the fix.'));
      await tester.pumpAndSettle();
      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Undo'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      await tester.longPress(find.text('Why?'));
      await tester.pumpAndSettle();
      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Undo'), findsNothing);
    },
  );

  testWidgets(
    'Undo from the menu removes the exchange and refills the composer',
    (tester) async {
      await pumpChat(tester);
      await tester.longPress(find.text('Draft the fix.'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(backend.undos, ['run-1']);
      expect(find.text('Done.'), findsNothing);
      final field = tester.widget<EditableText>(find.byType(EditableText));
      expect(field.controller.text, 'Draft the fix.');
    },
  );

  testWidgets('Copy puts the whole message on the clipboard', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pumpChat(tester);
    await tester.longPress(find.text('Done.'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy'));
    await tester.pumpAndSettle();
    expect(copied, 'Done.');
  });

  testWidgets(
    'long-press on a finished reply offers Branch from here; a streaming one does not',
    (tester) async {
      await pumpChat(tester);
      await tester.longPress(find.text('Done.'));
      await tester.pumpAndSettle();
      expect(find.text('Branch from here'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      backend
        ..emit(const MessageStarted('run-1'))
        ..emit(const TextDelta('run-1', 'typing'));
      await settle(tester);
      await tester.longPress(find.text('typing'));
      await tester.pumpAndSettle();
      expect(find.text('Branch from here'), findsNothing);
    },
  );

  testWidgets(
    'branching from the newest reply copies the whole chat and opens the child',
    (tester) async {
      await pumpChat(tester);
      await tester.longPress(find.text('Done.'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Branch from here'));
      await tester.pumpAndSettle();
      expect(backend.branches, ['stored-1']);
      expect(find.textContaining('Branched from'), findsOneWidget);
    },
  );

  testWidgets('branching from an older reply seeds the prefix', (tester) async {
    await pumpChat(tester);
    await tester.longPress(find.text('Because.'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Branch from here'));
    await tester.pumpAndSettle();
    expect(
      [for (final m in backend.branchPrefixes.first) m.content],
      ['Why?', 'Because.'],
    );
  });

  testWidgets(
    'a chat opened with a record shows the header line and the divider',
    (tester) async {
      await pumpChat(
        tester,
        branch: BranchRecord(
          parentId: 'p',
          parentTitle: 'Parent chat',
          count: 2,
          at: DateTime(2026, 10, 16, 14, 2).millisecondsSinceEpoch,
        ),
      );
      expect(
        find.textContaining('Parent chat', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('Branched here · 14:02'), findsOneWidget);
    },
  );

  testWidgets(
    'at 96% context the strip offers Branch with a summary; at 94% it is absent',
    (tester) async {
      backend.historyResult = const Ok([
        UserTurn(id: '1', text: 'hi'),
        AssistantTurn(id: '2', text: 'hello'),
      ]);
      await tester.pumpWidget(
        themed(
          ChatScreen(
            backend: backend,
            conversationId: 'stored-1',
            title: 'Greetings',
          ),
        ),
      );
      await settle(tester);
      await settle(tester);
      backend.emit(const ContextChanged('run-1', ContextUsage(percent: 94)));
      await settle(tester);
      expect(
        find.text('Context is nearly full. Older turns will be summarised.'),
        findsNothing,
      );
      backend.emit(const ContextChanged('run-1', ContextUsage(percent: 96)));
      await settle(tester);
      expect(
        find.text('Context is nearly full. Older turns will be summarised.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Branch'));
      await tester.pumpAndSettle();
      expect(backend.branches, ['stored-1']);
      expect(backend.compressions, ['run-branch']);
    },
  );

  testWidgets('picking more than the room left adds what fits and says so', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var round = 0;
    await tester.pumpWidget(
      themed(
        ChatScreen(
          backend: backend,
          conversationId: 'stored-1',
          pickFiles: (_) async => [
            for (var i = 0; i < (round++ == 0 ? 4 : 3); i++)
              Attachment(name: 'f$round$i.txt', bytes: Uint8List(8)),
          ],
        ),
      ),
    );
    await settle(tester);
    for (var pick = 0; pick < 2; pick++) {
      await tester.tap(find.bySemanticsLabel('Attach'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Files'));
      await tester.pumpAndSettle();
    }
    expect(find.text('Up to 5 files per message.'), findsOneWidget);
    expect(find.text('5 / 5 files'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('the Photos row asks the picker for photos', (tester) async {
    final semantics = tester.ensureSemantics();
    AttachSource? asked;
    await tester.pumpWidget(
      themed(
        ChatScreen(
          backend: backend,
          conversationId: 'stored-1',
          pickFiles: (source) async {
            asked = source;
            return const [];
          },
        ),
      ),
    );
    await settle(tester);
    await tester.tap(find.bySemanticsLabel('Attach'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Photos'));
    await tester.pumpAndSettle();
    expect(asked, AttachSource.photos);
    semantics.dispose();
  });

  testWidgets(
    'a clip that says nothing leaves a Try again note, which re-arms the mic',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final recorder = FakeRecorder();
      backend.transcribeResult = const Ok('');
      await tester.pumpWidget(
        themed(
          ChatScreen(
            backend: backend,
            conversationId: 'stored-1',
            recorder: recorder,
          ),
        ),
      );
      await settle(tester);
      await tester.tap(find.bySemanticsLabel('Dictate'));
      await settle(tester);
      await tester.tap(find.bySemanticsLabel('Stop recording'));
      await settle(tester);
      await settle(tester);
      expect(find.text("Didn't catch that."), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(recorder.starts, 2);
      expect(find.text("Didn't catch that."), findsNothing);
      semantics.dispose();
    },
  );

  testWidgets('the note goes by itself after six seconds', (tester) async {
    final semantics = tester.ensureSemantics();
    backend.transcribeResult = const Ok('');
    await tester.pumpWidget(
      themed(
        ChatScreen(
          backend: backend,
          conversationId: 'stored-1',
          recorder: FakeRecorder(),
        ),
      ),
    );
    await settle(tester);
    await tester.tap(find.bySemanticsLabel('Dictate'));
    await settle(tester);
    await tester.tap(find.bySemanticsLabel('Stop recording'));
    await settle(tester);
    await settle(tester);
    expect(find.text("Didn't catch that."), findsOneWidget);
    await tester.pump(const Duration(seconds: 7));
    expect(find.text("Didn't catch that."), findsNothing);
    semantics.dispose();
  });

  testWidgets('a decision card above the composer frosts what is under it', (
    tester,
  ) async {
    await tester.pumpWidget(
      themed(ChatScreen(backend: backend, conversationId: 'stored-1')),
    );
    await settle(tester);
    backend.emit(
      ApprovalAsked(
        const ApprovalRequest(
          sessionId: 'run-1',
          command: 'ls',
          description: 'List files',
          choices: ['once', 'deny'],
        ),
      ),
    );
    await settle(tester);
    expect(
      find.ancestor(
        of: find.byType(ApprovalCard),
        matching: find.byType(BackdropFilter),
      ),
      findsOneWidget,
    );
  });

  group('the redesigned header', () {
    Finder pill(String title) => find.ancestor(
      of: find.text(title),
      matching: find.byWidgetPredicate((w) => w is IrisGlassBox && w.frosted),
    );

    testWidgets('is a frosted pill: back, a 26 orb, title over state, More', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpChat(tester);
      expect(pill('Greetings'), findsOneWidget);
      final rect = tester.getRect(pill('Greetings'));
      final width =
          tester.view.physicalSize.width / tester.view.devicePixelRatio;
      expect(rect.left, 16);
      expect(rect.right, width - 16);
      expect(rect.height, 56);
      expect(tester.widget<IrisOrb>(find.byType(IrisOrb)).size, 26);
      final title = tester.widget<Text>(find.text('Greetings'));
      expect(title.style!.fontSize, 15);
      expect(title.style!.fontWeight, FontWeight.w500);
      expect(title.maxLines, 1);
      final ready = tester.widget<AnimatedDefaultTextStyle>(
        find
            .ancestor(
              of: find.text('Ready'),
              matching: find.byType(AnimatedDefaultTextStyle),
            )
            .first,
      );
      final palette = tester.element(find.text('Ready')).palette;
      expect(ready.style.fontSize, 12);
      expect(ready.style.color, palette.inkMuted);
      for (final label in ['Back', 'More']) {
        final size = tester.getSize(find.bySemanticsLabel(label));
        expect(size.width, greaterThanOrEqualTo(44), reason: label);
        expect(size.height, greaterThanOrEqualTo(44), reason: label);
      }
      semantics.dispose();
    });

    testWidgets('the state word takes the state colour when not ready', (
      tester,
    ) async {
      await pumpChat(tester);
      backend
        ..emit(const MessageStarted('run-1'))
        ..emit(const TextDelta('run-1', 'typing'));
      await settle(tester);
      final style = tester.widget<AnimatedDefaultTextStyle>(
        find
            .ancestor(
              of: find.text('Writing'),
              matching: find.byType(AnimatedDefaultTextStyle),
            )
            .first,
      );
      final palette = tester.element(find.text('Writing')).palette;
      expect(style.style.color, palette.colorFor(AgentState.streaming));
    });

    testWidgets(
      'the transcript scrolls under it and stops above the composer',
      (tester) async {
        backend.historyResult = Ok([
          for (var i = 0; i < 30; i++) UserTurn(id: '$i', text: 'message $i'),
        ]);
        await tester.pumpWidget(
          themed(
            ChatScreen(
              backend: backend,
              conversationId: 'stored-1',
              title: 'Greetings',
            ),
          ),
        );
        await settle(tester);
        await settle(tester);
        final list = find.byType(ListView);
        expect(tester.getTopLeft(list).dy, 0);
        expect(
          tester.getBottomLeft(find.text('message 29')).dy,
          lessThanOrEqualTo(tester.getTopLeft(find.byType(Composer)).dy - 12),
        );
        await tester.drag(list, const Offset(0, 6000));
        await tester.pumpAndSettle();
        expect(
          tester.getTopLeft(find.text('message 0')).dy,
          greaterThanOrEqualTo(tester.getBottomLeft(pill('Greetings')).dy + 12),
        );
      },
    );

    testWidgets(
      'with the keyboard up the newest entry stays above the composer',
      (tester) async {
        backend.historyResult = Ok([
          for (var i = 0; i < 30; i++) UserTurn(id: '$i', text: 'message $i'),
        ]);
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          themed(
            MediaQuery(
              data: const MediaQueryData(
                size: Size(390, 844),
                viewInsets: EdgeInsets.only(bottom: 300),
                disableAnimations: true,
              ),
              child: ChatScreen(backend: backend, conversationId: 'stored-1'),
            ),
          ),
        );
        await settle(tester);
        await settle(tester);
        final composerTop = tester.getTopLeft(find.byType(Composer)).dy;
        expect(composerTop, lessThan(844 - 300));
        expect(
          tester.getBottomLeft(find.text('message 29')).dy,
          lessThanOrEqualTo(composerTop - 12),
        );
      },
    );

    testWidgets('a branched chat says so in one grey line under the pill', (
      tester,
    ) async {
      await pumpChat(
        tester,
        branch: const BranchRecord(
          parentId: 'p',
          parentTitle: 'The parent',
          count: 2,
        ),
      );
      final line = find.textContaining('Branched from');
      expect(
        tester.getTopLeft(line).dy,
        greaterThan(tester.getBottomLeft(pill('Greetings')).dy),
      );
      final text = tester.widget<Text>(line);
      final palette = tester.element(line).palette;
      expect(text.style!.fontSize, 12);
      expect(text.style!.color, palette.inkMuted);
      expect(text.style!.fontFamily, isNot(contains('Mono')));
      expect(text.maxLines, 1);
      final parent = (text.textSpan! as TextSpan).children!.last as TextSpan;
      expect(parent.style!.decoration, TextDecoration.underline);
      expect(
        tester.getSize(find.byType(BranchedHeader)).height,
        greaterThanOrEqualTo(44),
      );
    });

    testWidgets('a long title at 320 pt and 200% text stays on one line', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const long = 'Investigate the worker heartbeat gaps from last night';
      await tester.pumpWidget(
        themed(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 700),
              textScaler: TextScaler.linear(2),
              disableAnimations: true,
            ),
            child: ChatScreen(
              backend: backend,
              conversationId: 'stored-1',
              title: long,
            ),
          ),
        ),
      );
      await settle(tester);
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(tester.widget<Text>(find.text(long)).maxLines, 1);
      expect(tester.getRect(pill(long)).right, 304);
    });
  });
}

final class FakeRecorder implements VoiceRecorder {
  bool allowed = true;
  bool recording = false;
  int starts = 0;
  final _level = StreamController<double>.broadcast();

  void speak(double level) => _level.add(level);

  @override
  Stream<double> get level => _level.stream;

  @override
  Future<bool> start() async {
    starts++;
    return recording = allowed;
  }

  @override
  Future<Uint8List?> stop() async {
    recording = false;
    return Uint8List.fromList([1]);
  }

  @override
  Future<void> cancel() async => recording = false;
}
