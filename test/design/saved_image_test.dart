/// Images shown from the phone's saved copy when the server is not there.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/design/components/markdown_image.dart';
import 'package:iris/design/components/media_image.dart';
import 'package:iris/design/components/saved_image_scope.dart';

import '../support/harness.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/2ZkAAAAASUVORK5CYII=',
);

const _url = 'https://img.example/c.png';

void main() {
  late List<String> fetched;

  Widget offline(Widget child, {Uint8List? saved}) => themed(
    SavedImageScope(
      offline: true,
      saved: (url) async => saved,
      load: (url) async {
        fetched.add(url);
        return saved;
      },
      child: child,
    ),
  );

  setUp(() => fetched = []);

  testWidgets('an image seen online shows offline from the store', (
    tester,
  ) async {
    await tester.pumpWidget(
      offline(
        const MarkdownImage(url: _url, alt: 'chart'),
        saved: _png,
      ),
    );
    await tester.pump();

    expect(find.byType(Image), findsOneWidget);
    expect(find.text('Tap to load'), findsNothing);
    expect(fetched, isEmpty);
  });

  testWidgets('an image never seen shows the placeholder offline', (
    tester,
  ) async {
    await tester.pumpWidget(offline(const MarkdownImage(url: _url)));
    await tester.pump();

    // Never seen: the tap card as before, nothing fetched without asking.
    expect(find.text('Tap to load'), findsOneWidget);
    expect(fetched, isEmpty);

    await tester.tap(find.text('Tap to load'));
    await tester.pump();
    await tester.pump();

    expect(
      find.text('Saved copy cleared; open online to load'),
      findsOneWidget,
    );
    expect(find.text("Couldn't load"), findsNothing);
  });

  testWidgets('a media image not saved shows the placeholder offline', (
    tester,
  ) async {
    await tester.pumpWidget(
      offline(MediaImage(path: '/root/dog.png', load: (_) async => null)),
    );
    await tester.pump();

    expect(
      find.text('Saved copy cleared; open online to load'),
      findsOneWidget,
    );
    expect(find.textContaining('Retry'), findsNothing);
  });
}
