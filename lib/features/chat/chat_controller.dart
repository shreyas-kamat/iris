/// One open conversation: loads it, follows its live events, sends, stops,
/// answers, pages back, switches model and runs slash commands.
///
/// A [ValueNotifier] rather than a provider: a conversation lives exactly as
/// long as its screen, and the screen owns it.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/failure.dart';
import '../../core/result.dart';
import '../../data/chat/attachment.dart';
import '../../data/chat/chat_backend.dart';
import '../../data/chat/chat_event.dart';
import '../../data/chat/chat_models.dart';
import '../../data/chat/connection_models.dart';
import '../../data/genui/genui_parser.dart';
import '../../data/offline/offline_chat_backend.dart';
import '../../data/offline/outbox_engine.dart';
import '../../data/push/push_intents.dart';
import '../../data/rpc/rpc_frame.dart';
import 'chat_state.dart';
import 'links.dart';
import 'prompt_records.dart' as records;
import 'server_offline_watch.dart';

typedef ToastCallback =
    void Function(
      String message, {
      String? actionLabel,
      VoidCallback? onAction,
    });

/// What branching made.
final class BranchOutcome {
  const BranchOutcome({
    required this.conversation,
    required this.count,
    required this.summarised,
  });

  final NewConversation conversation;

  /// Messages copied from the parent.
  final int count;

  /// The new chat was compressed too (the context strip's Branch).
  final bool summarised;
}

final class ChatController extends ValueNotifier<ChatState> {
  /// [outbox], [live] and [profile] default to the backend's own when it is
  /// the app's [OfflineChatBackend]; without an outbox nothing is queued.
  ChatController(
    this._backend, {
    String? conversationId,
    String? title,
    OutboxEngine? outbox,
    bool Function()? live,
    String? profile,
  }) : _storedId = conversationId,
       _outbox = outbox ?? _offlineOf(_backend)?.outbox,
       _live = live ?? _liveOf(_backend),
       _profile = profile ?? _offlineOf(_backend)?.profile ?? 'default',
       super(
         ChatState(
           phase: conversationId == null ? ChatPhase.ready : ChatPhase.loading,
           title: title,
         ),
       );

  /// How many chats have a turn running, app-wide: the background sync waits
  /// while any does, so it never slows a live reply.
  static ValueListenable<int> get runningTurns => _runningTurns;
  static final _runningTurns = ValueNotifier<int>(0);

  /// Every change of state passes here, so the count follows each start and
  /// end of a turn however it came about.
  @override
  set value(ChatState next) {
    final was = super.value.running;
    super.value = next;
    if (was != next.running) _runningTurns.value += next.running ? 1 : -1;
  }

  static OfflineChatBackend? _offlineOf(ChatBackend backend) =>
      backend is OfflineChatBackend ? backend : null;

  static bool Function()? _liveOf(ChatBackend backend) {
    final offline = _offlineOf(backend);
    return offline == null ? null : () => offline.isLive;
  }

  final ChatBackend _backend;
  String? _storedId;

  /// Where messages typed while the server is away wait.
  final OutboxEngine? _outbox;

  /// Whether the server is believed reachable; null when this chat has no
  /// offline support, so it never shows as offline.
  final bool Function()? _live;
  final String _profile;

  /// A new chat started offline: its id in the queue until the server makes
  /// it.
  String? _localChatId;

  /// This chat's messages still in the queue, oldest first.
  List<QueuedSend> _waiting = const [];

  /// Queue items this screen has shown, so it follows them even after a new
  /// chat's items move to its real id.
  final _mine = <int>{};

  StreamSubscription<List<OutboxItem>>? _queueWatch;
  StreamSubscription<({String localId, String storedId})>? _createdWatch;
  StreamSubscription<OutboxNotice>? _noticeWatch;
  StreamSubscription<bool>? _linkWatch;

  /// Notices a reply the server dropped; null without offline support.
  ServerOfflineWatch? _offlineWatch;

  /// Saved rows when the running turn began, and its prompt: where its
  /// Server Offline line goes.
  Future<int>? _rowsAtTurnStart;
  String? _turnPrompt;
  String? _runtimeId;
  StreamSubscription<ChatEvent>? _subscription;
  StreamSubscription<void>? _reconnects;
  bool _disposed = false;
  bool _loadingCommands = false;

  /// A retry ran; read the newest page once the new turn settles.
  bool _reloadWhenIdle = false;
  int _queueSerial = 0;
  bool _draining = false;

  /// The time shown on settled prompt lines. A field so tests can fix it.
  DateTime Function() clock = DateTime.now;

  /// `/queue text` and `/steer text`.
  static final _busyCommand = RegExp(r'^/(queue|steer)\s+(.+)$', dotAll: true);

  /// Called with text a slash command wants in the composer, for the person
  /// to finish and send.
  ValueChanged<String>? onPrefill;

  /// Called with steer text Hermes could not take, so the screen can put it
  /// back in the composer.
  ValueChanged<String>? onSteerReturned;

  /// Shows a short message to the person; the screen turns it into a toast.
  ToastCallback? onToast;

  /// Called when `/branch` is typed: the screen branches with its own
  /// overlay and navigation.
  VoidCallback? onBranchRequested;

  /// Called with the text of an undone prompt, so the screen can put it back
  /// in the composer for editing.
  ValueChanged<String>? onPromptReturned;

  /// How long the undone exchange takes to collapse before it leaves the
  /// transcript. The screen sets zero under reduced motion.
  Duration collapseDelay = const Duration(milliseconds: 320);

  /// Commands Iris itself answers, offered even when the server's catalogue
  /// lacks them.
  static const localCommands = [
    SlashCommand(name: '/queue', description: 'Send after the current reply'),
    SlashCommand(
      name: '/steer',
      description: 'Slip into the running turn at its next step',
    ),
    SlashCommand(
      name: '/undo',
      description: 'Remove the last turn and edit your prompt',
    ),
    SlashCommand(name: '/branch', description: 'Copy this chat into a new one'),
  ];

  /// The stored id: given when opened, or set by a new chat's first send.
  String? get conversationId => _storedId;

  /// Attached to the live socket, so live calls — sending, switching model —
  /// can reach it.
  bool get isLive => _runtimeId != null;

  /// The live session this chat is attached to; it changes on a reconnect.
  String? get runtimeId => _runtimeId;

