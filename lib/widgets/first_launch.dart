import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import 'brand.dart';
import 'section_card.dart';

/// What can be watched, each with the shape people recognise it by.
const List<({String name, String sample})> _formats = [
  (name: 'Descriptor', sample: 'wpkh([…]xpub…/0/*)'),
  (name: 'Extended public key', sample: 'xpub… ypub… zpub…'),
  (name: 'Address', sample: 'bc1q… bc1p… 3… 1…'),
];

/// The first screen of an empty vault, the one place the app presents
/// itself: its name, what to do, and what it can be given, so nobody has
/// to open the form to learn whether what they hold will do. The action
/// waits at the bottom of the screen, where it always is.
class FirstLaunch extends StatelessWidget {
  const FirstLaunch({super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    // Centred while there is room, scrolled when there is none: a
    // short window, a large text size.
    return LayoutBuilder(
      builder: (context, room) => SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: GerfautSpacing.md),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: room.maxHeight),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const SizedBox(height: GerfautSpacing.lg),
              GerfautLockup(
                color: tokens.primary,
                width: 136,
                semanticLabel: 'Gerfaut',
              ),
              const SizedBox(height: GerfautSpacing.lg),
              Semantics(
                header: true,
                child: Text(
                  'No wallets yet',
                  style: tokens.h1,
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: GerfautSpacing.sm),
              Text(
                'Paste one, scan a QR code or open a file. Gerfaut watches '
                'it and never touches a private key.',
                style: tokens.bodySmall.copyWith(color: tokens.textMuted),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: GerfautSpacing.xl),
              const _Formats(),
              const SizedBox(height: GerfautSpacing.lg),
            ],
          ),
        ),
      ),
    );
  }
}

class _Formats extends StatelessWidget {
  const _Formats();

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    return Container(
      decoration: SectionCard.frame(tokens),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, format) in _formats.indexed) ...[
            if (index > 0) Divider(height: 1, thickness: 1, color: tokens.rule),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: GerfautSpacing.md,
                vertical: GerfautSpacing.gutter,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    format.name,
                    style: tokens.bodySmall.copyWith(
                      fontWeight: FontWeight.w500,
                      fontVariations: const [FontVariation('wght', 500)],
                    ),
                  ),
                  // A shape to recognise, not a value to read out.
                  ExcludeSemantics(
                    child: Text(
                      format.sample,
                      style: tokens.data.copyWith(color: tokens.textMuted),
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.fade,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
