/// The three screens a person lives in, rendered at phone size in both
/// brightnesses of the default skin.
///
/// Like the gallery goldens, these are reviewed by eye. Run with
/// `--update-goldens`, then open every PNG and check it against the design.
/// Motion is off and the clock is fixed, so the same code renders the same
/// image on any day and at any hour.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/app/automation_providers.dart';
import 'package:iris/app/device_state.dart';
import 'package:iris/app/plugin_providers.dart';
import 'package:iris/app/providers.dart';
import 'package:iris/app/push_providers.dart';
import 'package:iris/app/theme_controller.dart';
import 'package:iris/app/usage.dart';
import 'package:iris/core/json.dart';
import 'package:iris/core/result.dart';
import 'package:iris/data/automation/kanban_models.dart';
import 'package:iris/data/chat/chat_backend.dart';
import 'package:iris/data/chat/chat_event.dart';
import 'package:iris/data/chat/chat_models.dart';
import 'package:iris/data/chat/connection_models.dart';
import 'package:iris/data/net/capabilities.dart';
import 'package:iris/data/net/server_config.dart';
import 'package:iris/data/plugin/plugin_installer.dart';
import 'package:iris/data/plugin/plugin_release.dart';
import 'package:iris/data/rpc/dashboard_session.dart';
import 'package:iris/data/usage/usage_models.dart';
import 'package:iris/design/theme/iris_theme.dart';
import 'package:iris/design/tokens/palette.dart';
import 'package:iris/features/chat/archived_screen.dart';
import 'package:iris/features/chat/chat_screen.dart';
import 'package:iris/features/chat/connection_card.dart';
import 'package:iris/features/chat/conversation_list_screen.dart';
import 'package:iris/features/chat/conversation_search.dart';
import 'package:iris/features/plugin/plugin_onboarding_screen.dart';
import 'package:iris/features/profiles/profiles_screen.dart';
import 'package:iris/features/settings/notifications_settings_screen.dart';
import 'package:iris/features/settings/plugin_settings_section.dart';
import 'package:iris/features/settings/settings_screen.dart';
import 'package:iris/features/settings/usage_settings_screen.dart';

import '../support/fake_automation.dart';
import '../support/fake_chat_backend.dart';
import '../support/fonts.dart';
import '../support/harness.dart';

/// A phone's logical size. The goldens are captured at this size and no other.
const _phone = Size(390, 844);

/// Notifications switched on, so the three events show.
class _PushOn extends PushEnabled {
  @override
  bool build() => true;
}

/// An install in a fixed state, so the onboarding screen can be drawn mid-install or after a failure.
class _InstallIn extends PluginInstall {
  _InstallIn(this._state);
  final PluginInstallState _state;

  @override
  PluginInstallState build() => _state;
}

const _pinned = PluginRelease(
  version: '0.4.0',
  tag: 'hermes-iris-v0.4.0',
  sha: '0123456789abcdef0123456789abcdef01234567',
  repo: 'shreyas-kamat/iris',
  subdir: 'server/hermes-iris',
);

/// A fixed "now": an evening, so the greeting is deterministic and the
/// relative times below have a stable reference.
final _now = DateTime(2026, 10, 14, 20, 40);

/// Pins the skin and brightness, so the screens render the same way no matter
/// what the device is set to.
class _FixedTheme extends ThemeController {
  _FixedTheme(this._value);
  final ThemePreference _value;

  @override
  ThemePreference build() => _value;
}

/// Frames a screen as the app frames it: the Iris theme above the navigator,
/// the phone's size, and reduced motion so nothing is caught mid-animation.
Widget _framed(
  Widget screen, {
  required bool isDark,
  required List<Override> overrides,
}) {
  final theme = IrisThemeData(skin: IrisSkin.aperture, isDark: isDark);
  return ProviderScope(
    overrides: [
      themeControllerProvider.overrideWith(
        () => _FixedTheme(
          ThemePreference(
            mode: isDark ? BrightnessMode.dark : BrightnessMode.light,
          ),
        ),
      ),
      clockProvider.overrideWithValue(() => _now),
      ...overrides,
    ],
    child: MediaQuery(
      data: const MediaQueryData(size: _phone, disableAnimations: true),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme.materialTheme,
        builder: (context, navigator) => IrisTheme(
          data: theme,
          child: Material(type: MaterialType.transparency, child: navigator),
        ),
        home: screen,
      ),
    ),
  );
}

