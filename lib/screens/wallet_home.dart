import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../src/bridge.dart';
import '../src/format.dart';
import '../src/live.dart';
import '../src/ledger.dart';
import '../src/models.dart';
import '../src/policy_text.dart';
import '../src/sentence.dart';
import '../src/state.dart';
import '../theme/tokens.dart';
import '../widgets/amounts.dart';
import '../widgets/app_bar.dart';
import '../widgets/buttons.dart';
import '../widgets/count_badge.dart';
import '../widgets/empty_state.dart';
import '../widgets/fitted_text.dart';
import '../widgets/graduation.dart';
import '../widgets/kept_place_list.dart';
import '../widgets/load_failure.dart';
import '../widgets/broadcast_failure_notice.dart';
import '../widgets/mask_unsaved_notice.dart';
import '../widgets/motion.dart';
import '../widgets/overflow_menu.dart';
import '../widgets/status_pill.dart';
import '../widgets/sync_button.dart';
import '../widgets/sync_indicator.dart';
import '../widgets/wallet_title.dart';
import 'broadcast.dart';
import 'export.dart';
import 'policy.dart';
import 'receive.dart';
import 'tx_detail.dart';
import 'wallet_rows.dart';
import '../widgets/toast.dart';
import '../widgets/readable_width.dart';
import '../widgets/section_card.dart';
import '../widgets/strip.dart';
import '../widgets/dialog.dart';

/// Home of one wallet: balance, freshness, transactions and UTXOs.
/// The one primary action, Receive, sits at the bottom under the thumb.
class WalletHomeScreen extends ConsumerStatefulWidget {
  const WalletHomeScreen({super.key, required this.walletId});

  final String walletId;

  @override
  ConsumerState<WalletHomeScreen> createState() => _WalletHomeScreenState();
}

