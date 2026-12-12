/// Images Iris has shown, kept on the phone so they still show offline.
///
/// One directory for every server, capped at 500 MB in all. After each save,
/// the least recently used files go until the total is under the cap; the
/// server keeps its own copy, so a cleared file is fetched again when opened
/// online. Pinned files (an attachment still waiting to be sent) are never
/// cleared. Keys: `media:<serverId>:<path>`, `web:<url>`, `outbox:<id>:<n>`.
library;

import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import '../db/database.dart';

final class FileStore {
  FileStore(
    this._db,
    this.root, {
    this.capBytes = 500 * 1024 * 1024,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final IrisDatabase _db;
  final Directory root;
  final int capBytes;
  final DateTime Function() _clock;
  final _random = Random.secure();

  /// The saved bytes of [key], or null. A hit counts as a use.
  Future<Uint8List?> read(String key) async {
    try {
      final row = await _row(key);
      if (row == null) return null;
      final file = _file(row.fileName);
      if (!file.existsSync()) {
        await _deleteRow(key);
        return null;
      }
      final bytes = await file.readAsBytes();
      await (_db.update(_db.cachedFiles)..where((t) => t.key.equals(key)))
          .write(CachedFilesCompanion(lastUsed: Value(_clock())));
      return bytes;
    } on Object {
      return null;
    }
  }

  /// Saves [bytes] under [key], replacing what was there, then clears the
  /// least recently used files past the cap.
  Future<void> write(
    String key,
    String serverId,
    Uint8List bytes, {
    String? contentType,
    bool pinned = false,
  }) async {
    try {
      final previous = await _row(key);
      final name = _newName();
      await root.create(recursive: true);
      await _file(name).writeAsBytes(bytes, flush: true);
      await _db
          .into(_db.cachedFiles)
          .insertOnConflictUpdate(
            CachedFilesCompanion.insert(
              key: key,
              serverId: serverId,
              fileName: name,
              bytes: bytes.length,
              lastUsed: _clock(),
              contentType: Value(contentType),
              pinned: Value(pinned),
            ),
          );
      if (previous != null) _deleteFile(previous.fileName);
      await _evict();
    } on Object {
      // A copy that cannot be saved is simply not there offline.
    }
  }

  /// The saved copy of [key] if there is one; otherwise, while [live], what
  /// [fetch] brings, saved for next time. Null offline without a copy, or
  /// when the fetch fails.
  Future<Uint8List?> remember(
    String key,
    String serverId,
    Future<Uint8List?> Function() fetch, {
    bool live = true,
  }) async {
    final saved = await read(key);
    if (saved != null || !live) return saved;
    final fetched = await fetch();
    if (fetched != null && fetched.isNotEmpty) {
      await write(key, serverId, fetched);
    }
    return fetched;
  }

  /// [key] may now be cleared like any other file.
  Future<void> unpin(String key) =>
      (_db.update(_db.cachedFiles)..where((t) => t.key.equals(key))).write(
        const CachedFilesCompanion(pinned: Value(false)),
      );

  Future<int> totalBytes() async {
    final sum = _db.cachedFiles.bytes.sum();
    final row = await (_db.selectOnly(
      _db.cachedFiles,
    )..addColumns([sum])).getSingle();
    return row.read(sum) ?? 0;
  }

  /// Settings → Clear saved files. History is not touched; pinned files stay.
  Future<void> clear() => _remove(
    _db.select(_db.cachedFiles)..where((t) => t.pinned.equals(false)),
  );

  /// Removes [serverId]'s files, before the database forgets the server.
  Future<void> forgetServer(String serverId) => _remove(
    _db.select(_db.cachedFiles)..where((t) => t.serverId.equals(serverId)),
  );

  Future<void> _evict() async {
    var total = await totalBytes();
    if (total <= capBytes) return;
    final oldest =
        await (_db.select(_db.cachedFiles)
              ..where((t) => t.pinned.equals(false))
              ..orderBy([(t) => OrderingTerm.asc(t.lastUsed)]))
            .get();
    for (final row in oldest) {
      if (total <= capBytes) break;
      await _deleteRow(row.key);
      _deleteFile(row.fileName);
      total -= row.bytes;
    }
  }

  Future<void> _remove(
    SimpleSelectStatement<$CachedFilesTable, CachedFile> rows,
  ) async {
    try {
      for (final row in await rows.get()) {
        await _deleteRow(row.key);
        _deleteFile(row.fileName);
      }
    } on Object {
      // Whatever is left is cleared by the cap later.
    }
  }

  Future<CachedFile?> _row(String key) => (_db.select(
    _db.cachedFiles,
  )..where((t) => t.key.equals(key))).getSingleOrNull();

  Future<void> _deleteRow(String key) =>
      (_db.delete(_db.cachedFiles)..where((t) => t.key.equals(key))).go();

  void _deleteFile(String name) {
    try {
      final file = _file(name);
      if (file.existsSync()) file.deleteSync();
    } on Object {
      // Already gone.
    }
  }

  File _file(String name) => File(p.join(root.path, name));

  /// A random name: keys hold URLs and paths, which are not safe file names.
  String _newName() => [
    for (var i = 0; i < 16; i++)
      _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
}
