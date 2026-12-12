/// The design gallery.
///
/// Every token and component in one scroll, in whichever skin and brightness is
/// selected. It exists because a design system is only coherent if you can see
/// all of it at once — a component that looks right on its own screen and wrong
/// beside its siblings is the normal failure mode, and it is invisible until
/// they are on the same page.
///
/// It is also the golden-test surface: the same widgets, captured per skin.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme_controller.dart';
import '../../data/chat/chat_models.dart';
import '../../design/components/controls.dart';
import '../../design/components/glass.dart';
import '../../design/components/iris_orb.dart';
import '../../design/components/iris_page.dart';
import '../../design/components/iris_thinking_bubble.dart';
import '../../design/components/iris_voice_orb.dart';
import '../../design/components/primitives.dart';
import '../../design/components/segmented.dart';
import '../../design/components/settings_list.dart';
import '../../design/platform/adaptive.dart';
import '../../design/platform/iris_scaffold.dart';
import '../../design/platform/platform_feel.dart';
import '../../design/theme/iris_theme.dart';
import '../../design/tokens/metrics.dart';
import '../../design/tokens/oklch.dart';
import '../../design/tokens/palette.dart';
import '../chat/composer.dart';
import '../chat/conversation_row.dart';
import '../chat/transcript_view.dart';

class DesignGallery extends ConsumerWidget {
  const DesignGallery({super.key});

  /// Sections, as builders rather than instances, so the sliver can build them
  /// lazily instead of constructing every showcase on first frame.
  static const List<(String, Widget)> _sections = [
    ('Iris orb', _OrbShowcase()),
    ('Thinking bubble', _BubbleShowcase()),
    ('Chat', _ChatShowcase()),
    ('Glass', _GlassShowcase()),
    ('Home', _HomeShowcase()),
    ('Voice orb', _VoiceOrbShowcase()),
    ('Type', _TypeShowcase()),
    ('Palette', _PaletteShowcase()),
    ('Ramp', _RampShowcase()),
    ('Buttons', _ButtonShowcase()),
    ('Chips and status', _ChipShowcase()),
    ('Surfaces', _SurfaceShowcase()),
    ('Fields', _FieldShowcase()),
    ('Gauges', _GaugeShowcase()),
    ('Loading', _SkeletonShowcase()),
    ('Empty state', _EmptyShowcase()),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return IrisScaffold(
      body: ReadableColumn(
        // Wide windows get a measured column rather than full-bleed rows: a
        // swatch grid 1200pt wide has the same problem as a 1200pt line of text.
        maxWidth: 720,
        child: IrisScrollView(
          slivers: [
            const SliverToBoxAdapter(child: _GalleryHeader()),
            const SliverToBoxAdapter(child: _SkinPicker()),
            SliverList.builder(
              itemCount: _sections.length,
              itemBuilder: (context, index) {
                final (title, child) = _sections[index];
                return _Section(title, child: child);
              },
            ),
            const SliverToBoxAdapter(child: SizedBox(height: IrisSpace.huge)),
          ],
        ),
      ),
    );
  }
}

class _GalleryHeader extends ConsumerWidget {
  const _GalleryHeader();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.iris;
    final preference = ref.watch(themeControllerProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        IrisSpace.lg,
        IrisSpace.xl,
        IrisSpace.lg,
        IrisSpace.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const IrisOrb(state: AgentState.streaming),
              const SizedBox(width: IrisSpace.md),
              Expanded(
                child: Text('Iris', style: theme.typography.displayLarge),
              ),
              _ModeToggle(mode: preference.mode),
            ],
          ),
          const SizedBox(height: IrisSpace.xs),
          Text(
            'Design system. ${theme.skin.label}, '
            '${theme.isDark ? 'dark' : 'light'}.',
            style: theme.typography.body.copyWith(
              color: theme.palette.inkMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _ModeToggle extends ConsumerWidget {
  const _ModeToggle({required this.mode});

  final BrightnessMode mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) => IrisChip(
    mode.label,
    onTap: () => ref.read(themeControllerProvider.notifier).cycleMode(),
  );
}

class _SkinPicker extends ConsumerWidget {
  const _SkinPicker();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(themeControllerProvider).skin;
    // The swatch is 42 (circle and gap) plus one line of label, which grows
    // with the person's text size.
    final label = MediaQuery.textScalerOf(context).scale(12 * 1.2);
    return SizedBox(
      height: label + 44 > 64 ? label + 44 : 64,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: IrisSpace.lg),
        itemCount: IrisSkin.values.length,
        separatorBuilder: (_, _) => const SizedBox(width: IrisSpace.sm),
        itemBuilder: (context, index) {
          final skin = IrisSkin.values[index];
          return _SkinSwatch(
            skin: skin,
            selected: skin == selected,
            onTap: () =>
                ref.read(themeControllerProvider.notifier).setSkin(skin),
          );
        },
      ),
    );
  }
}

