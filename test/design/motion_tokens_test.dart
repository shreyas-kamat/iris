import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/design/tokens/motion.dart';

double ratio(SpringDescription s) =>
    s.damping / (2 * math.sqrt(s.stiffness * s.mass));

/// Seconds until the spring stays within 1.5% of its target, which is where the
/// eye stops seeing it move.
double settle(SpringDescription s) {
  final sim = SpringSimulation(s, 0, 1, 0);
  var t = 0.0;
  while ((1 - sim.x(t)).abs() > 0.015 || (1 - sim.x(t + .05)).abs() > 0.015) {
    t += 0.005;
  }
  return t;
}

void main() {
  test('calm springs are critically damped', () {
    for (final s in [IrisSprings.move, IrisSprings.pop, IrisSprings.press]) {
      expect(ratio(s), closeTo(1, 0.01));
    }
  });

  test('calm springs settle in about .55, .35 and .25 seconds', () {
    expect(settle(IrisSprings.move), closeTo(.55, .06));
    expect(settle(IrisSprings.pop), closeTo(.35, .05));
    expect(settle(IrisSprings.press), closeTo(.25, .04));
  });

  test('the old names are the calm springs', () {
    expect(IrisSprings.snappy, same(IrisSprings.press));
    expect(IrisSprings.standard, same(IrisSprings.pop));
    expect(IrisSprings.gentle, same(IrisSprings.move));
  });
}
