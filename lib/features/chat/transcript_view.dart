/// How each kind of transcript entry looks.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/chat/chat_models.dart';
import '../../data/genui/genui_parser.dart';
import '../../data/genui/signals.dart';
import '../../demo/demo_content.dart';
import '../../demo/demo_mode.dart';
import '../../design/components/arrive.dart';
import '../../design/components/dashed_border.dart';
import '../../design/components/glass.dart';
import '../../design/components/iris_orb.dart';
import '../../design/components/iris_thinking_bubble.dart';
import '../../design/components/markdown.dart';
import '../../design/components/media_image.dart';
import '../../design/components/needs_you_card.dart';
import '../../design/components/primitives.dart';
import '../../design/components/send_glyph.dart';
import '../../design/platform/platform_feel.dart';
import '../../design/theme/iris_theme.dart';
import '../../design/tokens/metrics.dart';
import '../../design/tokens/motion.dart';
import '../../design/tokens/palette.dart';
import '../../design/tokens/typography.dart';
import '../genui/surface_block.dart';
import 'attachment_chip.dart';
import 'chat_state.dart';
import 'links.dart';

/// One entry, dispatched on its kind.
///
/// [live] is the turn's current state, passed only to the assistant turn that
/// is still arriving. It drives that turn's orb and meta line; a finished turn
/// gets no live state and settles into the resting orb.
class TranscriptEntry extends StatelessWidget {
  const TranscriptEntry(
    this.item, {
    this.live,
    this.onRetry,
    this.retrying = false,
    this.attempt = 1,
    this.onStop,
    this.onHold,
    this.collapsing = false,
    this.loadMediaImage,
    this.loadSurface,
    this.onUiAction,
    this.onSignal,
    this.arriving = false,
    super.key,
  });

  final TranscriptItem item;

  /// The entry appeared after the screen was ready: the person's message rises
  /// on this build, and a reply's blocks fade up for as long as it is shown.
  /// Never set for history.
  final bool arriving;
  final AgentState? live;

  /// Retries the failed turn. Only a retryable notice uses it.
  final VoidCallback? onRetry;

  /// A retry is on its way.
  final bool retrying;

  /// Which try this is, shown while retrying.
  final int attempt;

  /// Stops a retry that is under way.
  final VoidCallback? onStop;

  /// Called with the entry's screen rectangle on a long-press, to open its
  /// menu. Only the person's and the agent's messages are held.
  final void Function(Rect anchor)? onHold;

  /// The entry is part of an undone exchange, folding away.
  final bool collapsing;
  final MediaImageLoader? loadMediaImage;

  /// Fetches a generated display's stored program by id; without it only displays that carry theirs are drawn.
  final SurfaceLoader? loadSurface;

  /// A tap in a generated display that asks the assistant something; the host sends it as a message.
  final void Function(String text, IrisActionEnvelope action)? onUiAction;

  /// What the person did with a generated display, for the plugin's learning loop.
  final SignalSink? onSignal;

  @override
  Widget build(BuildContext context) {
    final entry = _entry();
    final holdable = item is UserTurn || item is AssistantTurn;
    final held = holdable && onHold != null
        ? GestureDetector(
            behavior: HitTestBehavior.translucent,
            onLongPress: () => onHold!(_rectOf(context)),
            child: entry,
          )
        : entry;
    return collapsing ? _Collapse(child: held) : held;
  }

  Widget _entry() => switch (item) {
    final UserTurn turn =>
      arriving ? SendRise(child: _UserBubble(turn)) : _UserBubble(turn),
    final AssistantTurn turn => _AssistantBlock(
      turn,
      live: live,
      loadMediaImage: loadMediaImage,
      riseIn: arriving,
    ),
    final ToolCall call => ToolCard(call),
    final UiSurfaceItem surface => SurfaceBlock(
      surface,
      loadSurface: loadSurface,
      onUiAction: onUiAction,
      onSignal: onSignal,
    ),
    final Notice notice when notice.retryable && onRetry != null => _FailedCard(
      notice,
      onRetry: onRetry!,
      retrying: retrying,
      attempt: attempt,
      onStop: onStop,
    ),
    final Notice notice => _NoticeLine(notice),
    final OfflineMarker marker => _OfflineMarkerLine(marker),
    final PromptRecord record => SettledLine(
      title: record.title,
      detail: record.detail,
      outcome: switch (record.outcome) {
        PromptOutcome.answered => SettledOutcome.answered,
        PromptOutcome.skipped => SettledOutcome.skipped,
        PromptOutcome.expired => SettledOutcome.expired,
      },
    ),
  };
}

