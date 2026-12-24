import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../src/format.dart';
import '../src/models.dart';
import '../src/state.dart';
import '../theme/tokens.dart';
import 'facts.dart';
import 'price_credit.dart';
import 'word_glyph.dart';

/// Fiat value of an amount held on [network], when the display is
/// enabled and a quote is available. Degrades to null, never to an
/// error.
///
/// Only the quote of the reading: fresh, or the last one the core keeps
/// while the source fails, for as long as it keeps it, so no age is
/// reckoned here; none when the reading has none, or when the bridge
/// itself failed and the provider holds a reading nothing vouches for.
/// Nor one in a currency other than the one chosen, which a quote
/// fetched before the change is until the next one lands.
///
/// A test coin is worth nothing. Off mainnet the value is zero in the
/// chosen currency, written like any other fiat figure, never the
/// amount at the real price: a signet balance priced as bitcoin reads
/// as money that does not exist. Every amount becomes fiat here, and
/// every widget that shows one names its network, so no screen can
/// leave the rule out.
String? fiatValueOf(WidgetRef ref, int sats, {required Network network}) =>
    ref.watch(maskedProvider) ? null : _fiatOf(ref, sats, network);

/// The value [fiatValueOf] would show were nothing hidden. For the room it
/// takes, never to be written while amounts are hidden.
String? _fiatOf(WidgetRef ref, int sats, Network network) {
  if (!ref.watch(fiatEnabledProvider)) return null;
  final price = ref.watch(priceProvider);
  final quote = price.value?.quote;
  if (quote == null || price.hasError) return null;
  if (quote.currency != ref.watch(fiatCurrencyProvider)) return null;
  final priced = network == Network.mainnet ? sats : 0;
  return formatFiat(priced, quote.rate, quote.currency);
}

/// A fiat value on screen: the one way an amount shows its value in
/// the chosen currency, so that the screen credits the price behind it
/// ([CreditMark]) whatever screen it is on. Nothing at all while there
/// is no value to show; [top] is the gap above it, there only with it.
/// Off mainnet the value is zero, which no source priced, and it marks
/// nothing.
///
/// A value that arrives after the line had none (the price lands after
/// the figure) fades in; one already there when the line is built does
/// not, so a row never has an entrance. A value that goes, or changes,
/// is replaced in the same frame: a figure in the old currency never
/// lingers once another is chosen.
class FiatText extends ConsumerStatefulWidget {
  const FiatText({
    super.key,
    required this.sats,
    required this.network,
    required this.style,
    this.top = 0,
    this.textAlign,
    this.oneLine = false,
    this.opens = false,
  });

  final int sats;
  final Network network;
  final TextStyle style;
  final double top;
  final TextAlign? textAlign;

  /// Never wrapped: for a cell whose figure must stay whole.
  final bool oneLine;

  /// The line opens its own height as it arrives, and what follows
  /// moves down with it: for a figure that stands alone, such as a
  /// balance. Otherwise it only fades in, and the row it sits in takes
  /// its height at once, as a row of a list must not move on its own.
  final bool opens;

  @override
  ConsumerState<FiatText> createState() => _FiatTextState();
}

class _FiatTextState extends ConsumerState<FiatText> {
  /// The line stood empty while it could have shown a value: the next
  /// value is an arrival.
  bool _awaited = false;

  /// How many values have arrived: each arrival is a new line, which
  /// fades in from nothing.
  int _arrivals = 0;

  @override
  Widget build(BuildContext context) {
    // Turning the display off or hiding balances is the reader's own
    // gesture and takes the line away at once; showing it again is not
    // an arrival either.
    if (!ref.watch(fiatEnabledProvider) || ref.watch(maskedProvider)) {
      _awaited = false;
      return const SizedBox.shrink();
    }
    final fiat = fiatValueOf(ref, widget.sats, network: widget.network);
    if (fiat == null) {
      _awaited = true;
      return const SizedBox.shrink();
    }
    if (_awaited) {
      _awaited = false;
      _arrivals++;
    }
    final opens = widget.opens && !GerfautMotion.reduced(context);
    // Keyed on the arrival, never on the value: a figure that changes
    // keeps its line and is replaced in the same frame.
    return TweenAnimationBuilder<double>(
      key: ValueKey(_arrivals),
      tween: Tween(begin: _arrivals == 0 ? 1 : 0, end: 1),
      duration: GerfautMotion.base,
      curve: GerfautMotion.ease,
      builder: (context, shown, line) => Opacity(
        opacity: shown,
        child: opens
            ? ClipRect(
                child: Align(
                  alignment: AlignmentDirectional.topStart,
                  widthFactor: 1,
                  heightFactor: shown,
                  child: line,
                ),
              )
            : line,
      ),
      child: _line(fiat),
    );
  }