  /// This server refused the voice fields of a submit (an older Hermes), so
  /// voice turns now go as plain prompts.
  bool get voiceFieldsRefused => _voiceFieldsRefused;
  bool _voiceFieldsRefused = false;

  /// Starts following events, then reads the transcript and attaches to it.
  Future<void> open() async {
    _subscription ??= _backend.events.listen(_onEvent);
    _reconnects ??= _backend.reconnected.listen((_) => unawaited(_comeBack()));
    if (_offlineOf(_backend) case final offline? when _offlineWatch == null) {
      _offlineWatch = ServerOfflineWatch(
        ping: offline.ping,
        onOffline: () => unawaited(_markOffline()),
      );
      if (value.running) _turnBegan();
    }
    if (_live != null) {
      _linkWatch ??= _backend.liveChanges.listen((live) {
        if (live) {
          _offlineWatch?.linkBack();
        } else {
          _offlineWatch?.linkLost();
        }
        _update(value.copyWith(offline: !live));
      });
      _update(value.copyWith(offline: !_live()));
    }
    if (_outbox case final outbox?) {
      _queueWatch ??= outbox.watch(_profile).listen(_onQueue);
      _createdWatch ??= outbox.created.listen(_onCreated);
      _noticeWatch ??= outbox.notices.listen(_onOutboxNotice);
      _waiting = _ofThisChat(await outbox.pending(_profile));
      if (_disposed) return;
    }
    final storedId = _storedId;
    if (storedId == null) {
      unawaited(_loadDefaultModel());
      return;
    }
    _update(
      ChatState(
        title: value.title,
        model: value.model,
        provider: value.provider,
        commands: value.commands,
        offline: value.offline,
      ),
    );
    switch (await _backend.history(storedId)) {
      case Err(:final failure):
        _update(value.copyWith(phase: ChatPhase.failed, failure: failure));
        return;
      case Ok(value: final page):
        _update(_withWaiting(value.withNewestPage(page.items, page.earlier)));
    }
    // Offline the saved copy is all there is: no resume, and no error for it.
    if (_disposed || value.offline) return;
    switch (await _backend.resume(storedId)) {
      case Err(:final failure):
        // Readable but not live: the history stays, and the transcript says
        // why sending may not work.
        _update(value.withError(describe(failure)));
      case Ok(value: final resumed):
        _attach(resumed);
    }
  }

  /// A new chat has no session to ask, so the chip shows what the server
  /// would use until the person picks something else.
  Future<void> _loadDefaultModel() async {
    final options = (await _backend.modelOptions()).valueOrNull;
    if (_disposed || options == null || value.model != null) return;
    _update(value.copyWith(model: options.model, provider: options.provider));
  }

  void _attach(ResumedConversation resumed) {
    _runtimeId = resumed.runtimeId;
    var next = value.copyWith(
      turn: resumed.running ? TurnPhase.thinking : null,
      model: resumed.model,
      provider: resumed.provider,
      context: resumed.context,
    );
    for (final event in resumed.pending) {
      next = next.apply(event);
    }
    // What the resume replays happened before the screen saw it: at rest.
    _update(next.copyWith(history: next.history + 1));
    unawaited(_loadBusyMode());
  }

  /// Attaches for a call: already live, resumed now, or created for a new
  /// chat. False when it could not be, after saying why in the transcript.
  Future<bool> ensureLive() async {
    if (_runtimeId != null) return true;
    final storedId = _storedId;
    if (storedId == null) return await _create() != null;
    final resumed = await _backend.resume(storedId);
    if (_disposed) return false;
    switch (resumed) {
      case Err(:final failure):
        _update(value.withError(describe(failure)));
        return false;
      case Ok(value: final again):
        _attach(again);
        return true;
    }
  }

  Future<void> _loadBusyMode() async {
    if (await _backend.busyMode() case Ok(value: final mode)) {
      if (!_disposed) _update(value.copyWith(busyMode: mode));
    }
  }

  /// After a reconnect. The old runtime session went with the old socket, so
  /// its events and any Stop would go nowhere: read what was said while away,
  /// then attach again. The old runtime id is kept until the new one arrives,
  /// so a send in between does not start a second conversation.
  Future<void> _reattach() async {
    final storedId = _storedId;
    if (storedId == null || _disposed) return;
    final history = await _backend.history(storedId);
    if (_disposed) return;
    if (history case Ok(value: final page)) {
      _update(_withWaiting(value.withNewestPage(page.items, page.earlier)));
    }
    final wasRunning = value.running;
    final resumed = await _backend.resume(storedId);
    if (_disposed) return;
    switch (resumed) {
      case Err(:final failure):
        _update(value.withError(describe(failure)));
      case Ok(value: final again):
        _runtimeId = again.runtimeId;
        // Decisions are re-announced by the resume, so stale cards go.
        var next = value.copyWith(
          turn: again.running
              ? (value.running ? value.turn : TurnPhase.thinking)
              : TurnPhase.idle,
          approvals: const [],
          questions: const [],
          inputs: const [],
          logins: const [],
          connections: const [],
          model: again.model,
          provider: again.provider,
          context: again.context,
        );
        for (final event in again.pending) {
          next = next.apply(event);
        }
        // What the resume replays happened while away: at rest.
        _update(next.copyWith(history: next.history + 1));
        if (wasRunning && !value.running) _turnEnded(failedOrStopped: false);
    }
  }

  /// Reads the page before the oldest message shown.
  Future<void> loadEarlier() async {
    final storedId = _storedId;
    final cursor = value.earlier;
    if (storedId == null || cursor == null || value.loadingEarlier) return;
    _update(value.copyWith(loadingEarlier: true));
    final page = await _backend.history(storedId, before: cursor);
    switch (page) {
      case Err(:final failure):
        _update(
          value
              .copyWith(loadingEarlier: false)
              .withNotice(
                'Could not load earlier messages: ${describe(failure)}',
              ),
        );
      case Ok(value: final earlier):
        _update(value.withEarlierPage(earlier.items, earlier.earlier));
    }
  }

  /// Every message of the conversation, oldest first: reads the pages not yet
  /// loaded. Stops at the first page that fails to load.
  Future<List<TranscriptItem>> fullTranscript() async {
    for (var i = 0; i < 200 && !_disposed && value.earlier != null; i++) {
      final before = value.earlier;
      await loadEarlier();
      if (identical(value.earlier, before)) break;
    }
    return value.items;
  }