/// A skin swatch that previews the skin it selects rather than the current one,
/// so the picker shows what you are choosing between.
class _SkinSwatch extends StatelessWidget {
  const _SkinSwatch({
    required this.skin,
    required this.selected,
    required this.onTap,
  });

  final IrisSkin skin;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final current = context.iris;
    final preview = skin.palette(isDark: current.isDark);
    return IrisPressable(
      onTap: onTap,
      semanticLabel: skin.label,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: preview.canvas,
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? current.palette.ink : current.palette.line,
                width: selected ? IrisStroke.thick : IrisStroke.thin,
              ),
            ),
            child: Center(
              child: Container(
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                  color: preview.accent,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
          const SizedBox(height: IrisSpace.xs),
          IrisLabel(
            skin.label,
            small: true,
            color: selected ? current.palette.ink : current.palette.inkFaint,
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title, {required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final window = context.window;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        window.gutter,
        // Sections tighten up in landscape and when the keyboard is open,
        // where vertical room is the scarce resource.
        window.isCramped ? IrisSpace.lg : IrisSpace.xl,
        window.gutter,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IrisLabel(title),
          const SizedBox(height: IrisSpace.sm),
          const IrisDivider(),
          const SizedBox(height: IrisSpace.lg),
          child,
        ],
      ),
    );
  }
}

class _OrbShowcase extends StatelessWidget {
  const _OrbShowcase();

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      // One large orb to judge the mark at the size the hero uses.
      const IrisOrb(state: AgentState.idle, size: 84),
      const SizedBox(height: IrisSpace.lg),
      Wrap(
        spacing: IrisSpace.xl,
        runSpacing: IrisSpace.lg,
        children: [
          for (final state in AgentState.values)
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                IrisOrb(state: state, size: 40),
                const SizedBox(height: IrisSpace.sm),
                IrisLabel(state.label, small: true),
                const SizedBox(height: IrisSpace.xs),
                IrisOrb(state: state, size: 20),
              ],
            ),
        ],
      ),
    ],
  );
}

/// The transcript's thinking bubble: both modes, with the pill and bare (as on
/// a running tool card).
class _BubbleShowcase extends StatelessWidget {
  const _BubbleShowcase();

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: IrisSpace.xl,
    runSpacing: IrisSpace.lg,
    children: [
      for (final mode in ThinkingBubbleMode.values)
        for (final bare in [false, true])
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 30,
                child: Center(
                  child: IrisThinkingBubble(
                    mode: mode,
                    bare: bare,
                    animateIn: false,
                  ),
                ),
              ),
              const SizedBox(height: IrisSpace.sm),
              IrisLabel(
                '${mode == ThinkingBubbleMode.wave ? 'Thinking' : 'Tool'}'
                '${bare ? ', bare' : ''}',
                small: true,
              ),
            ],
          ),
    ],
  );
}

/// The chat in its states: your messages, a steer, a reply with code, tool
/// cards and the composer empty, typed and running.
class _ChatShowcase extends StatefulWidget {
  const _ChatShowcase();

  @override
  State<_ChatShowcase> createState() => _ChatShowcaseState();
}

class _ChatShowcaseState extends State<_ChatShowcase> {
  final _empty = TextEditingController();
  final _typed = TextEditingController(text: 'Check the build before lunch');

