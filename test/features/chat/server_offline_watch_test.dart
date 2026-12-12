/// When a running reply goes quiet: ping, and mark the chat only if the
/// server is really gone.
library;

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/core/failure.dart';
import 'package:iris/core/result.dart';
import 'package:iris/features/chat/server_offline_watch.dart';

void main() {
  late int pings;
  late int marks;
  late Future<Result<void>> Function() answer;

  ServerOfflineWatch watch() => ServerOfflineWatch(
    ping: () {
      pings++;
      return answer();
    },
    onOffline: () => marks++,
  );

  setUp(() {
    pings = 0;
    marks = 0;
    answer = () async => const Ok(null);
  });

  test('silence then a failed ping marks once', () {
    fakeAsync((async) {
      answer = () async => const Err(IrisFailure.offline());
      final w = watch()..turnStarted();
      async.elapse(const Duration(seconds: 44));
      expect(pings, 0);
      async.elapse(const Duration(seconds: 2));
      expect(pings, 1);
      expect(marks, 1);
      async.elapse(const Duration(minutes: 5));
      expect(marks, 1);
      w.dispose();
    });
  });

  test('pings that answer keep waiting without a marker', () {
    fakeAsync((async) {
      final w = watch()..turnStarted();
      async.elapse(const Duration(minutes: 3));
      expect(pings, greaterThanOrEqualTo(3));
      expect(marks, 0);
      w.dispose();
    });
  });

  test('events reset the silence', () {
    fakeAsync((async) {
      final w = watch()..turnStarted();
      for (var i = 0; i < 10; i++) {
        async.elapse(const Duration(seconds: 30));
        w.eventSeen();
      }
      expect(pings, 0);
      w.dispose();
    });
  });

  test('a ping that does not answer in 10 s marks', () {
    fakeAsync((async) {
      answer = () => Completer<Result<void>>().future;
      final w = watch()..turnStarted();
      async.elapse(const Duration(seconds: 46));
      expect(pings, 1);
      expect(marks, 0);
      async.elapse(const Duration(seconds: 10));
      expect(marks, 1);
      w.dispose();
    });
  });

  test('a link drop during a turn marks at once', () {
    fakeAsync((async) {
      final w = watch()..turnStarted();
      async.elapse(const Duration(seconds: 5));
      w.linkLost();
      async.flushMicrotasks();
      expect(marks, 1);
      expect(pings, 0);
      w.dispose();
    });
  });

  test('no second marker until the link has come back', () {
    fakeAsync((async) {
      final w = watch()..turnStarted();
      w.linkLost();
      w.linkLost();
      async.elapse(const Duration(minutes: 2));
      expect(marks, 1);

      w
        ..linkBack()
        ..turnStarted()
        ..linkLost();
      expect(marks, 2);
      w.dispose();
    });
  });

  test('idle chats are never checked', () {
    fakeAsync((async) {
      final w = watch();
      async.elapse(const Duration(minutes: 5));
      w.linkLost();
      expect(pings, 0);
      expect(marks, 0);

      w
        ..linkBack()
        ..turnStarted()
        ..turnEnded();
      async.elapse(const Duration(minutes: 5));
      expect(pings, 0);
      w.dispose();
    });
  });
}
