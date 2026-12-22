// The app lock: what stands between an unlocked phone and the wallets.
//
// The vault is encrypted whatever happens; the lock is the curtain in
// front of it. The secret never leaves the core, which hashes it and
// slows repeated guesses down; this file holds only whether the screen
// is showing.
//
// The secret is asked when Gerfaut opens, and again when it comes back
// from the background after longer than the delay the user picked:
// at once, or after one, five or fifteen minutes, one by default. The
// count lives in memory only, so a fresh launch always opens locked.
// The trip Gerfaut sends the user on itself, a file picker, a save
// dialog, a share sheet, does not count as leaving, for ten minutes at
// most; past them, the delay decides.
//
// Two things lock at once, whatever the delay: the phone's screen
// going off, Gerfaut in front or not, and a clock that went back while
// the app was away. The time away is read off two clocks, the wall
// clock and one that only runs forward; either one reaching the delay
// locks, and so does a wall clock that counts less than the other.

import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'disguise.dart';
import 'models.dart';
import 'prefs.dart';
import 'state.dart';
import 'window.dart';

/// What the phone offers to stand in for the secret.
enum BiometricSupport {
  /// A strong biometric (Android's class 3) is set up: it may unlock.
  strong,

  /// Only a weak one is (class 2, most face unlocks that read a plain
  /// camera): it can be fooled, and the secret stays the way in.
  weakOnly,

  /// None is set up, or the phone has no sensor.
  none,

  /// A strong one may be there but cannot answer right now: the sensor
  /// busy or held, an update due. A passing state: it turns nothing off
  /// and greys nothing out.
  unavailable;

  /// No strong biometric can be had on this phone, for good: biometrics
  /// standing on in the vault have nothing left to open it.
  bool get lacksStrong => this == weakOnly || this == none;
}

/// How a biometric prompt ended.
enum BiometricOutcome {
  passed,

  /// Cancelled, or not answered.
  refused,

  /// The key no longer opens: a fingerprint or a face was added or
  /// removed on the phone since biometrics were turned on. The secret is
  /// asked, and biometrics have to be turned on again.
  reset,

  /// There never was a key: biometrics were turned on by a build from
  /// before keys. Nothing is asked of the phone; the secret is, and
  /// biometrics have to be turned on again.
  missing,
}

/// Why biometrics stand on in the vault and can no longer open it.
enum BiometricLapse {
  /// The phone's biometrics changed since the key was made.
  changed,

  /// No key was ever made for this vault.
  missing,
}

/// The phone's own prompt, behind an interface so no test ever reaches
/// the platform. The core never sees a biometric: the system answers,
/// and only a yes skips the secret.
///
/// On Android only a strong biometric answers, through a key of the
/// Keystore that it alone unlocks: see StrongBiometrics.kt.
abstract class BiometricGate {
  /// What this phone can offer.
  Future<BiometricSupport> support();

  /// Makes the key the prompt unlocks and puts the prompt on it, for
  /// turning biometrics on. True once the phone confirmed; otherwise no
  /// key is kept.
  Future<bool> enroll(String reason);

  /// Puts the prompt on the key made by [enroll].
  Future<BiometricOutcome> authenticate(String reason);

  /// Whether the key made by [enroll] is there, without any prompt.
  Future<KeyPresence> keyPresence();

  /// Drops the key: biometrics are off.
  Future<void> forget();
}

class SystemBiometricGate implements BiometricGate {
  const SystemBiometricGate([this._channel = _biometricsChannel]);

  final MethodChannel _channel;

  /// What the prompt offers instead of a biometric: going back to the
  /// secret field.
  static const String _cancel = 'Cancel';

  @override
  Future<BiometricSupport> support() async {
    try {
      return switch (await _channel.invokeMethod<String>('support')) {
        'strong' => BiometricSupport.strong,
        'weak' => BiometricSupport.weakOnly,
        'none' => BiometricSupport.none,
        _ => BiometricSupport.unavailable,
      };
    } catch (_) {
      // A phone that cannot answer now may answer later.
      return BiometricSupport.unavailable;
    }
  }