  /// Reads the slash-command catalogue once, the first time it is wanted —
  /// when the person types a slash — rather than with every conversation.
  Future<void> loadCommands() async {
    if (value.commands.isNotEmpty || _loadingCommands) return;
    _loadingCommands = true;
    final result = await _backend.commands();
    _loadingCommands = false;
    if (result case Ok(value: final commands)) {
      _update(value.copyWith(commands: _withLocalCommands(commands)));
    }
  }

  static List<SlashCommand> _withLocalCommands(List<SlashCommand> served) => [
    ...served,
    for (final local in localCommands)
      if (!served.any((c) => c.name == local.name)) local,
  ];

  /// Sends [text], creating the conversation first if this is a new chat.
  /// Text that starts with a slash runs as a command. During a run, text
  /// steers the turn instead; a command cannot steer, so it waits.
  ///
  /// [literal] sends [text] as words and never as a command: a display's button may say anything, and `/undo` on a
  /// button must not undo.
  Future<void> send(
    String text, {
    List<Attachment> attachments = const [],
    bool literal = false,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty && attachments.isEmpty) return;
    if (!literal && trimmed == '/undo') {
      await undo();
      return;
    }
    if (!literal && trimmed == '/branch') {
      onBranchRequested?.call();
      return;
    }
    final command = literal ? null : _busyCommand.firstMatch(trimmed);
    if (value.offline && _outbox != null) {
      // Offline the message waits on the phone; "/queue x" and "/steer x" are
      // just x then. A command needs the server to run it.
      final body = command == null ? trimmed : command.group(2)!.trim();
      if (!literal && command == null && body.startsWith('/')) {
        _update(
          value.withNotice('Needs your server: commands run once it is back.'),
        );
        return;
      }
      await _queue(body, attachments);
      return;
    }
    if (value.running) {
      await _sendWhileRunning(trimmed, command, literal: literal);
      return;
    }
    // Idle, "/queue x" and "/steer x" are an ordinary send of x.
    final body = command == null ? trimmed : command.group(2)!.trim();
    _update(
      value.withUserTurn(
        body,
        attachments: [for (final file in attachments) file.name],
      ),
    );
    final runtimeId = _runtimeId ?? await _create();
    if (runtimeId == null) return;
    if (!literal &&
        attachments.isEmpty &&
        body.startsWith('/') &&
        body.length > 1) {
      await _slash(runtimeId, body, depth: 0);
      return;
    }
    final references = <String>[];
    for (final file in attachments) {
      switch (await _backend.attach(runtimeId, file)) {
        case Ok(value: final reference?):
          references.add(reference);
        case Ok():
          break;
        case Err(:final failure):
          _update(value.withError(describe(failure)));
          return;
      }
    }
    await _submit(runtimeId, promptWithReferences(body, references));
  }

  /// A tap in a generated display. The person sees [text] as their message; Hermes gets it with the hidden
  /// `<iris-action>` block, so it knows which display and component it came from and what they had filled in. It goes
  /// through [send], so busy mode, the queue and a new chat's creation all apply as they do to typing.
  Future<void> sendUiAction(String text, IrisActionEnvelope action) =>
      send(action.attachTo(text.trim()), literal: true);

  /// Sends words heard on a call: the user turn appears as for [send], a new
  /// chat is created first, and the submit carries [voice]. Never a slash
  /// command. False when it did not go, after saying why in the transcript.
  Future<bool> sendVoice(String text, VoiceSubmit voice) async {
    final body = text.trim();
    if (body.isEmpty) return false;
    _update(value.withUserTurn(body));
    final runtimeId = _runtimeId ?? await _create();
    if (runtimeId == null || _disposed) return false;
    var result = await _backend.submit(
      runtimeId,
      body,
      voice: _voiceFieldsRefused ? null : voice,
    );
    if (result case Err(
      :final failure,
    ) when !_voiceFieldsRefused && _refusesVoiceFields(failure)) {
      _voiceFieldsRefused = true;
      result = await _backend.submit(runtimeId, body);
    }
    if (_disposed) return false;
    if (result case Err(:final failure)) {
      _update(value.withError(describe(failure)));
      return false;
    }
    return true;
  }

  /// An older Hermes names the field it does not know: "unexpected keyword
  /// argument 'voice_turn'".
  static bool _refusesVoiceFields(IrisFailure failure) {
    final message = failure.rpcError?.message.toLowerCase() ?? '';
    const fields = ['voice_turn', 'voice_context', 'surface', 'interrupted'];
    const refusals = [
      'unexpected',
      'unknown',
      'unrecognized',
      'unrecognised',
      'not allowed',
      'extra',
    ];
    return fields.any(message.contains) && refusals.any(message.contains);
  }

  /// The user and assistant text in [items], oldest first. Tool calls,
  /// notices and empty turns are left out: they are not conversation.
  static List<SeedMessage> seedFrom(List<TranscriptItem> items) => [
    for (final item in items)
      if (item is UserTurn && item.text.trim().isNotEmpty)
        SeedMessage('user', item.text)
      else if (item is AssistantTurn && item.text.trim().isNotEmpty)
        SeedMessage('assistant', item.text),
  ];

  /// Whether a branch can start at [itemId]: the chat is stored, and that
  /// reply is finished.
  bool canBranchFrom(String itemId) {
    if (_storedId == null) return false;
    final item = value.items.where((i) => i.id == itemId);
    if (item.isEmpty) return false;
    final it = item.first;
    return it is AssistantTurn && !it.streaming;
  }

  /// The prefix up to and including [itemId], reading earlier pages first
  /// so it is whole. Null when [itemId] is not in this conversation.
  Future<List<SeedMessage>?> prefixThrough(String itemId) async {
    var pages = 0;
    while (value.earlier != null && pages++ < 60) {
      await loadEarlier();
      if (_disposed) return null;
    }
    final at = value.items.indexWhere((i) => i.id == itemId);
    if (at < 0) return null;
    return seedFrom(value.items.sublist(0, at + 1));
  }

