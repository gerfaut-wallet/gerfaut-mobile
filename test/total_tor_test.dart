// The total of every wallet and the Tor pill of the home screen. The
// total is the core's, each coin once; the pill says what the core says
// of the transport, never what the settings ask for.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerfaut/screens/home.dart';
import 'package:gerfaut/screens/settings.dart';
import 'package:gerfaut/src/models.dart';
import 'package:gerfaut/src/state.dart';
import 'package:gerfaut/widgets/amounts.dart';
import 'package:gerfaut/widgets/share_bar.dart';

import 'fakes.dart';
import 'parity_test.dart' show app;

FakeBridge _home(List<WalletMeta> wallets) =>
    FakeBridge(wallets: wallets, settings: kSeenSettings);

const _stamp = SyncStamp(
  at: 1755000000,
  tipHeight: 100,
  backend: 'mempool.space',
);

/// The row of the total, and what it says.
final _total = find.byKey(const ValueKey('all-wallets'));
Finder _inTotal(Finder finder) => find.descendant(of: _total, matching: finder);

void main() {
  group('the total of every wallet', () {
    testWidgets('is not there without a wallet', (tester) async {
      final bridge = _home([]);
      await tester.pumpWidget(app(bridge));
      await tester.pumpAndSettle();

      expect(find.text('No wallets yet'), findsOneWidget);
      expect(_total, findsNothing);
      expect(find.text('ALL WALLETS'), findsNothing);
    });

    testWidgets('with one wallet, is its figure', (tester) async {
      final bridge = _home([makeMeta(totalSats: 50000000, lastSync: _stamp)]);
      await tester.pumpWidget(app(bridge));
      await tester.pumpAndSettle();

      expect(_inTotal(find.text('ALL WALLETS')), findsOneWidget);
      expect(
        _inTotal(find.textContaining('0.50000000', findRichText: true)),
        findsOneWidget,
      );
      expect(_inTotal(find.textContaining('not synced')), findsNothing);
    });

    testWidgets('with several, is the core\'s count, each coin once', (
      tester,
    ) async {
      // The third wallet watches an address of the first: its coin is
      // the first one's, and the core counts it once.
      final bridge =
          _home([
              makeMeta(
                id: 'w1',
                name: 'Savings',
                totalSats: 50000000,
                lastSync: _stamp,
              ),
              makeMeta(
                id: 'w2',
                name: 'Spare',
                totalSats: 30000000,
                lastSync: _stamp,
              ),
              makeMeta(
                id: 'w3',
                name: 'Watched',
                totalSats: 50000000,
                lastSync: _stamp,
              ),
            ])
            ..total = const TotalBalance(
              network: Network.mainnet,
              totalSats: 80000000,
              wallets: 3,
              unsynced: 0,
            );
      await tester.pumpWidget(app(bridge));
      await tester.pumpAndSettle();

      expect(
        _inTotal(find.textContaining('0.80000000', findRichText: true)),
        findsOneWidget,
      );
      expect(
        _inTotal(find.textContaining('1.30000000', findRichText: true)),
        findsNothing,
      );
    });

    testWidgets('is spread on a bar, in the order of the rows', (tester) async {
      final bridge = _home([
        makeMeta(id: 'w1', name: 'A', totalSats: 5000, lastSync: _stamp),
        makeMeta(id: 'w2', name: 'B', totalSats: 7000, lastSync: _stamp),
      ]);
      await tester.pumpWidget(app(bridge));
      await tester.pumpAndSettle();

      final bar = _inTotal(find.byType(ShareBar));
      expect(
        [for (final share in tester.widget<ShareBar>(bar).shares) share.sats],
        [5000, 7000],
      );
      // Hidden with the figure, and nothing under it moves.
      final before = tester.getRect(bar);
      ProviderScope.containerOf(tester.element(bar))
          .read(maskedProvider.notifier)
          .toggle();
      await tester.pumpAndSettle();
      expect(tester.widget<ShareBar>(bar).shares, isEmpty);
      expect(
        find.descendant(of: bar, matching: find.byType(Text)),
        findsNothing,
      );
      expect(tester.getRect(bar), before);
    });

    testWidgets('has no bar with one wallet, a blank one with nothing known', (
      tester,
    ) async {
      final one = _home([makeMeta(totalSats: 5000, lastSync: _stamp)]);
      await tester.pumpWidget(app(one));
      await tester.pumpAndSettle();
      expect(find.byType(ShareBar), findsNothing);

      await tester.pumpWidget(const SizedBox());
      final none = _home([makeMeta(id: 'w1'), makeMeta(id: 'w2', name: 'B')]);
      await tester.pumpWidget(app(none));
      await tester.pumpAndSettle();
      expect(tester.widget<ShareBar>(find.byType(ShareBar)).shares, isEmpty);
    });

    testWidgets('has a blank bar when two wallets share a coin', (
      tester,
    ) async {
      // The total counts the coin once: parts that add up to more than it
      // would draw a sum nobody holds.
      final bridge =
          _home([
              makeMeta(id: 'w1', totalSats: 5000, lastSync: _stamp),
              makeMeta(id: 'w2', name: 'B', totalSats: 2000, lastSync: _stamp),
            ])
            ..total = const TotalBalance(
              network: Network.mainnet,
              totalSats: 5000,
              wallets: 2,
              unsynced: 0,
            );
      await tester.pumpWidget(app(bridge));
      await tester.pumpAndSettle();
      expect(tester.widget<ShareBar>(find.byType(ShareBar)).shares, isEmpty);
    });

    testWidgets('says how many wallets it does not count yet', (tester) async {
      final bridge = _home([
        makeMeta(id: 'w1', name: 'Savings', totalSats: 5000, lastSync: _stamp),
        makeMeta(id: 'w2', name: 'New'),
      ]);
      await tester.pumpWidget(app(bridge));
      await tester.pumpAndSettle();

      expect(
        _inTotal(find.textContaining('0.00005000', findRichText: true)),
        findsOneWidget,
      );
      expect(_inTotal(find.text('1 wallet not synced yet')), findsOneWidget);
    });

    testWidgets('is a dash while no wallet has synced', (tester) async {
      final semantics = tester.ensureSemantics();
      final bridge = _home([makeMeta(id: 'w1'), makeMeta(id: 'w2', name: 'B')]);
      await tester.pumpWidget(app(bridge));
      await tester.pumpAndSettle();

      // The zero of the vault is no answer.
      expect(_inTotal(find.text('—')), findsOneWidget);
      expect(
        _inTotal(find.textContaining('0.00000000', findRichText: true)),
        findsNothing,
      );
      expect(
        tester.getSemantics(_inTotal(find.byType(MergeSemantics))).label,
        allOf(contains('All wallets'), contains('Not synced yet')),
      );
      semantics.dispose();
    });

    testWidgets('never shows another network\'s figure', (tester) async {
      // What a switch leaves in hand while this network's total is read.
      final bridge = _home([makeMeta(totalSats: 5000, lastSync: _stamp)])
        ..total = const TotalBalance(
          network: Network.testnet4,
          totalSats: 100000000,
          wallets: 1,
          unsynced: 0,
        );
      await tester.pumpWidget(app(bridge));
      await tester.pumpAndSettle();

      expect(
        _inTotal(find.textContaining('1.00000000', findRichText: true)),
        findsNothing,
      );
      expect(_inTotal(find.text('—')), findsOneWidget);
    });

    testWidgets('is hidden with the balances', (tester) async {
      final bridge = _home([makeMeta(totalSats: 123456, lastSync: _stamp)]);
      await tester.pumpWidget(app(bridge));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(Scaffold).first),
      );

      container.read(maskedProvider.notifier).toggle();
      await tester.pump();
      expect(_inTotal(findMasked()), findsOneWidget);
      expect(
        _inTotal(find.textContaining('0.00123456', findRichText: true)),
        findsNothing,
      );

      // A dash is hidden too: masked says nothing of what is known.
      bridge.wallets = [makeMeta()];
      container.invalidate(walletsProvider);
      await tester.pumpAndSettle();
      expect(_inTotal(findMasked()), findsOneWidget);
      expect(_inTotal(find.text('—')), findsNothing);
    });
  });

  group('what is pending under the total', () {
    FakeBridge pending({required int incoming, required int outgoing}) =>
        _home([
            makeMeta(id: 'w1', totalSats: 50000000, lastSync: _stamp),
            makeMeta(
              id: 'w2',
              name: 'Vault',
              totalSats: 30000000,
              lastSync: _stamp,
            ),
          ])
          ..total = TotalBalance(
            network: Network.mainnet,
            totalSats: 80000000,
            wallets: 2,
            unsynced: 0,
            pending: PendingTotal(
              incomingSats: incoming,
              outgoingSats: outgoing,
            ),
          );
    List<int> shown(WidgetTester tester) => [
      for (final line in tester.widgetList<PendingAmount>(
        _inTotal(find.byType(PendingAmount)),
      ))
        line.sats,
    ];

    testWidgets('is not there once everything is settled', (tester) async {
      final bridge = _home([makeMeta(totalSats: 5000, lastSync: _stamp)]);
      await tester.pumpWidget(app(bridge));
      await tester.pumpAndSettle();
      expect(shown(tester), isEmpty);
      expect(_inTotal(find.text('pending')), findsNothing);
    });

    for (final (name, incoming, outgoing, lines) in [
      ('coming in', 250000, 0, [250000]),
      ('going out', 0, 41150, [-41150]),
      ('both, a line each', 250000, 41150, [250000, -41150]),
      ('that moves nothing', 0, 0, [0]),
    ]) {
      testWidgets('is said, $name, the total unchanged', (tester) async {
        final bridge = pending(incoming: incoming, outgoing: outgoing);
        await tester.pumpWidget(app(bridge));
        await tester.pumpAndSettle();
        expect(shown(tester), lines);
        expect(
          _inTotal(find.textContaining('0.80000000', findRichText: true)),
          findsOneWidget,
        );
      });
    }

    testWidgets('says neither how much nor which way once hidden', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final bridge = pending(incoming: 250000, outgoing: 41150);
      await tester.pumpWidget(app(bridge));
      await tester.pumpAndSettle();
      expect(find.text('+0.00250000 BTC'), findsOneWidget);
      expect(find.text('-0.00041150 BTC'), findsOneWidget);
      final total = _inTotal(find.byType(MergeSemantics));
      expect(
        tester.getSemantics(total).label,
        allOf(
          contains('+0.00250000 BTC pending'),
          contains('-0.00041150 BTC pending'),
        ),
      );
      final row = tester.getRect(find.byType(WalletRow).first);

      await tester.tap(find.byTooltip('Hide balances'));
      await tester.pumpAndSettle();
      // One line, whatever stood there, and nothing under it moved.
      expect(_inTotal(find.text('pending')).hitTestable(), findsOneWidget);
      expect(
        'pending'.allMatches(tester.getSemantics(total).label),
        hasLength(1),
      );
      expect(tester.getSemantics(total).label, isNot(matches(r'\d')));
      expect(tester.getRect(find.byType(WalletRow).first), row);
      semantics.dispose();
    });
  });

  group('the eye beside the total', () {
    testWidgets('hides every amount and shows them again, in one tap', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final bridge = _home([
        makeMeta(id: 'w1', totalSats: 123456, lastSync: _stamp),
        makeMeta(id: 'w2', name: 'Vault', totalSats: 7000, lastSync: _stamp),
      ]);
      await tester.pumpWidget(app(bridge));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(Scaffold).first),
      );
      final digits = find.textContaining(
        RegExp(r'\d\.\d{8}'),
        findRichText: true,
      );
      // The total, and the balance of each row.
      expect(digits, findsNWidgets(3));

      final eye = find.byTooltip('Hide balances');
      final place = tester.getRect(eye);
      expect(tester.getSize(eye), const Size.square(48));
      expect(
        tester.getSemantics(eye),
        isSemantics(tooltip: 'Hide balances', isButton: true),
      );

      await tester.tap(eye);
      await tester.pumpAndSettle();
      expect(container.read(maskedProvider), isTrue);
      expect(bridge.preferences.masked, isTrue);
      expect(digits, findsNothing);
      expect(findMasked(), findsNWidgets(3));

      // The same place under the finger, and the way back.
      expect(tester.getRect(find.byTooltip('Show balances')), place);
      await tester.tap(find.byTooltip('Show balances'));
      await tester.pumpAndSettle();
      expect(container.read(maskedProvider), isFalse);
      expect(digits, findsNWidgets(3));
      semantics.dispose();
    });

    testWidgets('fits a small screen at twice the text size', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final bridge =
          _home([
              makeMeta(id: 'w1', totalSats: 1000000000, lastSync: _stamp),
              makeMeta(
                id: 'w2',
                name: 'A vault with a long name',
                totalSats: 234567890,
                lastSync: _stamp,
              ),
            ])
            ..total = const TotalBalance(
              network: Network.mainnet,
              totalSats: 1234567890,
              wallets: 2,
              unsynced: 0,
              pending: PendingTotal(incomingSats: 5000000, outgoingSats: 41150),
            );
      await tester.pumpWidget(app(bridge));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final figure = tester.getRect(
        _inTotal(find.textContaining('12.34567890', findRichText: true)),
      );
      final eye = tester.getRect(find.byTooltip('Hide balances'));
      expect(figure.right, lessThanOrEqualTo(eye.left));
      expect(eye.right, lessThanOrEqualTo(320));
    });
  });

  group('the Tor pill', () {
    const cases = <(TorActivity, String, String)>[
      (TorOff(), 'Tor off', 'reached directly, without Tor'),
      (TorStandby(), 'Tor not started', 'starts with the next sync'),
      (TorConnecting(40), 'Tor 40%', 'Connecting to Tor, 40 percent'),
      (TorConnecting(null), 'Tor…', 'Connecting to Tor.'),
      (TorOn(TorVia.embedded), 'Tor on', 'through the built-in Tor'),
      (TorOn(TorVia.system), 'Tor on', 'through the Tor app on this phone'),
      (
        TorFailed('the Tor proxy at 127.0.0.1:9050 refused the connection'),
        'Tor failed',
        '127.0.0.1:9050',
      ),
    ];

    for (final (activity, label, spoken) in cases) {
      testWidgets('says "$label" for ${activity.runtimeType}', (tester) async {
        final semantics = tester.ensureSemantics();
        final bridge = _home([])..torActivityAnswer = activity;
        await tester.pumpWidget(app(bridge));
        await tester.pumpAndSettle();

        expect(find.text(label), findsOneWidget);
        final node = tester.getSemantics(
          find.byKey(ValueKey('tor-${activity.runtimeType}')),
        );
        expect(node.label, contains(spoken));
        expect(node.flagsCollection.isButton, isTrue);
        semantics.dispose();
      });
    }

    testWidgets('follows the transport as it moves', (tester) async {
      final bridge = _home([])..torActivityAnswer = const TorStandby();
      await tester.pumpWidget(app(bridge));
      await tester.pumpAndSettle();
      expect(find.text('Tor not started'), findsOneWidget);

      bridge.torActivityAnswer = const TorConnecting(10);
      await tester.pump(torActivityEvery.otherwise);
      await tester.pumpAndSettle();
      expect(find.text('Tor 10%'), findsOneWidget);

      // Read again within the second while it connects.
      bridge.torActivityAnswer = const TorOn(TorVia.embedded);
      await tester.pump(torActivityEvery.connecting);
      await tester.pumpAndSettle();
      expect(find.text('Tor on'), findsOneWidget);
      expect(find.text('Tor 10%'), findsNothing);

      bridge.torActivityAnswer = const TorFailed('Tor stopped');
      await tester.pump(torActivityEvery.otherwise);
      await tester.pumpAndSettle();
      expect(find.text('Tor failed'), findsOneWidget);
    });

    testWidgets('is read on its clock on screen, and never behind it', (
      tester,
    ) async {
      final bridge = _home([])..torActivityAnswer = const TorConnecting(10);
      await tester.pumpWidget(app(bridge));
      await tester.pumpAndSettle();
      bridge.torActivityCalls = 0;
      for (var i = 0; i < 5; i++) {
        await tester.pump(torActivityEvery.connecting);
      }
      expect(bridge.torActivityCalls, 5);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pumpAndSettle();
      bridge.torActivityCalls = 0;
      for (var i = 0; i < 120; i++) {
        await tester.pump(const Duration(seconds: 30));
      }
      expect(bridge.torActivityCalls, 0);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(bridge.torActivityCalls, 1);
      await tester.pump(torActivityEvery.connecting);
      expect(bridge.torActivityCalls, 2);
    });

    testWidgets('says where Tor stands as soon as the app is back', (
      tester,
    ) async {
      final bridge = _home([])..torActivityAnswer = const TorOn(TorVia.system);
      await tester.pumpWidget(app(bridge));
      await tester.pumpAndSettle();
      expect(find.text('Tor on'), findsOneWidget);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pumpAndSettle();
      bridge.torActivityAnswer = const TorFailed('Tor stopped');
      await tester.pump(const Duration(hours: 1));

      // No clock moves here: the return alone asks.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump();
      expect(find.text('Tor failed'), findsOneWidget);
      expect(find.text('Tor on'), findsNothing);
      await tester.pumpAndSettle();
    });

    testWidgets('follows a setting written behind the screen', (tester) async {
      final bridge = _home([])..torActivityAnswer = const TorOn(TorVia.system);
      await tester.pumpWidget(app(bridge));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(HomeScreen)),
      );

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pumpAndSettle();
      // A save still on its way as the app left the screen.
      bridge
        ..torActivityAnswer = const TorOff()
        ..settings = const Settings(
          activeNetwork: Network.testnet4,
          backends: {},
          appPrefs: {'onboarding.seen': '1'},
          preferences: kPreferences,
        );
      container.invalidate(settingsProvider);
      await tester.pumpAndSettle();

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Tor off'), findsOneWidget);
      expect(find.text('Tor on'), findsNothing);
    });

    testWidgets('speaks the reason of a failure as a sentence of its own', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final bridge = _home([])
        ..torActivityAnswer = const TorFailed(
          'no Tor proxy answers at 127.0.0.1:9050',
        );
      await tester.pumpWidget(app(bridge));
      await tester.pumpAndSettle();

      final node = tester.getSemantics(
        find.byKey(const ValueKey('tor-TorFailed')),
      );
      // The node also carries the logo beside the pill.
      expect(
        node.label,
        contains('Tor failed. No Tor proxy answers at 127.0.0.1:9050.'),
      );
      semantics.dispose();
    });

    testWidgets('shows nothing before the first answer', (tester) async {
      final bridge = _home([])..torActivityAnswer = const TorOn(TorVia.system);
      await tester.pumpWidget(app(bridge));
      // The vault is open and the bar is drawn; the core has not said
      // yet what carries the connections.
      await tester.pump();
      expect(find.text('Tor on'), findsNothing);
      expect(find.text('Tor off'), findsNothing);
      await tester.pumpAndSettle();
      expect(find.text('Tor on'), findsOneWidget);
    });

    testWidgets('opens the network settings', (tester) async {
      final bridge = _home([])..torActivityAnswer = const TorOff();
      await tester.pumpWidget(app(bridge));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Tor off'));
      await tester.pumpAndSettle();
      final settings = tester.widget<SettingsScreen>(
        find.byType(SettingsScreen),
      );
      expect(settings.section, SettingsSection.network);
    });

    testWidgets('takes a full touch target', (tester) async {
      final bridge = _home([])..torActivityAnswer = const TorOff();
      await tester.pumpWidget(app(bridge));
      await tester.pumpAndSettle();
      final size = tester.getSize(find.byKey(const ValueKey('tor-TorOff')));
      expect(size.height, greaterThanOrEqualTo(48));
      expect(size.width, greaterThanOrEqualTo(48));
    });
  });
}
