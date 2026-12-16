import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/design/components/keyboard_dismiss.dart';

void main() {
  late FocusNode focus;

  Future<void> pumpField(WidgetTester tester) async {
    focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => KeyboardDismiss(child: child!),
        home: Scaffold(
          body: ListView(
            children: [
              TextFieldTapRegion(
                child: Column(
                  children: [
                    TextField(focusNode: focus),
                    const SizedBox(height: 60, child: Text('send')),
                  ],
                ),
              ),
              const SizedBox(height: 400, child: Text('outside')),
              const SizedBox(height: 900),
            ],
          ),
        ),
      ),
    );
    focus.requestFocus();
    await tester.pump();
    expect(focus.hasFocus, isTrue);
  }

  testWidgets('a tap outside puts the keyboard away', (tester) async {
    await pumpField(tester);
    await tester.tap(find.text('outside'));
    await tester.pump();
    expect(focus.hasFocus, isFalse);
  });

  testWidgets('a scroll keeps the keyboard', (tester) async {
    await pumpField(tester);
    await tester.drag(find.text('outside'), const Offset(0, -100));
    await tester.pump();
    expect(focus.hasFocus, isTrue);
  });

  testWidgets('a control that belongs to the field keeps the keyboard', (
    tester,
  ) async {
    await pumpField(tester);
    await tester.tap(find.text('send'));
    await tester.pump();
    expect(focus.hasFocus, isTrue);
  });
}
