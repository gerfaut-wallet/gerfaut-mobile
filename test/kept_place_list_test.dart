import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerfaut/app.dart';
import 'package:gerfaut/screens/wallet_home.dart';
import 'package:gerfaut/screens/wallet_rows.dart';
import 'package:gerfaut/widgets/confirmation_pie.dart';
import 'package:gerfaut/src/models.dart';
import 'package:gerfaut/src/state.dart';
import 'package:gerfaut/theme/tokens.dart';
import 'package:gerfaut/widgets/strip.dart';

import 'fakes.dart';

/// A transaction every five hours, the newest first: a month's band
/// every 150 rows or so.
List<TxSummary> _history(int count) => [
  for (var i = 0; i < count; i++)
    TxSummary(
      txid: '$i'.padLeft(64, 'a'),
      netSats: 1000 + i,
      feeSats: 141,
      status: TxStatus.confirmed(
        height: 900000 - i,
        timestamp: 1900000000 - i * 5 * 3600,
      ),
      confirmations: 10 + i,
    ),
];

List<UtxoInfo> _coins(int count) => [
  for (var i = 0; i < count; i++)
    UtxoInfo(
      txid: 'c' * 64,
      vout: i,
      address: null,
      valueSats: 1000 + i,
      status: const TxStatus.confirmed(height: 200000),
      confirmations: settledConfirmations,
      keychain: null,
      derivationIndex: null,
    ),
];

FakeBridge _bridge({int txs = 400, int coins = 400}) {
  final meta = makeMeta(totalSats: 5000);
  return FakeBridge(
    wallets: [meta],
    snapshots: {
      'w1': makeSnapshot(meta: meta, totalSats: 5000, txs: _history(txs)),
    },
    utxos: {'w1': _coins(coins)},
  );
}

Widget _page(FakeBridge bridge, {double textScale = 1}) => ProviderScope(
  retry: noRetry,
  overrides: [bridgeProvider.overrideWithValue(bridge)],
  child: MaterialApp(
    theme: themeFrom(GerfautTokens.light, Brightness.light),
    builder: (context, child) => MediaQuery.withClampedTextScaling(
      minScaleFactor: textScale,
      maxScaleFactor: textScale,
      child: child!,
    ),
    home: const WalletHomeScreen(walletId: 'w1'),
  ),
);

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(411, 914);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

ScrollPosition _listOf(WidgetTester tester, String tab) => tester
    .state<ScrollableState>(
      find
          .descendant(
            of: find.byKey(PageStorageKey<String>(tab)),
            matching: find.byType(Scrollable),
          )
          .first,
    )
    .position;

/// The transactions on screen, each with where its row stands.
Map<String, double> _rowsOnScreen(WidgetTester tester) => {
  for (final element in find.byType(TxRow).evaluate())
    (element.widget as TxRow).tx.txid: tester
        .getTopLeft(find.byWidget(element.widget))
        .dy,
};

Future<void> _open(WidgetTester tester, String tab) async {
  await tester.tap(find.text(tab).first);
  await tester.pumpAndSettle();
}

/// How many rows are built while [act] runs.
Future<int> _rowsBuilt(Future<void> Function() act) async {
  var rows = 0;
  debugOnRebuildDirtyWidget = (element, _) {
    if (element.widget is TxRow || element.widget is UtxoRow) rows++;
  };
  try {
    await act();
  } finally {
    debugOnRebuildDirtyWidget = null;
  }
  return rows;
}