  /// One prompt, and how it ended, as StrongBiometrics.kt says it.
  Future<PromptEnd> _prompt(String reason) async {
    try {
      final answer = await _channel.invokeMethod<String>('prompt', {
        'title': reason,
        'cancel': _cancel,
      });
      return PromptEnd.parse(answer);
    } catch (_) {
      return PromptEnd.refused;
    }
  }

  @override
  Future<bool> enroll(String reason) async {
    try {
      if (await _channel.invokeMethod<bool>('prepareKey') != true) {
        return false;
      }
    } catch (_) {
      return false;
    }
    // One prompt, never brought back: leaving the app locks it, and the
    // switch that asked is no longer on screen.
    final passed = await _prompt(reason) == PromptEnd.passed;
    if (!passed) await forget();
    return passed;
  }

  @override
  Future<BiometricOutcome> authenticate(String reason) async {
    final binding = WidgetsBinding.instance;
    final session = PromptSession(
      () => _prompt(reason),
      focused: binding.lifecycleState == AppLifecycleState.resumed,
    );
    final listener = AppLifecycleListener(onStateChange: session.lifecycle);
    try {
      return await session.run();
    } finally {
      listener.dispose();
    }
  }

  @override
  Future<KeyPresence> keyPresence() async {
    try {
      return switch (await _channel.invokeMethod<String>('keyPresence')) {
        'present' => KeyPresence.present,
        'absent' => KeyPresence.absent,
        _ => KeyPresence.unknown,
      };
    } catch (_) {
      return KeyPresence.unknown;
    }
  }

  @override
  Future<void> forget() async {
    try {
      await _channel.invokeMethod<void>('forget');
    } catch (_) {
      // Nothing to drop where there is no platform.
    }
  }
}

/// What the Keystore says of the key the prompt unlocks.
enum KeyPresence {
  present,

  /// Read, and not there: a sure absence.
  absent,

  /// Could not be read, a Keystore not ready yet after the phone
  /// started: proves nothing.
  unknown,
}

/// How one prompt of the phone ended, before anyone decides what that
/// means.
enum PromptEnd {
  passed,
  missing,
  reset,

  /// Turned down on purpose ("Cancel"), or kept from opening.
  refused,

  /// Closed by a cancel that may be the user's (back, a touch outside
  /// it) or the system's as the app goes (the home gesture, which
  /// Android 16 reports as the user's): what the app does next tells.
  cancelled,

  /// Not put up at all: the app was on its way out of sight, and the
  /// prompt is put up again when it is back.
  unshown;

  /// What StrongBiometrics.kt answers, read. Error codes are androidx's
  /// BiometricPrompt ones: 13 is the prompt's own "Cancel" button, 10 a
  /// cancel by the user, 5 one by the system.
  static PromptEnd parse(String? answer) => switch (answer) {
    'passed' => passed,
    'missing' => missing,
    'reset' => reset,
    'unshown' => unshown,
    'error:10' || 'error:5' => cancelled,
    _ => refused,
  };
}

/// One unlock by the phone's prompt, from the ask to its single answer.
///
/// A cancel alone does not say whose it is. The app's lifecycle does,
/// with no timer: an app that goes out of sight (hidden, paused) was
/// taken away, and the prompt comes back when it is in front again; an
/// app that is back in focus with nothing having left (resumed) saw its
/// user wave the prompt off, and that is a refusal, for good. Every
/// other end answers at once.
class PromptSession {
  PromptSession(this._attempt, {this.focused = true});

  /// Puts one prompt up and says how it ended.
  final Future<PromptEnd> Function() _attempt;

  final Completer<BiometricOutcome> _answer = Completer<BiometricOutcome>();
  _Phase _phase = _Phase.idle;

  /// The app has the focus: nothing of the system's is over it. Given
  /// as it stands when the unlock is asked for.
  @visibleForTesting
  bool focused;

  /// The app went out of sight since the prompt was last put up.
  bool _left = false;

  /// How many prompts were put up: the first, and one per return.
  @visibleForTesting
  int attempts = 0;

  /// The single answer, once one is due.
  Future<BiometricOutcome> run() {
    if (_phase == _Phase.idle) _show();
    return _answer.future;
  }

  void _show() {
    _phase = _Phase.showing;
    _left = false;
    attempts++;
    _attempt().then(
      _ended,
      onError: (Object _) => _finish(BiometricOutcome.refused),
    );
  }

