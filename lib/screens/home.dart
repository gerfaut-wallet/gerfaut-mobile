import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../src/live.dart';
import '../src/models.dart';
import '../src/state.dart';
import '../src/sync_refresh.dart';
import '../src/timelocks.dart';
import '../theme/tokens.dart';
import '../widgets/amounts.dart';
import '../widgets/app_bar.dart';
import '../widgets/brand.dart';
import '../widgets/buttons.dart';
import '../widgets/facts.dart';
import '../widgets/empty_state.dart';
import '../widgets/first_launch.dart';
import '../widgets/fitted_text.dart';
import '../widgets/focus_ring.dart';
import '../widgets/graduation.dart';
import '../widgets/icon_chip.dart';
import '../widgets/list_row.dart';
import '../widgets/load_failure.dart';
import '../widgets/mask_button.dart';
import '../widgets/broadcast_failure_notice.dart';
import '../widgets/mask_unsaved_notice.dart';
import '../widgets/motion.dart';
import '../widgets/notice.dart';
import '../widgets/overflow_menu.dart';
import '../widgets/reorder.dart';
import '../widgets/section_card.dart';
import '../widgets/status_pill.dart';
import '../widgets/strip.dart';
import '../widgets/sync_button.dart';
import '../widgets/update_notice.dart';
import '../widgets/sync_indicator.dart';
import '../widgets/tor_pill.dart';
import '../widgets/wallet_icon.dart';
import 'add_wallet.dart';
import 'broadcast.dart';
import 'settings.dart';
import 'wallet_home.dart';
import '../widgets/toast.dart';
import '../widgets/page_edges.dart';
import '../widgets/readable_width.dart';
import '../widgets/word_glyph.dart';