  /// Copies this conversation into a new one: all of it, or up to the reply
  /// [fromItemId]. With [summarise], the copy is compressed too.
  Future<Result<BranchOutcome>> branch({
    String? fromItemId,
    bool summarise = false,
  }) async {
    final storedId = _storedId;
    if (storedId == null) {
      return const Err(
        IrisFailure(
          FailureKind.rejected,
          message: 'Send a message first: there is nothing to branch yet.',
        ),
      );
    }
    final lastReply = value.items.whereType<AssistantTurn>().isEmpty
        ? null
        : value.items.whereType<AssistantTurn>().last.id;
    final whole = fromItemId == null || fromItemId == lastReply;
    final List<SeedMessage>? prefix;
    if (whole) {
      prefix = null;
    } else {
      prefix = await prefixThrough(fromItemId);
      if (prefix == null) {
        return const Err(
          IrisFailure(
            FailureKind.rejected,
            message: "That message isn't in this chat any more.",
          ),
        );
      }
    }
    final result = whole
        ? await _backend.branchWhole(storedId)
        : await _backend.branchFrom(
            storedId,
            prefix!,
            title: 'Branch of ${value.title ?? 'conversation'}',
          );
    switch (result) {
      case Err(:final failure):
        return Err(
          (failure.rpcError?.isMethodNotFound ?? false)
              ? const IrisFailure(
                  FailureKind.rejected,
                  message: "This server can't branch conversations.",
                )
              : failure,
        );
      case Ok(value: final created):
        var summarised = false;
        if (summarise) {
          summarised = (await _backend.compress(created.runtimeId)).isOk;
        }
        return Ok(
          BranchOutcome(
            conversation: created,
            count: (prefix ?? seedFrom(value.items)).length,
            summarised: summarised,
          ),
        );
    }
  }

  /// Takes back the last exchange and hands its prompt back for editing.
  Future<void> undo() async {
    final runtimeId = _runtimeId;
    void say(String message, {String? actionLabel, VoidCallback? onAction}) =>
        onToast?.call(message, actionLabel: actionLabel, onAction: onAction);
    if (runtimeId == null) {
      say('Nothing to undo');
      return;
    }
    if (value.running) {
      say(
        'Stop the reply first to undo.',
        actionLabel: 'Stop',
        onAction: () => unawaited(stop()),
      );
      return;
    }
    final result = await _backend.undo(runtimeId);
    if (_disposed) return;
    switch (result) {
      case Err(:final failure):
        final rpc = failure.rpcError;
        if (rpc?.isMethodNotFound ?? false) {
          say("Undo isn't supported on this server.");
        } else if (rpc?.code == 4009) {
          say(
            'Stop the reply first to undo.',
            actionLabel: 'Stop',
            onAction: () => unawaited(stop()),
          );
        } else {
          say('Could not undo: ${describe(failure)}');
        }
      case Ok(value: 0):
        say('Nothing to undo');
      case Ok():
        final start = value.lastExchangeStartId;
        if (start == null) {
          // The turn began before the page that is loaded: read it again.
          await _reloadNewest();
          say('Undid the last turn');
          return;
        }
        final turn = value.items.firstWhere((i) => i.id == start) as UserTurn;
        _update(value.withCollapsing(value.lastExchangeIds));
        if (collapseDelay > Duration.zero) {
          await Future<void>.delayed(collapseDelay);
        }
        if (_disposed) return;
        _update(value.withoutLastExchange());
        onPromptReturned?.call(turn.text);
        say(
          turn.attachments.isEmpty
              ? 'Undid the last turn'
              : 'Undid the last turn. Re-attach any files.',
        );
    }
  }

  /// Summarises the conversation to free context. Needs a live, idle chat.
  Future<void> compress() async {
    final runtimeId = _runtimeId;
    void say(String message) => onToast?.call(message);
    if (runtimeId == null) {
      say('Nothing to compress yet');
      return;
    }
    if (value.running) {
      say('Stop the reply first to compress.');
      return;
    }
    switch (await _backend.compress(runtimeId)) {
      case Err(:final failure):
        if (_disposed) return;
        say(
          (failure.rpcError?.isMethodNotFound ?? false)
              ? "Compress isn't supported on this server."
              : 'Could not compress: ${describe(failure)}',
        );
      case Ok():
        if (!_disposed) say('Compressed');
    }
  }

  /// Renames the conversation. The title changes at once and changes back,
  /// with a toast, if Hermes refuses.
  Future<void> rename(String title) async {
    final id = _storedId;
    if (id == null) return;
    final previous = value.title;
    _update(value.copyWith(title: title));
    final result = await _backend.rename(id, title);
    if (_disposed) return;
    if (result case Err(:final failure)) {
      _update(value.copyWith(title: previous, clearTitle: previous == null));
      onToast?.call('Could not rename: ${describe(failure)}');
    }
  }

  /// False when the prompt did not go, after saying why in the transcript.
  Future<bool> _submit(String runtimeId, String text) async {
    final sent = await _backend.submit(runtimeId, text);
    if (sent case Err(:final failure)) {
      _update(value.withError(describe(failure)));
      return false;
    }
    return true;
  }

  Future<void> _sendWhileRunning(
    String text,
    RegExpMatch? command, {
    bool literal = false,
  }) async {
    if (command != null) {
      final argument = command.group(2)!.trim();
      if (command.group(1) == 'queue') {
        _enqueue(argument);
      } else {
        await _steer(argument);
      }
      return;
    }
    // Any other command waits for the turn to end.
    if (!literal && text.startsWith('/')) return;
    switch (value.busyMode) {
      case BusyMode.queue:
        _enqueue(text);
      case BusyMode.steer:
        await _steer(text);
      case BusyMode.interrupt:
        await _interruptWith(text);
    }
  }

  void _enqueue(String text) {
    _update(value.withQueued('queued-${_queueSerial++}', text));
    onToast?.call('Queued for after this reply');
  }

  /// True between stopping a turn to send over it and that turn's last event.
  bool _replacingTurn = false;

  /// Interrupt mode: the message goes first, so it is never lost, and the
  /// reply is stopped if Hermes held it.
  Future<void> _interruptWith(String text) async {
    final runtimeId = _runtimeId;
    if (runtimeId == null) return;
    final result = await _backend.submit(runtimeId, text);
    if (_disposed) return;
    switch (result) {
      case Ok(value: SubmitOutcome.redirected):
        _update(value.withRedirect(text));
        onToast?.call('Redirected');
      case Ok(value: SubmitOutcome.steered):
        _update(value.withSteer(text));
        onToast?.call('Steered');
      case Ok(value: SubmitOutcome.queued):
        // Hermes 1.0 queues every mid-reply send; stopping the turn runs it
        // now. That turn's "Stopped." arrives afterwards and is not news.
        _replacingTurn = true;
        final stopped = await _backend.interrupt(runtimeId);
        if (_disposed) return;
        if (stopped.isOk) {
          _update(value.withRedirect(text));
          onToast?.call('Redirected');
        } else {
          _replacingTurn = false;
          onToast?.call('Queued for after this reply');
        }
      case Ok():
        // The turn had already ended: this started a new one.
        _update(value.withUserTurn(text));
      case Err(:final failure):
        if (failure.rpcError?.code == 4009) {
          await _steer(text);
        } else {
          onSteerReturned?.call(IrisActionEnvelope.strip(text));
          onToast?.call('Could not send: ${describe(failure)}');
        }
    }
  }

