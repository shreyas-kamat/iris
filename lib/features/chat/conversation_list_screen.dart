/// Home: the active profile's conversations, newest first.
///
/// The top bar picks the profile and opens settings. The hero carries the
/// agent's state in the iris orb, with a line for the gateway that opens the
/// link detail. Below it, the usage strip, the search field and the
/// conversations, all in one scroll; as the hero scrolls away, the link folds
/// into the bar. Over everything, a floating bar that starts a new
/// conversation.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/automation_providers.dart';
import '../../app/device_state.dart';
import '../../app/offline_providers.dart';
import '../../app/providers.dart';
import '../../app/usage.dart';
import '../../core/failure.dart';
import '../../core/result.dart';
import '../../data/chat/chat_backend.dart';
import '../../data/chat/chat_models.dart';
import '../../data/rpc/dashboard_session.dart';
import '../../data/rpc/rpc_frame.dart';
import '../../demo/demo_mode.dart';
import '../../design/components/controls.dart';
import '../../design/components/glass.dart';
import '../../design/components/iris_orb.dart';
import '../../design/components/primitives.dart';
import '../../design/components/segmented.dart';
import '../../design/components/send_glyph.dart';
import '../../design/components/settings_list.dart';
import '../../design/components/toast.dart';
import '../../design/platform/adaptive.dart';
import '../../design/platform/iris_scaffold.dart';
import '../../design/platform/platform_feel.dart';
import '../../design/theme/iris_theme.dart';
import '../../design/tokens/metrics.dart';
import '../../design/tokens/motion.dart';
import '../../design/tokens/palette.dart';
import '../home/home_entrance.dart';
import '../home/link_status_screen.dart';
import '../scheduled/scheduled_tab.dart';
import '../settings/settings_screen.dart';
import '../tasks/tasks_tab.dart';
import 'archived_screen.dart';
import 'branched_header.dart';
import 'chat_controller.dart';
import 'chat_route.dart';
import 'chat_screen.dart';
import 'conversation_actions.dart';
import 'conversation_row.dart';
import 'conversation_search.dart';
import 'delete_sheet.dart';
import 'profile_picker.dart';
import 'relative_time.dart';

/// The page of [conversations] to show, if any. After a failed read
/// Riverpod still holds the last page, which may be another profile's (the
/// one just left): it must never stand in for this one, so a failure shows
/// as a failure.
ConversationPage? _shownPage(AsyncValue<ConversationPage?> conversations) =>
    conversations.hasError ? null : conversations.value;

class ConversationListScreen extends ConsumerStatefulWidget {
  const ConversationListScreen({super.key});

  @override
  ConsumerState<ConversationListScreen> createState() =>
      _ConversationListScreenState();
}

