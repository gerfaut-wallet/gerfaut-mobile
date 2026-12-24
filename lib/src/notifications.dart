// Local notifications: what Gerfaut says when a sync finds a
// transaction it had not seen, or when a timelock gets near. Composed by
// the core, posted by the platform, and sent nowhere: the only traffic
// is the sync itself.

import 'dart:async';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'background.dart';
import 'bridge.dart';
import 'disguise.dart';
import 'live.dart';
import 'models.dart';
import 'state.dart';
import 'prefs.dart';
import 'timelocks.dart';

/// Posts notifications on this device. Widget tests substitute a
/// recording fake so no test ever reaches the platform.
abstract class NotificationService {
  Future<void> init();

  /// Asks the system for leave to notify. Android from 13 on puts the
  /// question to the user; earlier Androids answer for them.
  Future<bool> requestPermission();

  /// Posts a notification, replacing the one already up under [id].
  /// [walletId] marks the wallet it is about, so [cancelForWallet] can
  /// find it again; a line that names no wallet carries none.
  Future<void> show(int id, String title, String body, {String? walletId});

  /// Whether what is posted reaches the user right now: the app's
  /// notifications allowed, and the one channel it posts on not silenced.
  /// Both are changed in the system settings, behind the app's back.
  Future<bool> deliverable();

  /// Takes every notification the app has posted off the screen.
  Future<void> cancelAll();

  /// Takes off the screen the notifications posted for [walletId], and
  /// only those: a removed wallet must not stay named on the lock screen.
  Future<void> cancelForWallet(String walletId);

  /// Takes off the screen the notifications that tell an amount, and
  /// only those: posted before balances were hidden, they would go on
  /// showing one.
  Future<void> cancelAmounts();
}

/// An amount as the core writes it in a notice, in either unit.
final RegExp _amountTold = RegExp(r'\d (BTC|sats)\b');

/// The one channel Gerfaut posts on, transactions and timelocks alike;
/// the user tunes or silences it from the system settings. One, so that
/// a single line in the settings says when nothing gets through, and
/// Live waits for a single answer. Its id is from before the timelocks:
/// another would leave behind what the user set on this one. The name is
/// updated in place, and is the one LiveService.kt gives it.
const String transactionsChannelId = 'transactions';
const String _transactionsChannelName = 'Transactions and timelocks';

/// The wallets the user opens by tapping one of the app's notices.
///
/// What comes out is only a claim: on Android another app can start
/// Gerfaut with an intent shaped like a tap. Whoever acts on it opens
/// the wallet only behind the lock, never under the disguise, and only
/// when it is one the vault lists on the active network.
abstract class NotificationTaps {
  /// The wallet of the notice whose tap started the app, if one did.
  /// Answered once: asked again, it says none.
  Future<String?> launchTap();

  /// The wallet of each notice tapped while the app runs.
  Stream<String> get taps;
}

/// For a platform, or a test, where nothing is ever tapped.
class NoNotificationTaps implements NotificationTaps {
  const NoNotificationTaps();

  @override
  Future<String?> launchTap() async => null;

  @override
  Stream<String> get taps => const Stream.empty();
}

/// The shape of a wallet id: the core hands out UUIDs. Anything else a
/// tap carries is not one of ours, and is dropped before it is looked
/// up.
final RegExp _walletIdShape = RegExp(r'^[0-9A-Za-z-]{1,64}$');

/// The wallet a tap on a notice names, when the response is a tap on the
/// notice itself and its payload has a wallet's shape.
String? tappedWallet(NotificationResponse response) {
  if (response.notificationResponseType !=
      NotificationResponseType.selectedNotification) {
    return null;
  }
  final payload = response.payload;
  if (payload == null || !_walletIdShape.hasMatch(payload)) return null;
  return payload;
}