Rect _rectOf(BuildContext context) {
  final box = context.findRenderObject()! as RenderBox;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// The last exchange folds away: height to 0, scaled to .96, faded by 60% of
/// the way, blurred a pixel (frame A3). Under reduced motion it only fades.
class _Collapse extends StatelessWidget {
  const _Collapse({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (context.reduceMotion) {
      return TweenAnimationBuilder<double>(
        tween: Tween(begin: 1, end: 0),
        duration: const Duration(milliseconds: 150),
        builder: (context, t, child) => Opacity(opacity: t, child: child),
        child: child,
      );
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 1, end: 0),
      duration: const Duration(milliseconds: 300),
      curve: IrisCurves.exit,
      builder: (context, t, child) => ClipRect(
        child: Align(
          alignment: Alignment.bottomCenter,
          heightFactor: t,
          child: Opacity(
            opacity: (t / .4).clamp(0.0, 1.0),
            child: Transform.scale(scale: .96 + .04 * t, child: child),
          ),
        ),
      ),
      child: child,
    );
  }
}

class _UserBubble extends StatelessWidget {
  const _UserBubble(this.turn);

  final UserTurn turn;

  /// A soft shape with the bottom-right corner pulled in, so the bubble reads
  /// as sent from the right.
  static const _shape = BorderRadius.only(
    topLeft: Radius.circular(22),
    topRight: Radius.circular(22),
    bottomRight: Radius.circular(8),
    bottomLeft: Radius.circular(22),
  );

  /// A steer points back up into the turn it joins, so its pulled-in corner
  /// is the top right.
  static const _steerShape = BorderRadius.only(
    topLeft: Radius.circular(22),
    topRight: Radius.circular(8),
    bottomRight: Radius.circular(22),
    bottomLeft: Radius.circular(22),
  );

  static const _padding = EdgeInsets.symmetric(horizontal: 16, vertical: 12);

  @override
  Widget build(BuildContext context) {
    final theme = context.iris;
    final grey = theme.typography.caption.copyWith(
      fontSize: 12,
      color: theme.palette.inkMuted,
    );
    Widget bubble() {
      final text = Text(
        turn.text,
        style: theme.typography.body.copyWith(
          height: 1.45,
          color: theme.palette.ink,
        ),
      );
      if (!turn.steered) {
        return IrisGlassBox(
          bright: true,
          borderRadius: _shape,
          padding: _padding,
          child: text,
        );
      }
      return CustomPaint(
        foregroundPainter: DashedRRectPainter(
          color: theme.palette.inkMuted,
          radius: _steerShape,
        ),
        child: Padding(padding: _padding, child: text),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) => Align(
        alignment: Alignment.centerRight,
        // At most 78% of the column, so a short message stays short and a long
        // one never runs the full width into the agent's replies.
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (turn.fromQueue) const _FromQueueTag(),
            if (turn.attachments.isNotEmpty)
              Wrap(
                alignment: WrapAlignment.end,
                spacing: IrisSpace.xs,
                runSpacing: IrisSpace.xs,
                children: [
                  for (final name in turn.attachments)
                    AttachmentChip(name: name),
                ],
              ),
            if (turn.attachments.isNotEmpty && turn.text.isNotEmpty)
              const SizedBox(height: IrisSpace.xs),
            if (turn.text.isNotEmpty)
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth * .78,
                ),
                child: bubble(),
              ),
            if (turn.steered) ...[
              const SizedBox(height: IrisSpace.xs),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SendGlyph(
                    SendKind.steer,
                    color: theme.palette.inkMuted,
                    size: 13,
                  ),
                  const SizedBox(width: IrisSpace.xxs),
                  Flexible(
                    child: Text(
                      turn.steerPending
                          ? 'Waiting for next step'
                          : turn.steerStep != null
                          ? 'Steered · picked up at step ${turn.steerStep}'
                          : 'Steered',
                      style: grey,
                    ),
                  ),
                ],
              ),
            ],
            if (turn.sendState != SendState.sent) ...[
              const SizedBox(height: IrisSpace.xs),
              Text(
                turn.sendState == SendState.retrying
                    ? 'Waiting to send · trying again'
                    : 'Waiting to send',
                style: grey,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// "From queue" in grey, fading after two seconds (frame A4).
class _FromQueueTag extends StatefulWidget {
  const _FromQueueTag();

  @override
  State<_FromQueueTag> createState() => _FromQueueTagState();
}

class _FromQueueTagState extends State<_FromQueueTag> {
  bool _visible = true;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _visible = false);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
    opacity: _visible ? 1 : 0,
    duration: context.reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 300),
    child: Padding(
      padding: const EdgeInsets.only(bottom: IrisSpace.xs),
      child: Text(
        'From queue',
        style: context.type.caption.copyWith(
          fontSize: 12,
          color: context.palette.inkMuted,
        ),
      ),
    ),
  );
}

