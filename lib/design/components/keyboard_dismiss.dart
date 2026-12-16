/// A tap outside a text field puts the keyboard away.
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Wraps the app so every text field below it loses focus on a tap elsewhere.
///
/// Flutter leaves a touch outside a field alone on phones. This overrides that
/// for all fields at once. It acts on the finger lifting, not landing, so a
/// drag that scrolls the page keeps the keyboard. A control that belongs to a
/// field, such as the composer's send button, sits in a [TextFieldTapRegion]
/// and does not count as outside.
class KeyboardDismiss extends StatefulWidget {
  const KeyboardDismiss({required this.child, super.key});

  final Widget child;

  @override
  State<KeyboardDismiss> createState() => _KeyboardDismissState();
}

class _KeyboardDismissState extends State<KeyboardDismiss> {
  Offset? _down;

  @override
  Widget build(BuildContext context) => Actions(
    actions: <Type, Action<Intent>>{
      EditableTextTapOutsideIntent:
          CallbackAction<EditableTextTapOutsideIntent>(
            onInvoke: (intent) {
              final event = intent.pointerDownEvent;
              _down = event.position;
              // A mouse has no scroll drag to tell apart.
              if (event.kind == PointerDeviceKind.mouse) {
                intent.focusNode.unfocus();
              }
              return null;
            },
          ),
      EditableTextTapUpOutsideIntent:
          CallbackAction<EditableTextTapUpOutsideIntent>(
            onInvoke: (intent) {
              final down = _down;
              _down = null;
              if (down != null &&
                  (intent.pointerUpEvent.position - down).distance <=
                      kTouchSlop) {
                intent.focusNode.unfocus();
              }
              return null;
            },
          ),
    },
    child: widget.child,
  );
}
