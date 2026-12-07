/// The offline line under every header, and the controls that need the server.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/design/components/offline_line.dart';
import 'package:iris/design/platform/iris_scaffold.dart';

import '../support/harness.dart';

Widget _screen({OfflineScope? scope, Widget? body}) {
  final screen = IrisScaffold(
    header: const SizedBox(height: 40),
    body: body ?? const SizedBox.expand(),
  );
  return themed(
    scope == null
        ? screen
        : OfflineScope(offline: scope.offline, line: scope.line, child: screen),
  );
}

void main() {
  testWidgets('the line shows the saved age offline and nothing online', (
    tester,
  ) async {
    await tester.pumpWidget(
      _screen(
        scope: const OfflineScope(
          offline: true,
          line: 'Offline · saved 2h ago',
          child: SizedBox.shrink(),
        ),
      ),
    );
    expect(find.text('Offline · saved 2h ago'), findsOneWidget);

    await tester.pumpWidget(
      _screen(
        scope: const OfflineScope(
          offline: false,
          line: null,
          child: SizedBox.shrink(),
        ),
      ),
    );
    expect(find.textContaining('Offline'), findsNothing);

    // No scope at all (tests, the gallery) is the same as online.
    await tester.pumpWidget(_screen());
    expect(find.textContaining('Offline'), findsNothing);
  });

  testWidgets('not saved yet when nothing was saved', (tester) async {
    await tester.pumpWidget(
      _screen(
        scope: const OfflineScope(
          offline: true,
          line: 'Offline · not saved yet',
          child: SizedBox.shrink(),
        ),
      ),
    );
    expect(find.text('Offline · not saved yet'), findsOneWidget);
  });

  testWidgets('a screen can leave the line out', (tester) async {
    await tester.pumpWidget(
      themed(
        const OfflineScope(
          offline: true,
          line: 'Offline · saved 2h ago',
          child: IrisScaffold(
            header: SizedBox(height: 40),
            body: SizedBox.expand(),
            showsOfflineLine: false,
          ),
        ),
      ),
    );
    expect(find.textContaining('Offline'), findsNothing);
  });

  group('NeedsServer', () {
    Widget wrap({required bool offline, required VoidCallback onTap}) => themed(
      OfflineScope(
        offline: offline,
        line: offline ? 'Offline · saved 2h ago' : null,
        child: Center(
          child: NeedsServer(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: const SizedBox(
                width: 100,
                height: 40,
                key: Key('control'),
              ),
            ),
          ),
        ),
      ),
    );

    testWidgets('controls are disabled offline with the hint', (tester) async {
      var taps = 0;
      await tester.pumpWidget(wrap(offline: true, onTap: () => taps++));
      await tester.tap(find.byKey(const Key('control')), warnIfMissed: false);
      expect(taps, 0);
      expect(
        tester.getSemantics(find.byKey(const Key('control'))).hint,
        'Needs your server',
      );
    });

    testWidgets('controls work online', (tester) async {
      var taps = 0;
      await tester.pumpWidget(wrap(offline: false, onTap: () => taps++));
      await tester.tap(find.byKey(const Key('control')));
      expect(taps, 1);
    });
  });
}
