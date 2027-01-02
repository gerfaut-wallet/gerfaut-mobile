import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../src/explorer.dart';
import '../src/format.dart';
import '../src/models.dart';
import '../src/state.dart';
import '../theme/tokens.dart';
import '../widgets/address_chip.dart';
import '../widgets/amounts.dart';
import '../widgets/app_bar.dart';
import '../widgets/buttons.dart';
import '../widgets/explorer_link.dart';
import '../widgets/facts.dart';
import '../widgets/icon_chip.dart';
import '../widgets/section_card.dart';
import '../widgets/strip.dart';
import '../widgets/io_row.dart';
import '../widgets/load_failure.dart';
import '../widgets/motion.dart';
import '../widgets/op_return_preview.dart';
import '../widgets/status_pill.dart';
import '../widgets/toast.dart';
import '../widgets/tx_diagram.dart';
import '../widgets/page_edges.dart';
import '../widgets/readable_width.dart';
import '../widgets/word_glyph.dart';

/// Transaction detail, read in the order the questions come: how much
/// and where it stands, the two facts one looks for first, the
/// diagram, the two lists, then the technical facts and the raw bytes
/// for whoever goes that far. A hairline stands between each pair of
/// those five sections.
class TxDetailScreen extends ConsumerWidget {
  const TxDetailScreen({
    super.key,
    required this.walletId,
    required this.txid,
    required this.network,
  });

  final String walletId;
  final String txid;
  final Network network;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final detail = ref.watch(
      txDetailProvider((walletId: walletId, txid: txid)),
    );

    return Scaffold(
      appBar: GerfautAppBar.text('Transaction'),
      body: SafeArea(
        // The page runs on behind the system's bar.
        bottom: false,
        child: ReadableWidth(
          // The detail is a whole scrolling page and stays out of any
          // fade; only the bounded line standing in for it fades between
          // loading and failure.
          child: switch (detail) {
            AsyncData(:final value) => _Detail(detail: value, network: network),
            AsyncError(:final error) => FadeInPlace(
              state: 'error',
              child: LoadFailure(
                what: 'This transaction',
                error: error,
                onRetry: () => ref.invalidate(
                  txDetailProvider((walletId: walletId, txid: txid)),
                ),
              ),
            ),
            _ => FadeInPlace(
              state: 'loading',
              child: Center(
                child: Text(
                  'Loading…',
                  style: tokens.bodySmall.copyWith(color: tokens.textMuted),
                ),
              ),
            ),
          },
        ),
      ),
    );
  }
}

class _Detail extends ConsumerWidget {
  const _Detail({required this.detail, required this.network});

  final TxDetail detail;
  final Network network;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final summary = detail.summary;
    final extras = detail.extras;
    final coinbase = extras?.isCoinbase ?? false;
    // A coinbase input spends nothing: what it creates is the sum of the
    // outputs, which is the figure worth showing on that row.
    final outputTotal = detail.outputs.fold<int>(
      0,
      (sum, io) => sum + (io.valueSats ?? 0),
    );
    final raw = extras != null && extras.rawHex.isNotEmpty;

    return SliverPage(
      slivers: [
        SliverList.list(
          children: [
            // What happened, and on the band under it the two facts that
            // name the transaction.
            Container(
              decoration: SectionCard.frame(tokens),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(GerfautSpacing.md),
                    child: _Hero(
                      detail: detail,
                      network: network,
                      tokens: tokens,
                    ),
                  ),
                  Strip(
                    place: StripPlace.foot,
                    child: _QuickFacts(summary: summary, tokens: tokens),
                  ),
                ],
              ),
            ),
            const SizedBox(height: GerfautSpacing.lg),
            TxDiagram(
              inputs: _inputBranches(
                detail,
                coinbase: coinbase,
                coinbaseValue: outputTotal,
              ),
              outputs: _outputBranches(detail),
              feeSats: summary.feeSats,
            ),
            const SizedBox(height: GerfautSpacing.lg),
          ],
        ),
        _IoList(
          title: 'Inputs',
          entries: detail.inputs,
          side: _IoSide.input,
          extras: extras,
          reused: detail.reusedAddresses,
          coinbaseValue: outputTotal,
          tokens: tokens,
        ),
        const SliverToBoxAdapter(
          child: SizedBox(height: GerfautSpacing.gutter),
        ),
        _IoList(
          title: 'Outputs',
          entries: detail.outputs,
          side: _IoSide.output,
          extras: extras,
          reused: detail.reusedAddresses,
          coinbaseValue: null,
          tokens: tokens,
        ),
        SliverList.list(
          children: [
            const SizedBox(height: GerfautSpacing.gutter),
            _TechnicalCard(detail: detail, tokens: tokens),
            if (raw) ...[
              const SizedBox(height: GerfautSpacing.md),
              _RawTransaction(hex: extras.rawHex, tokens: tokens),
            ],
          ],
        ),
      ],
    );
  }
}

