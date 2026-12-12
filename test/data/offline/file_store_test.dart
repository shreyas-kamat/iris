/// Seen images kept on the phone: least recently used cleared past the cap,
/// pinned files never.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/data/db/database.dart';
import 'package:iris/data/offline/file_store.dart';

void main() {
  late IrisDatabase db;
  late Directory root;
  late FileStore files;
  late DateTime now;

  Uint8List bytes(int n, [int fill = 1]) =>
      Uint8List.fromList(List.filled(n, fill));

  FileStore storeWith({int capBytes = 1000}) => FileStore(
    db,
    root,
    capBytes: capBytes,
    clock: () => now = now.add(const Duration(minutes: 1)),
  );

  setUp(() async {
    db = IrisDatabase(NativeDatabase.memory());
    for (final id in ['s1', 's2']) {
      await db
          .into(db.servers)
          .insert(
            ServersCompanion.insert(id: id, baseUrl: 'http://$id', label: id),
          );
    }
    root = await Directory.systemTemp.createTemp('iris-files-');
    now = DateTime.utc(2026, 12, 2);
    files = storeWith();
  });

  tearDown(() async {
    await db.close();
    await root.delete(recursive: true);
  });

  test('a write then read returns the bytes', () async {
    await files.write('media:s1:/a.png', 's1', bytes(10, 7));

    expect(await files.read('media:s1:/a.png'), bytes(10, 7));
    expect(await files.read('media:s1:/missing.png'), isNull);
    expect(await files.totalBytes(), 10);
  });

  test('going over the cap removes the least recently used first', () async {
    await files.write('k1', 's1', bytes(300));
    await files.write('k2', 's1', bytes(300));
    await files.write('k3', 's1', bytes(300));
    await files.read('k1');

    await files.write('k4', 's1', bytes(300));

    expect(await files.read('k2'), isNull);
    for (final key in ['k1', 'k3', 'k4']) {
      expect(await files.read(key), isNotNull, reason: key);
    }
    expect(await files.totalBytes(), 900);
    expect(root.listSync(), hasLength(3));
  });

  test('pinned files are never evicted', () async {
    await files.write('outbox:1:0', 's1', bytes(600), pinned: true);
    await files.write('k1', 's1', bytes(300));
    await files.write('k2', 's1', bytes(300));

    expect(await files.read('outbox:1:0'), isNotNull);
    expect(await files.read('k1'), isNull);
    expect(await files.read('k2'), isNotNull);

    await files.unpin('outbox:1:0');
    await files.write('k3', 's1', bytes(300));
    expect(await files.read('outbox:1:0'), isNull);
  });

  test('clear keeps pinned files', () async {
    await files.write('outbox:1:0', 's1', bytes(10), pinned: true);
    await files.write('k1', 's1', bytes(10));

    await files.clear();

    expect(await files.read('outbox:1:0'), isNotNull);
    expect(await files.read('k1'), isNull);
    expect(root.listSync(), hasLength(1));
  });

  test("forgetServer removes that server's files only", () async {
    await files.write('media:s1:/a.png', 's1', bytes(10));
    await files.write('media:s2:/a.png', 's2', bytes(10));

    await files.forgetServer('s1');

    expect(await files.read('media:s1:/a.png'), isNull);
    expect(await files.read('media:s2:/a.png'), isNotNull);
    expect(root.listSync(), hasLength(1));
  });

  test('a saved copy is kept and served offline', () async {
    var fetches = 0;
    Future<Uint8List?> fetch() async {
      fetches++;
      return bytes(5, 3);
    }

    final online = await files.remember('web:https://x/a.png', '', fetch);
    final offline = await files.remember(
      'web:https://x/a.png',
      '',
      fetch,
      live: false,
    );
    final missing = await files.remember(
      'web:https://x/b.png',
      '',
      fetch,
      live: false,
    );

    expect(online, bytes(5, 3));
    expect(offline, bytes(5, 3));
    expect(missing, isNull);
    expect(fetches, 1);
  });
}