/// The name above every agent turn. The name alone: what the turn is doing is
/// said by the bubble, the caret or a card below it, not by a coloured mark.
class _IrisName extends StatelessWidget {
  const _IrisName();

  @override
  Widget build(BuildContext context) => Text(
    'Iris',
    style: context.iris.typography.heading.copyWith(
      fontSize: 13,
      fontWeight: FontWeight.w500,
      color: context.palette.inkMuted,
    ),
  );
}

/// "Iris" and a bubble, for the stretch where the agent works and no reply
/// exists yet. It sits where the live reply's own bubble will be, so one hands
/// over to the other without a jump.
class PendingTurn extends StatelessWidget {
  const PendingTurn(this.mark, {super.key});

  /// Thinking or working; [PendingMark.none] is never drawn.
  final PendingMark mark;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const _IrisName(),
      const SizedBox(height: IrisSpace.sm),
      IrisThinkingBubble(
        mode: mark == PendingMark.working
            ? ThinkingBubbleMode.scan
            : ThinkingBubbleMode.wave,
      ),
    ],
  );
}

/// The agent's turn: its name, the thoughts behind a tap, and the reply. While
/// it arrives, a grey bubble or the caret says it is still going.
class _AssistantBlock extends StatefulWidget {
  const _AssistantBlock(
    this.turn, {
    this.live,
    this.loadMediaImage,
    this.riseIn = false,
  });

  final AssistantTurn turn;

  /// The reply arrived while the screen was open: its blocks fade up.
  final bool riseIn;
  final MediaImageLoader? loadMediaImage;

  /// Non-null only while this turn is the one arriving.
  final AgentState? live;

  @override
  State<_AssistantBlock> createState() => _AssistantBlockState();
}

class _AssistantBlockState extends State<_AssistantBlock> {
  /// The reasoning is shown. It always starts closed.
  bool _thoughtsOpen = false;

  void _toggleThoughts() => setState(() => _thoughtsOpen = !_thoughtsOpen);

  @override
  Widget build(BuildContext context) {
    final theme = context.iris;
    final palette = theme.palette;
    final turn = widget.turn;
    final live = widget.live;
    final loadMediaImage = widget.loadMediaImage;
    final hasText = turn.text.trim().isNotEmpty;
    final reasoning = turn.reasoning.trim();
    final streaming = turn.streaming;
    // Thinking, or about to write: the bubble. Writing: the caret. Using a tool
    // or waiting on the person: neither, because a card below says so.
    final bubble =
        live == AgentState.thinking ||
        (live == AgentState.streaming && !hasText);
    final caret = live == AgentState.streaming && hasText;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _IrisName(),
        if (turn.redirected) ...[
          const SizedBox(height: IrisSpace.xxs),
          Text(
            'Stopped · redirected',
            style: theme.typography.caption.copyWith(
              fontSize: 12,
              color: palette.inkMuted,
            ),
          ),
        ],
        const SizedBox(height: IrisSpace.sm),
        // With the bubble showing, the bubble itself opens the reasoning;
        // otherwise a quiet link does.
        if (reasoning.isNotEmpty && !bubble) ...[
          _ThoughtsLink(open: _thoughtsOpen, onTap: _toggleThoughts),
          const SizedBox(height: IrisSpace.xs),
        ],
        if (reasoning.isNotEmpty && !bubble)
          _Thoughts(reasoning, open: _thoughtsOpen),
        // The thinking bubble hands over to the text in its place: it fades out
        // over 220 ms above the reply, whose blocks bring their own fade.
        AnimatedSwitcher(
          duration: context.reduceMotion ? Duration.zero : IrisDurations.normal,
          switchOutCurve: IrisCurves.exit,
          transitionBuilder: (child, animation) =>
              child.key == const ValueKey('reply-bubble')
              ? FadeTransition(opacity: animation, child: child)
              : child,
          layoutBuilder: (current, previous) => Stack(
            clipBehavior: Clip.none,
            children: [
              for (final child in previous)
                Positioned(top: 0, left: 0, child: child),
              ?current,
            ],
          ),
          child: hasText
              ? Opacity(
                  key: const ValueKey('reply-text'),
                  opacity: turn.redirected ? .7 : 1,
                  child: IrisMarkdown(
                    turn.text,
                    loadMediaImage: loadMediaImage,
                    highlight: !streaming,
                    riseIn: widget.riseIn,
                    onTapLink: (href) => href == leaveDemoLink
                        ? leaveDemo(context)
                        : unawaited(openLink(href)),
                  ),
                )
              : bubble
              ? IrisThinkingBubble(
                  key: const ValueKey('reply-bubble'),
                  // No entry spring: it takes over from the trailing row's
                  // bubble in the same place, so popping in again would read
                  // as a jump.
                  animateIn: false,
                  onTap: reasoning.isEmpty ? null : _toggleThoughts,
                )
              : const SizedBox.shrink(key: ValueKey('reply-none')),
        ),
        if (bubble && !hasText && reasoning.isNotEmpty)
          _Thoughts(reasoning, open: _thoughtsOpen),
        if (caret) ...[
          const SizedBox(height: IrisSpace.xs),
          const _Caret(key: ValueKey('reply-caret')),
        ],
        if (bubble && hasText) ...[
          const SizedBox(height: IrisSpace.sm),
          // No entry spring: it takes over from the trailing row's bubble in
          // the same place, so popping in again would read as a jump.
          IrisThinkingBubble(
            animateIn: false,
            onTap: reasoning.isEmpty ? null : _toggleThoughts,
          ),
          if (reasoning.isNotEmpty) _Thoughts(reasoning, open: _thoughtsOpen),
        ],
      ],
    );
  }
}

