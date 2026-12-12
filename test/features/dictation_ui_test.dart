import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/design/components/glass.dart';
import 'package:iris/design/components/iris_voice_orb.dart';
import 'package:iris/design/theme/iris_theme.dart';
import 'package:iris/design/tokens/palette.dart';
import 'package:iris/features/chat/composer.dart';

import '../support/harness.dart';

void main() {
  Future<void> pump(
    WidgetTester tester, {
    Duration? recording,
    bool transcribing = false,
    Stream<double>? level,
    VoidCallback? onStop,
    VoidCallback? onCancel,
    Duration maxRecording = const Duration(minutes: 2),
    double? width,
    bool animated = false,
    double scale = 1,
  }) async {
    final composer = Composer(
      controller: TextEditingController(),
      running: false,
      onSend: () {},
      onStop: () {},
      onMic: () {},
      recording: recording,
      transcribing: transcribing,
      level: level,
      maxRecording: maxRecording,
      onStopRecording: onStop,
      onCancelRecording: onCancel,
    );
    Widget sized = Align(
      alignment: Alignment.bottomCenter,
      child: width == null ? composer : SizedBox(width: width, child: composer),
    );
    // Under reduced motion (the harness default) the level is throttled to
    // four a second against the wall clock, so the level tests animate.
    if (animated || scale != 1) {
      sized = MediaQuery(
        data: MediaQueryData(
          size: const Size(390, 844),
          textScaler: TextScaler.linear(scale),
          disableAnimations: !animated,
        ),
        child: sized,
      );
    }
    await tester.pumpWidget(themed(sized));
  }

  final meter = find.byKey(const ValueKey('recording-level'));

  /// The painter is private; its levels are what it draws.
  List<double> levels(WidgetTester tester) =>
      // ignore: avoid_dynamic_calls
      (tester.widget<CustomPaint>(meter).painter as dynamic).levels
          as List<double>;

  testWidgets('the mic shows while the field is empty', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester);
    expect(find.bySemanticsLabel('Dictate'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('dictating turns the pill into the recording bar', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var stopped = false;
    var cancelled = false;
    await pump(
      tester,
      recording: const Duration(seconds: 7),
      onStop: () => stopped = true,
      onCancel: () => cancelled = true,
    );
    final bar = find.byKey(const ValueKey('recording-bar'));
    final glass = tester.widget<IrisGlassBox>(bar);
    expect(glass.frosted, isTrue);
    expect(glass.borderRadius, BorderRadius.circular(28));
    expect(tester.getSize(bar).height, 56);

    final palette = tester.element(bar).palette;
    final dot = find.byKey(const ValueKey('recording-dot'));
    expect(tester.getSize(dot), const Size(8, 8));
    final box = tester.widget<Container>(dot).decoration! as BoxDecoration;
    expect(box.color, palette.colorFor(AgentState.failed));
    final clock = tester.widget<Text>(find.text('0:07 / 2:00')).style!;
    expect(clock.fontSize, 13);
    expect(clock.color, palette.inkMuted);
    expect(clock.fontFeatures, contains(const FontFeature.tabularFigures()));

    double x(Finder f) => tester.getCenter(f).dx;
    final order = [
      find.bySemanticsLabel('Cancel recording'),
      dot,
      find.text('0:07 / 2:00'),
      meter,
      find.bySemanticsLabel('Stop recording'),
    ];
    for (var i = 1; i < order.length; i++) {
      expect(x(order[i - 1]), lessThan(x(order[i])), reason: 'item $i');
    }
    expect(find.byIcon(Icons.check), findsOneWidget);
    expect(find.byType(IrisVoiceOrb), findsNothing);

    await tester.tap(find.bySemanticsLabel('Stop recording'));
    await tester.tap(find.bySemanticsLabel('Cancel recording'));
    expect(stopped && cancelled, isTrue);
    semantics.dispose();
  });

  testWidgets('the cap comes from the server', (tester) async {
    await pump(
      tester,
      recording: const Duration(seconds: 7),
      maxRecording: const Duration(seconds: 90),
    );
    expect(find.text('0:07 / 1:30'), findsOneWidget);
  });

  testWidgets('the level meter follows the level, held in range', (
    tester,
  ) async {
    final level = StreamController<double>();
    addTearDown(level.close);
    await pump(
      tester,
      recording: Duration.zero,
      level: level.stream,
      animated: true,
    );
    for (final (sent, held) in [(.7, .7), (4.0, 1.0), (-2.0, 0.0)]) {
      level.add(sent);
      await tester.pump();
      expect(levels(tester).last, held);
    }
    // Only as many as there are bars are kept.
    for (var i = 0; i < 40; i++) {
      level.add(.5);
    }
    await tester.pump();
    expect(levels(tester), hasLength(18));
  });

  testWidgets('under reduced motion the level changes four times a second', (
    tester,
  ) async {
    final level = StreamController<double>();
    addTearDown(level.close);
    await pump(tester, recording: Duration.zero, level: level.stream);
    level
      ..add(.2)
      ..add(.9);
    await tester.pump();
    expect(levels(tester), [.2]);
  });

  testWidgets('transcribing says so and leaves the done slot empty', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, transcribing: true);
    expect(find.text('Transcribing…'), findsOneWidget);
    expect(find.bySemanticsLabel('Stop recording'), findsNothing);
    expect(find.bySemanticsLabel('Cancel recording'), findsNothing);
    expect(tester.getSize(find.byKey(const ValueKey('recording-bar'))).height, 56);
    semantics.dispose();
  });

  testWidgets('320 pt and 200% text: nothing overflows', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final transcribing in [false, true]) {
      await pump(
        tester,
        recording: const Duration(seconds: 5),
        transcribing: transcribing,
        width: 320,
        scale: 2,
      );
      expect(tester.takeException(), isNull);
    }
  });
}