  /// The tray's controls.
  void removeQueued(String id) => _update(value.withoutQueued(id));

  void clearQueue() =>
      _update(value.copyWith(queue: const [], queuePaused: false));

  /// Resumes a tray a failed or stopped turn paused: the next message goes
  /// now, or, if the person has started another turn since, when it ends.
  Future<void> sendNextQueued() async {
    _update(value.copyWith(queuePaused: false));
    await _drain();
  }

  /// Sends the oldest queued message as a new turn. Never while a turn
  /// runs: Hermes would apply its busy policy and could cut that turn off.
  /// The turn is marked running at once, so a second "turn ended" can never
  /// send a second message before this one has finished. A message that
  /// fails to go pauses the tray, as a failed turn does.
  Future<void> _drain() async {
    if (_draining ||
        value.running ||
        value.queue.isEmpty ||
        value.queuePaused) {
      return;
    }
    final runtimeId = _runtimeId;
    if (runtimeId == null) return;
    _draining = true;
    final next = value.queue.first;
    _update(
      value.withoutQueued(next.id).withUserTurn(next.text, fromQueue: true),
    );
    final sent = await _submit(runtimeId, next.text);
    _draining = false;
    if (!sent && !_disposed && value.queue.isNotEmpty) {
      _update(value.copyWith(queuePaused: true));
    }
  }

  void _turnEnded({required bool failedOrStopped}) {
    if (value.queue.isEmpty) return;
    if (failedOrStopped) {
      _update(value.copyWith(queuePaused: true));
    } else {
      unawaited(_drain());
    }
  }

  Future<void> _steer(String text) async {
    final runtimeId = _runtimeId;
    if (runtimeId == null) return;
    final result = await _backend.steer(runtimeId, text);
    if (_disposed) return;
    switch (result) {
      case Ok(value: SteerOutcome.accepted):
        _update(value.withSteer(text));
        onToast?.call('Steered');
      case Ok() when !value.running:
        // The turn ended while the steer was on its way: it becomes a prompt.
        _update(value.withUserTurn(text));
        await _submit(runtimeId, text);
      case Ok():
        onSteerReturned?.call(IrisActionEnvelope.strip(text));
        _update(
          value.withNotice(
            "Hermes couldn't take that mid-turn — send it when the turn ends.",
          ),
        );
      case Err(:final failure):
        onSteerReturned?.call(IrisActionEnvelope.strip(text));
        _update(value.withNotice('Could not steer: ${describe(failure)}'));
    }
  }

  /// Asks Hermes to run the failed turn again. Hermes replaces the failed
  /// exchange itself, so once the new turn settles the newest page is read
  /// again, and the transcript shows what Hermes now holds rather than the
  /// failure and the retry side by side.
  Future<void> retry() async {
    final runtimeId = _runtimeId;
    if (runtimeId == null || value.running || value.retrying) return;
    _update(
      value.copyWith(
        retrying: true,
        attempt: value.attempt + 1,
        turn: TurnPhase.thinking,
      ),
    );
    await _slash(runtimeId, '/retry', depth: 0);
    if (_disposed) return;
    if (value.running) {
      _reloadWhenIdle = true;
    } else {
      await _reloadNewest();
    }
  }

  Future<void> _reloadNewest() async {
    _reloadWhenIdle = false;
    final storedId = _storedId;
    if (storedId == null) return;
    final page = await _backend.history(storedId);
    if (_disposed) return;
    _update(switch (page) {
      Ok(value: final newest) => _withWaiting(
        value.withNewestPage(newest.items, newest.earlier),
      ),
      Err() => value.copyWith(retrying: false),
    });
  }

  /// Answers a sudo, secret, unlock or code prompt; an empty [answer] skips
  /// it. The card goes at once and a settled line takes its place, naming
  /// what was asked and never what was typed. The answer goes straight to
  /// the backend and is kept nowhere.
  Future<void> answerInput(InputRequest request, String answer) async {
    _update(value.withoutInput(request));
    final result = await _backend.answerInput(request, answer);
    if (_disposed) return;
    switch (result) {
      case Ok():
        _update(
          value.withPromptRecord(
            records.recordForInput(
              request,
              answer.isEmpty ? PromptOutcome.skipped : PromptOutcome.answered,
              clock(),
              id: 'prompt-${value.items.length}',
            ),
          ),
        );
      case Err(:final failure):
        _update(
          value
              .withInput(request)
              .withError('Could not send that: ${describe(failure)}'),
        );
    }
  }

  /// Saves a login the agent asked to save. Both values go straight into
  /// the reply and are kept nowhere.
  Future<void> answerLogin(
    LoginRequest request, {
    required String identifier,
    required String password,
  }) async {
    _update(value.withoutLogin(request));
    final result = await _backend.answerLogin(
      request,
      identifier: identifier,
      password: password,
    );
    if (_disposed) return;
    switch (result) {
      case Ok():
        _update(
          value.withPromptRecord(
            records.recordForLogin(
              request,
              identifier.isEmpty && password.isEmpty
                  ? PromptOutcome.skipped
                  : PromptOutcome.answered,
              clock(),
              id: 'prompt-${value.items.length}',
            ),
          ),
        );
      case Err(:final failure):
        _update(
          value
              .withLogin(request)
              .withError('Could not send that: ${describe(failure)}'),
        );
    }
  }

  Future<void> skipLogin(LoginRequest request) =>
      answerLogin(request, identifier: '', password: '');

  /// Approves or skips one target of an open card. The card stays: Hermes
  /// reports the new state in a `connection.update`. Credentials in
  /// [answer] go straight to the wire and are kept nowhere.
  Future<void> answerConnectionTarget(
    ConnectionRequest request,
    TargetAnswer answer,
  ) async {
    final result = await _backend.answerConnection(request, [answer]);
    if (_disposed) return;
    if (result case Err(:final failure)) {
      onToast?.call('Could not send that: ${describe(failure)}');
    }
  }