/// The quiet line that opens a turn's reasoning: "Thought process" and a
/// chevron, in the faintest ink.
class _ThoughtsLink extends StatelessWidget {
  const _ThoughtsLink({required this.open, required this.onTap});

  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return IrisPressable(
      ensureTapTarget: false,
      semanticLabel: 'Thought process',
      onTap: onTap,
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Thought process',
              style: context.type.body.copyWith(
                fontSize: 13,
                color: palette.inkMuted,
              ),
            ),
            const SizedBox(width: IrisSpace.xxs),
            AnimatedRotation(
              turns: open ? .5 : 0,
              duration: context.reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 350),
              curve: IrisCurves.standard,
              child: Icon(
                Icons.keyboard_arrow_down,
                size: 14,
                color: palette.inkMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The model's visible reasoning, shown only when the person asks for it. No
/// card and no border: muted italic text that grows open beneath its control.
class _Thoughts extends StatelessWidget {
  const _Thoughts(this.text, {required this.open});

  final String text;
  final bool open;

  @override
  Widget build(BuildContext context) {
    final body = open
        ? Padding(
            padding: const EdgeInsets.only(
              top: IrisSpace.xs,
              bottom: IrisSpace.sm,
            ),
            child: Text(
              text,
              style: context.type.body.copyWith(
                fontSize: 13,
                height: 1.55,
                fontStyle: FontStyle.italic,
                color: context.palette.inkMuted,
              ),
            ),
          )
        : const SizedBox(width: double.infinity);
    // A zero-length AnimatedSize restarts during layout, which Flutter asserts
    // on; with motion reduced there is nothing to animate, so it is left out,
    // as IrisAnimatedSize does.
    if (context.reduceMotion) return body;
    return AnimatedSize(
      duration: const Duration(milliseconds: 450),
      curve: IrisCurves.standard,
      alignment: Alignment.topCenter,
      child: body,
    );
  }
}

/// The blinking caret that marks a reply still being written.
///
/// Under reduced motion it is a solid block and runs no ticker, because a
/// blinking cursor is exactly the kind of motion that setting asks to remove.
class _Caret extends StatefulWidget {
  const _Caret({super.key});

  @override
  State<_Caret> createState() => _CaretState();
}

class _CaretState extends State<_Caret> with SingleTickerProviderStateMixin {
  late final AnimationController _blink = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
  );

  bool _reduced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = context.reduceMotion;
    if (_reduced) {
      _blink.stop();
    } else if (!_blink.isAnimating) {
      _blink.repeat();
    }
  }