/// The server, the live link and the profiles every screen reads.
List<Override> _sharedOverrides(
  FakeChatBackend backend, {
  List<AgentProfile>? profiles,
}) => [
  activeServerProvider.overrideWithValue(
    const ServerConfig(
      id: 's',
      baseUrl: 'https://hermes.example.com',
      label: 'Hermes Ops',
    ),
  ),
  activeLinkProvider.overrideWith(
    (ref) => Stream.value(const LinkState(LinkPhase.live)),
  ),
  activeChatProvider.overrideWith((ref) async => backend),
  profilesProvider.overrideWith(
    (ref) async =>
        profiles ??
        const [
          AgentProfile(name: 'default', isDefault: true, model: 'opus-4.5'),
          AgentProfile(name: 'ananta', model: 'gpt-6-luna'),
        ],
  ),
];

/// Five recent conversations out of seven, so "Show more" shows as it does
/// once a person has more history than the first page.
final _conversations = [
  ConversationSummary(
    id: '1',
    title: 'Investigate worker heartbeat gaps',
    startedAt: _now.subtract(const Duration(minutes: 12)),
    messageCount: 14,
    source: 'desktop',
  ),
  ConversationSummary(
    id: '2',
    title: 'Refactor billing to usage-based pricing',
    startedAt: _now.subtract(const Duration(hours: 2)),
    messageCount: 31,
    source: 'telegram',
  ),
  ConversationSummary(
    id: '3',
    title: 'Nightly backup to cold storage',
    startedAt: _now.subtract(const Duration(hours: 5)),
    messageCount: 6,
    source: 'cron',
  ),
  ConversationSummary(
    id: '4',
    title: 'Design review: onboarding flow',
    startedAt: _now.subtract(const Duration(days: 1)),
    messageCount: 22,
    source: 'desktop',
  ),
  ConversationSummary(
    id: '5',
    title: 'Add passkey support to auth service',
    startedAt: _now.subtract(const Duration(days: 2)),
    messageCount: 9,
    source: 'desktop',
  ),
];

/// A finished exchange with everything a transcript can show: a question, a
/// tool the agent ran, and a reply with reasoning and a fenced code block.
final _exchange = <TranscriptItem>[
  const UserTurn(
    id: 'u1',
    text: 'Why did the worker heartbeat miss three checks overnight?',
  ),
  const ToolCall(
    id: 't1',
    name: 'read_logs',
    arguments: 'worker-*.log --since 01:00 --until 05:00',
    output: '3 gaps · 1.4s',
  ),
  const AssistantTurn(
    id: 'a1',
    reasoning:
        'Pull heartbeat logs between 01:00 and 05:00, then line the gaps up '
        'against deploys, cron runs and node restarts.',
    text:
        'The gaps line up with the 02:00 backup job. It saturates the disk on '
        'node-3, the worker blocks on fsync, and the heartbeat misses its 30s '
        'window.\n\n'
        'The fix is to give the heartbeat its own writer:\n\n'
        '```yaml\n'
        'heartbeat:\n'
        '  interval: 30s\n'
        '  writer: async\n'
        '  grace: 2\n'
        '```',
  ),
];

/// The sampler's forecast for Anthropic's week, for the run-out line.
final _usageReport = UsageReport(
  sampledAt: _now,
  providers: [
    ReportedProvider(
      slug: 'anthropic',
      name: 'Anthropic',
      windows: [
        ReportedWindow(
          label: 'Current week',
          usedPercent: 87,
          forecastActive: true,
          resetsAt: _now.add(const Duration(days: 2, hours: 21)),
          runsOutAt: _now.add(const Duration(hours: 6, minutes: 10)),
        ),
      ],
    ),
  ],
);