  void _ended(PromptEnd end) {
    if (_phase != _Phase.showing) return;
    switch (end) {
      case PromptEnd.passed:
        _finish(BiometricOutcome.passed);
      case PromptEnd.missing:
        _finish(BiometricOutcome.missing);
      case PromptEnd.reset:
        _finish(BiometricOutcome.reset);
      case PromptEnd.refused:
        _finish(BiometricOutcome.refused);
      case PromptEnd.unshown:
        // The activity had saved its state: it is on its way out of
        // sight, whatever the app has heard yet. Back with it.
        _phase = _Phase.away;
      case PromptEnd.cancelled:
        if (_left) {
          _phase = _Phase.away;
        } else if (focused) {
          // Back in focus already, nothing having left: the user's.
          _finish(BiometricOutcome.refused);
        } else {
          _phase = _Phase.cancelled;
        }
    }
  }

  /// What the app goes through while the prompt is asked for.
  void lifecycle(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        focused = true;
        switch (_phase) {
          case _Phase.away:
            _show();
          case _Phase.cancelled:
            _finish(BiometricOutcome.refused);
          case _Phase.idle || _Phase.showing || _Phase.done:
            break;
        }
      case AppLifecycleState.inactive:
        focused = false;
      case AppLifecycleState.hidden || AppLifecycleState.paused:
        focused = false;
        _left = true;
        if (_phase == _Phase.cancelled) _phase = _Phase.away;
      case AppLifecycleState.detached:
        _finish(BiometricOutcome.refused);
    }
  }

  void _finish(BiometricOutcome outcome) {
    if (_phase == _Phase.done) return;
    _phase = _Phase.done;
    _answer.complete(outcome);
  }
}

enum _Phase {
  /// Not asked yet.
  idle,

  /// A prompt is up, or on its way.
  showing,

  /// The prompt was cancelled, and whose cancel it was is not known yet.
  cancelled,

  /// The app was taken away with the prompt: it comes back with the app.
  away,

  /// Answered.
  done,
}

const MethodChannel _biometricsChannel = MethodChannel('gerfaut/biometrics');

final biometricGateProvider = Provider<BiometricGate>(
  (ref) => const SystemBiometricGate(),
);

/// What the phone can offer for the lock.
///
/// Asked apart from the lock itself on purpose: a platform that takes
/// its time must never hold the lock screen back. Until it answers,
/// the offer is simply not made.
final biometricSupportProvider = FutureProvider<BiometricSupport>((ref) async {
  try {
    return await ref.watch(biometricGateProvider).support();
  } catch (_) {
    return BiometricSupport.none;
  }
});

/// Where the lock stands.
@immutable
class LockState {
  const LockState({
    this.lock,
    this.locked = false,
    this.loaded = false,
    this.biometricLapse,
  });

  /// The lock the vault holds, without its hash; null when none is set.
  final AppLock? lock;

  /// The lock screen is showing and nothing else is reachable.
  final bool locked;

  /// The vault has been asked; before that the app shows its startup
  /// screen rather than guessing.
  final bool loaded;

  /// The last prompt found no key to unlock, and why; null while there
  /// is nothing to say. The lock screen says what to do, and the next
  /// unlock with the secret turns biometrics off, for the user to turn
  /// on again.
  final BiometricLapse? biometricLapse;

  LockState copyWith({
    AppLock? lock,
    bool? locked,
    bool? loaded,
    BiometricLapse? biometricLapse,
    bool clearLapse = false,
  }) {
    return LockState(
      lock: lock ?? this.lock,
      locked: locked ?? this.locked,
      loaded: loaded ?? this.loaded,
      biometricLapse: clearLapse ? null : biometricLapse ?? this.biometricLapse,
    );
  }
}

/// How long a trip to a system screen Gerfaut opened itself may last
/// and still not count as leaving the app.
const Duration excursionAllowance = Duration(minutes: 10);

/// How far behind the forward-only clock the wall clock may fall over
/// one absence before it counts as set back: the two drift apart by a
/// few ticks on any phone.
const Duration clockSlack = Duration(seconds: 2);

