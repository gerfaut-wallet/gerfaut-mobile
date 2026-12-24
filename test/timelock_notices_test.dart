// The notices of the timelocks: said once, by whatever is looking, in
// the place of the last one of their wallet, and never asked of the core
// when they could not be posted, since it hands each out once.
// What Live does of them is in live_test.dart.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:gerfaut/src/background.dart';
import 'package:gerfaut/src/disguise.dart';
import 'package:gerfaut/src/live.dart';
import 'package:gerfaut/src/models.dart';
import 'package:gerfaut/src/notifications.dart';
import 'package:gerfaut/src/state.dart';
import 'package:gerfaut/src/timelocks.dart';

import 'core_fixtures.dart';
import 'fakes.dart';
import 'notifications_test.dart' show FakeNotifications, report, tx;

/// What the core has to say of the wallet of the fixtures, under the id
/// of this one.
TxNotice _due(String walletId, {String fixture = 'timelock'}) =>
    TxNotice.fromJson({
      ...coreCases('Notice')[fixture] as Map<String, dynamic>,
      'wallet_id': walletId,
    });

FakeBridge _vault({
  bool timelocks = true,
  bool transactions = false,
  Map<String, String> prefs = const {'notify.background': '900'},
}) => FakeBridge(
  wallets: [
    makeMeta(),
    makeMeta(id: 'w2', name: 'Spending'),
  ],
  settings: Settings(
    preferences: kPreferences.copyWith(
      notifyTimelocks: timelocks,
      notifyNewTx: transactions,
    ),
    activeNetwork: Network.mainnet,
    backends: const {},
    appPrefs: {...prefs},
  ),
)..timelocksDue = [_due('w1')];

/// A platform that has not said yet which face the app wears.
class _SilentDisguise extends FakeDisguise {
  @override
  Future<bool> isDisguised() => Completer<bool>().future;
}

/// The open app over [bridge], its preferences and its face known unless
/// [faceKnown] is false.
Future<ProviderContainer> _app(
  FakeBridge bridge,
  FakeNotifications service, {
  bool disguised = false,
  bool faceKnown = true,
  List<int>? scheduled,
}) async {
  final container = ProviderContainer(
    retry: noRetry,
    overrides: [
      bridgeProvider.overrideWithValue(bridge),
      notificationServiceProvider.overrideWithValue(service),
      backgroundSchedulerProvider.overrideWithValue(
        (seconds) async => scheduled?.add(seconds),
      ),
      livePlatformProvider.overrideWithValue(FakeLivePlatform()),
      disguiseServiceProvider.overrideWithValue(
        faceKnown ? FakeDisguise(disguised: disguised) : _SilentDisguise(),
      ),
    ],
  );
  addTearDown(container.dispose);
  container
      .read(preferencesProvider.notifier)
      .hydrate(bridge.settings.preferences);
  container.read(disguiseProvider);
  if (faceKnown) {
    await Future<void>.delayed(Duration.zero);
    expect(container.read(disguiseProvider).loaded, isTrue);
  }
  return container;
}