  @override
  void dispose() {
    _empty.dispose();
    _typed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const IrisLabel('Your message', small: true),
        const SizedBox(height: IrisSpace.sm),
        const TranscriptEntry(UserTurn(id: 'g1', text: 'Summarise the deploy log.')),
        const SizedBox(height: IrisSpace.lg),
        const IrisLabel('A steer', small: true),
        const SizedBox(height: IrisSpace.sm),
        const TranscriptEntry(UserTurn(
          id: 'g2',
          text: 'Keep it to the failures.',
          steered: true,
          steerStep: 3,
        )),
        const SizedBox(height: IrisSpace.lg),
        const IrisLabel('A reply with code', small: true),
        const SizedBox(height: IrisSpace.sm),
        const TranscriptEntry(AssistantTurn(
          id: 'g3',
          text: 'Two steps failed:\n\n1. The migration timed out.\n2. The cache was cold.\n\n'
              '```yaml\nretries: 3\n```',
        )),
        const SizedBox(height: IrisSpace.lg),
        const IrisLabel('Tool cards: running, done, failed', small: true),
        const SizedBox(height: IrisSpace.sm),
        const TranscriptEntry(ToolCall(
          id: 'g4',
          name: 'terminal',
          arguments: '{"command": "tail deploy.log"}',
          status: ToolStatus.running,
        )),
        const SizedBox(height: IrisSpace.sm),
        const TranscriptEntry(ToolCall(
          id: 'g5',
          name: 'read_file',
          arguments: '{"path": "deploy.log"}',
          output: 'ok',
        )),
        const SizedBox(height: IrisSpace.sm),
        const TranscriptEntry(ToolCall(
          id: 'g6',
          name: 'git_push',
          arguments: '{"remote": "origin"}',
          status: ToolStatus.failed,
        )),
        const SizedBox(height: IrisSpace.lg),
        const IrisLabel('The composer: empty, typed, running', small: true),
        const SizedBox(height: IrisSpace.sm),
        Composer(controller: _empty, running: false, onSend: () {}, onStop: () {}),
        const SizedBox(height: IrisSpace.sm),
        Composer(controller: _typed, running: false, onSend: () {}, onStop: () {}),
        const SizedBox(height: IrisSpace.sm),
        Composer(controller: _empty, running: true, onSend: () {}, onStop: () {}),
      ],
    );
  }
}

/// O1: the voice orb in every mode, at the size a call opens on, and at the
/// composer's size.
class _VoiceOrbShowcase extends StatelessWidget {
  const _VoiceOrbShowcase();

  static String _name(VoiceOrbMode mode) => switch (mode) {
    VoiceOrbMode.needs => 'Needs you',
    _ => '${mode.name[0].toUpperCase()}${mode.name.substring(1)}',
  };

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: IrisSpace.xl,
    runSpacing: IrisSpace.lg,
    children: [
      for (final mode in VoiceOrbMode.values)
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            IrisVoiceOrb(mode: mode, size: 96),
            const SizedBox(height: IrisSpace.sm),
            IrisLabel(_name(mode), small: true),
            const SizedBox(height: IrisSpace.xs),
            IrisVoiceOrb(mode: mode, size: 46),
          ],
        ),
    ],
  );
}

class _TypeShowcase extends StatelessWidget {
  const _TypeShowcase();

  @override
  Widget build(BuildContext context) {
    final type = context.type;
    final palette = context.palette;
    // Sample text chosen to exercise the thing each style is actually for:
    // prose reads as prose, mono reads as machine output.
    const samples = {
      'displayLarge': 'Watching from here',
      'display': 'Nothing running',
      'title': 'Streaming parser',
      'heading': 'Session settings',
      'bodyLarge': 'The agent is reading your workspace.',
      'body':
          'I looked through the SSE parser and found the frame boundary bug. '
          'It only shows up when a heartbeat lands mid-frame.',
      'caption': 'Updated 4 minutes ago',
      'label': 'Tool call',
      'labelSmall': 'Pending',
      'code': 'grep -rn stream_end api/streaming.py',
      'codeSmall': '0 */6 * * *',
      'numeric': '14,208 tokens · \$0.0412',
      'serif': 'Good evening.',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final entry in type.all.entries) ...[
          IrisLabel(entry.key, small: true, color: palette.inkFaint),
          const SizedBox(height: IrisSpace.xxs),
          Text(
            entry.key.startsWith('label')
                ? samples[entry.key]!.toUpperCase()
                : samples[entry.key]!,
            style: entry.value,
          ),
          const SizedBox(height: IrisSpace.lg),
        ],
      ],
    );
  }
}

class _PaletteShowcase extends StatelessWidget {
  const _PaletteShowcase();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // Short labels: the swatch is 62pt wide and the long role names were
    // breaking mid-word into "LINESTRO / NG".
    final roles = <String, Color>{
      'canvas': p.canvas,
      'surface': p.surface,
      'raised': p.surfaceRaised,
      'sunken': p.surfaceSunken,
      'ink': p.ink,
      'muted': p.inkMuted,
      'faint': p.inkFaint,
      'line': p.line,
      'line+': p.lineStrong,
      'accent': p.accent,
      'accent-': p.accentQuiet,
      'danger': p.danger,
    };
    return Wrap(
      spacing: IrisSpace.sm,
      runSpacing: IrisSpace.sm,
      children: [
        for (final entry in roles.entries)
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 62,
                height: 40,
                decoration: BoxDecoration(
                  color: entry.value,
                  borderRadius: const BorderRadius.all(IrisRadius.xs),
                  border: Border.all(color: p.line, width: IrisStroke.hairline),
                ),
              ),
              const SizedBox(height: IrisSpace.xxs),
              SizedBox(
                width: 62,
                child: IrisLabel(entry.key, small: true, color: p.inkFaint),
              ),
            ],
          ),
      ],
    );
  }
}