/// How long Gerfaut may stay out of sight and still come back open.
/// Fifteen minutes at most, and no "never": the phone itself locks
/// sooner than that on a sane setup, and the app must not outlast it.
enum LockDelay {
  immediately(0, 'Immediately'),
  oneMinute(60, '1 min'),
  fiveMinutes(300, '5 min'),
  fifteenMinutes(900, '15 min');

  const LockDelay(this.seconds, this.label);

  /// As the vault keeps it.
  final int seconds;
  final String label;

  Duration get duration => Duration(seconds: seconds);

  /// Long enough to copy an address into another app and come back,
  /// short enough that whoever picks the phone up later meets the lock.
  static const LockDelay fallback = oneMinute;

  /// What a stored string means: nothing stored, or anything this
  /// build does not offer, is [fallback].
  static LockDelay fromStored(String? stored) => values.firstWhere(
    (delay) => '${delay.seconds}' == stored,
    orElse: () => fallback,
  );
}

/// How long the app may stay away before the lock comes back, as the
/// settings show it. Read by the lock the moment the app is back.
class LockDelayNotifier extends VaultPrefNotifier<LockDelay> {
  @override
  VaultPref<LockDelay> get pref => AppPref.lockDelay;
}

final lockDelayProvider = NotifierProvider<LockDelayNotifier, LockDelay>(
  LockDelayNotifier.new,
);

/// Whether the digits of the PIN pad change places, as the settings
/// show it.
class LockShuffleNotifier extends VaultPrefNotifier<bool> {
  @override
  VaultPref<bool> get pref => AppPref.lockShuffle;
}

final lockShuffleProvider = NotifierProvider<LockShuffleNotifier, bool>(
  LockShuffleNotifier.new,
);

/// The time this process has run, on a clock nobody can set.
final Stopwatch _uptime = Stopwatch()..start();

/// Whether [limit] has gone by between a moment and now, each read on
/// the wall clock and on the forward-only one. Either clock reaching
/// the limit is enough. A wall clock that went back, or that counts
/// less than the one nobody can set, was moved to make the span look
/// short, and counts as spent. One that went forward only ends it
/// sooner.
bool spanSpent({
  required Duration wall,
  required Duration steady,
  required Duration limit,
}) =>
    wall >= limit ||
    steady >= limit ||
    wall.isNegative ||
    wall < steady - clockSlack;

/// How many times Gerfaut has left the screen, or had the screen go off
/// under it. The lock screen listens: a PIN half typed when the owner
/// walked away is not left for the next person, and the keypad is drawn
/// again in a new order.
class LockDepartures extends Notifier<int> {
  @override
  int build() => 0;

  void _count() => state++;
}

final lockDeparturesProvider = NotifierProvider<LockDepartures, int>(
  LockDepartures.new,
);

class LockController extends Notifier<LockState> {
  /// Gerfaut has been out of sight since the last time it came back.
  bool _away = false;

  /// When the current absence began, on the wall clock and on the
  /// forward-only one; null while Gerfaut is in front.
  DateTime? _leftAt;
  Duration? _leftAtUptime;

  /// When Gerfaut last sent the user to a system screen of its own, on
  /// both clocks; null when no such trip is under way.
  DateTime? _excursionAt;
  Duration? _excursionAtUptime;

  /// Moves on each time the lock comes down, or the screen goes off. An
  /// unlock that was still being checked when it moved does not open
  /// anything: whoever answers it may no longer be the one who asked.
  int _epoch = 0;

  /// The wall clock the trips and the absences are timed with. Tests
  /// move it.
  @visibleForTesting
  DateTime Function() clock = DateTime.now;

  /// The clock that only runs forward, and that nobody can set: the
  /// time the process has run. It stops while Android sleeps deeply,
  /// which the wall clock covers. Tests move it.
  @visibleForTesting
  Duration Function() uptime = () => _uptime.elapsed;

  /// What the window was last asked to be; null before the first ask.
  bool? _secure;

  /// The calculator stands in for a start that failed: see [standIn].
  bool _standsIn = false;

  @override
  LockState build() {
    // The disguise decides what a locked app shows, so the window
    // follows it as it follows the lock.
    ref.listen(disguiseProvider, (_, _) => _guardWindow());
    return const LockState();
  }