  @override
  void dispose() {
    _blink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = context.palette.inkMuted;
    return AnimatedBuilder(
      animation: _blink,
      builder: (context, _) => Opacity(
        // Stepped, not faded: the on and off halves are hard edges, as the
        // design's steps(1) keyframe is.
        opacity: _reduced || _blink.value < .5 ? 1 : 0,
        child: Align(
          alignment: Alignment.centerLeft,
          child: Container(
            width: 8,
            height: 16,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
      ),
    );
  }
}

/// A turn that failed, with a way to run it again: the design's failed-turn
/// card (frame B2). The cause is the first line, in plain words; Details opens
/// the whole message in mono. While the retry is on its way the card goes
/// neutral and shows the attempt and a Stop, so a second tap cannot send a
/// second retry.
class _FailedCard extends StatefulWidget {
  const _FailedCard(
    this.notice, {
    required this.onRetry,
    required this.retrying,
    required this.attempt,
    this.onStop,
  });

  final Notice notice;
  final VoidCallback onRetry;
  final bool retrying;
  final int attempt;
  final VoidCallback? onStop;

  @override
  State<_FailedCard> createState() => _FailedCardState();
}

class _FailedCardState extends State<_FailedCard> {
  bool _details = false;

  String get _cause {
    final line = widget.notice.text.split('\n').first.trim();
    return line.length > 140 ? '${line.substring(0, 140)}…' : line;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final type = context.type;
    final failed = palette.colorFor(AgentState.failed);
    final retrying = widget.retrying;
    return IrisCard(
      accent: retrying ? null : failed,
      child: retrying
          ? _retrying(palette, type)
          : _failed(palette, type, failed),
    );
  }

  /// The quiet second button: a glass pill.
  Widget _glass(
    IrisPalette palette,
    IrisTypography type,
    String label,
    VoidCallback? onTap,
  ) => IrisPressable(
    onTap: onTap,
    scale: .97,
    semanticLabel: label,
    child: SizedBox(
      height: 44,
      child: IrisGlassBox(
        borderRadius: const BorderRadius.all(IrisRadius.full),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Center(
          widthFactor: 1,
          child: Text(
            label,
            style: type.body.copyWith(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: palette.ink,
            ),
          ),
        ),
      ),
    ),
  );

  Widget _retrying(IrisPalette palette, IrisTypography type) => Semantics(
    container: true,
    excludeSemantics: true,
    label: 'Retrying',
    child: Row(
      children: [
        const IrisOrb(state: AgentState.loading, size: 22, glow: false),
        const SizedBox(width: IrisSpace.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Retrying…',
                style: type.body.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: palette.ink,
                ),
              ),
              Text(
                'attempt ${widget.attempt}',
                style: type.caption.copyWith(
                  fontSize: 12,
                  color: palette.inkMuted,
                ),
              ),
            ],
          ),
        ),
        if (widget.onStop != null) _glass(palette, type, 'Stop', widget.onStop),
      ],
    ),
  );

  Widget _failed(IrisPalette palette, IrisTypography type, Color failed) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.close, size: 16, color: failed),
              const SizedBox(width: IrisSpace.xs),
              Expanded(
                child: Text(
                  'The turn stopped',
                  style: type.body.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: failed,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: IrisSpace.xs),
          Text(
            _cause,
            style: type.body.copyWith(
              height: 1.4,
              color: palette.ink.withValues(alpha: .9),
            ),
          ),
          if (_details) ...[
            const SizedBox(height: IrisSpace.md),
            Container(
              key: const ValueKey('failure-details'),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: palette.ink.withValues(alpha: .06),
                borderRadius: BorderRadius.circular(11),
              ),
              child: SelectableText(
                widget.notice.text,
                style: type.codeSmall.copyWith(
                  fontSize: 11,
                  color: palette.ink,
                ),
              ),
            ),
          ],
          const SizedBox(height: IrisSpace.md),
          Row(
            children: [
              Expanded(
                flex: 2,
                child: IrisPressable(
                  key: const ValueKey('retry'),
                  onTap: () {
                    unawaited(IrisHaptics.commit());
                    widget.onRetry();
                  },
                  scale: .97,
                  semanticLabel: 'Retry',
                  child: Container(
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: palette.ink,
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Text(
                      'Retry',
                      style: type.body.copyWith(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: palette.inkInverse,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: IrisSpace.sm),
              Expanded(
                child: _glass(
                  palette,
                  type,
                  'Details',
                  () => setState(() => _details = !_details),
                ),
              ),
            ],
          ),
        ],
      );
}

class _NoticeLine extends StatelessWidget {
  const _NoticeLine(this.notice);

  final Notice notice;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final type = context.type;
    if (notice.isError) {
      // An error gets a tinted notice, not just red text, so it is found
      // without reading. The text carries the colour too, for contrast.
      final failed = palette.colorFor(AgentState.failed);
      return Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        decoration: BoxDecoration(
          color: failed.withValues(alpha: .08),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: failed.withValues(alpha: .22),
            width: IrisStroke.hairline,
          ),
        ),
        child: Text(
          notice.text,
          style: type.body.copyWith(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            height: 1.4,
            color: failed,
          ),
        ),
      );
    }
    return Center(
      child: Text(
        notice.text,
        textAlign: TextAlign.center,
        style: type.caption.copyWith(color: palette.inkMuted),
      ),
    );
  }
}