/// Home: what the wallets of the active workspace network hold together,
/// then the wallets themselves, or the empty state. Pull down to sync
/// them all; the one primary action sits at the bottom.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  /// One background refresh at startup, the first time this screen sees
  /// wallets to refresh; data stays visibly stamped. Read off the build
  /// rather than listened for: the list often loads before this screen
  /// first builds — whatever feeds the home-screen widgets asks for it
  /// first — and a listener would wait for a change that never comes.
  void _autoSyncOnce(BuildContext context, WidgetRef ref) {
    final wallets = ref.watch(walletsProvider).value;
    final network = ref.read(settingsProvider).value?.activeNetwork;
    if (wallets == null || wallets.isEmpty || network == null) return;
    if (ref.read(autoSyncedProvider)) return;
    // Off the frame: starting a sync moves provider state, which a
    // build in progress must not.
    Future.microtask(() {
      if (!context.mounted || ref.read(autoSyncedProvider)) return;
      ref.read(autoSyncedProvider.notifier).put(true);
      ref.read(syncProvider.notifier).syncAll(network);
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    _autoSyncOnce(context, ref);
    // Listened, not watched: a page pushed over this one pauses what it
    // watches, and the figures of that page are the ones kept fresh.
    ref.listen(syncRefreshProvider, (_, _) {});

    final settings = ref.watch(settingsProvider);
    final wallets = ref.watch(walletsProvider);
    // The list waits for the first reading of the timelock alerts while
    // they mark or move its cards: drawn before, it would change order
    // under the finger. Read again, they stand meanwhile.
    final asked = settings.value?.timelockAlerts;
    final alerts = ref.watch(timelockAlertsProvider);
    final placing =
        asked != null &&
        (asked.badge || asked.onTop) &&
        !alerts.hasValue &&
        !alerts.hasError;
    final masked = ref.watch(maskedProvider);
    final syncs = ref.watch(syncProvider);
    final sync = ref.read(syncProvider.notifier);
    final network = settings.value?.activeNetwork;
    // The list stays out of any fade: an opacity over a long list is the
    // costly part, and it keeps its scroll and a drop under way. Only
    // the bounded blocks around it fade into one another.
    const listState = 'list';
    final (Object bodyState, Widget body) = switch ((settings, wallets)) {
      // The wallets alone failed: the vault is open, and the list can be
      // asked for again.
      (AsyncData(), AsyncError(:final error)) => (
        'failure',
        LoadFailure(
          what: 'The wallets',
          error: error,
          onRetry: () => ref.invalidate(walletsProvider),
        ),
      ),
      (AsyncError(), _) || (_, AsyncError()) => (
        'vault',
        Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: GerfautSpacing.md),
            child: Text(
              'The vault could not be opened. Restart Gerfaut; if '
              'this persists, the secure storage refused access to '
              'the vault key.',
              style: tokens.bodySmall.copyWith(color: tokens.textMuted),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
      // A value, the current one or the last while the vault is read
      // again — refreshed after a drop, or reloaded behind a settings
      // change: the list stays mounted through it, and what it holds —
      // a drop on its way, the note of a refused one — survives, instead
      // of giving way to the opening line and coming back blank.
      // Two reads tell an empty vault from an empty network: neither
      // screen shows before the second has answered.
      (_, AsyncValue(:final value?)) when value.isEmpty => switch (ref.watch(
        vaultEmptyProvider,
      )) {
        AsyncValue(value: false) => (
          'network',
          const Center(
            child: SingleChildScrollView(
              child: EmptyState(
                title: 'No wallets watched yet',
                hint:
                    'Add a descriptor, an extended public key, or an address. '
                    'Gerfaut watches it and never touches a private key.',
              ),
            ),
          ),
        ),
        AsyncValue(value: true) ||
        AsyncError() => ('empty', const FirstLaunch()),
        _ => ('opening', const SizedBox.shrink()),
      },
      (_, AsyncValue(:final value?)) when !placing => (
        listState,
        _WalletList(
          wallets: value,
          refreshing: wallets.isLoading,
          onRefresh: () async {
            if (network == null) return;
            final report = await sync.syncAll(network);
            if (report == null || !context.mounted) return;
            // A benign confirmation: the summary may disappear,
            // per-wallet failures stay on the freshness lines.
            final synced = report.reports.length;
            final failed = report.failures.length;
            Toast.of(context).show(
              failed == 0
                  ? (synced == 1 ? '1 wallet synced' : '$synced wallets synced')
                  : '$synced synced, $failed failed',
            );
          },
        ),
      ),
      _ => (
        'loading',
        Center(
          child: Text(
            'Opening the vault…',
            style: tokens.bodySmall.copyWith(color: tokens.textMuted),
          ),
        ),
      ),
    };

    return Scaffold(
      appBar: GerfautAppBar(
        title: Row(
          children: [
            // The falcon alone: whoever opens the app knows its name,
            // and the mark says it in the space of a glyph.
            GerfautMark(
              color: tokens.primary,
              height: 26,
              semanticLabel: 'Gerfaut',
            ),
            if (network != null && network != Network.mainnet) ...[
              const SizedBox(width: GerfautSpacing.sm),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: GerfautSpacing.sm,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: tokens.surfaceSunken,
                  borderRadius: BorderRadius.circular(GerfautRadius.full),
                ),
                child: Text(
                  network.label,
                  style: tokens.label.copyWith(color: tokens.pending),
                ),
              ),
            ],
            const SizedBox(width: GerfautSpacing.xs),
            // Shrinks before the bar's actions do: a long state wraps
            // inside the pill rather than pushing them out.
            Flexible(
              child: TorPill(
                onOpen: () => SettingsScreen.open(
                  context,
                  section: SettingsSection.network,
                ),
              ),
            ),
          ],
        ),
        actions: [
          // The one action of the way past, and the only one left in
          // the bar: syncs every wallet of the network at once, and
          // turns for as long as any of them is still working.
          SyncButton(
            syncing: syncs.syncingAnyOf([
              for (final wallet in wallets.value ?? const <WalletMeta>[])
                wallet.id,
            ]),
            onPressed: network == null || (wallets.value?.isEmpty ?? true)
                ? null
                : () => sync.syncAll(network),
          ),
          OverflowMenu(
            items: [
              // The list shows balances, so it masks them from here too.
              OverflowMenuItem(
                icon: masked ? LucideIcons.eye : LucideIcons.eyeOff,
                label: masked ? 'Show balances' : 'Hide balances',
                onSelected: () => ref.read(maskedProvider.notifier).toggle(),
              ),
              // A transaction belongs to the workspace network, not to
              // one wallet: broadcasting starts from here.
              OverflowMenuItem(
                icon: LucideIcons.radio,
                label: 'Broadcast',
                onSelected: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const BroadcastScreen(),
                    ),
                  );
                },
              ),
              OverflowMenuItem(
                icon: LucideIcons.settings,
                label: 'Settings',
                onSelected: () => SettingsScreen.open(context),
              ),
            ],
          ),
          const SizedBox(width: GerfautSpacing.sm),
        ],
      ),
      body: SafeArea(
        child: ReadableWidth(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const UpdateNotice(),
              const MaskUnsavedNotice(),
              const BroadcastFailureNotice(),
              Expanded(
                child: PinnedFoot(
                  page: bodyState == listState
                      ? body
                      : FadeInPlace(state: bodyState, child: body),
                  foot: Padding(
                    padding: const EdgeInsets.all(GerfautSpacing.md),
                    child: PrimaryButton(
                      label: 'Add a wallet',
                      icon: LucideIcons.plus,
                      expand: true,
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const AddWalletScreen(),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The wallets, in the vault's order, pulled down to sync them all and
/// held down to move one. One register rather than a card each: the rows
/// share a frame and a left edge, so names and balances are read down
/// two lines, not across four boxes. The order a row is dropped in is kept
/// here until the vault has caught up, so nothing snaps back on the
/// way; only this network's wallets are sent, so another network's keep
/// their slots.
///
/// A wallet a timelock alert moves up stands above the others, and does
/// not move by hand. That is a view: it is never sent, so it keeps its
/// place in the vault's order and is back there once the alert is over.
class _WalletList extends ConsumerStatefulWidget {
  const _WalletList({
    required this.wallets,
    required this.onRefresh,
    this.refreshing = false,
  });

  final List<WalletMeta> wallets;
  final Future<void> Function() onRefresh;

  /// The list is being read again: after a sync, the one shown still
  /// knows of none until the new one lands.
  final bool refreshing;

  @override
  ConsumerState<_WalletList> createState() => _WalletListState();
}

class _WalletListState extends ConsumerState<_WalletList> {
  /// The order the cards were dropped in, by id, until the vault has
  /// caught up. A list that changed underneath takes the vault's back.
  List<String>? _order;

  /// The drop the vault refused: the order it asked for, and what the
  /// vault said. Said above the cards until it is tried again or
  /// dismissed — never a toast, which vanishes before it is read. The
  /// cards meanwhile stand in the order the vault kept.
  ({List<String> ids, String reason})? _refused;

  /// The cards in the order they show: the vault's, unless a drop is
  /// still on its way there.
  List<WalletMeta> _inOrder() {
    final order = _order;
    final wallets = widget.wallets;
    if (order == null) return wallets;
    final byId = {for (final wallet in wallets) wallet.id: wallet};
    if (order.length != wallets.length || !order.every(byId.containsKey)) {
      _order = null;
      return wallets;
    }
    return [for (final id in order) byId[id]!];
  }

  /// The wallets a timelock alert moves up, the most pressing first, as
  /// the core orders them.
  List<WalletMeta> _raised() {
    final alerts = ref.read(timelockAlertsProvider).value ?? const [];
    final byId = {for (final wallet in widget.wallets) wallet.id: wallet};
    return [
      for (final alert in alerts)
        if (alert.onTop) ?byId[alert.walletId],
    ];
  }

  /// The ids of the others, in their order: those that move by hand.
  List<String> _movable() {
    final raised = {for (final wallet in _raised()) wallet.id};
    return [
      for (final wallet in _inOrder())
        if (!raised.contains(wallet.id)) wallet.id,
    ];
  }

  Future<void> _reorder(int from, int to) async {
    if (from == to) return;
    final ids = _movable();
    ids.insert(to, ids.removeAt(from));
    await _apply(ids);
  }

  /// Hands [moved] to the vault, showing that order meanwhile: they take
  /// the slots they hold between them, as the vault does it, and a
  /// wallet moved up keeps its own.
  Future<void> _apply(List<String> moved) async {
    final moving = moved.toSet();
    final next = moved.iterator;
    final ids = [
      for (final wallet in _inOrder())
        if (moving.contains(wallet.id))
          (next..moveNext()).current
        else
          wallet.id,
    ];
    setState(() {
      _order = ids;
      _refused = null;
    });
    // The lock may take the screen away during the round trip: the list
    // is read again through the container, which outlives it.
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      await ref.read(bridgeProvider).reorderWallets(moved);
      // Read the vault back, then let the local order go: the provider
      // moves from one list to the next without a gap, so nothing snaps
      // back on the way, and an order set elsewhere afterwards — in the
      // settings, say — is followed here rather than overruled by a
      // drop long since landed. A newer drop keeps its own until then.
      container.invalidate(walletsProvider);
      await container.read(walletsProvider.future);
      if (!mounted || !identical(_order, ids)) return;
      setState(() => _order = null);
    } catch (error) {
      if (!mounted) return;
      // The vault kept whatever order it had: read it back rather than
      // trust the list in hand, and show that one under the note.
      container.invalidate(walletsProvider);
      setState(() {
        _order = null;
        _refused = (ids: moved, reason: '$error');
      });
    }
  }

  /// Whether [ids] are exactly the wallets on screen that move by hand.
  /// A list that changed underneath — a wallet added or removed
  /// meanwhile, or moved up by an alert — leaves a refused drop nothing
  /// to try again.
  bool _covers(List<String> ids) {
    final current = _movable().toSet();
    return ids.length == current.length && ids.every(current.contains);
  }

  /// The refused drop, once more.
  void _retry() {
    final refused = _refused;
    if (refused == null || !_covers(refused.ids)) return;
    _apply(refused.ids);
  }

  void _dismiss() => setState(() => _refused = null);

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    // Read by [_raised], here and between builds.
    ref.watch(timelockAlertsProvider);
    final shown = _inOrder();
    final syncs = ref.watch(syncProvider);
    final refused = _refused;
    // A refused drop whose list has changed since says so, and keeps
    // the way out alone: a "Try again" with nothing left to try would
    // do nothing, and a note that simply vanished would say less.
    final stale = refused != null && !_covers(refused.ids);
    final raised = _raised();
    final movable = [
      for (final wallet in shown)
        if (!raised.contains(wallet)) wallet,
    ];
    final rows = raised.length + movable.length;
    // Everything scrolls together: on a short window, a line held above
    // the list would take the room of the rows.
    return RefreshIndicator(
      onRefresh: widget.onRefresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // When the figures below were last read, said once for
                // the list and always: a balance with no date passes for
                // today's. It dates the least fresh of them, since one
                // line speaks for all. A wallet that never synced has no
                // date to give: its row shows a dash while its first
                // sync runs, and says so when that sync failed.
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    GerfautSpacing.md,
                    GerfautSpacing.sm,
                    GerfautSpacing.md,
                    0,
                  ),
                  child: SyncIndicator.brief(
                    stamp: leastFreshSync(shown),
                    // A first sync runs until its figure is read back, as
                    // on the row: the line never calls a wallet just
                    // synced "Never synced".
                    syncing:
                        syncs.syncingAnyOf(shown.map((wallet) => wallet.id)) ||
                        shown.any(
                          (wallet) => syncs.isFirstSync(
                            wallet,
                            refreshing: widget.refreshing,
                          ),
                        ),
                    failed: shown.any(
                      (wallet) => syncs.failureOf(wallet.id) != null,
                    ),
                    refreshing: widget.refreshing,
                  ),
                ),
                _AllWallets(wallets: [...raised, ...movable]),
                SizedBox(
                  // Under the icons of the ruler, or under the figure.
                  height: rows > 1 ? GerfautSpacing.md : GerfautSpacing.lg,
                ),
                // The note opens its place above the rows rather than
                // pushing them down in one jump.
                OpeningPlace(
                  child: refused == null
                      ? null
                      : Padding(
                          padding: const EdgeInsets.fromLTRB(
                            GerfautSpacing.md,
                            0,
                            GerfautSpacing.md,
                            GerfautSpacing.md,
                          ),
                          child: _refusal(refused.reason, stale: stale),
                        ),
                ),
              ],
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              GerfautSpacing.md,
              0,
              GerfautSpacing.md,
              GerfautSpacing.md,
            ),
            // The frame is painted along the slivers' whole extent, so it
            // stands whole while a row is out of it, under the finger.
            sliver: DecoratedSliver(
              decoration: SectionCard.frame(tokens),
              sliver: SliverPadding(
                // Inside the hairline.
                padding: const EdgeInsets.all(1),
                sliver: SliverMainAxisGroup(
                  slivers: [
                    // The wallets an alert moves up stand over the ones
                    // that move by hand: no hold lifts them, and none is
                    // dropped above them.
                    SliverList.list(
                      children: [
                        for (final (index, wallet) in raised.indexed)
                          KeyedSubtree(
                            key: ValueKey(wallet.id),
                            child: _row(context, wallet, syncs, index, rows),
                          ),
                      ],
                    ),
                    SliverReorderableList(
                      proxyDecorator: liftedProxy,
                      itemCount: movable.length,
                      onReorderItem: _reorder,
                      itemBuilder: (context, index) {
                        final wallet = movable[index];
                        // A hold lifts the row; a tap still opens it. A
                        // handle would be a permanent target for a rare
                        // gesture on every row.
                        return ReorderableDelayedDragStartListener(
                          key: ValueKey(wallet.id),
                          index: index,
                          child: _row(
                            context,
                            wallet,
                            syncs,
                            raised.length + index,
                            rows,
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// A drop the vault refused, over the rows back in its order.
  Widget _refusal(String reason, {required bool stale}) => GerfautNotice(
    tone: NoticeTone.info,
    // It lands in reaction to the drop, and nothing else on the screen
    // says the order went back.
    liveRegion: true,
    message: 'The new order could not be saved.',
    hint: stale ? 'The list changed. Drag again.' : null,
    detail: stale ? null : reason,
    actionsBelow: true,
    action: stale
        ? SecondaryButton(label: 'Dismiss', onPressed: _dismiss)
        : ConfirmActions(
            cancel: SecondaryButton(label: 'Dismiss', onPressed: _dismiss),
            confirm: PrimaryButton(label: 'Try again', onPressed: _retry),
          ),
  );

  Widget _row(
    BuildContext context,
    WalletMeta wallet,
    WalletSyncs syncs,
    int index,
    int count,
  ) {
    final alert = ref.watch(timelockAlertProvider(wallet.id));
    return WalletRow(
      wallet: wallet,
      first: index == 0,
      last: index == count - 1,
      error: syncs.failureOf(wallet.id),
      alert: alert != null && alert.badge ? alert : null,
      unknown: syncs.isFirstSync(wallet, refreshing: widget.refreshing),
      // How much of it Live follows, only while Live runs and
      // cannot follow everything.
      coverage: ref.watch(walletCoverageProvider(wallet.id)),
      onTap: () {
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => WalletHomeScreen(walletId: wallet.id),
          ),
        );
      },
    );
  }
}

/// What every wallet of the network holds together, each coin once,
/// under the line that dates the figures: the figure the app is opened
/// for, so the one large figure of the screen. Only above a list: no
/// wallet, no total.
class _AllWallets extends ConsumerWidget {
  const _AllWallets({required this.wallets});

  /// The rows under it, in their order.
  final List<WalletMeta> wallets;

  /// What the button beside the figure takes above and under it, and
  /// where the button stops so that its icon, not its target, ends on
  /// the margin of the page.
  static const double _figureInset = 5;
  static const double _outdent = GerfautSpacing.xs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    // The last figure stays while the next is read; a failed read says
    // nothing rather than a wrong sum.
    final read = ref.watch(totalBalanceProvider);
    // Another network's figure, kept through the read of this one's
    // after a switch, is no answer either.
    final network = ref.watch(settingsProvider).value?.activeNetwork;
    final total = read.value?.network == network ? read.value : null;
    if (read.hasError && total == null) return const SizedBox.shrink();
    return Padding(
      key: const ValueKey('all-wallets'),
      padding: const EdgeInsets.fromLTRB(
        GerfautSpacing.md,
        GerfautSpacing.md,
        _outdent,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Said with the figure, which it names.
          ExcludeSemantics(child: FieldLabel('All wallets', tokens: tokens)),
          const SizedBox(height: GerfautSpacing.sm - _figureInset),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: _figureInset),
                  child: MergeSemantics(
                    child: Semantics(
                      label: 'All wallets',
                      child: _figure(tokens, total, network),
                    ),
                  ),
                ),
              ),
              const MaskButton(),
            ],
          ),
          // Blank while the figure is a dash or a mask: how a sum is
          // spread is hidden with the sum. Blank too when the parts do
          // not make the figure, two wallets sharing a coin that the
          // total counts once. It stands from two wallets on, whatever
          // they hold, so being there says nothing.
          if (wallets.length > 1)
            Padding(
              padding: const EdgeInsets.only(
                top: GerfautSpacing.gutter,
                right: GerfautSpacing.md - _outdent,
              ),
              child: ShareRuler(
                shares:
                    total != null &&
                        total.known &&
                        !ref.watch(maskedProvider) &&
                        wallets.fold(
                              0,
                              (sum, w) => sum + w.cachedBalance.total,
                            ) ==
                            total.totalSats
                    ? [
                        for (final wallet in wallets)
                          (sats: wallet.cachedBalance.total, name: wallet.name),
                      ]
                    : const [],
              ),
            ),
        ],
      ),
    );
  }

  /// The figure, and under it what qualifies it.
  Widget _figure(GerfautTokens tokens, TotalBalance? total, Network? network) {
    final known = total != null && total.known;
    final pending = known ? total.pending : null;
    final behind = total?.unsynced ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        BalanceAmount(
          sats: known ? total.totalSats : 0,
          // Unknown, the figure is a dash and the network prices
          // nothing: it only says whether a value will follow.
          network: total?.network ?? network ?? Network.mainnet,
          // Nothing read yet, or no wallet synced: the zero of the
          // vault is no answer. A hidden amount stays hidden either
          // way.
          unknown: !known,
          // Not "Syncing…": nothing may be running, and the rows
          // say what is.
          unknownWords: 'Not synced yet',
        ),
        if (pending != null) ...[
          const SizedBox(height: GerfautSpacing.xs),
          PendingTotalAmount(pending: pending),
        ],
        if (known && behind > 0) ...[
          const SizedBox(height: GerfautSpacing.xs),
          Text(
            behind == 1
                ? '1 wallet not synced yet'
                : '$behind wallets not synced yet',
            style: tokens.bodySmall.copyWith(color: tokens.textMuted),
          ),
        ],
      ],
    );
  }
}