final _usageRows = [
  UsageRow(
    slug: 'openai-codex',
    name: 'OpenAI Codex',
    usage: ProviderUsage(
      windows: [
        UsageWindow(
          label: 'Session',
          usedPercent: 73,
          resetsAt: _now.add(const Duration(hours: 2, minutes: 36)),
        ),
        UsageWindow(
          label: 'Weekly',
          usedPercent: 48,
          resetsAt: _now.add(const Duration(days: 5, hours: 20)),
        ),
      ],
    ),
  ),
  UsageRow(
    slug: 'anthropic',
    name: 'Anthropic',
    usage: ProviderUsage(
      windows: [
        UsageWindow(
          label: 'Current week',
          usedPercent: 87,
          resetsAt: _now.add(const Duration(days: 2, hours: 21)),
        ),
      ],
    ),
  ),
];

const _reportingUsage = ProviderUsage(
  windows: [UsageWindow(label: 'S', usedPercent: 1)],
);

const _reportingOptions = ModelOptions(
  provider: 'openai-codex',
  providers: [
    ModelProvider(
      slug: 'openai-codex',
      name: 'OpenAI Codex',
      models: ['m'],
      usage: _reportingUsage,
    ),
    ModelProvider(
      slug: 'anthropic',
      name: 'Anthropic',
      models: ['m'],
      usage: _reportingUsage,
    ),
  ],
);

/// Two chats pinned, so the Pinned section shows above Recent.
class _TwoPinned extends Pins {
  @override
  List<String> build() => const ['1', '2'];
}

class _ThreeProviders extends UsageSelection {
  @override
  List<String> build() => const [
    usageFollowsProfile,
    'anthropic',
    'openai-codex',
  ];
}