/// The service of the real app, on flutter_local_notifications.
class LocalNotificationService
    implements NotificationService, NotificationTaps {
  LocalNotificationService([FlutterLocalNotificationsPlugin? plugin])
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  bool _ready = false;
  final StreamController<String> _taps = StreamController.broadcast();

  void _tapped(NotificationResponse response) {
    final wallet = tappedWallet(response);
    if (wallet != null) _taps.add(wallet);
  }

  @override
  Stream<String> get taps => _taps.stream;

  /// The intent that started the activity keeps the tap for as long as
  /// the activity lives: it is handed out once, or a gate built again
  /// would open the wallet again.
  bool _launchTaken = false;

  @override
  Future<String?> launchTap() async {
    if (_launchTaken) return null;
    _launchTaken = true;
    await init();
    final details = await _plugin.getNotificationAppLaunchDetails();
    final response = details?.notificationResponse;
    if (details == null || !details.didNotificationLaunchApp) return null;
    return response == null ? null : tappedWallet(response);
  }

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  @override
  Future<void> init() async {
    if (_ready) return;
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@drawable/ic_notification'),
      ),
      // A tap while the app runs; the one that started it is asked
      // for by [launchTap].
      onDidReceiveNotificationResponse: _tapped,
    );
    await _android?.createNotificationChannel(
      const AndroidNotificationChannel(
        transactionsChannelId,
        _transactionsChannelName,
        importance: Importance.defaultImportance,
      ),
    );
    _ready = true;
  }

  @override
  Future<bool> requestPermission() async {
    await init();
    final android = _android;
    if (android == null) return true;
    // Before Android 13 there is no question to put: the answer is
    // whatever the user set for the app, on unless they turned it off.
    return await android.requestNotificationsPermission() ??
        await android.areNotificationsEnabled() ??
        true;
  }

  @override
  Future<bool> deliverable() async {
    await init();
    final android = _android;
    if (android == null) return true;
    if (await android.areNotificationsEnabled() == false) return false;
    final channels = await android.getNotificationChannels() ?? const [];
    for (final channel in channels) {
      if (channel.id == transactionsChannelId) {
        return channel.importance != Importance.none;
      }
    }
    return true;
  }

  @override
  Future<void> show(
    int id,
    String title,
    String body, {
    String? walletId,
  }) async {
    await init();
    await _plugin.show(
      id: id,
      title: title,
      body: body,
      // The payload says which wallet a tap opens, the tag which
      // notifications are the wallet's: the wallet is set on both.
      payload: walletId,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          transactionsChannelId,
          _transactionsChannelName,
          importance: Importance.defaultImportance,
          tag: walletId,
          // Private: on a phone set to hide sensitive content on its
          // lock screen, only the app's name shows there. On one set to
          // show everything, the text shows as written, which is why
          // it names no wallet and no amount once the user says so,
          // and carries no amount while balances are hidden.
          visibility: NotificationVisibility.private,
        ),
      ),
    );
  }

  /// Every notification of the app, whichever isolate posted it. Not
  /// the one of a foreground service still running: Android keeps it
  /// until the service stops.
  @override
  Future<void> cancelAll() => _plugin.cancelAll();

  /// The notifications on screen that [show] marked with the wallet, by
  /// their tag. Each is taken off under its own id and tag: a
  /// notification is known to the system by both.
  /// One posted by a build from before the mark carries none, and stays.
  @override
  Future<void> cancelForWallet(String walletId) =>
      _cancelWhere((active) => active.tag == walletId);

  @override
  Future<void> cancelAmounts() =>
      _cancelWhere((active) => _amountTold.hasMatch(active.body ?? ''));

  Future<void> _cancelWhere(bool Function(ActiveNotification) picked) async {
    for (final active in await _plugin.getActiveNotifications()) {
      final id = active.id;
      if (id == null || !picked(active)) continue;
      await _plugin.cancel(id: id, tag: active.tag);
    }
  }
}

final notificationServiceProvider = Provider<NotificationService>(
  (ref) => LocalNotificationService(),
);

/// The taps on the notices the service posts, where it hears them.
final notificationTapsProvider = Provider<NotificationTaps>((ref) {
  final service = ref.watch(notificationServiceProvider);
  return service is NotificationTaps
      ? service as NotificationTaps
      : const NoNotificationTaps();
});

/// The wallet a tapped notice asks to open, held until the app can show
/// it: unlocked, with its list of wallets read.
final tappedWalletProvider = NotifierProvider<Slot<String?>, String?>(
  () => Slot(null),
);

