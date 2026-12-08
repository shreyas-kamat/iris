/// How images reach the phone's saved copy, provided once at the app root.
///
/// Absent (tests, the demo, no file store) means images load as they always
/// did, straight from the network.
library;

import 'dart:typed_data';

import 'package:flutter/widgets.dart';

/// The text an image shows offline when the phone has no copy of it.
const savedCopyCleared = 'Saved copy cleared; open online to load';

class SavedImageScope extends InheritedWidget {
  const SavedImageScope({
    required this.offline,
    required this.saved,
    required this.load,
    required super.child,
    super.key,
  });

  /// The server cannot be reached: nothing new can be fetched.
  final bool offline;

  /// The saved copy of a web image, without touching the network: one the
  /// person already chose to see may show again at once.
  final Future<Uint8List?> Function(String url) saved;

  /// The saved copy, or (online) the image fetched and saved. Null when there
  /// is neither.
  final Future<Uint8List?> Function(String url) load;

  static SavedImageScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SavedImageScope>();

  @override
  bool updateShouldNotify(SavedImageScope old) => old.offline != offline;
}
