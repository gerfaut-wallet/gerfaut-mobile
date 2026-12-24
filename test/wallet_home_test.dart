import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerfaut/app.dart';
import 'package:gerfaut/widgets/confirmation_pie.dart';
import 'package:gerfaut/widgets/count_badge.dart';
import 'package:gerfaut/widgets/load_failure.dart';
import 'package:gerfaut/widgets/notice.dart';
import 'package:gerfaut/widgets/status_pill.dart';
import 'package:gerfaut/widgets/strip.dart';
import 'package:gerfaut/widgets/sync_button.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:gerfaut/screens/wallet_home.dart';
import 'package:gerfaut/screens/wallet_rows.dart';
import 'package:gerfaut/src/bridge.dart';
import 'package:gerfaut/src/format.dart';
import 'package:gerfaut/src/models.dart';
import 'package:gerfaut/src/state.dart';
import 'package:gerfaut/theme/tokens.dart';

import 'core_fixtures.dart';
import 'fakes.dart';
import 'menu.dart';
import 'policy_fixtures.dart';

void main() {
  _utxoTests();

  testWidgets('wallet home shows the balance and masks it on demand', (
    tester,
  ) async {
    final meta = makeMeta(totalSats: 123456);
    final bridge = FakeBridge(
      wallets: [meta],
      snapshots: {'w1': makeSnapshot(meta: meta, totalSats: 123456)},
    );
    await tester.pumpWidget(
      ProviderScope(
        retry: noRetry,
        overrides: [bridgeProvider.overrideWithValue(bridge)],
        child: MaterialApp(
          theme: themeFrom(GerfautTokens.light, Brightness.light),
          home: const WalletHomeScreen(walletId: 'w1'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Cold storage'), findsOneWidget);
    expect(
      find.textContaining('0.00123456', findRichText: true),
      findsOneWidget,
    );
    // One unit only: the balance never echoes the other unit.
    expect(find.textContaining(formatSats(123456)), findsNothing);
    expect(find.text('Never synced'), findsOneWidget);
    // A wallet that never reached a backend never pretends to hold zero.
    expect(find.text('Not synced yet.'), findsOneWidget);
    expect(find.text('Receive'), findsOneWidget);

    // The eye masks every amount, and the preference is persisted.
    await pickFromMenu(tester, 'Hide balances');

    expect(find.textContaining('0.00123456', findRichText: true), findsNothing);
    expect(findMasked(), findsWidgets);
    expect(bridge.preferences.masked, isTrue);
  });

  testWidgets('a mask the vault does not keep is said, and tried again', (
    tester,
  ) async {
    // Room for the note above the page.
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final meta = makeMeta(totalSats: 123456);
    var refusals = 2;
    final bridge =
        FakeBridge(
            wallets: [meta],
            snapshots: {'w1': makeSnapshot(meta: meta, totalSats: 123456)},
          )
          ..onSetPreferences = (stored, change) {
            if (refusals-- > 0) throw coreFailure('vault', 'disk full');
            return coreChange(stored, change);
          };
    await tester.pumpWidget(
      ProviderScope(
        retry: noRetry,
        overrides: [bridgeProvider.overrideWithValue(bridge)],
        child: MaterialApp(
          theme: themeFrom(GerfautTokens.light, Brightness.light),
          home: const WalletHomeScreen(walletId: 'w1'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    const said = 'Balances are hidden in the app only.';
    expect(find.text(said), findsNothing);

    await pickFromMenu(tester, 'Hide balances');
    // Hidden here all the same, and the screen does not pretend more.
    expect(find.textContaining('0.00123456', findRichText: true), findsNothing);
    expect(bridge.preferences.masked, isFalse);
    expect(find.text(said), findsOneWidget);
    // Nothing tries again on its own: the note says until when, and
    // offers the try.
    expect(
      find.text(
        'Gerfaut could not save the change. Until it is saved, the widget '
        'and notifications may still show amounts.',
      ),
      findsOneWidget,
    );
    expect(
      tester.widget<GerfautNotice>(find.byType(GerfautNotice)).tone,
      NoticeTone.alert,
    );

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(bridge.preferences.masked, isTrue);
    expect(find.text(said), findsNothing);
    expect(findMasked(), findsWidgets);
  });

  testWidgets('a failed sync stays visible on the wallet screen', (
    tester,
  ) async {
    const stamp = SyncStamp(
      at: 1755000000,
      tipHeight: 100,
      backend: 'mempool.space',
    );
    final meta = makeMeta(totalSats: 123456, lastSync: stamp);
    final bridge = FakeBridge(
      wallets: [meta],
      snapshots: {'w1': makeSnapshot(meta: meta, totalSats: 123456)},
    );
    bridge.onSyncWallet = (_) =>
        throw const BridgeException('sync', 'mempool.space: timed out');
    await tester.pumpWidget(
      ProviderScope(
        retry: noRetry,
        overrides: [bridgeProvider.overrideWithValue(bridge)],
        child: MaterialApp(
          theme: themeFrom(GerfautTokens.light, Brightness.light),
          home: const WalletHomeScreen(walletId: 'w1'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Sync'));
    await tester.pumpAndSettle();

    // Freshness line, the reason under it, and the balance note: the
    // snackbar is not the only trace of the failure.
    expect(find.textContaining('Sync failed · last sync'), findsOneWidget);
    expect(find.text('mempool.space: timed out.'), findsOneWidget);
    expect(
      find.text('Sync failed: showing the last known balance.'),
      findsOneWidget,
    );
    // The last known balance stays on screen.
    expect(
      find.textContaining('0.00123456', findRichText: true),
      findsOneWidget,
    );
  });

  for (final (age, said) in [
    (const Duration(minutes: 2), '2 min ago'),
    (const Duration(hours: 3), '3 h ago'),
  ]) {
    testWidgets('a failed sync is said in amber at once, last sync $said', (
      tester,
    ) async {
      final meta = makeMeta(
        totalSats: 123456,
        lastSync: SyncStamp(
          at: DateTime.now().millisecondsSinceEpoch ~/ 1000 - age.inSeconds,
          tipHeight: 100,
          backend: 'mempool.space',
        ),
      );
      final bridge = FakeBridge(
        wallets: [meta],
        snapshots: {'w1': makeSnapshot(meta: meta, totalSats: 123456)},
      );
      bridge.onSyncWallet = (_) =>
          throw const BridgeException('sync', 'mempool.space: timed out');
      await tester.pumpWidget(
        ProviderScope(
          retry: noRetry,
          overrides: [bridgeProvider.overrideWithValue(bridge)],
          child: MaterialApp(
            theme: themeFrom(GerfautTokens.light, Brightness.light),
            home: const WalletHomeScreen(walletId: 'w1'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Sync'));
      await tester.pumpAndSettle();

      final line = tester.widget<Text>(
        find.text('Sync failed · last sync $said'),
      );
      expect(line.style?.color, GerfautTokens.light.pending);
      // The failure's triangle, never the clock of an old sync.
      expect(find.byIcon(LucideIcons.triangleAlert), findsOneWidget);
      expect(find.byIcon(LucideIcons.clockAlert), findsNothing);
    });
  }

  testWidgets('a sync is called old only once the wallet is read back', (
    tester,
  ) async {
    final meta = makeMeta(
      totalSats: 123456,
      lastSync: SyncStamp(
        at: DateTime.now().millisecondsSinceEpoch ~/ 1000 - 45 * 60,
        tipHeight: 100,
        backend: 'mempool.space',
      ),
    );
    final bridge = FakeBridge(
      wallets: [meta],
      snapshots: {'w1': makeSnapshot(meta: meta, totalSats: 123456)},
    );
    await tester.pumpWidget(
      ProviderScope(
        retry: noRetry,
        overrides: [bridgeProvider.overrideWithValue(bridge)],
        child: MaterialApp(
          theme: themeFrom(GerfautTokens.light, Brightness.light),
          home: const WalletHomeScreen(walletId: 'w1'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    const words = 'Synced 45 min ago · mempool.space';

    // The sync is over; the wallet it fetched is still being read, and
    // the stamp in hand is the one from before it.
    final reading = bridge.snapshotGate = Completer<void>();
    await tester.tap(find.byTooltip('Sync'));
    await tester.pump();
    await tester.pump();
    expect(
      tester.widget<Text>(find.text(words)).style?.color,
      GerfautTokens.light.textMuted,
    );
    expect(find.byIcon(LucideIcons.clockAlert), findsNothing);

    // Read back with the same stamp: it is old indeed.
    reading.complete();
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.text(words)).style?.color,
      GerfautTokens.light.pending,
    );
    expect(find.byIcon(LucideIcons.clockAlert), findsOneWidget);
  });

  testWidgets('a false proof is said in words, not as the core logs it', (
    tester,
  ) async {
    final meta = makeMeta();
    final bridge = FakeBridge(
      wallets: [meta],
      snapshots: {'w1': makeSnapshot(meta: meta)},
    );
    bridge.onSyncWallet = (_) => throw const BridgeException(
      'false_proof',
      'sync failed via electrum.example.org: the server sent a false proof '
          'of a confirmation',
    );
    await tester.pumpWidget(
      ProviderScope(
        retry: noRetry,
        overrides: [bridgeProvider.overrideWithValue(bridge)],
        child: MaterialApp(
          theme: themeFrom(GerfautTokens.light, Brightness.light),
          home: const WalletHomeScreen(walletId: 'w1'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Sync'));
    await tester.pumpAndSettle();

    expect(find.text(falseProofMessage), findsOneWidget);
    expect(find.textContaining('electrum.example.org'), findsNothing);
  });

  testWidgets('the header keeps the sync and menus the rest', (tester) async {
    final meta = makeMeta();
    final bridge = FakeBridge(
      wallets: [meta],
      snapshots: {'w1': makeSnapshot(meta: meta)},
    );
    await tester.pumpWidget(
      ProviderScope(
        retry: noRetry,
        overrides: [bridgeProvider.overrideWithValue(bridge)],
        child: MaterialApp(
          theme: themeFrom(GerfautTokens.light, Brightness.light),
          home: const WalletHomeScreen(walletId: 'w1'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Two glyphs in the bar, and the name keeps everything the other
    // three gave up: it starts against the back arrow.
    expect(find.byTooltip('Sync'), findsOneWidget);
    expect(find.byTooltip('More'), findsOneWidget);
    expect(find.byTooltip('Hide balances'), findsNothing);
    expect(find.byTooltip('Broadcast'), findsNothing);
    expect(find.byTooltip('Export CSV'), findsNothing);
    expect(
      tester.getRect(find.text('Cold storage')).left,
      lessThan(tester.getRect(find.byTooltip('Sync')).left),
    );

    await openMenu(tester);
    // The differentiator first, the rarest last.
    const order = [
      'Policy',
      'Rename wallet',
      'Hide balances',
      'Export CSV',
      'Broadcast',
    ];
    double top(String label) => tester.getTopLeft(find.text(label)).dy;
    for (var i = 1; i < order.length; i++) {
      expect(top(order[i]), greaterThan(top(order[i - 1])));
      // A menu row is as big a target as any other control.
      expect(
        menuRowHeight(tester, order[i]),
        greaterThanOrEqualTo(GerfautTouch.target),
      );
    }

    await tester.tap(find.text('Broadcast'));
    await tester.pumpAndSettle();
    expect(find.text('SIGNED TRANSACTION OR PSBT'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();

    await pickFromMenu(tester, 'Export CSV');
    expect(
      find.text("This wallet's transaction history as a CSV file."),
      findsOneWidget,
    );
  });

  testWidgets('the menu renames the wallet, and only once it can', (
    tester,
  ) async {
    final meta = makeMeta();
    final bridge = FakeBridge(
      wallets: [meta],
      snapshots: {'w1': makeSnapshot(meta: meta)},
    );
    final gate = Completer<void>();
    bridge.snapshotGate = gate;
    await tester.pumpWidget(
      ProviderScope(
        retry: noRetry,
        overrides: [bridgeProvider.overrideWithValue(bridge)],
        child: MaterialApp(
          theme: themeFrom(GerfautTokens.light, Brightness.light),
          home: const WalletHomeScreen(walletId: 'w1'),
        ),
      ),
    );
    await tester.pump();

    // Nothing to rename while the name is unknown: the entry is not
    // offered rather than offered dead.
    await openMenu(tester);
    expect(find.text('Rename wallet'), findsNothing);
    await tester.tapAt(const Offset(20, 500));
    await tester.pumpAndSettle();

    gate.complete();
    await tester.pumpAndSettle();

    // Once loaded, the menu opens the dialog the title opens.
    await pickFromMenu(tester, 'Rename wallet');
    final field = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    expect(tester.widget<TextField>(field).controller?.text, 'Cold storage');
    await tester.enterText(field, 'Vault');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(bridge.wallets.single.name, 'Vault');
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('a transaction row reads in one line, date included', (
    tester,
  ) async {
    final meta = makeMeta(totalSats: 5000);
    final bridge = FakeBridge(
      wallets: [meta],
      snapshots: {
        'w1': makeSnapshot(
          meta: meta,
          totalSats: 5000,
          txs: [
            TxSummary(
              txid: 'a' * 64,
              netSats: 5000,
              feeSats: 141,
              status: TxStatus.confirmed(height: 100, timestamp: 1755000000),
              confirmations: 10,
            ),
            TxSummary(
              txid: 'b' * 64,
              netSats: -2000,
              feeSats: 141,
              status: TxStatus.pending(),
              confirmations: 0,
            ),
          ],
        ),
      },
    );
    await tester.pumpWidget(
      ProviderScope(
        retry: noRetry,
        overrides: [bridgeProvider.overrideWithValue(bridge)],
        child: MaterialApp(
          theme: themeFrom(GerfautTokens.light, Brightness.light),
          home: const WalletHomeScreen(walletId: 'w1'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The direction is already an arrow, a sign and a colour: the word
    // would be a fourth telling, and it costs the date its room.
    expect(find.text('Received'), findsNothing);
    expect(find.text('Sent'), findsNothing);
    expect(find.text(formatTimestamp(1755000000)), findsOneWidget);
    expect(find.byType(StatusPill), findsNothing);
    expect(find.byType(StatusGlyph), findsNWidgets(2));
    // Shape, not colour: a check for a mined transaction, a clock for
    // one still waiting.
    expect(find.byIcon(LucideIcons.check), findsOneWidget);
    expect(find.byIcon(LucideIcons.clock), findsOneWidget);
    // Ten confirmations deep, it is settled: the check goes quiet and
    // only the one still waiting keeps its colour.
    final tokens = GerfautTokens.light;
    expect(
      tester.widget<Icon>(find.byIcon(LucideIcons.check)).color,
      tokens.textMuted,
    );
    expect(
      tester.widget<Icon>(find.byIcon(LucideIcons.clock)).color,
      tokens.pending,
    );
    // The whole row still fits the list rhythm.
    expect(
      tester.getSize(find.byIcon(LucideIcons.arrowDownLeft)).height,
      lessThanOrEqualTo(48),
    );
  });

  group('the months of a history', () {
    Widget history(List<(int?, int)> rows) {
      final meta = makeMeta(totalSats: 5000);
      final bridge = FakeBridge(
        wallets: [meta],
        snapshots: {
          'w1': makeSnapshot(
            meta: meta,
            totalSats: 5000,
            txs: [
              for (final (index, (timestamp, sats)) in rows.indexed)
                TxSummary(
                  txid: '$index' * 64,
                  netSats: sats,
                  feeSats: 141,
                  status: timestamp == null
                      ? const TxStatus.pending()
                      : TxStatus.confirmed(height: 100, timestamp: timestamp),
                  confirmations: timestamp == null ? 0 : 10,
                ),
            ],
          ),
        },
      );
      return ProviderScope(
        retry: noRetry,
        overrides: [bridgeProvider.overrideWithValue(bridge)],
        child: MaterialApp(
          theme: themeFrom(GerfautTokens.light, Brightness.light),
          home: const WalletHomeScreen(walletId: 'w1'),
        ),
      );
    }

    int at(int year, int month, int day) =>
        DateTime(year, month, day, 12).millisecondsSinceEpoch ~/ 1000;

    testWidgets('each opens on its name, once, a heading', (tester) async {
      await tester.pumpWidget(
        history([
          (null, 900),
          (at(2026, 1, 9), 5000),
          (at(2026, 1, 2), -2000),
          (at(2025, 12, 30), 700),
        ]),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ListBand), findsNWidgets(2));
      final january = tester.getTopLeft(find.text('January 2026')).dy;
      final december = tester.getTopLeft(find.text('December 2025')).dy;
      // What waits for a block has no month yet: it stands above them.
      expect(
        tester.getTopLeft(find.byIcon(LucideIcons.clock)).dy < january,
        true,
      );
      expect(
        tester.getTopLeft(find.text(formatTimestamp(at(2026, 1, 2)))).dy,
        inInclusiveRange(january, december),
      );
      expect(
        tester.getTopLeft(find.text(formatTimestamp(at(2025, 12, 30)))).dy,
        greaterThan(december),
      );
      expect(
        tester.getSemantics(find.text('January 2026')),
        isSemantics(label: 'January 2026', isHeader: true),
      );
    });

    // A block may be dated a little before the one under it: around the
    // turn of a month, that must not open the later month again.
    testWidgets('one that was left never comes back', (tester) async {
      int hour(int year, int month, int day, int hour) =>
          DateTime(year, month, day, hour).millisecondsSinceEpoch ~/ 1000;
      await tester.pumpWidget(
        history([
          (hour(2026, 1, 1, 1), 5000),
          (hour(2025, 12, 31, 23), -2000),
          (hour(2026, 1, 1, 0), 700),
        ]),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ListBand), findsNWidgets(2));
    });

    testWidgets('a single one goes unsaid: every row has its date', (
      tester,
    ) async {
      await tester.pumpWidget(
        history([(at(2026, 1, 9), 5000), (at(2026, 1, 2), -2000)]),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ListBand), findsNothing);
    });
  });

  // One row waiting, one three deep, one settled, on each list: the
  // shape says which, the colour stays on the two still moving.
  for (final tab in ['Transactions', 'UTXOs']) {
    testWidgets('$tab: a clock, a pie at three, a check at six', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      const depths = [0, 3, settledConfirmations];
      TxStatus statusAt(int depth) => depth == 0
          ? const TxStatus.pending()
          : TxStatus.confirmed(
              height: 200 - depth,
              timestamp: 1755000000 - depth,
            );
      final meta = makeMeta(totalSats: 5000);
      final bridge = FakeBridge(
        wallets: [meta],
        snapshots: {
          'w1': makeSnapshot(
            meta: meta,
            totalSats: 5000,
            txs: [
              for (final depth in depths)
                TxSummary(
                  txid: '$depth' * 64,
                  netSats: 1000 + depth,
                  feeSats: 141,
                  status: statusAt(depth),
                  confirmations: depth,
                ),
            ],
          ),
        },
        utxos: {
          'w1': [
            for (final depth in depths)
              UtxoInfo(
                txid: '$depth' * 64,
                vout: 0,
                address: 'tb1q6rz28mcfaxtmd6v789l9rrlrusdprr9pqcpvkl',
                valueSats: 1000 + depth,
                status: statusAt(depth),
                confirmations: depth,
                keychain: 'external',
                derivationIndex: depth,
              ),
          ],
        },
      );
      await tester.pumpWidget(
        ProviderScope(
          retry: noRetry,
          overrides: [bridgeProvider.overrideWithValue(bridge)],
          child: MaterialApp(
            theme: themeFrom(GerfautTokens.light, Brightness.light),
            home: const WalletHomeScreen(walletId: 'w1'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      if (tab == 'UTXOs') {
        await tester.tap(find.text('UTXOs'));
        await tester.pumpAndSettle();
      }

      final tokens = GerfautTokens.light;
      expect(find.byType(StatusGlyph), findsNWidgets(3));
      final pie = tester.widget<ConfirmationPie>(find.byType(ConfirmationPie));
      expect(pie.filled, 3);
      expect(pie.color, tokens.confirmed);
      // The box of the clock and the check, so the column holds.
      expect(tester.getSize(find.byType(ConfirmationPie)), const Size(14, 14));
      // The row may merge its parts into one announcement: the count is
      // in it, in full, and the short written form is not.
      expect(
        find.bySemanticsLabel(RegExp(r'\b3 of 6 confirmations\b')),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel(RegExp(r'\bconf\b')), findsNothing);
      final check = tester.widget<Icon>(find.byIcon(LucideIcons.check));
      expect(check.color, tokens.textMuted);
      expect(check.semanticLabel, 'Confirmed');
      final clock = tester.widget<Icon>(find.byIcon(LucideIcons.clock));
      expect(clock.color, tokens.pending);
      expect(clock.semanticLabel, 'Pending');
      semantics.dispose();
    });
  }

  testWidgets('a narrow row keeps the hour, on a line of its own', (
    tester,
  ) async {
    // A small phone: the date, the state and the amount no longer fit
    // one line, and a date cut at its end would lose the hour.
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final meta = makeMeta(totalSats: 5000);
    final bridge = FakeBridge(
      wallets: [meta],
      snapshots: {
        'w1': makeSnapshot(
          meta: meta,
          totalSats: 5000,
          txs: [
            TxSummary(
              txid: 'a' * 64,
              netSats: 5000,
              feeSats: 141,
              status: TxStatus.confirmed(height: 100, timestamp: 1755000000),
              confirmations: 10,
            ),
            TxSummary(
              txid: '${'b' * 60}cdef',
              netSats: -2000,
              feeSats: 141,
              status: TxStatus.pending(),
              confirmations: 0,
            ),
          ],
        ),
      },
    );
    await tester.pumpWidget(
      ProviderScope(
        retry: noRetry,
        overrides: [bridgeProvider.overrideWithValue(bridge)],
        child: MaterialApp(
          theme: themeFrom(GerfautTokens.light, Brightness.light),
          home: const WalletHomeScreen(walletId: 'w1'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text(formatTimestamp(1755000000)), findsNothing);
    expect(find.text(formatDate(1755000000)), findsOneWidget);
    expect(find.text(formatClock(1755000000)), findsOneWidget);
    // A transaction still waiting says so, and is named by its txid, cut
    // in the middle to the room there is: its last characters are still
    // its last characters.
    expect(find.text('Pending'), findsOneWidget);
    final pending = tester.widget<Text>(find.textContaining('…'));
    expect(pending.data, startsWith('bbbb'));
    expect(pending.data, endsWith('cdef'));
  });

  testWidgets('tapping the title renames the wallet, over the page', (
    tester,
  ) async {
    final meta = makeMeta();
    final bridge = FakeBridge(
      wallets: [meta],
      snapshots: {'w1': makeSnapshot(meta: meta)},
    );
    await tester.pumpWidget(
      ProviderScope(
        retry: noRetry,
        overrides: [bridgeProvider.overrideWithValue(bridge)],
        child: MaterialApp(
          theme: themeFrom(GerfautTokens.light, Brightness.light),
          home: const WalletHomeScreen(walletId: 'w1'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // No pencil next to the title: the ink under the finger and the
    // spoken label are the whole affordance.
    expect(find.byIcon(LucideIcons.pencil), findsNothing);
    expect(find.byTooltip('Rename this wallet'), findsOneWidget);
    // And the title still starts where every other page's does.
    expect(tester.getRect(find.text('Cold storage')).height, greaterThan(0));

    await tester.tap(find.text('Cold storage'));
    await tester.pumpAndSettle();

    // The page is still behind it: renaming never navigates away.
    expect(find.text('Rename wallet'), findsOneWidget);
    expect(find.text('Receive'), findsOneWidget);
    final field = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    expect(tester.widget<TextField>(field).controller?.text, 'Cold storage');
    expectKeyboardKeepsNothing(tester);

    await tester.enterText(field, 'Vault');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(bridge.wallets.single.name, 'Vault');
    expect(find.text('Wallet renamed'), findsOneWidget);
    // The header carries the new name without a reopen.
    expect(find.text('Vault'), findsOneWidget);
    expect(find.text('Cold storage'), findsNothing);

    // Flush the snackbar timer.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('a refused name keeps the dialog up, with the reason', (
    tester,
  ) async {
    final meta = makeMeta();
    final bridge = _RefusingRename(
      wallets: [meta],
      snapshots: {'w1': makeSnapshot(meta: meta)},
    );
    await tester.pumpWidget(
      ProviderScope(
        retry: noRetry,
        overrides: [bridgeProvider.overrideWithValue(bridge)],
        child: MaterialApp(
          theme: themeFrom(GerfautTokens.light, Brightness.light),
          home: const WalletHomeScreen(walletId: 'w1'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cold storage'));
    await tester.pumpAndSettle();
    final field = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(field, 'Vault');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('The vault could not be written.'), findsOneWidget);
    expect(tester.widget<TextField>(field).controller?.text, 'Vault');
    expect(find.text('Wallet renamed'), findsNothing);

    bridge.refusing = false;
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Wallet renamed'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('leaving mid-rename does not fault on a dead screen', (
    tester,
  ) async {
    final meta = makeMeta();
    final bridge = FakeBridge(
      wallets: [meta],
      snapshots: {'w1': makeSnapshot(meta: meta)},
    );
    final gate = Completer<void>();
    bridge.renameGate = gate;
    await tester.pumpWidget(
      ProviderScope(
        retry: noRetry,
        overrides: [bridgeProvider.overrideWithValue(bridge)],
        child: MaterialApp(
          theme: themeFrom(GerfautTokens.light, Brightness.light),
          home: const WalletHomeScreen(walletId: 'w1'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cold storage'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'Vault',
    );
    await tester.tap(find.text('Save'));
    await tester.pump();

    // The screen goes while the core is still writing. All that is
    // left to do is refresh a page that no longer exists.
    await tester.pumpWidget(
      ProviderScope(
        retry: noRetry,
        overrides: [bridgeProvider.overrideWithValue(bridge)],
        child: MaterialApp(
          theme: themeFrom(GerfautTokens.light, Brightness.light),
          home: const SizedBox.shrink(),
        ),
      ),
    );
    // Not settled: Save turns its spinner for as long as the core
    // writes.
    await tester.pump(const Duration(milliseconds: 500));

    gate.complete();
    await tester.pumpAndSettle();

    // The name was written; nothing was thrown on the way back.
    expect(bridge.wallets.single.name, 'Vault');
    expect(tester.takeException(), isNull);
  });

  testWidgets('an empty or unchanged name writes nothing', (tester) async {
    final meta = makeMeta();
    final bridge = FakeBridge(
      wallets: [meta],
      snapshots: {'w1': makeSnapshot(meta: meta)},
    );
    await tester.pumpWidget(
      ProviderScope(
        retry: noRetry,
        overrides: [bridgeProvider.overrideWithValue(bridge)],
        child: MaterialApp(
          theme: themeFrom(GerfautTokens.light, Brightness.light),
          home: const WalletHomeScreen(walletId: 'w1'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Finder field() => find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );

    // Cancelling closes on the name it opened with.
    await tester.tap(find.text('Cold storage'));
    await tester.pumpAndSettle();
    await tester.enterText(field(), 'Vault');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(bridge.wallets.single.name, 'Cold storage');

    // An empty field, and the same name again: both close in silence.
    await tester.tap(find.text('Cold storage'));
    await tester.pumpAndSettle();
    await tester.enterText(field(), '   ');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Wallet renamed'), findsNothing);

    await tester.tap(find.text('Cold storage'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Wallet renamed'), findsNothing);
    expect(bridge.wallets.single.name, 'Cold storage');
  });

  testWidgets('the sync icon turns while the sync runs', (tester) async {
    final meta = makeMeta(totalSats: 5000);
    final bridge = FakeBridge(
      wallets: [meta],
      snapshots: {'w1': makeSnapshot(meta: meta, totalSats: 5000)},
    );
    final gate = Completer<void>();
    bridge.syncGate = gate;
    await tester.pumpWidget(
      ProviderScope(
        retry: noRetry,
        overrides: [bridgeProvider.overrideWithValue(bridge)],
        child: MaterialApp(
          theme: themeFrom(GerfautTokens.light, Brightness.light),
          home: const WalletHomeScreen(walletId: 'w1'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    RotationTransition spinner() => tester.widget<RotationTransition>(
      find.descendant(
        of: find.byType(SyncButton),
        matching: find.byType(RotationTransition),
      ),
    );
    expect(spinner().turns.value, 0);

    await tester.tap(find.byTooltip('Sync'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    // Turning, and saying so in words as well: motion is never the only
    // channel.
    expect(spinner().turns.value, greaterThan(0));
    expect(find.byTooltip('Syncing…'), findsOneWidget);
    expect(find.textContaining('Syncing…'), findsWidgets);

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.byTooltip('Sync'), findsOneWidget);
  });
  testWidgets('the balance card scrolls away, the tabs stay', (tester) async {
    tester.view.physicalSize = const Size(411, 731);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final meta = makeMeta(totalSats: 5000);
    final bridge = FakeBridge(
      wallets: [meta],
      snapshots: {
        'w1': makeSnapshot(
          meta: meta,
          totalSats: 5000,
          txs: [
            for (var i = 0; i < 40; i++)
              TxSummary(
                txid: '$i'.padLeft(64, 'a'),
                netSats: 1000 + i,
                feeSats: 141,
                status: TxStatus.confirmed(
                  height: 100 + i,
                  timestamp: 1755000000 - i * 3600,
                ),
                confirmations: 10,
              ),
          ],
        ),
      },
      utxos: {
        'w1': [
          for (var i = 0; i < 30; i++)
            UtxoInfo(
              txid: _txid,
              vout: i,
              address: null,
              valueSats: 1000 + i,
              status: const TxStatus.confirmed(height: 200000),
              confirmations: settledConfirmations,
              keychain: null,
              derivationIndex: null,
            ),
        ],
      },
    );
    await tester.pumpWidget(
      ProviderScope(
        retry: noRetry,
        overrides: [bridgeProvider.overrideWithValue(bridge)],
        child: MaterialApp(
          theme: themeFrom(GerfautTokens.light, Brightness.light),
          home: const WalletHomeScreen(walletId: 'w1'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final barBottom = tester.getBottomLeft(find.byType(AppBar)).dy;
    double tabsTop() => tester.getTopLeft(find.byType(TabBar)).dy;
    double listOffset(String tab) => tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byKey(PageStorageKey<String>(tab)),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position
        .pixels;
    expect(tabsTop(), greaterThan(barBottom + 100));

    // A drag on the list takes the card off the screen first, then the
    // tabs stay put under the bar while the rows run under them.
    await tester.drag(find.byType(TabBarView), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(tabsTop(), closeTo(barBottom, 0.5));
    expect(
      tester.getBottomLeft(find.text('TOTAL BALANCE')).dy,
      lessThanOrEqualTo(barBottom),
    );
    // The page has scrolled: the bar draws its hairline over the tabs.
    final bar = tester.widget<AppBar>(find.byType(AppBar));
    expect((bar.shape! as Border).bottom.color, GerfautTokens.light.border);
    final transactions = listOffset('transactions');
    expect(transactions, greaterThan(0));

    // Each tab keeps its own place in its list.
    await tester.tap(find.text('UTXOs'));
    await tester.pumpAndSettle();
    expect(tabsTop(), closeTo(barBottom, 0.5));
    await tester.tap(find.text('Transactions'));
    await tester.pumpAndSettle();
    expect(listOffset('transactions'), closeTo(transactions, 0.5));

    // Back down, the card comes back with the top of the list.
    await tester.fling(find.byType(TabBarView), const Offset(0, 2000), 3000);
    await tester.pumpAndSettle();
    expect(tabsTop(), greaterThan(barBottom + 100));
  });

  testWidgets('the pinned tabs follow the theme and the counts', (
    tester,
  ) async {
    final meta = makeMeta(totalSats: 5000);
    final bridge = FakeBridge(
      wallets: [meta],
      snapshots: {'w1': makeSnapshot(meta: meta, totalSats: 5000)},
    );
    Widget page(Brightness brightness) => ProviderScope(
      retry: noRetry,
      overrides: [bridgeProvider.overrideWithValue(bridge)],
      child: MaterialApp(
        theme: themeFrom(
          brightness == Brightness.light
              ? GerfautTokens.light
              : GerfautTokens.dark,
          brightness,
        ),
        home: const WalletHomeScreen(walletId: 'w1'),
      ),
    );
    Color ground() => tester
        .widget<Material>(
          find
              .ancestor(
                of: find.byType(TabBar),
                matching: find.byType(Material),
              )
              .first,
        )
        .color!;

    await tester.pumpWidget(page(Brightness.light));
    await tester.pumpAndSettle();
    expect(ground(), GerfautTokens.light.surface);
    expect(find.byType(CountBadge), findsNothing);

    // The theme changes under the same page, and a sync brings a count.
    bridge.snapshots['w1'] = makeSnapshot(
      meta: meta,
      totalSats: 5000,
      txs: [
        TxSummary(
          txid: 'a' * 64,
          netSats: 5000,
          feeSats: 141,
          status: TxStatus.confirmed(height: 100, timestamp: 1755000000),
          confirmations: 10,
        ),
      ],
    );
    await tester.pumpWidget(page(Brightness.dark));
    await tester.tap(find.byTooltip('Sync'));
    await tester.pumpAndSettle();
    expect(ground(), GerfautTokens.dark.surface);
    expect(
      find.descendant(
        of: find.byType(TabBar),
        matching: find.widgetWithText(CountBadge, '1'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a first sync shows no zero while its result loads', (
    tester,
  ) async {
    final meta = makeMeta();
    final bridge = FakeBridge(
      wallets: [meta],
      snapshots: {'w1': makeSnapshot(meta: meta)},
    );
    final gate = Completer<void>();
    bridge.syncGate = gate;
    await tester.pumpWidget(
      ProviderScope(
        retry: noRetry,
        overrides: [bridgeProvider.overrideWithValue(bridge)],
        child: MaterialApp(
          theme: themeFrom(GerfautTokens.light, Brightness.light),
          home: const WalletHomeScreen(walletId: 'w1'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Sync'));
    await tester.pump();
    expect(find.text('—'), findsOneWidget);

    // The sync ends; the snapshot it fetched is still being read.
    const stamp = SyncStamp(
      at: 1755000000,
      tipHeight: 100,
      backend: 'mempool.space',
    );
    final synced = makeMeta(totalSats: 123456, lastSync: stamp);
    bridge.snapshots['w1'] = makeSnapshot(meta: synced, totalSats: 123456);
    final reading = Completer<void>();
    bridge.snapshotGate = reading;
    gate.complete();
    await tester.pump();
    await tester.pump();

    // Still no figure: neither the zero nor a note that says none came.
    expect(find.text('—'), findsOneWidget);
    expect(find.text('Not synced yet.'), findsNothing);
    expect(find.text('No transactions yet'), findsNothing);

    reading.complete();
    await tester.pumpAndSettle();
    expect(find.text('—'), findsNothing);
    expect(
      find.textContaining('0.00123456', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets('a first sync shows no figure, and says Syncing… once', (
    tester,
  ) async {
    final meta = makeMeta();
    final bridge = FakeBridge(
      wallets: [meta],
      snapshots: {'w1': makeSnapshot(meta: meta)},
    );
    final gate = Completer<void>();
    bridge.syncGate = gate;
    await tester.pumpWidget(
      ProviderScope(
        retry: noRetry,
        overrides: [bridgeProvider.overrideWithValue(bridge)],
        child: MaterialApp(
          theme: themeFrom(GerfautTokens.light, Brightness.light),
          home: const WalletHomeScreen(walletId: 'w1'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Not syncing: the zero is explained.
    expect(find.text('Not synced yet.'), findsOneWidget);
    expect(find.text('No transactions yet'), findsOneWidget);

    await tester.tap(find.byTooltip('Sync'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    // As on the desktop app: a dash where the figure goes, no zero, and
    // nothing that says the wallet has no history.
    expect(find.text('—'), findsOneWidget);
    expect(find.textContaining('0.00000000', findRichText: true), findsNothing);
    expect(find.text('Not synced yet.'), findsNothing);
    expect(find.text('No transactions yet'), findsNothing);
    // Under the hairline of the card alone: the list says what is being
    // waited for.
    expect(find.text('Syncing…'), findsOneWidget);
    expect(find.text('Reading this wallet\'s history'), findsOneWidget);

    // Hidden balances stay hidden, dash or not.
    ProviderScope.containerOf(tester.element(find.byType(WalletHomeScreen)))
        .read(maskedProvider.notifier)
        .toggle();
    await tester.pump();
    await tester.pump();
    expect(find.text('—'), findsNothing);
    expect(findMasked(), findsWidgets);

    gate.complete();
    await tester.pumpAndSettle();
  });

  Widget homeOf(FakeBridge bridge) => ProviderScope(
    retry: noRetry,
    overrides: [bridgeProvider.overrideWithValue(bridge)],
    child: MaterialApp(
      theme: themeFrom(GerfautTokens.light, Brightness.light),
      home: const WalletHomeScreen(walletId: 'w1'),
    ),
  );
  const synced = SyncStamp(
    at: 1755000000,
    tipHeight: 100,
    backend: 'mempool.space',
  );

  testWidgets('a settled balance says nothing about being settled', (
    tester,
  ) async {
    final meta = makeMeta(totalSats: 123456, lastSync: synced);
    final bridge = FakeBridge(
      wallets: [meta],
      snapshots: {'w1': makeSnapshot(meta: meta, totalSats: 123456)},
    );
    await tester.pumpWidget(homeOf(bridge));
    await tester.pumpAndSettle();

    // The normal state does not announce itself: no note, no clock.
    expect(find.text('All funds confirmed.'), findsNothing);
    expect(find.textContaining('pending'), findsNothing);
    expect(find.byIcon(LucideIcons.clock), findsNothing);
  });

  testWidgets('what is still out of a block reads under the total, signed', (
    tester,
  ) async {
    final meta = makeMeta(totalSats: 173456, lastSync: synced);
    final bridge = FakeBridge(
      wallets: [meta],
      snapshots: {
        'w1': makeSnapshot(
          meta: meta,
          totalSats: 173456,
          pendingNetSats: 50000,
        ),
      },
    );
    await tester.pumpWidget(homeOf(bridge));
    await tester.pumpAndSettle();

    // The total already counts the arriving funds; the line under it
    // says how much of it is still waiting, in the unit of the total.
    expect(
      find.textContaining('0.00173456', findRichText: true),
      findsOneWidget,
    );
    final figure = formatAmountSigned(50000, AmountUnit.btc);
    expect(find.text(figure), findsOneWidget);
    expect(find.byIcon(LucideIcons.clock), findsOneWidget);
    expect(
      tester.widget<Text>(find.text(figure)).style!.color,
      GerfautTokens.light.pending,
    );
    expect(
      find.text('Includes pending funds not yet confirmed.'),
      findsNothing,
    );

    // Masked, the figure hides and the clock stays: that something is
    // in flight is not an amount.
    await pickFromMenu(tester, 'Hide balances');
    expect(find.text(figure), findsNothing);
    expect(find.byIcon(LucideIcons.clock), findsOneWidget);
  });

  testWidgets('a spend the chain has not taken yet reads as a minus', (
    tester,
  ) async {
    final meta = makeMeta(totalSats: 69000, lastSync: synced);
    final bridge = FakeBridge(
      wallets: [meta],
      snapshots: {
        'w1': makeSnapshot(
          meta: meta,
          totalSats: 69000,
          pendingNetSats: -31000,
        ),
      },
    );
    await tester.pumpWidget(homeOf(bridge));
    await tester.pumpAndSettle();

    final figure = formatAmountSigned(-31000, AmountUnit.btc);
    expect(figure, startsWith('-'));
    expect(find.text(figure), findsOneWidget);
    expect(find.byIcon(LucideIcons.clock), findsOneWidget);
  });

  testWidgets('a sync failure outranks the pending line', (tester) async {
    final meta = makeMeta(totalSats: 173456, lastSync: synced);
    final bridge = FakeBridge(
      wallets: [meta],
      snapshots: {
        'w1': makeSnapshot(
          meta: meta,
          totalSats: 173456,
          pendingNetSats: 50000,
        ),
      },
    );
    bridge.onSyncWallet = (_) =>
        throw const BridgeException('sync', 'mempool.space: timed out');
    await tester.pumpWidget(homeOf(bridge));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Sync'));
    await tester.pumpAndSettle();

    // A figure whose source is in doubt is not one to detail.
    expect(
      find.text('Sync failed: showing the last known balance.'),
      findsOneWidget,
    );
    expect(find.byIcon(LucideIcons.clock), findsNothing);
  });

  testWidgets('the menu links the policy page, digest and all', (tester) async {
    final meta = makeMeta(totalSats: 5000);
    final bridge = FakeBridge(
      wallets: [meta],
      snapshots: {'w1': makeSnapshot(meta: meta, totalSats: 5000)},
    );
    bridge.policies['w1'] = PolicySnapshot.fromJson(multisigPolicyJson());
    await tester.pumpWidget(homeOf(bridge));
    await tester.pumpAndSettle();

    // The balance card is down to the figure it is for.
    expect(find.text('Policy'), findsNothing);

    await openMenu(tester);
    // What the row used to show rides under the label instead.
    expect(find.text('Policy'), findsOneWidget);
    expect(find.text('2 of 3 keys'), findsOneWidget);

    // The digest is structure, not an amount: the eye leaves it alone.
    await tester.tap(find.text('Hide balances'));
    await tester.pumpAndSettle();
    await openMenu(tester);
    expect(find.text('2 of 3 keys'), findsOneWidget);

    await tester.tap(find.text('Policy'));
    await tester.pumpAndSettle();
    expect(find.text('2 of 3 keys sign.'), findsOneWidget);
  });

  testWidgets('a screen reader can open the policy page from the menu', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final meta = makeMeta(totalSats: 5000);
    final bridge = FakeBridge(
      wallets: [meta],
      snapshots: {'w1': makeSnapshot(meta: meta, totalSats: 5000)},
    );
    bridge.policies['w1'] = PolicySnapshot.fromJson(multisigPolicyJson());
    await tester.pumpWidget(homeOf(bridge));
    await tester.pumpAndSettle();

    // One node for the whole entry, and a double-tap that acts: the
    // ink well's own tap is excluded with the child semantics.
    await openMenu(tester);
    final row = find.semantics.byLabel('Policy: 2 of 3 keys');
    expect(
      row,
      isSemantics(
        label: 'Policy: 2 of 3 keys',
        isButton: true,
        hasTapAction: true,
      ),
    );
    tester.semantics.tap(row);
    await tester.pumpAndSettle();
    expect(find.text('2 of 3 keys sign.'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('a policy that cannot be read still opens its page', (
    tester,
  ) async {
    final meta = makeMeta();
    final bridge = FakeBridge(
      wallets: [meta],
      snapshots: {'w1': makeSnapshot(meta: meta)},
    );
    bridge.onWalletPolicy = (_) =>
        throw const BridgeException('descriptor', 'the policy cannot be read');
    await tester.pumpWidget(homeOf(bridge));
    await tester.pumpAndSettle();

    // The entry stands without its digest, never disabled and never
    // spinning, and still leads to the page that says why.
    await openMenu(tester);
    expect(find.text('Policy'), findsOneWidget);
    await tester.tap(find.text('Policy'));
    await tester.pumpAndSettle();
    expect(find.byType(LoadFailure), findsOneWidget);
    expect(find.text('The policy cannot be read.'), findsOneWidget);
  });
}

/// The bridge of [FakeBridge], whose UTXO reads can be held or refused.
class _RefusingRename extends FakeBridge {
  _RefusingRename({required super.wallets, required super.snapshots});

  bool refusing = true;

  @override
  Future<void> renameWallet(String id, String name) async {
    if (refusing) {
      throw const BridgeException('storage', 'the vault could not be written');
    }
    return super.renameWallet(id, name);
  }
}

class _UtxoBridge extends FakeBridge {
  _UtxoBridge({required super.wallets, required super.snapshots, super.utxos});

  Completer<void>? gate;
  bool fails = false;
  int reads = 0;

  @override
  Future<List<UtxoInfo>> utxos(String id) async {
    reads++;
    await gate?.future;
    if (fails) throw const BridgeException('internal', 'vault read failed');
    return super.utxos(id);
  }
}

const _txid =
    'a1b2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718293a4b5c6d7e8f90';

Future<_UtxoBridge> _openUtxos(
  WidgetTester tester, {
  List<UtxoInfo>? utxos,
  bool fails = false,
}) async {
  final meta = makeMeta(totalSats: 150000);
  final bridge = _UtxoBridge(
    wallets: [meta],
    snapshots: {'w1': makeSnapshot(meta: meta, totalSats: 150000)},
    utxos: {
      'w1':
          utxos ??
          const [
            UtxoInfo(
              txid: _txid,
              vout: 1,
              address: 'tb1q6rz28mcfaxtmd6v789l9rrlrusdprr9pqcpvkl',
              valueSats: 100000,
              status: TxStatus.confirmed(height: 200000),
              confirmations: settledConfirmations,
              keychain: 'external',
              derivationIndex: 0,
            ),
            UtxoInfo(
              txid: _txid,
              vout: 0,
              address: null,
              valueSats: 50000,
              status: TxStatus.pending(),
              confirmations: 0,
              keychain: null,
              derivationIndex: null,
            ),
          ],
    },
  )..fails = fails;
  await tester.pumpWidget(
    ProviderScope(
      retry: noRetry,
      overrides: [bridgeProvider.overrideWithValue(bridge)],
      child: MaterialApp(
        theme: themeFrom(GerfautTokens.light, Brightness.light),
        home: const WalletHomeScreen(walletId: 'w1'),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('UTXOs'));
  await tester.pumpAndSettle();
  return bridge;
}

void _utxoTests() {
  group('the UTXOs tab', () {
    testWidgets('one line per coin: state, address, amount', (tester) async {
      final semantics = tester.ensureSemantics();
      await _openUtxos(tester);

      // The address, cut in its middle; the outpoint waits in the sheet.
      expect(find.textContaining('a1b2c3d4'), findsNothing);
      expect(find.textContaining(RegExp(r'^tb1q6rz28mcf.*…')), findsOneWidget);
      // The state is a glyph, as on the transaction list, never a pill
      // on every row: a mined coin is settled and reads quiet, only the
      // one still waiting keeps its colour.
      final tokens = GerfautTokens.light;
      expect(find.byType(StatusPill), findsNothing);
      expect(find.byType(StatusGlyph), findsNWidgets(2));
      final check = tester.widget<Icon>(find.byIcon(LucideIcons.check));
      expect(check.color, tokens.textMuted);
      expect(check.semanticLabel, 'Confirmed');
      final clock = tester.widget<Icon>(find.byIcon(LucideIcons.clock));
      expect(clock.color, tokens.pending);
      expect(clock.semanticLabel, 'Pending');
      expect(find.textContaining('0.00100000', findRichText: true), findsOne);
      // A coin with no address says so rather than leaving a gap.
      expect(find.text('No address'), findsOneWidget);
      // Each row is one button, read as one sentence: the amount, the
      // state in its word (a settled coin keeps "Confirmed" even though
      // its check is quiet), its age once settled, the address short and
      // the start of its outpoint, which tells two coins on one address apart.
      expect(
        find.bySemanticsLabel(
          RegExp(
            r'^0\.00100000 BTC, Confirmed, 6 blocks, tb1q6r…pvkl, [0-9a-f]{8}, output \d+$',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          RegExp(
            r'^0\.00050000 BTC, Pending, No address, [0-9a-f]{8}, output \d+$',
          ),
        ),
        findsOneWidget,
      );
      // One line each: the copy chips, two 48 dp targets stacked, no
      // longer make the row.
      for (final row in tester.widgetList(find.byType(UtxoRow))) {
        expect(tester.getSize(find.byWidget(row)).height, 48);
      }
      semantics.dispose();
    });

    testWidgets('hidden balances hide the coins too', (tester) async {
      await _openUtxos(tester);
      List<int> outputs() => [
        for (final row in tester.widgetList<UtxoRow>(find.byType(UtxoRow)))
          row.utxo.vout,
      ];
      expect(outputs(), [1, 0]);
      await pickFromMenu(tester, 'Hide balances');
      await tester.tap(find.text('UTXOs'));
      await tester.pumpAndSettle();
      // Nor does their order tell the biggest: the latest comes first.
      expect(outputs(), [0, 1]);
      expect(
        find.textContaining('0.00100000', findRichText: true),
        findsNothing,
      );
      expect(
        find.textContaining('0.00050000', findRichText: true),
        findsNothing,
      );
      expect(find.byType(StatusGlyph), findsNWidgets(2));
    });

    testWidgets('the rows stay on screen while a sync reads them again', (
      tester,
    ) async {
      final bridge = await _openUtxos(tester);
      final gate = bridge.gate = Completer<void>();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(StatusGlyph).first),
      );
      container.invalidate(utxosProvider('w1'));
      await tester.pump();
      await tester.pump();
      expect(bridge.reads, 2);
      expect(find.text('Loading UTXOs…'), findsNothing);
      expect(find.byType(StatusGlyph), findsNWidgets(2));
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.byType(StatusGlyph), findsNWidgets(2));
    });

    testWidgets('a narrow phone keeps the amount beside the state', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _openUtxos(tester);

      expect(tester.takeException(), isNull);
      for (final (glyph, amount) in [
        (LucideIcons.check, '0.00100000'),
        (LucideIcons.clock, '0.00050000'),
      ]) {
        final state = tester.getRect(find.byIcon(glyph));
        final figure = tester.getRect(
          find.textContaining(amount, findRichText: true).first,
        );
        // On the same line, the state before the amount, and both
        // inside the screen.
        expect(state.right, lessThanOrEqualTo(figure.left), reason: amount);
        expect(state.top, lessThan(figure.bottom), reason: amount);
        expect(state.bottom, greaterThan(figure.top), reason: amount);
        expect(figure.right, lessThanOrEqualTo(320), reason: amount);
      }
    });

    testWidgets('a list that cannot be read says so, and asks again', (
      tester,
    ) async {
      final bridge = await _openUtxos(tester, fails: true);
      expect(find.text('The UTXOs could not be loaded.'), findsOneWidget);
      expect(find.text('Vault read failed.'), findsOneWidget);
      expect(find.text('No unspent outputs'), findsNothing);

      bridge.fails = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('The UTXOs could not be loaded.'), findsNothing);
      expect(find.byType(StatusGlyph), findsNWidgets(2));
    });

    testWidgets('no coins: says what the tab is for', (tester) async {
      await _openUtxos(tester, utxos: const []);
      expect(find.text('No unspent outputs'), findsOneWidget);
      expect(
        find.text('UTXOs appear here as soon as the wallet holds coins.'),
        findsOneWidget,
      );
    });
  });
}
