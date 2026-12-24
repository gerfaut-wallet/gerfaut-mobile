import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerfaut/app.dart';
import 'package:gerfaut/screens/backup_restore.dart';
import 'package:gerfaut/screens/home.dart';
import 'package:gerfaut/screens/settings.dart';
import 'package:gerfaut/screens/calculator.dart';
import 'package:gerfaut/screens/wallet_home.dart';
import 'package:gerfaut/src/bridge.dart';
import 'package:gerfaut/src/models.dart';
import 'package:gerfaut/src/state.dart';
import 'package:gerfaut/src/disguise.dart';
import 'package:gerfaut/src/live.dart';
import 'package:gerfaut/src/notifications.dart';
import 'package:gerfaut/src/vault_key.dart';
import 'package:gerfaut/src/window.dart';
import 'package:gerfaut/theme/tokens.dart';
import 'package:gerfaut/widgets/amounts.dart';
import 'package:gerfaut/widgets/app_bar.dart';
import 'package:flutter/gestures.dart' show kLongPressTimeout, kPressTimeout;
import 'package:gerfaut/widgets/brand.dart';
import 'package:gerfaut/widgets/buttons.dart';
import 'package:gerfaut/widgets/notice.dart';
import 'package:gerfaut/widgets/sync_indicator.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'fakes.dart';
import 'menu.dart';

Widget app(
  FakeBridge bridge, {
  Future<void> Function()? bootstrap,
  Future<void> Function()? startOver,
  FakeDisguise? disguise,
  FakeWindowGuard? guard,
}) {
  return ProviderScope(
    retry: noRetry,
    overrides: [
      bridgeProvider.overrideWithValue(bridge),
      disguiseServiceProvider.overrideWithValue(disguise ?? FakeDisguise()),
      windowGuardProvider.overrideWithValue(guard ?? FakeWindowGuard()),
    ],
    child: GerfautApp(bootstrap: bootstrap, startOver: startOver),
  );
}

/// A vault that has been opened before: the welcome tour is behind it,
/// so the app lands on the wallets like it does every other day.
FakeBridge returning({List<WalletMeta> wallets = const []}) {
  return FakeBridge(
    wallets: wallets,
    settings: const Settings(
      preferences: kPreferences,
      activeNetwork: Network.mainnet,
      backends: {},
      appPrefs: {'onboarding.seen': '1'},
    ),
  );
}

/// What [finder] finds on the wallets' own rows alone: the total above
/// them shows a figure too, and a dash before any sync.
Finder inCards(Finder finder) =>
    find.descendant(of: find.byType(WalletRow), matching: finder);

/// Drags whatever sits at [from] down by [by], after holding it for
/// [hold]: the home cards lift on a long press, the settings handles at
/// once. Three quarters of a row is the usual distance: far enough for
/// the row to take the next one's place, not so far as to overshoot it.
Future<void> dragDown(
  WidgetTester tester,
  Offset from,
  double by, {
  Duration hold = Duration.zero,
}) async {
  final gesture = await tester.startGesture(from);
  await tester.pump(hold);
  await tester.pumpAndSettle();
  await gesture.moveTo(from + const Offset(0, 30));
  await tester.pumpAndSettle();
  await gesture.moveTo(from + Offset(0, by));
  await tester.pumpAndSettle();
  await gesture.up();
  await tester.pumpAndSettle();
}

