/// Messages, renames and deletes made while the server was away, kept on the
/// phone and sent when it is back.
///
/// The queue lives in the database (the `Outbox` table), so it survives the
/// app being killed. Each chat is flushed on its own, oldest first, one turn at
/// a time: a message waits for the reply to the one before it, as it would
/// have if the person had typed it then.
///
/// The one thing it must never do is send a message twice. A submit that timed
/// out may have reached Hermes, and an app killed mid-submit leaves the same
/// doubt, so before a message is first sent the chat's row count is written
/// into the queued item; any later attempt reads history first and skips the
/// submit if the message is already there.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:drift/drift.dart';

import '../../core/failure.dart';
import '../../core/json.dart';
import '../../core/result.dart';
import '../chat/attachment.dart';
import '../chat/chat_backend.dart';
import '../chat/chat_event.dart';
import '../chat/history_parser.dart';
import '../db/database.dart';
import '../genui/genui_parser.dart';
import 'history_sync.dart';
import 'offline_store.dart';
import 'read_cache.dart';

/// Something waiting in the queue.
sealed class OutboxItem {
  const OutboxItem({
    required this.id,
    required this.serverId,
    required this.profile,
    required this.sessionId,
    required this.localId,
    required this.createdAt,
    this.attempts = 0,
    this.nextAttemptAt,
    this.lastError,
  });

  /// The queue row's id; also the order items are sent in.
  final int id;
  final String serverId;
  final String profile;

  /// The chat it belongs to: a stored id, or a new chat's `local-` id until
  /// the server has made it.
  final String? sessionId;

  /// Matches the item to what the screen shows for it.
  final String localId;
  final DateTime createdAt;
  final int attempts;

  /// Not tried again before this; null when it may go at once.
  final DateTime? nextAttemptAt;

  /// Why the last attempt failed, so a stuck item can say why.
  final String? lastError;
}

/// A message for a chat (or the first message of a new one).
final class QueuedSend extends OutboxItem {
  const QueuedSend({
    required super.id,
    required super.serverId,
    required super.profile,
    required super.sessionId,
    required super.localId,
    required super.createdAt,
    required this.text,
    this.attachments = const [],
    this.newChat = false,
    super.attempts,
    super.nextAttemptAt,
    super.lastError,
  });

  final String text;
  final List<Attachment> attachments;

  /// The chat does not exist on the server yet: sending creates it.
  final bool newChat;
}

final class QueuedRename extends OutboxItem {
  const QueuedRename({
    required super.id,
    required super.serverId,
    required super.profile,
    required super.sessionId,
    required super.localId,
    required super.createdAt,
    required this.title,
    this.previousTitle,
    super.attempts,
    super.nextAttemptAt,
    super.lastError,
  });

  final String title;

  /// What the chat was called, to name it in a refusal.
  final String? previousTitle;
}

final class QueuedDelete extends OutboxItem {
  const QueuedDelete({
    required super.id,
    required super.serverId,
    required super.profile,
    required super.sessionId,
    required super.localId,
    required super.createdAt,
    super.attempts,
    super.nextAttemptAt,
    super.lastError,
  });
}

/// The server refused a queued item, which has been dropped.
final class OutboxNotice {
  const OutboxNotice(this.text, this.sessionId, {this.itemId});

  final String text;
  final String? sessionId;

  /// The dropped item, so the screen can take its message away.
  final int? itemId;
}

/// One server's queue.
final class OutboxEngine {
  OutboxEngine(
    this._db, {
    required this.serverId,
    required ChatBackend Function(String profile) backendFor,
    DateTime Function()? clock,
  }) : _backendFor = backendFor,
       _clock = clock ?? DateTime.now,
       _store = OfflineStore(_db, clock: clock);

  /// Longest wait between tries of an item the server could not be reached
  /// for.
  static const maxBackoff = Duration(minutes: 5);

  /// How long a queued message may wait for the reply to the one before it.
  static const turnTimeout = Duration(minutes: 10);