/// "Server offline · 14:02": a quiet divider where a reply stopped because the
/// server went away. The time is in the device's own format.
class _OfflineMarkerLine extends StatelessWidget {
  const _OfflineMarkerLine(this.marker);

  final OfflineMarker marker;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final type = context.type;
    final time = MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(marker.at),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    final rule = Expanded(
      child: Divider(
        color: palette.ink.withValues(alpha: .12),
        thickness: IrisStroke.hairline,
        height: 1,
      ),
    );
    return Semantics(
      label: 'Server offline at $time',
      excludeSemantics: true,
      child: Row(
        children: [
          rule,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              'Server offline · $time',
              style: type.caption.copyWith(
                fontSize: 12,
                color: palette.inkMuted,
              ),
            ),
          ),
          rule,
        ],
      ),
    );
  }
}

/// A tool the agent ran: what, with what, and how it ended. Tap to expand and
/// see the output.
class ToolCard extends StatefulWidget {
  const ToolCard(this.call, {super.key});

  final ToolCall call;

  @override
  State<ToolCard> createState() => _ToolCardState();
}

class _ToolCardState extends State<ToolCard> {
  bool _open = false;

  /// Long outputs are cut here even when open; the full text stays on the
  /// server.
  static const _limit = 4000;

  static String _clip(String text) =>
      text.length <= _limit ? text : '${text.substring(0, _limit)}…';

  @override
  Widget build(BuildContext context) {
    final theme = context.iris;
    final palette = theme.palette;
    final call = widget.call;
    final arguments = call.arguments?.trim() ?? '';
    final output = call.output?.trim() ?? '';
    final (statusColor, statusText) = switch (call.status) {
      ToolStatus.running => (palette.inkMuted, 'Running'),
      ToolStatus.done => (palette.inkMuted, 'Done'),
      ToolStatus.failed => (palette.colorFor(AgentState.failed), 'Failed'),
    };
    return IrisPressable(
      onTap: arguments.isEmpty && output.isEmpty
          ? null
          : () => setState(() => _open = !_open),
      semanticLabel: '${call.name}, $statusText',
      ensureTapTarget: false,
      child: IrisGlassBox(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: palette.ink.withValues(alpha: .06),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: switch (call.status) {
                    ToolStatus.running => const IrisThinkingBubble(
                      mode: ThinkingBubbleMode.scan,
                      bare: true,
                    ),
                    ToolStatus.done => Icon(
                      Icons.check,
                      size: 16,
                      color: palette.inkMuted,
                    ),
                    ToolStatus.failed => Icon(
                      Icons.close,
                      size: 16,
                      color: statusColor,
                    ),
                  },
                ),
                const SizedBox(width: IrisSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // The card's label already says the name and state.
                      ExcludeSemantics(
                        child: Text(
                          call.name,
                          overflow: TextOverflow.ellipsis,
                          style: theme.typography.code.copyWith(
                            height: 1.3,
                            color: palette.ink,
                          ),
                        ),
                      ),
                      if (arguments.isNotEmpty)
                        ExcludeSemantics(
                          excluding: !_open,
                          child: Text(
                            _clip(arguments),
                            maxLines: _open ? null : 1,
                            overflow: _open ? null : TextOverflow.ellipsis,
                            style: theme.typography.codeSmall.copyWith(
                              color: palette.inkMuted,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: IrisSpace.sm),
                ExcludeSemantics(
                  child: Text(
                    statusText,
                    style: theme.typography.caption.copyWith(
                      fontSize: 12,
                      color: statusColor,
                    ),
                  ),
                ),
              ],
            ),
            if (_open && output.isNotEmpty) ...[
              const SizedBox(height: IrisSpace.sm),
              Text(
                _clip(output),
                style: theme.typography.codeSmall.copyWith(color: palette.ink),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
