import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../src/format.dart';
import '../src/models.dart';
import '../src/policy_text.dart';
import '../src/state.dart';
import '../theme/tokens.dart';
import '../widgets/address_chip.dart';
import '../widgets/amounts.dart';
import '../widgets/confirmation_pie.dart';
import '../widgets/fitted_text.dart';
import '../widgets/icon_chip.dart';
import '../widgets/list_row.dart';
import '../widgets/motion.dart';
import '../widgets/notice.dart' show FirstLine;
import '../widgets/status_pill.dart';
import '../widgets/word_glyph.dart';

// The rows of a wallet's Transactions and UTXOs tabs. On both, the state
// glyph sits at a fixed place measured from the row's leading edge,
// never beside a figure whose width moves, so the glyphs of a whole list
// fall on one vertical line.

/// The state glyph's own box: the 14 dp glyph centred in 16, both
/// growing with the words beside them.
const double _glyphBox = 16;

/// Between the glyph and the date: 6 rather than 8, so that the glyph,
/// whose 14 dp leave a dot of air in its box, reads as the date's own
/// mark rather than a column of its own.
const double _glyphGap = 6;

/// Between the amount and the chevron, which carries its own air.
const double _chevronGap = 2;

/// The narrowest a transaction's date gets before the amount gives way:
/// a date on two lines still reads at this width, at a large text size.
const double _dateFloor = 64;

/// The amount as said, then its fiat value as the row shows it:
/// unsigned when it comes in, signed when it goes, and never the figure
/// while amounts are hidden.
String _spokenAmount(WidgetRef ref, int sats, Network network) {
  if (ref.watch(maskedProvider)) return maskedSpoken;
  final unit = ref.watch(unitProvider);
  final amount = sats >= 0
      ? formatAmount(sats, unit)
      : formatAmountSigned(sats, unit);
  final fiat = fiatValueOf(ref, sats, network: network);
  return fiat == null ? amount : '$amount, $fiat';
}

/// The start of a coin's txid and its output: enough to tell two coins
/// on the same address apart by ear.
String _spokenOutpoint(UtxoInfo utxo) =>
    '${utxo.txid.substring(0, 8)}, output ${utxo.vout}';

/// An amount held to 60 % of its line, and short of [keep]: the figure
/// keeps its full size up to that, then scales down rather than push
/// the line past its edge or squeeze what sits beside it — the widest
/// amount on a narrow phone at a large text size.
Widget _capped(BoxConstraints line, Widget amount, {double keep = 0}) =>
    ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: (line.maxWidth - keep).clamp(0, line.maxWidth * 0.6),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerRight,
        child: amount,
      ),
    );

/// What a row says over its amount, for a text so large that the two no
/// longer share a line: beside each other, one of them would shrink back
/// to the size the reader asked to leave.
Widget _stacked(Widget says, Widget amount) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  mainAxisSize: MainAxisSize.min,
  children: [
    says,
    FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: amount,
    ),
  ],
);

/// The state glyph in its fixed box.
class _Glyph extends StatelessWidget {
  const _Glyph({required this.status, required this.confirmations});

  final TxStatus status;
  final int confirmations;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: WordGlyph.sizeAt(context, _glyphBox),
    child: Center(
      child: StatusGlyph(status: status, confirmations: confirmations),
    ),
  );
}

/// One transaction: direction chip, state glyph, when, amount, chevron.
class TxRow extends ConsumerWidget {
  const TxRow({
    super.key,
    required this.tx,
    required this.network,
    required this.onOpen,
    this.underMonth = false,
  });

  final TxSummary tx;
  final Network network;
  final VoidCallback onOpen;

  /// The band over the row names the month and its year.
  final bool underMonth;

  /// The separator's indent: just past the chip, under the glyph, so no
  /// rule runs from edge to edge.
  static const double separatorStart =
      GerfautSpacing.md + IconChip.side + GerfautSpacing.sm;