class _ConversationListScreenState
    extends ConsumerState<ConversationListScreen> {
  /// Pages loaded after the first, which the provider holds.
  final List<ConversationSummary> _more = [];

  /// Titles changed here, shown before the server's list catches up.
  final Map<String, String> _titles = {};

  /// Rows archived here, folded out of the list.
  final Set<String> _gone = {};

  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _scroll = ScrollController();

  /// How far the hero has scrolled under the bar: 0 in full view, 1 gone.
  final _collapse = ValueNotifier<double>(0);
  final _heroKey = GlobalKey();

  /// Whether search has taken the top bar's place.
  bool _searchOpen = false;

  /// The height of the floating bar (and the offline line), which the list
  /// pads for. The first guess is a bar at normal text size; the scaffold
  /// reports the real one after layout.
  final _barExtent = ValueNotifier<double>(60);

  /// The hero's height when last laid out. Kept, because the list drops the
  /// hero once it is scrolled far enough away.
  double _heroHeight = 140;

  /// Whether the segmented control is drawn this build. With tabs, the hero
  /// sits above the control rather than in the list, so there is nothing in
  /// the list to snap.
  bool _hasTabs = false;

  /// The query the server is asked, settled 200 ms after the last keystroke.
  String _serverQuery = '';
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _search.addListener(_onQuery);
    _searchFocus.addListener(_onSearchFocus);
    _scroll.addListener(_onScroll);
  }

  void _onSearchFocus() {
    if (mounted && _searchFocus.hasFocus) unawaited(IrisHaptics.selection());
  }

  /// The field takes the bar's place and the list gives way to recent
  /// searches or results.
  void _openSearch() {
    if (_searchOpen) return;
    setState(() => _searchOpen = true);
    _collapse.value = 0;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    // The field exists only after this frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocus.requestFocus();
    });
  }

  /// Cancel and system back: clear the query, put the scope back so the next
  /// search starts narrow, and bring the list back.
  void _closeSearch() {
    _debounce?.cancel();
    _searchFocus.unfocus();
    _search.clear();
    ref.read(searchScopeProvider.notifier).select(SearchScope.here);
    setState(() {
      _searchOpen = false;
      _serverQuery = '';
    });
  }

  void _onScroll() {
    final hero = _heroKey.currentContext?.findRenderObject();
    if (hero is RenderBox && hero.hasSize && hero.size.height > 0) {
      _heroHeight = hero.size.height;
    }
    _collapse.value = (_scroll.offset / _heroHeight).clamp(0.0, 1.0);
  }

  /// Settles a half-collapsed hero to open or closed, so the bar is never
  /// left between its two forms.
  bool _snap(ScrollEndNotification notification) {
    if (_hasTabs) return false;
    // Only the list itself: text fields hold scrollables of their own.
    if (notification.depth != 0 || _searchOpen) return false;
    final metrics = notification.metrics;
    final offset = metrics.pixels;
    if (offset <= 0 || offset >= _heroHeight) return false;
    final target = offset < _heroHeight / 2
        ? 0.0
        : math.min(_heroHeight, metrics.maxScrollExtent);
    if (target == offset) return false;
    // After the current frame: a scroll cannot start inside its own end
    // notification.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      if (context.reduceMotion) {
        _scroll.jumpTo(target);
      } else {
        unawaited(
          _scroll.animateTo(
            target,
            duration: IrisDurations.normal,
            curve: IrisCurves.standard,
          ),
        );
      }
    });
    return false;
  }

  void _onQuery() {
    _debounce?.cancel();
    final query = _search.text.trim();
    setState(() {
      if (query.isEmpty) _serverQuery = '';
    });
    if (query.isEmpty) return;
    _debounce = Timer(const Duration(milliseconds: 200), () {
      if (mounted) setState(() => _serverQuery = query);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _searchFocus.dispose();
    _scroll.dispose();
    _collapse.dispose();
    _barExtent.dispose();
    super.dispose();
  }

  bool _loadingMore = false;

  /// The conversation whose menu is open, drawn lifted.
  String? _lifted;

  final Map<String, ConversationSummary> _fetchedPins = {};
  final Set<String> _fetching = {};

  /// Pins whose chat is not in the loaded pages are read one by one, so a
  /// pin on an older chat still shows. A chat that no longer exists drops
  /// its pin.
  Future<void> _fetchMissingPins(
    ChatBackend chat,
    List<String> pins,
    Set<String> loaded,
  ) async {
    for (final id in pins) {
      if (loaded.contains(id) ||
          _fetchedPins.containsKey(id) ||
          !_fetching.add(id)) {
        continue;
      }
      switch (await chat.conversation(id)) {
        case Ok(:final value):
          if (mounted) setState(() => _fetchedPins[id] = value);
        case Err(:final failure) when failure.kind == FailureKind.notFound:
          if (mounted) ref.read(pinsProvider.notifier).unpin(id);
        case Err():
          break;
      }
    }
  }

  /// The opening animation of a chat that grew out of a card, which home
  /// sinks behind. Cleared once that chat has gone.
  Animation<double>? _behind;

  Future<void> _open(
    ChatBackend chat, {
    ConversationSummary? conversation,
    BranchRecord? branch,
    IrisRouteOrigin? origin,
  }) async {
    final route = chatRoute(
      chat,
      conversationId: conversation?.id,
      title: conversation?.title,
      branch: branch,
      menu: conversation == null ? null : _menuHooks(chat, conversation),
      origin: origin,
    );
    final opened = Navigator.of(context).push(route);
    final behind = route.animation;
    if (origin != null && behind != null) {
      void gone(AnimationStatus status) {
        if (!status.isDismissed) return;
        behind.removeStatusListener(gone);
        if (mounted && _behind == behind) setState(() => _behind = null);
      }

      behind.addStatusListener(gone);
      setState(() => _behind = behind);
    }
    await opened;
    if (!mounted) return;
    // A send may have created a conversation or retitled one, and the chat's
    // menu may have deleted it: the list and any open search are read again.
    // A frame later: the home screen is revealed in the next build, and
    // invalidating just before it makes the usage rows rebuild mid-build,
    // which Riverpod asserts against.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref
        ..invalidate(conversationsProvider)
        ..invalidate(usageOptionsProvider)
        ..invalidate(conversationSearchProvider)
        ..invalidate(crossProfileSearchProvider);
    });
  }

  /// What the chat's ⋯ menu asks home to do: pin, archive and delete are the
  /// list's business, so the chat calls back instead of knowing how.
  ChatMenuHooks _menuHooks(
    ChatBackend chat,
    ConversationSummary conversation,
  ) => ChatMenuHooks(
    isPinned: () => ref.read(pinsProvider).contains(conversation.id),
    onTogglePin: () => ref.read(pinsProvider.notifier).toggle(conversation.id),
    onArchive: () async {
      final result = await chat.setArchived(conversation.id, archived: true);
      if (result is Err) return false;
      ref.read(pinsProvider.notifier).unpin(conversation.id);
      return true;
    },
    onDelete: () async {
      final title = _titles[conversation.id] ?? conversation.title;
      if (!mounted || !await showDeleteSheet(context, title)) return false;
      if (!mounted) return false;
      final replying = ref.read(liveChatsProvider).value ?? const {};
      if (replying.containsKey(conversation.id)) {
        showIrisToast(
          context,
          message: 'Stop the reply before deleting this chat.',
        );
        return false;
      }
      final result = await chat.delete(conversation.id);
      if (!mounted) return false;
      if (result case Err(:final failure)) {
        showIrisToast(
          context,
          message: 'Could not delete: ${ChatController.describe(failure)}',
        );
        return false;
      }
      ref.read(pinsProvider.notifier).unpin(conversation.id);
      ref.read(branchRecordsProvider).forget(conversation.id);
      return true;
    },
  );

  Future<void> _actions(
    ChatBackend chat,
    ConversationSummary conversation,
  ) async {
    final title = _titles[conversation.id] ?? conversation.title;
    setState(() => _lifted = conversation.id);
    final action = await showConversationActions(
      context,
      title,
      pinned: ref.read(pinsProvider).contains(conversation.id),
    );
    if (mounted) setState(() => _lifted = null);
    if (!mounted) return;
    switch (action) {
      case ConversationAction.pin:
        unawaited(IrisHaptics.commit());
        ref.read(pinsProvider.notifier).toggle(conversation.id);
      case ConversationAction.rename:
        final next = await showRenameSheet(context, title);
        if (next == null || !mounted) return;
        unawaited(IrisHaptics.commit());
        setState(() => _titles[conversation.id] = next);
        final result = await chat.rename(conversation.id, next);
        if (!mounted) return;
        if (result case Err(:final failure)) {
          setState(() => _titles[conversation.id] = title);
          showIrisToast(
            context,
            message: 'Could not rename: ${ChatController.describe(failure)}',
          );
        }
      case ConversationAction.branch:
        await _branchChat(chat, conversation, title);
      case ConversationAction.archive:
        await _archive(chat, conversation.id);
      case ConversationAction.delete:
        await _delete(chat, conversation, title);
      case null:
        break;
    }
  }

  Future<void> _branchChat(
    ChatBackend chat,
    ConversationSummary conversation,
    String title,
  ) async {
    final result = await withBranchingOverlay(
      context,
      title,
      chat.branchWhole(conversation.id),
    );
    if (!mounted) return;
    switch (result) {
      case Err(:final failure):
        showIrisToast(
          context,
          message: (failure.rpcError?.isMethodNotFound ?? false)
              ? "This server can't branch conversations."
              : 'Could not branch: ${ChatController.describe(failure)}',
        );
      case Ok(value: final created):
        final record = BranchRecord(
          parentId: conversation.id,
          parentTitle: title,
          count: conversation.messageCount,
          at: DateTime.now().millisecondsSinceEpoch,
        );
        ref.read(branchRecordsProvider).save(created.storedId, record);
        await _open(
          chat,
          conversation: ConversationSummary(
            id: created.storedId,
            title: 'Branch of $title',
          ),
          branch: record,
        );
    }
  }

  Future<void> _delete(
    ChatBackend chat,
    ConversationSummary conversation,
    String title,
  ) async {
    if (!await showDeleteSheet(context, title) || !mounted) return;
    void stopFirst() => showIrisToast(
      context,
      message: 'Stop the reply before deleting this chat.',
      actionLabel: 'Open',
      onAction: () => unawaited(_open(chat, conversation: conversation)),
    );
    // Not every server refuses: the dashboard's REST delete can remove a
    // chat mid-reply. What home knows is replying is refused here.
    final replying = ref.read(liveChatsProvider).value ?? const {};
    if (replying.containsKey(conversation.id)) {
      stopFirst();
      return;
    }
    unawaited(IrisHaptics.commit());
    setState(() => _gone.add(conversation.id));
    final result = await chat.delete(conversation.id);
    if (!mounted) return;
    switch (result) {
      case Ok():
        ref.read(pinsProvider.notifier).unpin(conversation.id);
        ref.read(branchRecordsProvider).forget(conversation.id);
        showIrisToast(context, message: 'Deleted ‘$title’');
      case Err(:final failure) when refusedAsLive(failure):
        setState(() => _gone.remove(conversation.id));
        stopFirst();
      case Err(:final failure):
        setState(() => _gone.remove(conversation.id));
        showIrisToast(
          context,
          message: 'Could not delete: ${ChatController.describe(failure)}',
        );
    }
  }

  Future<void> _archive(ChatBackend chat, String id) async {
    unawaited(IrisHaptics.commit());
    // An archived chat is not pinned: it is out of home.
    ref.read(pinsProvider.notifier).unpin(id);
    setState(() => _gone.add(id));
    final result = await chat.setArchived(id, archived: true);
    if (!mounted) return;
    switch (result) {
      case Ok():
        showIrisToast(
          context,
          message: 'Archived',
          // Longer than other toasts: Undo is worth reaching for.
          visibleFor: const Duration(seconds: 5),
          actionLabel: 'Undo',
          onAction: () => unawaited(_undoArchive(chat, id)),
        );
      case Err(:final failure):
        setState(() => _gone.remove(id));
        showIrisToast(
          context,
          message: 'Could not archive: ${ChatController.describe(failure)}',
        );
    }
  }

  Future<void> _undoArchive(ChatBackend chat, String id) async {
    setState(() => _gone.remove(id));
    final result = await chat.setArchived(id, archived: false);
    if (!mounted) return;
    if (result case Err(:final failure)) {
      setState(() => _gone.add(id));
      showIrisToast(
        context,
        message: 'Could not undo: ${ChatController.describe(failure)}',
      );
      return;
    }
    // A refresh since the archive dropped the row from the list, so there is
    // nothing on screen to bring back: ask the server again.
    final listed = [
      ...?ref.read(conversationsProvider).value?.items,
      ..._more,
    ].any((row) => row.id == id);
    if (!listed) ref.invalidate(conversationsProvider);
  }

  /// Set while a tapped hit is switching profile, so a second tap cannot
  /// start another switch underneath it.
  bool _switchingProfile = false;

  /// Opens a search hit. A hit under another profile switches to that profile
  /// first, and opens through the backend that profile's switch builds: the old
  /// backend belongs to the profile being left.
  Future<void> _openHit(
    ChatBackend current,
    SearchHit hit,
    ConversationSummary conversation,
  ) async {
    if (_switchingProfile) return;
    final target = hit.profile;
    if (target == null || target == ref.read(activeProfileProvider)) {
      await _open(current, conversation: conversation);
      return;
    }
    _switchingProfile = true;
    final ChatBackend? next;
    try {
      ref.read(activeProfileProvider.notifier).select(target);
      next = await ref.read(activeChatProvider.future);
    } finally {
      _switchingProfile = false;
    }
    // The profile may have moved on while the backend was built (it was
    // deleted, or switched again): that backend is already being let go.
    if (!mounted || next == null) return;
    if (ref.read(activeProfileProvider) != target) return;
    _search.clear();
    await _open(next, conversation: conversation);
  }

  Future<void> _openArchived(ChatBackend chat) async {
    await Navigator.of(context).push(
      IrisPageRoute<void>(
        builder: (_) => ArchivedScreen(
          backend: chat,
          onDeleted: ref.read(branchRecordsProvider).forget,
          onBranched: (childId, record) =>
              ref.read(branchRecordsProvider).save(childId, record),
        ),
      ),
    );
    if (mounted) ref.invalidate(conversationsProvider);
  }

  Future<void> _loadMore(ChatBackend chat, int offset) async {
    if (_loadingMore) return;
    setState(() => _loadingMore = true);
    final page = await chat.conversations(offset);
    if (!mounted) return;
    setState(() {
      _loadingMore = false;
      if (page case Ok(:final value)) {
        // The pages can overlap when the list changed between them.
        final have = {for (final row in _more) row.id};
        _more.addAll(value.items.where((row) => !have.contains(row.id)));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // A search that found something is worth finding again; one that found
    // nothing is not.
    final settled = _serverQuery;
    final scope = ref.watch(searchScopeProvider);
    final profiles =
        ref.watch(profilesProvider).value ?? const <AgentProfile>[];
    final across = scope == SearchScope.all && profiles.length > 1;
    if (settled.isNotEmpty) {
      ref.listen(conversationSearchProvider(settled), (_, next) {
        if (next case AsyncData(:final value) when value.isNotEmpty) {
          ref.read(recentSearchesProvider.notifier).add(settled);
        }
      });
      if (across) {
        ref.listen(crossProfileSearchProvider(settled), (_, next) {
          if (next case AsyncData(:final value) when value.isNotEmpty) {
            ref.read(recentSearchesProvider.notifier).add(settled);
          }
        });
      }
    }
    // A refreshed first page starts the list over.
    ref.listen(conversationsProvider, (_, next) {
      // While it loads, the old rows are still on screen: keep what was
      // archived or renamed so they do not flicker back.
      if (next.isLoading) return;
      _more.clear();
      _titles.clear();
      _gone.clear();
    });
    final server = ref.watch(activeServerProvider);
    final link =
        ref.watch(activeLinkProvider).value ??
        const LinkState(LinkPhase.connecting);
    final chat = ref.watch(activeChatProvider).value;
    final conversations = ref.watch(conversationsProvider);
    final page = _shownPage(conversations);
    final pinnedIds = ref.watch(pinsProvider);
    final replying =
        ref.watch(liveChatsProvider).value ?? const <String, LiveStatus>{};
    final profile = ref.watch(activeProfileProvider);
    final tabs = ref.watch(homeTabsProvider);
    final tab = ref.watch(visibleHomeTabProvider);
    final hasTabs = tabs.isNotEmpty;
    _hasTabs = hasTabs;
    final (linkState, headline, _) = describeLink(link);
    final live = link.phase == LinkPhase.live;
    // Offline a new chat is still started: its first message waits in the
    // queue and creates the chat when the link is back.
    final canStartChat = live || ref.watch(isOfflineProvider);
    final now = ref.read(clockProvider)();
    // The orb shows the agent as idle while the link is up. Only a broken
    // link changes it, so a healthy home does not look busy.
    final orbState = live ? AgentState.idle : linkState;
    void openGateway() => unawaited(
      Navigator.of(
        context,
      ).push(IrisPageRoute<void>(builder: (_) => const LinkStatusScreen())),
    );

    if (chat != null && page != null && pinnedIds.isNotEmpty) {
      final loaded = {
        for (final c in [...page.items, ..._more]) c.id,
      };
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_fetchMissingPins(chat, pinnedIds, loaded));
      });
    }

    final hero = KeyedSubtree(
      key: _heroKey,
      child: _Hero(
        orbState: orbState,
        linkState: linkState,
        headline: headline,
        host: server == null ? '' : _hostOf(server.baseUrl),
        now: now,
        onGateway: openGateway,
      ),
    );

    final serverHits = _serverQuery.isEmpty
        ? null
        : (across
              ? ref.watch(crossProfileSearchProvider(_serverQuery))
              : ref.watch(conversationSearchProvider(_serverQuery)));

    final sessions = NotificationListener<ScrollEndNotification>(
      onNotification: _snap,
      child: ValueListenableBuilder<double>(
        valueListenable: _barExtent,
        // With tabs the hero and the control sit above the list, which then
        // has nothing to pass under.
        builder: (context, extent, _) => _ConversationList(
          topInset: hasTabs ? 0 : extent,
          stageLabel: !hasTabs,
          pins: pinnedIds,
          live: replying,
          lifted: _lifted,
          fetchedPins: _fetchedPins,
          top: [
            // Fades as it scrolls under the bar, where the compact link
            // takes over. With tabs it sits above them instead.
            if (!hasTabs && !_searchOpen)
              ValueListenableBuilder<double>(
                valueListenable: _collapse,
                builder: (context, t, child) => Opacity(
                  opacity: (1 - t * 1.4).clamp(0.0, 1.0),
                  child: child,
                ),
                child: hero,
              ),
          ],
          conversations: conversations,
          more: _more,
          loadingMore: _loadingMore,
          scroll: _scroll,
          search: _search,
          searchOpen: _searchOpen,
          serverHits: serverHits,
          scope: scope,
          onScope: ref.read(searchScopeProvider.notifier).select,
          profileNames: [for (final p in profiles) p.name],
          currentProfile: profile,
          recent: ref.watch(recentSearchesProvider),
          onRecent: (query) => _search.text = query,
          onClearRecent: ref.read(recentSearchesProvider.notifier).clear,
          titles: _titles,
          gone: _gone,
          onActions: chat == null
              ? null
              : (conversation) => unawaited(_actions(chat, conversation)),
          onArchived: chat == null
              ? null
              : () => unawaited(_openArchived(chat)),
          onOpen: chat == null
              ? null
              : (conversation) =>
                    unawaited(_open(chat, conversation: conversation)),
          onOpenCard: chat == null
              ? null
              : (conversation, rect) => unawaited(
                  _open(
                    chat,
                    conversation: conversation,
                    origin: IrisRouteOrigin(rect),
                  ),
                ),
          onOpenHit: chat == null
              ? null
              : (hit, conversation) =>
                    unawaited(_openHit(chat, hit, conversation)),
          onMore: chat == null
              ? null
              : (offset) => unawaited(_loadMore(chat, offset)),
          onRetry: () => ref.invalidate(conversationsProvider),
          onRefresh: () async {
            ref
              ..invalidate(conversationsProvider)
              ..invalidate(usageOptionsProvider);
            await ref.read(conversationsProvider.future);
          },
          now: now,
        ),
      ),
    );

    // Back closes search before it leaves home.
    return HomeEntrance(
      child: PopScope(
        canPop: !_searchOpen,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _closeSearch();
        },
        child: _HomeBehind(
          route: _behind,
          child: IrisScaffold(
            overlayHeader: true,
            headerExtent: _barExtent,
            header: EntranceRise(
              index: 1,
              child: _HomeBar(
                demo: ref.watch(demoModeProvider),
                collapse: _collapse,
                profile: profile,
                // The pill only opens something when there is a choice to make.
                onProfile: profiles.length > 1
                    ? () => unawaited(showProfilePicker(context, ref))
                    : null,
                onSettings: () => unawaited(
                  Navigator.of(context).push(
                    IrisPageRoute<void>(builder: (_) => const SettingsScreen()),
                  ),
                ),
                // Search lives on the Sessions tab only; it opens the field in the list.
                onSearch: tab == HomeTab.sessions || !hasTabs
                    ? _openSearch
                    : null,
                searchField: _searchOpen
                    ? SearchField(
                        controller: _search,
                        focusNode: _searchFocus,
                        searching: serverHits?.isLoading ?? false,
                        onCancel: _closeSearch,
                      )
                    : null,
                linkState: linkState,
                headline: headline,
                onGateway: openGateway,
              ),
            ),
            body: Column(
              children: [
                // The bar floats over the body, so with tabs the column starts below it.
                if (hasTabs)
                  ValueListenableBuilder<double>(
                    valueListenable: _barExtent,
                    builder: (context, extent, _) => SizedBox(height: extent),
                  ),
                // The hero folds away as the Sessions rows scroll; the other tabs keep it
                // open.
                if (hasTabs && !_searchOpen)
                  ValueListenableBuilder<double>(
                    valueListenable: _collapse,
                    builder: (context, t, child) => ClipRect(
                      child: Align(
                        alignment: Alignment.topCenter,
                        heightFactor: 1 - t,
                        child: Opacity(
                          opacity: (1 - t * 1.4).clamp(0.0, 1.0),
                          child: child,
                        ),
                      ),
                    ),
                    child: hero,
                  ),
                if (hasTabs && !_searchOpen)
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      context.window.gutter,
                      0,
                      context.window.gutter,
                      IrisSpace.sm,
                    ),
                    child: EntranceRise(
                      index: 2,
                      child: IrisSegmented<HomeTab>(
                        values: tabs,
                        selected: tab,
                        labelOf: (value) => value.label,
                        onChanged: (value) {
                          unawaited(IrisHaptics.selection());
                          _searchFocus.unfocus();
                          // Each visit to a tab starts with the hero open.
                          if (value != tab) _collapse.value = 0;
                          ref.read(homeTabProvider.notifier).select(value);
                        },
                      ),
                    ),
                  ),
                Expanded(
                  child: Stack(
                    children: [
                      switch (tab) {
                        HomeTab.sessions => sessions,
                        HomeTab.scheduled => const ScheduledTab(),
                        HomeTab.tasks => const TasksTab(),
                      },
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: EntranceRise(
                          index: 7,
                          child: _NewChatBar(
                            enabled: chat != null && canStartChat,
                            onTap: chat == null || !canStartChat
                                ? null
                                : () => unawaited(_open(chat)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The host part of the server's address, for the gateway line. A full URL
  /// is too long for a line of mono text; the host is what identifies it.
  static String _hostOf(String baseUrl) => serverHostOf(baseUrl);
}

/// The one grey line under the greeting: ready when the link is up, else what the link says.
String homeLinkLine({
  required bool live,
  required String headline,
  required String host,
}) {
  final lead = live ? 'Iris is ready' : headline;
  return host.isEmpty ? lead : '$lead · $host';
}

/// Whether the link needs the person's eye: anything but up or coming up.
bool _linkInTrouble(AgentState state) =>
    state != AgentState.done && state != AgentState.loading;

/// The bar pinned above the list. The profile, search and settings are always
/// there; once the hero has scrolled under it, the link joins them, so the
/// connection stays in view.
class _HomeBar extends StatelessWidget {
  const _HomeBar({
    required this.demo,
    required this.collapse,
    required this.profile,
    required this.onProfile,
    required this.onSearch,
    required this.searchField,
    required this.onSettings,
    required this.linkState,
    required this.headline,
    required this.onGateway,
  });

  /// 0 with the hero in full view, 1 once it is under the bar.
  final ValueListenable<double> collapse;
  final String profile;
  final VoidCallback? onProfile;

  /// Null hides the search button, as on the tabs that have nothing to search.
  final VoidCallback? onSearch;

  /// While search is open, the field that takes the place of the bar's row.
  final Widget? searchField;
  final VoidCallback onSettings;
  final AgentState linkState;
  final String headline;
  final VoidCallback onGateway;

  /// Whether this is the demo, which is marked beside the profile.
  final bool demo;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final gutter = context.window.gutter;
    final pill = _ProfilePill(name: profile, onTap: onProfile);
    final settings = IrisCircleButton(
      icon: Icons.tune,
      semanticLabel: 'Settings',
      diameter: 44,
      onPressed: onSettings,
    );
    return ValueListenableBuilder<double>(
      valueListenable: collapse,
      builder: (context, t, _) {
        // The compact link arrives over the second half of the collapse, as
        // the hero's own fades out beneath it.
        final shown = ((t - .5) / .5).clamp(0.0, 1.0);
        final glass = context.iris.glass;
        Widget bar = DecoratedBox(
          // Frosted once rows pass beneath it, with a hairline under it.
          decoration: BoxDecoration(
            color: palette.canvas.withValues(alpha: .55 * t),
            border: Border(
              bottom: BorderSide(
                color: glass.border.withValues(alpha: glass.border.a * t),
                width: IrisStroke.hairline,
              ),
            ),
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              gutter,
              IrisSpace.sm + context.window.safeArea.top,
              gutter,
              IrisSpace.sm,
            ),
            child:
                searchField ??
                Row(
                  children: [
                    pill,
                    if (demo) ...[
                      const SizedBox(width: IrisSpace.sm),
                      IrisGlassBox(
                        borderRadius: const BorderRadius.all(IrisRadius.full),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        child: Text(
                          'Demo',
                          style: context.type.labelSmall.copyWith(
                            color: palette.inkMuted,
                          ),
                        ),
                      ),
                    ],
                    Expanded(
                      child: shown == 0
                          ? const SizedBox.shrink()
                          : IgnorePointer(
                              ignoring: shown < .5,
                              child: ExcludeSemantics(
                                excluding: shown < .5,
                                child: Opacity(
                                  opacity: shown,
                                  child: Transform.translate(
                                    offset: Offset(0, (1 - shown) * 8),
                                    child: Center(
                                      child: _CompactLink(
                                        linkState: linkState,
                                        headline: headline,
                                        onTap: onGateway,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                    ),
                    if (onSearch != null) ...[
                      IrisCircleButton(
                        icon: Icons.search,
                        semanticLabel: 'Search',
                        diameter: 44,
                        onPressed: onSearch,
                      ),
                      const SizedBox(width: IrisSpace.sm),
                    ],
                    settings,
                  ],
                ),
          ),
        );
        // No blur at rest: nothing is under the bar to blur.
        if (t > 0) {
          bar = ClipRect(
            child: BackdropFilter(
              key: const Key('home-bar-frost'),
              filter: ImageFilter.blur(sigmaX: glass.blur, sigmaY: glass.blur),
              child: bar,
            ),
          );
        }
        return bar;
      },
    );
  }
}

/// The hero folded into the bar: a small dot and the headline, grey unless the link is in trouble.
class _CompactLink extends StatelessWidget {
  const _CompactLink({
    required this.linkState,
    required this.headline,
    required this.onTap,
  });

  final AgentState linkState;
  final String headline;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final type = context.type;
    final colour = _linkInTrouble(linkState)
        ? palette.colorFor(linkState)
        : palette.inkMuted;
    return IrisPressable(
      onTap: onTap,
      semanticLabel: 'Connection: $headline',
      ensureTapTarget: false,
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: colour, shape: BoxShape.circle),
            ),
            const SizedBox(width: IrisSpace.xs + 2),
            Flexible(
              child: Text(
                headline,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type.caption.copyWith(color: colour),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The active profile, as a glass pill. With more than one profile it shows a
/// chevron and opens the picker; with one, it is a label.
class _ProfilePill extends StatelessWidget {
  const _ProfilePill({required this.name, this.onTap});

  final String name;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final type = context.type;
    final initial = name.isEmpty ? '?' : name[0].toUpperCase();
    final pill = IrisGlassBox(
      borderRadius: const BorderRadius.all(IrisRadius.full),
      padding: const EdgeInsets.fromLTRB(6, 6, 14, 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: context.iris.glass.brightFill,
              shape: BoxShape.circle,
            ),
            child: Text(
              initial,
              style: type.body.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: palette.ink,
              ),
            ),
          ),
          const SizedBox(width: IrisSpace.sm),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Profile',
                style: type.labelSmall.copyWith(
                  height: 1.1,
                  color: palette.inkMuted,
                ),
              ),
              Text(
                name,
                style: type.body.copyWith(
                  fontSize: 15,
                  height: 1.1,
                  fontWeight: FontWeight.w500,
                  color: palette.ink,
                ),
              ),
            ],
          ),
          if (onTap != null) ...[
            const SizedBox(width: IrisSpace.sm),
            Icon(Icons.keyboard_arrow_down, size: 16, color: palette.inkMuted),
          ],
        ],
      ),
    );
    if (onTap == null) return pill;
    return IrisPressable(
      onTap: onTap,
      semanticLabel: 'Profile: $name',
      ensureTapTarget: false,
      child: pill,
    );
  }
}

/// The orb, the serif greeting and one grey line about the link.
class _Hero extends StatelessWidget {
  const _Hero({
    required this.now,
    required this.orbState,
    required this.linkState,
    required this.headline,
    required this.host,
    required this.onGateway,
  });

  /// The state the orb shows. Can differ from [linkState] while the link is up.
  final AgentState orbState;

  /// The link's own state, which colours the line only when it is in trouble.
  final AgentState linkState;
  final String headline;
  final String host;
  final VoidCallback onGateway;

  /// The moment the screen is drawn at, for the greeting.
  final DateTime now;

  /// The design's time-of-day greeting. Read on each build, which is what the
  /// screen needs: it is rebuilt on every link change, and that is often enough.
  static String _greeting(DateTime now) {
    if (now.hour < 12) return 'Good morning.';
    if (now.hour < 17) return 'Good afternoon.';
    return 'Good evening.';
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final type = context.type;
    final gutter = context.window.gutter;
    final line = homeLinkLine(
      live: linkState == AgentState.done,
      headline: headline,
      host: host,
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, IrisSpace.lg, gutter, 24),
      child: Row(
        children: [
          EntranceOrb(child: IrisOrb(state: orbState, size: 84)),
          const SizedBox(width: IrisSpace.lg),
          Expanded(
            child: EntranceRise(
              index: 0,
              distance: 14,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _greeting(now),
                    style: type.serif.copyWith(fontSize: 34),
                  ),
                  const SizedBox(height: IrisSpace.xs),
                  IrisPressable(
                    onTap: onGateway,
                    semanticLabel: 'Connection: $headline',
                    ensureTapTarget: false,
                    // The label above already says the connection state, so the
                    // text under it is excluded rather than read a second time.
                    child: ExcludeSemantics(
                      child: Text(
                        line,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.caption.copyWith(
                          color: _linkInTrouble(linkState)
                              ? palette.colorFor(linkState)
                              : palette.inkMuted,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Home's layer while a chat grows out of one of its cards: it sinks to 94%,
/// darkens, and comes back as the chat steps back.
///
/// The tree is the same at rest, so home keeps its state; at rest the scale is
/// 1 and the shade is clear, which costs nothing.
///
/// While the chat moves, home is drawn once as a picture and that picture is
/// scaled: repainting its glass every frame dropped frames on the Moto G45.
class _HomeBehind extends StatefulWidget {
  const _HomeBehind({required this.route, required this.child});

  final Animation<double>? route;
  final Widget child;

  @override
  State<_HomeBehind> createState() => _HomeBehindState();
}

class _HomeBehindState extends State<_HomeBehind> {
  final _snapshot = SnapshotController();

  @override
  void dispose() {
    _snapshot.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final route = widget.route ?? kAlwaysDismissedAnimation;
    return AnimatedBuilder(
      animation: route,
      builder: (context, child) {
        _snapshot.allowSnapshotting = route.isAnimating;
        // The same shape as the route: the Calm curve out, flipped back.
        final curve = route.status == AnimationStatus.reverse
            ? IrisPageRoute.calmCurve.flipped
            : IrisPageRoute.calmCurve;
        final t = curve.transform(route.value);
        final scale = 1 - .06 * t;
        return Transform(
          key: const ValueKey('home-behind'),
          alignment: Alignment.center,
          transform: Matrix4.diagonal3Values(scale, scale, 1),
          // No blur: it dropped frames on the Moto G45 (scale and shade stay).
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(color: Color.fromRGBO(0, 0, 0, .15 * t)),
            child: child,
          ),
        );
      },
      child: SnapshotWidget(
        controller: _snapshot,
        // A platform view under home is drawn live rather than failing.
        mode: SnapshotMode.permissive,
        child: widget.child,
      ),
    );
  }
}

/// The floating composer that starts a new conversation: a frosted pill the
/// rows scroll under, with a near-white send circle.
class _NewChatBar extends StatelessWidget {
  const _NewChatBar({required this.enabled, required this.onTap});

  final bool enabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final type = context.type;
    final window = context.window;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 22 + window.safeArea.bottom),
      child: Opacity(
        opacity: enabled ? 1 : .5,
        child: IrisPressable(
          onTap: enabled ? onTap : null,
          semanticLabel: 'New conversation',
          ensureTapTarget: false,
          scale: .97,
          // The visible prompt is the same words as the label, so it is
          // excluded from semantics to keep the button reading once.
          child: ExcludeSemantics(
            child: IrisGlassBox(
              frosted: true,
              borderRadius: const BorderRadius.all(IrisRadius.full),
              child: SizedBox(
                height: 56,
                child: Padding(
                  padding: const EdgeInsets.only(left: 16, right: 8),
                  child: Row(
                    children: [
                      Icon(Icons.add, size: 20, color: palette.inkMuted),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Ask Iris anything…',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: type.body.copyWith(
                            fontSize: 15,
                            color: palette.inkMuted,
                          ),
                        ),
                      ),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: palette.ink,
                          shape: BoxShape.circle,
                        ),
                        child: SizedBox(
                          width: 40,
                          height: 40,
                          child: Center(
                            child: SendGlyph(
                              SendKind.send,
                              color: palette.inkInverse,
                              size: 20,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ConversationList extends StatelessWidget {
  const _ConversationList({
    required this.topInset,
    required this.stageLabel,
    required this.pins,
    required this.live,
    required this.lifted,
    required this.fetchedPins,
    required this.top,
    required this.now,
    required this.conversations,
    required this.more,
    required this.loadingMore,
    required this.onOpen,
    required this.onOpenCard,
    required this.scroll,
    required this.search,
    required this.searchOpen,
    required this.serverHits,
    required this.scope,
    required this.onScope,
    required this.profileNames,
    required this.currentProfile,
    required this.onOpenHit,
    required this.recent,
    required this.onRecent,
    required this.onClearRecent,
    required this.titles,
    required this.gone,
    required this.onActions,
    required this.onArchived,
    required this.onMore,
    required this.onRetry,
    required this.onRefresh,
  });

  /// How far the list starts below the top of its box: the floating bar.
  final double topInset;

  /// The first section label takes launch slot 2 (with tabs, the tabs do).
  final bool stageLabel;

  /// Pinned conversation ids, newest pin first.
  final List<String> pins;

  /// Conversations replying right now, by stored id.
  final Map<String, LiveStatus> live;

  /// The conversation whose menu is open.
  final String? lifted;

  /// Pinned conversations that were not in the loaded pages.
  final Map<String, ConversationSummary> fetchedPins;

  /// What scrolls in above the rows: the hero and the usage strip.
  final List<Widget> top;
  final Future<void> Function() onRefresh;
  final AsyncValue<ConversationPage?> conversations;
  final List<ConversationSummary> more;
  final bool loadingMore;
  final ValueChanged<ConversationSummary>? onOpen;

  /// A card was tapped: the chat grows out of the card's rect on screen.
  final void Function(ConversationSummary conversation, Rect card)? onOpenCard;
  final ScrollController scroll;
  final TextEditingController search;

  /// Search has taken the bar's place: the list shows recent searches or
  /// results instead of its sections.
  final bool searchOpen;

  /// The server's answer to the settled query; null when none is active.
  final AsyncValue<List<SearchHit>>? serverHits;

  /// What the search covers: this profile, or every profile.
  final SearchScope scope;
  final ValueChanged<SearchScope> onScope;

  /// Every profile on the server, by name; the scope is a choice only when
  /// there is more than one.
  final List<String> profileNames;

  /// The profile the list belongs to.
  final String currentProfile;

  /// Opens a search hit, switching profile first when it is under another.
  final void Function(SearchHit hit, ConversationSummary conversation)?
  onOpenHit;

  /// The last searches on this server, newest first.
  final List<String> recent;
  final ValueChanged<String> onRecent;
  final VoidCallback onClearRecent;
  final Map<String, String> titles;
  final Set<String> gone;
  final ValueChanged<ConversationSummary>? onActions;
  final VoidCallback? onArchived;

  /// Loads the next page from an offset; null when none can load.
  final ValueChanged<int>? onMore;
  final VoidCallback onRetry;

  /// The moment the list is drawn at, for relative times.
  final DateTime now;

  static String? _subtitle(ConversationSummary conversation, DateTime now) {
    final parts = [
      if (conversation.startedAt case final at?) relativeTime(at, now),
      ?(conversation.source == 'desktop' ? null : conversation.source),
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final page = _shownPage(conversations);
    return RefreshIndicator(
      color: context.palette.ink,
      backgroundColor: context.palette.surfaceRaised,
      onRefresh: onRefresh,
      child: ListView(
        controller: scroll,
        // A short list still pulls to refresh.
        physics: const AlwaysScrollableScrollPhysics(),
        // The bottom padding is the height of the floating bar plus its
        // fade, so the last row can be scrolled clear of it.
        padding: EdgeInsets.only(
          top: topInset,
          bottom: _barClearance + context.window.safeArea.bottom,
        ),
        children: [
          ...top,
          if (page == null)
            ..._placeholder(context)
          else
            ..._rows(context, page),
        ],
      ),
    );
  }

  /// Before the first page: what went wrong, or placeholders where rows will
  /// be while it loads or the link comes up.
  List<Widget> _placeholder(BuildContext context) {
    final gutter = context.window.gutter;
    if (conversations.error case final error?) {
      return [
        Padding(
          padding: EdgeInsets.fromLTRB(gutter, 0, gutter, IrisSpace.md),
          child: IrisCard(
            child: IrisEmptyState(
              title: 'Could not load conversations',
              message: error is IrisFailure
                  ? error.message ?? error.kind.name
                  : '$error',
              action: IrisButton(label: 'Try again', onPressed: onRetry),
            ),
          ),
        ),
      ];
    }
    return [
      Padding(
        padding: EdgeInsets.symmetric(horizontal: gutter),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < 4; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: _cardGap),
                child: const IrisCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FractionallySizedBox(
                        widthFactor: 0.6,
                        child: IrisSkeleton(height: 16),
                      ),
                      SizedBox(height: 8),
                      FractionallySizedBox(
                        widthFactor: 0.35,
                        child: IrisSkeleton(height: 12),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    ];
  }

  /// The search field, then the rows or what the search found.
  List<Widget> _rows(BuildContext context, ConversationPage page) {
    final gutter = context.window.gutter;
    final list = [...page.items, ...more];
    if (list.isEmpty && !searchOpen) {
      return [
        Padding(
          padding: EdgeInsets.fromLTRB(gutter, 0, gutter, IrisSpace.md),
          child: const IrisCard(
            child: IrisEmptyState(
              title: 'No conversations yet',
              message:
                  'Start one below. It will show here and in every other '
                  'client of this agent.',
            ),
          ),
        ),
      ];
    }
    final hasMore = list.length < page.total;
    final now = this.now;
    final open = onOpen;
    final next = onMore;
    final searching = search.text.trim().isNotEmpty;
    final byId = {...fetchedPins, for (final c in list) c.id: c};
    final pinnedRows = [
      for (final id in pins)
        if (byId[id] != null) byId[id]!,
    ];
    // A running chat keeps its place; its card is lit instead.
    final recentRows = [
      for (final c in list)
        if (!pins.contains(c.id)) c,
    ];

    return [
      if (profileNames.length > 1 && searchOpen)
        Padding(
          padding: EdgeInsets.fromLTRB(gutter, 0, gutter, IrisSpace.sm),
          child: SearchScopeBar(scope: scope, onChanged: onScope),
        ),
      if (searching)
        ..._searchItems(context, gutter, list, open)
      else if (searchOpen)
        Padding(
          padding: EdgeInsets.fromLTRB(gutter, IrisSpace.sm, gutter, 0),
          child: RecentSearchChips(
            queries: recent,
            onPick: onRecent,
            onClear: onClearRecent,
          ),
        )
      else ...[
        ..._section(
          context,
          gutter,
          'Pinned',
          pinnedRows,
          now,
          open,
          pinned: true,
          firstLabel: stageLabel,
        ),
        ..._section(
          context,
          gutter,
          'Recent',
          recentRows,
          now,
          open,
          cardsBefore: pinnedRows.length,
          firstLabel: stageLabel && pinnedRows.isEmpty,
        ),
        if (hasMore)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: IrisSpace.md),
            child: Center(
              child: IrisButton(
                label: 'Show more',
                tone: IrisButtonTone.ghost,
                busy: loadingMore,
                // The server no longer counts what was archived here.
                onPressed: next == null
                    ? null
                    : () => next(
                        list.length -
                            list.where((row) => gone.contains(row.id)).length,
                      ),
              ),
            ),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(gutter, 24, gutter, 0),
          child: IrisSettingsGroup(
            children: [
              IrisSettingsRow(
                label: 'Archived',
                icon: Icons.archive_outlined,
                onTap: onArchived,
              ),
            ],
          ),
        ),
      ],
    ];
  }

  /// A labelled run of rows; nothing at all when [rows] is empty, so Pinned
  /// and Live only show when there is something to show.
  List<Widget> _section(
    BuildContext context,
    double gutter,
    String label,
    List<ConversationSummary> rows,
    DateTime now,
    ValueChanged<ConversationSummary>? open, {
    bool pinned = false,
    int cardsBefore = 0,
    bool firstLabel = false,
  }) {
    if (rows.isEmpty) return const [];
    // The first four cards on home rise in launch slots 3 to 6.
    Widget staged(int card, Widget child) =>
        card < 4 ? EntranceRise(index: 3 + card, child: child) : child;
    final heading = Padding(
      padding: EdgeInsets.fromLTRB(gutter, 24, gutter, 10),
      child: IrisLabel(label, color: context.palette.inkMuted),
    );
    return [
      if (firstLabel) EntranceRise(index: 2, child: heading) else heading,
      for (final (i, conversation) in rows.indexed)
        KeyedSubtree(
          key: ValueKey(conversation.id),
          child: staged(
            cardsBefore + i,
            Leaving(
              gone: gone.contains(conversation.id),
              child: Padding(
                padding: EdgeInsets.fromLTRB(gutter, 0, gutter, _cardGap),
                child: Builder(
                  builder: (card) => ConversationRow(
                    title: titles[conversation.id] ?? conversation.title,
                    subtitle: _subtitle(conversation, now),
                    pinned: pinned,
                    lifted: lifted == conversation.id,
                    live: live[conversation.id],
                    onTap: switch ((onOpenCard, open)) {
                      (final grow?, _) => () {
                        final box = card.findRenderObject()! as RenderBox;
                        grow(
                          conversation,
                          box.localToGlobal(Offset.zero) & box.size,
                        );
                      },
                      (null, final open?) => () => open(conversation),
                      _ => null,
                    },
                    onLongPress: onActions == null
                        ? null
                        : () => onActions!(conversation),
                  ),
                ),
              ),
            ),
          ),
        ),
    ];
  }

  /// What shows under the field while a query is typed: the server's hits
  /// once they arrive, the loaded rows that match until then, and what went
  /// wrong if the server could not be asked.
  List<Widget> _searchItems(
    BuildContext context,
    double gutter,
    List<ConversationSummary> list,
    ValueChanged<ConversationSummary>? open,
  ) {
    final palette = context.palette;
    final type = context.type;
    final hits = serverHits?.value;
    final failed = serverHits?.hasError ?? false;
    // What was archived or renamed here counts, ahead of the server's view.
    final local = localMatches([
      for (final row in list)
        if (!gone.contains(row.id))
          if (titles[row.id] case final title?)
            ConversationSummary(
              id: row.id,
              title: title,
              startedAt: row.startedAt,
              messageCount: row.messageCount,
              source: row.source,
              profile: row.profile,
            )
          else
            row,
    ], search.text);
    final shown = hits == null
        ? const <SearchHit>[]
        : [
            for (final hit in hits)
              if (!hit.archived && !gone.contains(hit.storedId)) hit,
          ];
    final rows = hits == null
        ? <Widget>[
            for (final conversation in local)
              Padding(
                key: ValueKey('local-${conversation.id}'),
                padding: EdgeInsets.fromLTRB(gutter, 0, gutter, _cardGap),
                child: ConversationRow(
                  title: conversation.title,
                  subtitle: _subtitle(conversation, now),
                  onTap: open == null ? null : () => open(conversation),
                ),
              ),
          ]
        : _hitRows(context, gutter, shown);
    final settled = hits != null || failed;
    final matches = shown.fold<int>(0, (sum, hit) => sum + hit.matches);
    return [
      if (hits != null && shown.isNotEmpty)
        Padding(
          padding: EdgeInsets.fromLTRB(
            gutter,
            IrisSpace.sm,
            gutter,
            IrisSpace.sm,
          ),
          child: IrisLabel(
            '${shown.length} ${shown.length == 1 ? 'chat' : 'chats'} · '
            '$matches ${matches == 1 ? 'match' : 'matches'}',
            color: palette.inkFaint,
          ),
        ),
      if (failed)
        Padding(
          padding: EdgeInsets.fromLTRB(
            gutter,
            IrisSpace.xs,
            gutter,
            IrisSpace.sm,
          ),
          child: Text(
            "Couldn't search the server",
            style: type.caption.copyWith(color: palette.inkMuted),
          ),
        ),
      // The local matches give way to the server's hits with a cross-fade
      // rather than a swap.
      AnimatedSwitcher(
        duration: context.reduceMotion ? Duration.zero : IrisDurations.normal,
        switchInCurve: IrisCurves.standard,
        child: Column(
          key: ValueKey(hits != null),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: rows,
        ),
      ),
      if (hits != null && profileNames.length > 1)
        Padding(
          padding: EdgeInsets.fromLTRB(
            gutter,
            IrisSpace.sm,
            gutter,
            IrisSpace.sm,
          ),
          child: Text(
            scope == SearchScope.all
                ? 'Searched ${profileNames.join(', ')}.'
                : 'Searching $currentProfile only. Switch to All profiles to '
                      'include '
                      '${profileNames.where((n) => n != currentProfile).join(', ')}.',
            style: type.caption.copyWith(color: palette.inkFaint),
          ),
        ),
      if (rows.isEmpty && (settled || local.isEmpty))
        Padding(
          padding: const EdgeInsets.symmetric(vertical: IrisSpace.xl),
          child: Column(
            children: [
              const IrisOrb(state: AgentState.rest, size: 72, glow: false),
              const SizedBox(height: IrisSpace.md),
              Text(
                'No chats mention \u2018${search.text.trim()}\u2019.',
                textAlign: TextAlign.center,
                style: type.body.copyWith(
                  fontSize: 17,
                  fontWeight: FontWeight.w500,
                  color: palette.ink,
                ),
              ),
              const SizedBox(height: IrisSpace.xs),
              Text(
                'Try fewer words or a different spelling.',
                textAlign: TextAlign.center,
                style: type.caption.copyWith(color: palette.inkMuted),
              ),
            ],
          ),
        ),
    ];
  }

  /// One row per hit, with a profile heading before each profile's first hit
  /// when the search covers every profile.
  List<Widget> _hitRows(
    BuildContext context,
    double gutter,
    List<SearchHit> shown,
  ) {
    final palette = context.palette;
    final rows = <Widget>[];
    // The merge is newest first across profiles, so they can alternate: each
    // profile's hits are gathered under one heading, the profile with the
    // newest hit first.
    final ordered = scope == SearchScope.all
        ? [
            for (final name in {for (final hit in shown) hit.profile})
              for (final hit in shown)
                if (hit.profile == name) hit,
          ]
        : shown;
    String? lastProfile;
    for (final found in ordered) {
      if (scope == SearchScope.all &&
          found.profile != null &&
          found.profile != lastProfile) {
        rows.add(
          Padding(
            key: ValueKey('heading-${found.profile}'),
            padding: EdgeInsets.fromLTRB(
              gutter,
              IrisSpace.md,
              gutter,
              IrisSpace.xs,
            ),
            // Its own node, so a screen reader hears it as a heading rather
            // than run into the hit before it.
            child: Semantics(
              container: true,
              header: true,
              child: IrisLabel(found.profile!, color: palette.inkFaint),
            ),
          ),
        );
      }
      lastProfile = found.profile;
      final title = titles[found.storedId] ?? found.title;
      rows.add(
        Padding(
          key: ValueKey('hit-${found.profile}-${found.storedId}'),
          padding: EdgeInsets.fromLTRB(gutter, 0, gutter, IrisSpace.xs),
          child: SearchHitRow(
            query: search.text,
            now: now,

            pinned: pins.contains(found.storedId),
            hit: SearchHit(
              storedId: found.storedId,
              title: title,
              snippet: found.snippet,
              lastActive: found.lastActive,
              messageCount: found.messageCount,
              matches: found.matches,
              profile: found.profile,
            ),
            onTap: onOpenHit == null
                ? null
                : () => onOpenHit!(
                    found,
                    ConversationSummary(
                      id: found.storedId,
                      title: title,
                      profile: found.profile,
                    ),
                  ),
          ),
        ),
      );
    }
    return rows;
  }

  /// The composer's height, its gap to the screen edge and a card's gap, so
  /// the last row clears it. The bottom safe area is added where it is used.
  static const double _barClearance = 56 + 22 + 24;

  /// The space between two cards.
  static const double _cardGap = 12;
}