  /// Continue: settles the card, counting every target still open as
  /// skipped. The card closes when Hermes says so; if it does not, it
  /// closes here once the answer was accepted.
  Future<void> settleConnection(ConnectionRequest request) async {
    // The card shown may be older than the state: settle what is open now.
    final current =
        value.connections.where((c) => c.opId == request.opId).firstOrNull ??
        request;
    final open = [
      for (final target in current.targets)
        if (!target.state.resolved) TargetAnswer.skipped(target.name),
    ];
    final result = await _backend.answerConnection(current, open, settle: true);
    if (_disposed) return;
    switch (result) {
      case Ok():
        _update(value.withoutConnection(request.opId));
      case Err(:final failure):
        onToast?.call('Could not send that: ${describe(failure)}');
    }
  }

  /// Opens a target's sign-in page in the browser. Hermes then reports
  /// progress on its own.
  Future<void> openSignIn(ConnectionTarget target) async {
    final url = target.connectUrl;
    if (url == null) return;
    await openLink(url);
  }

  /// The card's deadline passed. It leaves an expired line, as a withdrawn
  /// prompt does.
  void expireConnection(String opId) {
    if (!value.connections.any((c) => c.opId == opId)) return;
    final at = clock();
    _update(
      value
          .withoutConnection(opId)
          .withPromptRecord(
            PromptRecord(
              id: 'prompt-${value.items.length}',
              title: 'Connection setup',
              detail: 'expired ${records.clock(at)} · Hermes stopped waiting',
              outcome: PromptOutcome.expired,
            ),
          ),
    );
  }

  /// Runs a slash command and does what it asks: show output, send a prompt,
  /// fill the composer, or follow an alias — at most three deep, so an alias
  /// loop cannot spin forever.
  Future<void> _slash(
    String runtimeId,
    String command, {
    required int depth,
  }) async {
    final result = await _backend.runSlash(runtimeId, command);
    if (_disposed) return;
    switch (result) {
      case Err(:final failure):
        _update(value.withError(describe(failure)));
      case Ok(value: final outcome):
        switch (outcome.kind) {
          case SlashKind.exec:
            final output = outcome.text.trim();
            _update(
              value.withNotice(output.isEmpty ? 'Done.' : output).settled(),
            );
          case SlashKind.send:
            final prompt = outcome.text.trim();
            if (prompt.isEmpty) {
              _update(value.settled());
            } else {
              _update(value.withUserTurn(prompt));
              await _submit(runtimeId, prompt);
            }
          case SlashKind.prefill:
            _update(value.withNotice(outcome.notice).settled());
            if (outcome.text.isNotEmpty) onPrefill?.call(outcome.text);
          case SlashKind.alias:
            final target = outcome.target.trim();
            if (target.isEmpty || depth >= 3) {
              final output = outcome.text.trim();
              _update(
                value
                    .withNotice(
                      output.isEmpty ? 'That command points nowhere.' : output,
                    )
                    .settled(),
              );
              return;
            }
            final space = command.indexOf(' ');
            final arguments = space < 0 ? '' : command.substring(space);
            final next = target.startsWith('/') ? target : '/$target';
            await _slash(runtimeId, '$next$arguments', depth: depth + 1);
        }
    }
  }

  /// Sets how hard the model thinks, for this conversation. Shown at once;
  /// a refusal brings the previous value back and says why. False when
  /// Hermes did not take it.
  Future<bool> setEffort(ReasoningEffort effort) async {
    final runtimeId = _runtimeId;
    if (runtimeId == null) return false;
    final before = value.effort;
    _update(value.copyWith(effort: effort));
    final result = await _backend.setReasoning(runtimeId, effort);
    if (_disposed) return false;
    if (result case Err(:final failure)) {
      if (before != null) _update(value.copyWith(effort: before));
      onToast?.call(_changeFailed(failure));
      return false;
    }
    return true;
  }

  /// Turns fast mode on or off for this conversation, as [setEffort] does.
  Future<bool> setFast({required bool fast}) async {
    final runtimeId = _runtimeId;
    if (runtimeId == null) return false;
    final before = value.fast;
    _update(value.copyWith(fast: fast));
    final result = await _backend.setFast(runtimeId, fast: fast);
    if (_disposed) return false;
    if (result case Err(:final failure)) {
      if (before != null) _update(value.copyWith(fast: before));
      onToast?.call(_changeFailed(failure));
      return false;
    }
    return true;
  }

  static String _changeFailed(IrisFailure failure) =>
      (failure.rpcError?.isMethodNotFound ?? false)
      ? "This server can't change that."
      : 'Could not change that: ${describe(failure)}';

  /// Stops the running turn.
  Future<void> stop() async {
    final runtimeId = _runtimeId;
    if (runtimeId == null || !value.running) return;
    final result = await _backend.interrupt(runtimeId);
    if (result case Err(:final failure)) {
      _update(value.withError(describe(failure)));
    }
  }

  /// What this conversation can switch to.
  Future<Result<ModelOptions>> modelOptions() =>
      _backend.modelOptions(runtimeId: _runtimeId);

  /// Switches this conversation's model. A switch Hermes wants confirmed
  /// changes nothing and comes back with `confirmRequired`, for the screen to
  /// ask and call again with [confirmed].
  Future<Result<ModelSwitch>> switchModel(
    String model,
    String provider, {
    required bool confirmed,
  }) async {
    final runtimeId = _runtimeId;
    if (runtimeId == null) {
      // No session yet: remember the pick and apply it when the first send
      // creates one.
      _pendingModel = (model, provider);
      _update(value.copyWith(model: model, provider: provider));
      return Ok(ModelSwitch(model: model));
    }
    final result = await _backend.switchModel(
      runtimeId,
      model: model,
      provider: provider,
      confirmed: confirmed,
    );
    switch (result) {
      case Err(:final failure):
        _update(
          value.withNotice('Could not switch the model: ${describe(failure)}'),
        );
      case Ok(value: final change) when !change.confirmRequired:
        _update(
          value
              .copyWith(model: change.model, provider: provider)
              .withNotice(
                change.deferred
                    ? 'Switches to ${change.model} when this turn ends.'
                    : 'Now using ${change.model}.',
              ),
        );
      case Ok():
        break;
    }
    return result;
  }

