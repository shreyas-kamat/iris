/// The glass every grouped surface is made of, and the page behind it.
///
/// Two kinds, because blur only shows when something moves underneath. Plain
/// glass (cards, groups, bubbles, tiles) is a translucent fill with an edge, a
/// top highlight and a soft shadow, and never blurs: a blur per card in a
/// scrolling list is the costliest thing Flutter draws, and over a still page it
/// looks no different. Frosted glass is the same plus a blur, for the few things
/// that float over moving content.
library;

import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'palette.dart';

/// The glass recipe for one brightness.
final class IrisGlass {
  const IrisGlass({
    required this.page,
    required this.fill,
    required this.border,
    required this.highlight,
    required this.shadow,
    required this.brightFill,
    required this.brightBorder,
    this.blur = 26,
  });

  /// The page ground: a fall from top to bottom in the dark, a faint grey-blue
  /// wash in the light.
  final Decoration page;

  final Color fill;
  final Color border;

  /// The one pixel along the inside of the top edge, where glass catches light.
  final Color highlight;

  /// The person's message bubble, a step brighter than other glass.
  final Color brightFill;
  final Color brightBorder;

  final List<BoxShadow> shadow;

  /// Blur sigma, for frosted surfaces only.
  final double blur;

  static IrisGlass of(IrisPalette palette) => palette.isDark ? _dark : _light;

  static const IrisGlass _dark = IrisGlass(
    page: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF17171C), Color(0xFF0E0E12)],
      ),
    ),
    fill: Color(0x0EFFFFFF),
    border: Color(0x14FFFFFF),
    highlight: Color(0x14FFFFFF),
    shadow: [
      BoxShadow(color: Color(0x59000000), offset: Offset(0, 8), blurRadius: 24),
    ],
    brightFill: Color(0x1AFFFFFF),
    brightBorder: Color(0x1AFFFFFF),
  );

  static const IrisGlass _light = IrisGlass(
    page: _WashDecoration(
      color: Color(0xFFF3F4F8),
      washes: [
        _Wash(Alignment.topLeft, Size(1.1, 0.55), Color(0x73B0C0E0)),
        _Wash(Alignment(1, -0.2), Size(0.9, 0.5), Color(0x59C4D6EC)),
      ],
    ),
    fill: Color(0xB8FFFFFF),
    border: Color(0xF2FFFFFF),
    highlight: Color(0xFFFFFFFF),
    // Tinted to the page's hue: a black shadow on a pale blue page reads as
    // dirt.
    shadow: [
      BoxShadow(color: Color(0x1A465478), offset: Offset(0, 6), blurRadius: 22),
    ],
    brightFill: Color(0xF2FFFFFF),
    brightBorder: Color(0xFFFFFFFF),
  );
}

/// One soft ellipse of colour, its size a fraction of the page's.
final class _Wash {
  const _Wash(this.center, this.size, this.color);

  final Alignment center;
  final Size size;
  final Color color;
}

/// A flat colour with elliptical washes over it, which [BoxDecoration] cannot
/// draw: its radial gradient is a circle, and there is only room for one.
class _WashDecoration extends Decoration {
  const _WashDecoration({required this.color, required this.washes});

  final Color color;
  final List<_Wash> washes;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _WashPainter(this);
}

class _WashPainter extends BoxPainter {
  _WashPainter(this.decoration);

  final _WashDecoration decoration;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final rect = offset & (configuration.size ?? Size.zero);
    if (rect.isEmpty) return;
    canvas.drawRect(rect, Paint()..color = decoration.color);
    for (final wash in decoration.washes) {
      final center = wash.center.withinRect(rect);
      final rx = wash.size.width * rect.width;
      final ry = wash.size.height * rect.height;
      canvas
        ..save()
        ..clipRect(rect)
        ..translate(center.dx, center.dy)
        ..scale(rx, ry)
        ..drawCircle(
          Offset.zero,
          1,
          Paint()
            ..shader = ui.Gradient.radial(Offset.zero, 1, [
              wash.color,
              wash.color.withValues(alpha: 0),
            ]),
        )
        ..restore();
    }
  }
}
