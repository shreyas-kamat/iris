/// Where the person writes to the agent, stops it, and finds slash commands.
///
/// A frosted pill holds "+", the field, voice and the one action (dictate, send,
/// stop or what sending will do); the model and the context sit under it.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import '../../app/preferences.dart';
import '../../app/scope.dart';
import '../../data/chat/attachment.dart';
import '../../data/chat/chat_models.dart';
import '../../data/prefs/preferences_store.dart';
import '../../design/components/controls.dart';
import '../../design/components/glass.dart';
import '../../design/components/primitives.dart';
import '../../design/components/send_glyph.dart';
import '../../design/platform/platform_feel.dart';
import '../../design/theme/iris_theme.dart';
import '../../design/tokens/metrics.dart';
import '../../design/tokens/motion.dart';
import '../../design/tokens/palette.dart';
import 'attachment_chip.dart';
import 'attachment_menu.dart';
import 'attachment_picker.dart';

/// What the one action button does.
enum ComposerAction { mic, send, stop, busy }

/// [busyGlyph] is true when the typed text would queue, steer or interrupt.
ComposerAction composerActionFor({
  required bool running,
  required bool canSend,
  required bool busyGlyph,
  required bool hasMic,
}) {
  if (running) return busyGlyph ? ComposerAction.busy : ComposerAction.stop;
  return canSend || !hasMic ? ComposerAction.send : ComposerAction.mic;
}

class Composer extends StatelessWidget {
  const Composer({
    required this.controller,
    required this.running,
    required this.onSend,
    required this.onStop,
    this.enabled = true,
    this.commands = const [],
    this.model,
    this.onModel,
    this.state = AgentState.idle,
    this.contextUsage,
    this.attachments = const [],
    this.onAttach,
    this.onRemoveAttachment,
    this.recording,
    this.level,
    this.transcribing = false,
    this.onMic,
    this.onStopRecording,
    this.onCancelRecording,
    this.maxRecording = const Duration(minutes: 2),
    this.voiceMode = false,
    this.onVoice,
    this.onContext,
    this.busyMode = BusyMode.interrupt,
    this.offline = false,
    super.key,
  });

  /// The server is away: typing still works (messages wait), but the model
  /// chip, dictation and calls need the server and say so.
  final bool offline;

  /// What a control that needs the server says while it is away.
  static const needsServer = 'Needs your server';

  final TextEditingController controller;

  /// A turn is in progress: the action is Stop until there is text, then it is
  /// the glyph of what sending will do ([busyMode]).
  final bool running;

  /// What sending does while a turn runs; picks the glyph and its tag.
  final BusyMode busyMode;
  final VoidCallback onSend;
  final VoidCallback onStop;

  /// False while the conversation cannot take a message.
  final bool enabled;

  /// Slash commands to suggest while the person types one.
  final List<SlashCommand> commands;

  /// The model the next turn will use, shown as a chip. Null hides the chip.
  final String? model;

  /// Opens the model picker. Null shows the chip as read-only.
  final VoidCallback? onModel;

  /// The turn's current state.
  final AgentState state;

  /// How full the context window is; null hides the ring until the gateway
  /// first says, which it does after a turn.
  final ContextUsage? contextUsage;

  /// Opens the context sheet.
  final VoidCallback? onContext;

  /// Files waiting to go with the next message.
  final List<Attachment> attachments;

  /// Called with what the person chose from the "+" menu. Null hides the
  /// button.
  final ValueChanged<AttachSource>? onAttach;
  final ValueChanged<int>? onRemoveAttachment;

  /// How long the current clip has run; null when not recording.
  final Duration? recording;

  /// The loudness of what is being recorded, 0 to 1, about ten a second.
  final Stream<double>? level;

  /// The clip is with Hermes being turned into text.
  final bool transcribing;
  final VoidCallback? onMic;
  final VoidCallback? onStopRecording;
  final VoidCallback? onCancelRecording;

  /// How long a clip may run; the server's `voice.max_recording_seconds`.
  /// Shown beside the clock, and enforced by the caller.
  final Duration maxRecording;

  /// The server offers a live call: while the field is empty the action slot
  /// holds the voice button, and the first-run tags may show.
  final bool voiceMode;