// --- what is said ------------------------------------------------------

/// FNV-1a over the text, kept to 31 bits. The same transaction gets the
/// same id from any isolate on any run, so a repeat replaces the
/// notification instead of stacking another.
int noticeId(String key) {
  var hash = 0x811C9DC5;
  for (final unit in key.codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0xFFFFFFFF;
  }
  return hash & 0x7FFFFFFF;
}

/// The id Android posts [notice] under. Every notice about one payment
/// shares one, the wallet included, so the confirmation, a fee bump's
/// included, or the news that it is not coming takes the place of the
/// arrival; a payment between two watched wallets is said in each. The
/// line that counts the rest of a wallet's sync takes the place of the
/// last one, and so does the line that says more is waiting. A timelock
/// takes the place of the last one said of its wallet, and of no
/// transaction; one that goes beside more pressing ones has a place of
/// its own ([TxNotice.behind]).
int postedId(TxNotice notice) {
  final payment = notice.payment;
  if (payment != null) {
    return noticeId('${payment.walletId}:${payment.txid}');
  }
  final walletId = notice.walletId;
  if (walletId == null) return noticeId('waiting:${notice.kind.id}');
  return noticeId(switch (notice.kind) {
    NoticeKind.transaction => 'more:$walletId',
    NoticeKind.dropped => 'gone:$walletId',
    NoticeKind.timelock when notice.behind > 0 =>
      'timelock-${notice.behind}:$walletId',
    NoticeKind.timelock => 'timelock:$walletId',
  });
}

/// Posts [notices] in order, each in the place of the one before it
/// ([postedId]) and marked with its wallet.
Future<void> postNotices(
  NotificationService service,
  List<TxNotice> notices,
) async {
  for (final notice in notices) {
    await service.show(
      postedId(notice),
      notice.title,
      notice.body,
      walletId: notice.payment?.walletId ?? notice.walletId,
    );
  }
}

/// Posts the timelocks the core has to say now, and tells it once a path
/// that opened is posted: until then the core says the opening again.
Future<void> postTimelocks(
  GerfautBridge bridge,
  NotificationService service,
  NoticeContext context,
) async {
  for (final notice in await bridge.timelockNotices(context)) {
    await postNotices(service, [notice]);
    final walletId = notice.walletId;
    if (walletId == null || notice.opened.isEmpty) continue;
    try {
      await bridge.timelockPosted(walletId, notice.opened);
    } catch (_) {
      // The vault could not record it, or the wallet is gone. The notices
      // left were handed out already: stopping here would lose them.
    }
  }
}

/// The title of a notice said without the core: the app's name.
const String fallbackTitle = 'Gerfaut';

/// What is said of the transactions of a batch the core could not put
/// into words. The core's own line for "more is waiting", word for
/// word: no wallet, no amount, only that there is something to open
/// the app for. test/fixtures/fallback_notices.json holds the core's
/// words, and the bridge's tests check them against the core.
const String fallbackTransactions =
    'More transactions are coming in. Open Gerfaut to see them.';

/// [fallbackTransactions] for the payments no longer coming.
const String fallbackDropped =
    'More pending payments are no longer coming. Open Gerfaut to see them.';

/// What is posted when the core cannot say what [txs] amount to: the
/// vault closed under a background isolate, an answer that does not
/// read, a panic. The batch is claimed already, and nothing claimed is
/// handed out twice: left unsaid here, its payments would never be
/// said. One notice for the transactions and one for the payments no
/// longer coming, as the core's budget says them, posted under the id
/// of the core's own line, so a second failure takes the place of the
/// first rather than piling up.
List<TxNotice> fallbackNotices(List<LiveTx> txs) => [
  if (txs.any((tx) => tx.stage != TxStage.dropped))
    const TxNotice(
      title: fallbackTitle,
      body: fallbackTransactions,
      kind: NoticeKind.transaction,
    ),
  if (txs.any((tx) => tx.stage == TxStage.dropped))
    const TxNotice(
      title: fallbackTitle,
      body: fallbackDropped,
      kind: NoticeKind.dropped,
    ),
];

