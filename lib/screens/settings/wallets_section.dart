import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../src/bridge.dart';
import '../../src/live.dart';
import '../../src/models.dart';
import '../../src/sentence.dart';
import '../../src/state.dart';
import '../../src/wallet_removal.dart';
import '../../theme/tokens.dart';
import '../../widgets/buttons.dart';
import '../../widgets/icon_chip.dart';
import '../../widgets/load_failure.dart';
import '../../widgets/motion.dart';
import '../../widgets/notice.dart';
import '../../widgets/page_edges.dart';
import '../../widgets/reorder.dart';
import '../../widgets/section_card.dart';
import '../../widgets/setting_switch.dart';
import '../../widgets/status_pill.dart';
import '../../widgets/wallet_icon.dart';
import 'fields.dart';
import '../../widgets/toast.dart';

/// The Wallets section: the gap limit every wallet shares, then the
/// wallets of the active network in the order the home screen lists
/// them, each with its own actions and a handle to move it.
///
/// The section is its page's whole scroll view, the rows a sliver of
/// it: a row dragged to the edge has to scroll the page to reach a row
/// out of sight, and a list boxed inside a scrolling column cannot.
class WalletsSection extends ConsumerStatefulWidget {
  const WalletsSection({super.key});

  @override
  ConsumerState<WalletsSection> createState() => _WalletsSectionState();
}

class _WalletsSectionState extends ConsumerState<WalletsSection> {
  // Wallet management.
  String? _renamingId;
  final _renameController = TextEditingController();
  String? _confirmRemoveId;
  String? _walletError;

  /// The wallet a removal is under way for, the owner's check included:
  /// its question's answers are held, so a second tap sends nothing.
  String? _removingId;

  /// Wallet whose rescan was started here; its row says so meanwhile.
  String? _rescanningId;

  /// The order the rows were dropped in, by id, kept until the vault
  /// has caught up: without it the moved row would snap back for the
  /// frame between the drop and the refreshed list.
  List<String>? _order;

  // Gap limit. Seeded from the vault, committed on blur or submit.
  final _gapLimitController = TextEditingController();
  final _gapLimitFocus = FocusNode();
  int? _seededGapLimit;

  @override
  void initState() {
    super.initState();
    // Commit on blur; an invalid value snaps back without noise.
    _gapLimitFocus.addListener(() {
      if (!_gapLimitFocus.hasFocus) _commitGapLimit();
    });
  }

  @override
  void dispose() {
    _renameController.dispose();
    _gapLimitController.dispose();
    _gapLimitFocus.dispose();
    super.dispose();
  }

  void _seedGapLimit(Settings settings) {
    if (_seededGapLimit == settings.gapLimit || _gapLimitFocus.hasFocus) {
      return;
    }
    _seededGapLimit = settings.gapLimit;
    _gapLimitController.text = '${settings.gapLimit}';
  }