  /// Starts a call. Used with [voiceMode].
  final VoidCallback? onVoice;

  /// At most this many suggestions show, so they never hide the transcript.
  static const suggestions = 5;

  /// Commands matching what has been typed: a slash and the start of a name,
  /// before any argument.
  List<SlashCommand> _matching(String text) {
    if (!text.startsWith('/') || text.contains(' ') || commands.isEmpty) {
      return const [];
    }
    final query = text.toLowerCase();
    return commands
        .where((command) => command.name.toLowerCase().startsWith(query))
        .take(suggestions)
        .toList();
  }

  void _choose(SlashCommand command) {
    final text = '${command.name} ';
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.iris;
    final palette = theme.palette;
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final matching = _matching(value.text);
        final canSend =
            enabled && (value.text.trim().isNotEmpty || attachments.isNotEmpty);
        final typed = value.text.trimLeft();
        final busyCommand = RegExp(r'^/(queue|steer)\s+\S').firstMatch(typed);
        // While a reply runs, the action is Stop until there is something to
        // send; then it is the glyph of what sending will do.
        final busyKind = !running || !canSend
            ? null
            : busyCommand != null
            ? (busyCommand.group(1) == 'queue'
                  ? SendKind.queue
                  : SendKind.steer)
            : typed.startsWith('/')
            ? null
            : SendKind.forMode(busyMode);
        final showVoice =
            voiceMode &&
            onVoice != null &&
            !running &&
            !canSend &&
            attachments.isEmpty;
        final action = composerActionFor(
          running: running,
          canSend: canSend,
          busyGlyph: busyKind != null,
          hasMic: onMic != null,
        );
        final motion = context.reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 220);
        final fieldStyle = theme.typography.body.copyWith(
          fontSize: 15,
          height: 1.45,
          color: palette.ink,
        );
        final button = switch (action) {
          ComposerAction.mic => _ActionButton(
            key: const ValueKey('mic'),
            label: 'Dictate',
            onTap: offline || !enabled ? null : onMic,
            child: Icon(Icons.mic_none, size: 20, color: palette.inkInverse),
          ),
          ComposerAction.send => _ActionButton(
            key: const ValueKey('send'),
            label: 'Send',
            onTap: canSend ? onSend : null,
            child: SendGlyph(
              SendKind.send,
              color: palette.inkInverse,
              size: 20,
            ),
          ),
          ComposerAction.stop => _ActionButton(
            key: const ValueKey('stop'),
            label: 'Stop',
            onTap: onStop,
            child: SendGlyph(
              SendKind.stop,
              color: palette.inkInverse,
              size: 20,
            ),
          ),
          ComposerAction.busy => Row(
            key: ValueKey('busy-${busyKind!.name}'),
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: IrisSpace.xs),
                // The button's hint already says it.
                child: ExcludeSemantics(
                  child: Text(
                    busyKind.semanticLabel,
                    style: theme.typography.body.copyWith(
                      fontSize: 12,
                      color: palette.inkMuted,
                    ),
                  ),
                ),
              ),
              _ActionButton(
                label: _busyHint(busyKind),
                onTap: () {
                  unawaited(IrisHaptics.commit());
                  onSend();
                },
                child: SendGlyph(busyKind, color: palette.inkInverse, size: 20),
              ),
            ],
          ),
        };
        // Send, attach and the rest belong to the field: they keep the keyboard.
        return TextFieldTapRegion(
          child: Padding(
            // The scaffold already clears the home indicator and the keyboard,
            // so only the gutter and a little air are added here.
            padding: const EdgeInsets.fromLTRB(16, IrisSpace.sm, 16, 0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (matching.isNotEmpty) ...[
                  IrisGlassBox(
                    frosted: true,
                    borderRadius: BorderRadius.circular(20),
                    padding: const EdgeInsets.symmetric(
                      horizontal: IrisSpace.md,
                    ),
                    child: Column(
                      children: [
                        for (final command in matching)
                          IrisPressable(
                            onTap: () => _choose(command),
                            semanticLabel:
                                '${command.name}, ${command.description}',
                            child: ExcludeSemantics(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: IrisSpace.xs,
                                ),
                                child: Row(
                                  children: [
                                    Text(
                                      command.name,
                                      style: theme.typography.code.copyWith(
                                        color: palette.ink,
                                      ),
                                    ),
                                    const SizedBox(width: IrisSpace.sm),
                                    Expanded(
                                      child: Text(
                                        command.description,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.typography.caption
                                            .copyWith(color: palette.inkMuted),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: IrisSpace.sm),
                ],
                if (attachments.isNotEmpty) ...[
                  SizedBox(
                    height: 52,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: attachments.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(width: IrisSpace.xs),
                      itemBuilder: (context, i) => AttachmentChip(
                        name: attachments[i].name,
                        bytes: attachments[i].bytes,
                        size: attachments[i].bytes.length,
                        onRemove: onRemoveAttachment == null
                            ? null
                            : () => onRemoveAttachment!(i),
                      ),
                    ),
                  ),
                  if (attachments.length >= Attachment.maxPerMessage)
                    Text(
                      '5 / 5 files',
                      style: theme.typography.body.copyWith(
                        fontSize: 12,
                        color: palette.inkMuted,
                      ),
                    ),
                  const SizedBox(height: IrisSpace.sm),
                ],
                if (showVoice &&
                    !offline &&
                    action == ComposerAction.mic &&
                    !transcribing)
                  const _VoiceTags(key: ValueKey('voice-tags')),
                if (recording != null || transcribing)
                  _RecordingBar(
                    elapsed: recording,
                    maxRecording: maxRecording,
                    transcribing: transcribing,
                    level: level,
                    onStop: onStopRecording ?? () {},
                    onCancel: onCancelRecording ?? () {},
                  )
                else
                  IrisGlassBox(
                    key: const ValueKey('composer-pill'),
                    frosted: true,
                    // Round at one line, a rounded box once the field grows.
                    borderRadius: BorderRadius.circular(28),
                    padding: const EdgeInsets.all(6),
                    // The contents dim, not the glass: an Opacity around a
                    // BackdropFilter would lose the blur.
                    child: Opacity(
                      opacity: offline ? .6 : 1,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          if (onAttach != null && !running)
                            SizedBox.square(
                              dimension: 44,
                              child: _AttachButton(
                                enabled: enabled,
                                full:
                                    attachments.length >=
                                    Attachment.maxPerMessage,
                                onPick: onAttach!,
                              ),
                            )
                          else
                            const SizedBox(width: IrisSpace.sm),
                          Expanded(
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 44),
                              alignment: Alignment.centerLeft,
                              padding: const EdgeInsets.symmetric(
                                horizontal: IrisSpace.xs,
                                vertical: IrisSpace.xs,
                              ),
                              // Borderless: the pill is the chrome.
                              child: TextField(
                                controller: controller,
                                minLines: 1,
                                maxLines: 5,
                                keyboardType: TextInputType.multiline,
                                cursorColor: palette.ink,
                                style: fieldStyle,
                                decoration: InputDecoration(
                                  isCollapsed: true,
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  disabledBorder: InputBorder.none,
                                  contentPadding: EdgeInsets.zero,
                                  hintText: 'Message Iris…',
                                  hintStyle: fieldStyle.copyWith(
                                    color: palette.inkMuted,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          AnimatedSwitcher(
                            duration: motion,
                            child: showVoice
                                ? _needsServer(
                                    key: const ValueKey('voice'),
                                    child: IrisPressable(
                                      onTap: offline || !enabled
                                          ? null
                                          : onVoice,
                                      semanticLabel: 'Talk hands-free',
                                      ensureTapTarget: false,
                                      child: SizedBox.square(
                                        dimension: 44,
                                        child: ExcludeSemantics(
                                          child: Icon(
                                            Icons.graphic_eq,
                                            size: 20,
                                            color: palette.inkMuted,
                                          ),
                                        ),
                                      ),
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                          AnimatedSwitcher(
                            duration: motion,
                            switchInCurve: IrisCurves.standard,
                            transitionBuilder: (child, animation) =>
                                FadeTransition(
                                  opacity: animation,
                                  child: ScaleTransition(
                                    scale: Tween(
                                      begin: .9,
                                      end: 1.0,
                                    ).animate(animation),
                                    child: child,
                                  ),
                                ),
                            child: action == ComposerAction.mic
                                ? _needsServer(
                                    key: const ValueKey('mic-slot'),
                                    child: button,
                                  )
                                : button,
                          ),
                        ],
                      ),
                    ),
                  ),
                // The model and the context, under the pill. 44 high, not the
                // mockup's 32, so both are full-size targets.
                SizedBox(
                  height: 44,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: switch (model) {
                              null => null,
                              final model => _needsServer(
                                child: _ModelChip(
                                  model: model,
                                  onTap: offline ? null : onModel,
                                ),
                              ),
                            },
                          ),
                        ),
                        if (contextUsage case final usage?)
                          _ContextRing(usage: usage, onTap: onContext),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Says why [child] is off while the server is away.
  Widget _needsServer({required Widget child, Key? key}) => offline
      ? Tooltip(
          key: key,
          message: needsServer,
          child: Semantics(hint: needsServer, child: child),
        )
      : KeyedSubtree(key: key, child: child);

  static String _busyHint(SendKind kind) => switch (kind) {
    SendKind.queue => 'Queue, sends after the running reply',
    SendKind.steer => 'Steer, joins the running reply at its next step',
    SendKind.interrupt => 'Interrupt, stops the running reply and sends this',
    _ => 'Send',
  };
}

/// The model the next turn will use. Tapping it opens the picker; when there is
/// no picker (the conversation is not live) it is a label and carries no chevron.
class _ModelChip extends StatelessWidget {
  const _ModelChip({required this.model, this.onTap});

  final String model;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return IrisPressable(
      onTap: onTap,
      semanticLabel: 'Model: $model',
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                model,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.type.body.copyWith(
                  fontSize: 13,
                  color: palette.inkMuted,
                ),
              ),
            ),
            if (onTap != null) ...[
              const SizedBox(width: IrisSpace.xs),
              Icon(
                Icons.keyboard_arrow_down,
                size: 14,
                color: palette.inkMuted,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The one action: a 40 ink circle inside a 44 hit area, faded when off.
class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.onTap,
    required this.child,
    super.key,
  });

  final String label;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: onTap == null ? .4 : 1,
    child: IrisPressable(
      onTap: onTap,
      semanticLabel: label,
      scale: .92,
      ensureTapTarget: false,
      child: SizedBox.square(
        dimension: 44,
        child: Center(
          child: Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: context.palette.ink,
              shape: BoxShape.circle,
            ),
            child: ExcludeSemantics(child: child),
          ),
        ),
      ),
    ),
  );
}

/// The context window as a percentage and a ring under the pill. Tapping it
/// opens the numbers.
class _ContextRing extends StatelessWidget {
  const _ContextRing({required this.usage, this.onTap});

  final ContextUsage usage;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final percent = usage.percent.round();
    // Grey until the window is nearly full, then needs-you: the one moment
    // the ring asks anything of the person.
    final tint = percent >= 90
        ? palette.colorFor(AgentState.waiting)
        : palette.inkMuted;
    return IrisPressable(
      onTap: onTap,
      semanticLabel: 'Context window, $percent percent',
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$percent%',
              style: context.type.body.copyWith(fontSize: 12, color: tint),
            ),
            const SizedBox(width: 6),
            IrisRing(
              value: usage.percent / 100,
              semanticLabel: 'Context window, $percent percent',
              color: tint,
            ),
          ],
        ),
      ),
    );
  }
}

/// The "+" : rotates to an x while its menu is open, and is off at the limit.
class _AttachButton extends StatefulWidget {
  const _AttachButton({
    required this.enabled,
    required this.full,
    required this.onPick,
  });

  final bool enabled;
  final bool full;
  final ValueChanged<AttachSource> onPick;

  @override
  State<_AttachButton> createState() => _AttachButtonState();
}

class _AttachButtonState extends State<_AttachButton> {
  bool _open = false;

  Future<void> _show() async {
    final box = context.findRenderObject()! as RenderBox;
    final anchor = box.localToGlobal(Offset.zero) & box.size;
    setState(() => _open = true);
    final source = await showAttachMenu(context, anchor: anchor);
    if (!mounted) return;
    setState(() => _open = false);
    if (source != null) widget.onPick(source);
  }

  @override
  Widget build(BuildContext context) {
    final off = !widget.enabled || widget.full;
    return Opacity(
      opacity: widget.full ? .38 : 1,
      child: IrisPressable(
        onTap: off ? null : () => unawaited(_show()),
        semanticLabel: 'Attach',
        child: AnimatedRotation(
          turns: _open ? .125 : 0,
          duration: context.reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 160),
          child: Icon(Icons.add, size: 20, color: context.palette.inkMuted),
        ),
      ),
    );
  }
}

/// Shown above the composer once the context window is 95% full: Branch
/// starts a fresh chat that carries a summary.
class ContextStrip extends StatelessWidget {
  const ContextStrip({required this.onBranch, super.key});

  final VoidCallback onBranch;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final needs = palette.colorFor(AgentState.waiting);
    return IrisCard(
      accent: needs,
      radius: IrisRadius.full,
      padding: const EdgeInsets.only(left: IrisSpace.lg),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Context is nearly full. Older turns will be summarised.',
                style: context.type.body.copyWith(
                  fontSize: 13,
                  color: palette.ink,
                ),
              ),
            ),
            IrisPressable(
              onTap: onBranch,
              semanticLabel: 'Branch with a summary',
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: IrisSpace.md),
                child: Text(
                  'Branch',
                  style: context.type.body.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: palette.ink,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The composer while dictating: the pill holds Cancel, a red dot, the clock
/// against the server's cap, a level meter and Done. While the clip is turned
/// into text it says so and the Done slot stays empty, so nothing shifts.
/// Reduced motion: the meter moves at most four times a second.
class _RecordingBar extends StatefulWidget {
  const _RecordingBar({
    required this.elapsed,
    required this.maxRecording,
    required this.transcribing,
    required this.level,
    required this.onStop,
    required this.onCancel,
  });

  final Duration? elapsed;
  final Duration maxRecording;
  final bool transcribing;
  final Stream<double>? level;
  final VoidCallback onStop;
  final VoidCallback onCancel;

  @override
  State<_RecordingBar> createState() => _RecordingBarState();
}

class _RecordingBarState extends State<_RecordingBar> {
  /// The newest levels, oldest first; one per bar of the meter.
  final _level = ValueNotifier<List<double>>(const []);
  StreamSubscription<double>? _sub;
  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);

  /// Read in build, where it is safe to ask; the stream callback only reads it.
  bool _reduced = false;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(_RecordingBar old) {
    super.didUpdateWidget(old);
    if (old.level != widget.level) _listen();
  }

  void _listen() {
    unawaited(_sub?.cancel());
    _sub = widget.level?.listen((value) {
      // Under reduced motion the level changes at most four times a second.
      final now = DateTime.now();
      if (_reduced &&
          now.difference(_last) < const Duration(milliseconds: 250)) {
        return;
      }
      _last = now;
      final levels = [..._level.value, value.clamp(0.0, 1.0)];
      _level.value = levels.length > _LevelPainter.bars
          ? levels.sublist(levels.length - _LevelPainter.bars)
          : levels;
    });
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    _level.dispose();
    super.dispose();
  }

  static String _clock(Duration d) =>
      '${d.inSeconds ~/ 60}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final theme = context.iris;
    final palette = theme.palette;
    _reduced = context.reduceMotion;
    final text = theme.typography.body.copyWith(
      fontSize: 13,
      color: palette.inkMuted,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return IrisGlassBox(
      key: const ValueKey('recording-bar'),
      frosted: true,
      borderRadius: BorderRadius.circular(28),
      padding: const EdgeInsets.all(6),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          children: widget.transcribing
              ? [
                  const SizedBox(width: 44, height: 44),
                  Expanded(
                    child: Text(
                      'Transcribing…',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: text,
                    ),
                  ),
                  const SizedBox(width: 44, height: 44),
                ]
              : [
                  IrisPressable(
                    onTap: widget.onCancel,
                    semanticLabel: 'Cancel recording',
                    ensureTapTarget: false,
                    child: SizedBox.square(
                      dimension: 44,
                      child: Icon(
                        Icons.close,
                        size: 20,
                        color: palette.inkMuted,
                      ),
                    ),
                  ),
                  const SizedBox(width: IrisSpace.xs),
                  Container(
                    key: const ValueKey('recording-dot'),
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: palette.colorFor(AgentState.failed),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: IrisSpace.sm),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 140),
                    child: Text(
                      '${_clock(widget.elapsed ?? Duration.zero)} / '
                      '${_clock(widget.maxRecording)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text,
                    ),
                  ),
                  const SizedBox(width: IrisSpace.sm),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: RepaintBoundary(
                        child: CustomPaint(
                          key: const ValueKey('recording-level'),
                          size: const Size(_LevelPainter.width, 20),
                          painter: _LevelPainter(_level, palette.inkMuted),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: IrisSpace.sm),
                  _ActionButton(
                    label: 'Stop recording',
                    onTap: widget.onStop,
                    child: Icon(
                      Icons.check,
                      size: 20,
                      color: palette.inkInverse,
                    ),
                  ),
                ],
        ),
      ),
    );
  }
}