/// The inputs as branches of the diagram. An input is named by its
/// outpoint: two inputs can carry the same address, never the same
/// outpoint. One the wallet knows nothing about still has one — it
/// comes from the transaction, not from the backend.
List<TxBranch> _inputBranches(
  TxDetail detail, {
  required bool coinbase,
  required int coinbaseValue,
}) {
  return [
    for (final io in detail.inputs)
      TxBranch(
        role: coinbase
            ? TxBranchRole.coinbase
            : io.isMine
            ? TxBranchRole.walletInput
            : TxBranchRole.externalInput,
        label: coinbase
            ? 'Coinbase'
            : _outpointOf(io) ?? io.address ?? 'Unknown input',
        sats: io.valueSats ?? (coinbase ? coinbaseValue : null),
        mine: io.isMine,
      ),
  ];
}

/// The outputs as branches: an output is named by where it goes.
List<TxBranch> _outputBranches(TxDetail detail) {
  return [
    for (final io in detail.outputs)
      TxBranch(
        role: io.opReturn != null
            ? TxBranchRole.opReturn
            : io.isMine && io.change
            ? TxBranchRole.change
            : io.isMine
            ? TxBranchRole.walletOutput
            : TxBranchRole.externalOutput,
        label: io.opReturn != null
            ? 'OP_RETURN'
            : io.address ?? 'Script output',
        sats: io.valueSats,
        mine: io.isMine,
      ),
  ];
}

String? _outpointOf(TxIo io) {
  final txid = io.prevTxid;
  final vout = io.prevVout;
  if (txid == null || vout == null) return null;
  return '$txid:$vout';
}

/// What happened, in one glance: direction, amount, status, and the
/// explorer within reach — a gesture wanted the moment the page opens,
/// not one buried at the foot of it.
class _Hero extends ConsumerWidget {
  const _Hero({
    required this.detail,
    required this.network,
    required this.tokens,
  });

  final TxDetail detail;
  final Network network;
  final GerfautTokens tokens;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final masked = ref.watch(maskedProvider);
    final unit = ref.watch(unitProvider);
    final summary = detail.summary;
    final sats = summary.netSats;
    final explorer = explorerTxUrl(network, summary.txid);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FieldLabel(_directionOf(detail), tokens: tokens),
        const SizedBox(height: GerfautSpacing.xs),
        // A long amount scales down rather than overflowing: a figure
        // is never allowed to clip.
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text.rich(
            TextSpan(
              text: masked
                  ? maskedValue
                  : unit == AmountUnit.btc
                  ? formatBtcSigned(sats)
                  : formatAmountSigned(sats, unit),
              children: [
                if (unit == AmountUnit.btc && !masked)
                  TextSpan(
                    text: ' BTC',
                    style: tokens.bodySmall.copyWith(color: tokens.textMuted),
                  ),
              ],
            ),
            semanticsLabel: masked ? maskedSpoken : null,
            // 28 px: the net of one transaction, a step under the
            // balance a wallet's page leads with, its unit set like the
            // balance's.
            style: tokens.figureOf(size: 28, weight: FontWeight.w600),
            maxLines: 1,
          ),
        ),
        // The subline carries only the fiat value, when that display
        // is on.
        FiatText(
          sats: sats,
          network: network,
          style: tokens.figureOf(color: tokens.textMuted),
          top: GerfautSpacing.xs,
        ),
        const SizedBox(height: GerfautSpacing.sm + GerfautSpacing.xs),
        // The height sits beside the pill and drops under it at a large
        // text size, where the two together are wider than the phone.
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: GerfautSpacing.sm,
          runSpacing: GerfautSpacing.xs,
          children: [
            StatusPill(
              status: summary.status,
              confirmations: summary.confirmations,
            ),
            if (summary.status.confirmed)
              Text(
                'block ${groupThousands('${summary.status.height}')}',
                style: tokens.figureOf(size: 12, color: tokens.textMuted),
              ),
          ],
        ),
        if (explorer != null) ...[
          const SizedBox(height: GerfautSpacing.sm + GerfautSpacing.xs),
          Align(
            alignment: Alignment.centerLeft,
            // Still behind the privacy warning.
            child: PrimaryButton(
              label: 'View on mempool.space',
              icon: LucideIcons.externalLink,
              onPressed: () => openExplorer(context, ref, explorer),
            ),
          ),
        ],
      ],
    );
  }
}

