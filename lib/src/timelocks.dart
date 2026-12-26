// The timelock alerts on screen: which wallets have a path about to
// open, in which words, and the settings that decide it. The core reads
// the chain and the settings; nothing here works out what is near.

import 'dart:async';

import 'package:flutter/widgets.dart' show IconData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'disguise.dart';
import 'format.dart';
import 'models.dart';
import 'notifications.dart';
import 'state.dart';

// --- what is said ------------------------------------------------------

/// "Recovery opens in about 12 days", "Recovery is open": the words of
/// the core's notification. With [counted], for how many of the
/// wallet's coins, when not for all: "… for 1 of 2 coins". From an old
/// sync, with its date: "Recovery is open, last synced Dec 22, 2026".
String timelockSentence(TimelockAlert alert, {bool counted = false}) {
  final asOf = alert.stale ? ', last synced ${formatDate(alert.asOf)}' : '';
  final said = switch (alert.standing) {
    TimelockOpen() => '${alert.path} is open',
    TimelockClosing(:final until) =>
      '${alert.path} opens in ${roundedWait(until.remainingSeconds ?? 0)}',
  };
  if (!counted || alert.coins >= alert.of) return '$said$asOf';
  return '$said for ${alert.coins} of ${alert.of} coins$asOf';
}

/// A clock while the path is on its way, an open lock once it is there.
IconData timelockGlyph(TimelockAlert alert) => switch (alert.standing) {
  TimelockOpen() => LucideIcons.lockOpen,
  TimelockClosing() => LucideIcons.clock,
};

/// What brings a muted alert back.
String mutedSentence(MutedUntil until) => switch (until) {
  MutedUntilReminder(:final days) =>
    'Muted until the reminder ${reminderWords(days)} before it opens.',
  MutedUntilOpening() => 'Muted until the path opens.',
  MutedUntilAnotherCoin() => 'Muted until another coin gets near.',
};

/// "7 days", "1 day".
String reminderWords(int days) => '$days ${days == 1 ? 'day' : 'days'}';

/// "60 days", "1 008 blocks".
String thresholdWords(TimelockThreshold threshold) => switch (threshold.unit) {
  ThresholdUnit.days => reminderWords(threshold.value),
  ThresholdUnit.blocks => formatBlocks(threshold.value),
};

/// The alerts of its own a wallet comes back with from a backup, where
/// nothing on this device chose them.
String ownAlertsWords(WalletTimelockAlerts own) {
  if (!own.enabled) return 'Comes back with its timelock alerts off.';
  final chosen = [
    if (own.threshold case final threshold?)
      'under ${thresholdWords(threshold)}',
    if (own.paths case final paths?)
      paths == AlertPaths.recovery ? 'recovery only' : 'all paths',
  ];
  return 'Comes back with timelock alerts of its own: ${chosen.join(', ')}.';
}

// --- the settings ------------------------------------------------------

/// The timelock alerts of every wallet, as the screens show them: a
/// change shows at once, and goes back to what the vault holds when the
/// vault refuses it twice.
class TimelockSettingsNotifier extends Notifier<TimelockAlerts> {
  /// What the vault last said it holds.
  TimelockAlerts _stored = const TimelockAlerts();

  /// Follows the settings each time they are read, after a restore that
  /// brought others among them.
  @override
  TimelockAlerts build() => _stored =
      ref.watch(
        settingsProvider.select((settings) => settings.value?.timelockAlerts),
      ) ??
      const TimelockAlerts();

  /// Shows [change] and writes it after the writes on their way. What
  /// follows the threshold, the amber of the Policy page and of the
  /// coins, is read again with it.
  Future<Shown> offer(TimelockAlertsChange change) async {
    // Read before the change: shown, it may rebuild this notifier,
    // whose ref then waits for the rebuild.
    final bridge = ref.read(bridgeProvider);
    final writes = ref.read(vaultWritesProvider);
    final container = ref.container;
    state = change.applyTo(state);
    final shown = await writes.persist([
      for (final name in change.toJson().keys) 'timelock.$name',
    ], () async => _stored = await bridge.setTimelockSettings(change));
    // Overtaken, the newer change says where the setting stands.
    if (shown == Shown.overtaken || !ref.mounted) return shown;
    // Taken, the vault may have brought a value within its bounds;
    // refused, it holds the one from before.
    state = change.heldIn(_stored).applyTo(state);
    container.invalidate(settingsProvider);
    if (change.threshold != null) {
      container
        ..invalidate(policyProvider)
        ..invalidate(utxosProvider);
    }
    return shown;
  }
}

