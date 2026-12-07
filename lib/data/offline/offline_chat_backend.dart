/// The chat backend the app uses: [DashboardChat] with the offline copy in
/// front of it.
///
/// History is always served from the saved rows (refreshed first while the
/// server is reachable), so a Server Offline marker sits in the same place
/// online and offline. Lists and other read-mostly answers already come from
/// the `ReadCache` inside the dashboard's transport, so they pass straight
/// through. Everything else needs the server: offline, it fails as offline
/// without a request, and the screen disables the control.
library;

import 'dart:async';
import 'dart:typed_data';

import '../../core/failure.dart';
import '../../core/result.dart';
import '../chat/attachment.dart';
import '../chat/chat_backend.dart';
import '../chat/chat_event.dart';
import '../chat/chat_models.dart';
import '../chat/connection_models.dart';
import '../genui/genui_models.dart';
import 'cached_history.dart';
import 'file_store.dart';
import 'history_sync.dart';
import 'offline_store.dart';
import 'outbox_engine.dart';
import 'read_cache.dart';

final class OfflineChatBackend
    implements ChatBackend, MediaImageBackend, SurfaceBackend {
  OfflineChatBackend(
    this._inner, {
    required OfflineStore store,
    required this.serverId,
    required bool Function() live,
    this.outbox,
    FileStore? files,
  }) : _store = store,
       _files = files,
       _live = live,
       _history = CachedHistory(store),
       _sync = ChatHistorySync(
         store,
         _inner,
         serverId: serverId,
         profile: _inner.profile,
       ) {
    _turnEnds = _inner.events.listen(_saveFinished);
  }

  final DashboardChat _inner;
  final OfflineStore _store;
  final CachedHistory _history;
  final ChatHistorySync _sync;
  late final StreamSubscription<ChatEvent> _turnEnds;

  /// A chat grown by a live reply is saved as the reply ends: it was never
  /// read from the server, so without this it would be missing offline until
  /// a sync pass reached it (hours behind a big profile).
  void _saveFinished(ChatEvent event) {
    if (event is! MessageCompleted &&
        event is! TurnFailed &&
        event is! TurnInterrupted) {
      return;
    }
    final storedId = _inner.storedIdOf(event.sessionId);
    if (storedId == null || !_live()) return;
    unawaited(_sync.refresh(storedId));
  }

  /// Whether the server is believed reachable. While false nothing outside
  /// the saved copy is tried.
  final bool Function() _live;

  final String serverId;

  /// Where offline renames and deletes wait; without it they fail as offline.
  final OutboxEngine? outbox;

  /// Where seen images are kept; without it they are fetched each time and
  /// absent offline.
  final FileStore? _files;

  String get profile => _inner.profile;

  /// Whether the server is believed reachable right now.
  bool get isLive => _live();

  ChatKey _key(String storedId) => ChatKey(serverId, profile, storedId);

  static const _needsServer = Err<Never>(
    IrisFailure.offline(message: 'Needs your server.'),
  );

  /// [call] while the server is reachable; offline, a failure with no request.
  Future<Result<T>> _online<T>(Future<Result<T>> Function() call) =>
      _live() ? call() : Future.value(_needsServer);

  /// Whether the gateway still answers. Offline without a request.
  Future<Result<void>> ping() => _online(_inner.ping);

  /// How many rows of [storedId] are saved: where a Server Offline line is
  /// anchored when its turn began.
  Future<int> savedRows(String storedId) => _store.rowCount(_key(storedId));

  /// Keeps a Server Offline line in [storedId]'s saved history.
  Future<void> addMarker(
    String storedId, {
    required String id,
    required DateTime at,
    required int rowsBeforeTurn,
    String? prompt,
  }) => _store.addMarker(
    MarkerRecord(
      id: id,
      chat: _key(storedId),
      at: at,
      rowsBeforeTurn: rowsBeforeTurn,
      prompt: prompt,
    ),
  );

  // --- History --------------------------------------------------------------

  @override
  Future<Result<HistoryPage>> history(
    String storedId, {
    HistoryCursor? before,
  }) async {
    final chat = _key(storedId);
    // Only the newest page refreshes: it brings every saved row level with
    // the server, so the pages before it are already current.
    if (before == null && _live()) {
      final refreshed = await _sync.refresh(storedId);
      if (refreshed case Err(:final failure)
          when !ReadCache.unreachable(failure) &&
              await _store.rowCount(chat) == 0) {
        return Err(failure);
      }
    } else if (!_live() && await _store.rowCount(chat) == 0) {
      return const Err(
        IrisFailure.offline(
          message: 'Offline, and this chat is not saved yet.',
        ),
      );
    }
    return Ok(await _history.page(chat, before: before));
  }

  // --- Pass-through ---------------------------------------------------------

  @override
  Stream<ChatEvent> get events => _inner.events;

  @override
  Stream<void> get reconnected => _inner.reconnected;

  @override
  Stream<bool> get liveChanges => _inner.liveChanges;

  // Read-mostly: the ReadCache under these answers offline. What waits in the
  // queue is laid over them, so the list shows what the person did.
  @override
  Future<Result<ConversationPage>> conversations(int offset) async =>
      _overlay(await _inner.conversations(offset), newChats: offset == 0);

  @override
  Future<Result<ConversationPage>> archivedConversations(int offset) async =>
      _overlay(await _inner.archivedConversations(offset), newChats: false);

  /// Characters of a new chat's first message used as its title until the
  /// server names it.
  static const newChatTitleLength = 40;

  Future<Result<ConversationPage>> _overlay(
    Result<ConversationPage> page, {
    required bool newChats,
  }) async {
    final queue = outbox;
    if (queue == null || page is! Ok<ConversationPage>) return page;
    final waiting = await queue.pending(profile);
    if (waiting.isEmpty) return page;
    final titles = <String, String>{};
    final deleted = <String>{};
    final fresh = <ConversationSummary>[];
    for (final item in waiting) {
      final id = item.sessionId;
      if (id == null) continue;
      switch (item) {
        case QueuedRename(:final title):
          titles[id] = title;
        case QueuedDelete():
          deleted.add(id);
        case QueuedSend(newChat: true, :final text) when newChats:
          final first = text.trim().replaceAll(RegExp(r'\s+'), ' ');
          fresh.add(
            ConversationSummary(
              id: id,
              title: first.length <= newChatTitleLength
                  ? first
                  : first.substring(0, newChatTitleLength),
              messageCount: 1,
              startedAt: item.createdAt,
              profile: profile,
            ),
          );
        case QueuedSend():
      }
    }
    final value = page.value;
    return Ok(
      ConversationPage(
        items: [
          ...fresh.reversed,
          for (final row in value.items)
            if (!deleted.contains(row.id))
              titles[row.id] == null
                  ? row
                  : ConversationSummary(
                      id: row.id,
                      title: titles[row.id]!,
                      startedAt: row.startedAt,
                      messageCount: row.messageCount,
                      source: row.source,
                      profile: row.profile,
                    ),
        ],
        total: value.total,
      ),
    );
  }

  @override
  Future<Result<List<AgentProfile>>> profiles() => _inner.profiles();

  @override
  Future<Result<ConversationSummary>> conversation(String storedId) =>
      _inner.conversation(storedId);

  @override
  Future<Result<ModelOptions>> modelOptions({String? runtimeId}) =>
      _inner.modelOptions(runtimeId: runtimeId);

  @override
  Future<Result<List<SlashCommand>>> commands() => _inner.commands();

  @override
  Future<Result<BusyMode>> busyMode() => _inner.busyMode();

  @override
  Future<Uint8List?> loadMediaImage(String path) {
    final files = _files;
    if (files == null) {
      return _live() ? _inner.loadMediaImage(path) : Future.value();
    }
    return files.remember(
      'media:$serverId:$path',
      serverId,
      () => _inner.loadMediaImage(path),
      live: _live(),
    );
  }

  @override
  Future<Result<GenUiCapabilities>> genUiCapabilities() =>
      _inner.genUiCapabilities();

  @override
  Future<Result<UiSurface>> surface(String storedSessionId, String surfaceId) =>
      _inner.surface(storedSessionId, surfaceId);

  // --- Needs the server -----------------------------------------------------

  @override
  Future<Result<ResumedConversation>> resume(String storedId) =>
      _online(() => _inner.resume(storedId));

  @override
  Future<Result<NewConversation>> create() => _online(_inner.create);

  @override
  Future<Result<SubmitOutcome>> submit(
    String runtimeId,
    String text, {
    bool queued = false,
    VoiceSubmit? voice,
  }) => _online(
    () => _inner.submit(runtimeId, text, queued: queued, voice: voice),
  );

  @override
  Future<Result<void>> delete(String storedId) async {
    final queue = outbox;
    if (_live() || queue == null) {
      return _online(() => _inner.delete(storedId));
    }
    await queue.queueDelete(profile, storedId);
    return const Ok(null);
  }

  @override
  Future<Result<int>> undo(String runtimeId) =>
      _online(() => _inner.undo(runtimeId));

  @override
  Future<Result<NewConversation>> branchWhole(String storedId) =>
      _online(() => _inner.branchWhole(storedId));

  @override
  Future<Result<NewConversation>> branchFrom(
    String storedId,
    List<SeedMessage> prefix, {
    required String title,
  }) => _online(() => _inner.branchFrom(storedId, prefix, title: title));

  @override
  Future<Result<void>> compress(String runtimeId) =>
      _online(() => _inner.compress(runtimeId));

  @override
  Future<Result<void>> setBusyMode(BusyMode mode) =>
      _online(() => _inner.setBusyMode(mode));

  @override
  Future<Result<void>> setReasoning(String runtimeId, ReasoningEffort effort) =>
      _online(() => _inner.setReasoning(runtimeId, effort));

  @override
  Future<Result<void>> setFast(String runtimeId, {required bool fast}) =>
      _online(() => _inner.setFast(runtimeId, fast: fast));

  @override
  Future<Result<void>> answerLogin(
    LoginRequest request, {
    required String identifier,
    required String password,
  }) => _online(
    () =>
        _inner.answerLogin(request, identifier: identifier, password: password),
  );

  @override
  Future<Result<void>> answerConnection(
    ConnectionRequest request,
    List<TargetAnswer> targets, {
    bool settle = false,
  }) =>
      _online(() => _inner.answerConnection(request, targets, settle: settle));

  @override
  Future<Result<List<LiveStatus>>> activeSessions() =>
      _online(_inner.activeSessions);

  @override
  Future<Result<String?>> attach(String runtimeId, Attachment file) =>
      _online(() => _inner.attach(runtimeId, file));

  @override
  Future<Result<void>> interrupt(String runtimeId) =>
      _online(() => _inner.interrupt(runtimeId));

  @override
  Future<Result<void>> answerApproval(ApprovalRequest request, String choice) =>
      _online(() => _inner.answerApproval(request, choice));

  @override
  Future<Result<List<ApprovalRequest>>> pendingApprovals(String runtimeId) =>
      _online(() => _inner.pendingApprovals(runtimeId));

  @override
  Future<Result<bool>> resolveApproval(
    ApprovalRequest request,
    String choice,
  ) => _online(() => _inner.resolveApproval(request, choice));

  @override
  Future<Result<void>> answerClarify(
    ClarifyRequest request,
    ClarifyQuestion question,
    String answer,
  ) => _online(() => _inner.answerClarify(request, question, answer));

  @override
  Future<Result<ModelSwitch>> switchModel(
    String runtimeId, {
    required String model,
    required String provider,
    required bool confirmed,
  }) => _online(
    () => _inner.switchModel(
      runtimeId,
      model: model,
      provider: provider,
      confirmed: confirmed,
    ),
  );

  @override
  Future<Result<SlashOutcome>> runSlash(String runtimeId, String command) =>
      _online(() => _inner.runSlash(runtimeId, command));

  @override
  Future<Result<SteerOutcome>> steer(String runtimeId, String text) =>
      _online(() => _inner.steer(runtimeId, text));

  @override
  Future<Result<void>> answerInput(InputRequest request, String value) =>
      _online(() => _inner.answerInput(request, value));

  @override
  Future<Result<void>> rename(String storedId, String title) async {
    final queue = outbox;
    if (_live() || queue == null) {
      return _online(() => _inner.rename(storedId, title));
    }
    await queue.queueRename(
      profile,
      storedId,
      title,
      previous: await _store.chatTitle(_key(storedId)),
    );
    return const Ok(null);
  }

  @override
  Future<Result<void>> setArchived(String storedId, {required bool archived}) =>
      _online(() => _inner.setArchived(storedId, archived: archived));

  @override
  Future<Result<List<SearchHit>>> search(String query) =>
      _online(() => _inner.search(query));

  @override
  Future<Result<List<SearchHit>>> searchAcross(
    String query,
    List<String> profiles,
  ) => _online(() => _inner.searchAcross(query, profiles));

  @override
  Future<Result<String>> transcribe(Uint8List wav) =>
      _online(() => _inner.transcribe(wav));

  Future<void> dispose() async {
    await _turnEnds.cancel();
    await _inner.dispose();
  }
}