  /// Everything on the line but the date and the amount, then the date's
  /// floor: what the amount must leave.
  static double _keepOf(BuildContext context) =>
      IconChip.side +
      GerfautSpacing.sm +
      WordGlyph.sizeAt(context, _glyphBox) +
      _glyphGap +
      GerfautSpacing.sm +
      _chevronGap +
      WordGlyph.sizeAt(context, ListRowChevron.size) +
      _dateFloor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final incoming = tx.netSats >= 0;
    final pending = !tx.status.confirmed;
    final timestamp = tx.status.confirmed ? tx.status.timestamp : null;
    final sentence = [
      incoming ? 'Received' : 'Sent',
      _spokenAmount(ref, tx.netSats, network),
      spokenStatus(tx.status, confirmations: tx.confirmations),
      // Until it is mined, its txid is what tells it from another.
      timestamp != null ? formatTimestamp(timestamp) : spokenTxid(tx.txid),
    ].join(', ');
    final large = largeText(context);
    // Right after the chip, whose width is fixed: the glyph never moves
    // with the date or the amount.
    final glyph = _Glyph(status: tx.status, confirmations: tx.confirmations);
    final when = _TxWhen(tx: tx, yearSaid: large && underMonth);
    final amount = ListAmount(
      sats: tx.netSats,
      network: network,
      pending: pending,
      atStart: large,
    );
    return ListRow(
      label: sentence,
      onTap: onOpen,
      child: LayoutBuilder(
        builder: (context, line) => Row(
          children: [
            // The direction is the arrow, the sign and the colour on
            // screen; the sentence says it to a screen reader.
            IconChip(
              icon: incoming
                  ? LucideIcons.arrowDownLeft
                  : LucideIcons.arrowUpRight,
              ink: incoming && !pending ? tokens.confirmed : tokens.textMuted,
              fill: incoming && !pending
                  ? tokens.confirmedChip
                  : tokens.surfaceSunken,
            ),
            const SizedBox(width: GerfautSpacing.sm),
            if (large)
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FirstLine(style: tokens.figureOf(size: 13), child: glyph),
                    const SizedBox(width: _glyphGap),
                    Expanded(child: _stacked(when, amount)),
                  ],
                ),
              )
            else ...[
              glyph,
              const SizedBox(width: _glyphGap),
              Expanded(child: when),
              const SizedBox(width: GerfautSpacing.sm),
              _capped(line, amount, keep: _keepOf(context)),
            ],
            const SizedBox(width: _chevronGap),
            const ListRowChevron(),
          ],
        ),
      ),
    );
  }
}

/// What names a transaction in its row: when it was mined, or, until it
/// is, that it waits and its txid. Neither is ever cut at the end. A date
/// too long for the row — a narrow phone, a large text size — leaves out
/// a year said above it, or puts its hour on a second line, and a txid
/// drops characters from its middle. Past that, what is left scales down.
class _TxWhen extends StatelessWidget {
  const _TxWhen({required this.tx, this.yearSaid = false});

  final TxSummary tx;

  /// The band over the rows gives the year.
  final bool yearSaid;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final scaler = MediaQuery.textScalerOf(context);
    final timestamp = tx.status.confirmed ? tx.status.timestamp : null;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (timestamp == null) {
          // Set as close as the figures of the other rows: the word and
          // the txid then share a row's 48 dp.
          final style = tokens.data.copyWith(
            color: tokens.textMuted,
            height: 1.4,
          );
          return FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Pending',
                  style: tokens.label.copyWith(color: tokens.pending),
                  maxLines: 1,
                  softWrap: false,
                ),
                Text(
                  fitMiddle(
                    tx.txid,
                    constraints.maxWidth,
                    style,
                    scaler,
                    head: 8,
                    tail: 8,
                  ),
                  style: style,
                  maxLines: 1,
                  softWrap: false,
                ),
              ],
            ),
          );
        }
        final style = tokens.figureOf(size: 13);
        for (final line in [
          formatTimestamp(timestamp),
          if (yearSaid)
            '${formatDayMonth(timestamp)}, ${formatClock(timestamp)}',
        ]) {
          if (fitsLine(line, constraints.maxWidth, style, scaler)) {
            return Text(line, style: style, maxLines: 1, softWrap: false);
          }
        }
        return FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                formatDate(timestamp),
                style: style,
                maxLines: 1,
                softWrap: false,
              ),
              Text(
                formatClock(timestamp),
                style: style.copyWith(color: tokens.textMuted),
                maxLines: 1,
                softWrap: false,
              ),
            ],
          ),
        );
      },
    );
  }
}

