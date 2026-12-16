/// Conversations on one dashboard: listing, reading, sending, answering.
///
/// [ChatBackend] is the seam the chat screen depends on, so the screen is
/// tested against a scripted fake. [DashboardChat] is the real one: the live
/// socket for anything live, and REST for stored history and lists — the split
/// Hermes Desktop and Conduit both use, because a long transcript sent over the
/// socket would hold up every event queued behind it.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../../core/failure.dart';
import '../../core/json.dart';
import '../../core/result.dart';
import '../genui/genui_api.dart';
import '../genui/genui_controller.dart';
import '../genui/genui_models.dart';
import '../offline/history_sync.dart';
import '../offline/sync_engine.dart';
import '../push/push_controller.dart';
import '../rpc/dashboard_session.dart';
import '../rpc/rpc_frame.dart';
import 'attachment.dart';
import 'catalog_parser.dart';
import 'chat_event.dart';
import 'chat_models.dart';
import 'connection_models.dart';
import 'history_parser.dart';
import 'search_merge.dart';
import 'usage_parser.dart';

/// Where a page of stored history starts, in the server's own terms.
final class HistoryCursor {
  const HistoryCursor({required this.offset, required this.fromNewest});

  /// Rows to skip.
  final int offset;

  /// Whether [offset] counts back from the newest row (a dashboard that
  /// honours `order=latest`) or forward from the oldest (Hermes 0.18.2).
  final bool fromNewest;
}

/// One page of stored history.
final class HistoryPage {
  const HistoryPage({required this.items, this.earlier});

  /// Oldest first.
  final List<TranscriptItem> items;

  /// Where the page before this one starts; null at the beginning.
  final HistoryCursor? earlier;
}

/// A conversation Iris just created.
final class NewConversation {
  const NewConversation({required this.runtimeId, required this.storedId});

  /// What live calls and events use.
  final String runtimeId;

  /// What history and the conversation list use.
  final String storedId;
}

/// A stored conversation, attached to the live socket.
final class ResumedConversation {
  const ResumedConversation({
    required this.runtimeId,
    this.running = false,
    this.pending = const [],
    this.model,
    this.provider,
    this.context,
  });

  final String runtimeId;

  /// A turn was already in progress — started elsewhere, or before a
  /// reconnect.
  final bool running;

  /// Approvals and questions still waiting for an answer.
  final List<ChatEvent> pending;

  /// The model the conversation runs on, when the gateway says.
  final String? model;
  final String? provider;

  /// How full the context window is, when the gateway says. A lazy, idle
  /// session never does.
  final ContextUsage? context;
}

abstract interface class ChatBackend {
  /// Events and decisions for every live conversation; callers keep the ones
  /// for their own session.
  Stream<ChatEvent> get events;

  /// Fires each time the live link comes back after a drop. A runtime
  /// session belongs to the socket that created or resumed it, so an open
  /// conversation has to resume again or its events go nowhere.
  Stream<void> get reconnected;

  /// True when the live link comes up, false when it drops; changes only.
  Stream<bool> get liveChanges;

  /// A page of this profile's conversations, newest first, from [offset].
  Future<Result<ConversationPage>> conversations(int offset);

  /// Every agent profile on the dashboard.
  Future<Result<List<AgentProfile>>> profiles();

  /// The newest page of [storedId]'s transcript, or the page before
  /// [before].
  Future<Result<HistoryPage>> history(String storedId, {HistoryCursor? before});

  Future<Result<ResumedConversation>> resume(String storedId);

  Future<Result<NewConversation>> create();

  /// Sends [text] as a turn, or, on a busy session, as Hermes's busy policy
  /// decides. [queued] forces "run after the current reply".
  ///
  /// [voice] marks a turn spoken in a call.
  Future<Result<SubmitOutcome>> submit(
    String runtimeId,
    String text, {
    bool queued = false,
    VoiceSubmit? voice,
  });

  /// Deletes [storedId] for good. Hermes refuses while it is live.
  Future<Result<void>> delete(String storedId);

  /// Removes the last user turn and everything after it. Returns how many
  /// messages went.
  Future<Result<int>> undo(String runtimeId);

  /// Copies all of [storedId] into a new conversation.
  Future<Result<NewConversation>> branchWhole(String storedId);

  /// A new conversation seeded with [prefix] (the visible user and assistant
  /// text up to a chosen reply), linked to [storedId] as its parent.
  Future<Result<NewConversation>> branchFrom(
    String storedId,
    List<SeedMessage> prefix, {
    required String title,
  });

  /// Summarises older turns in the live session.
  Future<Result<void>> compress(String runtimeId);

  /// What Hermes does with a message sent mid-reply, for this profile.
  Future<Result<BusyMode>> busyMode();
  Future<Result<void>> setBusyMode(BusyMode mode);

  Future<Result<void>> setReasoning(String runtimeId, ReasoningEffort effort);
  Future<Result<void>> setFast(String runtimeId, {required bool fast});

  /// Answers a save-login prompt. Both values go straight into the reply
  /// frame and are kept nowhere.
  Future<Result<void>> answerLogin(
    LoginRequest request, {
    required String identifier,
    required String password,
  });

  /// Answers [targets] of an open connection card; [settle] also closes it.
  Future<Result<void>> answerConnection(
    ConnectionRequest request,
    List<TargetAnswer> targets, {
    bool settle = false,
  });

  /// The runtime sessions live on the gateway right now.
  Future<Result<List<LiveStatus>>> activeSessions();

  /// Stages [file] in the runtime session. Returns the `@file:` reference
  /// the prompt must carry, or null for an image Hermes took as an image.
  Future<Result<String?>> attach(String runtimeId, Attachment file);

