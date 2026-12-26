// How the settings say what watches in the background: the choice put
// when the notice goes on with nothing looking, when the background
// check last looked, and what Android holds back.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerfaut/app.dart';
import 'package:gerfaut/screens/settings.dart';
import 'package:gerfaut/src/background.dart';
import 'package:gerfaut/src/live.dart';
import 'package:gerfaut/src/models.dart';
import 'package:gerfaut/src/notifications.dart';
import 'package:gerfaut/src/prefs.dart';
import 'package:gerfaut/src/state.dart';
import 'package:gerfaut/theme/tokens.dart';

import 'core_fixtures.dart';
import 'fakes.dart';
import 'notifications_test.dart' show FakeNotifications, newTransactionsSwitch;

final _noticeOn = kPreferences.copyWith(notifyNewTx: true);

FakeBridge _vault({
  Map<String, String> prefs = const {},
  Preferences? preferences,
}) => FakeBridge(
  wallets: [makeMeta()],
  settings: Settings(
    preferences: preferences ?? kPreferences,
    activeNetwork: Network.mainnet,
    backends: const {},
    appPrefs: {...prefs},
  ),
);

class _Settings {
  _Settings(this.tester, this.bridge, {FakeLivePlatform? platform})
    : platform = platform ?? FakeLivePlatform();

  final WidgetTester tester;
  final FakeBridge bridge;
  final FakeLivePlatform platform;
  final FakeNotifications notices = FakeNotifications();
  final List<int> scheduled = [];

  Future<void> open() async {
    tester.view.physicalSize = const Size(400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        retry: noRetry,
        overrides: [
          bridgeProvider.overrideWithValue(bridge),
          notificationServiceProvider.overrideWithValue(notices),
          backgroundSchedulerProvider.overrideWithValue(
            (seconds) async => scheduled.add(seconds),
          ),
          livePlatformProvider.overrideWithValue(platform),
        ],
        child: MaterialApp(
          theme: themeFrom(GerfautTokens.light, Brightness.light),
          home: const SettingsScreen(section: SettingsSection.notifications),
        ),
      ),
    );
    // The app hydrates these at start, from the vault; the screen alone
    // does not.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SettingsScreen)),
    );
    final stored = await bridge.getSettings();
    container.read(preferencesProvider.notifier).hydrate(stored.preferences);
    container
        .read(backgroundCheckProvider.notifier)
        .hydrate(stored.appPrefs[Pref.background]);
    container.read(prefsHydratedProvider.notifier).put(true);
    await tester.pumpAndSettle();
  }
}

const _choiceHeading = 'Check while Gerfaut is closed?';

/// Seconds since the epoch, [ago] before now.
String _secondsAgo(Duration ago) =>
    '${DateTime.now().subtract(ago).millisecondsSinceEpoch ~/ 1000}';

