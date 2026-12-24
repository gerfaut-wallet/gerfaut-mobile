import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../src/format.dart';
import '../theme/tokens.dart';
import 'buttons.dart';
import 'word_glyph.dart';

/// How loud the note is allowed to be. One question decides it, and it
/// is never re-argued case by case:
///
/// - [alert] — red. **Only** when the user can lose funds or lose
///   privacy: an unexpected outflow, a server certificate that changed,
///   a link that hands their IP to an explorer operator, an unsigned
///   transaction they believe is ready. Red is the most expensive colour
///   of the system; every use too many makes it inaudible the day it
///   counts.
/// - [info] — amber. Everything else worth reading: information, a
///   convention, a benign consequence. A key that does not carry its
///   script type, an OP_RETURN in a transaction, a gap limit raised that
///   only applies to the next sync. Nothing is at risk; something is
///   simply good to know before going on.
/// - [neutral] — grey. A note that asks for nothing: one the person
///   silenced, still there for the way back, or a fact about the past.
///
/// A precision that changes no decision needs no panel at all: it is a
/// hint under the field, in the muted colour.
enum NoticeTone { alert, info, neutral }

/// A note about something else, in its own panel.
///
/// **A notice never lives inside the card it comments on.** A card
/// states what was recognized; a notice states what is not known.
/// Stacked in one frame they read as a single block of facts of equal
/// weight — which is how "This key carries no script type" once slipped
/// under "First address" in the same grey. Apart, one is scanned and the
/// other stops the eye.
///
/// Same anatomy in every tone: tinted surface, 1px border in the text
/// colour at 25% (the plain hairline in grey), radius 8, a 16px icon on the first line of text, the
/// message in `bodySmall` in the tone's colour. The tone is never the
/// only carrier: the text always says what is at stake on its own.
///
/// The panel itself never moves. A note that comes and goes on a page
/// that stays opens its place in an `OpeningPlace` around it, so what
/// follows moves down with it rather than in one jump.
class GerfautNotice extends StatelessWidget {
  const GerfautNotice({
    super.key,
    required this.tone,
    required this.message,
    this.hint,
    this.detail,
    this.icon,
    this.action,
    this.actionsBelow = false,
    this.liveRegion = false,
  });

  final NoticeTone tone;

  /// Wraps to as many lines as it needs.
  final String message;

  /// A quieter second line, when the note needs to say what to do about
  /// it as well as what it is. Muted, so the coloured line stays the
  /// one that is read first.
  final String? hint;

  /// A second line in another system's own words — a node's refusal,
  /// verbatim. Mono and selectable, because it is a string to compare
  /// and to quote, not prose of ours. Takes the place of [hint].
  final String? detail;

  /// A glyph in place of the tone's own, for a panel that names a
  /// specific kind of caution — the broadcast warnings pick one per
  /// kind. It never changes the tone: the colour still says how much
  /// this matters, the glyph only says what it is about.
  final IconData? icon;

  /// What to do about it, if anything: a button, a link. Centred
  /// on the panel because it answers the whole note, not its first line.
  final Widget? action;

  /// Puts [action] on a row of its own under the message, aligned to
  /// the end, instead of beside it. For a confirmation: the sentence
  /// takes the whole width instead of wrapping word by word against
  /// two buttons, and the buttons get the row a pair of them needs.
  final bool actionsBelow;

  /// Set it when the note appears in reaction to something the person
  /// just did, so a screen reader announces it instead of waiting to be
  /// walked into. Off for a note that was on the page all along: a
  /// region that announces itself on every rebuild is noise. A live
  /// note is its own node, so it is announced once when it appears and
  /// again only if its own words change. Its role, its message and its
  /// second line are that node's words, all three, so the announcement
  /// carries the whole note.
  final bool liveRegion;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final (Color ink, Color tint, IconData glyph, String role) = switch (tone) {
      NoticeTone.alert => (
        tokens.alert,
        tokens.alertSurface,
        icon ?? LucideIcons.triangleAlert,
        'Warning',
      ),
      NoticeTone.info => (
        tokens.pending,
        tokens.pendingSurface,
        icon ?? LucideIcons.info,
        'Note',
      ),
      NoticeTone.neutral => (
        tokens.textMuted,
        tokens.surfaceSunken,
        icon ?? LucideIcons.info,
        'Note',
      ),
    };
    final neutral = tone == NoticeTone.neutral;
    final style = tokens.bodySmall.copyWith(color: ink);
    // A second line, whichever kind it is: our own quieter words, or
    // another system's, verbatim in mono so it can be compared and
    // copied.
    final Widget? second = detail != null
        ? _Detail(detail!, tokens: tokens, spokenWithTitle: liveRegion)
        : hint != null
        ? Text(hint!, style: tokens.bodySmall.copyWith(color: tokens.textMuted))
        : null;

