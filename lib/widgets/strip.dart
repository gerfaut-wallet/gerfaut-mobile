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
            Strip(
              place: StripPlace.head,
              padding: const EdgeInsets.symmetric(
                horizontal: GerfautSpacing.md,
                vertical: GerfautSpacing.sm,
              ),
              child: head,
            ),
            for (final (index, row) in rows.indexed) ...[
              if (index > 0)
                Divider(height: 1, thickness: 1, color: tokens.rule),
              row,
            ],
            if (foot != null)
              Strip(
                place: StripPlace.foot,
                padding: const EdgeInsets.symmetric(
                  horizontal: GerfautSpacing.md,
                ),
                child: Align(alignment: Alignment.centerLeft, child: foot),
              ),
          ],
        ),
      ),
    );
  }
}

/// The band that names the rows under it, in a long list: the month of
/// the transactions that follow. A heading for a screen reader, so a
/// swipe goes from month to month.
class ListBand extends StatelessWidget {
  const ListBand(this.label, {super.key, this.scale});

  final String label;

  /// Its days at a glance, at the far end of the line: under the label
  /// when a large text size leaves it no room beside.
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
            if (scale == null) {
              return Align(alignment: Alignment.centerLeft, child: name);
            }
            if (!fitsLine(
              label,
              room,
              tokens.label,
              MediaQuery.textScalerOf(context),
            )) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  name,
                  const SizedBox(height: GerfautSpacing.xs),
                  ExcludeSemantics(child: scale),
                ],
              );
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
