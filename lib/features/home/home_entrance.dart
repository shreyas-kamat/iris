/// Home's launch sequence: the layer fades in, the orb grows from 40%, and
/// the greeting, bar, tabs, cards and composer rise into place 45 ms apart.
///
/// It plays once, on the screen's first build. Rebuilds, refreshes, tab
/// changes and coming back from a chat find the controller finished, so every
/// item reads as at rest. Under reduced motion no controller exists at all.
library;

import 'package:flutter/widgets.dart';

import '../../design/platform/platform_feel.dart';

/// The last slot: the composer.
const int _lastSlot = 7;
const int _firstMs = 120;
const int _stepMs = 45;
const int _moveMs = 550;
const int _fadeMs = 450;
const int _totalMs = _firstMs + _stepMs * _lastSlot + _moveMs;

/// An interval of the sequence, in milliseconds from its start.
Interval _span(int fromMs, int ms, [Curve curve = Curves.linear]) =>
    Interval(fromMs / _totalMs, (fromMs + ms) / _totalMs, curve: curve);

/// Owns the launch controller and hands it to the items below.
class HomeEntrance extends StatefulWidget {
  const HomeEntrance({required this.child, super.key});

  final Widget child;

  /// Slot [index]'s move: from (120 + 45 x index) ms for 550 ms on the Calm
  /// curve. Complete when no launch is running.
  static Animation<double> slot(BuildContext context, int index) => _curved(
    context,
    _span(_firstMs + _stepMs * index, _moveMs, IrisPageRoute.calmCurve),
  );

  static Animation<double> _curved(BuildContext context, Curve curve) {
    final controller = context
        .dependOnInheritedWidgetOfExactType<_Entrance>()
        ?.controller;
    if (controller == null) return kAlwaysCompleteAnimation;
    // drive, not CurvedAnimation: that one listens to its parent from birth
    // and would leak one listener per build.
    return controller.drive(CurveTween(curve: curve));
  }

  @override
  State<HomeEntrance> createState() => _HomeEntranceState();
}

class _HomeEntranceState extends State<HomeEntrance>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  bool _decided = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Decided once: turning reduced motion on later must not restart it.
    if (_decided) return;
    _decided = true;
    if (MediaQuery.disableAnimationsOf(context)) return;
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: _totalMs),
    )..forward();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Entrance(
    controller: _controller,
    // The whole layer fades in from nothing over the first 300 ms.
    child: FadeTransition(
      opacity: _controller == null
          ? kAlwaysCompleteAnimation
          : _controller!.drive(CurveTween(curve: _span(0, 300))),
      child: widget.child,
    ),
  );
}

class _Entrance extends InheritedWidget {
  const _Entrance({required this.controller, required super.child});

  final AnimationController? controller;

  @override
  bool updateShouldNotify(_Entrance oldWidget) =>
      controller != oldWidget.controller;
}

/// An item that rises [distance] px into place in launch slot [index], and
/// fades in over the first 450 ms of it.
class EntranceRise extends StatelessWidget {
  const EntranceRise({
    required this.index,
    required this.child,
    this.distance = 26,
    super.key,
  });

  final int index;
  final double distance;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final from = _firstMs + _stepMs * index;
    final move = HomeEntrance.slot(context, index);
    return FadeTransition(
      opacity: HomeEntrance._curved(context, _span(from, _fadeMs)),
      child: AnimatedBuilder(
        animation: move,
        builder: (context, child) => Transform.translate(
          offset: Offset(0, distance * (1 - move.value)),
          child: child,
        ),
        child: child,
      ),
    );
  }
}

/// The orb: grows from 40% and fades in over 350 ms, from 40 ms.
///
/// The pop spring settles in 350 ms with the same critically damped shape the
/// move spring has over 550 ms, so the Calm curve over 350 ms is that spring.
class EntranceOrb extends StatelessWidget {
  const EntranceOrb({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = HomeEntrance._curved(
      context,
      _span(40, 350, IrisPageRoute.calmCurve),
    );
    return FadeTransition(
      opacity: t,
      child: ScaleTransition(
        scale: Tween<double>(begin: .4, end: 1).animate(t),
        child: child,
      ),
    );
  }
}
