/// The parts of "native" that are not visual.
///
/// Iris uses one visual language on both platforms, which is a deliberate
/// choice. What makes it still feel native is everything underneath the pixels:
/// how a list decelerates, which way the back gesture goes, what the phone does
/// in your hand when you commit to something. Those are not cosmetic, and they
/// are the parts a person notices without being able to name.
///
/// Everything here is centralised so a widget never branches on the platform
/// itself. A `Platform.isIOS` scattered through feature code is how the two
/// platforms quietly drift apart.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../tokens/motion.dart';

/// Which set of conventions to follow.
///
/// Read from [defaultTargetPlatform] rather than `dart:io`, so it resolves in
/// tests and honours `debugDefaultTargetPlatformOverride` - which is how a
/// golden can capture the Android treatment from a machine running iOS.
enum IrisPlatform {
  ios,
  android,
  other;

  static IrisPlatform get current => switch (defaultTargetPlatform) {
    TargetPlatform.iOS || TargetPlatform.macOS => IrisPlatform.ios,
    TargetPlatform.android => IrisPlatform.android,
    _ => IrisPlatform.other,
  };

  /// Takes a context for symmetry with the rest of the design system and so
  /// this can later consult an inherited override without changing callers.
  static IrisPlatform of(BuildContext context) => current;
}

/// Scroll physics that match the platform.
///
/// iOS scrolling overscrolls and springs back; Android glows and stops. Getting
/// this wrong is the single clearest tell that an app was built somewhere else,
/// and it costs one line to get right.
abstract final class IrisScroll {
  static ScrollPhysics physicsFor(BuildContext context) =>
      switch (IrisPlatform.of(context)) {
        IrisPlatform.ios => const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        IrisPlatform.android || IrisPlatform.other =>
          const ClampingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      };
}

/// Haptics, named by what they mean rather than by how strong they are.
///
/// Naming them by intent is what keeps them consistent: `selection` is always
/// the same weight everywhere in the app, and a screen cannot quietly decide
/// that its button deserves a heavier thump than every other button.
///
/// Android's haptic vocabulary is coarser than iOS's, so several of these
/// collapse to the same call there. That is correct - imitating iOS's finer
/// grades with vibration patterns feels worse than matching the platform.
abstract final class IrisHaptics {
  /// A value changed: a chip toggled, a picker moved, a tab switched.
  static Future<void> selection() => HapticFeedback.selectionClick();

  /// A message was sent, a run started. Light, affirmative.
  static Future<void> commit() => HapticFeedback.lightImpact();

  /// An approval gate arrived and is blocking. Deliberately heavier than
  /// anything else in the app: it is the one moment Iris interrupts a person,
  /// and it should feel like an interruption.
  static Future<void> gate() => HapticFeedback.heavyImpact();

  /// A run finished cleanly.
  static Future<void> settled() => HapticFeedback.mediumImpact();

  /// Something failed. Not a heavier tap - a distinct pattern, so failure is
  /// distinguishable from success without looking at the screen.
  static Future<void> failed() => HapticFeedback.vibrate();
}

/// The Calm move spring's shape as a curve over its settle time.
///
/// A critically damped spring released from rest has the step response
/// `1 - (1 + wt)e^(-wt)`. For the move spring (stiffness 130.5, mass 1)
/// `w = sqrt(130.5) = 2pi / 0.55 s`, so over the route's 550 ms `wt` runs from
/// 0 to 2pi. That reaches 98.6% of the way; the curve is divided by it so it
/// ends exactly at 1. It rises fast and never overshoots.
final class _CalmSpringCurve extends Curve {
  const _CalmSpringCurve();

  static double _step(double wt) => 1 - (1 + wt) * math.exp(-wt);
  static final double _end = _step(2 * math.pi);

  @override
  double transformInternal(double t) => _step(2 * math.pi * t) / _end;
}

/// Where a page grows from: a card's rect on screen and its corner radius.
///
/// The route keeps only these numbers, never the card's widget or context, so
/// it can still step back after the card is gone.
final class IrisRouteOrigin {
  const IrisRouteOrigin(this.rect, {this.radius = 28});

  final Rect rect;
  final double radius;
}

/// The page push, drawn the same way on every platform.
///
/// This is the design's own transition, not the platform's. The incoming page
/// slides in from just off the right edge on the Calm move spring's curve, and
/// it casts a shadow to its left so it reads as lying on top of the page
/// beneath. The page beneath drifts a short way to the left and dims, so the
/// eye goes to the new page.
///
/// A drag from the left edge takes the page back on both platforms: the page
/// follows the finger, and on release it goes back if it was pulled past half
/// way or flung right, and springs back into place otherwise.
///
/// Matching one motion everywhere is deliberate. The app's whole rhythm (orb,
/// sheets, pushes) comes from one spring, and an Android-style scale would
/// fight it. Under reduced motion the page appears with no movement at all,
/// and the edge swipe still goes back once released past half way.
final class IrisPageRoute<T> extends PageRoute<T> {
  IrisPageRoute({required this.builder, super.settings, this.origin});