  Widget _line(String fiat) {
    return CreditMark(
      source: widget.network == Network.mainnet
          ? ref.watch(priceProvider).value?.quote?.source
          : null,
      child: Padding(
        padding: EdgeInsets.only(top: widget.top),
        child: Text(
          fiat,
          style: widget.style,
          textAlign: widget.textAlign,
          maxLines: widget.oneLine ? 1 : null,
          softWrap: widget.oneLine ? false : null,
        ),
      ),
    );
  }
}

/// Large balance figure: UI face, tabular, masked-aware, never
/// animated: a new balance replaces the old one in the same frame. The
/// primary line follows the unit setting; the second line carries only
/// the fiat value, when that display is on, and opens its place when
/// the price arrives after the figure.
class BalanceAmount extends ConsumerWidget {
  const BalanceAmount({
    super.key,
    required this.sats,
    required this.network,
    this.unknown = false,
    this.unknownSaid = false,
    this.unknownWords = syncingWords,
  });

  final int sats;

  /// Where the coins are: off mainnet their fiat value is zero.
  final Network network;

  /// Nobody has the figure yet (see [WalletSyncs.isFirstSync]): a dash
  /// where it goes, at its size, and no fiat under it, only the room
  /// of its line, so the card keeps its height when the figure lands.
  /// A hidden balance stays hidden all the same.
  final bool unknown;

  /// A line beside the dash already says why it is there, and a screen
  /// reader hears that instead; otherwise the dash says it itself.
  final bool unknownSaid;

  /// What the dash says to a screen reader, unless [unknownSaid].
  final String unknownWords;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final masked = ref.watch(maskedProvider);
    final unit = ref.watch(unitProvider);
    if (unknown && !masked) {
      final dash = Text(
        unknownValue,
        style: tokens.amount.copyWith(color: tokens.textMuted),
        maxLines: 1,
      );
      final said = unknownSaid
          ? ExcludeSemantics(child: dash)
          : Semantics(label: unknownWords, excludeSemantics: true, child: dash);
      // Whether the figure, once known, will have a value under it.
      if (fiatValueOf(ref, 0, network: network) == null) return said;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [said, _fiatRoom(tokens)],
      );
    }
    final primary = unit == AmountUnit.btc ? formatBtc(sats) : formatSats(sats);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // A long balance scales down rather than overflowing: a figure
        // is never allowed to clip.
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text.rich(
            TextSpan(
              text: masked ? maskedValue : primary,
              semanticsLabel: masked ? maskedSpoken : null,
              style: tokens.amount,
              children: [
                if (unit == AmountUnit.btc)
                  TextSpan(
                    text: ' BTC',
                    style: tokens.bodySmall.copyWith(color: tokens.textMuted),
                  ),
              ],
            ),
            maxLines: 1,
          ),
        ),
        FiatText(
          sats: sats,
          network: network,
          style: tokens.figureOf(color: tokens.textMuted),
          top: GerfautSpacing.xs,
          opens: true,
        ),
        // Hidden, the value leaves its room: hiding the amounts must not
        // move the page under the finger that hid them.
        if (masked && _fiatOf(ref, 0, network) != null) _fiatRoom(tokens),
      ],
    );
  }

  /// The place of the value's line, with nothing in it.
  static Widget _fiatRoom(GerfautTokens tokens) => Padding(
    padding: const EdgeInsets.only(top: GerfautSpacing.xs),
    child: ExcludeSemantics(
      child: Text(
        ' ',
        style: tokens.figureOf(color: tokens.textMuted),
        maxLines: 1,
      ),
    ),
  );
}

/// A wallet's balance in its row of the list, under its name: one step
/// above a figure of a table, since it is what the row is read for, and
/// well under [BalanceAmount], which one screen shows once. Its value
/// stands at the end of the same line, and on a line of its own when a
/// narrow phone or a large text size leaves no room beside.
class RowBalance extends ConsumerWidget {
  const RowBalance({
    super.key,
    required this.sats,
    required this.network,
    this.unknown = false,
  });

  final int sats;

