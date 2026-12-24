import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerfaut/app.dart';
import 'package:gerfaut/screens/wallet_home.dart';
import 'package:gerfaut/screens/wallet_rows.dart';
import 'package:gerfaut/src/format.dart';
import 'package:gerfaut/src/models.dart';
import 'package:gerfaut/src/state.dart';
import 'package:gerfaut/theme/tokens.dart';
import 'package:gerfaut/widgets/graduation.dart';
import 'package:gerfaut/widgets/status_pill.dart';
import 'package:gerfaut/widgets/strip.dart';

import 'core_policies.dart';
import 'fakes.dart';
import 'menu.dart';

const _txid =
    'a1b2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718293a4b5c6d7e8f90';
const _address = 'tb1q6rz28mcfaxtmd6v789l9rrlrusdprr9pqcpvkl';

/// A wallet with a settled receipt, a pending spend, and two coins: one
/// settled at an address, one pending with none. The amounts are as wide
/// as the chain allows, so a row that cannot hold them shows it.
FakeBridge _bridge({int receipt = 123456, int coin = 654321}) {
  final meta = makeMeta(totalSats: 150000);
  return FakeBridge(
    wallets: [meta],
    snapshots: {
      'w1': makeSnapshot(
        meta: meta,
        totalSats: 150000,
        txs: [
          TxSummary(
            txid: _txid,
            netSats: receipt,
            feeSats: 141,
            status: const TxStatus.confirmed(
              height: 199990,
              timestamp: 1755000000,
            ),
            confirmations: 10,
          ),
          TxSummary(
            txid: 'b' * 64,
            netSats: -receipt,
            feeSats: 141,
            status: const TxStatus.pending(),
            confirmations: 0,
          ),
        ],
      ),
    },
    utxos: {
      'w1': [
        UtxoInfo(
          txid: _txid,
          vout: 1,
          address: _address,
          valueSats: coin,
          status: const TxStatus.confirmed(height: 199990),
          confirmations: 10,
          keychain: 'external',
          derivationIndex: 0,
        ),
        UtxoInfo(
          txid: 'b' * 64,
          vout: 0,
          address: null,
          valueSats: coin,
          status: const TxStatus.pending(),
          confirmations: 0,
          keychain: null,
          derivationIndex: null,
        ),
      ],
    },
  );
}