/// What this transaction did to the wallet, in the words a person
/// would use. Every input and every output the wallet's own means the
/// coins never left: the net is the fee alone, and "Sent" would be a
/// lie.
String _directionOf(TxDetail detail) {
  if (detail.extras?.isCoinbase ?? false) return 'Block reward';
  final own =
      detail.inputs.isNotEmpty &&
      detail.outputs.isNotEmpty &&
      detail.inputs.every((io) => io.isMine) &&
      detail.outputs.every((io) => io.isMine);
  if (own) return 'Sent to yourself';
  return detail.summary.netSats >= 0 ? 'Received' : 'Sent';
}

/// The two facts one looks for first, in one row under the hero: which
/// transaction, and when. Two things, not ten — everything else is
/// technical and waits below the lists.
///
/// The price is not one of them. What this page can quote is today's
/// rate, never the one that ruled the day of the transaction.
class _QuickFacts extends StatelessWidget {
  const _QuickFacts({required this.summary, required this.tokens});

  final TxSummary summary;
  final GerfautTokens tokens;

  @override
  Widget build(BuildContext context) {
    final confirmed = summary.status.confirmed;
    final at = summary.status.timestamp;
    return Wrap(
      spacing: GerfautSpacing.lg,
      runSpacing: GerfautSpacing.sm + GerfautSpacing.xs,
      children: [
        _QuickFact(
          label: 'Transaction ID',
          tokens: tokens,
          child: AddressChip(
            value: summary.txid,
            head: 8,
            tail: 8,
            kind: 'transaction ID',
            spoken: spokenTxid(summary.txid),
          ),
        ),
        _QuickFact(
          label: 'Date',
          tokens: tokens,
          // On the line of the identifier beside it, which stands in the
          // middle of its chip.
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: GerfautTouch.target),
            child: Align(
              alignment: Alignment.centerLeft,
              widthFactor: 1,
              heightFactor: 1,
              child: confirmed && at != null
                  ? FactValue(formatTimestamp(at), tokens)
                  : FactValue('not yet mined', tokens, muted: true),
            ),
          ),
        ),
      ],
    );
  }
}

/// One of those two: its name over its value, so the row folds into
/// as many lines as the phone needs and never truncates a value.
class _QuickFact extends StatelessWidget {
  const _QuickFact({
    required this.label,
    required this.child,
    required this.tokens,
  });

  final String label;
  final Widget child;
  final GerfautTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        FieldLabel(label, tokens: tokens),
        const SizedBox(height: GerfautSpacing.xs),
        child,
      ],
    );
  }
}

/// The facts one goes looking for rather than reads, in one card under
/// the lists: sizes, options, and what the fee cost.
class _TechnicalCard extends StatelessWidget {
  const _TechnicalCard({required this.detail, required this.tokens});

  final TxDetail detail;
  final GerfautTokens tokens;