/// Posts what a batch of announcements amounts to.
///
/// What it is handed are [LiveTx]: transactions the core gave out once,
/// at one stage, to whoever asked first. The live watch hands them as
/// events; a sync of the app's own gets them from
/// [GerfautBridge.claimAnnouncements]. Either way nothing is said twice.
///
/// The words are the core's, the same as the desktop app's
/// ([GerfautBridge.liveNotices]): what is said here is what the context
/// lets it say. While balances are masked, no amount. Without details,
/// no amount and no wallet name either. The user chooses, and the app
/// lock has no say: a notification is read on the lock screen by
/// whoever holds the phone, whether the app is locked or not.
class NewTxAnnouncer {
  const NewTxAnnouncer(this.service, this.bridge);

  final NotificationService service;
  final GerfautBridge bridge;

  /// Posts what the core says about [txs], in its order, or, when the
  /// core cannot say it, [fallbackNotices].
  Future<void> announce(List<LiveTx> txs, NoticeContext context) async {
    if (txs.isEmpty) return;
    List<TxNotice> notices;
    try {
      notices = await bridge.liveNotices(txs, context);
    } catch (_) {
      notices = fallbackNotices(txs);
    }
    await postNotices(service, notices);
  }
}

/// Says what a background isolate claimed, the way the open app would
/// say it: the names, the unit, the mask and the choice of details read
/// from the vault, since these isolates have no screen to ask, and
/// nothing at all while the notice is off or the app is disguised. The
/// periodic task and Live both come through here, so a rule of silence
/// added once holds for both.
Future<void> announceFromVault(
  GerfautBridge bridge,
  NotificationService service,
  List<LiveTx> claimed, {
  required Future<bool> Function() isDisguised,
}) async {
  if (claimed.isEmpty) return;
  final settings = await bridge.getSettings();
  final shared = settings.preferences;
  if (!shared.notifyNewTx || await isDisguised()) return;
  await NewTxAnnouncer(
    service,
    bridge,
  ).announce(claimed, await _contextFromVault(bridge, settings));
  // Hidden while it was being said.
  if (!shared.masked && (await bridge.getSettings()).preferences.masked) {
    await service.cancelAmounts();
  }
}

/// Says the timelocks due, from a background isolate, under the rules of
/// [announceFromVault]. The core hands each out once: while the notice
/// is off, the app disguised or its notifications refused by the system,
/// it is not asked, and what is due waits.
Future<void> announceTimelocksFromVault(
  GerfautBridge bridge,
  NotificationService service, {
  required Future<bool> Function() isDisguised,
}) async {
  final settings = await bridge.getSettings();
  if (!settings.preferences.notifyTimelocks) return;
  if (!await service.deliverable()) return;
  final context = await _contextFromVault(bridge, settings);
  // Asked last: nothing comes between the answer and the core.
  if (await isDisguised()) return;
  await postTimelocks(bridge, service, context);
}

/// What a notice may say, read from the vault by an isolate that has no
/// screen to ask.
Future<NoticeContext> _contextFromVault(
  GerfautBridge bridge,
  Settings settings,
) async => NoticeContext(
  names: await _namesOr(bridge.listWallets),
  unit: settings.preferences.unit,
  masked: settings.preferences.masked,
  details: AppPrefs(settings.appPrefs).notifyDetails,
);

/// The name of each wallet, by id, or none when the list cannot be read:
/// what was claimed is said all the same, under the app's name, which
/// the core gives a notice it has no name for. Claimed, it is never
/// handed out again, so failing here would be silence for good.
Future<Map<String, String>> _namesOr(
  Future<List<WalletMeta>> Function() list,
) async {
  try {
    return {for (final wallet in await list()) wallet.id: wallet.name};
  } catch (_) {
    return const {};
  }
}

