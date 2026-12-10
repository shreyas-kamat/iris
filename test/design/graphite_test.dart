import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/app/theme_controller.dart';
import 'package:iris/design/tokens/palette.dart';

void main() {
  test('every saved skin still opens in Graphite', () {
    for (final skin in IrisSkin.values) {
      final theme = ThemePreference(skin: skin).resolve(Brightness.dark);
      expect(theme.skin, IrisSkin.graphite, reason: skin.name);
    }
  });

  test('the saved skin is not lost', () {
    expect(const ThemePreference(skin: IrisSkin.nous).skin, IrisSkin.nous);
  });

  test('the orb keeps its colour: Graphite idle is the Aperture accent', () {
    expect(
      IrisSkin.graphite.palette(isDark: true).colorFor(AgentState.idle),
      IrisPalette.apertureDark.colorFor(AgentState.idle),
    );
  });

  test('Graphite dark is near-neutral', () {
    final p = IrisSkin.graphite.palette(isDark: true);
    expect(p.canvas, const Color(0xFF131318));
  });

  test('Graphite light keeps the orb its colour too', () {
    expect(
      IrisSkin.graphite.palette(isDark: false).accent,
      IrisSkin.aperture.palette(isDark: false).accent,
    );
  });
}