  final WidgetBuilder builder;

  /// When set, the page grows out of this rect instead of sliding in, and
  /// steps back (down, smaller, fading) when it goes.
  final IrisRouteOrigin? origin;

  /// The route's curve: the Calm move spring over 550 ms.
  static const Curve calmCurve = _CalmSpringCurve();

  /// How dark the page beneath gets: brightness falls to about .55.
  static const double _dimAlpha = .45;

  /// How wide the strip along the left edge is that starts a swipe back.
  static const double edgeWidth = 20;

  /// The fling speed, in screen widths per second, that goes back on its own.
  static const double _flingVelocity = 1;

  @visibleForTesting
  static const Key dimKey = ValueKey<String>('iris-page-dim');

  @visibleForTesting
  static const Key stepKey = ValueKey<String>('iris-page-step');

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 550);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 550);

  /// A swipe may start only on a settled page that would really pop.
  bool get _canSwipeBack =>
      popGestureEnabled &&
      !(navigator?.userGestureInProgress ?? true) &&
      (secondaryAnimation?.isDismissed ?? true);

  void _startSwipe() => navigator!.didStartUserGesture();

  void _swipeTo(double value) => controller!.value = value;

  /// Ends a swipe that has been driving the page.
  ///
  /// `fraction` is how far across the screen the finger travelled and
  /// `velocity` its speed on release in screen widths per second, positive to
  /// the right. The page then springs to where it is going from where the
  /// finger left it, at the finger's speed, so the release never jumps.
  void _endSwipe({required double fraction, required double velocity}) {
    final nav = navigator!;
    final c = controller!;
    final back = _goesBack(fraction: fraction, velocity: velocity);
    // Popping starts the route's own reverse; the spring below replaces it.
    if (back) nav.pop();
    final spring = SpringSimulation(
      IrisSprings.move,
      c.value,
      back ? 0 : 1,
      -velocity,
      snapToEnd: true,
    );
    // The gesture stays "in progress" until the page settles, so the
    // transitions stay linear and follow the spring rather than the curve.
    void settled(AnimationStatus status) {
      if (status.isCompleted || status.isDismissed) {
        c.removeStatusListener(settled);
        nav.didStopUserGesture();
      }
    }

    c.addStatusListener(settled);
    if (back) {
      c.animateBackWith(spring);
    } else {
      c.animateWith(spring);
    }
  }

  /// Under reduced motion nothing follows the finger; the release decides.
  void _endStillSwipe({required double fraction, required double velocity}) {
    if (_goesBack(fraction: fraction, velocity: velocity)) navigator?.pop();
  }

  static bool _goesBack({required double fraction, required double velocity}) {
    if (velocity >= _flingVelocity) return true;
    if (velocity <= -_flingVelocity) return false;
    return fraction > .5;
  }

  /// Only another page pushes this one aside. A sheet, dialog or any other
  /// route opened over it leaves it where it is; otherwise the page drifts
  /// left under the scrim and the screen behind shows through.
  @override
  bool canTransitionTo(TransitionRoute<dynamic> nextRoute) =>
      nextRoute is IrisPageRoute;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => builder(context);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return _EdgeSwipeBack(route: this, still: true, child: child);
    }

    // While a finger drives the page, and while it settles after release,
    // the page tracks the controller exactly; the curve would make it lag
    // or run ahead of the finger.
    final following = popGestureInProgress;
    Animation<double> shaped(Animation<double> parent) => following
        ? parent
        : CurvedAnimation(
            parent: parent,
            curve: calmCurve,
            reverseCurve: calmCurve.flipped,
          );
    final primary = shaped(animation);

    // The page beneath this one drifts left while this page covers it. That
    // is driven by `secondaryAnimation`, which runs when another route is
    // pushed over this one.
    final beneath = SlideTransition(
      position: Tween<Offset>(
        begin: Offset.zero,
        end: const Offset(-0.28, 0),
      ).animate(shaped(secondaryAnimation)),
      child: _EdgeSwipeBack(route: this, still: false, child: child),
    );

    if (origin case final origin?) {
      return _grown(animation, primary, origin, beneath);
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        // The page beneath dims as this one covers it, whatever kind of route
        // it is, so the dim is drawn here rather than by that route.
        IgnorePointer(
          child: FadeTransition(
            opacity: Tween<double>(begin: 0, end: _dimAlpha).animate(primary),
            child: const SizedBox.expand(
              key: dimKey,
              child: ColoredBox(color: Color(0xFF000000)),
            ),
          ),
        ),
        // The incoming page slides from just outside the edge, so a sliver of
        // it is visible from the first frame and the motion never looks like
        // a page popping in.
        SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(1.05, 0),
            end: Offset.zero,
          ).animate(primary),
          child: DecoratedBox(
            // The shadow falls to the left, onto the page underneath. It is
            // what makes the incoming page read as a layer rather than a flat
            // wipe.
            decoration: const BoxDecoration(
              boxShadow: [
                BoxShadow(
                  color: Color(0x80000000),
                  blurRadius: 60,
                  offset: Offset(-30, 0),
                ),
              ],
            ),
            child: beneath,
          ),
        ),
      ],
    );
  }
}