  /// Commits the gap limit field. An unparseable or out-of-range value
  /// silently returns to the current one; a saved value refreshes the
  /// settings and every wallet view.
  Future<void> _commitGapLimit() async {
    final current = _seededGapLimit ?? 20;
    final parsed = int.tryParse(_gapLimitController.text.trim());
    if (parsed == null || parsed < 1 || parsed > 500) {
      _gapLimitController.text = '$current';
      return;
    }
    if (parsed == current) {
      _gapLimitController.text = '$current';
      return;
    }
    // Committed on blur, which leaving the page is too: the views are
    // read again through the container, which outlives the page.
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      await ref.read(bridgeProvider).setGapLimit(parsed);
      container.invalidate(settingsProvider);
      container.invalidate(walletsProvider);
      container.invalidate(snapshotProvider);
      if (!mounted) return;
      _seededGapLimit = parsed;
      _gapLimitController.text = '$parsed';
      _toast('Setting saved');
    } catch (_) {
      if (mounted) _gapLimitController.text = '$current';
    }
  }

  void _toast(String message) {
    Toast.of(context).show(message);
  }

  Future<void> _rename(String id) async {
    final name = _renameController.text.trim();
    if (name.isEmpty) return;
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      await ref.read(bridgeProvider).renameWallet(id, name);
      container.invalidate(walletsProvider);
      container.invalidate(snapshotProvider(id));
      if (!mounted) return;
      setState(() => _renamingId = null);
      _toast('Setting saved');
    } catch (error) {
      if (mounted) setState(() => _walletError = '$error');
    }
  }

  Future<void> _remove(String id) async {
    if (_removingId != null) return;
    // Held before the first await: the list is read again even if the
    // page was left meanwhile. `ref` dies with it.
    final container = ProviderScope.containerOf(context, listen: false);
    setState(() => _removingId = id);
    try {
      await ref.read(bridgeProvider).removeWallet(id);
      await forgetRemovedWallet(container, id);
      if (!mounted) return;
      setState(() => _confirmRemoveId = null);
      _toast('Wallet removed');
    } catch (error) {
      if (mounted) setState(() => _walletError = '$error');
    } finally {
      if (mounted) setState(() => _removingId = null);
    }
  }

  Future<void> _rescan(String id) async {
    setState(() {
      _rescanningId = id;
      _walletError = null;
    });
    try {
      final report = await ref.read(syncProvider.notifier).rescanWallet(id);
      if (report != null && mounted) _toast(_rescanSummary(report.newTxCount));
    } catch (error) {
      if (mounted) setState(() => _walletError = syncFailure(error));
    } finally {
      if (mounted) setState(() => _rescanningId = null);
    }
  }

  static String _rescanSummary(int count) {
    final found = switch (count) {
      0 => 'no new transactions',
      1 => '1 new transaction',
      _ => '$count new transactions',
    };
    return 'Rescanned · $found';
  }

  /// The path the wallet's page shares; a refusal reads under the list.
  Future<void> _pickIcon(WalletMeta wallet) {
    return changeWalletIcon(
      context,
      wallet,
      onSaving: () => setState(() => _walletError = null),
      onFailure: (message) => setState(() => _walletError = message),
    );
  }

  /// The rows in the order they show: the vault's, unless a drop is
  /// still on its way there. A list that changed underneath — a wallet
  /// added or removed meanwhile — takes the vault's order back.
  List<WalletMeta> _inOrder(List<WalletMeta> wallets) {
    final order = _order;
    if (order == null) return wallets;
    final byId = {for (final wallet in wallets) wallet.id: wallet};
    if (order.length != wallets.length || !order.every(byId.containsKey)) {
      _order = null;
      return wallets;
    }
    return [for (final id in order) byId[id]!];
  }

  /// Moves one row and tells the core the new order of the rows shown:
  /// only this network's wallets, so another network's keep their slots.
  Future<void> _reorder(List<WalletMeta> shown, int from, int to) async {
    if (from == to) return;
    final ids = [for (final wallet in shown) wallet.id];
    ids.insert(to, ids.removeAt(from));
    setState(() {
      _order = ids;
      _walletError = null;
    });
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      await ref.read(bridgeProvider).reorderWallets(ids);
      // Read the vault back, then let the local order go: nothing snaps
      // back on the way, and an order set on the home screen afterwards
      // is followed here rather than overruled by a drop long since
      // landed. A newer drop keeps its own until then.
      container.invalidate(walletsProvider);
      await container.read(walletsProvider.future);
      if (!mounted || !identical(_order, ids)) return;
      setState(() => _order = null);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _order = null;
        _walletError = '$error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final settings = ref.watch(settingsProvider).value;
    final walletsAsync = ref.watch(walletsProvider);
    final wallets = walletsAsync.value ?? [];
    final syncs = ref.watch(syncProvider);
    if (settings == null) {
      return const Padding(
        padding: EdgeInsets.all(GerfautSpacing.md),
        child: SettingsPending(what: 'The wallet settings'),
      );
    }
    _seedGapLimit(settings);
    final shown = _inOrder(wallets);
    return CustomScrollView(
      slivers: [
        SliverPadding(
          // The page margins, and the same room under the card as the
          // other section pages leave.
          padding:
              pageInsets(context) +
              const EdgeInsets.only(bottom: GerfautSpacing.lg),
          sliver: SliverSectionCard(
            slivers: [
              SliverToBoxAdapter(child: _gapLimit(tokens)),
              if (shown.isEmpty)
                SliverToBoxAdapter(child: _noRows(tokens, walletsAsync))
              else
                // The order here is the order of the home screen; the
                // rows arrive as they are, with no entrance of their own.
                SliverReorderableList(
                  proxyDecorator: liftedProxy,
                  itemCount: shown.length,
                  onReorderItem: (from, to) => _reorder(shown, from, to),
                  itemBuilder: (context, index) => _row(shown, index, syncs),
                ),
              if (_walletError != null)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: GerfautSpacing.sm),
                    // Said aloud as it appears.
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        _walletError!,
                        style: tokens.bodySmall.copyWith(
                          color: tokens.textMuted,
                        ),
                      ),
                    ),
                  ),
                ),
              if (shown.isNotEmpty)
                SliverToBoxAdapter(child: _LivePins(wallets: shown)),
            ],
          ),
        ),
      ],
    );
  }

  /// What stands where the rows go while there are none: loading, a
  /// failure, or an empty network. One block in three states, each
  /// fading into the next in place.
  Widget _noRows(GerfautTokens tokens, AsyncValue<List<WalletMeta>> wallets) {
    // A list that failed to load is not an empty one.
    final failed = wallets.hasError && !wallets.isLoading;
    final empty = !failed && wallets.hasValue;
    return FadeInPlace(
      state: failed ? #failed : (empty ? #empty : #loading),
      child: failed
          ? LoadFailure(
              what: 'The wallets',
              error: wallets.error,
              onRetry: () => ref.invalidate(walletsProvider),
              centered: false,
            )
          : Text(
              empty ? 'No wallets on this network yet.' : 'Loading…',
              style: tokens.bodySmall.copyWith(color: tokens.textMuted),
            ),
    );
  }

  /// The gap limit: its name and its field on one line, then its two
  /// lines of explanation on the card's whole width. Beside the field,
  /// they had what the field left them, a column of seven lines on a
  /// narrow phone.
  Widget _gapLimit(GerfautTokens tokens) {
    final hint = tokens.bodySmall.copyWith(color: tokens.textMuted);
    return Padding(
      padding: const EdgeInsets.only(bottom: GerfautSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Gap limit',
                  style: tokens.bodySmall.copyWith(
                    fontWeight: FontWeight.w500,
                    fontVariations: const [FontVariation('wght', 500)],
                  ),
                ),
              ),
              const SizedBox(width: GerfautSpacing.sm),
              SizedBox(
                // "1-500", the hint, is the widest it holds.
                width: CountField.widthFor(
                  context,
                  tokens,
                  characters: 5,
                  atLeast: 72,
                ),
                child: CountField(
                  label: 'Gap limit',
                  controller: _gapLimitController,
                  hint: '1-500',
                  focusNode: _gapLimitFocus,
                  onSubmitted: _commitGapLimit,
                  tokens: tokens,
                ),
              ),
            ],
          ),
          const SizedBox(height: GerfautSpacing.xs),
          Text(
            'How many unused addresses Gerfaut scans past the last used '
            'one.',
            style: hint,
          ),
          Text(
            'Rescan a wallet to look again from its first address.',
            style: hint,
          ),
        ],
      ),
    );
  }

  /// The row of the wallet at [index] among those [shown].
  Widget _row(List<WalletMeta> shown, int index, WalletSyncs syncs) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final wallet = shown[index];
    return _WalletRow(
      key: ValueKey(wallet.id),
      index: index,
      wallet: wallet,
      tokens: tokens,
      // One wallet has nowhere to go: no handle to promise it.
      movable: shown.length > 1,
      renaming: _renamingId == wallet.id,
      confirmingRemove: _confirmRemoveId == wallet.id,
      removing: _removingId == wallet.id,
      coverage: ref.watch(walletCoverageProvider(wallet.id)),
      renameController: _renameController,
      onRenameStart: () {
        setState(() {
          _renamingId = wallet.id;
          _confirmRemoveId = null;
          _renameController.text = wallet.name;
        });
      },
      onRenameSubmit: () => _rename(wallet.id),
      onPickIcon: () => _pickIcon(wallet),
      onRemoveStart: () {
        setState(() {
          _confirmRemoveId = wallet.id;
          _renamingId = null;
        });
      },
      onRemoveConfirm: () => _remove(wallet.id),
      onCancel: () {
        setState(() {
          _renamingId = null;
          _confirmRemoveId = null;
        });
      },
      rescanning: _rescanningId == wallet.id,
      busy: syncs.isSyncing(wallet.id),
      onRescan: () => _rescan(wallet.id),
    );
  }
}

