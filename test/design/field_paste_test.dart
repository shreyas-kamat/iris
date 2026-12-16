import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/design/components/controls.dart';

import '../support/harness.dart';

void main() {
  for (final obscure in [false, true]) {
    testWidgets(
      'long press offers Paste and it fills the field (obscure: $obscure)',
      (tester) async {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async => switch (call.method) {
            'Clipboard.getData' => {'text': 'pasted-value'},
            'Clipboard.hasStrings' => {'value': true},
            _ => null,
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );
        final controller = TextEditingController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          themed(Center(child: IrisField(controller: controller, obscure: obscure))),
        );
        await tester.longPress(find.byType(EditableText));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Paste'));
        await tester.pumpAndSettle();

        expect(controller.text, 'pasted-value');
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );
  }
}