  /// Where the coins are: off mainnet their fiat value is zero.
  final Network network;

  /// As [BalanceAmount.unknown]: a dash, on the line of the figure.
  final bool unknown;

  static const double _size = 14;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final masked = ref.watch(maskedProvider);
    final unit = ref.watch(unitProvider);
    final style = tokens.figureOf(size: _size, weight: FontWeight.w500);
    if (unknown && !masked) {
      return Semantics(
        label: syncingWords,
        excludeSemantics: true,
        child: Text(
          unknownValue,
          style: style.copyWith(color: tokens.textMuted),
          maxLines: 1,
        ),
      );
    }
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: GerfautSpacing.sm,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              masked ? maskedValue : formatAmount(sats, unit),
              semanticsLabel: masked ? maskedSpoken : null,
              style: style,
              maxLines: 1,
              softWrap: false,
            ),
          ),
          FiatText(
            sats: sats,
            network: network,
            style: tokens.figureOf(color: tokens.textMuted),
            oneLine: true,
          ),
        ],
      ),
    );
  }
}

/// What of a balance is still moving: the signed sum of the
/// transactions not yet in a block, behind a clock. The total above it
/// already counts this; the line says how much of it the chain has not
/// taken yet, and which way it is going. Amber is the colour of
/// waiting, and the word and the glyph say it without the colour.
class PendingAmount extends ConsumerWidget {
  const PendingAmount({super.key, required this.sats});

  final int sats;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final masked = ref.watch(maskedProvider);
    final unit = ref.watch(unitProvider);
    final figure = masked ? maskedValue : formatAmountSigned(sats, unit);
    final style = tokens.figureOf(
      weight: FontWeight.w500,
      color: tokens.pending,
    );
    return Semantics(
      label: '${spokenIfMasked(figure) ?? figure} pending',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          WordGlyph(LucideIcons.clock, size: 14, color: tokens.pending),
          const SizedBox(width: GerfautSpacing.xs),
          // Scaled down together rather than cut.
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(figure, style: style, maxLines: 1, softWrap: false),
                  const SizedBox(width: GerfautSpacing.xs),
                  Text('pending', style: style, maxLines: 1, softWrap: false),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// [PendingAmount] over several wallets: what is coming in and what is
/// going out, a line each. Hidden, one line stands for both, and says
/// neither how much nor which way; the other keeps its room, so nothing
/// under it moves.
class PendingTotalAmount extends ConsumerWidget {
  const PendingTotalAmount({super.key, required this.pending});

  final PendingTotal pending;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final masked = ref.watch(maskedProvider);
    final lines = [
      // Nothing either way is still pending: a transaction that leaves
      // the total where it was.
      if (pending.incomingSats > 0 || pending.outgoingSats == 0)
        pending.incomingSats,
      if (pending.outgoingSats > 0) -pending.outgoingSats,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (index, sats) in lines.indexed)
          Visibility(
            visible: !masked || index == 0,
            maintainSize: true,
            maintainAnimation: true,
            maintainState: true,
            child: PendingAmount(sats: sats),
          ),
      ],
    );
  }
}

/// What a row carries, in the chosen unit and nothing else.
///
/// A fiat figure beside an input reads as the value on the day of the
/// transaction to one person and as the value now to the next, and
/// nothing on the row settles it. A figure nobody can interpret is
/// worse than no figure, so this one stays in bitcoin.
class UnitAmount extends ConsumerWidget {
  const UnitAmount({super.key, required this.sats, required this.tokens});

  /// What the row is worth, null when no one could price it.
  final int? sats;
  final GerfautTokens tokens;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = sats;
    if (value == null) {
      return Text(
        'n/a',
        style: tokens.figureOf(color: tokens.textMuted),
        maxLines: 1,
        softWrap: false,
      );
    }
    final masked = ref.watch(maskedProvider);
    final unit = ref.watch(unitProvider);
    // A long figure scales down rather than overflowing, as the hero
    // does: a figure is never allowed to clip.
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerRight,
      child: Text(
        masked ? maskedValue : formatAmount(value, unit),
        semanticsLabel: masked ? maskedSpoken : null,
        style: tokens.figureOf(weight: FontWeight.w500),
        maxLines: 1,
        softWrap: false,
        textAlign: TextAlign.right,
      ),
    );
  }
}