void main() {
  setUpAll(loadIrisFonts);

  /// Pumps a frame, then lets the async providers resolve. Pumps rather than
  /// settles, so a loading indicator cannot hold the test open.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> capture(
    WidgetTester tester, {
    required Widget screen,
    required bool isDark,
    required List<Override> overrides,
    required String name,
    Future<void> Function()? after,
  }) async {
    await tester.binding.setSurfaceSize(_phone);
    tester.view
      ..physicalSize = _phone
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _framed(screen, isDark: isDark, overrides: overrides),
    );
    await settle(tester);
    await after?.call();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile(
        'goldens/screen_${name}_${isDark ? 'dark' : 'light'}.png',
      ),
    );
  }

  for (final isDark in [true, false]) {
    final mode = isDark ? 'dark' : 'light';

    testWidgets('home with five conversations, $mode', (tester) async {
      final backend = FakeChatBackend()
        ..conversationsResult = Ok(_conversations)
        ..historyResult = const Ok([]);
      addTearDown(backend.close);
      await capture(
        tester,
        screen: const ConversationListScreen(),
        isDark: isDark,
        overrides: [
          ..._sharedOverrides(backend),
          conversationsProvider.overrideWith(
            (ref) async => ConversationPage(items: _conversations, total: 7),
          ),
        ],
        name: 'home',
      );
    });

    testWidgets('home scrolled, the hero folded into the bar, $mode', (
      tester,
    ) async {
      // Enough rows that the hero can scroll all the way under the bar.
      final rows = [
        for (final round in [1, 2])
          for (final row in _conversations)
            ConversationSummary(
              id: '${row.id}-$round',
              title: row.title,
              startedAt: row.startedAt,
              messageCount: row.messageCount,
              source: row.source,
            ),
      ];
      final backend = FakeChatBackend()..conversationsResult = Ok(rows);
      addTearDown(backend.close);
      await capture(
        tester,
        screen: const ConversationListScreen(),
        isDark: isDark,
        overrides: [
          ..._sharedOverrides(backend),
          providerUsageProvider.overrideWithValue(AsyncData(_usageRows)),
          conversationsProvider.overrideWith(
            (ref) async => ConversationPage(items: rows, total: rows.length),
          ),
        ],
        name: 'home_compact',
        after: () async {
          await tester.drag(
            find.byType(Scrollable).first,
            const Offset(0, -400),
          );
          await tester.pumpAndSettle();
        },
      );
    });

    testWidgets('chat with a reply, a tool and code, $mode', (tester) async {
      final backend = FakeChatBackend()..historyResult = Ok(_exchange);
      addTearDown(backend.close);
      await capture(
        tester,
        screen: ChatScreen(
          backend: backend,
          conversationId: 'stored-1',
          title: 'Investigate worker heartbeat gaps',
        ),
        isDark: isDark,
        overrides: _sharedOverrides(backend),
        name: 'chat',
      );
    });

    testWidgets('a new chat in its empty state, $mode', (tester) async {
      final backend = FakeChatBackend()..historyResult = const Ok([]);
      addTearDown(backend.close);
      await capture(
        tester,
        screen: ChatScreen(backend: backend),
        isDark: isDark,
        overrides: _sharedOverrides(backend),
        name: 'chat_empty',
      );
    });

    testWidgets('settings, $mode', (tester) async {
      final backend = FakeChatBackend();
      addTearDown(backend.close);
      await capture(
        tester,
        screen: const SettingsScreen(),
        isDark: isDark,
        overrides: [
          ..._sharedOverrides(backend),
          conversationsProvider.overrideWith(
            (ref) async => const ConversationPage(items: [], total: 0),
          ),
        ],
        name: 'settings',
      );
    });

    testWidgets('home with the search open, $mode', (
      tester,
    ) async {
      final backend = FakeChatBackend()
        ..conversationsResult = Ok(_conversations)
        ..searchResult = const Ok([
          SearchHit(
            storedId: 'h1',
            title: 'Investigate worker heartbeat gaps',
            snippet: [
              SnippetRun('the '),
              SnippetRun('heartbeat', matched: true),
              SnippetRun(' misses its 30s window'),
            ],
          ),
          SearchHit(
            storedId: 'h2',
            title: 'Nightly backup to cold storage',
            snippet: [
              SnippetRun('disk saturates during the '),
              SnippetRun('heartbeat', matched: true),
              SnippetRun(' write'),
            ],
          ),
        ]);
      addTearDown(backend.close);
      await capture(
        tester,
        screen: const ConversationListScreen(),
        isDark: isDark,
        overrides: [
          ..._sharedOverrides(backend),
          providerUsageProvider.overrideWithValue(AsyncData(_usageRows)),
          usageReportProvider.overrideWith((ref) async => _usageReport),
          conversationsProvider.overrideWith(
            (ref) async => ConversationPage(items: _conversations, total: 7),
          ),
        ],
        name: 'home_search',
        after: () async {
          await openSearch(tester);
          await tester.enterText(
            find.descendant(
              of: find.byType(SearchField),
              matching: find.byType(EditableText),
            ),
            'heartbeat',
          );
          await tester.pump(const Duration(milliseconds: 300));
          await tester.pumpAndSettle();
        },
      );
    });

    testWidgets('chat with context and a password prompt, $mode', (
      tester,
    ) async {
      final backend = FakeChatBackend()
        ..historyResult = Ok(_exchange)
        ..resumeResult = const Ok(
          ResumedConversation(
            runtimeId: 'run-1',
            model: 'gpt-6.1-sol',
            context: ContextUsage(percent: 64, used: 174080, max: 272000),
          ),
        );
      addTearDown(backend.close);
      await capture(
        tester,
        screen: ChatScreen(
          backend: backend,
          conversationId: 'stored-1',
          title: 'Investigate worker heartbeat gaps',
        ),
        isDark: isDark,
        overrides: _sharedOverrides(backend),
        name: 'chat_prompt',
        after: () async {
          backend.emit(
            InputAsked(
              const InputRequest(
                requestId: 'srq-1',
                sessionId: 'run-1',
                kind: InputKind.sudo,
                command: 'apt-get install -y jq',
              ),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
        },
      );
    });

    testWidgets('chat with a failed turn, $mode', (tester) async {
      final backend = FakeChatBackend()..historyResult = Ok(_exchange);
      addTearDown(backend.close);
      await capture(
        tester,
        screen: ChatScreen(
          backend: backend,
          conversationId: 'stored-1',
          title: 'Investigate worker heartbeat gaps',
        ),
        isDark: isDark,
        overrides: _sharedOverrides(backend),
        name: 'chat_failed',
        after: () async {
          backend.emit(const TurnFailed('run-1', 'Gateway timed out'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
        },
      );
    });

    testWidgets('archived, $mode', (tester) async {
      final backend = FakeChatBackend()
        ..archivedResult = Ok([
          ConversationSummary(
            id: 'z1',
            title: 'Old migration notes',
            startedAt: _now.subtract(const Duration(days: 30)),
            messageCount: 40,
          ),
          ConversationSummary(
            id: 'z2',
            title: 'Holiday planning',
            startedAt: _now.subtract(const Duration(days: 45)),
            messageCount: 12,
          ),
          ConversationSummary(
            id: 'z3',
            title: 'Prototype: voice mode',
            startedAt: _now.subtract(const Duration(days: 60)),
            messageCount: 8,
          ),
        ]);
      addTearDown(backend.close);
      await capture(
        tester,
        screen: ArchivedScreen(backend: backend),
        isDark: isDark,
        overrides: _sharedOverrides(backend),
        name: 'archived',
      );
    });

    testWidgets('usage settings, $mode', (tester) async {
      final backend = FakeChatBackend();
      addTearDown(backend.close);
      await capture(
        tester,
        screen: const UsageSettingsScreen(),
        isDark: isDark,
        overrides: [
          ..._sharedOverrides(backend),
          usageOptionsProvider.overrideWith((ref) async => _reportingOptions),
          usageSelectionProvider.overrideWith(_ThreeProviders.new),
        ],
        name: 'usage_settings',
      );
    });

    testWidgets('notifications settings, $mode', (tester) async {
      final backend = FakeChatBackend();
      addTearDown(backend.close);
      await capture(
        tester,
        screen: const NotificationsSettingsScreen(),
        isDark: isDark,
        overrides: [
          ..._sharedOverrides(backend),
          pushEnabledProvider.overrideWith(_PushOn.new),
        ],
        name: 'notifications_settings',
      );
    });

    for (final (name, status) in [
      ('plugin_settings', const PluginAbsent()),
      (
        'plugin_settings_update',
        const PluginInstalled('0.3.0', updateTo: '0.4.0'),
      ),
    ]) {
      testWidgets('$name, $mode', (tester) async {
        final backend = FakeChatBackend();
        addTearDown(backend.close);
        await capture(
          tester,
          screen: Scaffold(
            body: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: const PluginSettingsSection(),
              ),
            ),
          ),
          isDark: isDark,
          overrides: [
            ..._sharedOverrides(backend),
            pluginStatusProvider.overrideWithValue(AsyncData(status)),
          ],
          name: name,
        );
      });
    }

    for (final (name, state) in [
      ('plugin_onboarding', const PluginInstallIdle()),
      ('plugin_onboarding_installing', const PluginInstalling()),
      (
        'plugin_onboarding_failed',
        const PluginInstallFailed(
          PluginInstallResult.failure(
            'Your login cannot install plugins.',
            showCommand: true,
          ),
        ),
      ),
    ]) {
      testWidgets('$name, $mode', (tester) async {
        final backend = FakeChatBackend();
        addTearDown(backend.close);
        await capture(
          tester,
          screen: const PluginOnboardingScreen(),
          isDark: isDark,
          overrides: [
            ..._sharedOverrides(backend),
            pluginReleaseProvider.overrideWithValue(_pinned),
            pluginInstallProvider.overrideWith(() => _InstallIn(state)),
          ],
          name: name,
        );
      });
    }

    testWidgets('home with pinned and running chats, $mode', (tester) async {
      final backend = FakeChatBackend()
        ..conversationsResult = Ok(_conversations);
      addTearDown(backend.close);
      await capture(
        tester,
        screen: const ConversationListScreen(),
        isDark: isDark,
        overrides: [
          ..._sharedOverrides(backend),
          conversationsProvider.overrideWith(
            (ref) async => ConversationPage(items: _conversations, total: 7),
          ),
          pinsProvider.overrideWith(_TwoPinned.new),
          liveChatsProvider.overrideWith(
            (ref) => Stream.value({
              '3': const LiveStatus(
                runtimeId: 'run-3',
                storedId: '3',
                status: 'working',
              ),
            }),
          ),
        ],
        name: 'home_pinned_running',
      );
    });

    final bothTabs = activeCapabilitiesProvider.overrideWith(
      (ref) => Stream.value(
        ServerCapabilities(
          available: const {ServerCapability.cronJobs, ServerCapability.kanban},
          probedAt: DateTime(2026, 10, 14),
        ),
      ),
    );

    testWidgets('home Scheduled tab, $mode', (tester) async {
      final backend = FakeChatBackend()
        ..conversationsResult = Ok(_conversations);
      addTearDown(backend.close);
      await capture(
        tester,
        screen: const ConversationListScreen(),
        isDark: isDark,
        overrides: [
          ..._sharedOverrides(backend),
          bothTabs,
          conversationsProvider.overrideWith(
            (ref) async => ConversationPage(items: _conversations, total: 5),
          ),
          cronJobsProvider.overrideWith(
            (ref) => Stream.value([
              fakeJob(
                'a',
                name: 'Morning inbox digest',
                nextRun: _now.add(const Duration(hours: 9, minutes: 12)),
              ),
              fakeJob(
                'b',
                name: 'Nightly backup to cold storage',
                schedule: '0 2 * * *',
                lastError: 'backup target returned 502',
                lastRun: _now.subtract(const Duration(hours: 2)),
              ),
              fakeJob(
                'c',
                prompt: 'Audit dependencies',
                schedule: '0 9 * * 1',
                display: 'every monday 9am',
                nextRun: _now.add(const Duration(days: 3, hours: 4)),
              ),
              fakeJob(
                'd',
                name: 'Sync Linear',
                schedule: '*/15 * * * *',
                enabled: false,
              ),
            ]),
          ),
        ],
        name: 'scheduled',
        after: () async {
          await tester.tap(find.text('Scheduled'));
          await settle(tester);
        },
      );
    });

    testWidgets('home Tasks tab on Running, $mode', (tester) async {
      final backend = FakeChatBackend()
        ..conversationsResult = Ok(_conversations);
      addTearDown(backend.close);
      await capture(
        tester,
        screen: const ConversationListScreen(),
        isDark: isDark,
        overrides: [
          ..._sharedOverrides(backend),
          bothTabs,
          conversationsProvider.overrideWith(
            (ref) async => ConversationPage(items: _conversations, total: 5),
          ),
          kanbanBoardProvider.overrideWith(
            (ref) => Stream.value(
              KanbanBoard(
                columns: [
                  KanbanColumn(
                    id: 'todo',
                    tasks: [
                      fakeTask('t_27', title: 'Draft Q3 roadmap summary'),
                    ],
                  ),
                  KanbanColumn(
                    id: 'running',
                    tasks: [
                      fakeTask(
                        't_30',
                        title: 'Investigate worker heartbeat gaps overnight',
                        status: 'running',
                        assignee: 'homelab',
                        priority: 2,
                        summary: 'Pulled the heartbeat logs',
                        startedAt: _now.subtract(const Duration(minutes: 4)),
                        progress: const KanbanProgress(2, 5),
                      ),
                      fakeTask(
                        't_28',
                        title: 'Refactor billing to usage-based pricing',
                        status: 'running',
                        startedAt: _now.subtract(const Duration(minutes: 11)),
                      ),
                    ],
                  ),
                  KanbanColumn(
                    id: 'blocked',
                    tasks: [
                      fakeTask(
                        't_31',
                        title: 'Nightly backup failing with 502',
                        status: 'blocked',
                        blockKind: 'needs_input',
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
        name: 'tasks',
        after: () async {
          await tester.tap(find.text('Tasks'));
          await settle(tester);
          await tester.tap(find.text('Running').first);
          await settle(tester);
        },
      );
    });

    testWidgets('chat with the more menu open, $mode', (tester) async {
      final backend = FakeChatBackend()..historyResult = Ok(_exchange);
      addTearDown(backend.close);
      await capture(
        tester,
        screen: ChatScreen(
          backend: backend,
          conversationId: 'stored-1',
          title: 'Investigate worker heartbeat gaps',
          menu: ChatMenuHooks(
            isPinned: () => false,
            onTogglePin: () {},
            onArchive: () async => true,
            onDelete: () async => true,
          ),
        ),
        isDark: isDark,
        overrides: _sharedOverrides(backend),
        name: 'chat_menu',
        after: () async {
          await tester.tap(find.bySemanticsLabel('More'));
          await settle(tester);
        },
      );
    });

    testWidgets('profiles list, $mode', (tester) async {
      final backend = FakeChatBackend();
      addTearDown(backend.close);
      await capture(
        tester,
        screen: const ProfilesScreen(),
        isDark: isDark,
        overrides: _sharedOverrides(
          backend,
          profiles: const [
            AgentProfile(name: 'default', isDefault: true, model: 'opus-4.5'),
            AgentProfile(name: 'research', model: 'gpt-5.2'),
            AgentProfile(name: 'homelab', model: 'sonnet-4.5'),
          ],
        ),
        name: 'profiles',
      );
    });

    testWidgets('chat with the long-press menu on the newest reply, $mode', (
      tester,
    ) async {
      final backend = FakeChatBackend()..historyResult = Ok(_exchange);
      addTearDown(backend.close);
      await capture(
        tester,
        screen: ChatScreen(
          backend: backend,
          conversationId: 'stored-1',
          title: 'Investigate worker heartbeat gaps',
        ),
        isDark: isDark,
        overrides: _sharedOverrides(backend),
        name: 'chat_message_menu',
        after: () async {
          await tester.longPress(find.textContaining('The gaps line up'));
          await tester.pump(const Duration(milliseconds: 400));
        },
      );
    });

    testWidgets('chat with a queue of three while a reply runs, $mode', (
      tester,
    ) async {
      final backend = FakeChatBackend()
        ..historyResult = Ok(_exchange)
        ..busyModeResult = const Ok(BusyMode.queue);
      addTearDown(backend.close);
      await capture(
        tester,
        screen: ChatScreen(
          backend: backend,
          conversationId: 'stored-1',
          title: 'Investigate worker heartbeat gaps',
        ),
        isDark: isDark,
        overrides: _sharedOverrides(backend),
        name: 'chat_queue_tray',
        after: () async {
          backend.emit(const MessageStarted('run-1'));
          await tester.pump(const Duration(milliseconds: 400));
          final semantics = tester.ensureSemantics();
          for (final text in [
            'Also check node-4',
            'Then restart the worker',
            'Tell me when it is done',
          ]) {
            await tester.enterText(find.byType(EditableText), text);
            await tester.pump();
            await tester.tap(
              find.bySemanticsLabel('Queue, sends after the running reply'),
            );
            await tester.pump(const Duration(milliseconds: 400));
          }
          semantics.dispose();
        },
      );
    });

    testWidgets('chat with the unlock prompt for the password manager, $mode', (
      tester,
    ) async {
      final backend = FakeChatBackend()
        ..historyResult = Ok(_exchange)
        ..resumeResult = const Ok(ResumedConversation(runtimeId: 'run-1'));
      addTearDown(backend.close);
      await capture(
        tester,
        screen: ChatScreen(
          backend: backend,
          conversationId: 'stored-1',
          title: 'Investigate worker heartbeat gaps',
        ),
        isDark: isDark,
        overrides: _sharedOverrides(backend),
        name: 'chat_unlock_prompt',
        after: () async {
          backend.emit(
            InputAsked(
              InputRequest(
                requestId: 'srq-2',
                sessionId: 'run-1',
                kind: InputKind.vaultUnlock,
                displayName: '1Password',
              ),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
        },
      );
    });

    testWidgets('a connection card with four targets in mixed states, $mode', (
      tester,
    ) async {
      final backend = FakeChatBackend();
      addTearDown(backend.close);
      final request = ConnectionRequest.parse(
        Json.of({
          'op_id': 'op-4',
          'timeout_seconds': 300,
          'targets': [
            {
              'name': 'Linear',
              'kind': 'connector',
              'action': 'authorize',
              'state': 'pending',
              'connect_url': 'https://linear.app/oauth',
            },
            {
              'name': 'github',
              'kind': 'mcp',
              'action': 'enable',
              'state': 'connected',
            },
            {
              'name': 'release-notes',
              'kind': 'skill',
              'action': 'enable',
              'state': 'initiated',
            },
            {
              'name': 'security-scan',
              'kind': 'plugin',
              'action': 'install',
              'state': 'failed',
            },
          ],
        }),
        sessionId: 'run-1',
        now: _now,
      )!;
      await capture(
        tester,
        screen: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: ConnectionCard(
              request: request,
              onAnswer: (_) {},
              onContinue: () {},
              onOpenSignIn: (_) {},
              onExpired: () {},
              now: () => _now,
            ),
          ),
        ),
        isDark: isDark,
        overrides: _sharedOverrides(backend),
        name: 'chat_connection_card',
      );
    });
  }
}