/// One unspent output: state glyph, address, amount, chevron. The
/// outpoint and the address in full, each with its copy chip, wait in
/// the sheet the row opens: two 48 dp chips stacked made every row more
/// than twice as high.
class UtxoRow extends ConsumerWidget {
  const UtxoRow({
    super.key,
    required this.walletId,
    required this.utxo,
    required this.network,
  });

  final String walletId;
  final UtxoInfo utxo;
  final Network network;

  /// The separator's indent: where the row's text starts, past the glyph.
  static const double separatorStart =
      GerfautSpacing.md + _glyphBox + GerfautSpacing.sm;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final scaler = MediaQuery.textScalerOf(context);
    final address = utxo.address;
    final delay = _delayOf(ref, walletId, utxo.outpoint);
    final sentence = [
      _spokenAmount(ref, utxo.valueSats, network),
      spokenStatus(utxo.status, confirmations: utxo.confirmations),
      // Under six, the state already counts the same blocks.
      if (utxo.confirmations >= settledConfirmations)
        formatBlocks(utxo.confirmations),
      ?delay?.text,
      address != null ? truncateMiddle(address, head: 6, tail: 4) : _noAddress,
      if (utxo.reused) 'reused address',
      _spokenOutpoint(utxo),
    ].join(', ');
    final Widget name;
    if (address != null) {
      final style = tokens.data.copyWith(color: tokens.textMuted);
      name = LayoutBuilder(
        builder: (context, constraints) => Text(
          fitMiddle(
            address,
            constraints.maxWidth,
            style,
            scaler,
            head: 12,
            tail: 12,
          ),
          style: style,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.fade,
        ),
      );
    } else {
      name = Text(
        _noAddress,
        style: tokens.bodySmall.copyWith(color: tokens.textMuted),
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.fade,
      );
    }
    final large = largeText(context);
    final says = delay == null && !utxo.reused
        ? name
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              name,
              if (delay != null)
                _CoinDelayLine(delay: delay, style: tokens.bodySmall),
              if (utxo.reused) ...[
                const SizedBox(height: GerfautSpacing.xs),
                const ReusedMark(),
              ],
            ],
          );
    final glyph = _Glyph(
      status: utxo.status,
      confirmations: utxo.confirmations,
    );
    final amount = StackedAmount(
      sats: utxo.valueSats,
      network: network,
      atStart: large,
    );
    return ListRow(
      label: sentence,
      onTap: () => showGerfautSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (context) => UtxoSheet(
          walletId: walletId,
          outpoint: utxo.outpoint,
          opened: utxo,
          network: network,
        ),
      ),
      child: LayoutBuilder(
        builder: (context, line) => Row(
          children: [
            if (large)
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FirstLine(style: tokens.data, child: glyph),
                    const SizedBox(width: GerfautSpacing.sm),
                    Expanded(child: _stacked(says, amount)),
                  ],
                ),
              )
            else ...[
              glyph,
              const SizedBox(width: GerfautSpacing.sm),
              Expanded(child: says),
              const SizedBox(width: GerfautSpacing.sm),
              _capped(line, amount),
            ],
            const SizedBox(width: _chevronGap),
            const ListRowChevron(),
          ],
        ),
      ),
    );
  }
}

/// A script with no address form, said rather than left as a gap.
const String _noAddress = 'No address';

/// Where the coin [outpoint] stands on the path the balance card's
/// digest speaks of, in its words; null for a wallet with no such path
/// or while its policy is not read yet.
CoinDelay? _delayOf(WidgetRef ref, String walletId, String outpoint) {
  final policy = ref.watch(policyProvider(walletId)).value;
  return policy == null ? null : coinDelay(policy, outpoint);
}