/// Signed list amount with an optional fiat subline. Direction is also
/// carried by icon and sign elsewhere in the row.
class ListAmount extends ConsumerWidget {
  const ListAmount({
    super.key,
    required this.sats,
    required this.network,
    this.pending = false,
    this.atStart = false,
  });

  final int sats;

  /// Where the coins are: off mainnet their fiat value is zero.
  final Network network;
  final bool pending;

  /// Under the rest of its row, at a large text size, rather than at its
  /// end.
  final bool atStart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final masked = ref.watch(maskedProvider);
    final unit = ref.watch(unitProvider);
    final color = sats > 0 && !pending ? tokens.confirmed : tokens.text;
    final align = atStart ? TextAlign.left : TextAlign.right;
    return Column(
      crossAxisAlignment: atStart
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          masked ? maskedValue : formatAmountSigned(sats, unit),
          semanticsLabel: masked ? maskedSpoken : null,
          style: tokens.figureOf(weight: FontWeight.w500, color: color),
          textAlign: align,
        ),
        FiatText(
          sats: sats,
          network: network,
          style: tokens.figureOf(size: 11, color: tokens.textMuted),
          textAlign: align,
        ),
      ],
    );
  }
}

/// Unsigned amount stacked over its fiat value, for dense rows: the
/// amount never wraps, the fiat line carries the small print.
class StackedAmount extends ConsumerWidget {
  const StackedAmount({
    super.key,
    required this.sats,
    required this.network,
    this.atStart = false,
  });

  final int sats;

  /// Where the coins are: off mainnet their fiat value is zero.
  final Network network;

  /// As [ListAmount.atStart].
  final bool atStart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final masked = ref.watch(maskedProvider);
    final unit = ref.watch(unitProvider);
    final align = atStart ? TextAlign.left : TextAlign.right;
    return Column(
      crossAxisAlignment: atStart
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          masked ? maskedValue : formatAmount(sats, unit),
          semanticsLabel: masked ? maskedSpoken : null,
          style: tokens.figureOf(weight: FontWeight.w500),
          maxLines: 1,
          softWrap: false,
          textAlign: align,
        ),
        FiatText(
          sats: sats,
          network: network,
          style: tokens.figureOf(size: 11, color: tokens.textMuted),
          textAlign: align,
          oneLine: true,
        ),
      ],
    );
  }
}

/// The heading of an input or output list: how many, and what the side
/// carries in all.
///
/// The totals used to live on the two-card flow summary the diagram
/// replaced, and went with it. They answer what no row answers on its
/// own — how much went in against how much came out, the gap between
/// them being the fee. **One value nobody knows makes the whole sum a
/// guess**, so the side reads `n/a` rather than a figure that is
/// quietly short. The count keeps the label face; the total is a
/// figure, tabular like every other.
class IoListHeading extends ConsumerWidget {
  const IoListHeading({
    super.key,
    required this.title,
    required this.count,
    required this.totalSats,
    this.note,
  });

  final String title;
  final int count;

  /// What the side carries, null as soon as one value on it is unknown.
  final int? totalSats;

  /// A line under the heading when the total is not the chain's word —
  /// the broadcast preview marks a sum the PSBT states and no backend
  /// confirmed. Amber, the tone of a caution. Nothing when null.
  final String? note;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final masked = ref.watch(maskedProvider);
    final unit = ref.watch(unitProvider);
    final total = totalSats == null
        ? 'n/a'
        : masked
        ? maskedValue
        : formatAmount(totalSats!, unit);
    final heading = Row(
      children: [
        FieldLabel('$title ($count)', tokens: tokens),
        Text(' · ', style: tokens.label.copyWith(color: tokens.textMuted)),
        // A total scales down rather than fading out: a figure with its
        // last digits gone reads as a smaller sum.
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              total,
              semanticsLabel: spokenIfMasked(total),
              style: tokens.figureOf(
                size: 12,
                weight: FontWeight.w500,
                color: tokens.textMuted,
              ),
              maxLines: 1,
              softWrap: false,
            ),
          ),
        ),
      ],
    );
    final note = this.note;
    if (note == null) return heading;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        heading,
        Text(
          note,
          style: tokens.label.copyWith(letterSpacing: 0, color: tokens.pending),
        ),
      ],
    );
  }
}

/// The sum of a side, or null the moment one value on it is unknown: a
/// total short by an input nobody could price is worse than no total.
int? sideTotal(Iterable<int?> values) {
  var total = 0;
  for (final value in values) {
    if (value == null) return null;
    total += value;
  }
  return total;
}