void main() {
  group('the background check keeps when it looked', () {
    final at = DateTime.utc(2026, 12, 2, 9, 30);
    Future<void> run(FakeBridge bridge) => runBackgroundCheck(
      bridge: bridge,
      service: FakeNotifications(),
      bootstrap: () async {},
      isDisguised: () async => false,
      now: at,
    );
    final stored = '${at.millisecondsSinceEpoch ~/ 1000}';

    test('once it has synced', () async {
      final bridge = _vault(
        prefs: {'notify.background': '900'},
        preferences: _noticeOn,
      );
      await run(bridge);
      expect(bridge.syncAllCalls, 1);
      expect(bridge.appPrefs['notify.last_check'], stored);
    });

    test('when the sync failed too: the check still ran', () async {
      final bridge = _vault(
        prefs: {'notify.background': '900'},
        preferences: _noticeOn,
      )..onSyncAll = (_) => throw coreFailure('sync', 'connection reset');
      await run(bridge);
      expect(bridge.appPrefs['notify.last_check'], stored);
    });

    test('runs every turn it is given, however recent the last sync', () async {
      final bridge = FakeBridge(
        wallets: [
          makeMeta(
            lastSync: SyncStamp(
              at: at.millisecondsSinceEpoch ~/ 1000 - 20 * 60,
              tipHeight: 100,
              backend: 'mempool.space',
            ),
          ),
        ],
        settings: Settings(
          preferences: _noticeOn,
          activeNetwork: Network.mainnet,
          backends: const {},
          appPrefs: {'notify.background': '3600'},
        ),
      );
      await run(bridge);
      expect(bridge.syncAllCalls, 1);
    });

    test('not when it had nothing to do', () async {
      // The notice off: nothing synced, nothing looked.
      final off = _vault(prefs: {'notify.background': '900'});
      await run(off);
      // Live running covers it: the check stood aside.
      final live = _vault(
        prefs: {'notify.background': 'live'},
        preferences: _noticeOn,
      )..watchStatus = const LiveWatchStatus(state: WatchState.connected);
      await run(live);
      expect(off.appPrefs['notify.last_check'], isNull);
      expect(live.appPrefs['notify.last_check'], isNull);
    });

    test('under a Live that reaches no server, which syncs nothing', () async {
      for (final (state, syncs) in [
        (WatchState.connecting, 1),
        (WatchState.reconnecting, 1),
        (WatchState.polling, 0),
      ]) {
        final bridge = _vault(
          prefs: {'notify.background': 'live'},
          preferences: _noticeOn,
        )..watchStatus = LiveWatchStatus(state: state);
        await run(bridge);
        expect(bridge.syncAllCalls, syncs, reason: state.id);
      }
    });
  });

  test('a vault from before the stamp reads as no check yet', () {
    expect(const AppPrefs({}).lastCheck, isNull);
    expect(const AppPrefs({'notify.last_check': ''}).lastCheck, isNull);
    expect(const AppPrefs({'notify.last_check': 'soon'}).lastCheck, isNull);
    expect(
      const AppPrefs({'notify.last_check': '1764667800'}).lastCheck,
      DateTime.fromMillisecondsSinceEpoch(1764667800 * 1000),
    );
  });

  group('turning the notice on with nothing looking in the background', () {
    testWidgets('puts the choice, and a check every quarter hour is '
        'scheduled when picked', (tester) async {
      final page = _Settings(tester, _vault());
      await page.open();
      await tester.tap(newTransactionsSwitch);
      await tester.pumpAndSettle();

      expect(find.text(_choiceHeading), findsOneWidget);
      for (final option in ['Live', 'Every 15 min', 'Off']) {
        expect(find.text(option), findsWidgets);
      }
      // The longer cadences stay in the field.
      expect(find.text('Every hour'), findsNothing);

      await tester.tap(find.text('Every 15 min').last);
      await tester.pumpAndSettle();

      expect(find.text(_choiceHeading), findsNothing);
      expect(page.bridge.appPrefs['notify.background'], '900');
      expect(page.scheduled.last, 900);
    });

    testWidgets('closed on nothing, the cadence stays Off', (tester) async {
      final page = _Settings(tester, _vault());
      await page.open();
      await tester.tap(newTransactionsSwitch);
      await tester.pumpAndSettle();
      expect(find.text(_choiceHeading), findsOneWidget);

      await tester.tapAt(const Offset(200, 20));
      await tester.pumpAndSettle();

      expect(find.text(_choiceHeading), findsNothing);
      expect(page.bridge.preferences.notifyNewTx, isTrue);
      expect(page.bridge.appPrefs['notify.background'], isNull);
      expect(page.scheduled.where((seconds) => seconds > 0), isEmpty);
    });

    testWidgets('Live goes through its own explanation first', (tester) async {
      final page = _Settings(tester, _vault());
      await page.open();
      await tester.tap(newTransactionsSwitch);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Live').last);
      await tester.pumpAndSettle();

      expect(find.text('Turn on Live'), findsOneWidget);
      expect(page.bridge.appPrefs['notify.background'], isNull);
    });

    testWidgets('a refused permission puts no choice', (tester) async {
      final page = _Settings(tester, _vault());
      page.notices.granted = false;
      await page.open();
      await tester.tap(newTransactionsSwitch);
      await tester.pumpAndSettle();
      expect(find.text(_choiceHeading), findsNothing);
    });

    testWidgets('a cadence already chosen is kept, and asked nothing', (
      tester,
    ) async {
      final page = _Settings(
        tester,
        _vault(prefs: {'notify.background': '3600'}),
      );
      await page.open();
      await tester.tap(newTransactionsSwitch);
      await tester.pumpAndSettle();
      expect(find.text(_choiceHeading), findsNothing);
      expect(page.scheduled.last, 3600);
    });
  });

  group('under a periodic cadence, the settings say', () {
    Future<_Settings> open(
      WidgetTester tester, {
      String? lastCheck,
      FakeLivePlatform? platform,
      String cadence = '900',
    }) async {
      final page = _Settings(
        tester,
        _vault(
          prefs: {
            'notify.background': cadence,
            'notify.last_check': ?lastCheck,
          },
          preferences: _noticeOn,
        ),
        platform: platform,
      );
      await page.open();
      return page;
    }

    testWidgets('when the check last looked', (tester) async {
      await open(tester, lastCheck: _secondsAgo(const Duration(minutes: 12)));
      expect(find.text('Last background check: 12 min ago'), findsOneWidget);
    });

    testWidgets('that none has looked yet', (tester) async {
      await open(tester);
      expect(find.text('No background check yet'), findsOneWidget);
    });

    testWidgets('nothing of it under Live or Off', (tester) async {
      await open(tester, cadence: 'live');
      expect(find.textContaining('background check'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await open(tester, cadence: '0');
      expect(find.textContaining('background check'), findsNothing);
    });

    testWidgets('a restricted battery, with the way to the app page', (
      tester,
    ) async {
      final platform = FakeLivePlatform(batteryExempt: true)
        ..limit = BackgroundLimit.restricted;
      await open(tester, platform: platform);
      expect(
        find.text(
          'Battery use is restricted for Gerfaut, so background checks may '
          'not run at all.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Open app info'));
      await tester.pumpAndSettle();
      expect(platform.calls, contains('appSettings'));
    });

    testWidgets('an app seldom opened, fixed by the battery question', (
      tester,
    ) async {
      final platform = FakeLivePlatform()..limit = BackgroundLimit.rare;
      await open(tester, platform: platform);
      const line =
          'Android rarely runs background checks for apps you seldom open.';
      expect(find.text(line), findsOneWidget);

      await tester.tap(find.text('Fix'));
      await tester.pumpAndSettle();
      expect(platform.calls, contains('askBattery'));
      // Exempt now: the bucket no longer holds the check back.
      expect(find.text(line), findsNothing);
    });

    testWidgets('nothing in amber when the exemption already lifts it', (
      tester,
    ) async {
      final platform = FakeLivePlatform(batteryExempt: true)
        ..limit = BackgroundLimit.rare;
      await open(tester, platform: platform);
      expect(find.text('Fix'), findsNothing);
      expect(find.text('Open app info'), findsNothing);
    });
  });
}
