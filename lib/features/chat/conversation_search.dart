/// Finding a conversation from home: a field above the list, and rows for
/// what the server's full-text search found.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/result.dart';
import '../../data/chat/chat_models.dart';
import '../../design/components/glass.dart';
import '../../design/components/primitives.dart';
import '../../design/components/segmented.dart';
import '../../design/theme/iris_theme.dart';
import '../../design/tokens/metrics.dart';
import '../../design/tokens/motion.dart';
import 'relative_time.dart';

/// The server's hits for a query, one per conversation.
final conversationSearchProvider = FutureProvider.autoDispose
    .family<List<SearchHit>, String>((ref, query) async {
      final chat = await ref.watch(activeChatProvider.future);
      if (chat == null) return const [];
      return switch (await chat.search(query)) {
        Ok(:final value) => value,
        Err(:final failure) => throw failure,
      };
    });

/// What a home search covers.
enum SearchScope {
  here('This profile'),
  all('All profiles');

  const SearchScope(this.label);
  final String label;
}

final searchScopeProvider = NotifierProvider<SearchScopeState, SearchScope>(
  SearchScopeState.new,
);

class SearchScopeState extends Notifier<SearchScope> {
  @override
  SearchScope build() => SearchScope.here;

  void select(SearchScope scope) => state = scope;
}

/// The hits for a query across every profile on the server, labelled by
/// profile.
final crossProfileSearchProvider = FutureProvider.autoDispose
    .family<List<SearchHit>, String>((ref, query) async {
      final chat = await ref.watch(activeChatProvider.future);
      if (chat == null) return const [];
      final names = [
        for (final profile
            in ref.watch(profilesProvider).value ?? const <AgentProfile>[])
          profile.name,
      ];
      final profiles = names.isEmpty
          ? [ref.read(activeProfileProvider)]
          : names;
      return switch (await chat.searchAcross(query, profiles)) {
        Ok(:final value) => value,
        Err(:final failure) => throw failure,
      };
    });

/// The loaded rows whose title holds [query], ignoring case: shown the
/// moment someone types, before the server is asked.
List<ConversationSummary> localMatches(
  List<ConversationSummary> rows,
  String query,
) {
  final needle = query.trim().toLowerCase();
  if (needle.isEmpty) return rows;
  return [
    for (final row in rows)
      if (row.title.toLowerCase().contains(needle)) row,
  ];
}

/// The frosted field that takes the top bar's place while search is open, and
/// the Cancel that closes it.
class SearchField extends StatelessWidget {
  const SearchField({
    required this.controller,
    required this.focusNode,
    required this.searching,
    required this.onCancel,
    super.key,
  });

  final TextEditingController controller;
  final FocusNode focusNode;

  /// The server is being asked; a thin line runs under the field.
  final bool searching;