/// The newest level enters at the right and the rest shift left. Bars that do
/// not fit a narrow pill are the oldest, and are not drawn.
class _LevelPainter extends CustomPainter {
  _LevelPainter(this._levels, this.color) : super(repaint: _levels);

  static const bars = 18;
  static const width = bars * 6.0 - 3;

  final ValueNotifier<List<double>> _levels;
  final Color color;

  List<double> get levels => _levels.value;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (var i = 0; i < bars; i++) {
      final left = size.width - 3 - i * 6;
      if (left < 0) break;
      final level = i < levels.length ? levels[levels.length - 1 - i] : 0.0;
      final height = 4 + 16 * level;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left, (size.height - height) / 2, 3, height),
          const Radius.circular(1.5),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_LevelPainter old) =>
      old._levels != _levels || old.color != color;
}

/// The first-run tags that name the two buttons (frame A2). Shown once per
/// install: the first time they appear they are marked seen, and they go by
/// themselves after a few seconds.
///
/// Without a provider scope (a bare test) there is nowhere to remember, so
/// nothing is shown.
class _VoiceTags extends StatefulWidget {
  const _VoiceTags({super.key});

  @override
  State<_VoiceTags> createState() => _VoiceTagsState();
}

class _VoiceTagsState extends State<_VoiceTags> {
  static const _lifetime = Duration(seconds: 8);

