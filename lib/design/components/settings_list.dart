/// Grouped settings rows: a label over a glass group of rows, each with an
/// optional icon tile, summary, value, chevron or control.
///
/// This is the design's settings language, so a long list reads as a few
/// sections rather than as a wall of identical lines.
library;

import 'package:flutter/material.dart';

import '../theme/iris_theme.dart';
import '../tokens/metrics.dart';
import 'glass.dart';
import 'primitives.dart';

/// A group of settings rows on one piece of glass.
class IrisSettingsGroup extends StatelessWidget {
  const IrisSettingsGroup({
    required this.children,
    this.title,
    super.key,
  });

  /// Null draws the group with no label above it.
  final String? title;

  /// Usually [IrisSettingsRow]s. Any widget works, but the dividers are placed
  /// between children, so each child should be one row.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    const radius = BorderRadius.all(IrisRadius.group);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title case final title?) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: IrisSpace.sm - 2),
            child: IrisLabel(title),
          ),
          const SizedBox(height: IrisSpace.sm),
        ],
        IrisGlassBox(
          borderRadius: radius,
          // Clipped so a pressed row stays inside the group's corners.
          child: ClipRRect(
            borderRadius: radius,
            child: Column(
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  // The divider is drawn by the group rather than by each row,
                  // so the first row never needs to know it is first.
                  if (i > 0) IrisDivider(indent: _indent(children[i])),
                  children[i],
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// A row with a tile has its divider start where its text does.
  static double _indent(Widget row) =>
      row is IrisSettingsRow && row.icon != null ? 62 : IrisSpace.lg;
}

/// One settings row. Its right-hand side is, in order of precedence: a
/// [trailing] control, or the [value] and a chevron when the row can be tapped.
class IrisSettingsRow extends StatelessWidget {
  const IrisSettingsRow({
    required this.label,
    this.icon,
    this.sub,
    this.value,
    this.trailing,
    this.onTap,
    super.key,
  });

  final String label;

  /// Drawn on a glass tile before the label.
  final IconData? icon;

  /// A line of explanation under the label.
  final String? sub;

  /// The current value. Hidden when [trailing] is given.
  final String? value;

  /// A control such as an `IrisSwitch`. It replaces the value and the chevron,
  /// so a row never shows both a switch and a chevron that means something else.
  final Widget? trailing;

  /// Null makes the row static: no chevron and no press response.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final type = context.type;

    final Widget end;
    if (trailing != null) {
      end = trailing!;
    } else {
      end = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (value != null)
            Text(
              value!,
              style: type.caption.copyWith(color: palette.inkMuted),
            ),
          if (onTap != null) ...[
            if (value != null) const SizedBox(width: IrisSpace.sm),
            Icon(
              Icons.chevron_right,
              size: 14,
              color: palette.lineStrong,
            ),
          ],
        ],
      );
    }

    final row = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: IrisSpace.lg,
        vertical: IrisSpace.md + 1,
      ),
      child: Row(
        children: [
          if (icon case final icon?) ...[
            DecoratedBox(
              decoration: BoxDecoration(
                color: palette.ink.withValues(alpha: 0.08),
                borderRadius: const BorderRadius.all(IrisRadius.tile),
              ),
              child: SizedBox.square(
                dimension: 34,
                child: Icon(icon, size: 18, color: palette.ink),
              ),
            ),
            const SizedBox(width: 14),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: type.body.copyWith(
                    fontSize: 16,
                    height: 1.3,
                    color: palette.ink,
                  ),
                ),
                if (sub != null) ...[
                  const SizedBox(height: IrisSpace.xxs),
                  Text(
                    sub!,
                    style: type.caption.copyWith(color: palette.inkMuted),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: IrisSpace.md),
          end,
        ],
      ),
    );

    if (onTap == null) return row;
    return IrisPressable(
      onTap: onTap,
      scale: 0.99,
      ensureTapTarget: false,
      child: row,
    );
  }
}