/// One watched wallet, a row of the register: its icon, its name, its
/// balance under it. The list paints the frame around the rows.
///
/// The name and the balance, nothing else. A freshness line repeated on
/// every row spends a line on an answer nobody looks for while scanning
/// a list; it belongs on the wallet's own page, where a single balance
/// is being read and "where does this number come from?" is actually the
/// question. What a glance must not miss, a timelock or a failed sync,
/// opens a band at the foot of the row.
class WalletRow extends StatelessWidget {
  const WalletRow({
    super.key,
    required this.wallet,
    required this.onTap,
    this.first = false,
    this.last = false,
    this.error,
    this.alert,
    this.coverage,
    this.unknown = false,
  });

  final WalletMeta wallet;
  final VoidCallback onTap;

  /// The ends of the register: no rule over the first row, and what the
  /// finger tints follows the frame's corners.
  final bool first;
  final bool last;

  /// The wallet's first sync is under way: its zero is no answer, and a
  /// dash stands in its place, saying "Syncing…" to a screen reader.
  final bool unknown;

  /// How much of the wallet Live follows, while Live cannot follow
  /// every wallet whole; null otherwise, and then nothing is said.
  final WalletCoverage? coverage;

  /// The one exception to the rule above: a sync that failed contradicts
  /// the figure right above it, and a stale balance stated as fact is a
  /// lie. A sync that went well has nothing to say.
  final String? error;

