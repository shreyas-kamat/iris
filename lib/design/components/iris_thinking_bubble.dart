/// The thinking bubble: a small grey pill that says the agent is working.
///
/// Three dots wave while the agent thinks; a short bar scans while a tool
/// runs. Inside the transcript it takes over the orb's role as the one thing
/// in continuous motion, and it is grey on purpose so the conversation stays
/// quiet. Colours come from palette roles only, so every skin works.
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../theme/iris_theme.dart';
import '../tokens/metrics.dart';
import '../tokens/motion.dart';

/// What the bubble is saying: thinking (dots wave) or using a tool (bar scans).
enum ThinkingBubbleMode { wave, scan }

class IrisThinkingBubble extends StatefulWidget {
  const IrisThinkingBubble({
    this.mode = ThinkingBubbleMode.wave,
    this.bare = false,
    this.animateIn = true,
    this.onTap,
    super.key,
  });

  final ThinkingBubbleMode mode;

  /// No pill: the dots or bar only, for the small tile on a tool card.
  final bool bare;

  /// Pops in on a spring when it first appears. Ignored under reduced motion.
  final bool animateIn;

  /// Non-null makes the bubble a button.
  final VoidCallback? onTap;

  static const Duration _wavePeriod = Duration(milliseconds: 1300);
  static const Duration _scanLeg = Duration(milliseconds: 1100);
  static const double _stagger = 150 / 1300;

  /// The share of a dot's cycle spent lifting and falling; it rests for the rest.
  static const double _active = .6;

  /// How far dot [dot] (0..2) is through its lift at loop position [t] (0..1).
  /// 0 is resting, 1 is the peak.
  @visibleForTesting
  static double waveLift(double t, int dot) {
    final p = (t - dot * _stagger) % 1;
    if (p >= _active) return 0;
    return math.sin(math.pi * p / _active);
  }

  @override
  State<IrisThinkingBubble> createState() => _IrisThinkingBubbleState();
}

class _IrisThinkingBubbleState extends State<IrisThinkingBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _loop = AnimationController(vsync: this);
  bool _reduced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Inherited, so read here rather than in initState.
    _reduced = context.reduceMotion;
    _sync();
  }

  @override
  void didUpdateWidget(IrisThinkingBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mode != widget.mode) {
      _loop.stop();
      _loop.value = 0;
      _sync();
    }
  }

  /// Runs the loop for the current mode, or holds it still under reduced
  /// motion so no frame is ever scheduled.
  void _sync() {
    if (_reduced) {
      _loop.stop();
      return;
    }
    if (_loop.isAnimating) return;
    switch (widget.mode) {
      case ThinkingBubbleMode.wave:
        _loop.duration = IrisThinkingBubble._wavePeriod;
        _loop.repeat();
      case ThinkingBubbleMode.scan:
        _loop.duration = IrisThinkingBubble._scanLeg;
        _loop.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    Widget mark = RepaintBoundary(
      child: CustomPaint(
        size: const Size(_BubblePainter.width, _BubblePainter.height),
        painter: _BubblePainter(
          loop: _loop,
          mode: widget.mode,
          still: _reduced,
          color: palette.inkMuted,
        ),
      ),
    );

    if (!widget.bare) {
      mark = Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: palette.line, width: IrisStroke.hairline),
        ),
        child: mark,
      );
    }

    if (widget.animateIn && !_reduced) {
      final child = mark;
      mark = SpringBuilder(
        initial: 0,
        value: 1,
        spring: IrisSprings.snappy,
        child: child,
        builder: (context, v, child) => Opacity(
          opacity: v.clamp(0, 1).toDouble(),
          child: Transform.scale(scale: .6 + .4 * v, child: child),
        ),
      );
    }

    final onTap = widget.onTap;
    if (onTap != null) {
      mark = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: mark,
      );
    }

    return Semantics(
      container: true,
      button: onTap != null,
      label: switch (widget.mode) {
        ThinkingBubbleMode.wave => 'Iris is thinking',
        ThinkingBubbleMode.scan => 'Iris is using a tool',
      },
      child: ExcludeSemantics(child: mark),
    );
  }
}

/// Paints the three dots or the scanning bar into a fixed 28 x 10 box, so the
/// pill keeps its width whichever mode it is in.
class _BubblePainter extends CustomPainter {
  _BubblePainter({
    required this.loop,
    required this.mode,
    required this.still,
    required this.color,
  }) : super(repaint: loop);

  static const double width = 28;
  static const double height = 10;

  static const double _dot = 6;
  static const double _gap = 5;
  static const double _lift = 4;
  static const double _barWidth = 12;
  static const double _barHeight = 6;

  /// The bar travels 16 px inside the 28 px track.
  static const double _travel = width - _barWidth;
  static const Curve _scanCurve = Cubic(.4, 0, .2, 1);

  final Animation<double> loop;
  final ThinkingBubbleMode mode;
  final bool still;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..isAntiAlias = true;
    switch (mode) {
      case ThinkingBubbleMode.wave:
        // Dots rest on the bottom of the box and lift into the room above.
        const restY = height - _dot / 2 - (height - _dot - _lift) / 2;
        for (var i = 0; i < 3; i++) {
          final lift = still ? 0.0 : IrisThinkingBubble.waveLift(loop.value, i);
          final opacity = still ? 1.0 : .4 + .6 * lift;
          paint.color = color.withValues(alpha: color.a * opacity);
          canvas.drawCircle(
            Offset(_dot / 2 + i * (_dot + _gap), restY - _lift * lift),
            _dot / 2,
            paint,
          );
        }
      case ThinkingBubbleMode.scan:
        final x = still
            ? _travel / 2
            : _travel * _scanCurve.transform(loop.value);
        paint.color = color;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, (height - _barHeight) / 2, _barWidth, _barHeight),
            const Radius.circular(3),
          ),
          paint,
        );
    }
  }

  @override
  bool shouldRepaint(_BubblePainter old) =>
      old.mode != mode || old.still != still || old.color != color;
}