Future<void> _pump(
  WidgetTester tester,
  FakeBridge bridge, {
  Brightness brightness = Brightness.light,
  double textScale = 1,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      retry: noRetry,
      overrides: [bridgeProvider.overrideWithValue(bridge)],
      child: MaterialApp(
        theme: themeFrom(
          brightness == Brightness.light
              ? GerfautTokens.light
              : GerfautTokens.dark,
          brightness,
        ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const WalletHomeScreen(walletId: 'w1'),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openTab(WidgetTester tester, String tab) async {
  await tester.tap(find.text(tab));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a coin opens in a sheet: its outpoint in full, and a chip '
      'that copies its address whole', (tester) async {
    final semantics = tester.ensureSemantics();
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await _pump(tester, _bridge());
    await _openTab(tester, 'UTXOs');

    await tester.tap(find.byType(UtxoRow).first);
    await tester.pumpAndSettle();

    expect(find.byType(UtxoSheet), findsOneWidget);
    expect(find.text('$_txid:1'), findsOneWidget);
    expect(find.text(_address), findsOneWidget);
    expect(
      tester.getSemantics(find.text('Unspent output')),
      matchesSemantics(label: 'Unspent output', isHeader: true),
    );
    // Heard by the chip alone: the outpoint shortened, the address whole.
    expect(
      find.bySemanticsLabel(RegExp(r'^Copy outpoint a1b2c3d4, output 1')),
      findsOneWidget,
    );
    final copyAddress = find.bySemanticsLabel(
      RegExp('^Copy address $_address'),
    );
    expect(copyAddress, findsOneWidget);

    await tester.tap(copyAddress);
    await tester.pump();
    expect(copied, _address);
    await tester.pump(const Duration(seconds: 2));
    semantics.dispose();
  });

  testWidgets('an open sheet follows a sync: updated while the coin is '
      'unspent, closed once it is spent', (tester) async {
    final bridge = _bridge();
    await _pump(tester, bridge);
    await _openTab(tester, 'UTXOs');
    await tester.tap(find.byType(UtxoRow).last);
    await tester.pumpAndSettle();
    expect(find.text('In mempool'), findsOneWidget);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(WalletHomeScreen)),
    );
    final pending = bridge.utxoMap['w1']!.last;
    bridge.utxoMap['w1'] = [
      bridge.utxoMap['w1']!.first,
      UtxoInfo(
        txid: pending.txid,
        vout: pending.vout,
        address: pending.address,
        valueSats: pending.valueSats,
        status: const TxStatus.confirmed(height: 200000),
        confirmations: 7,
        keychain: pending.keychain,
        derivationIndex: pending.derivationIndex,
      ),
    ];
    container.invalidate(utxosProvider('w1'));
    await tester.pumpAndSettle();
    expect(find.byType(UtxoSheet), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(UtxoSheet),
        matching: find.text('7 blocks'),
      ),
      findsOneWidget,
    );

    bridge.utxoMap['w1'] = [bridge.utxoMap['w1']!.first];
    container.invalidate(utxosProvider('w1'));
    await tester.pumpAndSettle();
    expect(find.byType(UtxoSheet), findsNothing);
  });

  testWidgets('a row says the fiat value it shows', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, _bridge());
    final container = ProviderScope.containerOf(
      tester.element(find.byType(WalletHomeScreen)),
    );
    container.read(fiatEnabledProvider.notifier).set(true);
    await container.read(priceProvider.future);
    await tester.pumpAndSettle();
    // The figure is drawn, then heard right after the amount it values.
    expect(find.textContaining('€'), findsWidgets);
    expect(
      find.bySemanticsLabel(
        RegExp(r'^Received, 0\.00123456 BTC, [^,]*€[^,]*, Confirmed'),
      ),
      findsOneWidget,
    );
    await _openTab(tester, 'UTXOs');
    expect(
      find.bySemanticsLabel(
        RegExp(r'^0\.00654321 BTC, [^,]*€[^,]*, Confirmed'),
      ),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('a coin on a reused address says so, on its row and in its '
      'sheet', (tester) async {
    final semantics = tester.ensureSemantics();
    final bridge = _bridge();
    final coin = bridge.utxoMap['w1']!.first;
    bridge.utxoMap['w1'] = [
      UtxoInfo(
        txid: coin.txid,
        vout: coin.vout,
        address: coin.address,
        valueSats: coin.valueSats,
        status: coin.status,
        confirmations: coin.confirmations,
        keychain: coin.keychain,
        derivationIndex: coin.derivationIndex,
        reused: true,
      ),
      bridge.utxoMap['w1']!.last,
    ];
    await _pump(tester, bridge);
    await _openTab(tester, 'UTXOs');
    expect(find.byType(ReusedMark), findsOneWidget);
    // The row is read as one sentence: the mark is a part of it.
    expect(find.bySemanticsLabel(RegExp('reused address')), findsOneWidget);

    await tester.tap(find.byType(UtxoRow).first);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(UtxoSheet),
        matching: find.byType(ReusedMark),
      ),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('a coin with no address says so in its sheet', (tester) async {
    await _pump(tester, _bridge());
    await _openTab(tester, 'UTXOs');

    await tester.tap(find.byType(UtxoRow).last);
    await tester.pumpAndSettle();

    expect(find.text('b' * 64 + ':0'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(UtxoSheet),
        matching: find.text('No address'),
      ),
      findsOneWidget,
    );
    expect(find.text('In mempool'), findsOneWidget);
  });

  testWidgets('a pending transaction is no taller than a settled one', (
    tester,
  ) async {
    await _pump(tester, _bridge());
    await _openTab(tester, 'Transactions');
    final rows = find.byType(TxRow);
    expect(rows, findsNWidgets(2));
    for (final row in rows.evaluate()) {
      expect(row.size!.height, GerfautTouch.target);
    }
  });

  testWidgets('a settled transaction keeps its word for a screen reader', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, _bridge());

    // The check is quiet on screen; the word is still said, with the
    // direction the arrow draws and the date.
    expect(
      find.bySemanticsLabel(
        'Received, 0.00123456 BTC, Confirmed, ${formatTimestamp(1755000000)}',
      ),
      findsOneWidget,
    );
    // Until it is mined, the start of its txid tells it from another.
    expect(
      find.bySemanticsLabel(
        RegExp(r'^Sent, -0\.00123456 BTC, Pending, starting [0-9a-f]{8}$'),
      ),
      findsOneWidget,
    );
    semantics.dispose();
  });

  // Privacy: with balances hidden, no row lets a figure through, on
  // either tab, nor the dots read one by one.
  for (final tab in ['Transactions', 'UTXOs']) {
    testWidgets('$tab: a hidden amount is never read out', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester, _bridge());
      await pickFromMenu(tester, 'Hide balances');
      await _openTab(tester, tab);

      final figures = RegExp(
        r'0\.00123456|0\.00654321|123[ ,]?456|654[ ,]?321',
      );
      expect(find.bySemanticsLabel(figures), findsNothing);
      expect(find.bySemanticsLabel(RegExp('•')), findsNothing);
      expect(
        find.bySemanticsLabel(RegExp(maskedSpoken)),
        findsAtLeastNWidgets(2),
      );
      if (tab == 'UTXOs') {
        await tester.tap(find.byType(UtxoRow).first);
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel(figures), findsNothing);
      }
      semantics.dispose();
    });
  }

  // A narrow phone at a large text size, with amounts as wide as the
  // chain allows: nothing overflows, in either theme, on either tab or
  // in the sheet.
  for (final brightness in Brightness.values) {
    testWidgets('320 dp at 1.3x text, ${brightness.name}: nothing overflows', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320 * 3, 640 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      const widest = 2099999997690000;
      await _pump(
        tester,
        _bridge(receipt: widest, coin: widest),
        brightness: brightness,
        textScale: 1.3,
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(TxRow), findsNWidgets(2));

      await _openTab(tester, 'UTXOs');
      expect(tester.takeException(), isNull);
      expect(find.byType(UtxoRow), findsNWidgets(2));

      await tester.tap(find.byType(UtxoRow).first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(UtxoSheet), findsOneWidget);
    });
  }

  // Beside the date, an amount at this size only fits scaled back down,
  // which is what the reader asked to leave.
  for (final tab in ['Transactions', 'UTXOs']) {
    testWidgets('$tab: at 200% text the amount goes under, at its full size', (
      tester,
    ) async {
      // The test font is as wide as it is tall: the room its figures ask
      // for is that of a phone with the app's own.
      tester.view.physicalSize = const Size(600 * 3, 1200 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await _pump(tester, _bridge(), textScale: 2);
      await _openTab(tester, tab);
      expect(tester.takeException(), isNull);

      final over = tab == 'UTXOs'
          ? find.textContaining('tb1q6')
          : find.textContaining(formatDate(1755000000));
      final amount = find.text(
        tab == 'UTXOs' ? '0.00654321 BTC' : '+0.00123456 BTC',
      );
      expect(
        tester.getTopLeft(amount.first).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(over).dy - 1),
      );
      expect(
        tester.getRect(amount.first).height,
        moreOrLessEquals(tester.getSize(amount.first).height, epsilon: 0.5),
        reason: 'drawn at the size asked for',
      );
    });
  }

  // At this size, a scale of its own line and a date on two pushed the
  // first amount off a small screen.
  testWidgets('at 200% text a month band is a line, and a date under it too', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(500 * 3, 1200 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final bridge = _bridge();
    final shown = bridge.snapshots['w1']!;
    int at(int month) =>
        DateTime(2025, month, 14, 9, 30).millisecondsSinceEpoch ~/ 1000;
    final (newer, older) = (at(12), at(11));
    bridge.snapshots['w1'] = WalletSnapshot(
      meta: shown.meta,
      balance: shown.balance,
      txs: [
        for (final (txid, timestamp) in [('dd', newer), ('ee', older)])
          TxSummary(
            txid: txid * 32,
            netSats: -5000,
            feeSats: 200,
            status: TxStatus.confirmed(height: 80, timestamp: timestamp),
            confirmations: 20,
          ),
      ],
      tipHeight: shown.tipHeight,
      truncated: false,
    );
    await _pump(tester, bridge);
    expect(find.byType(DayScale), findsNWidgets(2));

    await _pump(tester, bridge, textScale: 2);
    expect(find.byType(ListBand), findsNWidgets(2));
    expect(find.byType(DayScale), findsNothing);
    // The band gives the year.
    expect(
      find.text('${formatDayMonth(older)}, ${formatClock(older)}'),
      findsOneWidget,
    );
    expect(find.text(formatDate(older)), findsNothing);
  });

  testWidgets('both tabs grow with the text, to the same size', (tester) async {
    // Two halves of this line would hold the longer label at 1.1 times its
    // size, in the test's wide font.
    tester.view.physicalSize = const Size(500 * 3, 1200 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    double drawn(String label) => tester
        .getRect(
          find.descendant(of: find.byType(TabBar), matching: find.text(label)),
        )
        .height;

    await _pump(tester, _bridge());
    final (transactions, utxos) = (drawn('Transactions'), drawn('UTXOs'));
    expect(utxos, transactions);

    await _pump(tester, _bridge(), textScale: 2);
    expect(tester.takeException(), isNull);
    expect(drawn('Transactions'), greaterThan(1.5 * transactions));
    expect(drawn('UTXOs'), moreOrLessEquals(drawn('Transactions'), epsilon: 1));
    // Nothing of them past either edge.
    final tabs = find.byType(Tab);
    expect(tester.getRect(tabs.first).left, greaterThanOrEqualTo(0));
    expect(tester.getRect(tabs.last).right, lessThanOrEqualTo(500));
    await _openTab(tester, 'UTXOs');
    expect(find.byType(UtxoRow), findsNWidgets(2));
  });

  group('recovery delay', () {
    /// The wallet of [_bridge] under the core's reference policy with
    /// recovery paths, which reads its coin `bbbb…:0` partway through
    /// the nearest lock and knows nothing of its other coin.
    FakeBridge recoveryBridge() {
      final bridge = _bridge();
      bridge.policies['w1'] = PolicySnapshot.fromJson(
        corePolicy(recoveryPathsPolicy),
      );
      return bridge;
    }

    const phrase = 'Recovery in about 2 days 5 hours';

    testWidgets('a coin the recovery path reads says its delay under its '
        'address, and aloud', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester, recoveryBridge());
      await _openTab(tester, 'UTXOs');

      final read = find.byType(UtxoRow).last;
      final unread = find.byType(UtxoRow).first;
      expect(
        find.descendant(of: read, matching: find.text(phrase)),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp('Pending, $phrase, No address')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: unread, matching: find.textContaining('Recovery')),
        findsNothing,
      );
      semantics.dispose();
    });

    testWidgets('a single-key wallet keeps its coin rows to one line', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester, _bridge());
      await _openTab(tester, 'UTXOs');

      for (final word in ['Recovery', 'Spendable']) {
        expect(
          find.descendant(
            of: find.byType(UtxoRow),
            matching: find.textContaining(word),
          ),
          findsNothing,
        );
        expect(find.bySemanticsLabel(RegExp(word)), findsNothing);
      }
      semantics.dispose();
    });

    testWidgets('the sheet gives the same delay under Policy', (tester) async {
      await _pump(tester, recoveryBridge());
      await _openTab(tester, 'UTXOs');
      await tester.tap(find.byType(UtxoRow).last);
      await tester.pumpAndSettle();

      final sheet = find.byType(UtxoSheet);
      expect(
        find.descendant(of: sheet, matching: find.text('Policy')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text(phrase)),
        findsOneWidget,
      );
    });

    testWidgets('320 dp at 1.3x text: the delay wraps rather than overflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320 * 3, 640 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await _pump(tester, recoveryBridge(), textScale: 1.3);
      await _openTab(tester, 'UTXOs');
      expect(tester.takeException(), isNull);
      expect(find.text(phrase), findsOneWidget);

      await tester.ensureVisible(find.byType(UtxoRow).last);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(UtxoRow).last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(UtxoSheet), findsOneWidget);
    });
  });
}
