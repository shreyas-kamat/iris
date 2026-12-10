/// Motion.
///
/// Everything that moves in Iris moves on a spring, not a duration curve. The
/// reason is interruptibility: a phone UI is constantly interrupted mid-gesture,
/// and a spring carries its current velocity into the new target, while a
/// duration curve restarts and produces the small visual stutter that makes an
/// interface feel like software instead of like an object.
///
/// The scale is small on purpose. Four springs (three calm speeds and the orb's) and three durations cover the
/// whole app; a system with a dozen easing curves has no rhythm, only variety.
library;

import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

/// The named springs.
///
/// Calm: every one is critically damped, so nothing overshoots or oscillates -
/// bounce reads as a toy, and this app tells people when a command is about to
/// delete their files. The differences are in *settling speed*: [press] for
/// touch feedback, [pop] for things appearing, [move] for screens, cards and
/// lists. [ambient] is the orb's, and is slower still.
abstract final class IrisSprings {
  /// Touch feedback: a press, a chip toggling, a checkbox. About 0.25 s.
  static const SpringDescription press = SpringDescription(
    mass: 1,
    stiffness: 631.7,
    damping: 50.27,
  );

  /// Things appearing: cards, list items, most state changes. About 0.35 s.
  static const SpringDescription pop = SpringDescription(
    mass: 1,
    stiffness: 322.3,
    damping: 35.9,
  );

  /// Screens, sheets, lists - anything large enough that speed reads as
  /// violence. About 0.55 s.
  static const SpringDescription move = SpringDescription(
    mass: 1,
    stiffness: 130.5,
    damping: 22.85,
  );

  /// Older name for [press].
  static const SpringDescription snappy = press;

  /// Older name for [pop]. The default.
  static const SpringDescription standard = pop;

  /// Older name for [move].
  static const SpringDescription gentle = move;

  /// The aperture's dilation and the connection pulse. Slow and soft, because
  /// it is ambient: it should register peripherally and never pull the eye off
  /// the text being read.
  static const SpringDescription ambient = SpringDescription(
    mass: 1,
    stiffness: 90,
    damping: 22,
  );
}

/// Durations, for the few things a spring cannot express.
///
/// Cross-fades and colour interpolation have no physical analogue — nothing is
/// being thrown or pulled — so they use a curve. Motion through *space* uses a
/// spring; change of *appearance* uses these.
abstract final class IrisDurations {
  /// Colour and opacity changes on a control.
  static const Duration quick = Duration(milliseconds: 120);

  /// Cross-fades, state colour shifts.
  static const Duration normal = Duration(milliseconds: 220);

  /// The aperture's hue transition between agent states — deliberately slow, so
  /// a run that flickers between tool calls does not strobe.
  static const Duration hue = Duration(milliseconds: 520);

  /// One cycle of the idle breath.
  static const Duration breath = Duration(milliseconds: 2600);
}

/// Easing for the duration-based cases.
abstract final class IrisCurves {
  /// Appearance changes. Fast out, slow in.
  static const Curve standard = Cubic(0.2, 0, 0, 1);

  /// Something leaving. Slower start so the exit is readable.
  static const Curve exit = Cubic(0.4, 0, 1, 1);

  /// The ambient breath. Symmetric, so it has no attack.
  static const Curve breath = Curves.easeInOutSine;
}

/// Drives an [AnimationController] with a spring instead of a duration.
extension SpringAnimation on AnimationController {
  /// Springs to [target] from the current value, carrying current velocity.
  ///
  /// Carrying velocity is the whole point: a gesture released mid-flight
  /// continues rather than restarting, which is what makes a dragged sheet feel
  /// attached to the finger.
  TickerFuture springTo(
    double target, {
    SpringDescription spring = IrisSprings.standard,
  }) => animateWith(
    SpringSimulation(spring, value, target, velocity * _velocityScale),
  );

  /// `AnimationController.velocity` is per second in unit terms, which is
  /// already what `SpringSimulation` wants; the scale exists so the conversion
  /// has one place to change if that ever stops being true.
  static const double _velocityScale = 1;
}

/// An [ImplicitlyAnimatedWidget]-style builder that animates a double on a
/// spring.
///
/// Flutter's implicit animations are all duration-based, so this fills the gap
/// for the many places wanting `AnimatedFoo` semantics with spring physics —
/// the aperture's dilation, a card's press scale, a panel's height.
class SpringBuilder extends StatefulWidget {
  const SpringBuilder({
    required this.value,
    required this.builder,
    this.spring = IrisSprings.standard,
    this.initial,
    this.child,
    super.key,
  });

  /// Where the first frame starts. When set, the value springs from here to
  /// [value] as the widget appears, so a gauge fills in rather than popping
  /// in full. Null starts at [value].
  final double? initial;

  /// The target. Changing it springs from wherever the animation currently is.
  final double value;

  final SpringDescription spring;

  final Widget Function(BuildContext context, double value, Widget? child)
  builder;

  final Widget? child;

  @override
  State<SpringBuilder> createState() => _SpringBuilderState();
}

class _SpringBuilderState extends State<SpringBuilder>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController.unbounded(
    vsync: this,
    value: widget.initial ?? widget.value,
  );

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final initial = widget.initial;
    if (initial == null || initial == widget.value) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = widget.value;
    } else {
      _controller.animateWith(
        SpringSimulation(widget.spring, initial, widget.value, 0),
      );
    }
  }

  @override
  void didUpdateWidget(SpringBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      // Respect the accessibility setting: someone who has asked the system to
      // stop animating should get the new value immediately, not a slower
      // version of the same motion.
      if (MediaQuery.disableAnimationsOf(context)) {
        _controller.value = widget.value;
      } else {
        _controller.animateWith(
          SpringSimulation(
            widget.spring,
            _controller.value,
            widget.value,
            _controller.velocity,
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    builder: (context, child) =>
        widget.builder(context, _controller.value, child),
    child: widget.child,
  );
}