  /// Closes search and puts the list back.
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final type = context.type;
    // Clear and Cancel are part of the field: they keep the keyboard.
    return TextFieldTapRegion(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: IrisGlassBox(
                  frosted: true,
                  borderRadius: const BorderRadius.all(IrisRadius.full),
                  padding: const EdgeInsets.symmetric(horizontal: IrisSpace.md),
                  child: SizedBox(
                    height: IrisSize.control,
                    child: Row(
                      children: [
                        Icon(
                          Icons.search,
                          size: IrisSize.iconSmall,
                          color: palette.inkMuted,
                        ),
                        const SizedBox(width: IrisSpace.sm),
                        Expanded(
                          child: Semantics(
                            textField: true,
                            label: 'Search conversations',
                            child: Stack(
                              alignment: Alignment.centerLeft,
                              children: [
                                // The hint is drawn underneath in the same
                                // metrics, as IrisField does, so it lines up with
                                // the first typed character.
                                Positioned.fill(
                                  child: IgnorePointer(
                                    child:
                                        ValueListenableBuilder<
                                          TextEditingValue
                                        >(
                                          valueListenable: controller,
                                          builder: (context, value, _) => Align(
                                            alignment: Alignment.centerLeft,
                                            child: Opacity(
                                              opacity: value.text.isEmpty
                                                  ? 1
                                                  : 0,
                                              child: Text(
                                                'Search conversations',
                                                style: type.body.copyWith(
                                                  color: palette.inkFaint,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                  ),
                                ),
                                EditableText(
                                  controller: controller,
                                  focusNode: focusNode,
                                  style: type.body.copyWith(color: palette.ink),
                                  cursorColor: palette.ink,
                                  backgroundCursorColor: palette.inkFaint,
                                  selectionColor: palette.ink.withValues(
                                    alpha: .22,
                                  ),
                                  textInputAction: TextInputAction.search,
                                ),
                              ],
                            ),
                          ),
                        ),
                        ValueListenableBuilder<TextEditingValue>(
                          valueListenable: controller,
                          builder: (context, value, _) => value.text.isEmpty
                              ? const SizedBox.shrink()
                              // Its own semantics node, so it is not folded into
                              // the list's.
                              : Semantics(
                                  container: true,
                                  child: IrisPressable(
                                    onTap: controller.clear,
                                    semanticLabel: 'Clear search',
                                    child: Icon(
                                      Icons.close,
                                      size: IrisSize.iconSmall,
                                      color: palette.inkMuted,
                                    ),
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              IrisPressable(
                onTap: onCancel,
                semanticLabel: 'Cancel',
                child: Padding(
                  padding: const EdgeInsets.only(left: IrisSpace.md),
                  child: ExcludeSemantics(
                    child: Text(
                      'Cancel',
                      style: type.body.copyWith(
                        fontSize: 15,
                        color: palette.ink,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          SizedBox(
            height: 2,
            child: AnimatedOpacity(
              opacity: searching ? 1 : 0,
              duration: context.reduceMotion
                  ? Duration.zero
                  : IrisDurations.quick,
              child: searching && !context.reduceMotion
                  ? LinearProgressIndicator(
                      minHeight: 1.5,
                      color: palette.ink,
                      backgroundColor: const Color(0x00000000),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ],
      ),
    );
  }
}

/// A conversation the search found: a card with its title, the matching
/// snippet and when it was. Matches are underlined, never coloured.
class SearchHitRow extends StatelessWidget {
  const SearchHitRow({
    required this.hit,
    required this.onTap,
    this.query = '',
    this.now,
    this.pinned = false,
    super.key,
  });

  final SearchHit hit;
  final VoidCallback? onTap;

  /// What was searched for, to mark in the title.
  final String query;

  /// For the relative time; without it the time is left out.
  final DateTime? now;
  final bool pinned;

  static const _underline = TextStyle(decoration: TextDecoration.underline);

  bool get _matchesTitle {
    final needle = query.trim().toLowerCase();
    return needle.isNotEmpty && hit.title.toLowerCase().contains(needle);
  }

  List<TextSpan> _title() {
    final needle = query.trim().toLowerCase();
    final title = hit.title;
    final at = needle.isEmpty ? -1 : title.toLowerCase().indexOf(needle);
    if (at < 0) return [TextSpan(text: title)];
    return [
      TextSpan(text: title.substring(0, at)),
      TextSpan(
        text: title.substring(at, at + needle.length),
        style: _underline,
      ),
      TextSpan(text: title.substring(at + needle.length)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final type = context.type;
    final meta = [
      if (hit.lastActive != null && now != null)
        relativeTime(hit.lastActive!, now!),
      '${hit.matches} ${hit.matches == 1 ? 'match' : 'matches'}',
      if (pinned) 'pinned',
    ].join(' · ');
    final titleStyle = type.body.copyWith(
      fontSize: 16,
      fontWeight: FontWeight.w500,
      color: palette.ink,
    );
    return IrisPressable(
      onTap: onTap,
      semanticLabel: hit.title,
      ensureTapTarget: false,
      child: IrisCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_matchesTitle)
              Text.rich(
                TextSpan(children: _title()),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: titleStyle,
              )
            else
              Text(
                hit.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: titleStyle,
              ),
            if (hit.snippet.isNotEmpty) ...[
              const SizedBox(height: IrisSpace.xxs),
              Text.rich(
                TextSpan(
                  children: [
                    for (final run in hit.snippet)
                      TextSpan(
                        text: run.text,
                        style: run.matched
                            ? const TextStyle(
                                decoration: TextDecoration.underline,
                              )
                            : null,
                      ),
                  ],
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: type.caption.copyWith(color: palette.inkMuted),
              ),
            ],
            const SizedBox(height: IrisSpace.xs),
            Text(meta, style: type.caption.copyWith(color: palette.inkMuted)),
          ],
        ),
      ),
    );
  }
}

/// Under an empty, focused field: the last searches as chips, newest first,
/// with Clear, and what a search covers.
class RecentSearchChips extends StatelessWidget {
  const RecentSearchChips({
    required this.queries,
    required this.onPick,
    required this.onClear,
    super.key,
  });

  final List<String> queries;
  final ValueChanged<String> onPick;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final type = context.type;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (queries.isNotEmpty) ...[
          Row(
            children: [
              Expanded(
                child: IrisLabel('Recent searches', color: palette.inkFaint),
              ),
              IrisPressable(
                onTap: onClear,
                semanticLabel: 'Clear recent searches',
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: IrisSpace.xs),
                  child: Text(
                    'Clear',
                    style: type.caption.copyWith(color: palette.inkMuted),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: IrisSpace.sm),
          Wrap(
            spacing: IrisSpace.sm,
            runSpacing: IrisSpace.sm,
            children: [
              for (final query in queries)
                IrisPressable(
                  onTap: () => onPick(query),
                  semanticLabel: 'Search $query',
                  ensureTapTarget: false,
                  child: IrisGlassBox(
                    borderRadius: const BorderRadius.all(IrisRadius.full),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: SizedBox(
                      height: 40,
                      child: Center(
                        widthFactor: 1,
                        child: ExcludeSemantics(
                          child: Text(
                            query,
                            style: type.body.copyWith(
                              fontSize: 15,
                              color: palette.ink,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: IrisSpace.md),
        ],
        Text(
          'Searches titles and messages on this server, including archived '
          'chats.',
          style: type.caption.copyWith(color: palette.inkMuted),
        ),
      ],
    );
  }
}

/// "This profile | All profiles", under the search field.
class SearchScopeBar extends StatelessWidget {
  const SearchScopeBar({
    required this.scope,
    required this.onChanged,
    super.key,
  });

  final SearchScope scope;
  final ValueChanged<SearchScope> onChanged;

  @override
  Widget build(BuildContext context) => IrisSegmented<SearchScope>(
    values: SearchScope.values,
    selected: scope,
    labelOf: (value) => value.label,
    onChanged: onChanged,
  );
}
