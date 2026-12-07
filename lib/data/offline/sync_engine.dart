/// Downloads every chat of the active server while the app is open, so they
/// can be read when the server is not there.
///
/// One pass lists each profile's chats (active and archived), saves the list,
/// forgets chats the server no longer has, then brings the history of every
/// chat that is new or changed level with the server: push-flagged chats
/// first, then never-saved ones, then changed ones, in the server's order.
/// Two chats at a time with a pause between them, and none while a turn is
/// running, so a first sync does not slow live chatting.
library;

import 'dart:async';

import '../../core/json.dart';
import '../../core/result.dart';
import '../chat/chat_models.dart';
import 'history_sync.dart';
import 'offline_store.dart';

/// A page of the server's chat list as it was sent, so the change check can
/// read `message_count` and `last_active`, which the parsed list drops.
final class SessionRows {
  const SessionRows(this.rows, this.total);

  final List<Json> rows;

  /// How many chats the list has in all.
  final int total;
}

/// What the sync needs from one profile's server connection.
abstract interface class SyncSource {
  Future<Result<List<AgentProfile>>> profiles();

  /// The [archived] or active chats from [offset], newest first.
  Future<Result<SessionRows>> sessionRows(int offset, {required bool archived});
}

/// How far the current pass is, and when the last full pass ended.
final class SyncProgress {
  const SyncProgress(
    this.done,
    this.total,
    this.lastSynced, {
    this.running = true,
  });

  final int done;
  final int total;
  final DateTime? lastSynced;

  /// False on the last report of a pass, whether it finished, failed or was
  /// stopped, so Settings never shows "Syncing 12 of 140" for a pass that is
  /// over.
  final bool running;
}

final class SyncEngine {
  SyncEngine({
    required SyncSource Function(String profile) sourceFor,
    required ChatHistorySync Function(String profile) historyFor,
    required OfflineStore store,
    required this.serverId,
    required bool Function() turnRunning,
    String Function()? activeProfile,
    this.pause = const Duration(milliseconds: 250),
    DateTime Function()? clock,
  }) : _sourceFor = sourceFor,
       _historyFor = historyFor,
       _store = store,
       _turnRunning = turnRunning,
       _activeProfile = activeProfile,
       _clock = clock ?? DateTime.now;

  /// Rows per list request, as the conversation list asks for.
  static const pageSize = 50;

  /// Chats fetched at the same time.
  static const workers = 2;

  /// Where the end of the last full pass is kept, so a restart can show it.
  static const stateKey = 'sync:state';

  final String serverId;
  final Duration pause;
  final SyncSource Function(String) _sourceFor;
  final ChatHistorySync Function(String) _historyFor;
  final OfflineStore _store;
  final bool Function() _turnRunning;
  final String Function()? _activeProfile;
  final DateTime Function() _clock;

  final _progress = StreamController<SyncProgress>.broadcast();
  Future<void>? _pass;
  int _generation = 0;
  int _passGeneration = -1;

  Stream<SyncProgress> get progress => _progress.stream;

  /// The latest report, for a screen opened after the pass began (the stream
  /// does not replay). Null before the first pass.
  SyncProgress? get current => _current;
  SyncProgress? _current;

  /// The end of the last full pass, from the saved state.
  Future<DateTime?> lastSynced() async {
    final saved = await _store.doc(serverId, stateKey);
    return DateTime.tryParse(saved?.body['last_synced'].string() ?? '');
  }

  /// Runs one pass, or joins the one already running. Never throws.
  Future<void> run() {
    final running = _pass;
    if (running != null && _passGeneration == _generation) return running;
    final generation = _passGeneration = _generation;
    // A stopped pass still winding down finishes before the next one starts.
    final pass = (running ?? Future<void>.value()).then(
      (_) => _runPass(generation),
    );
    _pass = pass;
    unawaited(
      pass.whenComplete(() {
        if (identical(_pass, pass)) _pass = null;
      }),
    );
    return pass;
  }

  /// The Settings button: the same as [run].
  Future<void> syncNow() => run();

  /// Ends the running pass after the chats in flight; saved work stays.
  void stop() => _generation++;

  Future<void> dispose() async {
    stop();
    await _progress.close();
  }