/// What the syncs behind these reports found that nobody has announced
/// yet, in order, taken off the core's record. Every wallet is asked,
/// the reports that list nothing included: a sync that ran for another
/// caller at the same moment may have left its news under this one.
/// Whoever calls this announces what it returns, or drops it on
/// purpose; nothing returned here is ever returned again.
Future<List<LiveTx>> claimAll(
  GerfautBridge bridge,
  Iterable<SyncReport> reports,
) async {
  final claimed = <LiveTx>[];
  final asked = <String>{};
  for (final report in reports) {
    if (!asked.add(report.walletId)) continue;
    claimed.addAll(await bridge.claimAnnouncements(report.walletId));
  }
  return claimed;
}

final newTxAnnouncerProvider = Provider<NewTxAnnouncer>(
  (ref) => NewTxAnnouncer(
    ref.watch(notificationServiceProvider),
    ref.watch(bridgeProvider),
  ),
);

/// The open app's side of it. Every sync the screens run is claimed,
/// then said with the names, unit, mask and choice of details the
/// screens hold, or dropped when nothing may be said: the notice is
/// off, or the app is disguised.
///
/// A wallet's first sync says nothing: the core records none of an
/// import's history as news, so there is nothing to leave out here.
class SyncAnnouncer {
  const SyncAnnouncer(this._ref);

  final Ref _ref;

  /// Says what the syncs behind [reports] found, then the timelocks due.
  Future<void> announce(List<SyncReport> reports) async {
    await _transactions(reports);
    await timelocks();
  }

  /// Says the timelocks due now. The core hands each out once: while
  /// nothing may be posted it is not asked, and what is due waits.
  Future<void> timelocks() async {
    if (!_ref.read(notifyTimelocksProvider)) return;
    try {
      final service = _ref.read(notificationServiceProvider);
      if (!await service.deliverable()) return;
      final context = await _context();
      // Read last: nothing comes between the answer and the core. Before
      // the platform has said which face the app wears, it wears the
      // disguise.
      final face = _ref.read(disguiseProvider);
      if (!face.loaded || face.disguised) return;
      await postTimelocks(_ref.read(bridgeProvider), service, context);
    } catch (_) {
      // A notification that cannot be posted is not a failed sync.
    }
  }

  /// What a notice may say, from what the screens hold. The choice of
  /// details is read from the vault in the same pass as the notices
  /// themselves: a notice on means it is in.
  Future<NoticeContext> _context() async {
    final listed = _ref.read(walletsProvider).value;
    return NoticeContext(
      names: await _namesOr(
        () async => listed ?? await _ref.read(bridgeProvider).listWallets(),
      ),
      unit: _ref.read(unitProvider),
      masked: _ref.read(maskedProvider),
      details: _ref.read(notifyDetailsProvider),
    );
  }

  Future<void> _transactions(List<SyncReport> reports) async {
    if (reports.isEmpty) return;
    final List<LiveTx> claimed;
    try {
      claimed = await claimAll(_ref.read(bridgeProvider), reports);
    } catch (_) {
      // A claim that failed took nothing: the next one gets it.
      return;
    }
    if (claimed.isEmpty) return;
    if (!_ref.read(notifyNewTxProvider)) return;
    // Nothing is posted while disguised: a notification's header carries
    // the app's name, and a "Gerfaut" line over a calculator would tell
    // everything the disguise hides.
    if (_ref.read(disguiseProvider).disguised) return;
    try {
      final context = await _context();
      await _ref.read(newTxAnnouncerProvider).announce(claimed, context);
      // Hidden while it was being said.
      if (!context.masked && _ref.read(maskedProvider)) {
        await _ref.read(notificationServiceProvider).cancelAmounts();
      }
    } catch (_) {
      // A notification that cannot be posted is not a failed sync.
    }
  }
}

final syncAnnouncerProvider = Provider<SyncAnnouncer>(
  (ref) => SyncAnnouncer(ref),
);

// --- preferences -------------------------------------------------------

/// The switch of one kind of notice, one of the preferences both apps
/// keep. What looks for them in the background serves every kind: it
/// follows them all, and stops with the last one.
abstract class NoticeNotifier extends Notifier<bool> {
  bool heldIn(Preferences preferences);

  PreferencesChange changeTo(bool on);

  @override
  bool build() => ref.watch(preferencesProvider.select(heldIn));

