/// The send and arrive motion: a sent message rises into the transcript, and a
/// reply's blocks fade up as they appear.
library;

import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

import '../tokens/motion.dart';

/// A sent message: its height opens from 0, so the entries above glide up,
/// while it rises from 70 px below at .9, anchored bottom right, and fades in.
/// One spring ([IrisSprings.move]) drives all of it. A cut under reduced
/// motion.
class SendRise extends StatefulWidget {
  const SendRise({required this.child, super.key});

  final Widget child;

  @override
  State<SendRise> createState() => _SendRiseState();
}

class _SendRiseState extends State<SendRise>
    with SingleTickerProviderStateMixin {
  late final AnimationController _t = AnimationController.unbounded(
    vsync: this,
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _t.value = 1;
    } else {
      _t.animateWith(SpringSimulation(IrisSprings.move, 0, 1, 0));
    }
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _t,
    builder: (context, child) {
      final t = _t.value.clamp(0.0, 1.0);
      final scale = .9 + .1 * t;
      // The same widgets at rest as in flight, so the end of the rise never
      // remounts the message.
      return Align(
        alignment: Alignment.topCenter,
        heightFactor: t,
        child: Opacity(
          opacity: t,
          child: Transform(
            alignment: Alignment.bottomRight,
            transform: Matrix4.translationValues(0, 70 * (1 - t), 0)
              ..multiply(Matrix4.diagonal3Values(scale, scale, 1)),
            child: child,
          ),
        ),
      );
    },
    child: widget.child,
  );
}

/// A block of a reply: opacity 0 to 1 and 6 px up over 350 ms on
/// [IrisCurves.standard], after [delay]. A cut under reduced motion.
class RiseIn extends StatefulWidget {
  const RiseIn({required this.child, this.delay = Duration.zero, super.key});

  final Widget child;
  final Duration delay;

  @override
  State<RiseIn> createState() => _RiseInState();
}

class _RiseInState extends State<RiseIn> with SingleTickerProviderStateMixin {
  static const _length = Duration(milliseconds: 350);

  // The delay is the front of one controller rather than a timer, so a block
  // that leaves early leaves nothing pending.
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.delay + _length,
  );
  late final Animation<double> _t = CurvedAnimation(
    parent: _controller,
    curve: Interval(
      widget.delay.inMicroseconds / (widget.delay + _length).inMicroseconds,
      1,
      curve: IrisCurves.standard,
    ),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _t,
    builder: (context, child) => Opacity(
      opacity: _t.value,
      child: Transform(
        transform: Matrix4.translationValues(0, 6 * (1 - _t.value), 0),
        child: child,
      ),
    ),
    child: widget.child,
  );
}