/// "Always watch live first", an advanced setting folded away under
/// the list. When Live cannot follow every address, it follows the
/// pinned wallets before the others, then the ones holding coins.
/// Pinning many large wallets can leave the rest to the syncs: the
/// user's call to make, and why the switches are out of the way.
class _LivePins extends ConsumerStatefulWidget {
  const _LivePins({required this.wallets});

  /// The wallets of the active network, in the order of the list.
  final List<WalletMeta> wallets;

  @override
  ConsumerState<_LivePins> createState() => _LivePinsState();
}

class _LivePinsState extends ConsumerState<_LivePins> {
  bool _open = false;

  /// The wallet a pin is on its way to the vault for: the other
  /// switches wait for it.
  String? _savingId;

  /// What the vault refused, under the wallet it was for.
  ({String id, String message})? _failure;

  Future<void> _pin(WalletMeta wallet, bool pinned) async {
    if (_savingId != null) return;
    // Held before the await: the list is read again even if the page
    // was left meanwhile.
    final container = ProviderScope.containerOf(context, listen: false);
    final toast = Toast.of(context);
    setState(() {
      _savingId = wallet.id;
      _failure = null;
    });
    try {
      await ref.read(bridgeProvider).setWalletLivePinned(wallet.id, pinned);
      container.invalidate(walletsProvider);
      toast.show('Setting saved');
    } on BridgeException catch (error) {
      if (mounted) {
        setState(
          () => _failure = (id: wallet.id, message: sentence(error.message)),
        );
      }
    } finally {
      if (mounted) setState(() => _savingId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final pinned = widget.wallets.where((w) => w.livePinned).length;
    // Folded, the button still says when something is pinned: a choice
    // that changes what Live follows is never out of sight entirely.
    final label = !_open && pinned > 0
        ? 'Advanced · ${pinned == 1 ? '1 wallet' : '$pinned wallets'} '
              'watched live first'
        : 'Advanced';
    return Container(
      margin: const EdgeInsets.only(top: GerfautSpacing.sm),
      padding: const EdgeInsets.only(top: GerfautSpacing.xs),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: tokens.rule)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DisclosureButton(
            label: label,
            open: _open,
            onPressed: () => setState(() => _open = !_open),
          ),
          // The panel opens and closes in place: what follows moves with
          // it rather than in one jump.
          OpeningPlace(
            child: _open
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(height: GerfautSpacing.xs),
                      Text(
                        'Always watch live first',
                        style: tokens.bodySmall.copyWith(
                          fontWeight: FontWeight.w500,
                          fontVariations: const [FontVariation('wght', 500)],
                        ),
                      ),
                      Text(
                        'When Live cannot follow every address, the wallets '
                        'turned on here are followed first.',
                        style: tokens.bodySmall.copyWith(
                          color: tokens.textMuted,
                        ),
                      ),
                      for (final wallet in widget.wallets) ...[
                        const SizedBox(height: GerfautSpacing.sm),
                        SettingSwitch(
                          title: wallet.name,
                          semanticLabel:
                              'Always watch ${wallet.name} live first',
                          value: wallet.livePinned,
                          onChanged: _savingId != null
                              ? null
                              : (pinned) => _pin(wallet, pinned),
                        ),
                        if (_failure?.id == wallet.id)
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              _failure!.message,
                              style: tokens.bodySmall.copyWith(
                                color: tokens.textMuted,
                              ),
                            ),
                          ),
                      ],
                    ],
                  )
                : null,
          ),
        ],
      ),
    );
  }
}