  /// Takes the lock from the settings the vault just handed over.
  ///
  /// The vault is the single source of truth; this notifier only knows
  /// whether the screen is up right now. Reading it separately would
  /// mean a failed read could open the app on a guess — and the
  /// settings are loaded before anything shows anyway.
  ///
  /// Only the first reading with a lock in it locks: a later one never
  /// does, so turning a lock on does not shut the user out of the
  /// screen they are standing on.
  void syncFromSettings(AppLock? lock) {
    final first = !state.loaded;
    state = LockState(
      lock: lock,
      loaded: true,
      locked: first ? lock != null : state.locked,
      biometricLapse: (lock?.biometric ?? false) ? state.biometricLapse : null,
    );
    _guardWindow();
  }

  /// Keeps the window in step with what is on screen.
  ///
  /// Secure while a lock exists and the app wears its own face: the
  /// task switcher photographs the app on its way out, before the lock
  /// screen draws, so the lock alone would leave a balance readable
  /// there. Disguised and locked, what shows is the calculator, and a
  /// blank card titled "Calculator" in the switcher would say the app
  /// has something to hide: that face is left plain, once the
  /// calculator has drawn its first frame, so what the window showed
  /// before it is never captured. The wallet is still never
  /// photographed, since it only ever shows unlocked, and the flag is
  /// back before it draws. Without a lock nothing is hidden, and
  /// screenshots stay possible.
  ///
  /// The platform opens every window secure; the first reading of the
  /// settings always answers it. Until then it stays so, but for the
  /// calculator that stands in for a start that failed ([standIn]).
  void _guardWindow() {
    final disguised = ref.read(disguiseProvider).disguised;
    final calculator = disguised && (state.loaded ? state.locked : _standsIn);
    final secure = !calculator && (!state.loaded || state.lock != null);
    // Nothing read and nothing asked: as the platform opened it.
    if (!state.loaded && secure && _secure == null) return;
    if (secure == _secure) return;
    _secure = secure;
    final guard = ref.read(windowGuardProvider);
    if (secure || (state.loaded && state.lock == null)) {
      unawaited(guard.setSecure(secure));
      return;
    }
    final scheduler = SchedulerBinding.instance;
    scheduler.addPostFrameCallback((_) {
      // Secured again before the calculator drew: it stays so.
      if (_secure == false) unawaited(guard.setSecure(false));
    });
    scheduler.ensureVisualUpdate();
  }

  /// The calculator is on screen for a disguised app that could not
  /// start, or no longer is. The settings were never read, so whether a
  /// lock exists is not known, but what shows is a calculator all the
  /// same, and its window is left as plain as the locked one's.
  ///
  /// It counts only until the settings are read. No screen of a wallet
  /// is built before that, and from then on the lock alone decides: a
  /// calculator drawn over an open wallet changes nothing here.
  void standIn(bool showing) {
    _standsIn = showing;
    _guardWindow();
  }

  /// Tries the secret. The verdict carries the delay the core imposes
  /// after repeated failures; the screen shows it counting down.
  Future<LockVerdict> unlock(String secret) async {
    final asked = _epoch;
    final verdict = await ref.read(bridgeProvider).verifyAppLock(secret);
    // The lock came down again while the secret was checked: the
    // screen says nothing opened, and asks again.
    if (asked != _epoch) return LockVerdict.stale;
    if (verdict.unlocked) {
      state = state.copyWith(locked: false);
      _guardWindow();
      if (await _biometricsLapsed()) await _retireBiometrics(secret);
    }
    return verdict;
  }

  /// Whether biometrics stand on in the vault and can no longer open
  /// it: the key changed, or was never made (a vault from before keys),
  /// or the phone has no strong biometric any more, for good. A sensor
  /// that cannot answer for now is no reason to turn anything off.
  Future<bool> _biometricsLapsed() async {
    if (!(state.lock?.biometric ?? false)) return false;
    if (state.biometricLapse != null) return true;
    final gate = ref.read(biometricGateProvider);
    try {
      final support = await gate.support();
      if (support.lacksStrong) return await _lackSeenBefore();
      if (support != BiometricSupport.strong) return false;
      await _forgetLack();
      return await gate.keyPresence() == KeyPresence.absent;
    } catch (_) {
      return false;
    }
  }

