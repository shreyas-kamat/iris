/// The Iris type system.
///
/// ## Two faces, one rule
///
/// Instrument Serif italic is the one title line of a screen: the greeting, a
/// page's name. Geist is everything else, in two weights, regular and medium.
/// Mono is kept for what really is machine text - code, tool names, tool output
/// - inside the transcript; what the app says on its own behalf (times, counts,
/// names) is Geist.
///
/// Type *is* most of the design here: a transcript is mostly text, so there is
/// no room for ornament and no reason for it.
library;

import 'package:flutter/widgets.dart';

/// The two families. Referenced by constant so a swap is one edit.
abstract final class IrisFonts {
  static const String sans = 'Geist';
  static const String mono = 'GeistMono';
  static const String serif = 'InstrumentSerif';

  /// Fallbacks if an asset fails to load. Deliberately platform-specific: a
  /// missing bundled font should degrade to something native rather than to
  /// whatever Flutter picks first.
  static const List<String> sansFallback = ['SF Pro Text', 'Roboto'];
  static const List<String> monoFallback = ['SF Mono', 'Roboto Mono'];

  /// Georgia is the closest system serif to Instrument Serif's proportions.
  static const List<String> serifFallback = ['Georgia', 'serif'];
}

/// Every text style in Iris.
///
/// A closed set, not a starting point. Any screen needing a size that is not
/// here should be questioned before the scale is extended — an interface with
/// eleven text styles is legible; one with thirty is a ransom note.
final class IrisTypography {
  const IrisTypography._({
    required this.displayLarge,
    required this.display,
    required this.title,
    required this.heading,
    required this.body,
    required this.bodyLarge,
    required this.caption,
    required this.label,
    required this.labelSmall,
    required this.code,
    required this.codeSmall,
    required this.numeric,
    required this.serif,
  });

  /// Builds the scale in [color].
  ///
  /// Line heights are ratios chosen per size, not one global multiplier: small
  /// text needs proportionally more leading than large text to stay readable,
  /// and a single 1.5 everywhere makes headings look loose and captions tight.
  factory IrisTypography.resolve(Color color) {
    TextStyle sans(
      double size,
      FontWeight weight,
      double height, {
      double tracking = 0,
    }) => TextStyle(
      fontFamily: IrisFonts.sans,
      fontFamilyFallback: IrisFonts.sansFallback,
      fontSize: size,
      fontWeight: weight,
      height: height,
      letterSpacing: tracking,
      color: color,
    );

    TextStyle mono(
      double size,
      FontWeight weight,
      double height, {
      double tracking = 0,
    }) => TextStyle(
      fontFamily: IrisFonts.mono,
      fontFamilyFallback: IrisFonts.monoFallback,
      fontSize: size,
      fontWeight: weight,
      height: height,
      letterSpacing: tracking,
      color: color,
    );

    return IrisTypography._(
      // Reserved for empty states and onboarding — the only places with room.
      // Negative tracking because Geist opens up at large sizes.
      displayLarge: sans(34, FontWeight.w500, 1.12, tracking: -0.8),
      display: sans(27, FontWeight.w500, 1.18, tracking: -0.5),

      // Screen titles and sheet headers.
      title: sans(21, FontWeight.w500, 1.25, tracking: -0.3),

      // Section headings inside a screen; also session row titles.
      heading: sans(16, FontWeight.w500, 1.35, tracking: -0.1),

      // The transcript's default. 15 fits about 46 characters per line on a
      // 390pt-wide phone, inside the 45-75 that long-form reading wants.
      body: sans(15, FontWeight.w400, 1.55),
      bodyLarge: sans(17, FontWeight.w400, 1.5),

      // Timestamps, secondary metadata. Sans because it sits under prose.
      caption: sans(13, FontWeight.w400, 1.4),

      // Section labels, status words, field names. Sentence case, untracked.
      label: sans(13, FontWeight.w500, 1.2),
      labelSmall: sans(12, FontWeight.w500, 1.2),

      // Tool output, diffs, file contents. Tight leading so a block of output
      // reads as one object rather than a list of lines.
      code: mono(13, FontWeight.w400, 1.45),
      codeSmall: mono(11.5, FontWeight.w400, 1.4),

      // Token counts, costs, durations. Tabular so digits do not jitter as a
      // streaming counter updates — the single most distracting thing a live
      // number can do.
      numeric: mono(
        13,
        FontWeight.w500,
        1.2,
      ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),

      // Instrument Serif, italic only. Its tight proportions read as a voice
      // rather than as an interface, which is why it is kept to greetings and
      // screen titles.
      serif: TextStyle(
        fontFamily: IrisFonts.serif,
        fontFamilyFallback: IrisFonts.serifFallback,
        fontSize: 32,
        fontWeight: FontWeight.w400,
        fontStyle: FontStyle.italic,
        height: 1.05,
        letterSpacing: -0.3,
        color: color,
      ),
    );
  }

  final TextStyle displayLarge;
  final TextStyle display;
  final TextStyle title;
  final TextStyle heading;
  final TextStyle body;
  final TextStyle bodyLarge;
  final TextStyle caption;

  /// Interface labels, rendered through `IrisLabel`.
  final TextStyle label;
  final TextStyle labelSmall;

  final TextStyle code;
  final TextStyle codeSmall;

  /// Tabular mono for figures that change in place.
  final TextStyle numeric;

  /// The design's serif voice: greetings, screen titles and the empty-state
  /// prompt. This is the only place the serif appears, so a screen that wants
  /// it should take it from here and resize with `copyWith`, not add a new role.
  final TextStyle serif;

  /// Every style, for the gallery and for golden coverage.
  Map<String, TextStyle> get all => {
    'serif': serif,
    'displayLarge': displayLarge,
    'display': display,
    'title': title,
    'heading': heading,
    'bodyLarge': bodyLarge,
    'body': body,
    'caption': caption,
    'label': label,
    'labelSmall': labelSmall,
    'code': code,
    'codeSmall': codeSmall,
    'numeric': numeric,
  };
}