class _WalletRow extends StatelessWidget {
  const _WalletRow({
    super.key,
    required this.index,
    required this.wallet,
    required this.tokens,
    required this.movable,
    required this.renaming,
    required this.confirmingRemove,
    required this.removing,
    required this.coverage,
    required this.renameController,
    required this.onRenameStart,
    required this.onRenameSubmit,
    required this.onPickIcon,
    required this.onRemoveStart,
    required this.onRemoveConfirm,
    required this.onCancel,
    required this.rescanning,
    required this.busy,
    required this.onRescan,
  });

  /// Position in the list, for the drag handle.
  final int index;
  final WalletMeta wallet;
  final GerfautTokens tokens;

  /// Whether a handle is shown: only when there is somewhere to move to.
  final bool movable;
  final bool renaming;
  final bool confirmingRemove;

  /// The removal is under way: its answers are held.
  final bool removing;

  /// How much of the wallet Live follows, while Live cannot follow
  /// every wallet whole; null otherwise.
  final WalletCoverage? coverage;
  final TextEditingController renameController;
  final VoidCallback onRenameStart;
  final VoidCallback onRenameSubmit;
  final VoidCallback onPickIcon;
  final VoidCallback onRemoveStart;
  final VoidCallback onRemoveConfirm;
  final VoidCallback onCancel;