  /// A phone that says it has no strong biometric is believed the second
  /// time, at another launch of the app: a sensor that reports none for
  /// a moment, as some do after the phone starts, turns nothing off. The
  /// first time is written down in the vault, under this launch.
  Future<bool> _lackSeenBefore() async {
    final bridge = ref.read(bridgeProvider);
    final seen = (await bridge.getSettings()).appPrefs[Pref.biometricLack];
    if (seen != null && seen.isNotEmpty && seen != launch) return true;
    if (seen != launch) await bridge.setAppPref(Pref.biometricLack, launch);
    return false;
  }

  /// A strong biometric seen again: a lack written down earlier was a
  /// passing one.
  Future<void> _forgetLack() async {
    final bridge = ref.read(bridgeProvider);
    final seen = (await bridge.getSettings()).appPrefs[Pref.biometricLack];
    if (seen != null && seen.isNotEmpty) {
      await bridge.setAppPref(Pref.biometricLack, '');
    }
  }

  /// This launch of the app, as [_lackSeenBefore] writes it down.
  @visibleForTesting
  String launch = _launch;

  /// Biometrics can no longer open the vault: it stops offering them,
  /// with the secret just given, any key left goes, a lack written down
  /// with it, and the settings say they are off. Turning them on again makes a new key, behind the
  /// secret and a prompt, as the first time.
  Future<void> _retireBiometrics(String secret) async {
    try {
      await ref.read(bridgeProvider).setBiometricUnlock(false, secret);
      await ref.read(biometricGateProvider).forget();
      await _forgetLack();
      state = state.copyWith(clearLapse: true);
      ref.invalidate(settingsProvider);
    } catch (_) {
      // Asked again at the next unlock; the prompt finds no key
      // meanwhile, so nothing opens by it.
    }
  }

  /// Asks the phone instead of the secret. False leaves the screen up.
  ///
  /// Never while disguised: the phone's prompt names the app, and the
  /// calculator has nothing to say about a fingerprint.
  Future<bool> unlockWithBiometrics() async {
    if (!(state.lock?.biometric ?? false)) return false;
    if (ref.read(disguiseProvider).disguised) return false;
    // No check of the lock moving meanwhile, as for the secret: the
    // system takes its prompt down when the screen goes off and puts it
    // back on the return, so a yes is always given after it.
    final outcome = await ref
        .read(biometricGateProvider)
        .authenticate('Unlock Gerfaut');
    switch (outcome) {
      case BiometricOutcome.passed:
        state = state.copyWith(locked: false);
        _guardWindow();
        return true;
      case BiometricOutcome.reset:
        state = state.copyWith(biometricLapse: BiometricLapse.changed);
        return false;
      case BiometricOutcome.missing:
        state = state.copyWith(biometricLapse: BiometricLapse.missing);
        return false;
      case BiometricOutcome.refused:
        return false;
    }
  }

  void lockNow() {
    if (state.lock == null) return;
    _epoch++;
    state = state.copyWith(locked: true);
    _guardWindow();
  }

  /// Gerfaut left the screen, and the time away starts counting. Only
  /// the first call of an absence counts it: the framework walks the
  /// whole chain back on the way in as well, and the hidden state lands
  /// again a beat before the resume that reads it.
  void noteHidden() {
    if (_away) return;
    ref.read(lockDeparturesProvider.notifier)._count();
    _away = true;
    _leftAt = clock();
    _leftAtUptime = uptime();
  }

  /// The phone's screen went off. Whoever turns it back on may not be
  /// the one who turned it off: the lock comes up now, Gerfaut in front
  /// or behind, whatever the delay, even during a trip Gerfaut sent the
  /// user on. Not at the return: a window beside another in split
  /// screen may be drawn again without ever coming back to the front.
  void screenOff() {
    _epoch++;
    ref.read(lockDeparturesProvider.notifier)._count();
    lockNow();
  }

  /// Gerfaut is about to open a system screen of its own — a file
  /// picker, a save dialog, a share sheet. Coming back from one is not
  /// coming back from the background, so the next return does not lock.
  ///
  /// Announced as late as it can be, against the call that opens the
  /// screen and nothing earlier, and taken back with [forgetExcursion]
  /// the moment it turns out no screen came up. A return spends it,
  /// picked or waved away alike; but a screen that never opens produces
  /// no return, and an announcement nobody takes back then waits to be
  /// spent by the next real absence, which is the one that had to lock.
  /// It waits no longer than [excursionAllowance], which is also as
  /// long as any trip may last.
  void expectExcursion() {
    _excursionAt = clock();
    _excursionAtUptime = uptime();
  }