  /// A timelock near or open, asked to be marked here: the other line a
  /// row may carry, for what a glance at the list must not miss.
  final TimelockAlert? alert;

  /// Where the text starts, past the chip: what the band at the foot
  /// says lines up with the name.
  static const double _textStart =
      GerfautSpacing.md + IconChip.side + GerfautSpacing.gutter;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    // Held and moving, the row is the one thing on screen that really
    // floats: it takes a frame of its own and the one shadow. At rest,
    // neither.
    final lifted = LiftedItem.liftOf(context) != null;
    final corners = lifted
        ? const BorderRadius.all(Strip.inner)
        : BorderRadius.vertical(
            top: first ? Strip.inner : Radius.zero,
            bottom: last ? Strip.inner : Radius.zero,
          );
    return LiftShadow(
      shadow: tokens.shadowOverlay,
      borderRadius: BorderRadius.circular(GerfautRadius.lg),
      child: DecoratedBox(
        decoration: lifted ? SectionCard.frame(tokens) : const BoxDecoration(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!first && !lifted)
              Divider(height: 1, thickness: 1, color: tokens.rule),
            Material(
              type: MaterialType.transparency,
              borderRadius: corners,
              clipBehavior: Clip.antiAlias,
              child: Semantics(
                button: true,
                child: FocusRing(
                  radius: 0,
                  gap: 0,
                  child: InkWell(
                    focusColor: Colors.transparent,
                    onTap: onTap,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _facts(context, tokens),
                        // A band opens its place when there is something
                        // to say and closes it after, instead of resizing
                        // the row in one jump. A row built with one is
                        // drawn with it.
                        OpeningPlace(
                          child: coverage == null
                              ? null
                              : _band(LiveCoveragePill(coverage: coverage!)),
                        ),
                        OpeningPlace(
                          child: alert == null
                              ? null
                              : _band(_timelock(tokens, alert!)),
                        ),
                        OpeningPlace(
                          child: error == null
                              ? null
                              : _band(_syncFailed(tokens, error!), vertical: 0),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _facts(BuildContext context, GerfautTokens tokens) => Padding(
    padding: const EdgeInsets.fromLTRB(
      GerfautSpacing.md,
      GerfautSpacing.gutter,
      GerfautSpacing.gutter,
      GerfautSpacing.gutter,
    ),
    child: Row(
      children: [
        // The wallet's glyph in the chip every row of the app opens
        // with: what tells two rows apart before their names are read.
        // Its ink stays neutral, the accent is for what can be acted on.
        IconChip.glyph(
          glyph: WalletGlyph(wallet.icon),
          ink: tokens.textMuted,
          fill: tokens.surfaceSunken,
        ),
        const SizedBox(width: GerfautSpacing.gutter),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                wallet.name,
                style: tokens.body.copyWith(
                  fontWeight: FontWeight.w500,
                  fontVariations: const [FontVariation('wght', 500)],
                ),
                // A name is what tells two rows apart: enlarged, it takes
                // a second line before it loses its end.
                maxLines: largeText(context) ? 2 : 1,
                overflow: TextOverflow.ellipsis,
              ),
              RowBalance(
                sats: wallet.cachedBalance.total,
                network: wallet.network,
                unknown: unknown,
              ),
            ],
          ),
        ),
        const SizedBox(width: GerfautSpacing.sm),
        const ListRowChevron(),
      ],
    ),
  );

  /// Always as tall, whichever it says, and with no rule over it: it
  /// belongs to the wallet above, not to the next one.
  Widget _band(Widget child, {double vertical = GerfautSpacing.sm}) => Strip(
    place: StripPlace.under,
    padding: EdgeInsets.fromLTRB(
      _textStart,
      vertical,
      GerfautSpacing.md,
      vertical,
    ),
    child: ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: GerfautTouch.target - 2 * vertical,
      ),
      child: Align(
        alignment: Alignment.centerLeft,
        heightFactor: 1,
        child: child,
      ),
    ),
  );

  /// Amber, open or not: the Policy page states where a path stands, the
  /// list asks for a look.
  Widget _timelock(GerfautTokens tokens, TimelockAlert alert) {
    final style = tokens.label.copyWith(color: tokens.pending);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FirstLine(
          style: style,
          child: WordGlyph(
            timelockGlyph(alert),
            size: 14,
            color: tokens.pending,
          ),
        ),
        const SizedBox(width: GerfautSpacing.xs),
        Expanded(child: Text(timelockSentence(alert), style: style)),
      ],
    );
  }

  /// One line, amber: the reason is a tap away here, and spelled out on
  /// the wallet's page. A tap, not a hold: holding the row is how it gets
  /// moved, and two gestures on one press would fight for it.
  Widget _syncFailed(GerfautTokens tokens, String error) {
    return Tooltip(
      message: error,
      triggerMode: TooltipTriggerMode.tap,
      // A full touch target: a tap on the line reads the reason rather
      // than opening the wallet around it.
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: GerfautTouch.target),
        child: Row(
          children: [
            WordGlyph(
              LucideIcons.triangleAlert,
              size: 14,
              color: tokens.pending,
            ),
            const SizedBox(width: GerfautSpacing.xs),
            Flexible(
              child: Text(
                'Sync failed',
                style: tokens.label.copyWith(color: tokens.pending),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
