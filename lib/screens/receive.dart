import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../src/format.dart';
import '../src/models.dart';
import '../src/state.dart';
import '../theme/tokens.dart';
import '../widgets/address_chip.dart';
import '../widgets/amounts.dart';
import '../widgets/app_bar.dart';
import '../widgets/buttons.dart';
import '../widgets/count_badge.dart';
import '../widgets/fitted_text.dart';
import '../widgets/load_failure.dart';
import '../widgets/motion.dart';
import '../widgets/notice.dart';
import '../widgets/section_card.dart';
import '../widgets/strip.dart';
import '../widgets/status_pill.dart';
import '../widgets/toast.dart';
import '../widgets/page_edges.dart';
import '../widgets/readable_width.dart';
import '../widgets/setting_switch.dart';
import '../widgets/dialog.dart';

/// Side of the small QR code in the address block; tapping it opens the
/// large one.
const double _qrSide = 140;

/// Rows an address card shows before "Show all".
const int _collapsedRows = 5;

/// The most addresses the core lists per keychain, the first ones.
const int _listedCap = 200;

/// How far past the next unused address the screen peeks: the core
/// derives no more upcoming addresses than this at once.
const int maxReceivePeek = 200;

/// Which addresses the cards list.
enum _Listed { all, unused, reused }

/// The longest run of unused addresses, one after the other on the
/// derivation path, before the one at [position] in [entries].
///
/// This is what the gap limit counts: software that scans stops after
/// that many unused addresses in a row. The core skips an upcoming
/// address a payment already reached, so a jump in the indexes is a
/// used address, and the run starts over after it. Every address
/// before the first entry, the next unused one, is used.
int unusedInARow(List<AddressEntry> entries, int position) {
  var longest = 0;
  var run = 0;
  for (var k = 0; k < position; k++) {
    if (k > 0 && entries[k].index != entries[k - 1].index + 1) run = 0;
    run += 1;
    if (run > longest) longest = run;
  }
  return longest;
}

/// Receive: the next unused address first, with its QR code, copy with
/// explicit feedback and a way to skip ahead; then the audit of every
/// revealed address, external and change in their own cards. The whole
/// screen scrolls as one. Single-address wallets show their one address
/// and one card.
class ReceiveScreen extends ConsumerStatefulWidget {
  const ReceiveScreen({super.key, required this.walletId});

  final String walletId;

  @override
  ConsumerState<ReceiveScreen> createState() => _ReceiveScreenState();
}

class _ReceiveScreenState extends ConsumerState<ReceiveScreen> {
  /// The reused addresses alone, for this visit: a look, not a setting.
  bool _askedReused = false;

  bool _copied = false;

  /// Peek distance past the next unused address, in addresses offered:
  /// the core skips one a payment already reached, so this is not an
  /// index. Each address the screen shows is kept revealed: shown, it
  /// counts as handed out, a sync watches it, and New address never
  /// offers it again. Leaving the screen returns to the first unused one.
  int _offset = 0;

  /// What New address is doing.
  _NewAddress _newAddress = const _NewAddressIdle();

  /// Addresses already asked to be kept revealed, by wallet and index:
  /// asked once each, and again the next time one shows after a failure.
  final Set<(String, int)> _revealAsked = {};

  /// Every address shown in this visit, by wallet and index: New address
  /// passes them over before the core has kept them revealed, and even
  /// if it failed to.
  final Set<(String, int)> _shownHere = {};

  /// The address on screen, by wallet and index, and whether it was
  /// shown before it got there: revealed by an earlier visit or a sync,
  /// or seen earlier in this visit. Read once, on arrival: the screen
  /// reveals the address it shows, and that must not count.
  (String, int)? _onScreen;
  bool _shownBefore = false;

  /// The list last on screen, kept while the next one is read: a longer
  /// peek is another request, and the address stays in view meanwhile.
  List<AddressEntry>? _shown;

  @override
  void didUpdateWidget(ReceiveScreen old) {
    super.didUpdateWidget(old);
    // Another wallet: offsets are not comparable, and what New address
    // was doing concerns the one left.
    if (old.walletId != widget.walletId) {
      _offset = 0;
      _newAddress = const _NewAddressIdle();
      _shown = null;
    }
  }