  final IrisDatabase _db;
  final String serverId;
  final ChatBackend Function(String profile) _backendFor;
  final DateTime Function() _clock;
  final OfflineStore _store;

  final _notices = StreamController<OutboxNotice>.broadcast();
  final _created =
      StreamController<({String localId, String storedId})>.broadcast();

  /// Refusals, for the screen to show.
  Stream<OutboxNotice> get notices => _notices.stream;

  /// A queued new chat that the server has now made, with its real id.
  Stream<({String localId, String storedId})> get created => _created.stream;

  Timer? _retry;
  bool _flushing = false;
  bool _again = false;
  bool _disposed = false;

  void dispose() {
    _disposed = true;
    _retry?.cancel();
    unawaited(_notices.close());
    unawaited(_created.close());
  }

  // --- Queueing -------------------------------------------------------------

  static final _random = math.Random.secure();

  static String _newLocalId() {
    final bytes = List.generate(12, (_) => _random.nextInt(256));
    return 'local-${bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join()}';
  }

  /// Queues [text] for [storedId], or for a new chat when it is null (the
  /// item's `localId` is then the chat's id until the server makes it).
  Future<QueuedSend> queueSend(
    String profile,
    String? storedId,
    String text, {
    List<Attachment> attachments = const [],
  }) async {
    final localId = _newLocalId();
    final newChat = storedId == null;
    final id = await _insert(
      profile,
      storedId ?? localId,
      OutboxKind.sendMessage,
      localId,
      {
        'text': text,
        'newChat': newChat,
        'attachments': [
          for (final file in attachments)
            {'name': file.name, 'data': base64Encode(file.bytes)},
        ],
      },
    );
    return (await _item(id))! as QueuedSend;
  }

  Future<QueuedRename> queueRename(
    String profile,
    String storedId,
    String title, {
    String? previous,
  }) async {
    final id = await _insert(
      profile,
      storedId,
      OutboxKind.renameSession,
      _newLocalId(),
      {'title': title, 'previousTitle': ?previous},
    );
    return (await _item(id))! as QueuedRename;
  }

  /// Queues deleting [storedId] and drops its waiting messages. A chat that
  /// only exists in the queue is simply forgotten: null, nothing to send.
  Future<QueuedDelete?> queueDelete(String profile, String storedId) async {
    final waiting = await (_db.select(
      _db.outbox,
    )..where((t) => _ofChat(t, profile, storedId))).get();
    final local = waiting.any(
      (row) =>
          row.kind == OutboxKind.sendMessage &&
          Json.decode(row.payloadJson)['newChat'].boolean(),
    );
    await (_db.delete(_db.outbox)..where(
          (t) =>
              _ofChat(t, profile, storedId) &
              (local
                  ? const Constant(true)
                  : t.kind.equalsValue(OutboxKind.sendMessage)),
        ))
        .go();
    if (local) {
      await _store.forgetChat(ChatKey(serverId, profile, storedId));
      return null;
    }
    final id = await _insert(
      profile,
      storedId,
      OutboxKind.deleteSession,
      _newLocalId(),
      const {},
    );
    return (await _item(id))! as QueuedDelete;
  }

  Future<void> cancel(int id) =>
      (_db.delete(_db.outbox)..where((t) => t.id.equals(id))).go();

  Expression<bool> _ofChat(Outbox t, String profile, String sessionId) =>
      t.serverId.equals(serverId) &
      t.profile.equals(profile) &
      t.sessionId.equals(sessionId);

  Future<int> _insert(
    String profile,
    String sessionId,
    OutboxKind kind,
    String localId,
    Map<String, Object?> payload,
  ) => _db
      .into(_db.outbox)
      .insert(
        OutboxCompanion.insert(
          serverId: serverId,
          profile: Value(profile),
          sessionId: Value(sessionId),
          kind: kind,
          payloadJson: jsonEncode(payload),
          localId: localId,
          createdAt: _clock(),
        ),
      );

