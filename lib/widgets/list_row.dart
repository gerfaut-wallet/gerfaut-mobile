import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme/tokens.dart';
import 'focus_ring.dart';
import 'word_glyph.dart';

/// A row of a list that opens something: a transaction, a coin.
///
/// The whole row is one button, at least 48 dp high, read as one
/// sentence ([label]) rather than piece by piece: what is drawn inside
/// is excluded from the semantics tree, so a masked amount is only ever
/// heard through the words [label] puts in its place. A keyboard or
/// D-pad focus draws the ring just inside the row's edge, where the
/// scrolling list cannot clip it.
class ListRow extends StatelessWidget {
  const ListRow({
    super.key,
    required this.label,
    required this.onTap,
    required this.child,
  });

  /// The row's whole sentence, read once.
  final String label;
  final VoidCallback onTap;
  final Widget child;

  /// 16 across, 6 down: a stacked amount (about 33 dp) sits in the
  /// 48 dp floor without raising it.
  static const EdgeInsets padding = EdgeInsets.symmetric(
    horizontal: GerfautSpacing.md,
    vertical: 6,
  );

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: FocusRing(
        radius: 0,
        gap: 0,
        child: InkWell(
          onTap: onTap,
          focusColor: Colors.transparent,
          child: Container(
            constraints: const BoxConstraints(minHeight: GerfautTouch.target),
            padding: padding,
            child: child,
          ),
        ),
      ),
    );
  }
}

/// The chevron at the end of a row that opens a detail: visible at
/// rest, at 60 % of the muted text, so the row reads as one that opens.
class ListRowChevron extends StatelessWidget {
  const ListRowChevron({super.key});

  static const double size = 16;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    return WordGlyph(
      LucideIcons.chevronRight,
      size: size,
      color: tokens.textMuted.withValues(alpha: 0.6),
    );
  }
}
