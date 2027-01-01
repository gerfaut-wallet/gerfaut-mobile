// The screens follow what a sync they did not start wrote to the vault:
// the background check's, or Live's. A payment told in a notification is
// on the wallet's page when the user comes back, without a pull.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerfaut/screens/wallet_home.dart';
import 'package:gerfaut/src/models.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'fakes.dart';
import 'parity_test.dart' show app;

/// Synced a moment ago: no sync of the open app falls due during a test,
/// so whatever the page shows anew came from the vault alone.
WalletMeta _fresh() => makeMeta(
  lastSync: SyncStamp(
    at: DateTime.now().millisecondsSinceEpoch ~/ 1000,
    tipHeight: 100,
    backend: 'electrum.example.org',
  ),
);

const _payment = TxSummary(
  txid: 'c0ffee00c0ffee00c0ffee00c0ffee00c0ffee00c0ffee00c0ffee00c0ffee00',
  netSats: 60000,
  feeSats: 141,
  status: TxStatus.pending(),
  confirmations: 0,
);

/// A vault opened before, with one wallet that has no transaction yet.
FakeBridge _returning() {
  final meta = _fresh();
  return FakeBridge(
    wallets: [meta],
    snapshots: {meta.id: makeSnapshot(meta: meta)},
    settings: kSeenSettings,
  );
}

/// What a sync elsewhere leaves in the vault: the payment, on the page
/// and in the wallet's figures.
void _paid(FakeBridge bridge) {
  final meta = bridge.wallets.single;
  bridge.snapshots[meta.id] = makeSnapshot(
    meta: meta,
    totalSats: 60000,
    pendingNetSats: 60000,
    txs: const [_payment],
  );
}

WalletSync _told(CoreSyncState state) =>
    WalletSync(walletId: 'w1', state: state);

/// The app on the wallet's page, as left before the user went away.
Future<FakeBridge> _onWalletPage(WidgetTester tester) async {
  final bridge = _returning();
  await tester.pumpWidget(app(bridge));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Cold storage'));
  await tester.pumpAndSettle();
  expect(find.byType(WalletHomeScreen), findsOneWidget);
  expect(find.byIcon(LucideIcons.clock), findsNothing);
  return bridge;
}

void main() {
  testWidgets('a payment a sync elsewhere found is on the page as soon as '
      'the core says that sync ended', (tester) async {
    final bridge = await _onWalletPage(tester);
    final networkCalls = bridge.syncWalletCalls + bridge.syncAllCalls;

    // The background check syncs the wallet in the core, which writes
    // the payment to the vault; the screens hear only the core's word.
    bridge.syncChangesController.add(_told(const CoreSyncRunning()));
    await tester.pump();
    _paid(bridge);
    bridge.syncChangesController.add(_told(const CoreSyncIdle()));
    await tester.pumpAndSettle();

    expect(find.byIcon(LucideIcons.clock), findsWidgets);
    expect(bridge.syncWalletCalls + bridge.syncAllCalls, networkCalls);
  });

  testWidgets('a failed sync elsewhere reads the wallet again too', (
    tester,
  ) async {
    // A sync cut short may still have written part of what it found.
    final bridge = await _onWalletPage(tester);
    bridge.syncChangesController.add(_told(const CoreSyncRunning()));
    await tester.pump();
    _paid(bridge);
    bridge.syncChangesController.add(
      _told(const CoreSyncFailed(message: 'connection reset', at: 1755000000)),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(LucideIcons.clock), findsWidgets);
  });

  testWidgets('back from a trip away, the page is read again from the '
      'vault, without the network', (tester) async {
    // The core's word went unheard: the sync ended while nobody here
    // was listening to it.
    final bridge = await _onWalletPage(tester);
    final networkCalls = bridge.syncWalletCalls + bridge.syncAllCalls;
    final binding = tester.binding;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    _paid(bridge);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(find.byIcon(LucideIcons.clock), findsWidgets);
    expect(bridge.syncWalletCalls + bridge.syncAllCalls, networkCalls);
  });

  testWidgets('a live sync that ends as the app comes back is on the page', (
    tester,
  ) async {
    // The return reads the vault before the sync has written to it: the
    // core's word, heard after, reads it again.
    final bridge = await _onWalletPage(tester);
    final binding = tester.binding;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    bridge.syncChangesController.add(_told(const CoreSyncRunning()));
    await tester.pump();
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump();
    expect(find.byIcon(LucideIcons.clock), findsNothing);

    _paid(bridge);
    bridge.syncChangesController.add(_told(const CoreSyncIdle()));
    await tester.pump();
    bridge.liveController.add(
      LiveWalletSynced(
        SyncReport(
          walletId: 'w1',
          newTxCount: 1,
          balance: makeBalance(60000),
          tipHeight: 100,
          tookMs: 1,
          backend: 'electrum.example.org',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(LucideIcons.clock), findsWidgets);
  });

  testWidgets('the app passing through inactive alone reads nothing again', (
    tester,
  ) async {
    // The notification shade, a call, a permission dialog: the app never
    // left the screen, and a sync elsewhere would have been heard.
    final bridge = await _onWalletPage(tester);
    final reads = bridge.snapshotCalls;
    final binding = tester.binding;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(bridge.snapshotCalls, reads);
  });
}