/// A coin's delay on a line: a 14 dp check when the path can spend it,
/// a clock otherwise, so that the colour never carries the meaning
/// alone, then the phrase, both in the core's tone. Wraps rather than
/// cut the phrase, the glyph riding its first line.
class _CoinDelayLine extends StatelessWidget {
  const _CoinDelayLine({required this.delay, required this.style});

  final CoinDelay delay;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final color = switch (delay.tone) {
      BranchTone.confirmed => tokens.confirmed,
      BranchTone.pending => tokens.pending,
      BranchTone.neutral => tokens.textMuted,
    };
    final ink = style.copyWith(color: color);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FirstLine(
          style: ink,
          child: WordGlyph(
            delay.open ? LucideIcons.check : LucideIcons.clock,
            size: 14,
            color: color,
          ),
        ),
        const SizedBox(width: _glyphGap),
        Flexible(child: Text(delay.text, style: ink)),
      ],
    );
  }
}

/// The coin in full: what its row had to cut, and the chips that copy.
///
/// It follows the wallet's coins while it is open: a sync that moves
/// the coin into a block updates it, and one that finds it spent, or
/// gone with its block, closes the sheet rather than keep showing an
/// output that is no longer unspent.
class UtxoSheet extends ConsumerWidget {
  const UtxoSheet({
    super.key,
    required this.walletId,
    required this.outpoint,
    required this.opened,
    required this.network,
  });

  final String walletId;
  final String outpoint;

  /// The coin as its row showed it, until the list says otherwise.
  final UtxoInfo opened;
  final Network network;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final coins = ref.watch(utxosProvider(walletId)).value;
    final utxo = coins == null
        ? opened
        : coins.where((c) => c.outpoint == outpoint).firstOrNull;
    if (utxo == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) Navigator.of(context).maybePop();
      });
      return const SizedBox.shrink();
    }
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final address = utxo.address;
    final delay = _delayOf(ref, walletId, outpoint);
    final fieldName = tokens.label.copyWith(color: tokens.textMuted);
    final whole = tokens.data.copyWith(color: tokens.text);

    Widget field(String name, Widget value) => Padding(
      padding: const EdgeInsets.only(bottom: GerfautSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(name, style: fieldName),
          const SizedBox(height: GerfautSpacing.xs),
          value,
        ],
      ),
    );

    // The identifier in full, then its chip, which copies it. The chip
    // is what a screen reader hears: the text above would say it twice.
    Widget identifier(String value, String kind, {String? spoken}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(child: Text(value, style: whole)),
        AddressChip(value: value, head: 8, tail: 6, kind: kind, spoken: spoken),
      ],
    );

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          GerfautSpacing.md,
          0,
          GerfautSpacing.md,
          GerfautSpacing.md,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LayoutBuilder(
              builder: (context, line) => Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        'Unspent output',
                        style: tokens.h2.copyWith(color: tokens.text),
                      ),
                    ),
                  ),
                  const SizedBox(width: GerfautSpacing.sm),
                  _capped(
                    line,
                    StackedAmount(sats: utxo.valueSats, network: network),
                  ),
                ],
              ),
            ),
            const SizedBox(height: GerfautSpacing.md),
            Wrap(
              spacing: GerfautSpacing.sm,
              runSpacing: GerfautSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                StatusPill(
                  status: utxo.status,
                  confirmations: utxo.confirmations,
                ),
                Text(
                  utxo.status.confirmed
                      ? formatBlocks(utxo.confirmations)
                      : 'In mempool',
                  style: tokens.figureOf(color: tokens.textMuted),
                ),
              ],
            ),
            const SizedBox(height: GerfautSpacing.lg),
            if (delay != null)
              // Named as the menu entry whose digest it repeats.
              field('Policy', _CoinDelayLine(delay: delay, style: tokens.body)),
            field(
              'Outpoint',
              identifier(
                utxo.outpoint,
                'outpoint',
                spoken: _spokenOutpoint(utxo),
              ),
            ),
            field(
              'Address',
              address != null
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        identifier(address, 'address'),
                        if (utxo.reused) const ReusedMark(),
                      ],
                    )
                  : Text(
                      _noAddress,
                      style: tokens.bodySmall.copyWith(color: tokens.textMuted),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