final timelockSettingsProvider =
    NotifierProvider<TimelockSettingsNotifier, TimelockAlerts>(
      TimelockSettingsNotifier.new,
    );

// --- the alerts --------------------------------------------------------

/// How often the alerts are read again while the app is on screen: a
/// deadline comes near without anything moving on the chain.
const Duration timelocksReadEvery = Duration(minutes: 5);

/// The wallets of the active network whose timelocks are near or open,
/// the most pressing first. Read again whenever the settings or the list
/// of wallets are, after every sync, and on its own clock. Empty, at no
/// cost, while nothing is asked for.
final timelockAlertsProvider = FutureProvider.autoDispose<List<TimelockAlert>>((
  ref,
) async {
  final bridge = ref.watch(bridgeProvider);
  if (ref.watch(appInFrontProvider)) {
    final again = Timer(timelocksReadEvery, ref.invalidateSelf);
    ref.onDispose(again.cancel);
  }
  // Both asked for before the first wait: once one of them changes, this
  // build is over and its ref may no longer be used.
  final settings = ref.watch(settingsProvider.future);
  final wallets = ref.watch(walletsProvider.future);
  final (read, _) = await (settings, wallets).wait;
  return bridge.timelockAlerts(read.activeNetwork);
});

/// The alert of one wallet, muted or not; null when it has none.
final timelockAlertProvider = Provider.autoDispose
    .family<TimelockAlert?, String>((ref, walletId) {
      final alerts = ref.watch(timelockAlertsProvider).value ?? const [];
      for (final alert in alerts) {
        if (alert.walletId == walletId) return alert;
      }
      return null;
    });

/// The ids of the wallets of the active network with a timelock.
final timelockWalletsProvider = FutureProvider.autoDispose<List<String>>((
  ref,
) async {
  final bridge = ref.watch(bridgeProvider);
  final settings = ref.watch(settingsProvider.future);
  final wallets = ref.watch(walletsProvider.future);
  final (read, _) = await (settings, wallets).wait;
  return bridge.walletsWithTimelocks(read.activeNetwork);
});

/// Those of them with no path named Recovery.
final walletsWithoutRecoveryProvider = FutureProvider.autoDispose<List<String>>(
  (ref) async {
    final bridge = ref.watch(bridgeProvider);
    final settings = ref.watch(settingsProvider.future);
    final wallets = ref.watch(walletsProvider.future);
    final (read, _) = await (settings, wallets).wait;
    return bridge.walletsWithoutRecovery(read.activeNetwork);
  },
);

// --- the notices of the open app ---------------------------------------

/// How often the timelocks due are said by an app or a live watch that
/// stays up, beyond every sync.
const Duration timelocksSaidEvery = Duration(hours: 1);

/// Says the timelocks due as the app comes on screen, then every hour
/// it stays there. The syncs say them too, as they end. Nothing while
/// the notice is off, nor before the app knows which face it wears.
class TimelockWatch extends Notifier<void> {
  @override
  void build() {
    if (!ref.watch(appInFrontProvider)) return;
    if (!ref.watch(notifyTimelocksProvider)) return;
    final face = ref.watch(disguiseProvider);
    if (!face.loaded || face.disguised) return;
    final timer = Timer.periodic(timelocksSaidEvery, (_) => _say());
    ref.onDispose(timer.cancel);
    scheduleMicrotask(() {
      if (timer.isActive) _say();
    });
  }

  void _say() => unawaited(ref.read(syncAnnouncerProvider).timelocks());
}

final timelockWatchProvider = NotifierProvider.autoDispose<TimelockWatch, void>(
  TimelockWatch.new,
);
