import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// The margins of a page that is one scroll view: the same on every
/// side, and past its last line the room of the system's bar. The page
/// runs on behind that bar, so the [SafeArea] around it leaves the bottom
/// alone.
EdgeInsets pageInsets(BuildContext context) =>
    const EdgeInsets.all(GerfautSpacing.md) +
    EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom);

/// A page that is one scroll view, as a [ListView] with [pageInsets]
/// would be, for one that holds a list long enough to be built as it
/// comes on screen. A page over a foot gives its own [padding]: the foot
/// is what stands on the system's bar.
class SliverPage extends StatelessWidget {
  const SliverPage({super.key, required this.slivers, this.padding});

  final List<Widget> slivers;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) => CustomScrollView(
    slivers: [
      SliverPadding(
        padding: padding ?? pageInsets(context),
        sliver: SliverMainAxisGroup(slivers: slivers),
      ),
    ],
  );
}

/// A page that scrolls over an action held at its foot. A hairline parts
/// the two while something is left under the fold, and goes once the end
/// of the page shows.
class PinnedFoot extends StatefulWidget {
  const PinnedFoot({super.key, required this.page, required this.foot});

  /// The scroll view, or what stands in for it.
  final Widget page;
  final Widget foot;

  @override
  State<PinnedFoot> createState() => _PinnedFootState();
}

class _PinnedFootState extends State<PinnedFoot> {
  bool _more = false;

  bool _read(ScrollMetrics metrics) {
    // A field that scrolls inside the page says nothing of the page.
    if (metrics.axis == Axis.vertical) {
      final more = metrics.extentAfter > 0.5;
      if (more != _more) setState(() => _more = more);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: NotificationListener<ScrollMetricsNotification>(
            onNotification: (moved) => moved.depth == 0 && _read(moved.metrics),
            child: NotificationListener<ScrollUpdateNotification>(
              onNotification: (moved) =>
                  moved.depth == 0 && _read(moved.metrics),
              child: widget.page,
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: _more ? tokens.border : tokens.background),
            ),
          ),
          child: widget.foot,
        ),
      ],
    );
  }
}