void main() {
  testWidgets('a tab left far down its list comes back without building the '
      'rows above', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_page(_bridge()));
    await tester.pumpAndSettle();
    _listOf(tester, 'transactions').jumpTo(17000);
    await tester.pumpAndSettle();
    final left = _rowsOnScreen(tester);
    final offset = _listOf(tester, 'transactions').pixels;
    expect(left, isNotEmpty);

    final coins = await _rowsBuilt(() => _open(tester, 'UTXOs'));
    expect(coins, lessThan(60));
    // Nothing of the list stays built behind the other tab.
    expect(find.byType(TxRow, skipOffstage: false), findsNothing);

    final back = await _rowsBuilt(() => _open(tester, 'Transactions'));
    expect(back, lessThan(60));
    expect(_listOf(tester, 'transactions').pixels, offset);
    expect(_rowsOnScreen(tester), left);

    // The same the other way round, in the UTXOs.
    await _open(tester, 'UTXOs');
    _listOf(tester, 'utxos').jumpTo(15000);
    await tester.pumpAndSettle();
    await _open(tester, 'Transactions');
    expect(await _rowsBuilt(() => _open(tester, 'UTXOs')), lessThan(60));
    expect(_listOf(tester, 'utxos').pixels, 15000);
  });

  testWidgets('scrolling one tab leaves the other where it was', (
    tester,
  ) async {
    _phone(tester);
    await tester.pumpWidget(_page(_bridge()));
    await tester.pumpAndSettle();
    _listOf(tester, 'transactions').jumpTo(9000);
    await tester.pumpAndSettle();
    final left = _rowsOnScreen(tester);

    await _open(tester, 'UTXOs');
    await tester.drag(find.byType(TabBarView), const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(_listOf(tester, 'utxos').pixels, greaterThan(0));
    await _open(tester, 'Transactions');
    expect(_listOf(tester, 'transactions').pixels, 9000);
    expect(_rowsOnScreen(tester), left);
  });

  testWidgets('the way back up meets every row and every month', (
    tester,
  ) async {
    _phone(tester);
    await tester.pumpWidget(_page(_bridge()));
    await tester.pumpAndSettle();
    final top = _rowsOnScreen(tester);
    _listOf(tester, 'transactions').jumpTo(12000);
    await tester.pumpAndSettle();
    await _open(tester, 'UTXOs');
    await _open(tester, 'Transactions');

    final seen = <String>{};
    final bands = <String>{};
    void look() {
      seen.addAll(_rowsOnScreen(tester).keys);
      bands.addAll(
        tester.widgetList<ListBand>(find.byType(ListBand)).map((b) => b.label),
      );
    }

    look();
    while (_listOf(tester, 'transactions').pixels > 0) {
      final position = _listOf(tester, 'transactions');
      position.jumpTo((position.pixels - 400).clamp(0, double.infinity));
      await tester.pump();
      look();
    }
    final numbers = seen.map((id) => int.parse(id.replaceAll('a', '')));
    final deepest = numbers.reduce((a, b) => a > b ? a : b);
    expect(deepest, greaterThan(200));
    expect(seen.length, deepest + 1);
    expect(bands, containsAll(['March 2030', 'February 2030']));
    await tester.drag(find.byType(TabBarView), const Offset(0, 900));
    await tester.pumpAndSettle();
    expect(_rowsOnScreen(tester), top);
  });

  testWidgets('a list that shrank meanwhile comes back at its end', (
    tester,
  ) async {
    _phone(tester);
    final bridge = _bridge();
    await tester.pumpWidget(_page(bridge));
    await tester.pumpAndSettle();
    _listOf(tester, 'transactions').jumpTo(17000);
    await tester.pumpAndSettle();
    await _open(tester, 'UTXOs');

    bridge.snapshots['w1'] = makeSnapshot(
      meta: makeMeta(totalSats: 5000),
      totalSats: 5000,
      txs: _history(30),
    );
    ProviderScope.containerOf(tester.element(find.byType(WalletHomeScreen)))
        .invalidate(snapshotProvider('w1'));
    await tester.pumpAndSettle();
    await _open(tester, 'Transactions');
    expect(_rowsOnScreen(tester).keys, contains('29'.padLeft(64, 'a')));
    final position = _listOf(tester, 'transactions');
    expect(position.pixels, position.maxScrollExtent);
  });

  testWidgets('rows that grew with the text size still lead to the top', (
    tester,
  ) async {
    _phone(tester);
    final bridge = _bridge();
    await tester.pumpWidget(_page(bridge));
    await tester.pumpAndSettle();
    _listOf(tester, 'transactions').jumpTo(3000);
    await tester.pumpAndSettle();
    await _open(tester, 'UTXOs');
    await tester.pumpWidget(_page(bridge, textScale: 1.6));
    await tester.pumpAndSettle();
    await _open(tester, 'Transactions');
    expect(_rowsOnScreen(tester), isNotEmpty);

    for (var i = 0; i < 30; i++) {
      await tester.drag(find.byType(TabBarView), const Offset(0, 500));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(_listOf(tester, 'transactions').pixels, 0);
    expect(_rowsOnScreen(tester).keys.first, '0'.padLeft(64, 'a'));
  });
}
