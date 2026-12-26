// The timelock alerts on screen: the words, the settings that ask for
// them, the line and the place of a wallet in the list, the note of the
// Policy page and its mute. What is posted is in
// timelock_notices_test.dart.

import 'dart:async';

import 'package:flutter/gestures.dart' show kLongPressTimeout, kPressTimeout;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gerfaut/app.dart';
import 'package:gerfaut/screens/backup_restore.dart';
import 'package:gerfaut/screens/home.dart';
import 'package:gerfaut/screens/policy.dart';
import 'package:gerfaut/screens/settings.dart';
import 'package:gerfaut/screens/settings/timelock_alerts_card.dart';
import 'package:gerfaut/src/bridge.dart';
import 'package:gerfaut/src/disguise.dart';
import 'package:gerfaut/src/format.dart';
import 'package:gerfaut/src/live.dart';
import 'package:gerfaut/src/models.dart';
import 'package:gerfaut/src/notifications.dart';
import 'package:gerfaut/src/state.dart';
import 'package:gerfaut/src/timelocks.dart';
import 'package:gerfaut/theme/tokens.dart';
import 'package:gerfaut/widgets/choice_group.dart';
import 'package:gerfaut/widgets/setting_switch.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'core_fixtures.dart';
import 'fakes.dart';
import 'notifications_test.dart' show FakeNotifications;

/// Three wallets, in the order their owner gave them.
List<WalletMeta> _wallets() => [
  makeMeta(id: 'w1', name: 'Cold storage'),
  makeMeta(id: 'w2', name: 'Spending'),
  makeMeta(id: 'w3', name: 'Inheritance'),
];

FakeBridge _vault({
  List<WalletMeta>? wallets,
  TimelockAlerts alerts = const TimelockAlerts(),
  Preferences preferences = kPreferences,
}) => FakeBridge(
  wallets: wallets ?? _wallets(),
  settings: Settings(
    preferences: preferences,
    activeNetwork: Network.mainnet,
    backends: const {},
    appPrefs: const {'onboarding.seen': '1'},
    timelockAlerts: alerts,
  ),
);

/// Shows [home] over [bridge], hydrated the way the app is at start.
Future<ProviderContainer> _open(
  WidgetTester tester,
  FakeBridge bridge,
  Widget home, {
  Size size = const Size(400, 3200),
  double textScale = 1,
  FakeNotifications? notifications,
  bool disguised = false,
  bool settle = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    ProviderScope(
      retry: noRetry,
      overrides: [
        bridgeProvider.overrideWithValue(bridge),
        notificationServiceProvider.overrideWithValue(
          notifications ?? FakeNotifications(),
        ),
        backgroundSchedulerProvider.overrideWithValue((seconds) async {}),
        livePlatformProvider.overrideWithValue(FakeLivePlatform()),
        disguiseServiceProvider.overrideWithValue(
          FakeDisguise(disguised: disguised),
        ),
      ],
      child: MaterialApp(
        theme: themeFrom(GerfautTokens.light, Brightness.light),
        home: home,
      ),
    ),
  );
  final container = ProviderScope.containerOf(
    tester.element(find.byType(MaterialApp)),
  );
  container
      .read(preferencesProvider.notifier)
      .hydrate(bridge.settings.preferences);
  if (settle) await tester.pumpAndSettle();
  return container;
}

const _page = SettingsScreen(section: SettingsSection.notifications);

/// The switch named [title], in the card of the timelock alerts.
Finder _switch(String title) => find.descendant(
  of: find.descendant(
    of: find.byType(TimelockAlertsCard),
    matching: find.widgetWithText(SettingSwitch, title),
  ),
  matching: find.byType(GerfautSwitch),
);

bool _isOn(WidgetTester tester, String title) =>
    tester.widget<GerfautSwitch>(_switch(title)).value;

Finder _box(String days) => find.descendant(
  of: find.ancestor(of: find.text(days), matching: find.byType(InkWell)).first,
  matching: find.byType(Checkbox),
);

/// The number of the threshold of the settings, the first of the card.
Finder get _number => find
    .descendant(
      of: find.byType(ThresholdField).first,
      matching: find.byType(EditableText),
    )
    .first;

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(_number, text);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