  /// Answers [request] with [choice]. The card goes at once and comes back if
  /// the answer could not be sent, so the agent is never left waiting on a
  /// card nobody can see.
  Future<void> approve(ApprovalRequest request, String choice) async {
    _update(value.withoutApproval(request));
    final result = await _backend.answerApproval(request, choice);
    if (result case Err(:final failure)) {
      _update(
        value
            .withApproval(request)
            .withError('Could not send the answer: ${describe(failure)}'),
      );
    }
  }

  /// Applies what a tap on a notification asked, once the chat is open: the Approve once or Deny button answers the
  /// approval that is waiting here, and the transcript says what happened. A tap without a button, or on anything but
  /// an approval, does nothing more than open the chat.
  ///
  /// The notification may be old. Iris asks the gateway what is waiting now and never answers what is not there.
  Future<void> applyPushAction(PushTap tap) async {
    final choice = tap.action;
    if (choice == null || tap.kind != 'approval') return;
    if (!await ensureLive()) return;
    final runtimeId = _runtimeId;
    if (runtimeId == null || _disposed) return;
    final waiting = await _backend.pendingApprovals(runtimeId);
    if (_disposed) return;
    switch (waiting) {
      case Err(:final failure):
        _update(value.withError(describe(failure)));
      case Ok(value: final pending):
        final request = _pickApproval(pending, tap.command);
        if (request == null) {
          // Never answer an approval the person did not see: show what is waiting and let them choose here.
          var next = value;
          for (final waiting in pending) {
            next = next.withApproval(waiting);
          }
          _update(
            next.withNotice(
              pending.length > 1 && tap.command == null
                  ? 'More than one approval is waiting. Choose one here.'
                  : 'That approval is no longer waiting.',
            ),
          );
          return;
        }
        final result = await _backend.resolveApproval(request, choice);
        if (_disposed) return;
        switch (result) {
          case Err(:final failure):
            _update(
              value.withError(
                'Could not send the answer: ${describe(failure)}',
              ),
            );
          case Ok(value: final resolved):
            _update(
              value
                  .withoutApproval(request)
                  .withNotice(
                    !resolved
                        ? 'That approval was already answered.'
                        : choice == 'once'
                        ? 'Approved once.'
                        : 'Denied.',
                  ),
            );
        }
    }
  }

  /// The waiting approval a notification meant, or null when that is not certain. With the command shown (the
  /// notification may have cut it short), only an approval with that command. With none shown (the person chose
  /// "only my text"), only when exactly one is waiting.
  static ApprovalRequest? _pickApproval(
    List<ApprovalRequest> pending,
    String? shown,
  ) {
    final wanted = shown?.replaceAll('…', '').trim();
    if (wanted == null || wanted.isEmpty) {
      return pending.length == 1 ? pending.single : null;
    }
    for (final request in pending) {
      if (request.command == wanted || request.command.startsWith(wanted)) {
        return request;
      }
    }
    return null;
  }

  /// Answers one [question] of [request].
  Future<void> answer(
    ClarifyRequest request,
    ClarifyQuestion question,
    String answer,
  ) async {
    final text = answer.trim();
    if (text.isEmpty) return;
    _update(value.withoutQuestion(request, question));
    final result = await _backend.answerClarify(request, question, text);
    if (result case Err(:final failure)) {
      _update(
        value
            .withQuestion(request)
            .withError('Could not send the answer: ${describe(failure)}'),
      );
    }
  }

  // --- Offline -------------------------------------------------------------

  /// The id this chat is queued under: its stored id, or a new chat's local
  /// one.
  String? get _queueChatId => _storedId ?? _localChatId;

  /// The link is back: read what was said, attach, then send what waited.
  Future<void> _comeBack() async {
    await _reattach();
    if (_disposed) return;
    await _outbox?.flush();
  }

  /// Keeps [text] on the phone until the server is back, shown as waiting.
  Future<void> _queue(String text, List<Attachment> attachments) async {
    final outbox = _outbox!;
    final chatId = _queueChatId;
    final item = await outbox.queueSend(
      _profile,
      chatId,
      text,
      attachments: attachments,
    );
    if (chatId == null) _localChatId = item.sessionId;
    _mine.add(item.id);
    _waiting = [..._waiting, item];
    _update(_withWaiting(value));
  }

  /// Takes a waiting message back before it is sent.
  Future<void> cancelWaiting(int outboxId) async {
    _mine.remove(outboxId);
    _waiting = [
      for (final item in _waiting)
        if (item.id != outboxId) item,
    ];
    _update(
      value.copyWith(
        items: [
          for (final item in value.items)
            if (!(item is UserTurn && item.outboxId == outboxId)) item,
        ],
      ),
    );
    await _outbox?.cancel(outboxId);
  }

  List<QueuedSend> _ofThisChat(List<OutboxItem> items) {
    final chatId = _queueChatId;
    return [
      for (final item in items)
        if (item is QueuedSend &&
            (_mine.contains(item.id) ||
                (chatId != null && item.sessionId == chatId)))
          item,
    ];
  }

  /// [state] with this chat's waiting messages at the end, as the person
  /// left them.
  ChatState _withWaiting(ChatState state) {
    final shown = {
      for (final item in state.items)
        if (item is UserTurn && item.outboxId != null) item.outboxId,
    };
    final missing = [
      for (final item in _waiting)
        if (!shown.contains(item.id)) item,
    ];
    if (missing.isEmpty) return state;
    return state.copyWith(
      items: [
        ...state.items,
        for (final item in missing)
          UserTurn(
            id: 'outbox-${item.id}',
            text: IrisActionEnvelope.strip(item.text),
            attachments: [for (final file in item.attachments) file.name],
            sendState: item.attempts > 0
                ? SendState.retrying
                : SendState.waiting,
            outboxId: item.id,
          ),
      ],
    );
  }