  // --- Reading --------------------------------------------------------------

  SimpleSelectStatement<$OutboxTable, OutboxData> _forProfile(String profile) =>
      _db.select(_db.outbox)
        ..where((t) => t.serverId.equals(serverId) & t.profile.equals(profile))
        ..orderBy([(t) => OrderingTerm.asc(t.id)]);

  Future<List<OutboxItem>> pending(String profile) async => [
    for (final row in await _forProfile(profile).get()) ?_toItem(row),
  ];

  Stream<List<OutboxItem>> watch(String profile) => _forProfile(
    profile,
  ).watch().map((rows) => [for (final row in rows) ?_toItem(row)]);

  Future<OutboxItem?> _item(int id) async {
    final row = await (_db.select(
      _db.outbox,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    return row == null ? null : _toItem(row);
  }

  static OutboxItem? _toItem(OutboxData row) {
    final payload = Json.decode(row.payloadJson);
    return switch (row.kind) {
      OutboxKind.sendMessage => QueuedSend(
        id: row.id,
        serverId: row.serverId,
        profile: row.profile,
        sessionId: row.sessionId,
        localId: row.localId,
        createdAt: row.createdAt,
        attempts: row.attempts,
        nextAttemptAt: row.nextAttemptAt,
        lastError: row.lastError,
        text: payload['text'].string(),
        newChat: payload['newChat'].boolean(),
        attachments: [
          for (final file in payload['attachments'].list)
            if (_bytes(file['data'].string()) case final bytes?)
              Attachment(name: file['name'].string('file'), bytes: bytes),
        ],
      ),
      OutboxKind.renameSession => QueuedRename(
        id: row.id,
        serverId: row.serverId,
        profile: row.profile,
        sessionId: row.sessionId,
        localId: row.localId,
        createdAt: row.createdAt,
        attempts: row.attempts,
        nextAttemptAt: row.nextAttemptAt,
        lastError: row.lastError,
        title: payload['title'].string(),
        previousTitle: payload['previousTitle'].stringOrNull,
      ),
      OutboxKind.deleteSession => QueuedDelete(
        id: row.id,
        serverId: row.serverId,
        profile: row.profile,
        sessionId: row.sessionId,
        localId: row.localId,
        createdAt: row.createdAt,
        attempts: row.attempts,
        nextAttemptAt: row.nextAttemptAt,
        lastError: row.lastError,
      ),
      // Kinds this engine does not send are left alone.
      _ => null,
    };
  }

  static Uint8List? _bytes(String data) {
    try {
      return base64Decode(data);
    } on FormatException {
      return null;
    }
  }

  // --- Flushing -------------------------------------------------------------

  /// Sends whatever is due. Called when the link comes up; a call while a
  /// flush is running makes that flush look again when it is done.
  Future<void> flush() async {
    if (_disposed) return;
    if (_flushing) {
      _again = true;
      return;
    }
    _flushing = true;
    try {
      do {
        _again = false;
        final rows =
            await (_db.select(_db.outbox)
                  ..where((t) => t.serverId.equals(serverId))
                  ..orderBy([(t) => OrderingTerm.asc(t.id)]))
                .get();
        final chats = <String, ({String profile, String session})>{};
        for (final row in rows) {
          if (_toItem(row) == null) continue;
          final session = row.sessionId ?? row.localId;
          chats['${row.profile}\n$session'] ??= (
            profile: row.profile,
            session: session,
          );
        }
        await Future.wait([
          for (final chat in chats.values)
            _flushChat(chat.profile, chat.session),
        ]);
      } while (_again && !_disposed);
    } finally {
      _flushing = false;
    }
    _scheduleRetry();
  }

  /// The items of one chat, oldest first, until one has to wait.
  Future<void> _flushChat(String profile, String session) async {
    final backend = _backendFor(profile);
    var chatId = session;
    String? runtimeId;
    while (!_disposed) {
      final rows =
          await (_db.select(_db.outbox)
                ..where((t) => _ofChat(t, profile, chatId))
                ..orderBy([(t) => OrderingTerm.asc(t.id)])
                ..limit(1))
              .get();
      if (rows.isEmpty) return;
      final row = rows.single;
      final item = _toItem(row);
      if (item == null) return;
      if (row.nextAttemptAt case final due? when due.isAfter(_clock())) return;

      final _Step step;
      switch (item) {
        case QueuedSend():
          final sent = await _send(backend, row, item, runtimeId);
          step = sent.step;
          runtimeId = sent.runtimeId ?? runtimeId;
          chatId = sent.storedId ?? chatId;
        case QueuedRename(:final title):
          step = _after(
            row,
            item,
            await backend.rename(chatId, title),
            refused: (reason) async =>
                "Couldn't rename ${item.previousTitle ?? await _title(profile, chatId)}: $reason",
          );
        case QueuedDelete():
          final result = await backend.delete(chatId);
          if (result is Ok) {
            await _store.forgetChat(ChatKey(serverId, profile, chatId));
          }
          step = _after(
            row,
            item,
            result,
            refused: (reason) async =>
                "Couldn't delete ${await _title(profile, chatId)}: $reason",
          );
      }
      switch (await step) {
        case _Next.go:
          continue;
        case _Next.stop:
          return;
        case _Next.waitTurn:
          // The next message goes only once this reply has ended.
          final more =
              await (_db.select(_db.outbox)
                    ..where((t) => _ofChat(t, profile, chatId))
                    ..limit(1))
                  .get();
          if (more.isEmpty) return;
          if (!await _turnEnded(backend, runtimeId!)) return;
      }
    }
  }

  /// Whether a failed try leaves the item waiting for the next one. The
  /// server being out of reach is one case; the link not being signed in
  /// yet, its cookie or access pass needing renewal, or the connection being
  /// replaced mid-call, is the other: nothing was refused, so a person's message must not be dropped for it. Only an
  /// answer from the server ("no such chat", "title too long") is a refusal.
  static bool _waits(IrisFailure failure) =>
      ReadCache.unreachable(failure) ||
      switch (failure.kind) {
        FailureKind.unauthorized ||
        FailureKind.accessGate ||
        FailureKind.tls ||
        FailureKind.cancelled => true,
        _ => false,
      };

  Future<_Next> _after(
    OutboxData row,
    OutboxItem item,
    Result<void> result, {
    required FutureOr<String> Function(String reason) refused,
  }) async {
    switch (result) {
      case Ok():
        await cancel(row.id);
        return _Next.go;
      case Err(:final failure) when _waits(failure):
        await _backOff(row, failure);
        return _Next.stop;
      case Err(:final failure):
        await cancel(row.id);
        _notice(await refused(_reason(failure)), item.sessionId, item.id);
        return _Next.go;
    }
  }

  Future<({Future<_Next> step, String? runtimeId, String? storedId})> _send(
    ChatBackend backend,
    OutboxData row,
    QueuedSend item,
    String? knownRuntime,
  ) async {
    final payload = Json.decode(row.payloadJson);
    var runtimeId = knownRuntime;
    String? storedId;
    var chatId = item.sessionId ?? item.localId;
    final key = ChatKey(serverId, item.profile, chatId);

    Future<_Next> refuse(IrisFailure failure) async {
      await cancel(row.id);
      _notice(
        "Couldn't send to ${await _title(item.profile, chatId)}: ${_reason(failure)}",
        item.sessionId,
        item.id,
      );
      return _Next.go;
    }

    Future<_Next> failed(IrisFailure failure) async {
      if (!_waits(failure)) return refuse(failure);
      await _backOff(row, failure);
      return _Next.stop;
    }

    ({Future<_Next> step, String? runtimeId, String? storedId}) done(
      Future<_Next> step,
    ) => (step: step, runtimeId: runtimeId, storedId: storedId);

    // The chat: made now, or attached to.
    if (item.newChat) {
      switch (await backend.create()) {
        case Err(:final failure):
          return done(failed(failure));
        case Ok(:final value):
          runtimeId = value.runtimeId;
          storedId = value.storedId;
          await _adopt(item.profile, key, value.storedId);
          chatId = value.storedId;
      }
    } else if (runtimeId == null) {
      switch (await backend.resume(chatId)) {
        case Err(:final failure):
          return done(failed(failure));
        case Ok(:final value):
          runtimeId = value.runtimeId;
      }
    }

    // Already sent once? Then only if history does not have it.
    final firstCount = payload['rowsAtFirstTry'].intOrNull;
    if (firstCount != null) {
      switch (await _alreadyStored(backend, item, chatId, firstCount)) {
        case Err(:final failure):
          return done(failed(failure));
        case Ok(value: true):
          await cancel(row.id);
          return done(Future.value(_Next.go));
        case Ok():
      }
    } else {
      final count = item.newChat || storedId != null
          ? 0
          : await _rowCount(backend, item.profile, chatId);
      await _setPayload(row.id, {..._map(payload), 'rowsAtFirstTry': count});
    }

    final references = <String>[];
    for (final file in item.attachments) {
      switch (await backend.attach(runtimeId, file)) {
        case Err(:final failure):
          return done(failed(failure));
        case Ok(:final value):
          if (value != null) references.add(value);
      }
    }

    final submitted = await backend.submit(
      runtimeId,
      promptWithReferences(item.text, references),
    );
    switch (submitted) {
      case Ok():
        await cancel(row.id);
        return done(Future.value(_Next.waitTurn));
      case Err(:final failure) when failure.kind == FailureKind.offline:
        // No socket: it certainly did not go, so the next try need not check.
        await _setPayload(row.id, _map(payload)..remove('rowsAtFirstTry'));
        return done(failed(failure));
      case Err(:final failure):
        return done(failed(failure));
    }
  }

  /// Gives a queued new chat its real id everywhere the phone keeps it.
  Future<void> _adopt(String profile, ChatKey local, String storedId) async {
    await (_db.update(_db.outbox)
          ..where((t) => _ofChat(t, profile, local.sessionId)))
        .write(OutboxCompanion(sessionId: Value(storedId)));
    final rows = await (_db.select(
      _db.outbox,
    )..where((t) => _ofChat(t, profile, storedId))).get();
    for (final row in rows) {
      final payload = Json.decode(row.payloadJson);
      if (payload['newChat'].boolean()) {
        await _setPayload(row.id, {..._map(payload), 'newChat': false});
      }
    }
    await _store.moveChat(local, storedId);
    if (!_created.isClosed) {
      _created.add((localId: local.sessionId, storedId: storedId));
    }
  }

  /// Whether Hermes already stored [item] after [firstCount] rows.
  Future<Result<bool>> _alreadyStored(
    ChatBackend backend,
    QueuedSend item,
    String storedId,
    int firstCount,
  ) async {
    if (backend is! HistoryRowsSource) return const Ok(false);
    final sync = ChatHistorySync(
      _store,
      backend as HistoryRowsSource,
      serverId: serverId,
      profile: item.profile,
    );
    final refreshed = await sync.refresh(storedId);
    if (refreshed case Err(:final failure)) return Err(failure);
    final chat = ChatKey(serverId, item.profile, storedId);
    final count = await _store.rowCount(chat);
    final wanted = IrisActionEnvelope.strip(item.text).trim();
    for (final saved in await _store.rows(chat, from: firstCount, to: count)) {
      if (saved.row['role'].string().trim().toLowerCase() != 'user') continue;
      final text = IrisActionEnvelope.strip(
        HistoryParser.contentOf(saved.row),
      ).trim();
      // A prompt with files carries their references first.
      if (text == wanted || text.endsWith('\n\n$wanted')) {
        return const Ok(true);
      }
    }
    return const Ok(false);
  }

  /// The chat's row count before a first send: the server's, else what is
  /// saved.
  Future<int> _rowCount(
    ChatBackend backend,
    String profile,
    String storedId,
  ) async {
    if (backend case final HistoryRowsSource rows) {
      final counted = await rows.messageCount(storedId);
      if (counted case Ok(:final value)) return value;
    }
    return _store.rowCount(ChatKey(serverId, profile, storedId));
  }

  /// Waits for [runtimeId]'s turn to end. False when the link dropped or it
  /// took too long, so the rest of the chat waits for the next flush.
  Future<bool> _turnEnded(ChatBackend backend, String runtimeId) async {
    final ended = Completer<bool>();
    final events = backend.events.listen((event) {
      if (event.sessionId != runtimeId) return;
      if (event is MessageCompleted ||
          event is TurnFailed ||
          event is TurnInterrupted) {
        if (!ended.isCompleted) ended.complete(true);
      }
    });
    final link = backend.liveChanges.listen((live) {
      if (!live && !ended.isCompleted) ended.complete(false);
    });
    try {
      return await ended.future.timeout(turnTimeout, onTimeout: () => false);
    } finally {
      await events.cancel();
      await link.cancel();
    }
  }

  /// A payload as a map that can be copied and changed.
  static Map<String, Object?> _map(Json payload) => <String, Object?>{
    if (payload.raw case final Map<Object?, Object?> raw)
      for (final e in raw.entries) '${e.key}': e.value,
  };

  Future<void> _setPayload(int id, Map<String, Object?> payload) =>
      (_db.update(_db.outbox)..where((t) => t.id.equals(id))).write(
        OutboxCompanion(payloadJson: Value(jsonEncode(payload))),
      );

  Future<void> _backOff(OutboxData row, IrisFailure failure) {
    final attempts = row.attempts + 1;
    final seconds = math.min(
      math.pow(2, attempts).toInt(),
      maxBackoff.inSeconds,
    );
    return (_db.update(_db.outbox)..where((t) => t.id.equals(row.id))).write(
      OutboxCompanion(
        attempts: Value(attempts),
        nextAttemptAt: Value(_clock().add(Duration(seconds: seconds))),
        lastError: Value(_reason(failure)),
      ),
    );
  }

  /// Tries again when the earliest backed-off item is due.
  void _scheduleRetry() {
    _retry?.cancel();
    if (_disposed) return;
    unawaited(() async {
      final query = _db.selectOnly(_db.outbox)
        ..addColumns([_db.outbox.nextAttemptAt.min()])
        ..where(_db.outbox.serverId.equals(serverId));
      final DateTime? next;
      try {
        next = (await query.getSingle()).read(_db.outbox.nextAttemptAt.min());
      } on Object {
        // The database closed under us (the app is going away).
        return;
      }
      if (next == null || _disposed) return;
      final wait = next.difference(_clock());
      _retry = Timer(
        wait.isNegative ? Duration.zero : wait,
        () => unawaited(flush()),
      );
    }());
  }

  Future<String> _title(String profile, String chatId) async =>
      await _store.chatTitle(ChatKey(serverId, profile, chatId)) ?? 'a chat';

  static String _reason(IrisFailure failure) =>
      failure.message?.trim().isNotEmpty ?? false
      ? failure.message!.trim()
      : switch (failure.kind) {
          FailureKind.notFound => 'it no longer exists',
          FailureKind.unauthorized || FailureKind.accessGate => 'not signed in',
          _ => 'the server said no',
        };

  void _notice(String text, String? sessionId, int itemId) {
    if (!_notices.isClosed) {
      _notices.add(OutboxNotice(text, sessionId, itemId: itemId));
    }
  }
}

enum _Next {
  /// Done with this item; take the next.
  go,

  /// This chat waits for a later flush.
  stop,

  /// Sent; the next message waits for this reply.
  waitTurn,
}

typedef _Step = Future<_Next>;
