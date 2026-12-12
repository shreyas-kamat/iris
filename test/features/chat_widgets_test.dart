/// The pieces of a chat screen, one at a time.
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/data/chat/attachment.dart';
import 'package:iris/data/chat/chat_models.dart';
import 'package:iris/design/components/controls.dart';
import 'package:iris/design/components/dashed_border.dart';
import 'package:iris/design/components/glass.dart';
import 'package:iris/design/components/iris_orb.dart';
import 'package:iris/design/components/iris_thinking_bubble.dart';
import 'package:iris/design/components/primitives.dart';
import 'package:iris/design/components/send_glyph.dart';
import 'package:iris/design/theme/iris_theme.dart';
import 'package:iris/design/tokens/palette.dart';
import 'package:iris/features/chat/attachment_chip.dart';
import 'package:iris/features/chat/chat_state.dart';
import 'package:iris/features/chat/composer.dart';
import 'package:iris/features/chat/context_sheet.dart';
import 'package:iris/features/chat/decision_cards.dart';
import 'package:iris/features/chat/transcript_view.dart';

import '../support/harness.dart';

/// The card's input, not the selectable command above it.
final _field = find.descendant(
  of: find.byType(IrisField),
  matching: find.byType(EditableText),
);

void main() {
  testWidgets('a tool card shows its name, state and output', (tester) async {
    await tester.pumpWidget(
      themed(
        const ToolCard(
          ToolCall(
            id: 't',
            name: 'terminal',
            arguments: '{"command":"ls"}',
            output: 'a.txt',
          ),
        ),
      ),
    );
    expect(find.text('terminal'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
    // Output is held back until the card is opened, so a long list of tool
    // calls stays scannable.
    expect(find.text('a.txt'), findsNothing);
    await tester.tap(find.text('terminal'));
    await tester.pump();
    expect(find.text('a.txt'), findsOneWidget);
  });

  group('thinking bubble', () {
    final bubble = find.byType(IrisThinkingBubble);

    testWidgets(
      'a live reply with no text yet shows the bubble, not an orb or a word',
      (tester) async {
        await tester.pumpWidget(
          themed(
            const TranscriptEntry(
              AssistantTurn(id: 'a', text: '', streaming: true),
              live: AgentState.thinking,
            ),
          ),
        );
        expect(bubble, findsOneWidget);
        expect(find.text('thinking'), findsNothing);
        expect(find.byType(IrisOrb), findsNothing);
      },
    );

    testWidgets('a reply being written shows no bubble', (tester) async {
      await tester.pumpWidget(
        themed(
          const TranscriptEntry(
            AssistantTurn(id: 'a', text: 'Hi', streaming: true),
            live: AgentState.streaming,
          ),
        ),
      );
      expect(bubble, findsNothing);
      expect(find.byKey(const ValueKey('reply-caret')), findsOneWidget);
    });

    testWidgets('thinking again under written text shows the bubble', (
      tester,
    ) async {
      await tester.pumpWidget(
        themed(
          const TranscriptEntry(
            AssistantTurn(id: 'a', text: 'Hi', streaming: true),
            live: AgentState.thinking,
          ),
        ),
      );
      expect(find.text('Hi'), findsOneWidget);
      expect(bubble, findsOneWidget);
    });

    testWidgets(
      'a reply waiting on the person shows neither bubble nor caret',
      (tester) async {
        await tester.pumpWidget(
          themed(
            const TranscriptEntry(
              AssistantTurn(id: 'a', text: 'Hi', streaming: true),
              live: AgentState.waiting,
            ),
          ),
        );
        expect(bubble, findsNothing);
        expect(find.byKey(const ValueKey('reply-caret')), findsNothing);
      },
    );

    testWidgets('reasoning stays hidden until the bubble is tapped', (
      tester,
    ) async {
      await tester.pumpWidget(
        themed(
          const TranscriptEntry(
            AssistantTurn(
              id: 'a',
              text: '',
              reasoning: 'weighing options',
              streaming: true,
            ),
            live: AgentState.thinking,
          ),
        ),
      );
      expect(find.text('weighing options'), findsNothing);
      expect(find.text('Thought process'), findsNothing);
      await tester.tap(bubble);
      await tester.pump();
      expect(find.text('weighing options'), findsOneWidget);
    });

    testWidgets('reasoning that arrives mid-reply offers a closed link', (
      tester,
    ) async {
      await tester.pumpWidget(
        themed(
          const TranscriptEntry(
            AssistantTurn(
              id: 'a',
              text: 'Hi',
              reasoning: 'weighing options',
              streaming: true,
            ),
            live: AgentState.streaming,
          ),
        ),
      );
      expect(find.text('Thought process'), findsOneWidget);
      expect(find.text('weighing options'), findsNothing);
    });

    testWidgets('a finished turn opens its thought process on tap', (
      tester,
    ) async {
      await tester.pumpWidget(
        themed(
          const TranscriptEntry(
            AssistantTurn(id: 'a', text: 'Done', reasoning: 'weighing options'),
          ),
        ),
      );
      expect(find.text('weighing options'), findsNothing);
      await tester.tap(find.text('Thought process'));
      await tester.pump();
      expect(find.text('weighing options'), findsOneWidget);
    });

    testWidgets('a running tool card scans; a failed one shows its cross', (
      tester,
    ) async {
      await tester.pumpWidget(
        themed(
          const ToolCard(
            ToolCall(id: 't', name: 'terminal', status: ToolStatus.running),
          ),
        ),
      );
      expect(
        tester.widget<IrisThinkingBubble>(bubble).mode,
        ThinkingBubbleMode.scan,
      );
      expect(find.byType(IrisOrb), findsNothing);
      expect(find.text('Running'), findsOneWidget);
      await tester.pumpWidget(
        themed(
          const ToolCard(
            ToolCall(id: 't', name: 'terminal', status: ToolStatus.failed),
          ),
        ),
      );
      expect(bubble, findsNothing);
      expect(find.byIcon(Icons.close), findsOneWidget);
      final failed = tester.widget<Text>(find.text('Failed'));
      expect(
        failed.style!.color,
        tester.element(find.text('Failed')).palette.colorFor(AgentState.failed),
      );
    });

    testWidgets('the trailing row is the name and a bubble', (tester) async {
      await tester.pumpWidget(themed(const PendingTurn(PendingMark.working)));
      expect(find.text('Iris'), findsOneWidget);
      expect(
        tester.widget<IrisThinkingBubble>(bubble).mode,
        ThinkingBubbleMode.scan,
      );
    });
  });

  testWidgets('user and assistant text both render', (tester) async {
    await tester.pumpWidget(
      themed(
        const Column(
          children: [
            TranscriptEntry(UserTurn(id: 'u', text: 'Run the tests')),
            TranscriptEntry(AssistantTurn(id: 'a', text: 'All green.')),
            TranscriptEntry(Notice(id: 'n', text: 'Stopped.')),
          ],
        ),
      ),
    );
    expect(find.text('Run the tests'), findsOneWidget);
    expect(find.text('All green.'), findsOneWidget);
    expect(find.text('Stopped.'), findsOneWidget);
  });

  testWidgets('an approval card offers each choice and reports the pick', (
    tester,
  ) async {
    String? picked;
    await tester.pumpWidget(
      themed(
        ApprovalCard(
          request: const ApprovalRequest(
            sessionId: 'r',
            command: 'rm -rf build',
            description: 'Delete the build folder',
            choices: ['once', 'session', 'deny'],
          ),
          onChoose: (choice) => picked = choice,
        ),
      ),
    );
    expect(find.text('rm -rf build'), findsOneWidget);
    expect(find.text('Delete the build folder'), findsOneWidget);
    expect(find.text('Allow for this chat'), findsOneWidget);
    await tester.tap(find.text('Deny'));
    expect(picked, 'deny');
  });

  testWidgets('a clarify card answers with a choice or typed text', (
    tester,
  ) async {
    final answers = <String>[];
    await tester.pumpWidget(
      themed(
        ClarifyCard(
          request: const ClarifyRequest(
            requestId: 'srq-1',
            sessionId: 'r',
            questions: [
              ClarifyQuestion(
                id: 'q0',
                text: 'Which branch?',
                choices: [ClarifyChoice(label: 'Main', value: 'main')],
                synthetic: true,
              ),
            ],
          ),
          onAnswer: (question, answer) => answers.add('${question.id}=$answer'),
        ),
      ),
    );
    expect(find.text('Which branch?'), findsOneWidget);
    await tester.tap(find.text('Main'));
    await tester.enterText(find.byType(EditableText), 'dev');
    await tester.tap(find.text('Answer'));
    expect(answers, ['q0=main', 'q0=dev']);
  });

  testWidgets('the composer sends only with text, and stops while running', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final text = TextEditingController();
    addTearDown(text.dispose);
    var sent = 0;
    var stopped = 0;
    Widget composer({required bool running}) => themed(
      Composer(
        controller: text,
        running: running,
        onSend: () => sent++,
        onStop: () => stopped++,
      ),
    );
    await tester.pumpWidget(composer(running: false));
    await tester.tap(find.bySemanticsLabel('Send'));
    expect(sent, 0);
    await tester.enterText(find.byType(EditableText), 'hi');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Send'));
    expect(sent, 1);
    // Stop is for an empty field; typed text shows the busy-mode glyph.
    text.clear();
    await tester.pumpWidget(composer(running: true));
    await tester.tap(find.bySemanticsLabel('Stop'));
    expect(stopped, 1);
    semantics.dispose();
  });

  testWidgets('the busy-mode button is a 44 pt target', (tester) async {
    final text = TextEditingController(text: 'Also node-4');
    addTearDown(text.dispose);
    await tester.pumpWidget(
      themed(
        Composer(
          controller: text,
          running: true,
          busyMode: BusyMode.queue,
          onSend: () {},
          onStop: () {},
        ),
      ),
    );
    await tester.pump();
    final button = find.byKey(const ValueKey('busy-queue'));
    expect(button, findsOneWidget);
    // A 40 circle inside a 44 hit area.
    expect(
      tester.getSize(
        find.descendant(of: button, matching: find.byType(IrisPressable)),
      ),
      const Size(44, 44),
    );
  });

  testWidgets(
    'typing a slash suggests commands, and a pick fills the composer',
    (tester) async {
      final text = TextEditingController();
      addTearDown(text.dispose);
      await tester.pumpWidget(
        themed(
          Composer(
            controller: text,
            running: false,
            onSend: () {},
            onStop: () {},
            commands: const [
              SlashCommand(name: '/model', description: 'Switch model'),
              SlashCommand(name: '/new', description: 'Start a new session'),
            ],
          ),
        ),
      );
      await tester.enterText(find.byType(EditableText), '/mo');
      await tester.pump();
      expect(find.text('/model'), findsOneWidget);
      expect(find.text('/new'), findsNothing);
      await tester.tap(find.text('/model'));
      await tester.pump();
      expect(text.text, '/model ');
      expect(find.text('Switch model'), findsNothing);
    },
  );

  group('composer, phase 4', () {
    Widget composer({
      required TextEditingController text,
      bool running = false,
      BusyMode mode = BusyMode.interrupt,
      ContextUsage? usage,
      VoidCallback? onSend,
      VoidCallback? onContext,
    }) => themed(
      Align(
        alignment: Alignment.bottomCenter,
        child: Composer(
          controller: text,
          running: running,
          busyMode: mode,
          onSend: onSend ?? () {},
          onStop: () {},
          contextUsage: usage,
          onContext: onContext,
        ),
      ),
    );

    testWidgets('while running, an empty field keeps Stop', (tester) async {
      await tester.pumpWidget(
        composer(
          text: TextEditingController(),
          running: true,
          mode: BusyMode.queue,
        ),
      );
      expect(find.bySemanticsLabel('Stop'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('Queue|Steer|Interrupt')),
        findsNothing,
      );
    });

    for (final (mode, label, tag) in [
      (BusyMode.queue, 'Queue', 'Queue'),
      (BusyMode.steer, 'Steer', 'Steer'),
      (BusyMode.interrupt, 'Interrupt', 'Interrupt'),
    ]) {
      testWidgets('typed text shows the $label glyph and tag', (tester) async {
        var sent = 0;
        await tester.pumpWidget(
          composer(
            text: TextEditingController(text: 'hello'),
            running: true,
            mode: mode,
            onSend: () => sent++,
          ),
        );
        expect(find.bySemanticsLabel(RegExp(label)), findsOneWidget);
        expect(find.text(tag), findsOneWidget);
        expect(find.bySemanticsLabel('Stop'), findsNothing);
        await tester.tap(find.bySemanticsLabel(RegExp(label)));
        expect(sent, 1);
      });
    }

    testWidgets('/queue text shows the queue glyph whatever the mode', (
      tester,
    ) async {
      await tester.pumpWidget(
        composer(
          text: TextEditingController(text: '/queue later'),
          running: true,
          mode: BusyMode.steer,
        ),
      );
      expect(find.text('Queue'), findsOneWidget);
    });

    testWidgets('another slash command keeps Stop', (tester) async {
      await tester.pumpWidget(
        composer(
          text: TextEditingController(text: '/model'),
          running: true,
          mode: BusyMode.queue,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Stop'), findsOneWidget);
    });

    testWidgets('idle shows Send, with no tag', (tester) async {
      await tester.pumpWidget(
        composer(
          text: TextEditingController(text: 'hello'),
          mode: BusyMode.queue,
        ),
      );
      expect(find.bySemanticsLabel('Send'), findsOneWidget);
      expect(find.text('Queue'), findsNothing);
    });

    testWidgets('the context ring shows once known and opens its sheet', (
      tester,
    ) async {
      final text = TextEditingController();
      var opened = 0;
      await tester.pumpWidget(composer(text: text));
      expect(find.byType(IrisRing), findsNothing);
      await tester.pumpWidget(
        composer(
          text: text,
          usage: const ContextUsage(percent: 18, used: 48210, max: 272000),
          onContext: () => opened++,
        ),
      );
      expect(
        find.bySemanticsLabel('Context window, 18 percent'),
        findsOneWidget,
      );
      await tester.tap(find.bySemanticsLabel('Context window, 18 percent'));
      expect(opened, 1);
    });

    testWidgets('the context sheet reads the numbers out', (tester) async {
      await tester.pumpWidget(
        themed(
          Builder(
            builder: (context) => Center(
              child: IrisButton(
                label: 'Open',
                onPressed: () => showContextSheet(
                  context,
                  const ContextUsage(percent: 18, used: 48210, max: 272000),
                  model: 'gpt-6.1-sol',
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('18%'), findsOneWidget);
      expect(find.text('48,210 of 272,000 tokens'), findsOneWidget);
      expect(find.text('gpt-6.1-sol'), findsOneWidget);
    });

    test('numbers group by thousands', () {
      expect(groupedNumber(0), '0');
      expect(groupedNumber(999), '999');
      expect(groupedNumber(48210), '48,210');
      expect(groupedNumber(1272000), '1,272,000');
    });
  });

  group('input card', () {
    const sudo = InputRequest(
      requestId: 'srq-1',
      sessionId: 'run-1',
      kind: InputKind.sudo,
      command: 'apt install jq',
    );

    testWidgets('submits the masked value and clears the field', (
      tester,
    ) async {
      String? sent;
      await tester.pumpWidget(
        themed(
          Center(
            child: InputCard(
              request: sudo,
              onAnswer: (value) async => sent = value,
            ),
          ),
        ),
      );
      expect(find.text('Run this as root?'), findsOneWidget);
      expect(find.text('apt install jq'), findsOneWidget);
      await tester.enterText(_field, 'hunter2');
      await tester.pump();
      await tester.tap(find.text('Run'));
      await tester.pump();
      expect(sent, 'hunter2');
      expect(tester.widget<EditableText>(_field).controller.text, isEmpty);
    });

    testWidgets('cancel sends an empty value', (tester) async {
      String? sent;
      await tester.pumpWidget(
        themed(
          Center(
            child: InputCard(request: sudo, onAnswer: (v) async => sent = v),
          ),
        ),
      );
      await tester.tap(find.text('Deny'));
      await tester.pump();
      expect(sent, '');
    });

    testWidgets('the eye shows and hides what was typed', (tester) async {
      await tester.pumpWidget(
        themed(
          Center(
            child: InputCard(request: sudo, onAnswer: (_) async {}),
          ),
        ),
      );
      EditableText field() => tester.widget<EditableText>(_field);
      expect(field().obscureText, isTrue);
      await tester.tap(find.bySemanticsLabel('Show password'));
      await tester.pump();
      expect(field().obscureText, isFalse);
      await tester.tap(find.bySemanticsLabel('Hide password'));
      await tester.pump();
      expect(field().obscureText, isTrue);
    });
  });

  testWidgets('a retryable failure offers Retry; retrying shows it working', (
    tester,
  ) async {
    var retried = 0;
    const failed = Notice(
      id: 'n',
      text: 'Gateway timed out',
      isError: true,
      retryable: true,
    );
    await tester.pumpWidget(
      themed(Center(child: TranscriptEntry(failed, onRetry: () => retried++))),
    );
    await tester.tap(find.text('Retry'));
    expect(retried, 1);

    await tester.pumpWidget(
      themed(
        Center(child: TranscriptEntry(failed, onRetry: () {}, retrying: true)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Retry'), findsNothing);
    expect(find.text('Retrying…'), findsOneWidget);
    expect(find.bySemanticsLabel('Retrying'), findsOneWidget);
  });

  testWidgets('a steered turn says so', (tester) async {
    await tester.pumpWidget(
      themed(
        const Center(
          child: TranscriptEntry(
            UserTurn(id: 'u', text: 'go on', steered: true),
          ),
        ),
      ),
    );
    expect(find.text('Steered'), findsOneWidget);
  });

  testWidgets('a steer waits for its step, then says which picked it up', (
    tester,
  ) async {
    await tester.pumpWidget(
      themed(
        const Center(
          child: TranscriptEntry(
            UserTurn(id: 'u', text: 'go on', steered: true, steerPending: true),
          ),
        ),
      ),
    );
    expect(find.text('Waiting for next step'), findsOneWidget);
    await tester.pumpWidget(
      themed(
        const Center(
          child: TranscriptEntry(
            UserTurn(id: 'u', text: 'go on', steered: true, steerStep: 2),
          ),
        ),
      ),
    );
    expect(find.text('Steered · picked up at step 2'), findsOneWidget);
  });

  testWidgets('a message from the queue carries a tag, which fades', (
    tester,
  ) async {
    await tester.pumpWidget(
      themed(
        const Center(
          child: TranscriptEntry(
            UserTurn(id: 'u', text: 'later', fromQueue: true),
          ),
        ),
      ),
    );
    expect(find.text('From queue'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    final opacity = tester.widget<AnimatedOpacity>(
      find.byType(AnimatedOpacity),
    );
    expect(opacity.opacity, 0);
  });

  testWidgets('a redirected reply is marked as stopped', (tester) async {
    await tester.pumpWidget(
      themed(
        const Center(
          child: TranscriptEntry(
            AssistantTurn(
              id: 'a',
              text: 'Three things broke',
              redirected: true,
            ),
          ),
        ),
      ),
    );
    expect(find.text('Stopped · redirected'), findsOneWidget);
  });

  testWidgets('a user turn shows its files as chips', (tester) async {
    await tester.pumpWidget(
      themed(
        const Center(
          child: TranscriptEntry(
            UserTurn(id: 'u', text: 'see', attachments: ['a.png']),
          ),
        ),
      ),
    );
    expect(find.text('a.png'), findsOneWidget);
    expect(find.byIcon(Icons.image_outlined), findsOneWidget);
  });

  testWidgets('a user turn with only files draws no empty bubble', (
    tester,
  ) async {
    await tester.pumpWidget(
      themed(
        const Center(
          child: TranscriptEntry(
            UserTurn(id: 'u', text: '', attachments: ['n.txt']),
          ),
        ),
      ),
    );
    expect(find.text('n.txt'), findsOneWidget);
    expect(find.byType(SelectableText), findsNothing);
  });

  testWidgets(
    'a long model name shrinks instead of pushing Send off a 320 dp, 200% screen',
    (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final text = TextEditingController();
      addTearDown(text.dispose);
      await tester.pumpWidget(
        themed(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 800),
              textScaler: TextScaler.linear(2),
              disableAnimations: true,
            ),
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Composer(
                controller: text,
                running: false,
                onSend: () {},
                onStop: () {},
                model: 'gpt-6.1-sol · medium',
                onModel: () {},
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(
        tester.getRect(find.byType(Composer)).right,
        lessThanOrEqualTo(320),
      );
    },
  );

  testWidgets('the model chip shows its whole name when there is room', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    tester.view.physicalSize = const Size(411, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final text = TextEditingController();
    addTearDown(text.dispose);
    await tester.pumpWidget(
      themed(
        Align(
          alignment: Alignment.bottomCenter,
          child: Composer(
            controller: text,
            running: false,
            onSend: () {},
            onStop: () {},
            model: 'gpt-6.1-sol · medium',
            onModel: () {},
          ),
        ),
      ),
    );
    expect(find.text('gpt-6.1-sol · medium'), findsOneWidget);
    expect(
      tester.getSize(find.text('gpt-6.1-sol · medium')).width,
      greaterThan(120),
    );
    // Send stays at the right edge, not beside the chip.
    expect(
      tester.getRect(find.bySemanticsLabel('Send')).right,
      greaterThan(411 - 40),
    );
    semantics.dispose();
  });

  test('the action follows the field and the turn', () {
    ComposerAction of({
      bool running = false,
      bool canSend = false,
      bool busy = false,
      bool mic = true,
    }) => composerActionFor(
      running: running,
      canSend: canSend,
      busyGlyph: busy,
      hasMic: mic,
    );
    expect(of(), ComposerAction.mic);
    expect(of(mic: false), ComposerAction.send);
    expect(of(canSend: true), ComposerAction.send);
    expect(of(running: true), ComposerAction.stop);
    expect(of(running: true, canSend: true), ComposerAction.stop);
    expect(of(running: true, canSend: true, busy: true), ComposerAction.busy);
  });

  group('the composer pill', () {
    late TextEditingController text;
    setUp(() => text = TextEditingController());
    tearDown(() => text.dispose());

    Widget composer({
      bool running = false,
      bool dictation = true,
      bool offline = false,
      BusyMode mode = BusyMode.queue,
      VoidCallback? onSend,
      String? model,
      VoidCallback? onModel,
      List<Attachment> files = const [],
      List<SlashCommand> commands = const [],
    }) => themed(
      Align(
        alignment: Alignment.bottomCenter,
        child: Composer(
          controller: text,
          running: running,
          busyMode: mode,
          offline: offline,
          model: model,
          onModel: onModel,
          attachments: files,
          commands: commands,
          contextUsage: const ContextUsage(percent: 34),
          onSend: onSend ?? () {},
          onStop: () {},
          onMic: dictation ? () {} : null,
          voiceMode: true,
          onVoice: () {},
          onAttach: (_) {},
        ),
      ),
    );

    final palette = IrisThemeData(
      skin: IrisSkin.graphite,
      isDark: true,
    ).palette;

    /// The colour of the 40 circle behind the action.
    Color circle(WidgetTester tester, String label) {
      final box = tester.widget<Container>(
        find
            .descendant(
              of: find.bySemanticsLabel(label),
              matching: find.byType(Container),
            )
            .first,
      );
      return (box.decoration! as BoxDecoration).color!;
    }

    testWidgets('frosted, 56 high, radius 28, plus, field, voice, action', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(composer());

      final pill = find.byKey(const ValueKey('composer-pill'));
      final glass = tester.widget<IrisGlassBox>(pill);
      expect(glass.frosted, isTrue);
      expect(glass.borderRadius, BorderRadius.circular(28));
      final rect = tester.getRect(pill);
      expect(rect.height, 56);
      expect(rect.left, 16);
      expect(rect.right, 390 - 16);

      double x(Finder f) => tester.getCenter(f).dx;
      final field = find.byType(EditableText);
      expect(x(find.bySemanticsLabel('Attach')), lessThan(x(field)));
      expect(x(field), lessThan(x(find.bySemanticsLabel('Talk hands-free'))));
      expect(
        x(find.bySemanticsLabel('Talk hands-free')),
        lessThan(x(find.bySemanticsLabel('Dictate'))),
      );
      final hint = tester.widget<Text>(find.text('Message Iris…'));
      expect(hint.style!.fontSize, 15);
      expect(hint.style!.color, palette.inkMuted);
      semantics.dispose();
    });

    testWidgets('the empty action is the mic; typing makes it send', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(composer());
      expect(circle(tester, 'Dictate'), palette.ink);
      expect(find.bySemanticsLabel('Send'), findsNothing);

      await tester.enterText(find.byType(EditableText), 'hi');
      await tester.pumpAndSettle();
      expect(circle(tester, 'Send'), palette.ink);
      expect(find.bySemanticsLabel('Dictate'), findsNothing);
      expect(find.bySemanticsLabel('Talk hands-free'), findsNothing);

      await tester.enterText(find.byType(EditableText), '');
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Dictate'), findsOneWidget);
      expect(find.bySemanticsLabel('Talk hands-free'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('a dictated result shows send; sending clears to the mic', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(composer(onSend: text.clear));
      text.text = 'dictated words';
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Send'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Dictate'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('offline and empty: a disabled mic that needs the server', (
      tester,
    ) async {
      await tester.pumpWidget(composer(offline: true));
      final mic = find.byKey(const ValueKey('mic'));
      expect(mic, findsOneWidget);
      expect(find.byKey(const ValueKey('send')), findsNothing);
      expect(
        tester
            .widget<IrisPressable>(
              find.descendant(of: mic, matching: find.byType(IrisPressable)),
            )
            .onTap,
        isNull,
      );
      expect(
        find.ancestor(of: mic, matching: find.byTooltip(Composer.needsServer)),
        findsOneWidget,
      );
    });

    testWidgets('without dictation the empty action is a disabled send', (
      tester,
    ) async {
      await tester.pumpWidget(composer(dictation: false));
      final send = find.byKey(const ValueKey('send'));
      expect(
        tester
            .widget<IrisPressable>(
              find.descendant(of: send, matching: find.byType(IrisPressable)),
            )
            .onTap,
        isNull,
      );
    });

    testWidgets('running: Stop, then the mode glyph with its word in grey', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(composer(running: true));
      expect(circle(tester, 'Stop'), palette.ink);

      await tester.enterText(find.byType(EditableText), 'also this');
      await tester.pumpAndSettle();
      final word = tester.widget<Text>(find.text('Queue'));
      expect(word.style!.fontSize, 12);
      expect(word.style!.color, palette.inkMuted);
      expect(word.style!.fontFamily, isNot(contains('Mono')));
      expect(
        circle(tester, 'Queue, sends after the running reply'),
        palette.ink,
      );
      expect(
        tester.widget<SendGlyph>(find.byType(SendGlyph)).color,
        palette.inkInverse,
      );
      semantics.dispose();
    });

    final pill = find.byKey(const ValueKey('composer-pill'));

    testWidgets('under the pill: model left, percentage then ring right', (
      tester,
    ) async {
      var opened = 0;
      await tester.pumpWidget(
        composer(model: 'gpt-6.1-sol', onModel: () => opened++),
      );
      await tester.pumpAndSettle();
      final name = find.text('gpt-6.1-sol');
      final style = tester.widget<Text>(name).style!;
      expect(style.fontSize, 13);
      expect(style.color, palette.inkMuted);
      expect(style.fontFamily, isNot(contains('Mono')));
      expect(find.byIcon(Icons.keyboard_arrow_down), findsOneWidget);
      expect(
        tester.getRect(name).top,
        greaterThanOrEqualTo(tester.getRect(pill).bottom),
      );
      expect(
        find.ancestor(of: name, matching: find.byType(IrisGlassBox)),
        findsNothing,
      );
      expect(
        tester.getCenter(name).dx,
        lessThan(tester.getCenter(find.text('34%')).dx),
      );
      final button = find.ancestor(
        of: name,
        matching: find.byType(IrisPressable),
      );
      expect(tester.getSize(button).height, greaterThanOrEqualTo(44));
      await tester.tap(name);
      expect(opened, 1);
    });

    testWidgets('the under-row stays while recording', (tester) async {
      await tester.pumpWidget(
        themed(
          Align(
            alignment: Alignment.bottomCenter,
            child: Composer(
              controller: text,
              running: false,
              onSend: () {},
              onStop: () {},
              onMic: () {},
              model: 'gpt-6.1-sol',
              recording: const Duration(seconds: 3),
            ),
          ),
        ),
      );
      expect(find.text('gpt-6.1-sol'), findsOneWidget);
    });

    testWidgets('attachments are chips above the pill, with the limit', (
      tester,
    ) async {
      await tester.pumpWidget(
        composer(
          files: [
            for (var i = 0; i < 5; i++)
              Attachment(name: 'f$i.txt', bytes: Uint8List(2048)),
          ],
        ),
      );
      expect(
        tester.getRect(find.byType(AttachmentChip).first).bottom,
        lessThanOrEqualTo(tester.getRect(pill).top - 8),
      );
      final count = tester.widget<Text>(find.text('5 / 5 files')).style!;
      expect(count.fontSize, 12);
      expect(count.color, palette.inkMuted);
      final size = tester.widget<Text>(find.text('2 KB').first).style!;
      expect(size.fontSize, 12);
      expect(size.fontFamily, isNot(contains('Mono')));
    });

    testWidgets('slash suggestions float in a frosted card above the pill', (
      tester,
    ) async {
      await tester.pumpWidget(
        composer(
          commands: const [
            SlashCommand(name: '/model', description: 'Switch model'),
          ],
        ),
      );
      await tester.enterText(find.byType(EditableText), '/mo');
      await tester.pump();
      final card = find.ancestor(
        of: find.text('/model'),
        matching: find.byType(IrisGlassBox),
      );
      final glass = tester.widget<IrisGlassBox>(card);
      expect(glass.frosted, isTrue);
      expect(glass.borderRadius, BorderRadius.circular(20));
      expect(
        tester.getRect(card).bottom,
        lessThanOrEqualTo(tester.getRect(pill).top),
      );
    });

    testWidgets('TalkBack reads a slash suggestion once', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        composer(
          commands: const [
            SlashCommand(name: '/model', description: 'Switch model'),
          ],
        ),
      );
      await tester.enterText(find.byType(EditableText), '/mo');
      await tester.pump();
      expect(
        tester.getSemantics(find.bySemanticsLabel(RegExp('^/model'))).label,
        '/model, Switch model',
      );
      semantics.dispose();
    });

    testWidgets('offline: the pill dims; model, voice and mic need a server', (
      tester,
    ) async {
      var opened = 0;
      await tester.pumpWidget(
        composer(offline: true, model: 'gpt-5', onModel: () => opened++),
      );
      final dim = tester.widget<Opacity>(
        find.descendant(of: pill, matching: find.byType(Opacity)).first,
      );
      expect(dim.opacity, .6);
      expect(find.byTooltip(Composer.needsServer), findsNWidgets(3));
      await tester.tap(find.text('gpt-5'), warnIfMissed: false);
      await tester.tap(
        find.byKey(const ValueKey('voice')),
        warnIfMissed: false,
      );
      expect(opened, 0);
      expect(find.byIcon(Icons.keyboard_arrow_down), findsNothing);
    });

    testWidgets('a long model name at 320 pt and 200% text keeps the ring', (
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
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Composer(
                controller: text,
                running: false,
                onSend: () {},
                onStop: () {},
                model: 'claude-opus-with-a-very-long-name · medium',
                onModel: () {},
                contextUsage: const ContextUsage(percent: 100),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.getRect(find.byType(IrisRing)).right, 320 - 16 - 12);
      expect(
        tester.getRect(find.text('100%')).right,
        lessThan(tester.getRect(find.byType(IrisRing)).left),
      );
    });

    testWidgets('no accent anywhere in the composer', (tester) async {
      void check() {
        for (final w in tester.allWidgets) {
          final color = switch (w) {
            Icon(:final color) => color,
            SendGlyph(:final color) => color,
            Text(:final style) => style?.color,
            Container(:final BoxDecoration decoration) => decoration.color,
            DecoratedBox(:final BoxDecoration decoration) => decoration.color,
            _ => null,
          };
          expect(color, isNot(palette.accent), reason: '$w');
        }
      }

      await tester.pumpWidget(composer());
      check();
      text.text = 'hi';
      await tester.pumpAndSettle();
      check();
      await tester.pumpWidget(composer(running: true));
      await tester.pumpAndSettle();
      check();
      text.clear();
      await tester.pumpAndSettle();
      check();
      expect(
        tester.widget<TextField>(find.byType(TextField)).cursorColor,
        palette.ink,
      );
    });
  });

  group('the glass transcript', () {
    Future<void> show(WidgetTester tester, Widget child) => tester.pumpWidget(
      themed(Center(child: SizedBox(width: 358, child: child))),
    );
    IrisPalette paletteOf(WidgetTester tester) =>
        tester.element(find.byType(TranscriptEntry)).palette;
    void isGreyTag(WidgetTester tester, String text) {
      final style = tester.widget<Text>(find.text(text)).style!;
      expect(style.fontSize, 12, reason: text);
      expect(style.color, paletteOf(tester).inkMuted, reason: text);
      expect(style.fontFamily, isNot(contains('Mono')), reason: text);
      expect(style.letterSpacing ?? 0, lessThan(.5), reason: text);
    }

    testWidgets('your message is bright glass, 22 22 8 22, at most 78% wide', (
      tester,
    ) async {
      final long = 'a long message ' * 20;
      await show(tester, TranscriptEntry(UserTurn(id: 'u', text: long)));
      final box = find.ancestor(
        of: find.text(long),
        matching: find.byType(IrisGlassBox),
      );
      final glass = tester.widget<IrisGlassBox>(box);
      expect(glass.bright, isTrue);
      expect(
        glass.borderRadius,
        const BorderRadius.only(
          topLeft: Radius.circular(22),
          topRight: Radius.circular(22),
          bottomRight: Radius.circular(8),
          bottomLeft: Radius.circular(22),
        ),
      );
      expect(
        glass.padding,
        const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      );
      expect(tester.getSize(box).width, lessThanOrEqualTo(358 * .78 + .1));
    });

    testWidgets('a steer is a dashed outline with no fill and a grey tag', (
      tester,
    ) async {
      await show(
        tester,
        const TranscriptEntry(UserTurn(id: 'u', text: 'also', steered: true)),
      );
      expect(find.byType(IrisGlassBox), findsNothing);
      final painter = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((p) => p.foregroundPainter)
          .whereType<DashedRRectPainter>()
          .single;
      expect(painter.color, paletteOf(tester).inkMuted);
      isGreyTag(tester, 'Steered');
    });

    testWidgets('a queued message says From queue in grey', (tester) async {
      await show(
        tester,
        const TranscriptEntry(UserTurn(id: 'u', text: 'q', fromQueue: true)),
      );
      isGreyTag(tester, 'From queue');
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('Iris is named in grey and replies sit on the page', (
      tester,
    ) async {
      await show(
        tester,
        const TranscriptEntry(
          AssistantTurn(
            id: 'a',
            text: 'Hello there',
            reasoning: 'r',
            redirected: true,
          ),
        ),
      );
      final name = tester.widget<Text>(find.text('Iris')).style!;
      expect(name.fontSize, 13);
      expect(name.fontWeight, FontWeight.w500);
      expect(name.color, paletteOf(tester).inkMuted);
      expect(find.byType(IrisGlassBox), findsNothing);
      final link = tester.widget<Text>(find.text('Thought process')).style!;
      expect(link.fontSize, 13);
      expect(link.color, paletteOf(tester).inkMuted);
      isGreyTag(tester, 'Stopped · redirected');
    });

    testWidgets('attachment chips are glass', (tester) async {
      await show(tester, const AttachmentChip(name: 'notes.txt'));
      final glass = tester.widget<IrisGlassBox>(find.byType(IrisGlassBox));
      expect(glass.borderRadius, BorderRadius.circular(16));
      expect(tester.widget<Text>(find.text('notes.txt')).style!.fontSize, 12);
    });
  });

  testWidgets('a tool card is glass with a grey tile, mono name and a word', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      themed(
        const ToolCard(
          ToolCall(id: 't', name: 'terminal', arguments: 'ls -la'),
        ),
      ),
    );
    final glass = tester.widget<IrisGlassBox>(find.byType(IrisGlassBox));
    expect(glass.borderRadius, BorderRadius.circular(28));
    expect(
      glass.padding,
      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    );
    final tile = find
        .ancestor(
          of: find.byIcon(Icons.check),
          matching: find.byType(Container),
        )
        .first;
    expect(tester.getSize(tile), const Size(32, 32));
    final palette = tester.element(find.byType(ToolCard)).palette;
    final name = tester.widget<Text>(find.text('terminal')).style!;
    expect(name.fontSize, 13);
    expect(name.color, palette.ink);
    expect(name.fontFamily, contains('Mono'));
    final args = tester.widget<Text>(find.text('ls -la'));
    expect(args.style!.fontSize, 11.5);
    expect(args.style!.color, palette.inkMuted);
    expect(args.maxLines, 1);
    final word = tester.widget<Text>(find.text('Done')).style!;
    expect(word.fontSize, 12);
    expect(word.color, palette.inkMuted);
    expect(find.bySemanticsLabel(RegExp('terminal, Done')), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('TalkBack reads a tool card once, without its arguments', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      themed(
        const ToolCard(
          ToolCall(
            id: 't',
            name: 'terminal',
            arguments: 'ls -la',
            output: 'total 0',
          ),
        ),
      ),
    );
    final card = find.bySemanticsLabel(RegExp('^terminal'));
    expect(tester.getSemantics(card).label, 'terminal, Done');
    await tester.tap(find.text('terminal'));
    await tester.pump();
    // Open, the output is there to read.
    expect(find.bySemanticsLabel(RegExp('total 0')), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('TalkBack reads "Thought process" once', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      themed(
        const TranscriptEntry(
          AssistantTurn(id: 'a', text: 'Done', reasoning: 'weighing options'),
        ),
      ),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel(RegExp('Thought'))).label,
      'Thought process',
    );
    semantics.dispose();
  });

  testWidgets('an approval card: label, question, command chip, deny not red', (
    tester,
  ) async {
    await tester.pumpWidget(
      themed(
        ApprovalCard(
          request: const ApprovalRequest(
            sessionId: 'r',
            command: 'rm -rf build',
            description: 'Delete the build folder',
            choices: ['once', 'deny'],
          ),
          onChoose: (_) {},
        ),
      ),
    );
    final palette = tester.element(find.byType(ApprovalCard)).palette;
    final label = tester.widget<Text>(find.text('Approval needed')).style!;
    expect(label.fontSize, 13);
    expect(label.color, palette.colorFor(AgentState.waiting));
    final question = tester
        .widget<Text>(find.text('Delete the build folder'))
        .style!;
    expect(question.fontSize, 16);
    expect(question.fontWeight, FontWeight.w500);
    final tones = [
      for (final b in tester.widgetList<IrisButton>(find.byType(IrisButton)))
        b.tone,
    ];
    expect(tones, [IrisButtonTone.primary, IrisButtonTone.secondary]);
    final chip = tester.widget<DecoratedBox>(
      find
          .ancestor(
            of: find.text('rm -rf build'),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    expect(
      (chip.decoration as BoxDecoration).borderRadius,
      BorderRadius.circular(11),
    );
  });

  testWidgets('a clarify card has one ink button: the first choice', (
    tester,
  ) async {
    await tester.pumpWidget(
      themed(
        ClarifyCard(
          request: const ClarifyRequest(
            sessionId: 'r',
            requestId: 'q',
            questions: [
              ClarifyQuestion(
                id: '1',
                text: 'Which?',
                choices: [
                  ClarifyChoice(label: 'A', value: 'a'),
                  ClarifyChoice(label: 'B', value: 'b'),
                ],
              ),
            ],
          ),
          onAnswer: (_, _) {},
        ),
      ),
    );
    final tones = {
      for (final b in tester.widgetList<IrisButton>(find.byType(IrisButton)))
        b.label: b.tone,
    };
    expect(tones, {
      'A': IrisButtonTone.primary,
      'B': IrisButtonTone.secondary,
      'Answer': IrisButtonTone.secondary,
    });
  });

  testWidgets('the offline marker is a grey 12 line between hairlines', (
    tester,
  ) async {
    await tester.pumpWidget(
      themed(
        TranscriptEntry(
          OfflineMarker(id: 'o', at: DateTime(2026, 1, 1, 10, 2)),
        ),
      ),
    );
    final line = find.textContaining('Server offline · ');
    final style = tester.widget<Text>(line).style!;
    expect(style.fontSize, 12);
    expect(style.color, tester.element(line).palette.inkMuted);
    expect(find.byType(Divider), findsNWidgets(2));
  });
}
