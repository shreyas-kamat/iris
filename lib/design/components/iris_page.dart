/// A settings-style page: a back button, a serif title, one grey line, then
/// its sections.
///
/// Every section page in settings, and any other screen shaped like one, is
/// built from this so they all open the same way: the page slides in on its
/// route, then its title, line and sections rise into place in turn, each a
/// little after the one above, so the eye reads them top to bottom.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../platform/iris_scaffold.dart';
import '../platform/platform_feel.dart';
import '../theme/iris_theme.dart';
import 'controls.dart';

/// A page with a serif title, an optional grey line under it, and sections.
class IrisPage extends StatelessWidget {
  const IrisPage({
    required this.title,
    this.lede,
    required this.children,
    this.onBack,
    super.key,
  });

  /// The page's one serif line.
  final String title;

  /// A sentence under the title saying what the page is for.
  final String? lede;

  /// Usually settings groups.
  final List<Widget> children;

  /// What back does. Null pops the route, which also leaves the edge swipe
  /// and the system back gesture working; a callback takes over both.
  final VoidCallback? onBack;

  static const double _margin = 16;
  static const double _titleSize = 40;
  static const double _belowBack = 18;
  static const double _belowTitle = 6;
  static const double _between = 24;

  @override
  Widget build(BuildContext context) {
    final type = context.type;
    final palette = context.palette;
    final items = <Widget>[
      Semantics(
        header: true,
        child: Text(title, style: type.serif.copyWith(fontSize: _titleSize)),
      ),
      if (lede case final lede?)
        Padding(
          padding: const EdgeInsets.only(top: _belowTitle),
          child: Text(
            lede,
            style: type.caption.copyWith(color: palette.inkMuted),
          ),
        ),
      for (final child in children)
        Padding(
          padding: const EdgeInsets.only(top: _between),
          child: child,
        ),
    ];

    return IrisScaffold(
      onBack: onBack,
      header: Padding(
        padding: const EdgeInsets.fromLTRB(_margin, 8, _margin, 0),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: IrisCircleButton(
            icon: Icons.arrow_back_ios_new,
            semanticLabel: 'Back',
            onPressed:
                onBack ?? () => unawaited(Navigator.of(context).maybePop()),
          ),
        ),
      ),
      body: IrisScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              _margin,
              _belowBack,
              _margin,
              32,
            ),
            sliver: _RisingList(items: items),
          ),
        ],
      ),
    );
  }
}

/// Items that rise 14 px and fade in on the Calm move spring, 35 ms apart,
/// starting 60 ms after the page appears.
///
/// One controller drives them all, each through its own interval, so there
/// are no timers to cancel and the whole entry is one animation. Under reduced
/// motion no controller runs and every item is simply there. The widget tree
/// is the same either way, so an item never loses its state when the entry
/// ends.
class _RisingList extends StatefulWidget {
  const _RisingList({required this.items});

  final List<Widget> items;

  @override
  State<_RisingList> createState() => _RisingListState();
}

class _RisingListState extends State<_RisingList>
    with SingleTickerProviderStateMixin {
  static const int _delayMs = 60;
  static const int _gapMs = 35;
  static const int _riseMs = 550;
  static const double _rise = 14;

  AnimationController? _entry;

  /// How many items the entry was timed for; any added later just appear.
  late final int _staged = widget.items.length;

  int get _totalMs => _delayMs + _gapMs * (_staged - 1) + _riseMs;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_entry != null || _staged == 0) return;
    if (MediaQuery.disableAnimationsOf(context)) return;
    _entry = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: _totalMs),
    )..forward();
  }

  @override
  void dispose() {
    _entry?.dispose();
    super.dispose();
  }

  Animation<double> _progressOf(int index) {
    final entry = _entry;
    if (entry == null || index >= _staged) return kAlwaysCompleteAnimation;
    final start = (_delayMs + _gapMs * index) / _totalMs;
    final end = (_delayMs + _gapMs * index + _riseMs) / _totalMs;
    return CurvedAnimation(
      parent: entry,
      curve: Interval(start, end, curve: IrisPageRoute.calmCurve),
    );
  }

  @override
  Widget build(BuildContext context) => SliverList.list(
    children: [
      for (final (index, item) in widget.items.indexed)
        _Rise(progress: _progressOf(index), child: item),
    ],
  );
}

class _Rise extends StatelessWidget {
  const _Rise({required this.progress, required this.child});

  final Animation<double> progress;
  final Widget child;

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: progress,
    child: AnimatedBuilder(
      animation: progress,
      builder: (context, child) => Transform.translate(
        offset: Offset(0, _RisingListState._rise * (1 - progress.value)),
        child: child,
      ),
      child: child,
    ),
  );
}