  /// The queue changed: a message that left it was sent (a refusal is said
  /// separately), one that failed to reach the server is retrying.
  void _onQueue(List<OutboxItem> items) {
    final waiting = _ofThisChat(items);
    _mine.addAll(waiting.map((item) => item.id));
    _waiting = waiting;
    final byId = {for (final item in waiting) item.id: item};
    var sent = false;
    final next = [
      for (final item in value.items)
        if (item is UserTurn &&
            item.outboxId != null &&
            item.sendState != SendState.sent)
          switch (byId[item.outboxId]) {
            null => () {
              sent = true;
              return item.copyWith(sendState: SendState.sent);
            }(),
            final queued => item.copyWith(
              sendState: queued.attempts > 0
                  ? SendState.retrying
                  : SendState.waiting,
            ),
          }
        else
          item,
    ];
    // Once the reply to what was sent has finished, read the chat as Hermes
    // holds it.
    if (sent) _reloadWhenIdle = true;
    _update(value.copyWith(items: next));
  }

  /// A new chat started offline now exists on the server: follow it there.
  void _onCreated(({String localId, String storedId}) made) {
    if (made.localId != _localChatId) return;
    _localChatId = null;
    _storedId = made.storedId;
    unawaited(_reattach());
  }

  /// The server refused a waiting message: it goes, and the reason shows.
  void _onOutboxNotice(OutboxNotice notice) {
    final ours =
        (notice.itemId != null && _mine.contains(notice.itemId)) ||
        (notice.sessionId != null && notice.sessionId == _queueChatId);
    if (!ours) return;
    _mine.remove(notice.itemId);
    _update(
      value
          .copyWith(
            items: [
              for (final item in value.items)
                if (!(item is UserTurn &&
                    item.outboxId != null &&
                    item.outboxId == notice.itemId))
                  item,
            ],
          )
          .withError(notice.text),
    );
  }

  /// What to say about [failure] in the transcript.
  static String describe(IrisFailure failure) => switch (failure.kind) {
    FailureKind.offline =>
      'Not connected to your agent. Iris reconnects on its own; try again in '
          'a moment.',
    FailureKind.timeout => 'Your agent did not answer in time.',
    _ => failure.message ?? 'Something went wrong (${failure.kind.name}).',
  };

  /// Creates the conversation behind a new chat. Null if that failed, after
  /// saying why in the transcript.
  Future<String?> _create() async {
    switch (await _backend.create()) {
      case Err(:final failure):
        _update(value.withError(describe(failure)));
        return null;
      case Ok(value: final created):
        _storedId = created.storedId;
        _runtimeId = created.runtimeId;
        await _applyPendingModel(created.runtimeId);
        return created.runtimeId;
    }
  }

  (String, String)? _pendingModel;

  /// Applies the model picked before this chat existed. A guarded model can't
  /// be confirmed after the fact, so that one falls back with a note.
  Future<void> _applyPendingModel(String runtimeId) async {
    final pending = _pendingModel;
    if (pending == null) return;
    _pendingModel = null;
    final (model, provider) = pending;
    final result = await _backend.switchModel(
      runtimeId,
      model: model,
      provider: provider,
      confirmed: false,
    );
    if (_disposed) return;
    switch (result) {
      case Err(:final failure):
        _update(
          value.withNotice('Could not switch the model: ${describe(failure)}'),
        );
      case Ok(value: final change) when change.confirmRequired:
        _update(
          value.withNotice('$model needs confirming. Pick it again to switch.'),
        );
      case Ok():
        break;
    }
  }

  void _onEvent(ChatEvent event) {
    final id = event.sessionId;
    if (id.isEmpty || (id != _runtimeId && id != _storedId)) return;
    if (event is MessageStarted) _replacingTurn = false;
    if (event is TurnInterrupted && _replacingTurn) {
      _replacingTurn = false;
      return;
    }
    final withdrawn = event is RequestWithdrawn ? event : null;
    final inputBefore = withdrawn == null
        ? null
        : value.inputs
              .where((i) => i.requestId == withdrawn.requestId)
              .firstOrNull;
    final loginBefore = withdrawn == null
        ? null
        : value.logins
              .where((l) => l.requestId == withdrawn.requestId)
              .firstOrNull;
    final wasRunning = value.running;
    _offlineWatch?.eventSeen();
    _update(value.apply(event));
    if (inputBefore != null) {
      _update(
        value.withPromptRecord(
          records.recordForInput(
            inputBefore,
            PromptOutcome.expired,
            clock(),
            id: 'prompt-${value.items.length}',
          ),
        ),
      );
    } else if (loginBefore != null) {
      _update(
        value.withPromptRecord(
          records.recordForLogin(
            loginBefore,
            PromptOutcome.expired,
            clock(),
            id: 'prompt-${value.items.length}',
          ),
        ),
      );
    }
    if (_reloadWhenIdle && !value.running) unawaited(_reloadNewest());
    if (wasRunning && !value.running) {
      _turnEnded(
        failedOrStopped: event is TurnFailed || event is TurnInterrupted,
      );
    }
  }

  void _update(ChatState next) {
    if (_disposed) return;
    final was = value.running;
    value = next;
    // A reply is watched for the whole time it runs, however it started.
    if (!was && next.running) _turnBegan();
    if (was && !next.running) _offlineWatch?.turnEnded();
  }

  void _turnBegan() {
    final watch = _offlineWatch;
    final offline = _offlineOf(_backend);
    final storedId = _storedId;
    if (watch == null) return;
    _turnPrompt = value.items.whereType<UserTurn>().lastOrNull?.text;
    _rowsAtTurnStart = offline != null && storedId != null
        ? offline.savedRows(storedId)
        : null;
    watch.turnStarted();
  }

  /// The server went away mid-reply: a lasting Server Offline line here and
  /// in the saved history, and the reply stops waiting.
  Future<void> _markOffline() async {
    final at = clock();
    final id = 'offline-${at.millisecondsSinceEpoch}';
    _update(
      value.settled().copyWith(
        items: [
          ...value.settled().items,
          OfflineMarker(id: id, at: at),
        ],
      ),
    );
    final offline = _offlineOf(_backend);
    final storedId = _storedId;
    if (offline == null || storedId == null) return;
    final rows = await (_rowsAtTurnStart ?? offline.savedRows(storedId));
    await offline.addMarker(
      storedId,
      id: id,
      at: at,
      rowsBeforeTurn: rows,
      prompt: _turnPrompt,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_subscription?.cancel());
    unawaited(_reconnects?.cancel());
    unawaited(_linkWatch?.cancel());
    unawaited(_queueWatch?.cancel());
    unawaited(_createdWatch?.cancel());
    unawaited(_noticeWatch?.cancel());
    _offlineWatch?.dispose();
    if (value.running) _runningTurns.value--;
    super.dispose();
  }
}