String _typed(WidgetTester tester) =>
    tester.widget<EditableText>(_number).controller.text;

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Picks [choice] for the wallet called [name].
Future<void> _follow(WidgetTester tester, String name, String choice) async {
  final current = find.bySemanticsLabel(RegExp('Timelock alerts of $name'));
  await _tap(tester, current.first);
  await tester.tap(find.text(choice).last);
  await tester.pumpAndSettle();
}

double _top(WidgetTester tester, String text) =>
    tester.getTopLeft(find.text(text)).dy;

Future<void> _drag(WidgetTester tester, String name, double by) async {
  final from = tester.getCenter(find.text(name));
  final gesture = await tester.startGesture(from);
  await tester.pump(kLongPressTimeout + kPressTimeout);
  await tester.pumpAndSettle();
  await gesture.moveTo(from + Offset(0, by.sign * 30));
  await tester.pumpAndSettle();
  await gesture.moveTo(from + Offset(0, by));
  await tester.pumpAndSettle();
  await gesture.up();
  await tester.pumpAndSettle();
}

const _marked = TimelockAlerts(badge: true);
const _raised = TimelockAlerts(onTop: true);

void main() {
  group('the words', () {
    test('are those of the notification, coins counted', () {
      final alert = TimelockAlert.fromJson(
        coreCases('TimelockAlert')['closing'] as Map<String, dynamic>,
      );
      final notice = TxNotice.fromJson(
        coreCases('Notice')['timelock'] as Map<String, dynamic>,
      );
      expect(timelockSentence(alert, counted: true), notice.body);
      expect(timelockSentence(alert), 'Recovery opens in about 12 days');
      expect(
        timelockSentence(
          makeTimelockAlert('w1', standing: const TimelockOpen()),
          counted: true,
        ),
        'Recovery is open',
      );
    });

    test('round a wait as the core does', () {
      for (final (seconds, words) in const [
        (0, 'under a minute'),
        (59, 'under a minute'),
        (60, 'about 1 minute'),
        (3599, 'about 59 minutes'),
        (3600, 'about 1 hour'),
        (5400, 'about 2 hours'),
        (84599, 'about 23 hours'),
        // Twenty-four hours are said as a day.
        (84600, 'about 1 day'),
        (129599, 'about 1 day'),
        (129600, 'about 2 days'),
        (1036800, 'about 12 days'),
      ]) {
        expect(roundedWait(seconds), words, reason: '$seconds s');
      }
    });

    test('of a mute say what ends it', () {
      expect(
        mutedSentence(const MutedUntilReminder(7)),
        'Muted until the reminder 7 days before it opens.',
      );
      expect(
        mutedSentence(const MutedUntilReminder(1)),
        'Muted until the reminder 1 day before it opens.',
      );
      expect(
        mutedSentence(const MutedUntilOpening()),
        'Muted until the path opens.',
      );
      expect(
        mutedSentence(const MutedUntilAnotherCoin()),
        'Muted until another coin gets near.',
      );
    });
  });

  test('another unit keeps the wait, within its bounds', () {
    expect(
      const TimelockThreshold.days(30).inUnit(ThresholdUnit.blocks),
      const TimelockThreshold.blocks(4320),
    );
    expect(
      const TimelockThreshold.days(730).inUnit(ThresholdUnit.blocks),
      const TimelockThreshold.blocks(105120),
    );
    expect(
      const TimelockThreshold.blocks(1).inUnit(ThresholdUnit.days),
      const TimelockThreshold.days(1),
    );
  });

  test('the reminders listed are those the threshold reaches', () {
    List<int> under(TimelockThreshold threshold, [List<int> set = const []]) =>
        listedReminders(TimelockAlerts(threshold: threshold, reminders: set));
    expect(under(const TimelockThreshold.days(30)), [14, 7, 3, 1]);
    expect(under(const TimelockThreshold.days(31)), [30, 14, 7, 3, 1]);
    expect(under(const TimelockThreshold.blocks(1008)), [3, 1]);
    expect(under(const TimelockThreshold.days(1)), isEmpty);
    // One set from the other app is shown, or could not be unset.
    expect(under(const TimelockThreshold.days(30), [21]), [21, 14, 7, 3, 1]);
  });

  test('the reminders reach as far as the furthest threshold in use', () {
    List<int> beside(WalletTimelockAlerts own) =>
        listedReminders(const TimelockAlerts(), [own]);
    expect(
      beside(
        const WalletTimelockAlerts(threshold: TimelockThreshold.days(120)),
      ),
      [90, 30, 14, 7, 3, 1],
    );
    expect(
      beside(
        const WalletTimelockAlerts(threshold: TimelockThreshold.blocks(8640)),
      ),
      [30, 14, 7, 3, 1],
    );
    // Nearer than the settings', its own changes nothing, and neither
    // does one of a wallet that is off or follows the settings.
    for (final own in const [
      WalletTimelockAlerts(threshold: TimelockThreshold.days(5)),
      WalletTimelockAlerts(
        enabled: false,
        threshold: TimelockThreshold.days(120),
      ),
      WalletTimelockAlerts(),
    ]) {
      expect(beside(own), [14, 7, 3, 1]);
    }
  });

  group('the settings', () {
    test('hold the default of the core until asked otherwise', () {
      final settings = Settings.fromJson({
        'active_network': 'mainnet',
        'backends': <String, dynamic>{},
        'app_prefs': <String, dynamic>{},
        'preferences': coreCases('Preferences')['default'],
      });
      expect(
        settings.timelockAlerts,
        TimelockAlerts.fromJson(
          coreCases('TimelockAlerts')['default'] as Map<String, dynamic>,
        ),
      );
      expect(settings.timelockAlerts.badge, isFalse);
      expect(settings.timelockAlerts.onTop, isFalse);
      expect(settings.timelockAlerts.reminders, isEmpty);
      expect(settings.preferences.notifyTimelocks, isFalse);
    });

    testWidgets('are all off, the threshold alone in reach', (tester) async {
      final bridge = _vault();
      await _open(tester, bridge, _page);
      for (final title in const [
        'Notify me',
        'Mark in the wallet list',
        'Move to the top of the list',
      ]) {
        expect(_isOn(tester, title), isFalse, reason: title);
      }
      expect(_typed(tester), '30');
      // Nothing tells of a path: which ones waits for something to.
      await _tap(tester, find.text('Recovery only'));
      expect(bridge.timelockChanges, isEmpty);
      expect(tester.widget<Checkbox>(_box('7 days')).onChanged, isNull);
    });

    testWidgets('each switch writes its own setting, and back', (tester) async {
      final bridge = _vault();
      await _open(tester, bridge, _page);

      await _tap(tester, _switch('Mark in the wallet list'));
      expect(_isOn(tester, 'Mark in the wallet list'), isTrue);
      await _tap(tester, _switch('Move to the top of the list'));
      expect(_isOn(tester, 'Move to the top of the list'), isTrue);
      await _tap(tester, find.text('Recovery only'));
      expect(bridge.timelockChanges.map((change) => change.toJson()), [
        {'badge': true},
        {'on_top': true},
        {'paths': 'recovery'},
      ]);

      await _tap(tester, find.text('All'));
      await _tap(tester, _switch('Move to the top of the list'));
      await _tap(tester, _switch('Mark in the wallet list'));
      expect(bridge.settings.timelockAlerts, const TimelockAlerts());
      expect(bridge.settings.preferences.notifyTimelocks, isFalse);
    });

    testWidgets('the notice asks the system, then what looks for it', (
      tester,
    ) async {
      final bridge = _vault();
      final notifications = FakeNotifications();
      await _open(tester, bridge, _page, notifications: notifications);

      await _tap(tester, _switch('Notify me'));

      expect(notifications.permissionAsks, 1);
      expect(bridge.settings.preferences.notifyTimelocks, isTrue);
      expect(bridge.settings.preferences.notifyNewTx, isFalse);
      expect(find.text('Check while Gerfaut is closed?'), findsOneWidget);
    });

    testWidgets('a notice the system refuses stays off', (tester) async {
      final bridge = _vault();
      await _open(
        tester,
        bridge,
        _page,
        notifications: FakeNotifications(granted: false),
      );
      await _tap(tester, _switch('Notify me'));
      expect(_isOn(tester, 'Notify me'), isFalse);
      expect(bridge.settings.preferences.notifyTimelocks, isFalse);
    });

    testWidgets('under the disguise, the notice cannot be turned on', (
      tester,
    ) async {
      final bridge = _vault(
        preferences: kPreferences.copyWith(notifyTimelocks: true),
      );
      final container = await _open(tester, bridge, _page, disguised: true);
      container.read(disguiseProvider);
      await tester.pumpAndSettle();
      expect(
        tester.widget<GerfautSwitch>(_switch('Notify me')).onChanged,
        isNull,
      );
      expect(_isOn(tester, 'Notify me'), isFalse);
    });

    testWidgets('a vault that refuses puts the setting back, and says so', (
      tester,
    ) async {
      final bridge = _vault();
      bridge.onSetTimelockSettings = (_) =>
          throw const BridgeException('vault_locked', 'the vault is locked');
      await _open(tester, bridge, _page);

      await _tap(tester, _switch('Mark in the wallet list'));
      expect(_isOn(tester, 'Mark in the wallet list'), isFalse);
      expect(find.text('The setting could not be saved.'), findsOneWidget);
      await _type(tester, '60');
      expect(_typed(tester), '30');

      // Gone with the next change that goes through.
      bridge.onSetTimelockSettings = null;
      await _tap(tester, _switch('Mark in the wallet list'));
      expect(_isOn(tester, 'Mark in the wallet list'), isTrue);
      expect(find.text('The setting could not be saved.'), findsNothing);
    });

    testWidgets('the threshold takes 1 to 730 days, 1 to 105,120 blocks', (
      tester,
    ) async {
      final bridge = _vault();
      await _open(tester, bridge, _page);

      for (final refused in const ['0', '731', '']) {
        await _type(tester, refused);
        expect(_typed(tester), '30', reason: 'typed "$refused"');
      }
      expect(bridge.timelockChanges, isEmpty);
      for (final taken in const [1, 730]) {
        await _type(tester, '$taken');
        expect(
          bridge.settings.timelockAlerts.threshold,
          TimelockThreshold.days(taken),
        );
      }

      await _type(tester, '30');
      await _tap(tester, find.text('blocks'));
      expect(_typed(tester), '4320');
      await _type(tester, '105121');
      expect(_typed(tester), '4320');
      await _type(tester, '105120');
      expect(
        bridge.settings.timelockAlerts.threshold,
        const TimelockThreshold.blocks(105120),
      );
    });

    testWidgets('another threshold reads the policy and the coins again', (
      tester,
    ) async {
      final bridge = _vault();
      final container = await _open(tester, bridge, _page);
      container
        ..listen(policyProvider('w1'), (_, _) {})
        ..listen(utxosProvider('w1'), (_, _) {});
      await tester.pumpAndSettle();
      final policy = container.read(policyProvider('w1')).value;
      final coins = container.read(utxosProvider('w1')).value;
      expect(policy, isNotNull);
      expect(coins, isNotNull);

      bridge.policies['w1'] = makePolicy(coins: 3);
      await _tap(tester, _switch('Mark in the wallet list'));
      expect(container.read(policyProvider('w1')).value, same(policy));

      await _type(tester, '60');
      expect(container.read(policyProvider('w1')).value, isNot(same(policy)));
      expect(container.read(utxosProvider('w1')).value, isNot(same(coins)));
    });

    testWidgets('the reminders on offer follow the threshold', (tester) async {
      final bridge = _vault(
        preferences: kPreferences.copyWith(notifyTimelocks: true),
      );
      await _open(tester, bridge, _page);
      expect(find.text('14 days'), findsOneWidget);
      expect(find.text('30 days'), findsNothing);

      await _tap(tester, _box('1 day'));
      await _tap(tester, _box('7 days'));
      // Furthest first, whatever the order they were ticked in.
      expect(bridge.settings.timelockAlerts.reminders, [7, 1]);
      await _tap(tester, _box('1 day'));
      expect(bridge.settings.timelockAlerts.reminders, [7]);

      await _type(tester, '60');
      expect(find.text('30 days'), findsOneWidget);
      await _type(tester, '7');
      expect(find.text('7 days'), findsNothing);
      expect(find.text('3 days'), findsOneWidget);
    });

    testWidgets('a wallet with its own threshold brings its reminders', (
      tester,
    ) async {
      final bridge = _vault(
        wallets: [
          makeMeta(
            id: 'w1',
            name: 'Cold storage',
            timelockAlerts: const WalletTimelockAlerts(
              threshold: TimelockThreshold.days(60),
            ),
          ),
        ],
      )..timelocked = {'w1'};
      await _open(tester, bridge, _page);
      expect(find.text('30 days'), findsOneWidget);
      expect(find.text('90 days'), findsNothing);
    });

    testWidgets('a wallet with no path named Recovery says it gets no alert, '
        'while it follows that path', (tester) async {
      const words =
          'No path of this wallet is named Recovery, so it gets no alert.';
      final bridge =
          _vault(
              alerts: const TimelockAlerts(
                badge: true,
                paths: AlertPaths.recovery,
              ),
            )
            ..timelocked = {'w1', 'w3'}
            ..withoutRecovery = {'w3'};
      await _open(tester, bridge, _page);
      expect(find.text(words), findsOneWidget);
      expect(_top(tester, words), greaterThan(_top(tester, 'Inheritance')));
      // A screen reader comes to it there, not with the rest of the card.
      expect(find.bySemanticsLabel(words), findsOneWidget);
      await _follow(tester, 'Inheritance', 'Off');
      expect(find.text(words), findsNothing);
      await _follow(tester, 'Inheritance', 'Same as above');
      expect(find.text(words), findsOneWidget);
      // Nothing asked for, there is no alert to miss.
      await _tap(tester, _switch('Mark in the wallet list'));
      expect(find.text(words), findsNothing);
    });

    testWidgets('a wallet leaves them for its own, and comes back', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final bridge = _vault(alerts: _marked)..timelocked = {'w1', 'w3'};
      await _open(tester, bridge, _page);
      // The wallets with a timelock, and no other.
      expect(find.text('Cold storage'), findsOneWidget);
      expect(find.text('Inheritance'), findsOneWidget);
      expect(find.text('Spending'), findsNothing);
      expect(find.text('Same as above'), findsNWidgets(2));

      await _follow(tester, 'Inheritance', 'Its own settings');
      WalletTimelockAlerts held() =>
          bridge.wallets.firstWhere((w) => w.id == 'w3').timelockAlerts;
      expect(
        held(),
        const WalletTimelockAlerts(
          threshold: TimelockThreshold.days(30),
          paths: AlertPaths.all,
        ),
      );
      // Its own fields, below: they write to it alone.
      expect(find.byType(ThresholdField), findsNWidgets(2));
      final own = find.descendant(
        of: find.byType(ThresholdField).last,
        matching: find.byType(EditableText),
      );
      await tester.enterText(own, '90');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Recovery only').last);
      expect(
        held(),
        const WalletTimelockAlerts(
          threshold: TimelockThreshold.days(90),
          paths: AlertPaths.recovery,
        ),
      );
      expect(bridge.timelockChanges, isEmpty);

      await _follow(tester, 'Inheritance', 'Off');
      expect(held(), const WalletTimelockAlerts(enabled: false));
      expect(find.byType(ThresholdField), findsOneWidget);
      await _follow(tester, 'Inheritance', 'Same as above');
      expect(held(), const WalletTimelockAlerts());
      semantics.dispose();
    });

    testWidgets('a wallet the vault refuses goes back, and says why', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final bridge = _vault()..timelocked = {'w1'};
      bridge.onSetWalletTimelockAlerts = (_, _) =>
          throw const BridgeException('vault_locked', 'the vault is locked');
      await _open(tester, bridge, _page);
      await _follow(tester, 'Cold storage', 'Off');
      expect(find.text('Same as above'), findsOneWidget);
      expect(find.text('The vault is locked.'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('no wallet with a timelock is said, and so is no answer', (
      tester,
    ) async {
      const none = 'No wallet on this network has a timelock.';
      final bridge = _vault();
      bridge.onWalletsWithTimelocks = () =>
          throw const BridgeException('vault_locked', 'the vault is locked');
      final container = await _open(tester, bridge, _page);
      expect(find.text(none), findsNothing);
      expect(find.text('The wallets could not be loaded.'), findsOneWidget);
      expect(find.text('The vault is locked.'), findsOneWidget);

      bridge.onWalletsWithTimelocks = null;
      container.invalidate(timelockWalletsProvider);
      await tester.pumpAndSettle();
      expect(find.text(none), findsOneWidget);
    });

    for (final scale in const [1.0, 2.0]) {
      testWidgets('fit a narrow phone, text at ${scale * 100} %', (
        tester,
      ) async {
        final bridge = _vault(
          alerts: const TimelockAlerts(
            threshold: TimelockThreshold.blocks(105120),
            badge: true,
            reminders: [90, 7],
          ),
          preferences: kPreferences.copyWith(notifyTimelocks: true),
          wallets: [
            makeMeta(
              name: 'The inheritance of the whole family, in one place',
              timelockAlerts: const WalletTimelockAlerts(
                threshold: TimelockThreshold.blocks(105120),
                paths: AlertPaths.recovery,
              ),
            ),
          ],
        )..timelocked = {'w1'};
        await _open(
          tester,
          bridge,
          const Scaffold(
            body: SingleChildScrollView(
              padding: EdgeInsets.all(16),
              child: TimelockAlertsCard(),
            ),
          ),
          size: const Size(360, 4000),
          textScale: scale,
        );
        expect(tester.takeException(), isNull);
        expect(find.byType(ChoiceGroup<AlertPaths>), findsNWidgets(2));
      });
    }

    testWidgets('give a finger its room and a reader its words', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final bridge = _vault(
        alerts: _marked,
        preferences: kPreferences.copyWith(notifyTimelocks: true),
      )..timelocked = {'w1'};
      await _open(
        tester,
        bridge,
        const Scaffold(
          body: SingleChildScrollView(child: TimelockAlertsCard()),
        ),
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      expect(
        tester.getSemantics(_box('7 days')),
        isSemantics(label: '7 days', hasCheckedState: true, isChecked: false),
      );
      semantics.dispose();
    });
  });

  group('the wallet list', () {
    testWidgets('marks nothing and moves nothing by default', (tester) async {
      final bridge = _vault()..timelocksNear = [makeTimelockAlert('w3')];
      await _open(tester, bridge, const HomeScreen());
      expect(find.textContaining('opens in'), findsNothing);
      expect(_top(tester, 'Cold storage'), lessThan(_top(tester, 'Spending')));
      expect(_top(tester, 'Spending'), lessThan(_top(tester, 'Inheritance')));
    });

    testWidgets('says the time left on the card, or that the path is open', (
      tester,
    ) async {
      final bridge = _vault(alerts: _marked)
        ..timelocksNear = [
          makeTimelockAlert('w1', coins: 1, of: 2),
          makeTimelockAlert('w3', standing: const TimelockOpen()),
        ];
      await _open(tester, bridge, const HomeScreen());
      // Short here: the coins are counted on the Policy page.
      expect(find.text('Recovery opens in about 12 days'), findsOneWidget);
      expect(find.text('Recovery is open'), findsOneWidget);
      // Never by the colour alone.
      expect(find.byIcon(LucideIcons.clock), findsOneWidget);
      expect(find.byIcon(LucideIcons.lockOpen), findsOneWidget);
      // Marked, not moved.
      expect(_top(tester, 'Spending'), lessThan(_top(tester, 'Inheritance')));
    });

    testWidgets('dates an alert read from an old sync', (tester) async {
      final bridge = _vault(alerts: _marked)
        ..timelocksNear = [makeTimelockAlert('w1', stale: true)];
      await _open(tester, bridge, const HomeScreen());
      final day = formatDate(1750000000);
      expect(
        find.text('Recovery opens in about 12 days, last synced $day'),
        findsOneWidget,
      );
    });

    testWidgets('a muted alert neither marks nor moves', (tester) async {
      final bridge =
          _vault(alerts: const TimelockAlerts(badge: true, onTop: true))
            ..timelocksNear = [
              makeTimelockAlert('w3', muted: const MutedUntilOpening()),
            ];
      await _open(tester, bridge, const HomeScreen());
      expect(find.textContaining('opens in'), findsNothing);
      expect(_top(tester, 'Spending'), lessThan(_top(tester, 'Inheritance')));
    });

    testWidgets('a wallet moved up leaves the order of the vault alone', (
      tester,
    ) async {
      final bridge = _vault(alerts: _raised)
        ..timelocksNear = [makeTimelockAlert('w3')];
      final container = await _open(tester, bridge, const HomeScreen());
      double top(String name) => _top(tester, name);
      expect(top('Inheritance'), lessThan(top('Cold storage')));
      expect(top('Cold storage'), lessThan(top('Spending')));
      expect(bridge.reorderCalls, isEmpty);

      // The two others swap: only they are sent, and it keeps its slot.
      final pitch = top('Spending') - top('Cold storage');
      await _drag(tester, 'Cold storage', pitch * 0.75);
      expect(bridge.reorderCalls, [
        ['w2', 'w1'],
      ]);
      expect(bridge.wallets.map((w) => w.id), ['w2', 'w1', 'w3']);
      expect(top('Inheritance'), lessThan(top('Spending')));
      expect(top('Spending'), lessThan(top('Cold storage')));

      // It does not move by hand.
      await _drag(tester, 'Inheritance', pitch * 1.5);
      expect(bridge.reorderCalls, hasLength(1));
      expect(top('Inheritance'), lessThan(top('Spending')));

      // The alert over, it is back where its owner put it.
      bridge.timelocksNear = [];
      container.invalidate(timelockAlertsProvider);
      await tester.pumpAndSettle();
      expect(top('Cold storage'), lessThan(top('Inheritance')));
      expect(bridge.wallets.map((w) => w.id), ['w2', 'w1', 'w3']);
    });

    testWidgets('waits for the alerts that would move it, and only then', (
      tester,
    ) async {
      final gate = Completer<void>();
      final bridge = _vault(alerts: _raised)
        ..timelocksNear = [makeTimelockAlert('w3')]
        ..timelockGate = gate;
      await _open(tester, bridge, const HomeScreen(), settle: false);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Cold storage'), findsNothing);
      gate.complete();
      await tester.pumpAndSettle();
      expect(
        _top(tester, 'Inheritance'),
        lessThan(_top(tester, 'Cold storage')),
      );

      // Asked for nothing, it waits for nothing.
      final idle = _vault()..timelockGate = Completer<void>();
      await tester.pumpWidget(const SizedBox.shrink());
      await _open(tester, idle, const HomeScreen(), settle: false);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Cold storage'), findsOneWidget);
    });

    testWidgets('reads them again after a sync, and as time goes by', (
      tester,
    ) async {
      final bridge = _vault(alerts: _marked);
      final container = await _open(tester, bridge, const HomeScreen());
      expect(find.textContaining('opens in'), findsNothing);

      // A sync reads the list of wallets again when it ends.
      bridge.timelocksNear = [makeTimelockAlert('w1')];
      container.invalidate(walletsProvider);
      await tester.pumpAndSettle();
      expect(find.text('Recovery opens in about 12 days'), findsOneWidget);

      bridge.timelocksNear = [makeTimelockAlert('w1', days: 11)];
      await tester.pump(timelocksReadEvery);
      await tester.pumpAndSettle();
      expect(find.text('Recovery opens in about 11 days'), findsOneWidget);

      // Off screen, nothing is read on the clock.
      container.read(appInFrontProvider.notifier).put(false);
      await tester.pumpAndSettle();
      final reads = bridge.timelockReads;
      await tester.pump(timelocksReadEvery * 3);
      expect(bridge.timelockReads, reads);
    });

    for (final scale in const [1.0, 2.0]) {
      testWidgets('fits a narrow phone, text at ${scale * 100} %', (
        tester,
      ) async {
        final bridge =
            _vault(alerts: const TimelockAlerts(badge: true, onTop: true))
              ..timelocksNear = [
                makeTimelockAlert('w3', path: 'Second recovery, 2 of 3'),
              ];
        await _open(
          tester,
          bridge,
          const HomeScreen(),
          size: const Size(360, 2400),
          textScale: scale,
        );
        expect(tester.takeException(), isNull);
        expect(find.textContaining('opens in about 12 days'), findsOneWidget);
      });
    }
  });

  group('the Policy page', () {
    const page = PolicyScreen(walletId: 'w1');

    testWidgets('says nothing of a timelock no alert is asked for', (
      tester,
    ) async {
      final bridge = _vault()..timelocksNear = [makeTimelockAlert('w1')];
      await _open(tester, bridge, page);
      expect(find.text('Mute'), findsNothing);
    });

    for (final (until, sentence) in const [
      (
        MutedUntilReminder(7),
        'Muted until the reminder 7 days before it opens.',
      ),
      (MutedUntilOpening(), 'Muted until the path opens.'),
      (MutedUntilAnotherCoin(), 'Muted until another coin gets near.'),
    ]) {
      testWidgets('mutes the alert: $sentence', (tester) async {
        final bridge = _vault(alerts: _marked)
          ..timelocksNear = [makeTimelockAlert('w1', coins: 1, of: 2)]
          ..muteLasts = until;
        await _open(tester, bridge, page);
        const said = 'Recovery opens in about 12 days for 1 of 2 coins.';
        expect(find.text(said), findsOneWidget);

        await _tap(tester, find.text('Mute'));
        expect(bridge.muteCalls, [(id: 'w1', muted: true)]);
        expect(find.text(said), findsNothing);
        expect(find.text(sentence), findsOneWidget);

        await _tap(tester, find.text('Unmute'));
        expect(bridge.muteCalls.last, (id: 'w1', muted: false));
        expect(find.text(said), findsOneWidget);
        expect(find.text(sentence), findsNothing);
      });
    }

    testWidgets('a mute the vault refuses leaves the alert, and says why', (
      tester,
    ) async {
      final bridge = _vault(alerts: _marked)
        ..timelocksNear = [makeTimelockAlert('w1')]
        ..onMuteTimelockAlert = (_, _) =>
            throw const BridgeException('vault_locked', 'the vault is locked');
      await _open(tester, bridge, page);
      await _tap(tester, find.text('Mute'));
      expect(find.text('Mute'), findsOneWidget);
      expect(find.text('Unmute'), findsNothing);
      expect(find.text('The vault is locked.'), findsOneWidget);
    });

    for (final muted in const [null, MutedUntilReminder(7)]) {
      testWidgets('fits a narrow phone at twice the text, '
          '${muted == null ? 'said' : 'muted'}', (tester) async {
        final bridge = _vault(alerts: _marked)
          ..timelocksNear = [
            makeTimelockAlert('w1', coins: 1, of: 2, muted: muted),
          ];
        await _open(
          tester,
          bridge,
          page,
          size: const Size(360, 3200),
          textScale: 2,
        );
        expect(tester.takeException(), isNull);
        expect(find.text(muted == null ? 'Mute' : 'Unmute'), findsOneWidget);
      });
    }
  });

  test('a restore names what it would set, and leaves out what stays off', () {
    expect(restoredAlertLines(const TimelockAlerts()), [
      'Near means less than 30 days',
      'Paths: All',
    ]);
    expect(
      restoredAlertLines(
        TimelockAlerts.fromJson(
          coreCases('TimelockAlerts')['chosen'] as Map<String, dynamic>,
        ),
      ),
      [
        'Near means less than 60 days',
        'Paths: Recovery only',
        'Mark in the wallet list',
        'Move to the top of the list',
        'Reminders: 30 days, 7 days, 1 day',
      ],
    );
  });
}