class _WalletHomeScreenState extends ConsumerState<WalletHomeScreen> {
  void _open(Widget Function(String walletId) build) {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => build(widget.walletId)));
  }

  Future<void> _sync() async {
    try {
      await ref.read(syncProvider.notifier).syncWallet(widget.walletId);
    } catch (_) {
      // The failure lands in the wallet's sync state and the freshness
      // line.
    }
  }

  /// The shortcut the phone gets and the desktop does not: settings are
  /// a swipe and three taps away here, and the title is already a target.
  /// The full path stays Settings -> the wallet -> Rename, and both go
  /// through the one call that writes a name.
  Future<void> _rename(String current) async {
    final toast = Toast.of(context);
    // Held before the dialog: the name is written even if the page goes
    // meanwhile, and refreshing the lists must not touch a dead `ref`.
    final container = ProviderScope.containerOf(context, listen: false);
    final bridge = ref.read(bridgeProvider);
    final renamed = await showGerfautDialog<bool>(
      context: context,
      builder: (_) => _RenameDialog(
        current: current,
        // The dialog makes the call and stays up on a refusal, the
        // reason under the field: a toast would be gone before it is
        // read, and the name typed with it.
        onSave: (name) async {
          await bridge.renameWallet(widget.walletId, name);
          container.invalidate(walletsProvider);
          container.invalidate(snapshotProvider(widget.walletId));
        },
      ),
    );
    if (renamed != true || !mounted) return;
    toast.show('Wallet renamed');
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final masked = ref.watch(maskedProvider);
    final syncing = ref.watch(syncProvider).isSyncing(widget.walletId);
    final snapshot = ref.watch(snapshotProvider(widget.walletId));
    final loaded = snapshot.value;
    final name = loaded?.meta.name;
    // Never masked — a policy is structure, not an amount — and absent
    // rather than pending while it loads: a menu never spins.
    final policy = ref.watch(policyProvider(widget.walletId)).value;
    final digest = policy == null ? null : policyDigest(policy);

    return Scaffold(
      appBar: GerfautAppBar(
        // No pencil: a permanent target next to the title for a rare
        // gesture, when the title is a full touch target already. The
        // icon beside it is its own, and opens the settings' picker.
        title: WalletTitle(wallet: loaded?.meta, onRename: _rename),
        titleNamesItself: true,
        actions: [
          // The one action of the way past stays in the bar; the rest
          // is a tap deeper, named in words.
          SyncButton(syncing: syncing, onPressed: _sync),
          OverflowMenu(
            items: [
              // The differentiator, first: what the descriptor says and
              // who can spend when. The digest rides under the label,
              // so what the balance card used to show is still read
              // here — and the entry opens even while the digest is
              // loading or failed, because the page itself has the room
              // to say what went wrong.
              OverflowMenuItem(
                icon: LucideIcons.route,
                label: 'Policy',
                detail: digest,
                onSelected: () => _open((id) => PolicyScreen(walletId: id)),
              ),
              // The title is still the gesture; this is how it gets
              // found. Nothing to rename until the wallet has loaded.
              if (name != null)
                OverflowMenuItem(
                  icon: LucideIcons.pencil,
                  label: 'Rename wallet',
                  onSelected: () => _rename(name),
                ),
              OverflowMenuItem(
                icon: masked ? LucideIcons.eye : LucideIcons.eyeOff,
                label: masked ? 'Show balances' : 'Hide balances',
                onSelected: () => ref.read(maskedProvider.notifier).toggle(),
              ),
              OverflowMenuItem(
                icon: LucideIcons.fileDown,
                label: 'Export CSV',
                onSelected: () => _open((id) => ExportScreen(walletId: id)),
              ),
              OverflowMenuItem(
                icon: LucideIcons.radio,
                label: 'Broadcast',
                onSelected: () => _open((_) => const BroadcastScreen()),
              ),
            ],
          ),
          const SizedBox(width: GerfautSpacing.sm),
        ],
      ),
      // A wallet already loaded stays on screen while it refreshes: a
      // loading line in place of a balance would hide what is known.
      // The list surface runs edge to edge; what sits on it and above it
      // keeps the readable width (_buildLoaded).
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const ReadableWidth(child: MaskUnsavedNotice()),
            const ReadableWidth(child: BroadcastFailureNotice()),
            Expanded(
              // The loaded page stays out of any fade: an opacity over a
              // whole page and its lists is the costly part. Only the
              // bounded line standing in for it fades between its states.
              child: loaded != null
                  ? _buildLoaded(
                      loaded,
                      syncing,
                      refreshing: snapshot.isLoading,
                    )
                  : ReadableWidth(
                      child: FadeInPlace(
                        state: snapshot is AsyncError ? 'error' : 'loading',
                        child: switch (snapshot) {
                          AsyncError(:final error) => LoadFailure(
                            what: 'This wallet',
                            error: error,
                            onRetry: () => ref.invalidate(
                              snapshotProvider(widget.walletId),
                            ),
                          ),
                          _ => Center(
                            child: Text(
                              'Loading wallet…',
                              style: tokens.bodySmall.copyWith(
                                color: tokens.textMuted,
                              ),
                            ),
                          ),
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  /// The figure alone can lie: a wallet that never reached a backend
  /// shows zero. The note says where the number comes from, and only
  /// then: a balance with nothing to explain explains nothing. "All
  /// funds confirmed" was the normal state announcing itself.
  ///
  /// During the first sync the band under the figure already says
  /// "Syncing…", in the same card: the note would say it a second time,
  /// and "Not synced yet." would contradict it.
  static String? _balanceNote(
    WalletSnapshot snapshot,
    String? error, {
    required bool firstSync,
  }) {
    final synced = snapshot.meta.lastSync != null;
    if (error != null && !synced) return 'Sync failed: nothing fetched yet.';
    if (error != null) return 'Sync failed: showing the last known balance.';
    if (firstSync) return null;
    if (!synced) return 'Not synced yet.';
    return null;
  }

  /// [refreshing]: a newer snapshot is on its way, the one shown stays
  /// until it lands.
  Widget _buildLoaded(
    WalletSnapshot snapshot,
    bool syncing, {
    required bool refreshing,
  }) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final syncs = ref.watch(syncProvider);
    final syncError = syncs.failureOf(widget.walletId);
    // No figure stands in for the zero of a first sync. A failure is
    // still said first, in the note; a hidden balance stays hidden.
    final firstSync = syncs.isFirstSync(snapshot.meta, refreshing: refreshing);
    final note = _balanceNote(snapshot, syncError, firstSync: firstSync);
    final coverage = ref.watch(walletCoverageProvider(widget.walletId));
    // A note about the sync outranks the pending line: a figure whose
    // source is in doubt is not one to detail.
    final pending = note == null && !firstSync
        ? snapshot.balance.pendingNetSats
        : null;
    final tabs = _PinnedTabs(
      transactions: snapshot.txs.length,
      utxos: ref.watch(utxosProvider(widget.walletId)).value?.length ?? 0,
    );
    return GerfautTabController(
      length: 2,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The balance card scrolls away with the list, the tabs stay
          // under the bar: on a phone the card would otherwise hold a
          // third of the screen above every row. Each tab keeps its own
          // place in its list.
          Expanded(
            child: NestedScrollView(
              headerSliverBuilder: (context, _) => [
                // The hairline over the list surface closes the card's
                // sliver: it leaves with the card, and once the card is
                // gone the bar's own hairline stands in for it, never
                // two lines one on the other.
                SliverToBoxAdapter(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border(bottom: BorderSide(color: tokens.border)),
                    ),
                    child: ReadableWidth(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(
                          GerfautSpacing.md,
                          GerfautSpacing.sm,
                          GerfautSpacing.md,
                          GerfautSpacing.md,
                        ),
                        // The balance as a dashboard figure: its own
                        // surface, the role spelled out above it, and on
                        // the band at its foot where the figure comes
                        // from. One block: the freshness of a number
                        // belongs with the number, not on a loose line
                        // above its card.
                        child: DecoratedBox(
                          decoration: SectionCard.frame(tokens),
                          child: Padding(
                            // Inside the hairline.
                            padding: const EdgeInsets.all(1),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.all(
                                    GerfautSpacing.md,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'TOTAL BALANCE',
                                        style: tokens.label.copyWith(
                                          color: tokens.textMuted,
                                        ),
                                      ),
                                      const SizedBox(height: GerfautSpacing.sm),
                                      // The band says why the figure is a
                                      // dash.
                                      BalanceAmount(
                                        sats: snapshot.balance.total,
                                        network: snapshot.meta.network,
                                        unknown: firstSync,
                                        unknownSaid: true,
                                      ),
                                      if (note != null) ...[
                                        const SizedBox(
                                          height: GerfautSpacing.sm,
                                        ),
                                        Text(
                                          note,
                                          style: tokens.label.copyWith(
                                            color: tokens.textMuted,
                                          ),
                                        ),
                                      ] else if (pending != null) ...[
                                        const SizedBox(
                                          height: GerfautSpacing.sm,
                                        ),
                                        PendingAmount(sats: pending),
                                      ],
                                    ],
                                  ),
                                ),
                                Strip(
                                  place: StripPlace.foot,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      SyncIndicator(
                                        stamp: snapshot.meta.lastSync,
                                        syncing: syncing,
                                        error: syncError,
                                        refreshing: refreshing,
                                      ),
                                      if (coverage != null) ...[
                                        const SizedBox(
                                          height: GerfautSpacing.sm,
                                        ),
                                        _CoverageLine(coverage: coverage),
                                      ],
                                    ],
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
                SliverOverlapAbsorber(
                  handle: NestedScrollView.sliverOverlapAbsorberHandleFor(
                    context,
                  ),
                  sliver: SliverPersistentHeader(pinned: true, delegate: tabs),
                ),
              ],
              // The lists live on the card surface, edge to edge: a row's
              // chips are recessed, and a recess needs a surface to sink
              // into — on the page canvas the two tones are one. A
              // Material rather than a painted box, so the ink of a row
              // is drawn on it and not under it.
              body: Material(
                color: tokens.surface,
                child: ReadableWidth(
                  child: TabBarView(
                    children: [
                      _TxList(
                        walletId: widget.walletId,
                        network: snapshot.meta.network,
                        txs: snapshot.txs,
                        truncated: snapshot.truncated,
                        firstSync: firstSync,
                      ),
                      _UtxoList(
                        walletId: widget.walletId,
                        network: snapshot.meta.network,
                        firstSync: firstSync,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          // The hairline that closes the list surface, drawn on the
          // footer: the surface itself runs on below the screen until the
          // card has scrolled away.
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: tokens.border)),
            ),
            child: ReadableWidth(
              child: Padding(
                padding: const EdgeInsets.all(GerfautSpacing.md),
                child: PrimaryButton(
                  label: 'Receive',
                  icon: LucideIcons.qrCode,
                  expand: true,
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            ReceiveScreen(walletId: widget.walletId),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The tabs, pinned under the bar once the balance card has scrolled
/// away: the top edge of the list surface.
class _PinnedTabs extends SliverPersistentHeaderDelegate {
  const _PinnedTabs({required this.transactions, required this.utxos});

  /// What each tab counts.
  final int transactions;
  final int utxos;

  /// The least air on each side of a tab's words.
  static const double _air = GerfautSpacing.gutter;

  /// [padding] on each side of each tab gives it the width of its words;
  /// none shares the line in two halves.
  TabBar _bar([double? padding]) => TabBar(
    isScrollable: padding != null,
    tabAlignment: padding == null ? null : TabAlignment.start,
    labelPadding: padding == null
        ? null
        : EdgeInsets.symmetric(horizontal: padding),
    tabs: [
      Tab(
        child: _TabLabel(label: 'Transactions', count: transactions),
      ),
      Tab(
        child: _TabLabel(label: 'UTXOs', count: utxos),
      ),
    ],
  );

  @override
  double get minExtent => _bar().preferredSize.height;

  @override
  double get maxExtent => _bar().preferredSize.height;

  @override
  Widget build(BuildContext context, double shrink, bool overlaps) {
    // Read here, so a change of theme reaches the tabs on its own.
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    return Material(
      color: tokens.surface,
      child: ReadableWidth(
        child: LayoutBuilder(
          builder: (context, line) => _fitted(context, line.maxWidth),
        ),
      ),
    );
  }

  /// The tabs at the reader's text size, on two halves while the longer
  /// one fits its own. Past that, each takes the width of its words, so
  /// the short one leaves its room to the long one, and both stop
  /// growing at the same size, where the line is full: neither then reads
  /// as the smaller one.
  Widget _fitted(BuildContext context, double line) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final style = Theme.of(context).tabBarTheme.labelStyle!;
    // What grows with the text, then what does not: the gap before the
    // count and the padding of its pill.
    final tabs = [
      for (final (label, count) in [
        ('Transactions', transactions),
        ('UTXOs', utxos),
      ])
        (
          words:
              textWidth(label, style, TextScaler.noScaling) +
              (count > 0
                  ? textWidth(
                      '$count',
                      CountBadge.styleOf(tokens),
                      TextScaler.noScaling,
                    )
                  : 0),
          around: count > 0 ? 3 * GerfautSpacing.xs : 0.0,
        ),
    ];
    final size = style.fontSize!;
    final asked = MediaQuery.textScalerOf(context).scale(size) / size;
    if (tabs.every(
      (tab) =>
          tab.words * asked + tab.around + 2 * GerfautSpacing.md <= line / 2,
    )) {
      return _bar();
    }
    final words = tabs.fold(0.0, (sum, tab) => sum + tab.words);
    final around = tabs.fold(0.0, (sum, tab) => sum + tab.around);
    final scale = min(
      asked,
      max(1.0, (line - around - 2 * tabs.length * _air) / words),
    );
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: scale,
      child: _bar(
        // Rounded down: a hair too much, and the line would scroll.
        max(
          0.0,
          ((line - around - words * scale) / (2 * tabs.length)).floorToDouble(),
        ),
      ),
    );
  }

  // Only the counts change from one build of the page to the next.
  @override
  bool shouldRebuild(_PinnedTabs oldDelegate) =>
      transactions != oldDelegate.transactions || utxos != oldDelegate.utxos;
}

/// One tab's list under the pinned tabs: its own scroll position, kept
/// across a switch of tab, and its top clear of the tabs. [rows] is the
/// list; without rows, [fill] takes what is left of the screen.
///
/// The tab off the screen is let go, never kept alive: a
/// [NestedScrollView] scrolls every list it holds at once.
class _TabPane extends StatelessWidget {
  const _TabPane({required this.storage, this.rows, this.fill, this.fillState})
    : assert((rows == null) != (fill == null)),
      assert((fill == null) == (fillState == null));

  final String storage;
  final SliverList? rows;
  final Widget? fill;

  /// What [fill] stands for (loading, empty, first sync, failure): a new
  /// one fades into the last in place. The rows never fade.
  final Object? fillState;

  @override
  Widget build(BuildContext context) {
    final rows = this.rows;
    return CustomScrollView(
      key: PageStorageKey<String>(storage),
      slivers: [
        SliverOverlapInjector(
          handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
        ),
        if (rows != null)
          KeptPlaceList(name: storage, list: rows)
        else
          SliverFillRemaining(
            hasScrollBody: false,
            child: FadeInPlace(state: fillState, child: fill!),
          ),
      ],
    );
  }
}

/// The list of a wallet whose first sync is running: neither rows nor
/// the empty list, which would say the wallet has no history. The line
/// in the card says that the sync runs, so this one says what is being
/// waited for, in the words of the desktop app.
class _FirstSyncList extends StatelessWidget {
  const _FirstSyncList();

  @override
  Widget build(BuildContext context) => const EmptyState(
    title: 'Reading this wallet\'s history',
    hint: 'It comes from the chain. The first time takes the longest.',
  );
}

/// How much of the wallet Live follows, under the sync line while Live
/// cannot follow every wallet whole: the badge, and how many addresses
/// wait when some do.
class _CoverageLine extends StatelessWidget {
  const _CoverageLine({required this.coverage});

  final WalletCoverage coverage;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final waits = coverage.coverage != Coverage.live;
    return Wrap(
      spacing: GerfautSpacing.sm,
      runSpacing: GerfautSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        LiveCoveragePill(coverage: coverage, said: waits),
        if (waits)
          Text(
            waitingWords(coverage),
            style: tokens.label.copyWith(color: tokens.textMuted),
          ),
      ],
    );
  }
}

/// Rename in place, over the page instead of away from it. The dialog
/// rides above the soft keyboard on its own: [Dialog] adds the view
/// insets to its inset padding.
class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.current, required this.onSave});

  final String current;

  /// Writes the name; a [BridgeException] keeps the dialog up.
  final Future<void> Function(String name) onSave;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _controller = TextEditingController(text: widget.current);
  bool _saving = false;

  /// What the core said when it refused the name.
  String? _refusal;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _controller.text.trim();
    // Empty or unchanged: the dialog closes and nothing is written.
    if (name.isEmpty || name == widget.current) {
      Navigator.of(context).pop(false);
      return;
    }
    setState(() {
      _saving = true;
      _refusal = null;
    });
    try {
      await widget.onSave(name);
      if (mounted) Navigator.of(context).pop(true);
    } on BridgeException catch (error) {
      if (mounted) setState(() => _refusal = sentence(error.message));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    return AlertDialog(
      title: const Text('Rename wallet'),
      // The title is the field's label: a second one over a single
      // prefilled field would say the same word twice.
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _field(tokens),
          if (_refusal != null) ...[
            const SizedBox(height: GerfautSpacing.sm),
            Semantics(
              liveRegion: true,
              child: Text(
                _refusal!,
                style: tokens.bodySmall.copyWith(color: tokens.textMuted),
              ),
            ),
          ],
        ],
      ),
      actions: [
        SecondaryButton(
          label: 'Cancel',
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
        ),
        PrimaryButton(
          label: _saving ? 'Saving…' : 'Save',
          busy: _saving,
          onPressed: _save,
        ),
      ],
    );
  }

  Widget _field(GerfautTokens tokens) {
    return TextField(
      controller: _controller,
      autofocus: true,
      enabled: !_saving,
      autocorrect: false,
      enableSuggestions: false,
      enableIMEPersonalizedLearning: false,
      textInputAction: TextInputAction.done,
      style: tokens.body,
      onSubmitted: (_) => _save(),
      decoration: InputDecoration(
        filled: true,
        fillColor: tokens.surfaceSunken,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: GerfautSpacing.md,
          vertical: GerfautSpacing.sm,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(GerfautRadius.sm),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(GerfautRadius.sm),
          borderSide: BorderSide(color: tokens.primary, width: 2),
        ),
      ),
    );
  }
}

/// A tab label with the count of what it holds: the sunken pill keeps
/// the number legible without competing with the label.
class _TabLabel extends StatelessWidget {
  const _TabLabel({required this.label, required this.count});

  final String label;
  final int count;

  @override
  Widget build(BuildContext context) {
    // A long label plus its count scales down rather than clipping.
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label),
          if (count > 0) ...[
            const SizedBox(width: GerfautSpacing.xs),
            CountBadge(count: count),
          ],
        ],
      ),
    );
  }
}

