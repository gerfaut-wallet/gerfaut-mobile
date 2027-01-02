import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import 'buttons.dart';
import 'fitted_text.dart';
import 'graduation.dart';
import 'section_card.dart';

/// Where a [Strip] sits: its rule and its rounded corners follow.
enum StripPlace {
  /// Between two rows.
  inside,

  /// Under the row it belongs to: no rule between the two, so it is not
  /// read as the head of the next one.
  under,

  /// The first thing in a card, over its rows.
  head,

  /// The last thing in a card.
  foot,
}

/// The ruled band of the app, on the recessed tone: at the foot of a
/// card what goes with the figure or the setting above it, at its head
/// the name of the rows below. Never a second card. It runs from edge to
/// edge of what holds it.
class Strip extends StatelessWidget {
  const Strip({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(
      horizontal: GerfautSpacing.md,
      vertical: GerfautSpacing.gutter,
    ),
    this.place = StripPlace.inside,
  });

  final Widget child;
  final EdgeInsets padding;
  final StripPlace place;

  /// The corner inside a card's hairline.
  static const Radius inner = Radius.circular(GerfautRadius.lg - 1);

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    // The rule is a child rather than a border: a border on one side
    // cannot follow rounded corners.
    final rule = Divider(height: 1, thickness: 1, color: tokens.rule);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.strip,
        borderRadius: switch (place) {
          StripPlace.inside || StripPlace.under => BorderRadius.zero,
          StripPlace.head => const BorderRadius.vertical(top: inner),
          StripPlace.foot => const BorderRadius.vertical(bottom: inner),
        },
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (place == StripPlace.inside || place == StripPlace.foot) rule,
          TintedSurface.strip(
            child: Padding(padding: padding, child: child),
          ),
          if (place == StripPlace.head) rule,
        ],
      ),
    );
  }
}

/// A card of rows under the band that names them, parted by hairlines:
/// one frame for the list, never a card per row.
class Register extends StatelessWidget {
  const Register({
    super.key,
    required this.head,
    required this.rows,
    this.foot,
  });

  final Widget head;
  final List<Widget> rows;

  /// What unfolds the rest of the rows.
  final Widget? foot;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    return Container(
      decoration: SectionCard.frame(tokens),
      child: ClipRRect(
        // What a row paints follows the frame's corners.
        borderRadius: const BorderRadius.all(Strip.inner),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            _RegisterHead(child: head),
            for (final (index, row) in rows.indexed) ...[
              if (index > 0)
                Divider(height: 1, thickness: 1, color: tokens.rule),
              row,
            ],
            if (foot != null) _RegisterFoot(child: foot!),
          ],
        ),
      ),
    );
  }
}

/// A [Register] among the slivers of a page, for rows that can run into
/// the hundreds: each is built as it comes on screen. It looks the same.
class SliverRegister extends StatelessWidget {
  const SliverRegister({
    super.key,
    required this.head,
    required this.rowCount,
    required this.rowBuilder,
    this.foot,
  });

  final Widget head;
  final int rowCount;
  final Widget Function(int index) rowBuilder;

  /// What unfolds the rest of the rows.
  final Widget? foot;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    return DecoratedSliver(
      decoration: SectionCard.frame(tokens),
      sliver: SliverPadding(
        // Inside the hairline.
        padding: const EdgeInsets.all(1),
        sliver: SliverMainAxisGroup(
          slivers: [
            SliverToBoxAdapter(
              // One stop for a screen reader, as each row is.
              child: Semantics(
                container: true,
                child: _RegisterHead(child: head),
              ),
            ),
            SliverList.separated(
              itemCount: rowCount,
              separatorBuilder: (_, _) =>
                  Divider(height: 1, thickness: 1, color: tokens.rule),
              itemBuilder: (_, index) {
                final row = rowBuilder(index);
                if (foot != null || index < rowCount - 1) return row;
                // What the last row paints follows the frame's corners.
                return ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    bottom: Strip.inner,
                  ),
                  child: row,
                );
              },
            ),
            if (foot != null)
              SliverToBoxAdapter(child: _RegisterFoot(child: foot!)),
          ],
        ),
      ),
    );
  }
}

class _RegisterHead extends StatelessWidget {
  const _RegisterHead({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Strip(
    place: StripPlace.head,
    padding: const EdgeInsets.symmetric(
      horizontal: GerfautSpacing.md,
      vertical: GerfautSpacing.sm,
    ),
    child: child,
  );
}

class _RegisterFoot extends StatelessWidget {
  const _RegisterFoot({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Strip(
    place: StripPlace.foot,
    padding: const EdgeInsets.symmetric(horizontal: GerfautSpacing.md),
    child: Align(alignment: Alignment.centerLeft, child: child),
  );
}

/// The band that names the rows under it, in a long list: the month of
/// the transactions that follow. A heading for a screen reader, so a
/// swipe goes from month to month.
class ListBand extends StatelessWidget {
  const ListBand(this.label, {super.key, this.scale});

  final String label;

  /// Its days at a glance, at the far end of the line. The rows say the
  /// same: where a large text size leaves it no room beside the label, it
  /// goes, rather than push the first of them off a small screen.
  final Widget? scale;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.strip,
        border: Border.symmetric(horizontal: BorderSide(color: tokens.rule)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: GerfautSpacing.md,
          vertical: 6,
        ),
        child: LayoutBuilder(
          builder: (context, line) {
            final name = Semantics(
              header: true,
              child: Text(label, style: tokens.label),
            );
            final scale = this.scale;
            final room =
                line.maxWidth - DayScale.size.width - GerfautSpacing.md;
            if (scale == null ||
                !fitsLine(
                  label,
                  room,
                  tokens.label,
                  MediaQuery.textScalerOf(context),
                )) {
              return Align(alignment: Alignment.centerLeft, child: name);
            }
            return Row(
              children: [
                Expanded(child: name),
                ExcludeSemantics(child: scale),
              ],
            );
          },
        ),
      ),
    );
  }
}