  /// Turning it on asks the system first; a refusal leaves it off and
  /// is said on screen rather than pretended away.
  Future<void> set(bool on) async {
    if (on) {
      final service = ref.read(notificationServiceProvider);
      final refused = ref.read(notificationsRefusedProvider.notifier);
      final granted = await service.requestPermission();
      // Allowed, the one channel may still be silenced.
      refused.put(!granted || !await service.deliverable());
      if (!granted) return;
    }
    // Read before the change: it rebuilds this notifier, whose ref
    // answers nothing until then.
    final cadence = ref.read(backgroundCheckProvider.notifier);
    final scheduler = ref.read(backgroundSchedulerProvider);
    final live = ref.read(liveProvider.notifier);
    final writes = ref.read(vaultWritesProvider);
    final preferences = ref.read(preferencesProvider.notifier);
    final before = preferences.stored.notifies;
    final shown = await preferences.offer(changeTo(on));
    final notifying = preferences.stored.notifies;
    await followTheVault(
      writes,
      scheduler,
      live,
      shown: shown,
      moved: notifying != before,
      notifying: notifying,
      cadence: cadence.stored,
    );
  }
}

class NotifyNewTxNotifier extends NoticeNotifier {
  @override
  bool heldIn(Preferences preferences) => preferences.notifyNewTx;

  @override
  PreferencesChange changeTo(bool on) => PreferencesChange(notifyNewTx: on);

  /// Reads again whether Android lets the notices through, each time the
  /// app comes back: a long press on a notice silences its channel, and
  /// the permission is taken back in the system settings, both without
  /// a word to the app. Said under the setting when they no longer get
  /// through; Live, which would keep a connection open for nothing,
  /// waits for them (see [LiveController.resume]).
  Future<void> checkSystem() async {
    final refused = ref.read(notificationsRefusedProvider.notifier);
    if (!ref.read(noticesOnProvider)) {
      refused.put(false);
      return;
    }
    final bool deliverable;
    try {
      deliverable = await ref.read(notificationServiceProvider).deliverable();
    } catch (_) {
      // Unanswered: what was last known stands.
      return;
    }
    refused.put(!deliverable);
  }
}

/// The new-transaction notice, one of the preferences both apps keep.
final notifyNewTxProvider = NotifierProvider<NotifyNewTxNotifier, bool>(
  NotifyNewTxNotifier.new,
);

class NotifyTimelocksNotifier extends NoticeNotifier {
  @override
  bool heldIn(Preferences preferences) => preferences.notifyTimelocks;

  @override
  PreferencesChange changeTo(bool on) => PreferencesChange(notifyTimelocks: on);

  /// The core lists the alerts only while something asks for them, this
  /// notice among them: they are read again once the vault has it, and
  /// what is near already is said at once.
  @override
  Future<void> set(bool on) async {
    final container = ref.container;
    await super.set(on);
    if (!ref.mounted) return;
    container.invalidate(timelockAlertsProvider);
    if (on) unawaited(container.read(syncAnnouncerProvider).timelocks());
  }
}

/// The notice of a timelock near, or open: the other preference of the
/// two apps that posts.
final notifyTimelocksProvider = NotifierProvider<NotifyTimelocksNotifier, bool>(
  NotifyTimelocksNotifier.new,
);

/// Whether any notice is on, and so whether anything is worth looking
/// for in the background.
final noticesOnProvider = Provider<bool>(
  (ref) => ref.watch(preferencesProvider.select((p) => p.notifies)),
);

class NotifyDetailsNotifier extends VaultPrefNotifier<bool> {
  /// Read fresh by every isolate at its next notice: nothing to start,
  /// stop or reschedule.
  @override
  VaultPref<bool> get pref => AppPref.notifyDetails;
}

/// The wallet's name and the amount in a notification, app lock or
/// not. On by default, persisted as "notify.details".
final notifyDetailsProvider = NotifierProvider<NotifyDetailsNotifier, bool>(
  NotifyDetailsNotifier.new,
);

/// The system refused notifications the last time it was asked, when
/// the toggle went on or when the app last came back on screen.
final notificationsRefusedProvider = NotifierProvider<Slot<bool>, bool>(
  () => Slot(false),
);