  @override
  Widget build(BuildContext context) {
    final summary = detail.summary;
    final extras = detail.extras;
    return FactsCard(
      title: 'Technical',
      tokens: tokens,
      rows: [
        // The height, said in full and with its name on it. The hero
        // carries "block N" beside the status pill, which reads as part
        // of the state; this row is where somebody comparing it against
        // another tool goes looking for it.
        FactRow(
          label: 'Block',
          tokens: tokens,
          child: summary.status.confirmed
              ? FactValue(groupThousands('${summary.status.height}'), tokens)
              : FactValue('—', tokens, muted: true),
        ),
        FactRow(
          label: 'Confirmations',
          tokens: tokens,
          child: FactValue(groupThousands('${summary.confirmations}'), tokens),
        ),
        if (extras != null)
          FactRow(
            label: 'Size',
            tokens: tokens,
            child: FactValue(
              '${groupThousands('${extras.sizeBytes}')} B',
              tokens,
            ),
          ),
        FactRow(
          label: 'Virtual size',
          tokens: tokens,
          child: FactValue(
            '${groupThousands('${extras?.vsize ?? detail.vsize}')} vB',
            tokens,
          ),
        ),
        if (extras != null) ...[
          FactRow(
            label: 'Weight',
            tokens: tokens,
            child: FactValue(
              '${groupThousands('${extras.weightWu}')} WU',
              tokens,
            ),
          ),
          FactRow(
            label: 'Version',
            tokens: tokens,
            child: FactValue('${extras.version}', tokens),
          ),
          // Decoded, as on the broadcast preview: printed raw, a
          // time-based locktime reads as an absurd block height.
          FactRow(
            label: 'Locktime',
            tokens: tokens,
            child: FactValue(
              formatLocktime(extras.locktime),
              tokens,
              muted: extras.locktime <= 0,
            ),
          ),
          FactRow(
            label: 'Sigops',
            tokens: tokens,
            child: FactValue(groupThousands('${extras.sigops}'), tokens),
          ),
        ],
        FactRow(
          label: 'Fee',
          tokens: tokens,
          child: summary.feeSats != null
              ? _FeeValue(sats: summary.feeSats!)
              : FactValue('n/a', tokens, muted: true),
        ),
        FactRow(
          label: 'Fee rate',
          tokens: tokens,
          child: FactValue(
            detail.feeRateSatVb != null
                ? '${detail.feeRateSatVb!.toStringAsFixed(1)} sat/vB'
                : 'n/a',
            tokens,
            muted: detail.feeRateSatVb == null,
          ),
        ),
        if (extras != null)
          FactRow(
            label: 'Flags',
            tokens: tokens,
            child: _Flags(
              extras: extras,
              outputs: detail.outputs,
              tokens: tokens,
            ),
          ),
      ],
    );
  }
}

/// Fee in the chosen unit, no fiat: the facts stay scannable.
class _FeeValue extends ConsumerWidget {
  const _FeeValue({required this.sats});

  final int sats;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final masked = ref.watch(maskedProvider);
    final unit = ref.watch(unitProvider);
    return FactValue(masked ? maskedValue : formatAmount(sats, unit), tokens);
  }
}

enum _BadgeTone { neutral, pending, confirmed, accent }

/// One feature chip: icon, label, and a tone that carries the meaning.
/// Every tone shares the same bordered anatomy. The explanation rides
/// a long-press tooltip, which also serves as the accessibility label.
class _Badge extends StatelessWidget {
  const _Badge({
    required this.tone,
    required this.label,
    required this.tokens,
    required this.hint,
    required this.icon,
  });

  final _BadgeTone tone;
  final String label;
  final GerfautTokens tokens;