  bool _visible = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    final container = maybeProviderContainer(context);
    if (container == null) return;
    final seen =
        container.read(preferencesProvider)[(
          '',
          PreferenceKeys.voiceTagsSeen,
        )] ==
        'true';
    if (seen) return;
    _visible = true;
    // Written after the first frame, so building the tags never changes state
    // that something else is watching.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      container
          .read(preferencesProvider.notifier)
          .set('', PreferenceKeys.voiceTagsSeen, 'true');
    });
    _timer = Timer(_lifetime, () {
      if (mounted) setState(() => _visible = false);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: IrisSpace.sm),
      child: Align(
        alignment: Alignment.centerRight,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: const [
            // The carets point down at the buttons: the action is at the
            // right end of the pill, the voice button left of it.
            _Tag('Tap to dictate', caretFromRight: 23),
            SizedBox(height: IrisSpace.xs),
            _Tag('Talk hands-free', caretFromRight: 67),
          ],
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, {required this.caretFromRight});

  final String text;
  final double caretFromRight;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    // Ink on the page ground: the tag is the one inverted thing on screen.
    return Semantics(
      label: text,
      excludeSemantics: true,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: palette.ink,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              text,
              style: context.type.label.copyWith(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: palette.canvas,
              ),
            ),
          ),
          Positioned(
            bottom: -4,
            right: caretFromRight,
            child: Transform.rotate(
              angle: .785398,
              child: Container(width: 10, height: 10, color: palette.ink),
            ),
          ),
        ],
      ),
    );
  }
}
