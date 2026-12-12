/// The page shell.
///
/// Every screen in Iris sits in one of these, because the things it handles are
/// exactly the things that are invisible until they are wrong: content under
/// the notch, a composer behind the keyboard, a scroll view that ends beneath
/// the home indicator, a back gesture that does nothing.
///
/// Flutter's `SafeArea` covers a third of that. The rest, particularly the
/// distinction between the keyboard inset and the home-indicator inset, has to
/// be handled deliberately.
library;

import 'package:flutter/widgets.dart';

import '../components/offline_line.dart';
import '../theme/iris_theme.dart';
import '../tokens/motion.dart';
import 'adaptive.dart';

/// A screen.
class IrisScaffold extends StatelessWidget {
  const IrisScaffold({
    required this.body,
    this.header,
    this.footer,
    this.onBack,
    this.resizeForKeyboard = true,
    this.showsOfflineLine = true,
    this.overlayHeader = false,
    this.headerExtent,
    this.overlayFooter = false,
    this.footerExtent,
    super.key,
  });

  final Widget body;

  /// Pinned above [body], below the status bar.
  final Widget? header;

  /// Pinned below [body], above the home indicator. The composer lives here.
  ///
  /// Kept out of the scroll view deliberately: a composer that scrolls away is
  /// a composer you have to hunt for while the agent is mid-run.
  final Widget? footer;

  /// Invoked by the system back gesture and by a header's back control.
  ///
  /// Wiring both to one callback is what keeps Android's predictive back and
  /// iOS's edge swipe behaving identically without either being special-cased
  /// at the call site.
  final VoidCallback? onBack;

  /// Whether [footer] rises above the keyboard. True for anything with an
  /// input; false for a static action bar, which should stay put.
  final bool resizeForKeyboard;

  /// Whether the "Offline · saved …" line sits under [header]. True for every
  /// screen that shows the server's data; false for the screens that explain
  /// the link themselves.
  final bool showsOfflineLine;

  /// Whether [header] floats over a body that fills the screen, so the body
  /// can scroll under it. The header then takes the status-bar inset itself
  /// (it may want to frost under the clock) and the body pads for it, using
  /// [headerExtent].
  final bool overlayHeader;

  /// Receives the height of the floating header and the offline line under
  /// it, for a body that must start below them. Only used with
  /// [overlayHeader].
  final ValueNotifier<double>? headerExtent;

  /// Whether [footer] floats over a body that reaches the bottom of the screen,
  /// the mirror of [overlayHeader]. The body pads for it with [footerExtent].
  final bool overlayFooter;

  /// Receives the height of the floating footer, the keyboard or home-indicator
  /// inset included.
  final ValueNotifier<double>? footerExtent;

  @override
  Widget build(BuildContext context) {
    final window = IrisWindow.of(context);

    if (overlayHeader && header != null) {
      return _scaffold(
        context,
        Stack(
          children: [
            Positioned.fill(
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                // Only a footer consumes the bottom inset; without one the body needs it.
                removeBottom: footer != null,
                child: overlayFooter
                    ? body
                    : Column(
                        children: [
                          Expanded(child: body),
                          if (footer case final footer?)
                            _footer(context, footer),
                        ],
                      ),
              ),
            ),
            if (overlayFooter && footer != null)
              _floatingFooter(context, footer!),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: _ExtentReporter(
                extent: headerExtent,
                child: Column(
                  children: [
                    header!,
                    if (showsOfflineLine) const OfflineLine(),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    final floating = overlayFooter && footer != null;
    final area = MediaQuery.removePadding(
      context: context,
      // The header and footer have already accounted for these; leaving
      // them in would pad the body a second time.
      removeTop: header != null,
      removeBottom: footer != null,
      child: body,
    );

    Widget content = Column(
      children: [
        if (header case final header?)
          // The header consumes the status-bar inset itself so its background
          // extends under the clock rather than leaving a stripe of bare page.
          Padding(
            padding: EdgeInsets.only(top: window.safeArea.top),
            child: header,
          ),
        if (showsOfflineLine) const OfflineLine(),
        Expanded(
          child: floating
              ? Stack(
                  children: [
                    Positioned.fill(child: area),
                    _floatingFooter(context, footer!),
                  ],
                )
              : area,
        ),
        if (footer case final footer? when !floating) _footer(context, footer),
      ],
    );

    if (header == null) {
      content = Padding(
        padding: EdgeInsets.only(top: window.safeArea.top),
        child: content,
      );
    }

    return _scaffold(context, content);
  }

  Widget _floatingFooter(BuildContext context, Widget footer) => Positioned(
    left: 0,
    right: 0,
    bottom: 0,
    child: _ExtentReporter(
      extent: footerExtent,
      child: _footer(context, footer),
    ),
  );

  Widget _footer(BuildContext context, Widget footer) {
    final window = IrisWindow.of(context);
    return AnimatedPadding(
      duration: context.reduceMotion ? Duration.zero : IrisDurations.normal,
      curve: IrisCurves.standard,
      padding: EdgeInsets.only(
        // Either the keyboard or the home indicator, never both: when the
        // keyboard is up it covers the home indicator, and adding the two
        // leaves a visible gap under the composer.
        bottom: resizeForKeyboard && window.keyboardVisible
            ? window.keyboardInset
            : window.safeArea.bottom,
      ),
      child: footer,
    );
  }

  Widget _scaffold(BuildContext context, Widget content) {
    return PopScope(
      canPop: onBack == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) onBack?.call();
      },
      child: DecoratedBox(decoration: context.iris.glass.page, child: content),
    );
  }
}

/// Reports its child's height after each layout, so a body can pad for a
/// floating header whose height changes (text size, the offline line).
class _ExtentReporter extends StatefulWidget {
  const _ExtentReporter({required this.extent, required this.child});

  final ValueNotifier<double>? extent;
  final Widget child;

  @override
  State<_ExtentReporter> createState() => _ExtentReporterState();
}

class _ExtentReporterState extends State<_ExtentReporter> {
  void _measure() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final box = context.findRenderObject();
      final extent = widget.extent;
      if (box is RenderBox && box.hasSize && extent != null) {
        if (extent.value != box.size.height) extent.value = box.size.height;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    _measure();
    return NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        _measure();
        return false;
      },
      child: SizeChangedLayoutNotifier(child: widget.child),
    );
  }
}

/// A scroll view that ends above the home indicator rather than under it.
///
/// The last message in a transcript sitting behind the home bar is the kind of
/// thing that never shows up in a screenshot and is obvious the moment someone
/// scrolls to the bottom on a real phone.
class IrisScrollView extends StatelessWidget {
  const IrisScrollView({
    required this.slivers,
    this.controller,
    this.reverse = false,
    super.key,
  });

  final List<Widget> slivers;
  final ScrollController? controller;

  /// Transcripts scroll from the bottom, so new output appears where the eye
  /// already is.
  final bool reverse;

  @override
  Widget build(BuildContext context) {
    final window = IrisWindow.of(context);
    return CustomScrollView(
      controller: controller,
      reverse: reverse,
      slivers: [
        ...slivers,
        SliverToBoxAdapter(
          child: SizedBox(
            height: window.keyboardVisible
                ? window.keyboardInset
                : window.safeArea.bottom,
          ),
        ),
      ],
    );
  }
}