void main() {
  group('a notice', () {
    test('takes the place of the last one of its wallet, of no other', () {
      final near = _due('w1');
      final open = _due('w1', fixture: 'timelock_discreet');
      expect(postedId(near), postedId(open));
      expect(postedId(near), isNot(postedId(_due('w2'))));
      // One that can wait does not hide the one that presses.
      final waits = _due('w1', fixture: 'timelock_beside');
      expect(postedId(waits), isNot(postedId(near)));
      for (final fixture in const [
        'incoming',
        'confirmed',
        'dropped',
        'the_rest',
      ]) {
        expect(
          postedId(near),
          isNot(postedId(_due('w1', fixture: fixture))),
          reason: fixture,
        );
      }
    });

    test('is marked with its wallet, and goes with it', () async {
      final service = FakeNotifications();
      await postNotices(service, [_due('w1'), _due('w2')]);
      expect(service.postedFor, ['w1', 'w2']);
      await service.cancelForWallet('w1');
      expect(service.postedFor, ['w2']);
    });
  });

  group('the open app', () {
    test('says what is due after a sync, once', () async {
      final bridge = _vault();
      final service = FakeNotifications();
      final app = await _app(bridge, service);
      await app.read(syncAnnouncerProvider).announce([report(const [])]);

      expect(
        service.posted.single.body,
        'Recovery opens in about 12 days for 1 of 2 coins',
      );
      expect(bridge.timelockAsks.single.names['w1'], 'Cold storage');

      await app.read(syncAnnouncerProvider).announce([report(const [])]);
      expect(service.posted, hasLength(1));
    });

    test('tells the core a path opened once it is posted', () async {
      final opened = _due('w1', fixture: 'timelock_open');
      final bridge = _vault()..timelocksDue = [opened, _due('w2')];
      final service = FakeNotifications()..refuses = true;
      final app = await _app(bridge, service);
      await app.read(syncAnnouncerProvider).timelocks();
      expect(bridge.timelocksPosted, isEmpty);

      // The core hands it out again, since nothing said it was posted.
      service.refuses = false;
      bridge.timelocksDue = [opened, _due('w2')];
      await app.read(syncAnnouncerProvider).timelocks();
      expect(service.postedFor, ['w1', 'w2']);
      expect(opened.opened, isNotEmpty);
      final (walletId, coins) = bridge.timelocksPosted.single;
      expect(walletId, 'w1');
      expect(coins, opened.opened);
    });

    test('says the others when the vault cannot record one', () async {
      final opened = _due('w1', fixture: 'timelock_open');
      final bridge = _vault()
        ..timelocksDue = [opened, _due('w2')]
        ..refusesTimelockPosted = true;
      final service = FakeNotifications();
      final app = await _app(bridge, service);
      await app.read(syncAnnouncerProvider).timelocks();
      expect(service.postedFor, ['w1', 'w2']);
    });

    test('says them with the details off, and lets the core word it', () async {
      final bridge = _vault();
      final app = await _app(bridge, FakeNotifications());
      app.read(notifyDetailsProvider.notifier).set(false);
      await app.read(syncAnnouncerProvider).timelocks();
      expect(bridge.timelockAsks.single.details, isFalse);
    });

    // What cannot be posted is not asked for: the core would hold it as
    // said.
    for (final (reason, disguised, faceKnown, notice, deliverable) in const [
      ('disguised', true, true, true, true),
      ('before the face it wears is known', false, false, true, true),
      ('with the notice off', false, true, false, true),
      ('refused by the system', false, true, true, false),
    ]) {
      test('asks for nothing $reason', () async {
        final bridge = _vault(timelocks: notice);
        final service = FakeNotifications()..deliverableNow = deliverable;
        final app = await _app(
          bridge,
          service,
          disguised: disguised,
          faceKnown: faceKnown,
        );
        await app.read(syncAnnouncerProvider).timelocks();
        expect(bridge.timelockAsks, isEmpty);
        expect(service.posted, isEmpty);
        expect(bridge.timelocksDue, hasLength(1));
      });
    }

    testWidgets('looks as it comes on screen, then every hour', (tester) async {
      final bridge = _vault();
      final service = FakeNotifications();
      final container = ProviderContainer(
        retry: noRetry,
        overrides: [
          bridgeProvider.overrideWithValue(bridge),
          notificationServiceProvider.overrideWithValue(service),
          disguiseServiceProvider.overrideWithValue(FakeDisguise()),
        ],
      );
      addTearDown(container.dispose);
      container
          .read(preferencesProvider.notifier)
          .hydrate(bridge.settings.preferences);
      container.listen(timelockWatchProvider, (_, _) {});
      // The turns of the loop an answer takes, on a clock that waits.
      Future<void> turns() async {
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 1));
        }
      }

      await turns();
      expect(bridge.timelockAsks, hasLength(1));
      expect(service.posted, hasLength(1));

      await tester.pump(timelocksSaidEvery);
      await turns();
      expect(bridge.timelockAsks, hasLength(2));

      container.read(appInFrontProvider.notifier).put(false);
      await turns();
      await tester.pump(timelocksSaidEvery * 2);
      expect(bridge.timelockAsks, hasLength(2));
      container.read(appInFrontProvider.notifier).put(true);
      await turns();
      expect(bridge.timelockAsks, hasLength(3));
      container.dispose();
    });

    test('says what is near already as the notice is turned on', () async {
      final bridge = _vault(timelocks: false);
      final service = FakeNotifications();
      final app = await _app(bridge, service);
      await app.read(notifyTimelocksProvider.notifier).set(true);
      await pumpEventQueue();
      expect(service.posted, hasLength(1));

      // Turned off, it asks for nothing.
      await app.read(notifyTimelocksProvider.notifier).set(false);
      await pumpEventQueue();
      expect(bridge.timelockAsks, hasLength(1));
    });

    test('keeps the background check going for either notice', () async {
      final scheduled = <int>[];
      final bridge = _vault(timelocks: false);
      final app = await _app(bridge, FakeNotifications(), scheduled: scheduled);
      app.read(backgroundCheckProvider.notifier).hydrate('900');

      await app.read(notifyTimelocksProvider.notifier).set(true);
      expect(scheduled.last, 900);
      await app.read(notifyNewTxProvider.notifier).set(true);
      await app.read(notifyTimelocksProvider.notifier).set(false);
      expect(scheduled.last, 900);
      // Stopped with the last of them.
      await app.read(notifyNewTxProvider.notifier).set(false);
      expect(scheduled.last, 0);
    });
  });

  group('the background check', () {
    Future<void> run(
      FakeBridge bridge,
      FakeNotifications service, {
      bool disguised = false,
    }) => runBackgroundCheck(
      bridge: bridge,
      service: service,
      bootstrap: () async {},
      isDisguised: () async => disguised,
    );

    test('says what is due with the timelocks alone on', () async {
      final bridge = _vault();
      final service = FakeNotifications();
      // A payment landed too, which nobody asked to be told of.
      final landed = report([tx(1000)]);
      bridge.onSyncAll = (_) {
        bridge.recordNews(landed);
        return SyncAllReport(reports: [landed], failures: const []);
      };
      await run(bridge, service);
      expect(bridge.syncAllCalls, 1);
      expect(service.posted.map((notice) => notice.body), [
        'Recovery opens in about 12 days for 1 of 2 coins',
      ]);
      await run(bridge, service);
      expect(service.posted, hasLength(1));
    });

    test('says it after a sync that failed too', () async {
      final bridge = _vault()
        ..onSyncAll = (_) => throw coreFailure('sync', 'connection reset');
      final service = FakeNotifications();
      await run(bridge, service);
      expect(service.posted, hasLength(1));
    });

    test(
      'says nothing of them while only transactions are asked for',
      () async {
        final bridge = _vault(timelocks: false, transactions: true);
        final service = FakeNotifications();
        await run(bridge, service);
        expect(bridge.syncAllCalls, 1);
        expect(bridge.timelockAsks, isEmpty);
        expect(service.posted, isEmpty);
      },
    );

    test(
      'neither syncs nor asks, disguised or with every notice off',
      () async {
        final service = FakeNotifications();
        final hidden = _vault();
        await run(hidden, service, disguised: true);
        final off = _vault(timelocks: false);
        await run(off, service);
        for (final bridge in [hidden, off]) {
          expect(bridge.syncAllCalls, 0);
          expect(bridge.timelockAsks, isEmpty);
          expect(bridge.timelocksDue, hasLength(1));
        }
        expect(service.posted, isEmpty);
      },
    );

    test('leaves them for later when the system posts nothing', () async {
      final bridge = _vault();
      final service = FakeNotifications()..deliverableNow = false;
      await run(bridge, service);
      expect(bridge.timelockAsks, isEmpty);
      service.deliverableNow = true;
      await run(bridge, service);
      expect(service.posted, hasLength(1));
    });
  });
}