    final words = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FirstLine(
          style: style,
          child: WordGlyph(glyph, size: 16, color: ink, semanticLabel: role),
        ),
        const SizedBox(width: GerfautSpacing.sm),
        Expanded(
          // One line stays one Text: a paragraph in a Column would
          // report an overflow the plain text never had.
          child: second == null
              ? Text(
                  message,
                  semanticsLabel: spokenIfMasked(message),
                  style: style,
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // With a second line under it, the first one
                    // carries the weight that says which is which.
                    Text(
                      message,
                      semanticsLabel: spokenIfMasked(message),
                      style: style.copyWith(
                        // Grey over grey tells nothing apart.
                        color: neutral ? tokens.text : ink,
                        fontWeight: FontWeight.w500,
                        fontVariations: const [FontVariation('wght', 500)],
                      ),
                    ),
                    const SizedBox(height: 2),
                    second,
                  ],
                ),
        ),
      ],
    );

    // Its buttons sit on the tint: a secondary takes white and a
    // hairline there, where Givre would read as a dirty grey.
    final action = this.action == null
        ? null
        : TintedSurface(child: this.action!);
    final Widget body;
    if (action == null) {
      body = words;
    } else if (actionsBelow) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          words,
          const SizedBox(height: GerfautSpacing.sm),
          Align(alignment: Alignment.centerRight, child: action),
        ],
      );
    } else {
      body = Row(
        children: [
          Expanded(child: words),
          const SizedBox(width: GerfautSpacing.sm),
          action,
        ],
      );
    }

    final panel = Container(
      padding: const EdgeInsets.all(GerfautSpacing.sm + GerfautSpacing.xs),
      decoration: BoxDecoration(
        // Dark theme: coloured text on the card surface, no tint. A
        // tinted flat on the dark background reads as a second card,
        // and the colour of the words is enough there. The buttons
        // keep Givre in dark: on a Givre panel they would vanish.
        color: dark ? tokens.surface : tint,
        borderRadius: BorderRadius.circular(GerfautRadius.md),
        border: Border.all(
          color: neutral ? tokens.border : ink.withValues(alpha: 0.25),
        ),
      ),
      child: body,
    );

    // A node of its own: a live region that folds into its parent makes
    // that parent the region, a card or a field, which is then read
    // out whole each time any of its words changes.
    return liveRegion
        ? Semantics(container: true, liveRegion: true, child: panel)
        : panel;
  }
}

/// Another system's words under a note's message: mono, selectable.
///
/// A selectable text is a read-only field to a screen reader. In a live
/// region that field took the whole region over: Android then gave the
/// node the server's words as its text and kept the role and the message
/// as a hint that neither `uiautomator` nor the announcement carried.
/// There the words are read as plain text instead, after the message,
/// in the region's own node, which a screen reader can still copy them
/// from; they still select on screen.
class _Detail extends StatelessWidget {
  const _Detail(
    this.text, {
    required this.tokens,
    required this.spokenWithTitle,
  });

  final String text;
  final GerfautTokens tokens;

  /// The note is a live region: the words join its node.
  final bool spokenWithTitle;

  @override
  Widget build(BuildContext context) {
    final words = SelectableText(
      text,
      style: tokens.data.copyWith(fontSize: 12, color: tokens.textMuted),
    );
    if (!spokenWithTitle) return words;
    // Copy is offered on the region instead, as the field offered it.
    return Semantics(
      label: spokenIfMasked(text) ?? text,
      onCopy: () => Clipboard.setData(ClipboardData(text: text)),
      child: ExcludeSemantics(child: words),
    );
  }
}

/// Puts its child on the first line of a paragraph in [style], however
/// many lines that paragraph runs to.
///
/// The box is exactly one line tall, and the child is centred in it. The
/// theme distributes a line's spare leading evenly, so the centre of a
/// line box is the optical centre of its glyphs: centring the icon there
/// puts the two optical centres on each other, at any text scale. That
/// is why this is a measurement and not a two-pixel nudge — a nudge is
/// right for one font size and wrong for every other.
///
/// Use it for any icon that has to ride the first line of a paragraph
/// that may wrap. An icon beside a single line needs nothing: a `Row`
/// centres it already.
class FirstLine extends StatelessWidget {
  const FirstLine({super.key, required this.style, required this.child});

  /// Falls back to the body-small size and leading of the theme when
  /// [style] leaves them unset. Neither is a caller's mistake: most
  /// Material styles carry no `height`, and a `TextStyle` that only
  /// names a colour is a perfectly ordinary thing to hand a public
  /// widget. Measuring a line one point too tall misplaces an icon;
  /// crashing on the null loses the whole screen.
  static const double _fallbackSize = 14;
  static const double _fallbackHeight = 1.5;

  final TextStyle style;
  final Widget child;

  /// The height of one line of [style] at the reader's text scale, by
  /// arithmetic: no text is laid out to learn it.
  static double heightOf(TextStyle style, TextScaler scaler) =>
      scaler.scale(style.fontSize ?? _fallbackSize) *
      (style.height ?? _fallbackHeight);

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: heightOf(style, MediaQuery.textScalerOf(context)),
      child: Center(child: child),
    );
  }
}