  /// Moves to [offset], and New address starts over from there.
  void _moveTo(int offset) {
    setState(() {
      _offset = offset;
      _newAddress = const _NewAddressIdle();
    });
  }

  /// New address: reads every upcoming address afresh, the list asked
  /// after the press and not one cached before it.
  void _seekNewAddress() {
    ref.invalidate(
      receiveProvider((walletId: widget.walletId, lookahead: maxReceivePeek)),
    );
    setState(() => _newAddress = _NewAddressSeeking());
  }

  /// The long list is in: the screen moves to the first address past the
  /// one shown that was never revealed. None within reach: it stays, and
  /// says so.
  void _settleSeek(
    _NewAddressSeeking seek,
    List<AddressEntry> list,
    int position,
  ) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Another press, a move or a wallet switch came first.
      if (!mounted || !identical(_newAddress, seek)) return;
      var fresh = -1;
      for (var at = position + 1; at < list.length; at++) {
        if (!list[at].revealed &&
            !_shownHere.contains((widget.walletId, list[at].index))) {
          fresh = at;
          break;
        }
      }
      setState(() {
        if (fresh < 0) {
          _newAddress = const _NewAddressNone();
        } else {
          _newAddress = const _NewAddressIdle();
          _offset = fresh;
        }
      });
    });
  }

  /// On screen: kept revealed. A single address has nothing to reveal
  /// and says it was always given.
  void _keepRevealed(AddressEntry entry) {
    final key = (widget.walletId, entry.index);
    if (key != _onScreen) {
      _onScreen = key;
      _shownBefore = entry.revealed || _shownHere.contains(key);
    }
    _shownHere.add(key);
    if (entry.revealed) return;
    if (!_revealAsked.add(key)) return;
    final container = ProviderScope.containerOf(context, listen: false);
    keepReceiveAddressRevealed(container, key.$1, key.$2).catchError((_) {
      _revealAsked.remove(key);
    });
  }

  Future<void> _copy(String address) async {
    await Clipboard.setData(ClipboardData(text: address));
    if (!mounted) return;
    setState(() => _copied = true);
    Toast.of(context).show('Copied');
    await Future<void>.delayed(GerfautMotion.hold);
    if (mounted) setState(() => _copied = false);
  }

  void _enlarge(String address) {
    showGerfautDialog<void>(
      context: context,
      barrierLabel: 'Close',
      builder: (_) => _QrDialog(address: address),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final meta = ref.watch(snapshotProvider(widget.walletId)).value?.meta;
    final single = meta?.isSingleAddress ?? false;
    final gapLimit = meta?.gapLimit ?? 20;
    // A sync read the wallet again since none was found: a payment may
    // have freed addresses within reach, so New address comes back.
    ref.listen(snapshotProvider(widget.walletId), (before, after) {
      final reread = (before?.isLoading ?? false) && !after.isLoading;
      if (reread && _newAddress is _NewAddressNone) {
        setState(() => _newAddress = const _NewAddressIdle());
      }
    });
    // One more than the address on display: whether the core has a next
    // one to give is then known before the button is pressed. As far as
    // the screen looks while New address seeks one never shown.
    final seek = _newAddress;
    final addresses = ref.watch(
      receiveProvider((
        walletId: widget.walletId,
        lookahead: seek is _NewAddressSeeking
            ? maxReceivePeek
            : min(_offset + 1, maxReceivePeek),
      )),
    );
    final fresh = addresses.value;
    if (fresh != null) _shown = fresh;
    final list = _shown;
    final position = list == null ? 0 : min(_offset, list.length - 1);
    if (seek is _NewAddressSeeking && fresh != null && !addresses.isLoading) {
      _settleSeek(seek, fresh, position);
    }
    final entry = list == null || list.isEmpty ? null : list[position];
    if (entry != null) _keepRevealed(entry);
    // A descriptor without a wildcard has one address, and the core
    // gives it once: nothing to skip to, ever.
    final oneAddress = single || (list != null && list.length == 1);
    final hasNext =
        list != null && list.length > _offset + 1 && _offset < maxReceivePeek;
    final audit = ref.watch(addressListProvider(widget.walletId));
    final unusedOnly = ref.watch(receiveUnusedOnlyProvider);
    // Nothing left to show, after a sync, and the list is back for good.
    final reuse = audit.value?.reuse;
    final reused = reuse is ReusedAddresses && reuse.count > 0 ? reuse : null;
    if (reuse != null && reused == null) _askedReused = false;
    final showReused = _askedReused && reused != null;

    return Scaffold(
      appBar: GerfautAppBar.text('Receive'),
      body: SafeArea(
        // The page runs on behind the system's bar.
        bottom: false,
        child: ReadableWidth(
          // The address page scrolls and stays out of any fade; only the
          // bounded line standing in for it fades between its states.
          child: addresses.hasError
              ? FadeInPlace(
                  state: 'error',
                  child: LoadFailure(
                    what: 'The receive address',
                    error: addresses.error,
                    onRetry: () => ref.invalidate(receiveProvider),
                  ),
                )
              : entry == null
              ? FadeInPlace(
                  state: 'loading',
                  child: Center(
                    child: Text(
                      'Deriving address…',
                      style: tokens.bodySmall.copyWith(color: tokens.textMuted),
                    ),
                  ),
                )
              : SliverPage(
                  slivers: [
                    SliverList.list(
                      children: [
                        // A watched address has one row: nothing to filter.
                        // Waits for the wallet, so the switch never shows
                        // only to go.
                        if (meta != null && !single) ...[
                          _UnusedOnlySwitch(
                            // Off while the reused ones are shown: the two
                            // never list together, and turning it on leaves
                            // them.
                            value: unusedOnly && !showReused,
                            onChanged: (on) {
                              setState(() => _askedReused = false);
                              ref
                                  .read(receiveUnusedOnlyProvider.notifier)
                                  .persist(on);
                            },
                          ),
                          const SizedBox(height: GerfautSpacing.sm),
                        ],
                        _AddressBlock(
                          entry: entry,
                          single: single,
                          oneAddress: oneAddress,
                          // One address to give is always the one shown
                          // before: nothing to warn about.
                          shownBefore: !oneAddress && _shownBefore,
                          neverSynced:
                              meta != null && !single && meta.lastSync == null,
                          offset: _offset,
                          gap: unusedInARow(
                            list!,
                            min(_offset, list.length - 1),
                          ),
                          hasNext: hasNext,
                          gapLimit: gapLimit,
                          copied: _copied,
                          onCopy: () => _copy(entry.address),
                          onEnlarge: () => _enlarge(entry.address),
                          onNext: () =>
                              _moveTo(min(_offset + 1, maxReceivePeek)),
                          onFirst: () => _moveTo(0),
                          newAddress: seek,
                          onNewAddress: _seekNewAddress,
                        ),
                        const SizedBox(height: GerfautSpacing.lg),
                      ],
                    ),
                    ..._auditCards(
                      tokens,
                      audit,
                      single,
                      meta?.network,
                      reused: reused,
                      listed: showReused
                          ? _Listed.reused
                          : unusedOnly && !single
                          ? _Listed.unused
                          : _Listed.all,
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  /// The revealed addresses, one card per keychain, as slivers.
  List<Widget> _auditCards(
    GerfautTokens tokens,
    AsyncValue<AddressList> audit,
    bool single,
    Network? network, {
    required ReusedAddresses? reused,
    required _Listed listed,
  }) {
    final list = audit.value;
    if (list == null && audit.hasError) {
      return [
        SliverToBoxAdapter(
          child: LoadFailure(
            what: 'The addresses',
            error: audit.error,
            centered: false,
            onRetry: () => ref.invalidate(addressListProvider(widget.walletId)),
          ),
        ),
      ];
    }
    // The network comes with the wallet, which is in hand whenever this
    // page is: an address's fiat value depends on it.
    if (list == null || network == null) {
      return [
        SliverToBoxAdapter(
          child: Text(
            'Loading addresses…',
            style: tokens.bodySmall.copyWith(color: tokens.textMuted),
          ),
        ),
      ];
    }
    final reuse = list.reuse;
    final only = listed == _Listed.reused ? reused : null;
    return [
      if (reused != null)
        SliverList.list(
          children: [
            _ReusedNote(
              count: reused.count,
              shown: only != null,
              onShow: (shown) => setState(() => _askedReused = shown),
            ),
            const SizedBox(height: GerfautSpacing.gutter),
          ],
        ),
      if (single)
        _AddressCard(
          title: 'Watched address',
          rows: list.external,
          network: network,
          listed: listed,
        )
      else ...[
        // Keyed: the note above comes and goes with a sync, and each
        // card stays as folded as it was.
        _AddressCard(
          key: const ValueKey('external'),
          title: 'External',
          hint: 'Receive addresses, in derivation order.',
          rows: only?.external ?? list.external,
          network: network,
          listed: listed,
          capped: list.truncated && list.external.length >= _listedCap,
        ),
        const SliverToBoxAdapter(
          child: SizedBox(height: GerfautSpacing.gutter),
        ),
        _AddressCard(
          key: const ValueKey('change'),
          title: 'Change',
          hint: 'Internal addresses used by outgoing transactions.',
          rows: only?.internal ?? list.internal,
          network: network,
          emptyText: 'No change addresses revealed yet.',
          listed: listed,
          capped: list.truncated && list.internal.length >= _listedCap,
        ),
      ],
      SliverList.list(
        children: [
          if (only?.truncated ?? list.truncated) ...[
            const SizedBox(height: GerfautSpacing.sm),
            Text(
              only != null
                  ? 'Only the first $_listedCap reused addresses of each '
                        'keychain are listed.'
                  : 'Long keychains are capped: only the first $_listedCap '
                        'addresses of each are listed.',
              style: tokens.bodySmall.copyWith(color: tokens.textMuted),
            ),
          ],
          if (reuse is OneAddressPaid && reuse.payments > 1) ...[
            const SizedBox(height: GerfautSpacing.sm),
            Text(
              _oneAddressWords(reuse),
              style: tokens.bodySmall.copyWith(color: tokens.textMuted),
            ),
          ],
        ],
      ),
    ];
  }
}

/// What New address is doing.
sealed class _NewAddress {
  const _NewAddress();
}

/// Waiting for a press.
final class _NewAddressIdle extends _NewAddress {
  const _NewAddressIdle();
}

/// Reading every upcoming address for one never shown. Each press makes
/// its own: an answer for an earlier press is told apart and dropped.
final class _NewAddressSeeking extends _NewAddress {}

/// Every upcoming address within reach was shown before.
final class _NewAddressNone extends _NewAddress {
  const _NewAddressNone();
}

/// The address on offer: a small QR code beside its identity, the full
/// address in mono, the actions, and the warnings that go with it.
class _AddressBlock extends StatelessWidget {
  const _AddressBlock({
    required this.entry,
    required this.single,
    required this.oneAddress,
    required this.shownBefore,
    required this.neverSynced,
    required this.offset,
    required this.gap,
    required this.hasNext,
    required this.gapLimit,
    required this.copied,
    required this.onCopy,
    required this.onEnlarge,
    required this.onNext,
    required this.onFirst,
    required this.newAddress,
    required this.onNewAddress,
  });

  final AddressEntry entry;
  final bool single;

  /// Only one address to give, a watched one or a descriptor without a
  /// wildcard: no way to skip ahead.
  final bool oneAddress;

  /// Shown before it reached the screen: on an earlier visit, after a
  /// restart too, or earlier in this one.
  final bool shownBefore;

  /// Nothing was read from the chain yet: an address the wallet has only
  /// derived is not one it knows to be unused.
  final bool neverSynced;
  final int offset;

  /// The longest run of unused addresses before the one on offer.
  final int gap;

  /// Whether the core has another address past this one to offer.
  final bool hasNext;
  final int gapLimit;
  final bool copied;
  final VoidCallback onCopy;
  final VoidCallback onEnlarge;
  final VoidCallback onNext;
  final VoidCallback onFirst;

  /// What New address is doing.
  final _NewAddress newAddress;
  final VoidCallback onNewAddress;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final label = single
        ? 'WATCHED ADDRESS'
        : neverSynced
        ? 'ADDRESS · INDEX ${entry.index}'
        : offset == 0
        ? 'NEXT UNUSED ADDRESS · INDEX ${entry.index}'
        : 'UNUSED ADDRESS · INDEX ${entry.index}';
    final addressStyle = tokens.data.copyWith(
      fontSize: tokens.body.fontSize,
      height: 1.5,
    );
    // Beside the code, words this large would break inside.
    final large = largeText(context);
    final code = Semantics(
      button: true,
      label: 'Enlarge the address QR code',
      child: InkWell(
        borderRadius: BorderRadius.circular(GerfautRadius.lg),
        onTap: onEnlarge,
        child: _QrCard(address: entry.address, side: _qrSide),
      ),
    );
    final origin = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        JoinedText(
          label,
          style: tokens.label.copyWith(color: tokens.textMuted),
        ),
        if (entry.derivation != null) ...[
          const SizedBox(height: GerfautSpacing.sm),
          Text(
            'DERIVATION PATH',
            style: tokens.label.copyWith(color: tokens.textMuted),
          ),
          const SizedBox(height: 2),
          Text(entry.derivation!, style: tokens.data),
        ],
        const SizedBox(height: GerfautSpacing.sm),
        Text(
          'Tap the code to enlarge it.',
          style: tokens.bodySmall.copyWith(color: tokens.textMuted),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // One card for the address: its code and where it comes from, and
        // on the band at its foot the address itself, whole.
        Container(
          decoration: SectionCard.frame(tokens),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.all(GerfautSpacing.md),
                child: large
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          code,
                          const SizedBox(height: GerfautSpacing.md),
                          origin,
                        ],
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          code,
                          const SizedBox(width: GerfautSpacing.md),
                          Expanded(child: origin),
                        ],
                      ),
              ),
              Strip(
                place: StripPlace.foot,
                padding: const EdgeInsets.all(GerfautSpacing.md),
                child: GroupedAddress(entry.address, style: addressStyle),
              ),
            ],
          ),
        ),
        // Still the first address nobody paid, so still the one offered:
        // whoever was shown it may have kept it. Read before copying; the
        // choice is the user's, so amber, and no block.
        if (neverSynced || shownBefore) ...[
          const SizedBox(height: GerfautSpacing.md),
          GerfautNotice(
            tone: NoticeTone.info,
            message: neverSynced
                ? 'This wallet has not synced yet, so this address may already '
                      'have been used. Sync before you share it.'
                : 'This address may have been shown before. Make sure it was '
                      'not already used or given to someone.',
          ),
        ],
        const SizedBox(height: GerfautSpacing.md),
        PrimaryButton(
          label: copied ? 'Copied' : 'Copy address',
          icon: copied ? LucideIcons.check : LucideIcons.copy,
          expand: true,
          onPressed: onCopy,
        ),
        if (!oneAddress) ...[
          const SizedBox(height: GerfautSpacing.sm),
          ActionGrid(
            actions: [
              RowAction(
                label: 'Next address',
                icon: LucideIcons.skipForward,
                onPressed: hasNext ? onNext : null,
              ),
              if (offset > 0)
                RowAction(
                  label: 'First unused',
                  icon: LucideIcons.rotateCcw,
                  onPressed: onFirst,
                ),
              // With the note: the way to an address nobody was shown, for
              // whoever would rather not use this one. Not where the screen
              // can go no further, nor once it found none within reach.
              if (shownBefore && hasNext && newAddress is! _NewAddressNone)
                RowAction(
                  label: 'New address',
                  busyLabel: newAddress is _NewAddressSeeking
                      ? 'New address'
                      : null,
                  icon: LucideIcons.plus,
                  onPressed: onNewAddress,
                ),
            ],
          ),
          if (newAddress is _NewAddressNone) ...[
            const SizedBox(height: GerfautSpacing.sm),
            // It lands in reaction to the tap, and nothing else on the
            // screen says why the address did not change.
            Semantics(
              container: true,
              liveRegion: true,
              child: Text(
                'Every address within $maxReceivePeek of the first unused '
                'one was shown before. Use one of them, or wait for a '
                'payment to free the next ones.',
                style: tokens.bodySmall.copyWith(color: tokens.textMuted),
              ),
            ),
          ],
          if (!hasNext && offset > 0) ...[
            const SizedBox(height: GerfautSpacing.sm),
            Text(
              'Gerfaut offers at most $maxReceivePeek addresses past the '
              'next unused one.',
              style: tokens.bodySmall.copyWith(color: tokens.textMuted),
            ),
          ],
        ],
        if (!oneAddress && gap >= gapLimit) ...[
          const SizedBox(height: GerfautSpacing.md),
          // Peeking this far outruns what scanning software derives:
          // state it in the pending tint, not as an alarm.
          GerfautNotice(
            tone: NoticeTone.info,
            message:
                '$gap unused addresses in a row come before this one, '
                'beyond the gap limit of $gapLimit: other wallet software may '
                'not detect funds received here.',
          ),
        ],
        const SizedBox(height: GerfautSpacing.md),
        // The one warning that must not read as small print: a
        // highlighted panel, not a muted footnote.
        const GerfautNotice(
          tone: NoticeTone.alert,
          message:
              'Verify this address on your signing device before sharing it.',
          hint:
              'Gerfaut only watches: it never holds the private keys behind '
              'it.',
        ),
      ],
    );
  }
}