  Future<Result<void>> interrupt(String runtimeId);

  Future<Result<void>> answerApproval(ApprovalRequest request, String choice);

  /// The approvals waiting in the live session [runtimeId], oldest first. A reconnect does not re-send the ask, so
  /// this is how Iris finds what a notification was about.
  Future<Result<List<ApprovalRequest>>> pendingApprovals(String runtimeId);

  /// Like [answerApproval], but says whether the gateway still had the ask waiting: false when it was answered
  /// somewhere else first.
  Future<Result<bool>> resolveApproval(ApprovalRequest request, String choice);

  Future<Result<void>> answerClarify(
    ClarifyRequest request,
    ClarifyQuestion question,
    String answer,
  );

  /// The models the live session — or, without one, the profile — can use.
  Future<Result<ModelOptions>> modelOptions({String? runtimeId});

  /// Switches the live session's model. A switch Hermes wants confirmed
  /// changes nothing and says so; call again with [confirmed] once the
  /// person agrees.
  Future<Result<ModelSwitch>> switchModel(
    String runtimeId, {
    required String model,
    required String provider,
    required bool confirmed,
  });

  /// Every slash command the gateway knows.
  Future<Result<List<SlashCommand>>> commands();

  /// Runs [command] (with or without its leading slash) in the live session.
  Future<Result<SlashOutcome>> runSlash(String runtimeId, String command);

  /// Steers the running turn with [text], without interrupting it.
  Future<Result<SteerOutcome>> steer(String runtimeId, String text);

  /// Answers a sudo or secret prompt. An empty [value] skips it.
  Future<Result<void>> answerInput(InputRequest request, String value);

  Future<Result<void>> rename(String storedId, String title);

  Future<Result<void>> setArchived(String storedId, {required bool archived});

  /// A page of this profile's archived conversations, newest first.
  Future<Result<ConversationPage>> archivedConversations(int offset);

  /// One conversation's row, for a pin that is not in the loaded pages.
  Future<Result<ConversationSummary>> conversation(String storedId);

  /// This profile's conversations matching [query], one hit per conversation.
  Future<Result<List<SearchHit>>> search(String query);

  /// A search across [profiles], hits labelled by profile and merged. Fails
  /// only when every profile's search fails.
  Future<Result<List<SearchHit>>> searchAcross(
    String query,
    List<String> profiles,
  );

  /// What was said in [wav] (16 kHz mono WAV), by Hermes' speech-to-text.
  /// Empty when it heard nothing worth sending.
  Future<Result<String>> transcribe(Uint8List wav);
}

/// Optional dashboard capability for images referenced by `MEDIA:<path>`.
// A type, not a function: callers ask a backend whether it has the capability.
// ignore: one_member_abstracts
abstract interface class MediaImageBackend {
  Future<Uint8List?> loadMediaImage(String path);
}

/// Optional capability: the displays the hermes-iris plugin stored for a conversation.
abstract interface class SurfaceBackend {
  /// What the hermes-iris plugin on this server reports: its version, and the library it draws with.
  Future<Result<GenUiCapabilities>> genUiCapabilities();

  /// The display [surfaceId] of the stored conversation [storedSessionId], with its program. The plugin addresses
  /// conversations by their stored id, never the live one.
  Future<Result<UiSurface>> surface(String storedSessionId, String surfaceId);
}