/// Proves the ramp steps evenly in whatever hue the skin uses.
class _RampShowcase extends StatelessWidget {
  const _RampShowcase();

  @override
  Widget build(BuildContext context) {
    final theme = context.iris;
    final ramp = ColorRamp.fromHue(
      theme.skin.accentHue,
      chroma: theme.skin.chroma,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: const BorderRadius.all(IrisRadius.sm),
          child: SizedBox(
            height: 44,
            child: Row(
              // Stretch, not the default centre: a ColoredBox with no child
              // has no intrinsic height and would collapse to nothing.
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final stop in ColorRamp.stops)
                  Expanded(child: ColoredBox(color: ramp.color(stop))),
              ],
            ),
          ),
        ),
        const SizedBox(height: IrisSpace.sm),
        Row(
          children: [
            for (final stop in ColorRamp.stops)
              Expanded(
                child: Center(
                  child: IrisLabel(
                    '$stop',
                    small: true,
                    color: theme.palette.inkFaint,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _HomeShowcase extends StatelessWidget {
  const _HomeShowcase();

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ConversationRow(title: 'Resting chat', subtitle: 'Replied 2h ago'),
        SizedBox(height: IrisSpace.md),
        ConversationRow(
          title: 'Running chat',
          subtitle: 'Started 5 min ago',
          live: LiveStatus(
            runtimeId: 'gallery-run',
            storedId: 'gallery-1',
            status: 'working',
          ),
        ),
        SizedBox(height: IrisSpace.md),
        ConversationRow(
          title: 'Held chat',
          subtitle: 'Under its action sheet',
          lifted: true,
        ),
      ],
    );
  }
}

class _GlassShowcase extends StatelessWidget {
  const _GlassShowcase();

  @override
  Widget build(BuildContext context) {
    final theme = context.iris;
    final body = theme.typography.body;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: IrisGlassBox(
                padding: const EdgeInsets.all(IrisSpace.md),
                child: Text('Glass, no blur', style: body),
              ),
            ),
            const SizedBox(width: IrisSpace.sm),
            Expanded(
              child: IrisGlassBox(
                frosted: true,
                padding: const EdgeInsets.all(IrisSpace.md),
                child: Text('Frosted, over content', style: body),
              ),
            ),
          ],
        ),
        const SizedBox(height: IrisSpace.md),
        IrisCard(child: Text('Resting card', style: body)),
        const SizedBox(height: IrisSpace.md),
        IrisCard(
          live: AgentState.working,
          child: Text('Running card, lit edge', style: body),
        ),
        const SizedBox(height: IrisSpace.md),
        IrisCard(
          live: AgentState.waiting,
          child: Text('Needs you', style: body),
        ),
        const SizedBox(height: IrisSpace.lg),
        IrisSettingsGroup(
          children: [
            IrisSettingsRow(
              label: 'Haptics',
              trailing: IrisSwitch(
                value: true,
                onChanged: (_) {},
                semanticLabel: 'Haptics',
              ),
            ),
            IrisSettingsRow(label: 'Model', value: 'Opus', onTap: () {}),
          ],
        ),
        const SizedBox(height: IrisSpace.lg),
        IrisSegmented<String>(
          values: const ['Light', 'Dark', 'System'],
          selected: 'Dark',
          labelOf: (value) => value,
          onChanged: (_) {},
        ),
        const SizedBox(height: IrisSpace.lg),
        Wrap(
          spacing: IrisSpace.sm,
          runSpacing: IrisSpace.sm,
          children: [
            IrisButton(
              label: 'Send',
              tone: IrisButtonTone.primary,
              onPressed: () {},
            ),
            IrisButton(
              label: 'Cancel',
              onPressed: () {},
            ),
          ],
        ),
        const SizedBox(height: IrisSpace.lg),
        IrisSettingsGroup(
          children: [
            IrisSettingsRow(
              label: 'Open a sample page',
              sub: 'Slides in; an edge swipe takes it back',
              onTap: () => Navigator.of(context).push(
                IrisPageRoute<void>(
                  builder: (_) => IrisPage(
                    title: 'Sample page',
                    lede: 'A page pushed from the gallery.',
                    children: [
                      IrisSettingsGroup(
                        children: [
                          IrisSettingsRow(label: 'Row', value: 'Value'),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ButtonShowcase extends StatelessWidget {
  const _ButtonShowcase();

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        spacing: IrisSpace.sm,
        runSpacing: IrisSpace.sm,
        children: [
          for (final tone in IrisButtonTone.values)
            IrisButton(label: tone.name, tone: tone, onPressed: () {}),
        ],
      ),
      const SizedBox(height: IrisSpace.md),
      Wrap(
        spacing: IrisSpace.sm,
        runSpacing: IrisSpace.sm,
        children: const [
          IrisButton(label: 'Disabled'),
          IrisButton(label: 'Working', busy: true),
        ],
      ),
      const SizedBox(height: IrisSpace.md),
      IrisButton(
        label: 'Send to agent',
        tone: IrisButtonTone.primary,
        expand: true,
        onPressed: () {},
      ),
    ],
  );
}

class _ChipShowcase extends StatelessWidget {
  const _ChipShowcase();

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Wrap(
      spacing: IrisSpace.sm,
      runSpacing: IrisSpace.sm,
      children: [
        for (final state in AgentState.values)
          IrisChip.state(state.name, state, palette),
        const IrisChip('terminal'),
        const IrisChip('claude-opus-5'),
      ],
    );
  }
}

class _SurfaceShowcase extends StatelessWidget {
  const _SurfaceShowcase();

  @override
  Widget build(BuildContext context) {
    final theme = context.iris;
    return Column(
      children: [
        for (final plane in IrisPlane.values) ...[
          IrisCard(
            plane: plane,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      IrisLabel(plane.name),
                      const SizedBox(height: IrisSpace.xs),
                      Text(switch (plane) {
                        IrisPlane.ground => 'The conversation itself.',
                        IrisPlane.raised => 'A tool call, grouped output.',
                        IrisPlane.overlay => 'A sheet you can dismiss.',
                      }, style: theme.typography.body),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: IrisSpace.md),
        ],
        IrisCard(
          accent: theme.palette.colorFor(AgentState.failed),
          child: Row(
            children: [
              IrisOrb(state: AgentState.failed, size: IrisSize.orbSmall),
              const SizedBox(width: IrisSpace.sm),
              Expanded(
                child: Text(
                  'grep exited 2: no such file or directory',
                  style: theme.typography.code,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FieldShowcase extends StatelessWidget {
  const _FieldShowcase();

  @override
  Widget build(BuildContext context) => const Column(
    children: [
      IrisField(
        label: 'Server address',
        hint: 'https://hermes.local:8787',
        mono: true,
      ),
      SizedBox(height: IrisSpace.md),
      IrisField(
        label: 'Password',
        hint: 'Required by this server',
        obscure: true,
      ),
      SizedBox(height: IrisSpace.md),
      IrisField(
        label: 'Schedule',
        hint: '0 */6 * * *',
        mono: true,
        errorText: 'That is five fields; cron needs five or six.',
      ),
      SizedBox(height: IrisSpace.md),
      IrisField(hint: 'Ask the agent to do something…', maxLines: 4),
    ],
  );
}

class _GaugeShowcase extends StatelessWidget {
  const _GaugeShowcase();

  @override
  Widget build(BuildContext context) => const Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      IrisGauge(value: 0.18, label: 'context'),
      SizedBox(height: IrisSpace.md),
      IrisGauge(value: 0.62, label: 'context'),
      SizedBox(height: IrisSpace.md),
      IrisGauge(value: 0.83, label: 'context'),
      SizedBox(height: IrisSpace.md),
      IrisGauge(value: 0.97, label: 'context'),
    ],
  );
}

class _SkeletonShowcase extends StatelessWidget {
  const _SkeletonShowcase();

  @override
  Widget build(BuildContext context) => const Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      IrisSkeleton(width: 180, height: 16),
      SizedBox(height: IrisSpace.sm),
      IrisSkeleton(height: 12),
      SizedBox(height: IrisSpace.sm),
      IrisSkeleton(width: 240, height: 12),
    ],
  );
}

class _EmptyShowcase extends StatelessWidget {
  const _EmptyShowcase();

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 280,
    child: IrisEmptyState(
      icon: const IrisOrb(state: AgentState.idle, size: 44),
      title: 'No conversations yet',
      message: 'Your agent is connected and waiting. Ask it something.',
      action: IrisButton(
        label: 'Start a conversation',
        tone: IrisButtonTone.primary,
        onPressed: () {},
      ),
    ),
  );
}