/// A QR code on its white card. QR codes stay dark on light in every
/// theme: scanners expect it.
class _QrCard extends StatelessWidget {
  const _QrCard({required this.address, required this.side});

  final String address;
  final double side;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    return Container(
      width: side,
      height: side,
      padding: const EdgeInsets.all(GerfautSpacing.sm),
      decoration: BoxDecoration(
        color: GerfautQr.background,
        borderRadius: BorderRadius.circular(GerfautRadius.lg),
        border: Border.all(color: tokens.border),
      ),
      child: _Code(address: address),
    );
  }
}

class _Code extends StatelessWidget {
  const _Code({required this.address});

  final String address;

  @override
  Widget build(BuildContext context) => QrImageView(
    data: address,
    backgroundColor: GerfautQr.background,
    eyeStyle: const QrEyeStyle(
      eyeShape: QrEyeShape.square,
      color: GerfautQr.foreground,
    ),
    dataModuleStyle: const QrDataModuleStyle(
      dataModuleShape: QrDataModuleShape.square,
      color: GerfautQr.foreground,
    ),
    padding: EdgeInsets.zero,
  );
}

/// The QR code at a size a camera reads from across a table, its address
/// under it, both on one white sheet in either theme: on the dimmed page
/// the address was written across whatever lay behind it. A tap anywhere,
/// Escape or back closes it.
class _QrDialog extends StatelessWidget {
  const _QrDialog({required this.address});