  Future<void> _runPass(int generation) async {
    bool live() => generation == _generation;
    var synced = await lastSynced();
    var done = 0;
    var total = 0;
    // Listing a big profile takes minutes before the first chat is known;
    // Settings shows "Syncing" for all of it.
    _emit(SyncProgress(0, 0, synced));
    try {
      final profiles = await _profiles();
      if (profiles == null || !live()) return;

      // One profile at a time, so a big one cannot keep the others waiting
      // for their first chat: the ones holding a push-flagged chat, then the
      // active profile, then the rest in the server's order.
      var complete = true;
      var failed = false;
      for (final profile in await _inOrder(profiles)) {
        final listed = await _list(profile, live);
        if (listed == null) {
          complete = false;
          continue;
        }
        complete &= listed.complete;
        if (!live()) return;

        // In tier order, keeping the server's order inside a tier.
        final ordered = [
          for (var tier = 0; tier <= 2; tier++)
            ...listed.jobs.where((j) => j.tier == tier),
        ];
        total += ordered.length;
        _emit(SyncProgress(done, total, synced));
        final queue = ordered.iterator;
        Future<void> worker() async {
          while (live()) {
            while (_turnRunning() && live()) {
              await Future<void>.delayed(_turnWait);
            }
            if (!live() || !queue.moveNext()) return;
            final job = queue.current;
            final result = await _historyFor(job.chat.profile).refresh(
              job.chat.sessionId,
              lastActive: job.lastActive,
              verifyTail: job.verifyTail,
            );
            if (result is Ok && job.priority) {
              await _store.clearSyncPriority(job.chat);
            }
            failed |= result is Err;
            done++;
            _emit(SyncProgress(done, total, synced));
            await Future<void>.delayed(pause);
          }
        }

        await Future.wait([for (var i = 0; i < workers; i++) worker()]);
        if (!live()) return;
      }

      if (failed || !complete) return;
      synced = _clock();
      await _store.putDoc(
        serverId,
        stateKey,
        Json.of({'last_synced': synced.toIso8601String()}),
      );
    } on Object {
      // A pass that breaks leaves what it saved; the next one carries on.
    } finally {
      _emit(SyncProgress(done, total, synced, running: false));
    }
  }

  Future<List<String>> _inOrder(List<String> profiles) async {
    final flagged = <String>{};
    for (final profile in profiles) {
      if ((await _store.prioritySessions(serverId, profile)).isNotEmpty) {
        flagged.add(profile);
      }
    }
    final active = _activeProfile?.call();
    int rank(String profile) =>
        flagged.contains(profile) ? 0 : (profile == active ? 1 : 2);
    // `sort` is not stable, so the server's order is the tie-break.
    final index = {for (var i = 0; i < profiles.length; i++) profiles[i]: i};
    return [...profiles]..sort((a, b) {
      final byRank = rank(a).compareTo(rank(b));
      return byRank != 0 ? byRank : index[a]!.compareTo(index[b]!);
    });
  }

  /// How often a pass looks again while a turn is running.
  Duration get _turnWait =>
      pause > Duration.zero ? pause : const Duration(milliseconds: 5);

  void _emit(SyncProgress progress) {
    _current = progress;
    if (!_progress.isClosed) _progress.add(progress);
  }

  Future<List<String>?> _profiles() async {
    final result = await _sourceFor('default').profiles();
    final names = result.valueOrNull?.map((p) => p.name).toList();
    if (names == null) return null;
    return names.isEmpty ? const ['default'] : names;
  }

  /// Lists one profile, saves the list, forgets chats the server no longer
  /// has (only after every page loaded), and picks the chats to fetch.
  Future<({List<_Job> jobs, bool complete})?> _list(
    String profile,
    bool Function() live,
  ) async {
    final source = _sourceFor(profile);
    final seen = <String>{};
    final jobs = <_Job>[];
    final priority = (await _store.prioritySessions(serverId, profile)).toSet();
    var complete = true;

    for (final archived in const [false, true]) {
      var offset = 0;
      while (live()) {
        final page = await source.sessionRows(offset, archived: archived);
        final rows = page.valueOrNull;
        if (rows == null) {
          complete = false;
          break;
        }
        await _store.upsertSessions(
          serverId,
          profile,
          rows.rows,
          archived: archived,
          offset: offset,
        );
        for (final row in rows.rows) {
          final id = row['id'].string();
          if (id.isEmpty) continue;
          seen.add(id);
          final job = await _pick(
            ChatKey(serverId, profile, id),
            row,
            priority: priority.contains(id),
            firstPage: offset == 0 && !archived,
          );
          if (job != null) jobs.add(job);
        }
        offset += rows.rows.length;
        if (rows.rows.length < pageSize || offset >= rows.total) break;
      }
      if (!complete) break;
    }

    if (!live()) return null;
    if (complete) await _store.removeSessionsNotIn(serverId, profile, seen);
    return (jobs: jobs, complete: complete);
  }

  /// Whether [chat] needs fetching, and how, from its list [row].
  Future<_Job?> _pick(
    ChatKey chat,
    Json row, {
    required bool priority,
    required bool firstPage,
  }) async {
    final count = row['message_count'].intOrNull;
    final active = row['last_active'];
    final lastActive = active.hasValue ? active.encode() : null;
    final state = await _store.syncedState(chat);

    _Job job(int tier, {bool verifyTail = false}) => _Job(
      chat,
      tier,
      lastActive: lastActive,
      verifyTail: verifyTail,
      priority: priority,
    );

    if (priority) return job(0, verifyTail: true);
    if (state == null) return job(1);
    if (count != null && count != state.messageCount) return job(2);
    if (lastActive != null) {
      return lastActive == state.lastActive ? null : job(2, verifyTail: true);
    }
    // No last-activity field: an undo and a new message keep the count, so
    // the newest chats have their last row checked every pass.
    return firstPage ? job(2, verifyTail: true) : null;
  }
}

final class _Job {
  const _Job(
    this.chat,
    this.tier, {
    required this.lastActive,
    required this.verifyTail,
    required this.priority,
  });

  final ChatKey chat;

  /// 0 push-flagged, 1 never saved, 2 changed.
  final int tier;
  final String? lastActive;
  final bool verifyTail;
  final bool priority;
}