final class DashboardChat
    implements
        ChatBackend,
        MediaImageBackend,
        SurfaceBackend,
        HistoryRowsSource,
        SyncSource {
  DashboardChat(
    this._session, {
    this.profile = 'default',
    GenUiController? genUi,
    PushController? push,
  }) : _genUi = genUi,
       _push = push,
       _live = _session.state.phase == LinkPhase.live,
       _everLive = _session.state.phase == LinkPhase.live {
    _linkSubscription = _session.states.listen(_onLink);
    _eventSubscription = _session.events.listen((event) {
      _noteTurn(event.sessionId, event.raw['execution_generation']);
      if (ChatEvent.fromEvent(event) case final parsed?) _events.add(parsed);
      if (ChatEvent.contextFromEvent(event) case final context?) {
        _events.add(context);
      }
      if (ChatEvent.infoFromEvent(event) case final info?) _events.add(info);
    });
    _requestSubscription = _session.serverRequests.listen((request) {
      if (ChatEvent.fromServerRequest(request) case final parsed?) {
        _events.add(parsed);
      }
    });
  }

  /// Rows per history page, as Hermes Desktop asks for.
  static const historyPage = 120;

  /// Conversations per list page.
  static const conversationPage = 50;

  /// Conversations a search returns.
  static const searchLimit = 30;

  /// Long enough for a busy gateway to accept a turn. The reply itself
  /// streams as events, not as this call's result.
  static const submitTimeout = Duration(seconds: 180);

  /// The agent profile this backend reads and writes.
  final String profile;

  final DashboardSession _session;

  /// Turns generated displays on for each conversation this backend attaches to; null leaves them off.
  final GenUiController? _genUi;

  /// Tells the server which chat the person just sent to, so its next finished turn can notify; null leaves it out.
  final PushController? _push;

  /// The stored id of each live conversation, by its runtime id: a send names the runtime one, the server's push
  /// hooks only know the stored one.
  final _storedByRuntime = <String, String>{};

  /// The running turn's number per chat, from its events and from a resume.
  /// Stop and steer must name it.
  final _turns = <String, int>{};

  void _noteTurn(String? sessionId, Json generation) {
    if ((sessionId, generation.intOrNull) case (final String id, final int n)) {
      _turns[id] = n;
    }
  }

  /// What a call about the running turn of [runtimeId] names.
  Map<String, Object?> _turn(String runtimeId) => _scoped({
    'session_id': runtimeId,
    'execution_generation': ?_turns[runtimeId],
  });

  /// The stored id of the chat attached or created under [runtimeId], once
  /// this connection has done so.
  String? storedIdOf(String runtimeId) => _storedByRuntime[runtimeId];

  @override
  Future<Uint8List?> loadMediaImage(String path) async {
    final response = await _session.connection.client.get(
      '/api/media',
      query: {'path': path},
    );
    final dataUrl = response.valueOrNull?['data_url'].stringOrNull;
    if (dataUrl == null ||
        !RegExp(
          '^data:image/(?:png|jpeg|gif|webp);base64,',
          caseSensitive: false,
        ).hasMatch(dataUrl)) {
      return null;
    }
    try {
      return base64Decode(dataUrl.substring(dataUrl.indexOf(',') + 1));
    } on FormatException {
      return null;
    }
  }

  @override
  Future<Result<GenUiCapabilities>> genUiCapabilities() => DashboardGenUiApi(
    _session.connection.client,
    profile: profile,
  ).capabilities();

  @override
  Future<Result<UiSurface>> surface(String storedSessionId, String surfaceId) =>
      DashboardGenUiApi(
        _session.connection.client,
        profile: profile,
      ).surface(storedSessionId, surfaceId);

  final _events = StreamController<ChatEvent>.broadcast();
  late final StreamSubscription<RpcEvent> _eventSubscription;
  late final StreamSubscription<RpcServerRequest> _requestSubscription;
  late final StreamSubscription<LinkState> _linkSubscription;
  final _reconnected = StreamController<void>.broadcast();
  final _liveChanges = StreamController<bool>.broadcast();
  bool _live;
  bool _everLive;

  @override
  Stream<ChatEvent> get events => _events.stream;

  @override
  Stream<void> get reconnected => _reconnected.stream;

  @override
  Stream<bool> get liveChanges => _liveChanges.stream;

  void _onLink(LinkState state) {
    final live = state.phase == LinkPhase.live;
    if (live != _live && (live || _everLive)) _liveChanges.add(live);
    if (live && !_live && _everLive) _reconnected.add(null);
    if (live) _everLive = true;
    _live = live;
  }

  /// [values] plus this profile, for a route or call that belongs to it. The
  /// default profile is left implicit, as the dashboard expects; a named
  /// profile's sessions answer 404 without it.
  Map<String, Object?> _scoped(Map<String, Object?> values) =>
      profile == 'default' ? values : {...values, 'profile': profile};

  @override
  Future<Result<ConversationPage>> conversations(int offset) =>
      _page(offset, archived: 'exclude');

  @override
  Future<Result<ConversationPage>> archivedConversations(int offset) =>
      _page(offset, archived: 'only');

  Future<Result<ConversationPage>> _page(
    int offset, {
    required String archived,
  }) async => (await _listPage(
    offset,
    archived: archived,
  )).map(CatalogParser.conversationPage);

  /// The same page as the conversation list, unparsed: the sync compares
  /// each row's `message_count` and `last_active`.
  @override
  Future<Result<SessionRows>> sessionRows(
    int offset, {
    required bool archived,
  }) async =>
      (await _listPage(
        offset,
        archived: archived ? 'only' : 'exclude',
        fresh: true,
      )).map((body) {
        final rows = body.isList ? body.list : body['sessions'].list;
        return SessionRows(
          rows,
          body['total'].intOrNull ?? offset + rows.length,
        );
      });

  Future<Result<Json>> _listPage(
    int offset, {
    required String archived,
    bool fresh = false,
  }) => _session.connection.client.get(
    '/api/profiles/sessions',
    fresh: fresh,
    // Always named, even for the default: without it the route merges
    // every profile's conversations.
    query: {
      'profile': profile,
      'limit': conversationPage,
      'offset': offset,
      'min_messages': 1,
      'archived': archived,
      'order': 'recent',
    },
  );

  @override
  Future<Result<List<AgentProfile>>> profiles() async =>
      (await _session.connection.client.get(
        '/api/profiles',
      )).map(CatalogParser.profiles);

  @override
  Future<Result<HistoryPage>> history(
    String storedId, {
    HistoryCursor? before,
  }) async {
    final path = '/api/sessions/${Uri.encodeComponent(storedId)}';
    if (before != null) return _earlier(path, before);
    // Ask for the newest page. A dashboard that honours `order=latest` echoes
    // it and counts offsets back from the newest row. One that does not —
    // Hermes 0.18.2 — counts from the oldest, so its newest page starts at
    // `message_count - historyPage`.
    final first = await _messages(path, offset: 0, limit: historyPage);
    switch (first) {
      case Err(:final failure):
        return Err(failure);
      case Ok(value: final body):
        final rows = body['messages'].list.length;
        if (body['pagination']['order'].stringOrNull == 'latest') {
          return Ok(
            HistoryPage(
              items: HistoryParser.transcript(body),
              earlier: rows < historyPage
                  ? null
                  : const HistoryCursor(offset: historyPage, fromNewest: true),
            ),
          );
        }
        final all = HistoryPage(items: HistoryParser.transcript(body));
        if (rows < historyPage) return Ok(all);
        final row = await _session.connection.client.get(
          path,
          query: _scoped(const {}),
        );
        final count = row.valueOrNull?['message_count'].intOrNull;
        // Without a count the end cannot be found; the oldest page beats
        // nothing.
        if (count == null || count <= historyPage) return Ok(all);
        final start = count - historyPage;
        final tail = await _messages(path, offset: start, limit: historyPage);
        return tail.map(
          (page) => page['messages'].list.isEmpty
              ? all
              : HistoryPage(
                  items: HistoryParser.transcript(page),
                  earlier: HistoryCursor(offset: start, fromNewest: false),
                ),
        );
    }
  }

  Future<Result<HistoryPage>> _earlier(
    String path,
    HistoryCursor before,
  ) async {
    if (before.fromNewest) {
      final page = await _messages(
        path,
        offset: before.offset,
        limit: historyPage,
      );
      return page.map((body) {
        final rows = body['messages'].list.length;
        return HistoryPage(
          items: HistoryParser.transcript(body),
          earlier: rows < historyPage
              ? null
              : HistoryCursor(offset: before.offset + rows, fromNewest: true),
        );
      });
    }
    if (before.offset <= 0) return const Ok(HistoryPage(items: []));
    final start = math.max(0, before.offset - historyPage);
    final page = await _messages(
      path,
      offset: start,
      limit: before.offset - start,
    );
    return page.map(
      (body) => HistoryPage(
        items: HistoryParser.transcript(body),
        earlier: start == 0
            ? null
            : HistoryCursor(offset: start, fromNewest: false),
      ),
    );
  }

  Future<Result<Json>> _messages(
    String path, {
    required int offset,
    required int limit,
  }) => _session.connection.client.get(
    '$path/messages',
    query: _scoped({
      'limit': limit,
      'offset': offset,
      'order': 'latest',
      'include_compacted': 'true',
    }),
  );

  /// Whether the gateway still answers on the live socket, within the 10 s
  /// the session allows a ping.
  Future<Result<void>> ping() => _session.ping();

  /// The row count each chat had when [messageCount] last asked, so
  /// [rowsFrom] can turn an oldest-based window into the newest-based offset
  /// the route wants without asking again.
  final _counts = <String, int>{};

  /// Whether the route honours `order=latest`; null until a page has said.
  bool? _honoursLatest;

  @override
  Future<Result<int>> messageCount(String storedId) async {
    final row = await _session.connection.client.get(
      '/api/sessions/${Uri.encodeComponent(storedId)}',
      query: _scoped(const {}),
    );
    return row.flatMap((body) {
      final count = body['message_count'].intOrNull;
      if (count == null) {
        return const Err(
          IrisFailure.malformed(message: 'The chat has no message count.'),
        );
      }
      _counts[storedId] = count;
      return Ok(count);
    });
  }

  @override
  Future<Result<HistoryRows>> rowsFrom(
    String storedId, {
    required int start,
    required int count,
  }) async {
    var total = _counts[storedId];
    if (total == null) {
      switch (await messageCount(storedId)) {
        case Err(:final failure):
          return Err(failure);
        case Ok(:final value):
          total = value;
      }
    }
    final end = math.min(total, start + count);
    if (end <= start) return Ok(HistoryRows(const [], total));
    final path = '/api/sessions/${Uri.encodeComponent(storedId)}';
    if (_honoursLatest != false) {
      // Offsets count back from the newest row; rows are oldest-first inside
      // the page.
      final page = await _messages(
        path,
        offset: total - end,
        limit: end - start,
      );
      switch (page) {
        case Err(:final failure):
          return Err(failure);
        case Ok(value: final body):
          final latest = body['pagination']['order'].stringOrNull == 'latest';
          _honoursLatest = latest;
          if (latest) return Ok(HistoryRows(body['messages'].list, total));
      }
    }
    // A dashboard that pages from the oldest (Hermes 0.18.2).
    final page = await _messages(path, offset: start, limit: end - start);
    return page.map((body) => HistoryRows(body['messages'].list, total!));
  }

  @override
  Future<Result<ResumedConversation>> resume(String storedId) async {
    final result = await _session.call(
      'session.resume',
      params: _scoped({
        'session_id': storedId,
        'cols': 96,
        'source': 'desktop',
        'omit_messages': true,
      }),
    );
    final resumed = result.map((json) {
      final pending = <ChatEvent>[];
      // Decisions asked before Iris attached are re-announced here, under
      // their original server request ids.
      for (final entry in json['open_requests'].list) {
        final method = entry['method'].stringOrNull;
        final id = entry['id'].stringOrNull;
        if (method == null || id == null) continue;
        final request = RpcServerRequest(
          id: id,
          method: method,
          params: entry['params'],
        );
        if (ChatEvent.fromServerRequest(request) case final parsed?) {
          pending.add(parsed);
        }
      }
      final runtime =
          HistoryParser.firstText(json, const ['session_id']) ?? storedId;
      // A connection card open before Iris attached comes back with the
      // resume, not as a server request. Null without an op id.
      if (ConnectionRequest.parse(
            json['pending_connection'],
            sessionId: runtime,
          )
          case final card?) {
        pending.add(ConnectionAsked(card));
      }
      _noteTurn(runtime, json['execution_generation']);
      final info = json['info'];
      return ResumedConversation(
        runtimeId: runtime,
        running: json['running'].boolOrNull ?? info['running'].boolean(),
        pending: pending,
        model: HistoryParser.firstText(info, const ['model']),
        provider: HistoryParser.firstText(info, const ['provider']),
        context: UsageParser.context(info),
      );
    });
    // Idempotent, and a reconnect resumes again, so every attach re-flags.
    if (resumed case Ok(:final value)) {
      _storedByRuntime[value.runtimeId] = storedId;
      await _genUi?.flag(storedId);
    }
    return resumed;
  }

  @override
  Future<Result<NewConversation>> create() async {
    final created = _newConversation(
      await _session.call(
        'session.create',
        params: _scoped({'cols': 96, 'source': 'desktop'}),
      ),
      endpoint: 'session.create',
    );
    // Flagged before the first turn is sent, so that turn can already draw a display.
    if (created case Ok(value: final conversation)) {
      await _genUi?.flag(conversation.storedId);
    }
    return created;
  }

  @override
  Future<Result<SubmitOutcome>> submit(
    String runtimeId,
    String text, {
    bool queued = false,
    VoiceSubmit? voice,
  }) async {
    if (_storedByRuntime[runtimeId] case final stored?) {
      unawaited(_push?.markActive(stored));
    }
    return _submit(runtimeId, text, queued: queued, voice: voice);
  }

  Future<Result<SubmitOutcome>> _submit(
    String runtimeId,
    String text, {
    required bool queued,
    VoiceSubmit? voice,
  }) async => (await _session.call(
    'prompt.submit',
    params: {
      'session_id': runtimeId,
      'text': text,
      if (queued) 'queued': true,
      if (voice != null && voice.voiceTurn) 'voice_turn': true,
      if (voice != null && voice.interrupted) 'interrupted': true,
      'surface': ?voice?.surface,
      'voice_context': ?voice?.voiceContext,
    },
    timeout: submitTimeout,
  )).map((json) => SubmitOutcome.fromStatus(json['status'].stringOrNull));

  @override
  Future<Result<void>> delete(String storedId) async {
    final path = '/api/sessions/${Uri.encodeComponent(storedId)}';
    switch (await _editIdentity(path, generation: true)) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        return (await _session.connection.client.delete(
          path,
          query: _scoped(value),
        )).map((_) {});
    }
  }

  /// Hermes 1.0's one call for model, undo, branch and compress. Like a
  /// REST edit it names the row's revision and generation, read just before.
  Future<Result<Json>> _mutate(
    String sessionId,
    String operation,
    Map<String, Object?> payload, {
    Duration? timeout,
  }) async {
    switch (await _editIdentity(
      '/api/sessions/${Uri.encodeComponent(sessionId)}',
      generation: true,
    )) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        return _session.call(
          'session.mutate',
          params: _scoped({
            ...value,
            'session_id': sessionId,
            'operation': operation,
            'payload': payload,
          }),
          timeout: timeout,
        );
    }
  }

  /// The newest row the person sent, or null when there is none.
  Future<Result<Json?>> _lastPrompt(String runtimeId) async {
    final path = '/api/sessions/${Uri.encodeComponent(runtimeId)}';
    return (await _messages(path, offset: 0, limit: historyPage)).map(
      (body) => body['messages'].list
          .where(
            (row) =>
                row['role'].string() == 'user' &&
                row['display_kind'].string().isEmpty &&
                row['id'].intOrNull != null,
          )
          .lastOrNull,
    );
  }

  Future<Result<void>> _rewind(String runtimeId, Json row) async =>
      (await _mutate(runtimeId, 'rewind', {
        'target_message_id': row['id'].intOrNull,
      })).map((_) {});

  @override
  Future<Result<int>> undo(String runtimeId) async {
    switch (await _lastPrompt(runtimeId)) {
      case Err(:final failure):
        return Err(failure);
      case Ok(value: null):
        return const Ok(0);
      case Ok(value: final row?):
        return (await _rewind(runtimeId, row)).map((_) => 1);
    }
  }

  /// Hermes 1.0 runs `/retry` only for messaging chats, so Iris takes the last
  /// exchange back and hands its prompt to be sent again.
  /// shortcut: only the prompt's text is resent, resend its images too if
  /// Hermes offers a retry to apps.
  Future<Result<SlashOutcome>> _retry(String runtimeId) async {
    switch (await _lastPrompt(runtimeId)) {
      case Err(:final failure):
        return Err(failure);
      case Ok(value: null):
        return const Ok(
          SlashOutcome(kind: SlashKind.exec, text: 'Nothing to retry'),
        );
      case Ok(value: final row?):
        final text = HistoryParser.contentOf(row);
        return (await _rewind(
          runtimeId,
          row,
        )).map((_) => SlashOutcome(kind: SlashKind.send, text: text));
    }
  }

  @override
  Future<Result<NewConversation>> branchWhole(String storedId) =>
      _branch(storedId, const {});

  @override
  Future<Result<NewConversation>> branchFrom(
    String storedId,
    List<SeedMessage> prefix, {
    required String title,
  }) async {
    switch (await _rowThrough(storedId, prefix)) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        return _branch(storedId, {'title': title, 'through_message_id': value});
    }
  }

  Future<Result<NewConversation>> _branch(
    String storedId,
    Map<String, Object?> payload,
  ) async {
    switch (await _mutate(storedId, 'branch', payload)) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        final id = value['branched_session_id'].stringOrNull;
        if (id == null) {
          return const Err(
            IrisFailure.malformed(
              message: 'The dashboard did not return a session id.',
              endpoint: 'session.mutate',
            ),
          );
        }
        _storedByRuntime[id] = id;
        return Ok(NewConversation(runtimeId: id, storedId: id));
    }
  }

  /// The stored row the last message of [prefix] ends at. Rows are read the
  /// way the transcript reads them; a repeated text is told apart by its
  /// count, and a reply streamed live may span several rows.
  Future<Result<int>> _rowThrough(
    String storedId,
    List<SeedMessage> prefix,
  ) async {
    final path = '/api/sessions/${Uri.encodeComponent(storedId)}';
    var rows = <Json>[];
    while (true) {
      switch (await _messages(path, offset: rows.length, limit: historyPage)) {
        case Err(:final failure):
          return Err(failure);
        case Ok(:final value):
          final page = value['messages'].list;
          rows = [...page, ...rows];
          if (page.length < historyPage) break;
          continue;
      }
      break;
    }
    final last = prefix.lastOrNull;
    final seeds = [
      for (final item in HistoryParser.transcript(
        Json.of([for (final row in rows) row.raw]),
      ))
        if (item is UserTurn && last?.role == 'user')
          (item.id, item.text.trim())
        else if (item is AssistantTurn &&
            last?.role == 'assistant' &&
            item.text.trim().isNotEmpty)
          (item.id, item.text.trim()),
    ];
    final want = last?.content.trim() ?? '';
    final same = [
      for (final (id, text) in seeds)
        if (text == want) id,
    ];
    final nth = prefix
        .where((m) => m.role == last?.role && m.content.trim() == want)
        .length;
    final found = same.isEmpty
        ? seeds.where((s) => want.endsWith(s.$2)).lastOrNull?.$1
        : same[(nth - 1).clamp(0, same.length - 1)];
    final id = int.tryParse(found ?? '');
    return id == null
        ? const Err(
            IrisFailure(
              FailureKind.rejected,
              message: "That message isn't in this chat any more.",
            ),
          )
        : Ok(id);
  }

  @override
  Future<Result<void>> compress(String runtimeId) async => (await _mutate(
    runtimeId,
    'compress',
    const {},
    timeout: const Duration(seconds: 120),
  )).map((_) {});

  /// One Hermes setting per profile. A mid-reply send is Iris's to act on:
  /// Hermes 1.0 queues every one.
  @override
  Future<Result<BusyMode>> busyMode() async =>
      (await _session.connection.client.get(
        '/api/config',
        query: _scoped(const {}),
      )).map(
        (config) => BusyMode.fromWire(
          config['display']['busy_input_mode'].stringOrNull,
        ),
      );

  /// The dashboard merges this over the file, so only the one key is sent.
  @override
  Future<Result<void>> setBusyMode(BusyMode mode) async =>
      (await _session.connection.client.put(
        '/api/config',
        body: {
          'config': {
            'display': {'busy_input_mode': mode.wire},
          },
        },
        query: _scoped(const {}),
      )).map((_) {});

  @override
  Future<Result<void>> setReasoning(
    String runtimeId,
    ReasoningEffort effort,
  ) async => (await _session.call(
    'config.set',
    params: {'key': 'reasoning', 'session_id': runtimeId, 'value': effort.wire},
  )).map((_) {});

  @override
  Future<Result<void>> setFast(String runtimeId, {required bool fast}) async =>
      (await _session.call(
        'config.set',
        params: {
          'key': 'fast',
          'session_id': runtimeId,
          'value': fast ? 'fast' : 'normal',
        },
      )).map((_) {});

  @override
  Future<Result<void>> answerLogin(
    LoginRequest request, {
    required String identifier,
    required String password,
  }) async =>
      // Straight into the reply frame; never logged or kept.
      _session.replyToServerRequest(request.requestId, {
        // Both empty is a skip, which Hermes reads as an empty value.
        'value': identifier.isEmpty && password.isEmpty
            ? ''
            : jsonEncode({'identifier': identifier, 'password': password}),
      })
      ? const Ok(null)
      : const Err(
          IrisFailure.offline(message: 'Not connected to the dashboard.'),
        );

  @override
  Future<Result<void>> answerConnection(
    ConnectionRequest request,
    List<TargetAnswer> targets, {
    bool settle = false,
  }) async => (await _session.call(
    'connection.respond',
    params: _scoped({
      'owner': {'type': 'session', 'session_id': request.sessionId},
      'op_id': request.opId,
      'result': {
        'targets': [for (final target in targets) target.toWire()],
        if (settle) 'settled_by': 'continue',
      },
    }),
  )).map((_) {});

  @override
  Future<Result<List<LiveStatus>>> activeSessions() async =>
      (await _session.call(
        'session.active_list',
        params: _scoped(const {}),
      )).map(
        (json) => [
          for (final row in json['sessions'].list)
            if (row['id'].stringOrNull case final String id when id.isNotEmpty)
              LiveStatus(
                runtimeId: id,
                storedId: row['session_key'].string(),
                status: row['status'].string('idle'),
              ),
        ],
      );

  /// A new conversation from a `session.create`-shaped answer.
  Result<NewConversation> _newConversation(
    Result<Json> result, {
    required String endpoint,
  }) {
    switch (result) {
      case Err(:final failure):
        return Err(failure);
      case Ok(value: final json):
        final runtimeId = HistoryParser.firstText(json, const ['session_id']);
        if (runtimeId == null) {
          return Err(
            IrisFailure.malformed(
              message: 'The dashboard did not return a session id.',
              endpoint: endpoint,
            ),
          );
        }
        final storedId =
            HistoryParser.firstText(json, const ['stored_session_id']) ??
            runtimeId;
        _storedByRuntime[runtimeId] = storedId;
        return Ok(NewConversation(runtimeId: runtimeId, storedId: storedId));
    }
  }

  /// Long enough to send 20 MB as base64 over a slow uplink.
  static const attachTimeout = Duration(seconds: 120);

  @override
  Future<Result<String?>> attach(String runtimeId, Attachment file) async {
    if (file.isImage) {
      final sent = await _session.call(
        'image.attach_bytes',
        params: {
          'session_id': runtimeId,
          'content_base64': base64Encode(file.bytes),
          'filename': file.name,
        },
        timeout: attachTimeout,
      );
      switch (sent) {
        case Ok():
          return const Ok(null);
        case Err(:final failure) when !_refusedAsImage(failure):
          return Err(failure);
        case Err():
        // Hermes won't take it as an image (a format it doesn't list, or past
        // its image size cap). It still goes up, as a file.
      }
    }
    final staged = await _session.call(
      'file.attach',
      params: {
        'session_id': runtimeId,
        'data_url': file.dataUrl,
        'name': file.name,
        'path': '',
      },
      timeout: attachTimeout,
    );
    return staged.map(_fileReference);
  }

  static bool _refusedAsImage(IrisFailure failure) => switch (failure.cause) {
    RpcError(code: 4016 || 4018) => true,
    _ => false,
  };

  /// The reply's `ref_text`, or one built from the staged path.
  static String? _fileReference(Json result) {
    final text = result['ref_text'].stringOrNull?.trim();
    if (text != null && text.startsWith('@file:') && text.length > 6) {
      return text;
    }
    final path = [result['ref_path'].stringOrNull, result['path'].stringOrNull]
        .map((s) => s?.trim())
        .firstWhere((s) => s != null && s.isNotEmpty, orElse: () => null);
    return path == null ? null : '@file:${formatReferenceValue(path)}';
  }

  @override
  Future<Result<void>> interrupt(String runtimeId) async =>
      (await _session.call(
        'session.interrupt',
        params: _turn(runtimeId),
      )).map((_) {});

  @override
  Future<Result<void>> answerApproval(
    ApprovalRequest request,
    String choice,
  ) async => (await resolveApproval(request, choice)).map((_) {});

  @override
  Future<Result<bool>> resolveApproval(
    ApprovalRequest request,
    String choice,
  ) async => (await _session.call(
    'approval.respond',
    params: {
      'choice': choice,
      'session_id': request.sessionId,
      'request_id': ?request.queueId,
    },
  )).map((json) => (json['resolved'].intOrNull ?? 1) > 0);

  @override
  Future<Result<List<ApprovalRequest>>> pendingApprovals(
    String runtimeId,
  ) async =>
      (await _session.call(
        'approval.pending',
        params: {'session_id': runtimeId},
      )).map(
        (json) => [
          for (final row in json['approvals'].list)
            ?ChatEvent.parseApproval(row, runtimeId),
        ],
      );

  @override
  Future<Result<void>> answerClarify(
    ClarifyRequest request,
    ClarifyQuestion question,
    String answer,
  ) async {
    if (!request.isServerRequest) {
      return (await _session.call(
        'clarify.respond',
        params: {
          'request_id': request.requestId,
          'answer': answer,
          if (!question.synthetic) 'question_id': question.id,
        },
      )).map((_) {});
    }
    if (!question.synthetic) {
      // One question of a batch. Each is locked on its own; the last lock
      // resolves the whole request.
      return (await _session.call(
        'clarify.lock',
        params: {
          'request_id': request.requestId,
          'question_id': question.id,
          'answer': answer,
        },
      )).map((_) {});
    }
    // A single question is answered with the response frame itself.
    return _session.replyToServerRequest(request.requestId, {'answer': answer})
        ? const Ok(null)
        : const Err(
            IrisFailure.offline(message: 'Not connected to the dashboard.'),
          );
  }

  @override
  Future<Result<ModelOptions>> modelOptions({String? runtimeId}) async =>
      (await _session.call(
        'model.options',
        params: {'explicit_only': true, 'session_id': ?runtimeId},
      )).map(CatalogParser.modelOptions);

  @override
  Future<Result<ModelSwitch>> switchModel(
    String runtimeId, {
    required String model,
    required String provider,
    required bool confirmed,
  }) async {
    final pick = '$runtimeId $provider $model';
    final result = await _mutate(runtimeId, 'model', {
      'model': model,
      if (provider.isNotEmpty) 'provider': provider,
      // Hermes applies a guarded model only when given back its own token.
      if (confirmed) 'confirm': ?_confirmTokens[pick],
    });
    return result.map((json) {
      if (json['confirm'].stringOrNull case final token?) {
        _confirmTokens[pick] = token;
      }
      return CatalogParser.modelSwitch(json, requested: model);
    });
  }

  final _confirmTokens = <String, String>{};

  @override
  Future<Result<List<SlashCommand>>> commands() async =>
      (await _session.call('commands.catalog')).map(CatalogParser.commands);

  @override
  Future<Result<SlashOutcome>> runSlash(
    String runtimeId,
    String command,
  ) async {
    final cleaned = command.replaceFirst(RegExp('^/+'), '').trim();
    if (cleaned == 'retry') return _retry(runtimeId);
    final result = await _session.call(
      'slash.exec',
      params: {'session_id': runtimeId, 'command': cleaned},
    );
    // Only a gateway answer means slash.exec declined to run it. A timeout or
    // a dropped socket may mean it IS running, and dispatching it again could
    // run it twice.
    if (result case Err(
      :final failure,
    ) when failure.kind == FailureKind.rejected) {
      final space = cleaned.indexOf(' ');
      final dispatched = await _session.call(
        'command.dispatch',
        params: {
          'session_id': runtimeId,
          'name': space < 0 ? cleaned : cleaned.substring(0, space),
          'arg': space < 0 ? '' : cleaned.substring(space + 1).trim(),
        },
      );
      // When slash.exec pointed at command.dispatch, dispatch's own failure is
      // the real one; otherwise slash.exec's rejection is.
      if (dispatched is Err &&
          !(failure.message ?? '').contains('command.dispatch')) {
        return Err(failure);
      }
      return dispatched.map(CatalogParser.slashOutcome);
    }
    return result.map(CatalogParser.slashOutcome);
  }

  @override
  Future<Result<SteerOutcome>> steer(String runtimeId, String text) async =>
      (await _session.call(
        'session.steer',
        params: {..._turn(runtimeId), 'text': text},
      )).map(
        (json) => json['status'].string() == 'rejected'
            ? SteerOutcome.rejected
            : SteerOutcome.accepted,
      );

  @override
  Future<Result<void>> answerInput(InputRequest request, String value) async =>
      // The value goes straight into the reply frame and is not kept or
      // logged; the RPC layer logs method names, never results.
      _session.replyToServerRequest(request.requestId, {'value': value})
      ? const Ok(null)
      : const Err(
          IrisFailure.offline(message: 'Not connected to the dashboard.'),
        );

  @override
  Future<Result<void>> rename(String storedId, String title) =>
      _patchSession(storedId, {'title': title});

  @override
  Future<Result<void>> setArchived(String storedId, {required bool archived}) =>
      _patchSession(storedId, {'archived': archived});

  /// The owning profile goes in the body: the dashboard opens that
  /// profile's database from it, and without it a named profile's write
  /// lands on the default's (Hermes Desktop, `api/sessions.ts`).
  Future<Result<void>> _patchSession(
    String storedId,
    Map<String, Object?> body,
  ) async {
    final path = '/api/sessions/${Uri.encodeComponent(storedId)}';
    switch (await _editIdentity(path)) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        return (await _session.connection.client.patch(
          path,
          body: _scoped({...body, ...value}),
        )).map((_) {});
    }
  }

  /// Hermes since 2026.9 refuses an edit (409 `client_upgrade_required`) that
  /// does not carry its own id and the row's revision, plus the generation for
  /// a delete. Both change under us, so they are read just before the edit. An
  /// older dashboard's row has neither, and is edited as before.
  Future<Result<Map<String, Object?>>> _editIdentity(
    String path, {
    bool generation = false,
  }) async =>
      (await _session.connection.client.get(
        path,
        query: _scoped(const {}),
        // A saved copy would name a revision that has moved on.
        fresh: true,
      )).map((row) {
        final revision = row['runtime_revision'].intOrNull;
        if (revision == null) return const <String, Object?>{};
        final random = math.Random.secure();
        return <String, Object?>{
          'request_id': [
            for (var i = 0; i < 16; i++)
              random.nextInt(256).toRadixString(16).padLeft(2, '0'),
          ].join(),
          'expected_revision': revision,
          if (generation)
            'expected_generation': row['runtime_generation'].intOrNull,
        };
      });

  /// A two-minute clip is about 5 MB as base64; transcription can take a
  /// while on a small host.
  static const transcribeTimeout = Duration(seconds: 90);

  @override
  Future<Result<String>> transcribe(Uint8List wav) async {
    const route = '/api/audio/transcribe';
    final sent = await _session.connection.client.post(
      route,
      body: {
        'data_url': 'data:audio/wav;base64,${base64Encode(wav)}',
        'mime_type': 'audio/wav',
      },
      query: _scoped({}),
      receiveTimeout: transcribeTimeout,
    );
    switch (sent) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        final error = value['error'].stringOrNull?.trim();
        if (error != null && error.isNotEmpty) {
          return Err(
            IrisFailure(FailureKind.server, message: error, endpoint: route),
          );
        }
        final words =
            value['transcript'].stringOrNull ?? value['text'].stringOrNull;
        if (words == null) {
          return Err(
            const IrisFailure(
              FailureKind.malformed,
              message: "Hermes didn't send back what you said.",
              endpoint: route,
            ),
          );
        }
        return Ok(words.trim());
    }
  }

  @override
  Future<Result<ConversationSummary>> conversation(String storedId) async {
    final path = '/api/sessions/${Uri.encodeComponent(storedId)}';
    final result = await _session.connection.client.get(
      path,
      query: _scoped(const {}),
    );
    switch (result) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        final row = HistoryParser.conversationRow(value);
        return row == null
            ? Err(
                IrisFailure.malformed(
                  message: 'The dashboard did not describe that conversation.',
                  endpoint: path,
                ),
              )
            : Ok(row);
    }
  }

  @override
  Future<Result<List<SearchHit>>> search(String query) async =>
      (await _session.connection.client.get(
        '/api/sessions/search',
        // Named even for the default, as the list is: an unscoped search
        // reads the gateway's launch profile, whatever is on screen.
        query: {'q': query, 'limit': searchLimit, 'profile': profile},
      )).map(UsageParser.searchHits);

  @override
  Future<Result<List<SearchHit>>> searchAcross(
    String query,
    List<String> profiles,
  ) async {
    final results = await Future.wait([
      for (final name in profiles)
        _session.connection.client
            .get(
              '/api/sessions/search',
              query: {'q': query, 'limit': searchLimit, 'profile': name},
            )
            .then((result) => (name, result.map(UsageParser.searchHits))),
    ]);
    final byProfile = <String, List<SearchHit>>{
      for (final (name, result) in results) name: ?result.valueOrNull,
    };
    if (byProfile.isEmpty && results.isNotEmpty) {
      return Err(results.first.$2.failureOrNull!);
    }
    return Ok(mergeProfileHits(byProfile));
  }

  Future<void> dispose() async {
    await _eventSubscription.cancel();
    await _requestSubscription.cancel();
    await _linkSubscription.cancel();
    await _events.close();
    await _reconnected.close();
    await _liveChanges.close();
  }
}