  final String address;

  /// How much of the sheet's width the code takes. What is left on each
  /// side is an eighth: four modules or more for any address, the white a
  /// scanner needs to find the edges.
  static const double _share = 0.75;

  @override
  Widget build(BuildContext context) {
    final style = GerfautTokens.light;
    final width =
        MediaQuery.sizeOf(context).shortestSide - 2 * GerfautSpacing.md;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).pop(),
      },
      child: Focus(
        autofocus: true,
        child: Semantics(
          button: true,
          label: 'Close the address QR code',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.of(context).pop(),
            child: SafeArea(
              minimum: const EdgeInsets.all(GerfautSpacing.md),
              child: Center(
                child: Container(
                  width: width,
                  padding: const EdgeInsets.only(bottom: GerfautSpacing.md),
                  decoration: BoxDecoration(
                    color: GerfautQr.background,
                    borderRadius: BorderRadius.circular(GerfautRadius.lg),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // The lines under it come first: a long address in
                      // large text takes from the code, not off the screen.
                      Flexible(
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: FractionallySizedBox(
                            widthFactor: _share,
                            heightFactor: _share,
                            child: _Code(address: address),
                          ),
                        ),
                      ),
                      // The address under its code, whole, as on the desktop
                      // app: whoever scans it can compare both ends with
                      // what their screen shows.
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: GerfautSpacing.md,
                        ),
                        child: GroupedAddress(
                          address,
                          style: style.data.copyWith(
                            color: style.text,
                            decoration: TextDecoration.none,
                          ),
                          selectable: false,
                          centered: true,
                        ),
                      ),
                      const SizedBox(height: GerfautSpacing.md),
                      Text(
                        'Tap anywhere to close',
                        style: style.bodySmall.copyWith(
                          color: style.textMuted,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Unused addresses only", at the head of the page: a switch, since it
/// takes effect at once. One stop for a screen reader, read with its
/// name; the name takes a tap too. Kept for every wallet and every
/// launch.
class _UnusedOnlySwitch extends StatelessWidget {
  const _UnusedOnlySwitch({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    return MergeSemantics(
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: () => onChanged(!value),
              child: Text(
                'Unused addresses only',
                style: tokens.bodySmall.copyWith(
                  color: tokens.text,
                  fontWeight: FontWeight.w500,
                  fontVariations: const [FontVariation('wght', 500)],
                ),
              ),
            ),
          ),
          const SizedBox(width: GerfautSpacing.sm),
          GerfautSwitch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

/// The one line a wallet with a single address gets: it is used for
/// every payment by nature, so nothing is marked. The count stops at the
/// history loaded, and says so.
String _oneAddressWords(OneAddressPaid reuse) {
  final paid = groupThousands('${reuse.payments}');
  return reuse.partial
      ? 'Of the transactions loaded so far, $paid paid this address, and '
            'anyone who knows it can link them together.'
      : '$paid transactions paid this address, and anyone who knows it can '
            'link them together.';
}

/// The addresses more than one transaction paid: how many there are,
/// what it changes, what to do, and the way to list them alone. Grey: it
/// already happened, and no coin is at risk.
class _ReusedNote extends StatelessWidget {
  const _ReusedNote({
    required this.count,
    required this.shown,
    required this.onShow,
  });

  final int count;
  final bool shown;
  final ValueChanged<bool> onShow;

  @override
  Widget build(BuildContext context) {
    return GerfautNotice(
      tone: NoticeTone.neutral,
      message: count == 1
          ? '1 address was used for more than one payment.'
          : '${groupThousands('$count')} addresses were used for more than '
                'one payment.',
      hint:
          'Anyone who knows such an address can link its payments together. '
          'Your bitcoin is not at risk, and anyone can pay an old address '
          'without asking you. Give a new address each time to keep the next '
          'payments apart.',
      actionsBelow: true,
      action: SecondaryButton(
        label: shown
            ? 'Back to the list'
            : count == 1
            ? 'Show it'
            : 'Show them',
        onPressed: () => onShow(!shown),
      ),
    );
  }
}

/// One keychain: a card with its label, a hint, the first rows and a
/// way to unfold the rest. Each card unfolds on its own. A sliver of the
/// page.
class _AddressCard extends StatefulWidget {
  const _AddressCard({
    super.key,
    required this.title,
    required this.rows,
    required this.network,
    this.hint,
    this.emptyText,
    required this.listed,
    this.capped = false,
  });

  /// Only the first addresses of the keychain came: one used up to the
  /// cap says nothing of those past it.
  final bool capped;

  final String title;

  /// `unused` lists only the rows never seen on chain; the count beside
  /// the title still tells all of them, so what is left out shows.
  /// `reused` says [rows] are the reused ones already.
  final _Listed listed;

  /// What the keychain is, when its name alone does not say.
  final String? hint;
  final List<AddressRow> rows;
  final Network network;

  /// Shown in place of the rows when the keychain has none.
  final String? emptyText;

  @override
  State<_AddressCard> createState() => _AddressCardState();
}

class _AddressCardState extends State<_AddressCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final rows = widget.rows;
    final listed = widget.listed == _Listed.unused
        ? rows.where((row) => !row.used).toList()
        : rows;
    // Measured on every row: the column holds still when the filter
    // turns.
    final indexSlot = _indexSlot(context, tokens, _indexDigits(rows));
    final shown = _expanded
        ? listed.length
        : min(listed.length, _collapsedRows);
    final empty = rows.isEmpty
        ? widget.listed == _Listed.reused
              ? 'No address in this list was reused.'
              : widget.emptyText
        : listed.isNotEmpty
        ? null
        : widget.capped
        ? 'The first $_listedCap addresses have all been used.'
        : 'Every address in this list has been used.';
    return SliverRegister(
      head: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                widget.title.toUpperCase(),
                style: tokens.label.copyWith(color: tokens.textMuted),
              ),
              if (rows.isNotEmpty) ...[
                const SizedBox(width: GerfautSpacing.xs),
                CountBadge(count: rows.length),
              ],
            ],
          ),
          if (widget.hint != null) ...[
            const SizedBox(height: 2),
            Text(
              widget.hint!,
              style: tokens.bodySmall.copyWith(color: tokens.textMuted),
            ),
          ],
        ],
      ),
      rowCount: empty != null ? 1 : shown,
      rowBuilder: (index) => empty != null
          ? Padding(
              padding: const EdgeInsets.all(GerfautSpacing.md),
              child: Text(
                empty,
                style: tokens.bodySmall.copyWith(color: tokens.textMuted),
              ),
            )
          : _AddressRowTile(
              row: listed[index],
              network: widget.network,
              indexSlot: indexSlot,
            ),
      foot: listed.length > _collapsedRows
          ? DisclosureButton(
              label: _expanded ? 'Show less' : 'Show all ${listed.length}',
              open: _expanded,
              onPressed: () => setState(() => _expanded = !_expanded),
            )
          : null,
    );
  }
}