extension on IrisPageRoute<dynamic> {
  /// A page with an origin: it grows out of the card while pushing, and
  /// steps back while popping or following a swipe. No dim and no slide.
  Widget _grown(
    Animation<double> raw,
    Animation<double> shaped,
    IrisRouteOrigin origin,
    Widget page,
  ) => AnimatedBuilder(
    animation: raw,
    builder: (context, child) {
      final t = shaped.value;
      final growing =
          !popGestureInProgress &&
          (raw.status == AnimationStatus.forward || raw.status.isCompleted);
      if (growing) {
        return ClipRRect(
          clipper: _GrowClip(origin, t),
          child: Opacity(
            // The content arrives over the first 300 ms.
            opacity: (raw.value * 550 / 300).clamp(0.0, 1.0),
            child: child,
          ),
        );
      }
      final scale = .96 + .04 * t;
      return Opacity(
        // Holds for the first 100 ms of the 550, then fades over 450.
        opacity: (raw.value * 550 / 450).clamp(0.0, 1.0),
        child: Transform(
          key: IrisPageRoute.stepKey,
          alignment: Alignment.center,
          transform: Matrix4.translationValues(0, 40 * (1 - t), 0)
            ..multiply(Matrix4.diagonal3Values(scale, scale, 1)),
          child: child,
        ),
      );
    },
    child: page,
  );
}

/// The growing page's clip: from the card's rect and radius to the screen.
class _GrowClip extends CustomClipper<RRect> {
  const _GrowClip(this.origin, this.t);

  final IrisRouteOrigin origin;
  final double t;

  @override
  RRect getClip(Size size) => RRect.fromRectAndRadius(
    Rect.lerp(origin.rect, Offset.zero & size, t)!,
    Radius.circular(origin.radius * (1 - t)),
  );

  @override
  bool shouldReclip(_GrowClip oldClipper) =>
      oldClipper.t != t || oldClipper.origin != origin;
}

/// The strip along a page's left edge that takes it back.
///
/// It listens without claiming the pointer, so a tap on something under the
/// strip still lands; only a horizontal drag that starts in the strip wins.
class _EdgeSwipeBack extends StatefulWidget {
  const _EdgeSwipeBack({
    required this.route,
    required this.still,
    required this.child,
  });

  final IrisPageRoute<dynamic> route;

  /// Reduced motion: the page does not follow the finger.
  final bool still;
  final Widget child;

  @override
  State<_EdgeSwipeBack> createState() => _EdgeSwipeBackState();
}

class _EdgeSwipeBackState extends State<_EdgeSwipeBack> {
  late final HorizontalDragGestureRecognizer _drag =
      HorizontalDragGestureRecognizer(debugOwner: this)
        ..onStart = _start
        ..onUpdate = _update
        ..onEnd = _end
        ..onCancel = _cancel;

  double _dragged = 0;
  bool _driving = false;

  double get _width => context.size?.width ?? 1;

  @override
  void dispose() {
    _drag.dispose();
    super.dispose();
  }

  void _down(PointerDownEvent event) {
    if (widget.route._canSwipeBack) _drag.addPointer(event);
  }

  void _start(DragStartDetails details) {
    _dragged = 0;
    // The route may have changed between the press and the drag starting.
    if (widget.still || !widget.route._canSwipeBack) return;
    _driving = true;
    widget.route._startSwipe();
  }

  void _update(DragUpdateDetails details) {
    _dragged = math.max(0, _dragged + details.primaryDelta!);
    if (_driving) {
      widget.route._swipeTo((1 - _dragged / _width).clamp(0, 1));
    }
  }

  void _end(DragEndDetails details) =>
      _finish(details.velocity.pixelsPerSecond.dx / _width);

  void _cancel() => _finish(0);

  void _finish(double velocity) {
    final fraction = _dragged / _width;
    _dragged = 0;
    if (_driving) {
      _driving = false;
      widget.route._endSwipe(fraction: fraction, velocity: velocity);
    } else if (widget.still) {
      widget.route._endStillSwipe(fraction: fraction, velocity: velocity);
    }
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      widget.child,
      Positioned(
        left: 0,
        top: 0,
        bottom: 0,
        width: IrisPageRoute.edgeWidth,
        child: Listener(
          onPointerDown: _down,
          behavior: HitTestBehavior.translucent,
        ),
      ),
    ],
  );
}

/// Applies the platform's scroll physics to everything beneath it.
///
/// Wrapped once at the app root so no individual list has to remember.
class IrisScrollBehavior extends ScrollBehavior {
  const IrisScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      IrisScroll.physicsFor(context);

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) =>
      // iOS expresses overscroll through the bounce itself; drawing Android's
      // glow on top of it would be two answers to the same question.
      IrisPlatform.of(context) == IrisPlatform.ios
      ? child
      : super.buildOverscrollIndicator(context, child, details);
}
