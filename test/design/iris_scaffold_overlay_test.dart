/// Both ends of a page floating over a body that fills the screen.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/design/platform/iris_scaffold.dart';

import '../support/harness.dart';

void main() {
  const body = Key('body');
  const header = Key('header');
  const footer = Key('footer');
  const screen = Size(390, 844);

  Widget page(
    ValueNotifier<double> extent, {
    double keyboard = 0,
    bool both = false,
    ValueNotifier<double>? headerExtent,
  }) => themed(
    MediaQuery(
      data: MediaQueryData(
        size: screen,
        padding: EdgeInsets.only(top: 24, bottom: keyboard > 0 ? 0 : 34),
        viewInsets: EdgeInsets.only(bottom: keyboard),
        disableAnimations: true,
      ),
      child: IrisScaffold(
        showsOfflineLine: false,
        overlayFooter: true,
        footerExtent: extent,
        overlayHeader: both,
        headerExtent: headerExtent,
        header: both ? const SizedBox(key: header, height: 56) : null,
        body: const SizedBox.expand(key: body),
        footer: const SizedBox(key: footer, height: 80),
      ),
    ),
  );

  Future<void> show(WidgetTester tester, Widget widget) async {
    tester.view.physicalSize = screen;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(widget);
    await tester.pump();
  }

  testWidgets('an overlaid footer floats over a body that fills the screen', (
    tester,
  ) async {
    final extent = ValueNotifier<double>(0);
    await show(tester, page(extent));
    expect(tester.getBottomLeft(find.byKey(body)).dy, screen.height);
    expect(tester.getBottomLeft(find.byKey(footer)).dy, screen.height - 34);
    expect(extent.value, 80 + 34);
  });

  testWidgets('the footer rides on the keyboard and reports its new extent', (
    tester,
  ) async {
    final extent = ValueNotifier<double>(0);
    await show(tester, page(extent, keyboard: 300));
    expect(tester.getBottomLeft(find.byKey(footer)).dy, screen.height - 300);
    expect(extent.value, 80 + 300);
  });

  testWidgets('header and footer can both float', (tester) async {
    final extent = ValueNotifier<double>(0);
    final headerExtent = ValueNotifier<double>(0);
    await show(tester, page(extent, both: true, headerExtent: headerExtent));
    expect(tester.getTopLeft(find.byKey(body)).dy, 0);
    expect(tester.getBottomLeft(find.byKey(body)).dy, screen.height);
    expect(headerExtent.value, 56);
    expect(extent.value, 80 + 34);
  });
}