/// How Gerfaut looks at the chain while it is off screen. What the
/// preference stores is [stored]: the seconds of a periodic check, or
/// `live`.
enum BackgroundCheck {
  off('0', 0, 'Off'),

  /// A connection kept open by a foreground service. The periodic check
  /// stays scheduled under it, at the shortest cadence Android grants:
  /// whenever Live cannot run, that is what is left.
  live('live', 900, 'Live'),
  quarterHour('900', 900, 'Every 15 min'),
  hour('3600', 3600, 'Every hour'),
  sixHours('21600', 21600, 'Every 6 hours');

  const BackgroundCheck(this.stored, this.seconds, this.label);

  final String stored;

  /// The cadence of the periodic task, zero for none.
  final int seconds;
  final String label;

  static BackgroundCheck? fromStored(String? stored) {
    for (final check in BackgroundCheck.values) {
      if (check.stored == stored) return check;
    }
    return null;
  }
}

class BackgroundCheckNotifier extends VaultPrefNotifier<BackgroundCheck> {
  @override
  VaultPref<BackgroundCheck> get pref => AppPref.background;

  /// Persists the choice, then brings the periodic task in line, and
  /// starts or stops the Live service to match. Choosing Live from the
  /// settings goes through the explanation sheet first; this is what
  /// the sheet calls once the user has said yes.
  @override
  Future<Shown> set(BackgroundCheck check) async {
    final scheduler = ref.read(backgroundSchedulerProvider);
    final live = ref.read(liveProvider.notifier);
    final writes = ref.read(vaultWritesProvider);
    final preferences = ref.read(preferencesProvider.notifier);
    final before = stored;
    final shown = await super.set(check);
    if (!ref.mounted) return shown;
    await followTheVault(
      writes,
      scheduler,
      live,
      shown: shown,
      moved: stored != before,
      notifying: preferences.stored.notifies,
      cadence: stored,
    );
    return shown;
  }
}

/// Brings the periodic task and Live in line with what the vault holds,
/// once a change of the notice or of the cadence settled ([shown]).
/// Both read the vault as they start: asked before it holds the change,
/// they would read the old one, and Live would stand down.
///
/// Overtaken, the newer change brings them in line. Refused, they stay
/// as they were, in line with the vault already, unless a change
/// overtaken meanwhile did land in it ([moved]): Live is never started
/// again for a refusal alone, after its own Stop.
Future<void> followTheVault(
  VaultWrites writes,
  BackgroundScheduler scheduler,
  LiveController live, {
  required Shown shown,
  required bool moved,
  required bool notifying,
  required BackgroundCheck cadence,
}) {
  final changed = switch (shown) {
    Shown.kept => true,
    Shown.refused => moved,
    Shown.overtaken => false,
  };
  if (!changed) return Future.value();
  return writes.follow(() async {
    await rescheduleBackgroundCheck(
      scheduler,
      notifying: notifying,
      seconds: cadence.seconds,
    );
    // With nothing to say there is nothing to watch for: Live follows
    // the notice off, and back on.
    await live.apply(wanted: notifying && cadence == BackgroundCheck.live);
  });
}

/// The background cadence, off by default, persisted as
/// "notify.background".
final backgroundCheckProvider =
    NotifierProvider<BackgroundCheckNotifier, BackgroundCheck>(
      BackgroundCheckNotifier.new,
    );

/// Registers the periodic task at a cadence, or cancels it at zero.
typedef BackgroundScheduler = Future<void> Function(int seconds);

/// The real app schedules with the system; tests record the calls.
final backgroundSchedulerProvider = Provider<BackgroundScheduler>(
  (ref) => registerBackgroundCheck,
);

/// Brings the task in line with the preferences: it runs at the chosen
/// cadence only while a notice is on, so nothing is fetched for
/// nothing. Both values are passed in, and the scheduler with them — a
/// notifier that read them back through its own provider would be
/// reading itself.
Future<void> rescheduleBackgroundCheck(
  BackgroundScheduler scheduler, {
  required bool notifying,
  required int seconds,
}) {
  final wanted = notifying ? seconds : 0;
  return scheduler(wanted).catchError((_) {});
}