/// Why the last "Load older transactions" failed, per wallet, said
/// under the button until the next try: a toast would be gone before
/// it is read.
final _olderFailureProvider = NotifierProvider.autoDispose
    .family<Slot<String?>, String?, String>((walletId) => Slot(null));

/// Transactions are list rows, never cards: they scan vertically.
/// 48px rows, hairline separators, figures right-aligned. A history that
/// runs over several months is parted by month, so a date is found by
/// its month first and by its day next.
class _TxList extends ConsumerWidget {
  const _TxList({
    required this.walletId,
    required this.network,
    required this.txs,
    this.truncated = false,
    this.firstSync = false,
  });

  final String walletId;
  final Network network;
  final List<TxSummary> txs;

  /// The list is partial (busy watched address); the balance stays exact.
  final bool truncated;

  /// The wallet's first sync is running: nothing fetched yet.
  final bool firstSync;

  /// Fetches one more round and states what it brought back.
  Future<void> _loadOlder(BuildContext context, WidgetRef ref) async {
    final toast = Toast.of(context);
    final failure = ref.read(_olderFailureProvider(walletId).notifier);
    failure.put(null);
    try {
      final added = await ref.read(historyProvider.notifier).loadMore(walletId);
      if (added == null) return;
      toast.show(switch (added) {
        0 => 'History is complete',
        1 => '1 older transaction',
        _ => '$added older transactions',
      });
    } on BridgeException catch (error) {
      // The page may have gone meanwhile, and its note with it.
      if (context.mounted) failure.put(sentence(error.message));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    if (txs.isEmpty && !truncated) {
      return _TabPane(
        storage: 'transactions',
        fillState: firstSync ? 'syncing' : 'empty',
        fill: firstSync
            ? const _FirstSyncList()
            : const EmptyState(
                title: 'No transactions yet',
                hint:
                    'Once this wallet sees activity on the chain, it shows up '
                    'here.',
              ),
      );
    }

    // Pending first; otherwise the core's order (newest confirmed first).
    final sorted = [
      ...txs.where((tx) => !tx.status.confirmed),
      ...txs.where((tx) => tx.status.confirmed),
    ];

    ref.watch(historyProvider);
    final loading = ref.read(historyProvider.notifier).isLoading(walletId);
    final olderFailure = ref.watch(_olderFailureProvider(walletId));

    final months = monthsOf(sorted);

    return _TabPane(
      storage: 'transactions',
      rows: SliverList.builder(
        itemCount: sorted.length + (truncated ? 1 : 0),
        itemBuilder: (context, index) {
          // The hairline starts just past the chip, under the glyph: a
          // rule from edge to edge under every row boxed each one in. A
          // month's band brings its own.
          final month = months[index];
          final Widget? above = month != null
              ? ListBand(
                  month.label,
                  scale: DayScale(days: month.days, marks: month.marks),
                )
              : index == 0
              ? null
              : Divider(
                  height: 1,
                  thickness: 1,
                  indent: TxRow.separatorStart,
                  color: tokens.rule,
                );
          final Widget row;
          if (index == sorted.length) {
            // The rest of the history is one action away, not a warning.
            row = Padding(
              padding: const EdgeInsets.all(GerfautSpacing.md),
              child: Column(
                children: [
                  SecondaryButton(
                    label: loading ? 'Fetching…' : 'Load older transactions',
                    icon: LucideIcons.chevronDown,
                    busy: loading,
                    onPressed: () => _loadOlder(context, ref),
                  ),
                  if (olderFailure != null) ...[
                    const SizedBox(height: GerfautSpacing.sm),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        'Older transactions could not be loaded. $olderFailure',
                        style: tokens.bodySmall.copyWith(color: tokens.pending),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                  const SizedBox(height: GerfautSpacing.sm),
                  Text(
                    'This address has a long history: it loads in rounds. '
                    'The balance above already covers all of it.',
                    style: tokens.label.copyWith(color: tokens.textMuted),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            );
          } else {
            final tx = sorted[index];
            row = TxRow(
              tx: tx,
              network: network,
              underMonth: months.isNotEmpty,
              onOpen: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => TxDetailScreen(
                    walletId: walletId,
                    txid: tx.txid,
                    network: network,
                  ),
                ),
              ),
            );
          }
          if (above == null) return row;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [above, row],
          );
        },
      ),
    );
  }
}

/// UTXOs as dense rows, one line each; a row opens the coin in full.
class _UtxoList extends ConsumerWidget {
  const _UtxoList({
    required this.walletId,
    required this.network,
    this.firstSync = false,
  });

  final String walletId;
  final Network network;

  /// The wallet's first sync is running: nothing fetched yet.
  final bool firstSync;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final utxos = ref.watch(utxosProvider(walletId));
    // Every sync reads the list again: the rows already on screen stay
    // there meanwhile, as the balance above does, rather than giving
    // way to a loading line each time.
    final value = utxos.isLoading || !utxos.hasError ? utxos.value : null;

    if (value == null) {
      if (utxos.hasError) {
        return _TabPane(
          storage: 'utxos',
          fillState: 'error',
          fill: LoadFailure(
            what: 'The UTXOs',
            error: utxos.error,
            onRetry: () => ref.invalidate(utxosProvider(walletId)),
          ),
        );
      }
      return _TabPane(
        storage: 'utxos',
        fillState: 'loading',
        fill: Center(
          child: Text(
            'Loading UTXOs…',
            style: tokens.bodySmall.copyWith(color: tokens.textMuted),
          ),
        ),
      );
    }
    if (value.isEmpty) {
      return _TabPane(
        storage: 'utxos',
        fillState: firstSync ? 'syncing' : 'empty',
        fill: firstSync
            ? const _FirstSyncList()
            : const EmptyState(
                title: 'No unspent outputs',
                hint: 'UTXOs appear here as soon as the wallet holds coins.',
              ),
      );
    }
    // The core lists the biggest coin first: with the amounts hidden, the
    // order alone would tell it from the smallest.
    final listed = ref.watch(maskedProvider)
        ? (value.toList()..sort(latestCoinFirst))
        : value;
    return _TabPane(
      storage: 'utxos',
      rows: SliverList.separated(
        itemCount: listed.length,
        separatorBuilder: (_, _) => Divider(
          height: 1,
          thickness: 1,
          indent: UtxoRow.separatorStart,
          color: tokens.rule,
        ),
        itemBuilder: (context, index) =>
            UtxoRow(walletId: walletId, utxo: listed[index], network: network),
      ),
    );
  }
}