  /// A rescan started from this row is running: the button says so.
  final bool rescanning;

  /// A sync or rescan of this wallet is in flight, wherever it was
  /// started: every action waits for it.
  final bool busy;
  final VoidCallback onRescan;

  @override
  Widget build(BuildContext context) {
    final single = wallet.isSingleAddress;
    // Under the finger, the row is the one thing that really floats:
    // its own surface, the overlay shadow. At rest it has neither. Both
    // follow the rise of the drag, in as it lifts and out as it lands.
    final lift = LiftedItem.liftOf(context);
    final content = _content(context, single);
    // A row of the card's list, not a card inside the card: a hairline
    // above each one tells them apart, and the row keeps the card's
    // whole width for its name and its actions.
    // Lifted, the hairline goes clear as the surface comes in, and keeps
    // its pixel: what lands is what was lifted, to the pixel.
    Widget row(double rise) => Container(
      padding: const EdgeInsets.symmetric(vertical: GerfautSpacing.md),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: Color.lerp(tokens.rule, Colors.transparent, rise)!,
          ),
        ),
      ),
      child: content,
    );
    if (lift == null) return row(0);
    // Held, its surface reaches a little past the row on each side, so
    // the name does not sit against the edge of what floats. Only the
    // surface, the shadow and the hairline are built again as it rises.
    return AnimatedBuilder(
      animation: lift,
      builder: (context, _) => Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: -GerfautSpacing.sm,
            right: -GerfautSpacing.sm,
            top: 0,
            bottom: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: tokens.surface.withValues(
                  alpha: tokens.surface.a * lift.value,
                ),
                borderRadius: BorderRadius.circular(GerfautRadius.md),
                boxShadow: LiftedItem.shadowOf(lift, tokens.shadowOverlay),
              ),
            ),
          ),
          row(lift.value),
        ],
      ),
    );
  }

  /// What the row says and offers, the same at rest and lifted.
  Widget _content(BuildContext context, bool single) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The chip that opens the wallet's card on the home screen,
            // centred on what it stands beside: the field while
            // renaming, the name over its kind otherwise, two lines
            // a hair taller than the chip.
            Padding(
              padding: EdgeInsets.only(
                top: renaming ? (GerfautTouch.target - IconChip.side) / 2 : 2,
              ),
              child: IconChip.glyph(
                glyph: WalletGlyph(wallet.icon),
                ink: tokens.textMuted,
                fill: tokens.surfaceSunken,
              ),
            ),
            const SizedBox(width: GerfautSpacing.gutter),
            Expanded(
              child: renaming
                  ? Row(
                      children: [
                        Expanded(
                          child: Semantics(
                            label: 'Wallet name',
                            child: TextField(
                              controller: renameController,
                              autofocus: true,
                              autocorrect: false,
                              enableSuggestions: false,
                              enableIMEPersonalizedLearning: false,
                              style: tokens.body,
                              onSubmitted: (_) => onRenameSubmit(),
                              decoration: InputDecoration(
                                filled: true,
                                fillColor: tokens.surfaceSunken,
                                // The height of every other field: a
                                // box the thumb lands in.
                                constraints: const BoxConstraints(
                                  minHeight: GerfautTouch.target,
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: GerfautSpacing.sm,
                                  vertical: GerfautSpacing.sm,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(
                                    GerfautRadius.sm,
                                  ),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Save name',
                          onPressed: onRenameSubmit,
                          icon: Icon(
                            LucideIcons.check,
                            size: 20,
                            color: tokens.primary,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Cancel renaming',
                          onPressed: onCancel,
                          icon: Icon(
                            LucideIcons.x,
                            size: 20,
                            color: tokens.textMuted,
                          ),
                        ),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          wallet.name,
                          style: tokens.bodySmall.copyWith(
                            fontWeight: FontWeight.w500,
                            fontVariations: const [FontVariation('wght', 500)],
                          ),
                        ),
                        Text(
                          single ? 'Single address' : 'Descriptor wallet',
                          style: tokens.label.copyWith(color: tokens.textMuted),
                        ),
                        if (coverage != null) ...[
                          const SizedBox(height: GerfautSpacing.xs),
                          LiveCoveragePill(coverage: coverage!),
                        ],
                      ],
                    ),
            ),
            if (movable && !renaming) ...[
              const SizedBox(width: GerfautSpacing.sm),
              // The handle starts a drag at once; the row itself is
              // full of buttons a long press would fight with. The
              // list already announces "move up" and "move down" on
              // the row, so the glyph has nothing to add out loud.
              ReorderableDragStartListener(
                index: index,
                child: ExcludeSemantics(
                  // On the axis of the chip and at the edge of the bar
                  // below; the rest of the square is room for the thumb.
                  child: Container(
                    width: GerfautTouch.target,
                    height: GerfautTouch.target,
                    color: Colors.transparent,
                    alignment: Alignment.topRight,
                    padding: const EdgeInsets.only(top: 8),
                    // The dots stop short of their box: moved out by that
                    // much, they stand on the edge.
                    child: Transform.translate(
                      offset: const Offset(6, 0),
                      child: Icon(
                        LucideIcons.gripVertical,
                        size: 20,
                        color: tokens.textMuted,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        if (confirmingRemove) ...[
          const SizedBox(height: GerfautSpacing.sm),
          // Amber, and its own copy says why: this only stops
          // watching, nothing moves on chain. Nothing is at stake but
          // a row in a list, and the coins are exactly where they
          // were — red belongs to what costs funds or privacy.
          GerfautNotice(
            tone: NoticeTone.info,
            message:
                'You are removing "${wallet.name}" from Gerfaut. '
                'This only stops watching. Nothing moves on chain.',
            // The sentence gets the whole width, the buttons a row of
            // their own under it: beside the text they left it a
            // column eight characters across on a phone.
            actionsBelow: true,
            // The destructive one is never alone: the panel is the
            // confirmation, and the way out sits beside it — or
            // above it, once the text is too large for one line.
            action: ConfirmActions(
              cancel: SecondaryButton(
                label: 'Cancel',
                onPressed: removing ? null : onCancel,
              ),
              confirm: DangerButton(
                label: 'Remove wallet',
                busy: removing,
                onPressed: onRemoveConfirm,
              ),
            ),
          ),
        ] else if (!renaming) ...[
          const SizedBox(height: GerfautSpacing.xs),
          // Secondary, all four: the list repeats them on every row,
          // and in blue it would become a wall of buttons.
          RowActions(
            actions: [
              RowAction(
                label: 'Rename',
                icon: LucideIcons.pencil,
                onPressed: busy ? null : onRenameStart,
              ),
              RowAction(
                label: 'Icon',
                icon: LucideIcons.shapes,
                onPressed: busy ? null : onPickIcon,
              ),
              // An incremental sync only looks at the addresses already
              // revealed. Funds past them — a gap limit raised too late,
              // or a descriptor also used by another wallet that went
              // further — only turn up by scanning again from the first
              // address.
              RowAction(
                label: 'Rescan',
                busyLabel: rescanning ? 'Rescanning…' : null,
                icon: LucideIcons.scanSearch,
                onPressed: busy ? null : onRescan,
              ),
              // It only opens the confirmation: neutral, the red
              // waits for the yes.
              RowAction(
                label: 'Remove',
                icon: LucideIcons.trash2,
                onPressed: busy ? null : onRemoveStart,
              ),
            ],
          ),
        ],
      ],
    );
  }
}