  /// What the badge means, in one line.
  final String hint;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final (Color fill, Color ink, Color outline) = switch (tone) {
      _BadgeTone.pending => (
        tokens.pendingSurface,
        tokens.pending,
        tokens.pending.withValues(alpha: 0.25),
      ),
      _BadgeTone.confirmed => (
        tokens.confirmedSurface,
        tokens.confirmed,
        tokens.confirmed.withValues(alpha: 0.25),
      ),
      _BadgeTone.accent => (
        tokens.primary.withValues(alpha: 0.08),
        tokens.primary,
        tokens.primary.withValues(alpha: 0.25),
      ),
      _BadgeTone.neutral => (
        tokens.surfaceSunken,
        tokens.textMuted,
        tokens.border,
      ),
    };
    return Tooltip(
      message: hint,
      triggerMode: TooltipTriggerMode.longPress,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: GerfautSpacing.sm,
          vertical: 2,
        ),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(GerfautRadius.full),
          border: Border.all(color: outline),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            WordGlyph(icon, size: 12, color: ink),
            const SizedBox(width: GerfautSpacing.xs),
            // A chip stays one line, and at a large text size the long
            // ones — a pool name behind "Coinbase" — are wider than the
            // card: the end gives way, the tooltip still has it whole.
            Flexible(
              child: Text(
                label,
                style: tokens.figureOf(
                  size: 11,
                  weight: FontWeight.w500,
                  color: ink,
                ),
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The transaction's options as a tidy row of chips inside the facts.
/// The locktime value lives on its own line, so its chip stays bare.
///
/// A flag is named the way the chain names it: `RBF`, never
/// "Replaceable". That is the word people look for on the page, and
/// the only one they will meet again in another wallet.
class _Flags extends StatelessWidget {
  const _Flags({
    required this.extras,
    required this.outputs,
    required this.tokens,
  });

  final TxExtras extras;
  final List<TxIo> outputs;
  final GerfautTokens tokens;

  @override
  Widget build(BuildContext context) {
    final hasOpReturn = outputs.any((io) => io.opReturn != null);
    return Wrap(
      alignment: WrapAlignment.end,
      spacing: GerfautSpacing.sm,
      runSpacing: GerfautSpacing.sm,
      children: [
        if (extras.isCoinbase)
          _Badge(
            tone: _BadgeTone.confirmed,
            icon: LucideIcons.pickaxe,
            label:
                'Coinbase'
                '${extras.coinbasePool != null ? ' · ${extras.coinbasePool}' : ''}',
            hint: 'Coinbase: the block reward, coins minted by the miner',
            tokens: tokens,
          )
        else if (extras.rbfSignaled)
          _Badge(
            tone: _BadgeTone.pending,
            icon: LucideIcons.repeat2,
            label: 'RBF',
            hint: 'RBF: the sender can still bump the fee (BIP-125)',
            tokens: tokens,
          )
        else
          _Badge(
            tone: _BadgeTone.neutral,
            icon: LucideIcons.lock,
            label: 'Final',
            hint: 'Final: no input signals replace-by-fee',
            tokens: tokens,
          ),
        if (extras.segwit)
          _Badge(
            tone: _BadgeTone.accent,
            icon: LucideIcons.layers,
            label: 'SegWit',
            hint: 'At least one input carries witness data',
            tokens: tokens,
          ),
        if (extras.taproot)
          _Badge(
            tone: _BadgeTone.accent,
            icon: LucideIcons.sprout,
            label: 'Taproot',
            hint: 'At least one input spends a Taproot output',
            tokens: tokens,
          ),
        if (extras.locktime > 0)
          _Badge(
            tone: _BadgeTone.neutral,
            icon: LucideIcons.clock,
            label: 'Locktime',
            // Above the threshold the field names a moment, not a
            // block: one hint for both was wrong half the time.
            hint: locktimeHint(extras.locktime),
            tokens: tokens,
          ),
        if (hasOpReturn)
          _Badge(
            tone: _BadgeTone.pending,
            icon: LucideIcons.scrollText,
            label: 'OP_RETURN',
            hint: 'An output carries data instead of spendable coins',
            tokens: tokens,
          ),
      ],
    );
  }
}

/// The raw serialized transaction, collapsed by default behind a
/// disclosure row; the revealed hex scrolls and copies in one tap.
class _RawTransaction extends StatefulWidget {
  const _RawTransaction({required this.hex, required this.tokens});

  final String hex;
  final GerfautTokens tokens;

  @override
  State<_RawTransaction> createState() => _RawTransactionState();
}

class _RawTransactionState extends State<_RawTransaction> {
  bool _open = false;
  bool _copied = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.hex));
    if (!mounted) return;
    setState(() => _copied = true);
    Toast.of(context).show('Copied');
    await Future<void>.delayed(GerfautMotion.hold);
    if (mounted) setState(() => _copied = false);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = widget.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // One node: a button that says whether the raw bytes are open.
        MergeSemantics(
          child: Semantics(
            button: true,
            expanded: _open,
            child: InkWell(
              borderRadius: BorderRadius.circular(GerfautRadius.sm),
              onTap: () => setState(() => _open = !_open),
              // A full touch target around a one-line disclosure.
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: GerfautTouch.target,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _open
                          ? LucideIcons.chevronDown
                          : LucideIcons.chevronRight,
                      size: 14,
                      color: tokens.textMuted,
                    ),
                    const SizedBox(width: GerfautSpacing.xs),
                    // Tracked and uppercase, the label runs past the edge of
                    // a phone at a large text size: it wraps instead.
                    Flexible(
                      child: FieldLabel('Raw transaction', tokens: tokens),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        // The bytes open their place rather than pushing the page down
        // in one jump.
        OpeningPlace(child: _open ? _bytes(tokens) : null),
      ],
    );
  }

  Widget _bytes(GerfautTokens tokens) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: GerfautSpacing.xs),
        Stack(
          children: [
            Container(
              width: double.infinity,
              constraints: const BoxConstraints(maxHeight: 180),
              decoration: BoxDecoration(
                color: tokens.surfaceSunken,
                borderRadius: BorderRadius.circular(GerfautRadius.md),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  GerfautSpacing.md,
                  GerfautSpacing.md,
                  GerfautSpacing.xxl,
                  GerfautSpacing.md,
                ),
                child: Text(
                  widget.hex,
                  style: tokens.data.copyWith(color: tokens.textMuted),
                ),
              ),
            ),
            Positioned(
              top: GerfautSpacing.xs,
              right: GerfautSpacing.xs,
              child: IconButton(
                onPressed: _copy,
                tooltip: 'Copy raw transaction',
                iconSize: 16,
                icon: CopyGlyph(copied: _copied, color: tokens.textMuted),
              ),
            ),
          ],
        ),
        const SizedBox(height: GerfautSpacing.sm),
      ],
    );
  }
}

