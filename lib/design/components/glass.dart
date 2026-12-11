/// The one surface of glass.
library;

import 'dart:ui' show ImageFilter;

import 'package:flutter/widgets.dart';

import '../theme/iris_theme.dart';
import '../tokens/metrics.dart';

/// A translucent rounded surface: fill, hairline edge, a lit top edge and a soft
/// shadow, from `IrisGlass`.
///
/// Only a [frosted] box blurs. That is for what floats over moving content - the
/// composer, a header pill, a sheet - never for a card in a list.
class IrisGlassBox extends StatelessWidget {
  const IrisGlassBox({
    required this.child,
    this.borderRadius = const BorderRadius.all(IrisRadius.card),
    this.padding = EdgeInsets.zero,
    this.frosted = false,
    this.bright = false,
    this.border,
    super.key,
  });

  final Widget child;

  /// A [BorderRadius] rather than one radius, so a bubble can have its tail.
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry padding;
  final bool frosted;

  /// The brighter glass of the person's own message.
  final bool bright;

  /// Replaces the glass edge's colour, for an edge that says something.
  final Color? border;

  @override
  Widget build(BuildContext context) {
    final glass = context.iris.glass;

    Widget surface = DecoratedBox(
      decoration: BoxDecoration(
        color: bright ? glass.brightFill : glass.fill,
        borderRadius: borderRadius,
        border: Border.all(
          color: border ?? (bright ? glass.brightBorder : glass.border),
        ),
      ),
      child: Padding(padding: padding, child: child),
    );

    if (frosted) {
      surface = ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: glass.blur, sigmaY: glass.blur),
          child: surface,
        ),
      );
    }

    return CustomPaint(
      painter: _OuterShadow(borderRadius, glass.shadow),
      foregroundPainter: IrisTopLight(borderRadius, glass.highlight),
      child: surface,
    );
  }
}

/// The shadow, clipped to outside the box.
class _OuterShadow extends CustomPainter {
  const _OuterShadow(this.radius, this.shadows);

  final BorderRadius radius;
  final List<BoxShadow> shadows;

  @override
  void paint(Canvas canvas, Size size) {
    final box = radius.toRRect(Offset.zero & size);
    var reach = 0.0;
    for (final s in shadows) {
      final extent = s.blurRadius * 2 + s.spreadRadius + s.offset.distance;
      if (extent > reach) reach = extent;
    }
    canvas
      ..save()
      ..clipPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect((Offset.zero & size).inflate(reach))
          ..addRRect(box),
      );
    for (final s in shadows) {
      canvas.drawRRect(
        box.shift(s.offset).inflate(s.spreadRadius),
        s.toPaint(),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OuterShadow old) =>
      old.radius != radius || old.shadows != shadows;
}

/// One pixel of light along the inside of the top edge, following the corners.
class IrisTopLight extends CustomPainter {
  const IrisTopLight(this.radius, this.color);

  final BorderRadius radius;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final inner = radius.toRRect(Offset.zero & size).deflate(1);
    canvas.drawPath(
      Path.combine(
        PathOperation.difference,
        Path()..addRRect(inner),
        Path()..addRRect(inner.shift(const Offset(0, 1))),
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(IrisTopLight old) =>
      old.radius != radius || old.color != color;
}
