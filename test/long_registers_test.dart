import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerfaut/screens/tx_detail.dart';
import 'package:gerfaut/src/models.dart';
import 'package:gerfaut/widgets/address_chip.dart';
import 'package:gerfaut/widgets/fitted_text.dart';
import 'package:gerfaut/widgets/io_row.dart';

import 'broadcast_test.dart' show broadcastApp, preview;
import 'fakes.dart';
import 'parity_test.dart' show app;
import 'receive_test.dart' show receiveApp, syncedMeta;
import 'tx_detail_test.dart' show rolesDetail;

String _address(String kind, int index) =>
    'bc1q$kind${'$index'.padLeft(6, '0')}${'x' * 28}';

Widget _detail(FakeBridge bridge) => app(
  bridge,
  home: TxDetailScreen(
    walletId: 'w1',
    txid: 'f' * 64,
    network: Network.mainnet,
  ),
);

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(411, 914);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// How many [T] are built while [act] runs.
Future<int> _built<T extends Widget>(Future<void> Function() act) async {
  var count = 0;
  debugOnRebuildDirtyWidget = (element, _) {
    if (element.widget is T) count++;
  };
  try {
    await act();
  } finally {
    debugOnRebuildDirtyWidget = null;
  }
  return count;
}

ScrollPosition _pageOf(WidgetTester tester) =>
    tester.state<ScrollableState>(find.byType(Scrollable).first).position;

/// Every address shown between here and the foot of the page.
Future<Set<String>> _readDown(WidgetTester tester) async {
  final seen = <String>{};
  void look() {
    for (final widget in tester.allWidgets) {
      if (widget is AddressChip) seen.add(widget.value);
      if (widget is GroupedAddress) seen.add(widget.address);
    }
  }

  look();
  while (_pageOf(tester).extentAfter > 0) {
    final page = _pageOf(tester);
    // Less than what is on screen: no row goes by unread.
    final next = page.pixels + page.viewportDimension * 0.8;
    page.jumpTo(next.clamp(0, page.maxScrollExtent).toDouble());
    await tester.pump();
    look();
  }
  return seen;
}

void main() {
  group('a transaction with a thousand inputs', () {
    FakeBridge bridge() => FakeBridge(
      wallets: [makeMeta()],
      txDetails: {
        'w1:${'f' * 64}': rolesDetail(
          inputs: [
            for (var i = 0; i < 1000; i++)
              TxIo(address: _address('in', i), valueSats: 1000, isMine: true),
          ],
          outputs: [
            for (var i = 0; i < 1000; i++)
              TxIo(address: _address('out', i), valueSats: 900, isMine: false),
          ],
        ),
      },
    );

    testWidgets('builds the rows on screen alone', (tester) async {
      _phone(tester);
      final rows = await _built<IoRow>(() async {
        await tester.pumpWidget(_detail(bridge()));
        await tester.pumpAndSettle();
      });
      expect(rows, lessThan(40));
    });

    testWidgets('reads down to its last output and to the facts under it', (
      tester,
    ) async {
      _phone(tester);
      await tester.pumpWidget(_detail(bridge()));
      await tester.pumpAndSettle();
      final seen = await _readDown(tester);
      for (var i = 0; i < 1000; i++) {
        expect(seen, contains(_address('in', i)));
        expect(seen, contains(_address('out', i)));
      }
      expect(find.text('TECHNICAL'), findsOneWidget);
      expect(find.text('RAW TRANSACTION'), findsOneWidget);
    });
  });

  group('the preview of a transaction with a thousand inputs', () {
    FakeBridge bridge() => FakeBridge()
      ..onPreview = (_, _) => makePreview(
        inputs: [
          for (var i = 0; i < 1000; i++)
            TxInputPreview(
              txid: 'a' * 64,
              vout: i,
              valueSats: 1000,
              address: _address('in', i),
              signed: true,
            ),
        ],
        outputs: [
          for (var i = 0; i < 1000; i++)
            TxOutputPreview(
              index: i,
              valueSats: 900,
              address: _address('out', i),
            ),
        ],
      );

    testWidgets('builds the rows on screen alone', (tester) async {
      _phone(tester);
      await tester.pumpWidget(broadcastApp(bridge()));
      await tester.pumpAndSettle();
      final rows = await _built<IoRow>(() => preview(tester));
      expect(rows, lessThan(40));
    });

    testWidgets('reads down to its last output and to the facts under it', (
      tester,
    ) async {
      _phone(tester);
      await tester.pumpWidget(broadcastApp(bridge()));
      await tester.pumpAndSettle();
      await preview(tester);
      final seen = await _readDown(tester);
      for (var i = 0; i < 1000; i++) {
        expect(seen, contains(_address('in', i)));
        expect(seen, contains(_address('out', i)));
      }
      expect(find.text('TECHNICAL'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Broadcast'), findsOneWidget);
    });
  });

  group('two hundred addresses', () {
    AddressRow row(String kind, int i) => AddressRow(
      index: i,
      address: _address(kind, i),
      used: i.isEven,
      balanceSats: 0,
    );
    FakeBridge bridge() {
      final meta = syncedMeta();
      return FakeBridge(
        wallets: [meta],
        snapshots: {'w1': makeSnapshot(meta: meta, totalSats: 0)},
        addressLists: {
          'w1': AddressList(
            external: [for (var i = 0; i < 200; i++) row('ext', i)],
            internal: [for (var i = 0; i < 200; i++) row('int', i)],
          ),
        },
      );
    }

    Future<void> unfold(WidgetTester tester) async {
      await tester.pumpWidget(receiveApp(bridge()));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.text('Show all 200', skipOffstage: false).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Show all 200').first);
      await tester.pumpAndSettle();
    }

    testWidgets('unfold without building them all', (tester) async {
      _phone(tester);
      final chips = await _built<AddressChip>(() => unfold(tester));
      expect(chips, lessThan(80));
    });

    testWidgets('fold back from the last one, the page still in its bounds', (
      tester,
    ) async {
      _phone(tester);
      await unfold(tester);
      await tester.scrollUntilVisible(
        find.text('Show less'),
        600,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 100,
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<AddressChip>(find.byType(AddressChip))
            .map((chip) => chip.value),
        contains(_address('ext', 199)),
      );
      await tester.tap(find.text('Show less'));
      await tester.pumpAndSettle();
      expect(find.text('Show less'), findsNothing);
      final page = _pageOf(tester);
      expect(page.pixels, inInclusiveRange(0, page.maxScrollExtent));
      expect(find.text('CHANGE'), findsOneWidget);
    });

    testWidgets('a card left unfolded above is still so on the way back', (
      tester,
    ) async {
      _phone(tester);
      await unfold(tester);
      _pageOf(tester).jumpTo(_pageOf(tester).maxScrollExtent);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Show less'),
        -400,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Show less'), findsOneWidget);
    });

    testWidgets('are read one by one, under a head read in one go', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      _phone(tester);
      await unfold(tester);
      expect(
        find.semantics.byLabel(RegExp(r'^EXTERNAL\n200\nReceive addresses')),
        findsOne,
      );
      expect(
        find.semantics.byLabel(RegExp(r'^12\nCopy bc1qext000012')),
        findsOne,
      );
      semantics.dispose();
    });
  });
}