enum _IoSide { input, output }

/// Inputs or outputs as one register, a sliver of the page: a role chip,
/// the address, the amount. Wallet rows carry a Glacier wash and an
/// emphasized chip.
class _IoList extends StatelessWidget {
  const _IoList({
    required this.title,
    required this.entries,
    required this.side,
    required this.extras,
    required this.reused,
    required this.coinbaseValue,
    required this.tokens,
  });

  final String title;
  final List<TxIo> entries;
  final _IoSide side;
  final TxExtras? extras;

  /// The wallet's own addresses that are reused.
  final List<String> reused;

  /// Sum of the outputs: what a coinbase input actually creates.
  final int? coinbaseValue;
  final GerfautTokens tokens;

  @override
  Widget build(BuildContext context) {
    final coinbase = side == _IoSide.input && (extras?.isCoinbase ?? false);
    return SliverRegister(
      head: IoListHeading(
        title: title,
        count: entries.length,
        // A coinbase input spends nothing: what the side carries is
        // the sum of the outputs, the same figure its row states.
        totalSats: sideTotal(
          entries.map(
            (io) => io.valueSats ?? (coinbase ? coinbaseValue : null),
          ),
        ),
      ),
      rowCount: entries.length,
      rowBuilder: (index) {
        final io = entries[index];
        return _IoRow(
          io: io,
          side: side,
          coinbase: coinbase,
          extras: extras,
          reused: io.isMine && reused.contains(io.address),
          coinbaseValue: coinbaseValue,
          tokens: tokens,
        );
      },
    );
  }
}

/// One input or output: role chip, identity, amount.
class _IoRow extends StatelessWidget {
  const _IoRow({
    required this.io,
    required this.side,
    required this.coinbase,
    required this.extras,
    required this.reused,
    required this.coinbaseValue,
    required this.tokens,
  });

  final TxIo io;
  final _IoSide side;
  final bool coinbase;
  final TxExtras? extras;
  final bool reused;
  final int? coinbaseValue;
  final GerfautTokens tokens;

  @override
  Widget build(BuildContext context) {
    final mine = io.isMine;
    final value = io.valueSats ?? (coinbase ? coinbaseValue : null);
    return IoRow(
      mine: mine,
      chip: _RoleChip(io: io, side: side, coinbase: coinbase, tokens: tokens),
      identity: _IoIdentity(
        io: io,
        side: side,
        coinbase: coinbase,
        extras: extras,
        reused: reused,
        tokens: tokens,
      ),
      amount: UnitAmount(sats: value, tokens: tokens),
    );
  }
}

/// What the row is about: the address with its wallet role, the
/// coinbase attribution, or the OP_RETURN payload preview.
class _IoIdentity extends StatelessWidget {
  const _IoIdentity({
    required this.io,
    required this.side,
    required this.coinbase,
    required this.extras,
    required this.reused,
    required this.tokens,
  });

