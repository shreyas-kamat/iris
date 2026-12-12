/// One row of a conversation list, and the way one leaves it.
library;

import 'package:flutter/material.dart';

import '../../data/chat/chat_models.dart';
import '../../design/components/primitives.dart';
import '../../design/theme/iris_theme.dart';
import '../../design/tokens/metrics.dart';
import '../../design/tokens/motion.dart';
import '../../design/tokens/palette.dart';

/// One conversation as a glass card: the title, a grey line, and a lit edge with a state word while it runs.
class ConversationRow extends StatelessWidget {
  const ConversationRow({
    required this.title,
    this.subtitle,
    this.onTap,
    this.onLongPress,
    this.trailing,
    this.pinned = false,
    this.lifted = false,
    this.live,
    super.key,
  });

  final String title;
  final String? subtitle;
  final VoidCallback? onTap;

  /// Opens the row's actions.
  final VoidCallback? onLongPress;

  /// Replaces the chevron, such as an Unarchive button.
  final Widget? trailing;

  /// A pin mark trails the row.
  final bool pinned;

  /// The row is held under its action sheet: raised, with a stronger edge.
  final bool lifted;

  /// The chat is replying: a state chip joins the meta line.
  final LiveStatus? live;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final type = context.type;
    final word = liveWordOf(live);
    return IrisPressable(
      onTap: onTap,
      onLongPress: onLongPress,
      ensureTapTarget: false,
      scale: 0.965,
      semanticLabel: word == null ? title : '$title, ${word.word}',
      child: AnimatedScale(
        scale: lifted ? 1.015 : 1,
        duration: context.reduceMotion ? Duration.zero : IrisDurations.quick,
        child: IrisCard(
          live: word?.state,
          bright: lifted,
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.body.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                        height: 1.25,
                        color: palette.ink,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: IrisSpace.xs),
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.caption.copyWith(color: palette.inkMuted),
                      ),
                    ],
                  ],
                ),
              ),
              if (word != null) ...[
                const SizedBox(width: IrisSpace.sm),
                Text(
                  word.word,
                  style: type.labelSmall.copyWith(
                    color: palette.colorFor(word.state),
                  ),
                ),
              ],
              const SizedBox(width: IrisSpace.sm),
              trailing ??
                  (pinned
                      ? Icon(
                          Icons.push_pin_outlined,
                          size: 16,
                          color: palette.inkMuted,
                        )
                      : Icon(
                          Icons.chevron_right,
                          size: 18,
                          color: palette.inkMuted,
                        )),
            ],
          ),
        ),
      ),
    );
  }
}

/// The state word and colour a running chat shows, or null when it is not running.
({String word, AgentState state})? liveWordOf(LiveStatus? status) =>
    switch (status?.status) {
      'working' => (word: 'Working', state: AgentState.working),
      'waiting' => (word: 'Needs you', state: AgentState.waiting),
      'starting' => (word: 'Starting', state: AgentState.loading),
      _ => null,
    };

/// A row that slides out to the leading edge and folds its height when
/// [gone], and springs back when it is not, as it does when an archive is
/// undone. Kept in the tree while gone, so the undo has something to spring.
class Leaving extends StatelessWidget {
  const Leaving({required this.gone, required this.child, super.key});

  final bool gone;
  final Widget child;

  @override
  Widget build(BuildContext context) => SpringBuilder(
    value: gone ? 0 : 1,
    builder: (context, t, child) {
      final shown = t.clamp(0.0, 1.0);
      if (shown == 0) return const SizedBox(width: double.infinity);
      return ClipRect(
        child: Align(
          alignment: Alignment.topCenter,
          heightFactor: shown,
          child: Opacity(
            opacity: shown,
            child: Transform.translate(
              offset: Offset(-(1 - shown) * 48, 0),
              child: child,
            ),
          ),
        ),
      );
    },
    child: child,
  );
}
