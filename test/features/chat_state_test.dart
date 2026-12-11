/// How events change an open conversation, including the streaming edges.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:iris/core/json.dart';
import 'package:iris/data/chat/chat_backend.dart';
import 'package:iris/data/chat/chat_event.dart';
import 'package:iris/data/chat/chat_models.dart';
import 'package:iris/data/chat/connection_models.dart';
import 'package:iris/features/chat/chat_state.dart';

void main() {
  const ready = ChatState(phase: ChatPhase.ready);

  test('deltas build one live reply', () {
    final state = ready
        .apply(const MessageStarted('r'))
        .apply(const TextDelta('r', 'Hel'))
        .apply(const TextDelta('r', 'lo'));
    final reply = state.items.single as AssistantTurn;
    expect(reply.text, 'Hello');
    expect(reply.streaming, isTrue);
    expect(state.turn, TurnPhase.streaming);
    expect(state.running, isTrue);
  });

  test('completion settles the reply and ends the turn', () {
    final state = ready
        .apply(const MessageStarted('r'))
        .apply(const TextDelta('r', 'Hello'))
        .apply(const MessageCompleted('r'));
    final reply = state.items.single as AssistantTurn;
    expect(reply.text, 'Hello');
    expect(reply.streaming, isFalse);
    expect(state.turn, TurnPhase.idle);
  });

  test('completion fills in text the deltas missed', () {
    final state = ready
        .withUserTurn('hi')
        .apply(const MessageStarted('r'))
        .apply(const MessageCompleted('r', content: 'All of it'));
    expect(
      state.items.last,
      isA<AssistantTurn>().having((t) => t.text, 'text', 'All of it'),
    );
  });

  test('completion does not repeat text from before a tool', () {
    final state = ready
        .withUserTurn('check it')
        .apply(const MessageStarted('r'))
        .apply(const TextDelta('r', 'Checking.'))
        .apply(const ToolStarted('r', toolId: 't1', name: 'terminal'))
        .apply(
          const ToolCompleted(
            'r',
            toolId: 't1',
            name: 'terminal',
            output: 'ok',
          ),
        )
        .apply(const MessageCompleted('r', content: 'Checking. Done.'));
    expect(state.items.map((i) => i.runtimeType), [
      UserTurn,
      AssistantTurn,
      ToolCall,
    ]);
    expect((state.items[1] as AssistantTurn).text, 'Checking.');
  });

  test('a tool call becomes a card that completes in place', () {
    var state = ready.apply(
      const ToolStarted('r', toolId: 't1', name: 'terminal', input: 'ls'),
    );
    final running = state.items.single as ToolCall;
    expect(running.status, ToolStatus.running);
    expect(running.arguments, 'ls');
    expect(state.turn, TurnPhase.working);
    state = state.apply(
      const ToolCompleted('r', toolId: 't1', name: 'terminal', output: 'a.txt'),
    );
    final done = state.items.single as ToolCall;
    expect(done.status, ToolStatus.done);
    expect(done.output, 'a.txt');
    expect(state.turn, TurnPhase.thinking);
  });

  test('a tool without ids is matched by name', () {
    final state = ready
        .apply(const ToolStarted('r', name: 'web'))
        .apply(
          const ToolCompleted('r', name: 'web', output: 'page', failed: true),
        );
    final call = state.items.single as ToolCall;
    expect(call.status, ToolStatus.failed);
    expect(call.output, 'page');
  });

  test('text before a tool is kept as its own segment', () {
    final state = ready
        .apply(const MessageStarted('r'))
        .apply(const TextDelta('r', 'Let me look.'))
        .apply(const ToolStarted('r', toolId: 't1', name: 'web'))
        .apply(const TextDelta('r', 'Found it.'));
    expect(state.items.map((i) => i.runtimeType), [
      AssistantTurn,
      ToolCall,
      AssistantTurn,
    ]);
    final first = state.items[0] as AssistantTurn;
    final last = state.items[2] as AssistantTurn;
    expect(first.text, 'Let me look.');
    expect(first.streaming, isFalse);
    expect(last.text, 'Found it.');
    expect(last.streaming, isTrue);
  });

  test('an empty live reply is dropped when a tool starts', () {
    final state = ready
        .apply(const MessageStarted('r'))
        .apply(const ToolStarted('r', toolId: 't1', name: 'web'));
    expect(state.items.single, isA<ToolCall>());
  });

  test('an error ends the turn with a notice', () {
    final state = ready.withUserTurn('hi').apply(const TurnFailed('r', 'boom'));
    expect(
      state.items.last,
      isA<Notice>()
          .having((n) => n.text, 'text', 'boom')
          .having((n) => n.isError, 'isError', isTrue),
    );
    expect(state.turn, TurnPhase.idle);
  });

  test('stopping adds a notice and ends the turn', () {
    final state = ready
        .withUserTurn('hi')
        .apply(const MessageStarted('r'))
        .apply(const TextDelta('r', 'Part'))
        .apply(const TurnInterrupted('r'));
    expect(
      state.items.last,
      isA<Notice>().having((n) => n.text, 'text', 'Stopped.'),
    );
    expect((state.items[1] as AssistantTurn).streaming, isFalse);
    expect(state.turn, TurnPhase.idle);
  });

  test('busy false settles a live reply', () {
    final state = ready
        .apply(const MessageStarted('r'))
        .apply(const TextDelta('r', 'x'))
        .apply(const BusyChanged('r', busy: false));
    expect((state.items.single as AssistantTurn).streaming, isFalse);
    expect(state.turn, TurnPhase.idle);
  });

  test('the title updates', () {
    expect(ready.apply(const TitleChanged('r', 'Plans')).title, 'Plans');
  });

  group('decisions', () {
    const approval = ApprovalRequest(
      sessionId: 'r',
      command: 'ls',
      description: 'List',
      choices: ['once'],
      serverRequestId: 'srq-1',
    );

    test('an approval waits, and answering it resumes thinking', () {
      var state = ready.withUserTurn('x').apply(ApprovalAsked(approval));
      expect(state.turn, TurnPhase.waiting);
      expect(state.approvals.single.serverRequestId, 'srq-1');
      state = state.withoutApproval(approval);
      expect(state.approvals, isEmpty);
      expect(state.turn, TurnPhase.thinking);
    });

    test('the same approval announced twice shows once', () {
      final state = ready
          .apply(ApprovalAsked(approval))
          .apply(ApprovalAsked(approval));
      expect(state.approvals, hasLength(1));
    });

    test('a withdrawn request removes its card', () {
      final state = ready
          .apply(ApprovalAsked(approval))
          .apply(const RequestWithdrawn('r', 'srq-1'));
      expect(state.approvals, isEmpty);
    });

    test('answering one batch question keeps the rest', () {
      const request = ClarifyRequest(
        requestId: 'srq-2',
        sessionId: 'r',
        questions: [
          ClarifyQuestion(id: 'a', text: 'One?'),
          ClarifyQuestion(id: 'b', text: 'Two?'),
        ],
      );
      var state = ready.withUserTurn('x').apply(ClarifyAsked(request));
      expect(state.turn, TurnPhase.waiting);
      state = state.withoutQuestion(request, request.questions.first);
      expect(state.questions.single.questions.single.id, 'b');
      expect(state.turn, TurnPhase.waiting);
      state = state.withoutQuestion(
        state.questions.single,
        state.questions.single.questions.single,
      );
      expect(state.questions, isEmpty);
      expect(state.turn, TurnPhase.thinking);
    });
  });

  test('the model follows ModelChanged', () {
    final state = ready.apply(
      const ModelChanged('r', model: 'gpt-6-luna', provider: 'openai-codex'),
    );
    expect(state.model, 'gpt-6-luna');
    expect(state.provider, 'openai-codex');
  });

  test('a notice keeps the turn; settled ends it', () {
    final running = ready.withUserTurn('/usage').withNotice('Tokens: 12k');
    expect(
      running.items.last,
      isA<Notice>().having((n) => n.text, 'text', 'Tokens: 12k'),
    );
    expect(running.turn, TurnPhase.thinking);
    expect(running.settled().turn, TurnPhase.idle);
    expect(ready.withNotice('   ').items, isEmpty);
  });

  test('an earlier page goes above, and the cursor moves', () {
    const cursor = HistoryCursor(offset: 64, fromNewest: false);
    final newest = ready.withNewestPage(const [
      UserTurn(id: '65', text: 'newer'),
    ], cursor);
    expect(newest.earlier?.offset, 64);
    final both = newest.copyWith(loadingEarlier: true).withEarlierPage(const [
      UserTurn(id: '1', text: 'older'),
    ], null);
    expect(both.items.map((i) => i.id), ['1', '65']);
    expect(both.earlier, isNull);
    expect(both.loadingEarlier, isFalse);
  });

  group('input prompts', () {
    const sudo = InputRequest(
      requestId: 'srq-1',
      sessionId: 'run-1',
      kind: InputKind.sudo,
      command: 'apt install jq',
    );

    test('an input prompt waits for the person', () {
      final next = const ChatState(
        phase: ChatPhase.ready,
      ).apply(InputAsked(sudo));
      expect(next.inputs.single.requestId, 'srq-1');
      expect(next.turn, TurnPhase.waiting);
    });

    test('a withdrawn prompt goes, with a line saying so', () {
      final asked = const ChatState(
        phase: ChatPhase.ready,
      ).apply(InputAsked(sudo));
      final next = asked.apply(const RequestWithdrawn('run-1', 'srq-1'));
      expect(next.inputs, isEmpty);
      expect(next.turn, TurnPhase.thinking);
      // The controller, which has the clock, adds the expired line.
      expect(next.items.whereType<Notice>(), isEmpty);
    });

    test('answering removes it and the turn carries on', () {
      final asked = const ChatState(
        phase: ChatPhase.ready,
      ).apply(InputAsked(sudo));
      final next = asked.withoutInput(sudo);
      expect(next.inputs, isEmpty);
      expect(next.turn, TurnPhase.thinking);
    });
  });

  test('the context window follows the gateway', () {
    final next = const ChatState().apply(
      const ContextChanged(
        'run-1',
        ContextUsage(percent: 18, used: 10, max: 55),
      ),
    );
    expect(next.context?.percent, 18);
    // A newer page of history keeps it.
    expect(next.withNewestPage(const [], null).context?.percent, 18);
  });

  group('steer and failure', () {
    test('a steer lands as a marked user turn and the turn runs on', () {
      final running = const ChatState(phase: ChatPhase.ready)
          .apply(const MessageStarted('run-1'))
          .apply(const TextDelta('run-1', 'Working'));
      final next = running.withSteer('use staging');
      final last = next.items.last as UserTurn;
      expect(last.steered, isTrue);
      expect(last.text, 'use staging');
      expect(next.turn, running.turn);
      // The reply before the steer is finished, so later text starts anew.
      expect(
        (next.items[next.items.length - 2] as AssistantTurn).streaming,
        isFalse,
      );
    });

    test('only the newest failure can be retried', () {
      final first = const ChatState(
        phase: ChatPhase.ready,
      ).apply(const TurnFailed('run-1', 'Gateway timed out'));
      final second = first.apply(const TurnFailed('run-1', 'Again'));
      final notices = second.items.whereType<Notice>().toList();
      expect(notices.map((n) => n.retryable), [false, true]);
      expect(second.turn, TurnPhase.idle);
    });

    test('a retry that starts streaming lets go of its button', () {
      final failed = const ChatState(
        phase: ChatPhase.ready,
      ).apply(const TurnFailed('run-1', 'x')).copyWith(retrying: true);
      final next = failed.apply(const MessageStarted('run-1'));
      expect(next.items.whereType<Notice>().single.retryable, isFalse);
    });
  });

  group('Phase 6 state', () {
    const login = LoginRequest(
      requestId: 'srq-9',
      sessionId: 'r',
      origin: 'https://github.com',
    );

    test('a login prompt waits for the person, then the turn resumes', () {
      final asked = ready.apply(LoginAsked(login));
      expect(asked.logins.single.requestId, 'srq-9');
      expect(asked.turn, TurnPhase.waiting);
      final answered = asked.withoutLogin(login);
      expect(answered.logins, isEmpty);
      expect(answered.turn, TurnPhase.thinking);
    });

    test('a withdrawn login prompt goes without a trace of what was typed', () {
      final state = ready
          .apply(LoginAsked(login))
          .apply(const RequestWithdrawn('r', 'srq-9'));
      expect(state.logins, isEmpty);
    });

    test('a connection card opens, updates and settles', () {
      final request = ConnectionRequest.parse(
        Json.of({
          'op_id': 'op1',
          'timeout_seconds': 60,
          'targets': [
            {
              'name': 'Linear',
              'kind': 'connector',
              'action': 'authorize',
              'state': 'pending',
            },
          ],
        }),
        sessionId: 'r',
      )!;
      var state = ready.apply(ConnectionAsked(request));
      expect(state.connections.single.opId, 'op1');
      expect(state.turn, TurnPhase.waiting);
      state = state.apply(
        ConnectionChanged(
          'r',
          opId: 'op1',
          targets: [request.targets.single.withState(TargetState.connected)],
          settled: false,
        ),
      );
      expect(
        state.connections.single.targets.single.state,
        TargetState.connected,
      );
      state = state.apply(
        const ConnectionChanged('r', opId: 'op1', targets: [], settled: true),
      );
      expect(state.connections, isEmpty, reason: 'a settled card closes');
      expect(state.turn, TurnPhase.thinking);
    });

    test('an update for a card that is not open is ignored', () {
      final state = ready.apply(
        const ConnectionChanged('r', opId: 'nope', targets: [], settled: false),
      );
      expect(state.connections, isEmpty);
    });

    test(
      'session info sets the effort and fast mode, and keeps them when absent',
      () {
        var state = ready.apply(
          const SessionInfoChanged(
            'r',
            effort: ReasoningEffort.high,
            fast: true,
          ),
        );
        expect(state.effort, ReasoningEffort.high);
        expect(state.fast, isTrue);
        state = state.apply(const SessionInfoChanged('r', fast: false));
        expect(state.effort, ReasoningEffort.high);
        expect(state.fast, isFalse);
      },
    );

    test('vault prompts use the same input list as sudo and secret', () {
      const unlock = InputRequest(
        requestId: 'srq-1',
        sessionId: 'r',
        kind: InputKind.vaultUnlock,
        displayName: '1Password',
      );
      final state = ready.apply(InputAsked(unlock));
      expect(state.inputs.single.title, '1Password is locked');
    });
  });

  group('busy policy state', () {
    test('queued messages keep their order and can be removed', () {
      var state = ready.withQueued('q0', 'first').withQueued('q1', 'second');
      expect(state.queue.map((q) => q.text), ['first', 'second']);
      state = state.withoutQueued('q0');
      expect(state.queue.map((q) => q.id), ['q1']);
    });

    test(
      'a steer waits for the next step, then records which step picked it up',
      () {
        var state = ready
            .withUserTurn('go')
            .apply(const MessageStarted('r'))
            .apply(const ToolStarted('r', name: 'list_nodes', toolId: 'a'))
            .withSteer('only prod');
        var steer = state.items.whereType<UserTurn>().last;
        expect(steer.steered, isTrue);
        expect(steer.steerPending, isTrue);
        expect(steer.steerStep, isNull);

        state = state.apply(
          const ToolStarted('r', name: 'read_logs', toolId: 'b'),
        );
        steer = state.items.whereType<UserTurn>().last;
        expect(steer.steerPending, isFalse);
        expect(steer.steerStep, 2, reason: 'the second tool of the turn');
      },
    );

    test('a redirect marks the cut reply and starts a new turn', () {
      final state = ready
          .withUserTurn('go')
          .apply(const MessageStarted('r'))
          .apply(const TextDelta('r', 'Three things broke'))
          .withRedirect('Just restart the worker');
      final reply = state.items.whereType<AssistantTurn>().single;
      expect(reply.redirected, isTrue);
      expect(reply.streaming, isFalse);
      expect(
        state.items.last,
        isA<UserTurn>().having(
          (t) => t.text,
          'text',
          'Just restart the worker',
        ),
      );
      expect(state.turn, TurnPhase.thinking);
    });

    test('a message from the queue is marked, so the bubble can say so', () {
      final state = ready.withUserTurn('later', fromQueue: true);
      expect((state.items.single as UserTurn).fromQueue, isTrue);
    });
  });

  group('pendingMark', () {
    const user = UserTurn(id: 'u', text: 'hi');
    test('thinking with no live reply needs the bubble', () {
      expect(
        const ChatState(items: [user], turn: TurnPhase.thinking).pendingMark,
        PendingMark.thinking,
      );
    });
    test('resuming a running chat with nothing loaded still needs it', () {
      expect(
        const ChatState(turn: TurnPhase.thinking).pendingMark,
        PendingMark.thinking,
      );
    });
    test('a live reply carries its own bubble', () {
      const live = AssistantTurn(id: 'a', text: '', streaming: true);
      expect(
        const ChatState(
          items: [user, live],
          turn: TurnPhase.thinking,
        ).pendingMark,
        PendingMark.none,
      );
    });
    test('a running tool card carries the scan bar', () {
      const tool = ToolCall(
        id: 't',
        name: 'terminal',
        status: ToolStatus.running,
      );
      expect(
        const ChatState(
          items: [user, tool],
          turn: TurnPhase.working,
        ).pendingMark,
        PendingMark.none,
      );
    });
    test('working with no running card on screen needs it', () {
      expect(
        const ChatState(items: [user], turn: TurnPhase.working).pendingMark,
        PendingMark.working,
      );
    });
    test('idle, writing and waiting never do', () {
      for (final turn in [
        TurnPhase.idle,
        TurnPhase.streaming,
        TurnPhase.waiting,
      ]) {
        expect(
          ChatState(items: const [user], turn: turn).pendingMark,
          PendingMark.none,
          reason: turn.name,
        );
      }
    });
  });
}