  final TxIo io;
  final _IoSide side;
  final bool coinbase;
  final TxExtras? extras;
  final bool reused;
  final GerfautTokens tokens;

  /// "block 148 589 · Foundry USA": a coinbase input spends nothing,
  /// so the row states where the coins come from instead.
  String get _coinbaseLine {
    final height = extras?.coinbaseHeight;
    final pool = extras?.coinbasePool;
    final origin = height != null
        ? 'block ${groupThousands('$height')}'
        : 'newly minted';
    return '$origin${pool != null ? ' · $pool' : ''}';
  }

  Widget _subline(String text) {
    return Text(
      text,
      style: tokens.bodySmall.copyWith(fontSize: 11, color: tokens.textMuted),
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
    );
  }

  @override
  Widget build(BuildContext context) {
    final opReturn = io.opReturn;
    final main = tokens.bodySmall.copyWith(
      fontSize: 13,
      fontWeight: FontWeight.w500,
      fontVariations: const [FontVariation('wght', 500)],
    );
    final List<Widget> lines;
    if (opReturn != null) {
      lines = [
        Text(
          'OP_RETURN',
          style: main.copyWith(color: tokens.pending),
          maxLines: 1,
          softWrap: false,
        ),
        OpReturnPreview(data: opReturn),
      ];
    } else if (coinbase) {
      lines = [
        Text('Coinbase', style: main, maxLines: 1, softWrap: false),
        Tooltip(
          message: extras?.coinbaseTag ?? _coinbaseLine,
          triggerMode: TooltipTriggerMode.longPress,
          child: _subline(_coinbaseLine),
        ),
      ];
    } else if (io.address != null) {
      // The role chip and the accent wash say what the address is to
      // this wallet. Spelling it out again under it cost a line on
      // every wallet row, on the screen with the least room to spare.
      lines = [
        AddressChip(value: io.address!, head: 10, tail: 8, emphasis: io.isMine),
        if (reused) const ReusedMark(),
      ];
    } else {
      lines = [
        Text(
          side == _IoSide.input ? 'Unknown input' : 'Script output',
          style: tokens.bodySmall.copyWith(
            fontSize: 13,
            color: tokens.textMuted,
          ),
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
        ),
      ];
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (index, line) in lines.indexed) ...[
          if (index > 0) const SizedBox(height: 2),
          line,
        ],
      ],
    );
  }
}

/// Role chip: a 32px square that says what this row does for the
/// watched wallet, in one icon. The hint rides a long-press tooltip.
class _RoleChip extends StatelessWidget {
  const _RoleChip({
    required this.io,
    required this.side,
    required this.coinbase,
    required this.tokens,
  });

  final TxIo io;
  final _IoSide side;
  final bool coinbase;
  final GerfautTokens tokens;

  @override
  Widget build(BuildContext context) {
    final (IconData icon, Color ink, Color fill, String hint) = switch (io) {
      _ when coinbase => (
        LucideIcons.pickaxe,
        tokens.textMuted,
        tokens.surfaceSunken,
        'Newly minted coins',
      ),
      _ when io.opReturn != null => (
        LucideIcons.scrollText,
        tokens.pending,
        tokens.pendingChip,
        'Data output',
      ),
      _ when !io.isMine => (
        LucideIcons.arrowUpRight,
        tokens.textMuted,
        tokens.surfaceSunken,
        side == _IoSide.input ? 'External input' : 'External output',
      ),
      _ when side == _IoSide.input => (
        LucideIcons.wallet,
        tokens.primary,
        tokens.primary.withValues(alpha: 0.10),
        'Spent from this wallet',
      ),
      _ when io.change => (
        LucideIcons.undo2,
        tokens.primary,
        tokens.primary.withValues(alpha: 0.10),
        'Change back to this wallet',
      ),
      _ => (
        LucideIcons.arrowDownLeft,
        tokens.primary,
        tokens.primary.withValues(alpha: 0.10),
        'Received by this wallet',
      ),
    };
    return Tooltip(
      message: hint,
      triggerMode: TooltipTriggerMode.longPress,
      child: IconChip(icon: icon, ink: ink, fill: fill),
    );
  }
}