void main() {
  group('the wallet cards', () {
    testWidgets('wear the icon their owner picked', (tester) async {
      await tester.pumpWidget(
        app(
          returning(
            wallets: [
              makeMeta(id: 'w1', name: 'Cold storage'),
              makeMeta(id: 'w2', name: 'Savings', icon: WalletIcon.piggyBank),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(LucideIcons.wallet), findsOneWidget);
      expect(find.byIcon(LucideIcons.piggyBank), findsOneWidget);
    });

    testWidgets('a held card moves, and the order reaches the vault', (
      tester,
    ) async {
      final bridge = returning(
        wallets: [
          makeMeta(id: 'w1', name: 'Cold storage'),
          makeMeta(id: 'w2', name: 'Spending'),
        ],
      );
      await tester.pumpWidget(app(bridge));
      await tester.pumpAndSettle();

      double top(String name) => tester.getTopLeft(find.text(name)).dy;
      expect(top('Cold storage'), lessThan(top('Spending')));

      // Hold, then drag three quarters of a card down.
      final pitch = top('Spending') - top('Cold storage');
      await dragDown(
        tester,
        tester.getCenter(find.text('Cold storage')),
        pitch * 0.75,
        hold: kLongPressTimeout + kPressTimeout,
      );

      expect(bridge.reorderCalls, [
        ['w2', 'w1'],
      ]);
      expect(top('Spending'), lessThan(top('Cold storage')));

      // A tap still opens a card, and a pull still syncs the list.
      await tester.tap(find.text('Spending'));
      await tester.pumpAndSettle();
      expect(find.byType(WalletHomeScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      final before = bridge.syncAllCalls;
      await tester.fling(find.text('Spending'), const Offset(0, 300), 1000);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(bridge.syncAllCalls, before + 1);
    });

    testWidgets('follow an order set in the settings meanwhile', (
      tester,
    ) async {
      final bridge = returning(
        wallets: [
          makeMeta(id: 'w1', name: 'Cold storage'),
          makeMeta(id: 'w2', name: 'Spending'),
        ],
      );
      await tester.pumpWidget(app(bridge));
      await tester.pumpAndSettle();

      double top(String name) => tester.getTopLeft(find.text(name)).dy;
      final pitch = top('Spending') - top('Cold storage');
      await dragDown(
        tester,
        tester.getCenter(find.text('Cold storage')),
        pitch * 0.75,
        hold: kLongPressTimeout + kPressTimeout,
      );
      expect(top('Spending'), lessThan(top('Cold storage')));

      // In the settings, the rows go back the other way round.
      await pickFromMenu(tester, 'Settings');
      await tester.tap(find.text('Wallets'));
      await tester.pumpAndSettle();
      final rowPitch = top('Cold storage') - top('Spending');
      await dragDown(
        tester,
        tester.getCenter(find.byIcon(LucideIcons.gripVertical).first),
        rowPitch * 0.75,
      );
      expect(bridge.wallets.map((w) => w.id), ['w1', 'w2']);

      // Back on the home screen, the cards stand as the vault has them,
      // not as they were last dropped here.
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(top('Cold storage'), lessThan(top('Spending')));
    });

    testWidgets('a drop the vault refuses is said above them, in place', (
      tester,
    ) async {
      final bridge = returning(
        wallets: [
          makeMeta(id: 'w1', name: 'Cold storage'),
          makeMeta(id: 'w2', name: 'Spending'),
        ],
      );
      var refuse = true;
      bridge.onReorderWallets = (_) {
        if (refuse) {
          throw const BridgeException('vault_locked', 'the vault is locked');
        }
      };
      await tester.pumpWidget(app(bridge));
      await tester.pumpAndSettle();

      double top(String name) => tester.getTopLeft(find.text(name)).dy;
      final pitch = top('Spending') - top('Cold storage');
      await dragDown(
        tester,
        tester.getCenter(find.text('Cold storage')),
        pitch * 0.75,
        hold: kLongPressTimeout + kPressTimeout,
      );

      // Not a toast: a note above the cards, amber, with the vault's own
      // words, and the cards back in the order the vault kept.
      expect(bridge.reorderCalls, [
        ['w2', 'w1'],
      ]);
      expect(find.byType(SnackBar), findsNothing);
      final note = tester.widget<GerfautNotice>(find.byType(GerfautNotice));
      expect(note.tone, NoticeTone.info);
      expect(find.text('The new order could not be saved.'), findsOneWidget);
      expect(find.text('the vault is locked'), findsOneWidget);
      expect(
        tester.getBottomLeft(find.byType(GerfautNotice)).dy,
        lessThan(top('Cold storage')),
      );
      expect(top('Cold storage'), lessThan(top('Spending')));
      expect(
        tester.getSize(find.widgetWithText(PrimaryButton, 'Try again')).height,
        GerfautTouch.target,
      );

      // Try again: the same order goes out once more, and lands.
      refuse = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(bridge.reorderCalls, [
        ['w2', 'w1'],
        ['w2', 'w1'],
      ]);
      expect(find.byType(GerfautNotice), findsNothing);
      expect(top('Spending'), lessThan(top('Cold storage')));
      expect(bridge.wallets.map((w) => w.id), ['w2', 'w1']);
    });

    testWidgets('a refused drop can simply be dismissed', (tester) async {
      final bridge = returning(
        wallets: [
          makeMeta(id: 'w1', name: 'Cold storage'),
          makeMeta(id: 'w2', name: 'Spending'),
        ],
      );
      bridge.onReorderWallets = (_) {
        throw const BridgeException('io', 'the vault could not be written');
      };
      await tester.pumpWidget(app(bridge));
      await tester.pumpAndSettle();

      double top(String name) => tester.getTopLeft(find.text(name)).dy;
      final pitch = top('Spending') - top('Cold storage');
      await dragDown(
        tester,
        tester.getCenter(find.text('Cold storage')),
        pitch * 0.75,
        hold: kLongPressTimeout + kPressTimeout,
      );
      expect(find.text('the vault could not be written'), findsOneWidget);

      await tester.tap(find.text('Dismiss'));
      await tester.pumpAndSettle();
      expect(find.byType(GerfautNotice), findsNothing);
      expect(bridge.reorderCalls, hasLength(1));
      expect(top('Cold storage'), lessThan(top('Spending')));
    });

    testWidgets('the note outlives the wallets being listed again', (
      tester,
    ) async {
      final bridge = _GatedVault(
        wallets: [
          makeMeta(id: 'w1', name: 'Cold storage'),
          makeMeta(id: 'w2', name: 'Spending'),
        ],
      );
      bridge.onReorderWallets = (_) {
        throw const BridgeException('vault_locked', 'the vault is locked');
      };
      await tester.pumpWidget(app(bridge));
      await tester.pumpAndSettle();

      double top(String name) => tester.getTopLeft(find.text(name)).dy;
      final pitch = top('Spending') - top('Cold storage');
      await dragDown(
        tester,
        tester.getCenter(find.text('Cold storage')),
        pitch * 0.75,
        hold: kLongPressTimeout + kPressTimeout,
      );
      expect(find.text('The new order could not be saved.'), findsOneWidget);

      // A settings change — the gap limit, the network, a saved
      // backend — reloads the list behind the note, and a vault slow
      // to answer leaves the screen a frame with no list to show but
      // the last one. The cards and the note stay through it.
      final listed = bridge.listed;
      final gate = bridge.gate = Completer<void>();
      ProviderScope.containerOf(tester.element(find.text('Cold storage')))
          .invalidate(settingsProvider);
      await tester.pumpAndSettle();
      expect(bridge.listed, greaterThan(listed));
      expect(find.text('Opening the vault…'), findsNothing);
      expect(find.text('The new order could not be saved.'), findsOneWidget);
      expect(find.text('Cold storage'), findsOneWidget);

      // And once the vault has answered, they are still there.
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('The new order could not be saved.'), findsOneWidget);
      expect(find.text('the vault is locked'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      expect(top('Cold storage'), lessThan(top('Spending')));
    });

    testWidgets('a note whose list changed says so, with nothing to retry', (
      tester,
    ) async {
      final bridge = returning(
        wallets: [
          makeMeta(id: 'w1', name: 'Cold storage'),
          makeMeta(id: 'w2', name: 'Spending'),
        ],
      );
      bridge.onReorderWallets = (_) {
        throw const BridgeException('vault_locked', 'the vault is locked');
      };
      await tester.pumpWidget(app(bridge));
      await tester.pumpAndSettle();

      double top(String name) => tester.getTopLeft(find.text(name)).dy;
      final pitch = top('Spending') - top('Cold storage');
      await dragDown(
        tester,
        tester.getCenter(find.text('Cold storage')),
        pitch * 0.75,
        hold: kLongPressTimeout + kPressTimeout,
      );
      expect(find.text('Try again'), findsOneWidget);

      // A wallet added meanwhile — the list is read again on the next
      // sync — leaves the refused drop nothing to try: the note says
      // what to do instead of offering a try that would do nothing,
      // and keeps only the way out.
      bridge.wallets = [...bridge.wallets, makeMeta(id: 'w3', name: 'Savings')];
      await tester.fling(find.text('Spending'), const Offset(0, 300), 1000);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Savings'), findsOneWidget);
      expect(find.text('The new order could not be saved.'), findsOneWidget);
      expect(find.text('The list changed. Drag again.'), findsOneWidget);
      expect(find.text('the vault is locked'), findsNothing);
      expect(find.text('Try again'), findsNothing);
      expect(bridge.reorderCalls, hasLength(1));

      await tester.tap(find.text('Dismiss'));
      await tester.pumpAndSettle();
      expect(find.byType(GerfautNotice), findsNothing);
    });
  });

  testWidgets('an empty network is not greeted as an empty vault', (
    tester,
  ) async {
    // The wallets are on another network than the one on screen.
    await tester.pumpWidget(
      app(returning(wallets: [makeMeta(network: Network.signet)])),
    );
    await tester.pumpAndSettle();

    expect(find.text('No wallets watched yet'), findsOneWidget);
    expect(find.text('No wallets yet'), findsNothing);
    expect(find.byType(GerfautLockup), findsNothing);
    expect(find.text('Add a wallet'), findsOneWidget);
  });

  testWidgets('empty state shows the guidance and its single action', (
    tester,
  ) async {
    await tester.pumpWidget(app(returning()));
    await tester.pumpAndSettle();

    expect(find.text('No wallets yet'), findsOneWidget);
    expect(find.text('Add a wallet'), findsOneWidget);
    // The first screen anyone sees carries the whole logo, wordmark
    // included: it is the one place the app introduces itself.
    expect(find.byType(GerfautLockup), findsOneWidget);
    // What can be pasted, named before the form asks for it.
    for (final format in ['Descriptor', 'Extended public key', 'Address']) {
      expect(find.text(format), findsOneWidget, reason: format);
    }
  });

  testWidgets('a small phone with large text reaches the end of it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(app(returning()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.scrollUntilVisible(find.text('Address'), 80);
    expect(find.text('Address').hitTestable(), findsOneWidget);
    // The one action stays put under it.
    expect(find.text('Add a wallet').hitTestable(), findsOneWidget);
  });

  testWidgets('a wallet keeps its whole name in large text', (tester) async {
    // The test font is as wide as it is tall: the room these letters ask
    // for is that of a small phone with the app's own.
    tester.view.physicalSize = const Size(480, 1200);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
      app(returning(wallets: [makeMeta(name: 'Recovery vault')])),
    );
    await tester.pumpAndSettle();

    final name = inCards(find.text('Recovery vault'));
    expect(
      tester.renderObject<RenderParagraph>(name).didExceedMaxLines,
      isFalse,
    );
  });

  testWidgets('the header wears the falcon, not the word', (tester) async {
    await tester.pumpWidget(app(returning()));
    await tester.pumpAndSettle();

    // Whoever opened the app knows its name; the mark says it in the
    // room of a glyph and leaves the bar to the actions.
    expect(find.byType(GerfautMark), findsWidgets);
    expect(find.text('Gerfaut'), findsNothing);
    expect(find.bySemanticsLabel('Gerfaut'), findsWidgets);
  });

  testWidgets('a faked bootstrap resolves into the home screen', (
    tester,
  ) async {
    await tester.pumpWidget(app(returning(), bootstrap: () async {}));
    await tester.pumpAndSettle();

    expect(find.text('No wallets yet'), findsOneWidget);
    expect(find.text('Add a wallet'), findsOneWidget);
  });

  testWidgets('a wallet list that cannot be read is asked for again', (
    tester,
  ) async {
    final bridge = _ListFails();
    await tester.pumpWidget(app(bridge, bootstrap: () async {}));
    await tester.pumpAndSettle();
    expect(find.text('The wallets could not be loaded.'), findsOneWidget);
    expect(find.text('The list could not be read.'), findsOneWidget);
    // The vault opened: nothing blames it.
    expect(find.textContaining('vault'), findsNothing);

    bridge.failing = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('No wallets yet'), findsOneWidget);
  });

  testWidgets('nothing asks the core before the vault is open', (tester) async {
    final bridge = _ClosedUntilOpen();
    await tester.pumpWidget(
      app(
        bridge,
        bootstrap: () async {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          bridge.open = true;
        },
      ),
    );
    await tester.pump();
    expect(find.text('Opening the vault\u2026'), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.text('No wallets yet'), findsOneWidget);
  });

  testWidgets('every wallet card carries the same generic icon', (
    tester,
  ) async {
    final bridge = FakeBridge(
      wallets: [
        makeMeta(id: 'w1', name: 'Cold storage'),
        makeMeta(
          id: 'w2',
          name: 'Donation address',
          kind: const SingleAddressKind(address: 'bc1qwatched'),
        ),
      ],
    );
    await tester.pumpWidget(app(bridge));
    await tester.pumpAndSettle();

    // The wallet kind is stated in words where it matters, never as a
    // different icon on the card.
    expect(find.byIcon(LucideIcons.wallet), findsNWidgets(2));
    expect(find.byIcon(LucideIcons.mapPin), findsNothing);
  });

  testWidgets('a wallet card carries a name and a balance, nothing else', (
    tester,
  ) async {
    const stamp = SyncStamp(
      at: 1755000000,
      tipHeight: 100,
      backend: 'mempool.space',
    );
    final bridge = FakeBridge(
      wallets: [makeMeta(totalSats: 123456, lastSync: stamp)],
    );
    await tester.pumpWidget(app(bridge));
    await tester.pumpAndSettle();

    expect(find.text('Cold storage'), findsOneWidget);
    expect(
      inCards(find.textContaining('0.00123456', findRichText: true)),
      findsOneWidget,
    );
    // The date of the figures is said once, above the list: a whole row
    // per card for it would crowd the one thing the list is scanned for.
    final card = find.ancestor(
      of: find.text('Cold storage'),
      matching: find.byType(InkWell),
    );
    expect(
      find.descendant(of: card, matching: find.textContaining('Synced')),
      findsNothing,
    );
    expect(
      find.descendant(of: card, matching: find.textContaining('mempool')),
      findsNothing,
    );
    expect(find.textContaining('Synced'), findsOneWidget);
    expect(find.text('Never synced'), findsNothing);
  });

  group('live coverage on the cards', () {
    Widget liveApp(FakeBridge bridge) {
      return ProviderScope(
        retry: noRetry,
        overrides: [
          bridgeProvider.overrideWithValue(bridge),
          disguiseServiceProvider.overrideWithValue(FakeDisguise()),
          livePlatformProvider.overrideWithValue(
            FakeLivePlatform(running: true, wanted: true, batteryExempt: true),
          ),
        ],
        child: const GerfautApp(),
      );
    }

    FakeBridge liveBridge(LiveWatchStatus status) {
      final bridge = FakeBridge(
        wallets: [
          makeMeta(id: 'w1', name: 'Savings'),
          makeMeta(id: 'w2', name: 'Spending'),
          makeMeta(id: 'w3', name: 'Archive'),
        ],
        settings: Settings(
          preferences: kPreferences.copyWith(notifyNewTx: true),
          activeNetwork: Network.mainnet,
          backends: const {},
          appPrefs: const {'onboarding.seen': '1', 'notify.background': 'live'},
        ),
      )..watchStatus = status;
      for (final meta in bridge.wallets) {
        bridge.snapshots[meta.id] = makeSnapshot(meta: meta);
      }
      return bridge;
    }

    testWidgets('each card says how much of it Live follows', (tester) async {
      tester.view.physicalSize = const Size(800, 3600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final handle = tester.ensureSemantics();
      final bridge = liveBridge(
        const LiveWatchStatus(
          state: WatchState.connected,
          leftOutScripts: 1240,
          leftOutWallets: 2,
          wallets: [
            WalletCoverage(
              walletId: 'w1',
              coverage: Coverage.live,
              watchedScripts: 36,
            ),
            WalletCoverage(
              walletId: 'w2',
              coverage: Coverage.partial,
              watchedScripts: 200,
              leftOutScripts: 1040,
            ),
            WalletCoverage(
              walletId: 'w3',
              coverage: Coverage.syncOnly,
              leftOutScripts: 200,
            ),
          ],
          leftOut: LiveLeftOut(
            reason: LeftOutReason.liveLimit,
            limits: WatchLimits(perWallet: 200, total: 2000),
            remedy: OwnNodeRemedy(WatchLimits(perWallet: 20000, total: 20000)),
          ),
        ),
      );
      await tester.pumpWidget(liveApp(bridge));
      await tester.pumpAndSettle();

      expect(find.text('Live'), findsOneWidget);
      expect(find.text('Partly live'), findsOneWidget);
      expect(find.text('At next sync'), findsOneWidget);
      // Read with its card, after the name and the balance.
      expect(
        find.bySemanticsLabel(
          RegExp(
            '^Spending\n.*\nPartly live\\. 1\u00A0040 addresses wait for the '
            r'next sync\.$',
          ),
        ),
        findsOneWidget,
      );
      handle.dispose();
    });

    const short = LiveWatchStatus(
      state: WatchState.connected,
      leftOutScripts: 1240,
      leftOutWallets: 2,
      wallets: [
        WalletCoverage(walletId: 'w1', coverage: Coverage.live),
        WalletCoverage(
          walletId: 'w2',
          coverage: Coverage.partial,
          watchedScripts: 200,
          leftOutScripts: 1040,
        ),
        WalletCoverage(
          walletId: 'w3',
          coverage: Coverage.syncOnly,
          leftOutScripts: 200,
        ),
      ],
      leftOut: LiveLeftOut(
        reason: LeftOutReason.liveLimit,
        limits: WatchLimits(perWallet: 200, total: 2000),
        remedy: OwnNodeRemedy(WatchLimits(perWallet: 20000, total: 20000)),
      ),
    );

    testWidgets('the page of a wallet says how many of its addresses wait', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 3600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(liveApp(liveBridge(short)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Spending'));
      await tester.pumpAndSettle();

      expect(find.text('Partly live'), findsOneWidget);
      expect(
        find.text('1\u00A0040 addresses wait for the next sync.'),
        findsOneWidget,
      );
    });

    testWidgets('a wallet Live hears whole says only so on its page', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 3600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(liveApp(liveBridge(short)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Savings'));
      await tester.pumpAndSettle();

      expect(find.text('Live'), findsOneWidget);
      expect(find.textContaining('for the next sync'), findsNothing);
    });

    testWidgets('the wallet list in the settings carries the badges', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 3600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          retry: noRetry,
          overrides: [
            bridgeProvider.overrideWithValue(liveBridge(short)),
            livePlatformProvider.overrideWithValue(
              FakeLivePlatform(
                running: true,
                wanted: true,
                batteryExempt: true,
              ),
            ),
          ],
          child: MaterialApp(
            theme: themeFrom(GerfautTokens.light, Brightness.light),
            home: const SettingsScreen(section: SettingsSection.wallets),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // What the app's gate does at launch: the preferences, then the
      // watch.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SettingsScreen)),
      );
      holdPreferences(container, const PreferencesChange(notifyNewTx: true));
      container.read(backgroundCheckProvider.notifier).hydrate('live');
      await container.read(liveProvider.notifier).refresh();
      await tester.pumpAndSettle();

      expect(find.text('Live'), findsOneWidget);
      expect(find.text('Partly live'), findsOneWidget);
      expect(find.text('At next sync'), findsOneWidget);
    });

    testWidgets('with room for every address, no card says anything', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 3600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final bridge = liveBridge(
        const LiveWatchStatus(
          state: WatchState.connected,
          wallets: [
            WalletCoverage(walletId: 'w1', coverage: Coverage.live),
            WalletCoverage(walletId: 'w2', coverage: Coverage.live),
            WalletCoverage(walletId: 'w3', coverage: Coverage.live),
          ],
        ),
      );
      await tester.pumpWidget(liveApp(bridge));
      await tester.pumpAndSettle();

      expect(find.text('Live'), findsNothing);
      expect(find.text('Partly live'), findsNothing);
    });
  });

  testWidgets('a failed sync still shows on the card', (tester) async {
    final bridge = FakeBridge(wallets: [makeMeta(totalSats: 123456)]);
    bridge.onSyncAll = (_) => const SyncAllReport(
      reports: [],
      failures: [
        SyncFailure(walletId: 'w1', message: 'mempool.space: timed out'),
      ],
    );
    await tester.pumpWidget(app(bridge));
    await tester.pumpAndSettle();

    // The one thing that contradicts the figure above it: a stale
    // balance stated as fact is a lie. Amber, one line, reason on tap.
    // Twice: once for the list, above it, and on the card it is true of.
    expect(find.text('Sync failed'), findsNWidgets(2));
    expect(find.byIcon(LucideIcons.triangleAlert), findsNWidgets(2));
    final warning = tester.widget<Text>(find.text('Sync failed').last);
    expect(warning.style?.color, GerfautTokens.light.pending);
    expect(
      find.textContaining('0.00123456', findRichText: true),
      findsOneWidget,
    );

    // A tap on the line shows the reason and leaves the card where it
    // is: a hold is the card's own gesture, the one that lifts it.
    await tester.tap(find.text('Sync failed').last);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('mempool.space: timed out.'), findsOneWidget);
    expect(find.byType(WalletHomeScreen), findsNothing);
    await tester.pumpAndSettle();
  });

  testWidgets('a card in its first sync shows a dash until the sync is '
      'read back', (tester) async {
    final semantics = tester.ensureSemantics();
    const stamp = SyncStamp(
      at: 1755000000,
      tipHeight: 100,
      backend: 'mempool.space',
    );
    final spending = makeMeta(
      id: 'w2',
      name: 'Spending',
      totalSats: 5000,
      lastSync: stamp,
    );
    final bridge = returning(wallets: [makeMeta(), spending]);
    await tester.pumpWidget(app(bridge));
    await tester.pumpAndSettle();
    final zero = inCards(find.textContaining('0.00000000', findRichText: true));
    final dash = inCards(find.text('—'));
    // Never synced, and nothing runs: the zero stands, as before.
    expect(zero, findsOneWidget);
    expect(dash, findsNothing);

    bridge.syncAllGate = Completer<void>();
    await tester.tap(find.byTooltip('Sync'));
    await tester.pump();
    await tester.pump();

    // As on the wallet's page and the desktop rail: a dash, no zero.
    expect(dash, findsOneWidget);
    expect(zero, findsNothing);
    // A wallet that has synced before keeps its figure.
    expect(
      inCards(find.textContaining('0.00005000', findRichText: true)),
      findsOneWidget,
    );
    // Nothing beside the dash says why: it says it itself.
    final said = tester.getSemantics(dash).label;
    expect(said, contains('Syncing…'));
    expect(said, isNot(contains('—')));

    // Hidden balances stay hidden, dash or not.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(Scaffold).first),
    );
    container.read(maskedProvider.notifier).toggle();
    await tester.pump();
    expect(dash, findsNothing);
    expect(inCards(findMasked()), findsNWidgets(2));
    container.read(maskedProvider.notifier).toggle();
    await tester.pump();

    // The sync ends; the list it fetched is still being read.
    bridge.wallets = [makeMeta(totalSats: 123456), spending];
    bridge.syncedIds.add('w1');
    final reading = Completer<void>();
    bridge.walletsGate = reading;
    bridge.syncAllGate!.complete();
    await tester.pump();
    await tester.pump();
    expect(dash, findsOneWidget);
    expect(zero, findsNothing);

    reading.complete();
    await tester.pumpAndSettle();
    expect(dash, findsNothing);
    expect(
      inCards(find.textContaining('0.00123456', findRichText: true)),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('with fiat values on, the dash keeps the height of the figure', (
    tester,
  ) async {
    final bridge = returning(wallets: [makeMeta()]);
    await tester.pumpWidget(app(bridge));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(Scaffold).first),
    );
    container.read(fiatEnabledProvider.notifier).set(true);
    await tester.pumpAndSettle();
    expect(await container.read(priceProvider.future), isNotNull);
    await tester.pumpAndSettle();
    final known = tester.getSize(inCards(find.byType(RowBalance))).height;

    // The card must not grow by a line when the figure lands: what is
    // under it would move, perhaps under a finger.
    bridge.syncAllGate = Completer<void>();
    await tester.tap(find.byTooltip('Sync'));
    await tester.pump();
    await tester.pump();
    expect(inCards(find.text('—')), findsOneWidget);
    expect(
      tester.getSize(inCards(find.byType(RowBalance))).height,
      closeTo(known, 0.01),
    );

    bridge.syncAllGate!.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('a failed first sync tried again shows the dash on the card, '
      'and still says it failed', (tester) async {
    final bridge = returning(wallets: [makeMeta()]);
    bridge.onSyncAll = (_) => const SyncAllReport(
      reports: [],
      failures: [
        SyncFailure(walletId: 'w1', message: 'mempool.space: timed out'),
      ],
    );
    await tester.pumpWidget(app(bridge));
    await tester.pumpAndSettle();
    final zero = find.textContaining('0.00000000', findRichText: true);
    expect(find.text('Sync failed'), findsNWidgets(2));
    expect(zero, findsOneWidget);

    // Nothing has been fetched yet: the zero goes while the sync runs
    // again, and the line that says the last one failed stays.
    bridge.syncAllGate = Completer<void>();
    await tester.tap(find.byTooltip('Sync'));
    await tester.pump();
    await tester.pump();
    // On the card only: above the list, the line says the sync runs.
    expect(find.text('Sync failed'), findsOneWidget);
    expect(find.text('Syncing…'), findsOneWidget);
    expect(zero, findsNothing);
    expect(inCards(find.text('—')), findsOneWidget);

    bridge.syncAllGate!.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('a false proof in a sync of every wallet is said in words', (
    tester,
  ) async {
    final bridge = FakeBridge(wallets: [makeMeta(totalSats: 123456)]);
    bridge.onSyncAll = (_) => const SyncAllReport(
      reports: [],
      failures: [
        SyncFailure(
          walletId: 'w1',
          message:
              'sync failed via electrum.example.org: electrum.example.org: '
              'the server sent a false proof of a confirmation',
          kind: 'false_proof',
        ),
      ],
    );
    await tester.pumpWidget(app(bridge));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Sync failed').last);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(falseProofMessage), findsOneWidget);
    expect(find.textContaining('electrum.example.org'), findsNothing);
    await tester.pumpAndSettle();
  });

  group('the date of the figures, above the list', () {
    SyncStamp ago(Duration age) => SyncStamp(
      at: DateTime.now().millisecondsSinceEpoch ~/ 1000 - age.inSeconds,
      tipHeight: 100,
      backend: 'mempool.space',
    );

    testWidgets('says when the wallets last synced, quietly under half an '
        'hour', (tester) async {
      final bridge = FakeBridge(
        wallets: [
          makeMeta(totalSats: 1, lastSync: ago(const Duration(minutes: 29))),
        ],
      );
      await tester.pumpWidget(app(bridge));
      await tester.pumpAndSettle();

      final line = tester.widget<Text>(
        find.text('Synced 29 min ago · mempool.space'),
      );
      expect(line.style?.color, GerfautTokens.light.textMuted);
      expect(find.byIcon(LucideIcons.clockAlert), findsNothing);
    });

    testWidgets('says syncing until a first sync is read back', (tester) async {
      final bridge = returning(wallets: [makeMeta()]);
      await tester.pumpWidget(app(bridge));
      await tester.pumpAndSettle();
      expect(find.text('Never synced'), findsOneWidget);

      bridge.syncAllGate = Completer<void>();
      await tester.tap(find.byTooltip('Sync'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Syncing…'), findsOneWidget);

      // The sync ends; the list it fetched is still being read. The
      // wallet has synced by now: the line must not say it never did.
      bridge.wallets = [makeMeta(totalSats: 123456)];
      bridge.syncedIds.add('w1');
      final reading = Completer<void>();
      bridge.walletsGate = reading;
      bridge.syncAllGate!.complete();
      await tester.pump();
      await tester.pump();
      expect(find.text('Never synced'), findsNothing);
      expect(find.text('Syncing…'), findsOneWidget);

      reading.complete();
      await tester.pumpAndSettle();
      expect(find.text('Syncing…'), findsNothing);
      expect(find.textContaining('Synced'), findsOneWidget);
    });

    testWidgets('dates the least fresh of them', (tester) async {
      final bridge = FakeBridge(
        wallets: [
          makeMeta(totalSats: 1, lastSync: ago(const Duration(minutes: 2))),
          makeMeta(
            id: 'w2',
            name: 'Spending',
            totalSats: 2,
            lastSync: ago(const Duration(hours: 3)),
          ),
        ],
      );
      await tester.pumpWidget(app(bridge));
      await tester.pumpAndSettle();

      // One line speaks for every card: it cannot be fresher than the
      // oldest figure under it.
      expect(find.text('Synced 3 h ago · mempool.space'), findsOneWidget);
      expect(find.textContaining('2 min ago'), findsNothing);
    });

    testWidgets('says in amber, behind a clock, that the sync is old', (
      tester,
    ) async {
      final bridge = FakeBridge(
        wallets: [
          makeMeta(totalSats: 1, lastSync: ago(const Duration(minutes: 30))),
        ],
      );
      await tester.pumpWidget(app(bridge));
      await tester.pumpAndSettle();

      final line = tester.widget<Text>(
        find.text('Synced 30 min ago · mempool.space'),
      );
      expect(line.style?.color, GerfautTokens.light.pending);
      // The colour never says it alone.
      expect(find.byIcon(LucideIcons.clockAlert), findsOneWidget);
    });

    testWidgets('calls a sync old only once the list is read back', (
      tester,
    ) async {
      final bridge = FakeBridge(
        wallets: [
          makeMeta(totalSats: 1, lastSync: ago(const Duration(minutes: 45))),
        ],
      );
      await tester.pumpWidget(app(bridge));
      await tester.pumpAndSettle();
      const words = 'Synced 45 min ago · mempool.space';

      // The sync is over; the list it fetched is still being read, and
      // the stamp in hand is the one from before it.
      final reading = bridge.walletsGate = Completer<void>();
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

    testWidgets('says a sync failed, and when the last one went well', (
      tester,
    ) async {
      final bridge = FakeBridge(
        wallets: [
          makeMeta(totalSats: 1, lastSync: ago(const Duration(minutes: 2))),
        ],
      );
      bridge.onSyncAll = (_) => const SyncAllReport(
        reports: [],
        failures: [
          SyncFailure(walletId: 'w1', message: 'mempool.space: timed out'),
        ],
      );
      await tester.pumpWidget(app(bridge));
      await tester.pumpAndSettle();

      final line = tester.widget<Text>(
        find.text('Sync failed · last sync 2 min ago'),
      );
      expect(line.style?.color, GerfautTokens.light.pending);
      // The reason stays on the card of the wallet it is true of.
      expect(find.text('Sync failed'), findsOneWidget);
      expect(find.text('mempool.space: timed out.'), findsNothing);
    });

    testWidgets('says a sync failed before it says the last one is old', (
      tester,
    ) async {
      final bridge = FakeBridge(
        wallets: [
          makeMeta(totalSats: 1, lastSync: ago(const Duration(hours: 3))),
        ],
      );
      bridge.onSyncAll = (_) => const SyncAllReport(
        reports: [],
        failures: [
          SyncFailure(walletId: 'w1', message: 'mempool.space: timed out'),
        ],
      );
      await tester.pumpWidget(app(bridge));
      await tester.pumpAndSettle();

      final line = tester.widget<Text>(
        find.text('Sync failed · last sync 3 h ago'),
      );
      expect(line.style?.color, GerfautTokens.light.pending);
      // Behind the triangle of the failure, which says more than age.
      expect(find.byIcon(LucideIcons.clockAlert), findsNothing);
      expect(find.byIcon(LucideIcons.triangleAlert), findsNWidgets(2));
    });

    test('a sync is old from thirty minutes on', () {
      final now = DateTime.utc(2026, 11, 18, 12);
      SyncStamp at(Duration age) => SyncStamp(
        at: now.millisecondsSinceEpoch ~/ 1000 - age.inSeconds,
        tipHeight: 100,
        backend: 'mempool.space',
      );
      expect(syncIsStale(at(const Duration(minutes: 29)), now: now), isFalse);
      expect(syncIsStale(at(const Duration(minutes: 30)), now: now), isTrue);
    });
  });

  testWidgets('the home header keeps the sync and menus the rest', (
    tester,
  ) async {
    await tester.pumpWidget(app(returning(wallets: [makeMeta()])));
    await tester.pumpAndSettle();

    // Two glyphs in the bar: what is used on the way past, and the way
    // to everything else.
    Finder inBar(String tooltip) => find.descendant(
      of: find.byType(GerfautAppBar),
      matching: find.byTooltip(tooltip),
    );
    expect(inBar('Sync'), findsOneWidget);
    expect(inBar('More'), findsOneWidget);
    expect(find.byTooltip('Settings'), findsNothing);
    expect(find.byTooltip('Broadcast'), findsNothing);
    expect(inBar('Hide balances'), findsNothing);

    await openMenu(tester);
    const order = ['Hide balances', 'Broadcast', 'Settings'];
    double top(String label) => tester.getTopLeft(find.text(label)).dy;
    for (var i = 0; i < order.length; i++) {
      if (i > 0) expect(top(order[i]), greaterThan(top(order[i - 1])));
      expect(
        menuRowHeight(tester, order[i]),
        greaterThanOrEqualTo(GerfautTouch.target),
      );
    }

    // A tap beside it closes it, and the page underneath is untouched.
    await tester.tapAt(const Offset(20, 500));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsNothing);
    expect(find.text('Cold storage'), findsOneWidget);

    await pickFromMenu(tester, 'Broadcast');
    expect(find.text('SIGNED TRANSACTION OR PSBT'), findsOneWidget);
  });

  testWidgets('an empty vault still reaches the settings, sync aside', (
    tester,
  ) async {
    await tester.pumpWidget(app(returning()));
    await tester.pumpAndSettle();

    // Nothing to sync, so the button says so by greying out; the menu
    // is the way on either way.
    final sync = find.ancestor(
      of: find.byTooltip('Sync'),
      matching: find.byType(IconButton),
    );
    expect(tester.widget<IconButton>(sync).onPressed, isNull);
    await pickFromMenu(tester, 'Settings');
    expect(find.text('Network'), findsOneWidget);
  });

  testWidgets('the wallet list masks its balances from its own menu', (
    tester,
  ) async {
    final bridge = FakeBridge(wallets: [makeMeta(totalSats: 123456)]);
    await tester.pumpWidget(app(bridge));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('0.00123456', findRichText: true),
      findsOneWidget,
    );

    await pickFromMenu(tester, 'Hide balances');

    expect(find.textContaining('0.00123456', findRichText: true), findsNothing);
    expect(findMasked(), findsWidgets);
    expect(bridge.preferences.masked, isTrue);

    // The entry now offers the way back, under the other label, and so
    // does the button beside the total.
    await openMenu(tester);
    expect(find.byIcon(LucideIcons.eye), findsNWidgets(2));
    await tester.tap(find.text('Show balances'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('0.00123456', findRichText: true),
      findsOneWidget,
    );
    expect(bridge.preferences.masked, isFalse);
  });

  testWidgets('a failed bootstrap shows the startup error screen', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        FakeBridge(),
        bootstrap: () async => throw StateError('vault init failed'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Gerfaut could not start'), findsOneWidget);
    expect(find.text('No wallets yet'), findsNothing);
    // The error itself, and a way to run the bootstrap again.
    expect(find.textContaining('vault init failed'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.text('Start over…'), findsNothing);
  });

  group('a failed start under the disguise', () {
    Future<void> typePin(WidgetTester tester, String pin) async {
      for (final d in pin.split('')) {
        await tester.tap(find.widgetWithText(InkWell, d));
        await tester.pump();
      }
      await tester.tap(find.bySemanticsLabel('Equals'));
      await tester.pumpAndSettle();
    }

    FakeBridge lockedBridge() => returning(wallets: [makeMeta()])
      ..lock = const AppLock(kind: LockKind.pin, biometric: false)
      ..lockSecret = '1234';

    testWidgets('shows a calculator, never the error', (tester) async {
      await tester.pumpWidget(
        app(
          lockedBridge(),
          bootstrap: () async => throw const VaultKeyMissingException(
            'nothing is stored under its name',
          ),
          disguise: FakeDisguise(disguised: true),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CalculatorScreen), findsOneWidget);
      expect(find.text('Gerfaut could not start'), findsNothing);
      expect(find.textContaining('vault'), findsNothing);
      expect(find.text('Try again'), findsNothing);
    });

    testWidgets('a pin tries the vault again, and a vault still closed '
        'leaves the number on the display', (tester) async {
      var attempts = 0;
      await tester.pumpWidget(
        app(
          lockedBridge(),
          bootstrap: () async {
            attempts++;
            throw StateError('vault init failed');
          },
          disguise: FakeDisguise(disguised: true),
        ),
      );
      await tester.pumpAndSettle();

      await typePin(tester, '1234');
      expect(attempts, 2);
      expect(find.byType(CalculatorScreen), findsOneWidget);
      expect(find.text('1,234'), findsOneWidget);
      expect(find.text('Gerfaut could not start'), findsNothing);
    });

    testWidgets('a vault that opens behind it brings the usual calculator', (
      tester,
    ) async {
      var attempts = 0;
      final bridge = lockedBridge();
      await tester.pumpWidget(
        app(
          bridge,
          bootstrap: () async {
            attempts++;
            if (attempts == 1) throw StateError('vault init failed');
          },
          disguise: FakeDisguise(disguised: true),
        ),
      );
      await tester.pumpAndSettle();

      await typePin(tester, '1234');
      expect(attempts, 2);
      // Still a calculator, now the one the lock answers through.
      expect(find.byType(CalculatorScreen), findsOneWidget);
      expect(find.text('Cold storage'), findsNothing);

      await typePin(tester, '1234');
      expect(find.byType(CalculatorScreen), findsNothing);
      expect(find.text('Cold storage'), findsOneWidget);
    });

    testWidgets('settings that fail to load stay behind the calculator', (
      tester,
    ) async {
      final bridge = lockedBridge()
        ..settingsError = const BridgeException('vault', 'the vault is gone');
      await tester.pumpWidget(
        app(bridge, disguise: FakeDisguise(disguised: true)),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CalculatorScreen), findsOneWidget);
      expect(find.text('Gerfaut could not start'), findsNothing);
      expect(find.textContaining('the vault is gone'), findsNothing);
    });

    // The platform opens the window secure: no call means it still is.
    testWidgets('leaves the window plain once the calculator has drawn, '
        'and secures it again before a wallet does', (tester) async {
      final guard = FakeWindowGuard();
      final opening = Completer<void>();
      var attempts = 0;
      await tester.pumpWidget(
        app(
          lockedBridge(),
          bootstrap: () async {
            attempts++;
            if (attempts == 1) {
              await opening.future;
              throw StateError('vault init failed');
            }
          },
          disguise: FakeDisguise(disguised: true),
          guard: guard,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(CalculatorScreen), findsNothing);
      expect(guard.calls, isEmpty);

      opening.complete();
      await tester.pumpAndSettle();
      expect(find.byType(CalculatorScreen), findsOneWidget);
      expect(guard.calls, [false]);

      // The vault opens: secure until the lock's calculator has drawn.
      await typePin(tester, '1234');
      expect(find.byType(CalculatorScreen), findsOneWidget);
      expect(guard.calls, [false, true, false]);

      for (final d in ['1', '2', '3', '4']) {
        await tester.tap(find.widgetWithText(InkWell, d));
        await tester.pump();
      }
      await tester.tap(find.bySemanticsLabel('Equals'));
      // Frame by frame: no wallet in any that finds the window plain.
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (find.text('Cold storage').evaluate().isNotEmpty) {
          expect(guard.secure, isTrue);
        }
      }
      await tester.pumpAndSettle();
      expect(find.text('Cold storage'), findsOneWidget);
      expect(guard.calls, [false, true, false, true]);
    });

    testWidgets('settings that fail to load leave the window plain, '
        'until a wallet opens', (tester) async {
      final guard = FakeWindowGuard();
      final bridge = lockedBridge()
        ..settingsError = const BridgeException('vault', 'the vault is gone');
      await tester.pumpWidget(
        app(bridge, disguise: FakeDisguise(disguised: true), guard: guard),
      );
      await tester.pumpAndSettle();
      expect(find.byType(CalculatorScreen), findsOneWidget);
      expect(guard.calls, [false]);

      bridge.settingsError = null;
      await typePin(tester, '1234');
      expect(find.byType(CalculatorScreen), findsOneWidget);
      await typePin(tester, '1234');
      expect(find.text('Cold storage'), findsOneWidget);
      expect(guard.secure, isTrue);
    });

    testWidgets('without the disguise, the window stays secure', (
      tester,
    ) async {
      final guard = FakeWindowGuard();
      await tester.pumpWidget(
        app(
          lockedBridge(),
          bootstrap: () async => throw StateError('vault init failed'),
          guard: guard,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Gerfaut could not start'), findsOneWidget);
      expect(guard.calls, isEmpty);
    });
  });

  testWidgets('a vault held elsewhere says the app is open, no start over', (
    tester,
  ) async {
    var setAside = 0;
    await tester.pumpWidget(
      app(
        FakeBridge(),
        bootstrap: () async => throw const VaultInUseException(),
        startOver: () async => setAside++,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Gerfaut is already open'), findsOneWidget);
    expect(find.text('Gerfaut could not start'), findsNothing);
    expect(find.textContaining('Nothing is wrong with it.'), findsOneWidget);
    expect(find.widgetWithText(PrimaryButton, 'Try again'), findsOneWidget);
    // A healthy vault is never offered to be set aside.
    expect(find.text('Start over…'), findsNothing);
    expect(setAside, 0);
  });

  testWidgets('trying again runs the bootstrap once more', (tester) async {
    var attempts = 0;
    await tester.pumpWidget(
      app(
        returning(wallets: [makeMeta()]),
        bootstrap: () async {
          attempts++;
          if (attempts == 1) throw StateError('vault init failed');
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Gerfaut could not start'), findsOneWidget);

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.text('Gerfaut could not start'), findsNothing);
    expect(find.text('Cold storage'), findsOneWidget);
  });

  testWidgets('a vault without its key says so, and starts over on request', (
    tester,
  ) async {
    var keyGone = true;
    var attempts = 0;
    var setAside = 0;
    await tester.pumpWidget(
      app(
        FakeBridge(),
        bootstrap: () async {
          attempts++;
          if (keyGone) {
            throw const VaultKeyMissingException(
              'nothing is stored under its name',
            );
          }
        },
        startOver: () async {
          setAside++;
          keyGone = false;
        },
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Gerfaut could not start'), findsOneWidget);
    expect(
      find.text('The vault is here, but the key that opens it is gone.'),
      findsOneWidget,
    );
    expect(find.text('nothing is stored under its name'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);

    // Starting over asks first, and says what happens to the file.
    await tester.tap(find.text('Start over…'));
    await tester.pumpAndSettle();
    expect(find.textContaining('set aside under another name'), findsOneWidget);
    expect(setAside, 0);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.textContaining('set aside under another name'), findsNothing);

    await tester.tap(find.text('Start over…'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(DangerButton, 'Start over'));
    await tester.pumpAndSettle();

    // The vault was set aside, the bootstrap ran again on an empty one,
    // and the restore page is where the app lands.
    expect(setAside, 1);
    expect(attempts, 2);
    expect(find.text('Gerfaut could not start'), findsNothing);
    expect(find.byType(BackupRestoreScreen), findsOneWidget);
  });
}

/// A bridge that refuses every call until the vault is open, the way the
/// real one does before the Rust bridge has been initialized.
/// A vault whose wallet list can be held back: while [gate] is set and
/// pending, a re-read of the list waits on it, so the screen gets to
/// build with the loading state in between.
class _GatedVault extends FakeBridge {
  _GatedVault({required super.wallets})
    : super(
        settings: const Settings(
          preferences: kPreferences,
          activeNetwork: Network.mainnet,
          backends: {},
          appPrefs: {'onboarding.seen': '1'},
        ),
      );

  Completer<void>? gate;

  /// How many times the wallets were listed.
  int listed = 0;

  @override
  Future<List<WalletMeta>> listWallets([Network? network]) async {
    listed++;
    await gate?.future;
    return super.listWallets(network);
  }
}

class _ListFails extends FakeBridge {
  _ListFails()
    : super(
        settings: const Settings(
          preferences: kPreferences,
          activeNetwork: Network.mainnet,
          backends: {},
          appPrefs: {'onboarding.seen': '1'},
        ),
      );

  bool failing = true;

  @override
  Future<List<WalletMeta>> listWallets([Network? network]) async {
    if (failing) {
      throw const BridgeException('storage', 'the list could not be read');
    }
    return super.listWallets(network);
  }
}

class _ClosedUntilOpen extends FakeBridge {
  _ClosedUntilOpen()
    : super(
        settings: const Settings(
          preferences: kPreferences,
          activeNetwork: Network.mainnet,
          backends: {},
          appPrefs: {'onboarding.seen': '1'},
        ),
      );

  bool open = false;

  @override
  Future<Settings> getSettings() => open
      ? super.getSettings()
      : Future.error(StateError('the core was called too early'));
}