  /// The announced screen did not open: no app on the phone can show
  /// it, a save was already under way, the platform has none to give.
  /// Nothing went anywhere, so the next return counts again.
  ///
  /// Only for the branches where nothing came up. A trip that did
  /// happen can report its failure while the app is still away — the
  /// system hands the result back before Flutter says `resumed` — and
  /// forgetting the excursion there would put the lock in front of
  /// someone who never left.
  void forgetExcursion() {
    _excursionAt = null;
    _excursionAtUptime = null;
  }

  /// Opens a system screen of Gerfaut's own with [open] — a picker, a
  /// save dialog, a share sheet, a page of the system settings — as an
  /// excursion: announced against the call, and taken back the moment
  /// it is clear no screen came up. That is every failure of [open]
  /// unless [cameUp] says the screen had opened before it failed (a
  /// file picked then not read, a save refused once its dialog was up),
  /// and a result [shown] says brought nothing up (a settings page that
  /// would not open). What [open] answers or throws is handed back.
  ///
  /// The one place the rule lives: a screen that announced a trip and
  /// forgot to take it back would leave the next real absence unlocked.
  Future<T> excursion<T>(
    Future<T> Function() open, {
    bool Function(Object error)? cameUp,
    bool Function(T result)? shown,
  }) async {
    expectExcursion();
    final T result;
    try {
      result = await open();
    } catch (error) {
      if (!(cameUp?.call(error) ?? false)) forgetExcursion();
      rethrow;
    }
    if (!(shown?.call(result) ?? true)) forgetExcursion();
    return result;
  }

  /// Gerfaut is back: an absence as long as the delay locks, unless the
  /// trip was one Gerfaut sent the user on, and a short one. Picking a
  /// file takes a minute; a phone that came back an hour after its
  /// picker opened was put down on the way, and whoever holds it now
  /// meets the lock. So does one whose clock went back during the trip:
  /// setting the date back would otherwise make any trip look short.
  ///
  /// Decided here and now, with nothing awaited, at the first step of
  /// the way back ([noteReturning]): the frame drawn on the way back is
  /// already the lock's.
  void noteResumed() {
    final away = _away;
    final leftAt = _leftAt;
    final leftAtUptime = _leftAtUptime;
    final now = clock();
    final steadyNow = uptime();
    final at = _excursionAt;
    final atUptime = _excursionAtUptime;
    // A trip is timed like an absence, on both clocks: a date set back
    // during it does not make an hour away look like a minute.
    final excursion =
        at != null &&
        atUptime != null &&
        !spanSpent(
          wall: now.difference(at),
          steady: steadyNow - atUptime,
          // A trip of exactly the allowance still counts as one.
          limit: excursionAllowance + const Duration(microseconds: 1),
        );
    _away = false;
    _leftAt = null;
    _leftAtUptime = null;
    _excursionAt = null;
    _excursionAtUptime = null;
    if (state.locked) return;
    if (!away || excursion || leftAt == null || leftAtUptime == null) return;
    // Disguised, the calculator is the lock: whoever opens it within
    // the delay would find a wallet where a calculator was promised.
    final delay = ref.read(disguiseProvider).disguised
        ? Duration.zero
        : ref.read(lockDelayProvider).duration;
    if (spanSpent(
      wall: now.difference(leftAt),
      steady: steadyNow - leftAtUptime,
      limit: delay,
    )) {
      lockNow();
    }
  }

  /// The first step of the way back: Android draws the app again as it
  /// turns `inactive`, before it has the focus, and in split screen it
  /// may never get it. The lock is decided there; the `resumed` after
  /// it finds nothing left to decide. On the way out, and for a prompt
  /// that only took the focus, Gerfaut was never away, and this does
  /// nothing.
  void noteReturning() {
    if (_away) noteResumed();
  }
}

/// This launch of the app: one per process, told apart from the next.
final String _launch = '${DateTime.now().microsecondsSinceEpoch}';

final lockProvider = NotifierProvider<LockController, LockState>(
  LockController.new,
);