/// How many digits the longest index of [rows] has, two at least.
int _indexDigits(List<AddressRow> rows) {
  var widest = 2;
  for (final row in rows) {
    final digits = '${row.index}'.length;
    if (digits > widest) widest = digits;
  }
  return widest;
}

/// The width of the index column: [digits] digits in the figure style
/// at the text size in force, and the gap before the address; 36 at
/// least, the slot it had at the default size.
double _indexSlot(BuildContext context, GerfautTokens tokens, int digits) {
  final painter = TextPainter(
    text: TextSpan(text: '0' * digits, style: tokens.figureOf()),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final width = painter.width + GerfautSpacing.sm;
  painter.dispose();
  return width < 36 ? 36 : width;
}

/// One revealed address: index, chip, usage, balance. Never shorter than
/// a touch target.
class _AddressRowTile extends StatelessWidget {
  const _AddressRowTile({
    required this.row,
    required this.network,
    required this.indexSlot,
  });

  final AddressRow row;
  final Network network;

  /// Width of the index column, measured once for the whole list.
  final double indexSlot;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    return Container(
      constraints: const BoxConstraints(minHeight: GerfautTouch.target),
      padding: const EdgeInsets.symmetric(
        horizontal: GerfautSpacing.md,
        vertical: GerfautSpacing.sm,
      ),
      child: Row(
        children: [
          // The derivation index anchors the row; a slot of one width
          // keeps the address column aligned. It is measured for the
          // longest index of the list at the text size in force, so an
          // index stays on one line at any size and the address keeps
          // the rest.
          SizedBox(
            width: indexSlot,
            child: Text(
              '${row.index}',
              style: tokens.figureOf(color: tokens.textMuted),
            ),
          ),
          // What became of the address stands under it, at the same place
          // on every row, whatever the row holds beside it.
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AddressChip(value: row.address, head: 8, tail: 6),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: GerfautSpacing.sm,
                  children: [
                    AddressStatePill(used: row.used),
                    if (row.reused) const ReusedMark(),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: GerfautSpacing.sm),
          if (row.balanceSats > 0)
            StackedAmount(sats: row.balanceSats, network: network)
          else
            Text('—', style: tokens.figureOf(color: tokens.textMuted)),
        ],
      ),
    );
  }
}
