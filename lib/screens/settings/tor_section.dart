import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../src/bridge.dart';
import '../../src/models.dart';
import '../../src/sentence.dart';
import '../../src/state.dart';
import '../../theme/tokens.dart';
import '../../widgets/buttons.dart';
import '../../widgets/choice_group.dart';
import '../../widgets/onion_icon.dart';
import '../../widgets/section_card.dart';
import '../../widgets/tor_pill.dart';

/// Where Tor stands right now. Read on demand: nothing is probed or
/// started until the screen asks.
final torStatusProvider = FutureProvider.autoDispose<TorStatus>((ref) {
  // Re-read after the mode changes.
  ref.watch(settingsProvider);
  return ref.watch(bridgeProvider).torStatus();
});

/// The price takes the route of the syncs, as the update check does:
/// the core sends it through Tor as soon as a backend, on any network,
/// goes through Tor (a .onion address, or Automatic through Tor), and
/// not at all while Tor cannot be had.
const String priceRoute =
    'When any of your servers is reached through Tor, the price goes '
    'through Tor too, or is not fetched while Tor is out of reach.';

/// How far the built-in client has started, in the desktop app's words
/// and in steps of ten.
String torStartingLine(int percent) =>
    'Starting the built-in Tor… ${percent.clamp(0, 100) ~/ 10 * 10}%';

/// The settings card for how the backends that go through Tor reach it.
class TorSection extends ConsumerStatefulWidget {
  const TorSection({super.key});

  @override
  ConsumerState<TorSection> createState() => _TorSectionState();
}

class _TorSectionState extends ConsumerState<TorSection> {
  bool _connecting = false;
  String? _error;
  TorRoute? _route;

  /// Whether [_error] is the failure of the last test, which the core
  /// words a little differently from the transport's.
  bool _testFailed = false;

  /// Reads the status again every second while a connection is tried,
  /// as the desktop app does: a first start of the built-in client then
  /// reads as progress, not as a hang.
  Timer? _polling;

  @override
  void dispose() {
    _polling?.cancel();
    super.dispose();
  }

  Future<void> _setMode(TorMode mode) async {
    setState(() {
      _error = null;
      _route = null;
      _testFailed = false;
    });
    final settings = ref.read(settingsProvider).value;
    try {
      await ref
          .read(bridgeProvider)
          .setTorSettings(
            TorSettings(mode: mode, socksProxy: settings?.tor.socksProxy),
          );
      if (!mounted) return;
      // The home pill and this card read the transport again with the
      // settings, under the new mode, at once.
      ref.invalidate(settingsProvider);
    } on BridgeException catch (error) {
      if (mounted) setState(() => _error = sentence(error.message));
    }
  }

  Future<void> _connect() async {
    setState(() {
      _connecting = true;
      _error = null;
      _route = null;
      _testFailed = false;
    });
    _polling?.cancel();
    _polling = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) ref.invalidate(torStatusProvider);
    });
    try {
      final route = await ref.read(bridgeProvider).torConnect();
      if (mounted) setState(() => _route = route);
    } on BridgeException catch (error) {
      if (mounted) {
        setState(() {
          _error = sentence(error.message);
          _testFailed = true;
        });
      }
    } finally {
      _polling?.cancel();
      _polling = null;
      // A bootstrap can take a minute and a half: by the time it
      // answers the screen may be gone, and `ref` would throw.
      if (mounted) {
        setState(() => _connecting = false);
        ref.invalidate(torStatusProvider);
        ref.invalidate(torActivityProvider);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final tor = ref.watch(settingsProvider).value?.tor;
    final status = ref.watch(torStatusProvider).value;
    if (tor == null) return const SizedBox.shrink();
    final embedded = status?.embeddedAvailable ?? false;
    final activity = ref.watch(torActivityProvider).value;
    // The built-in client starting: during a test, as the status read
    // every second counts it; otherwise as the transport counts it, read
    // every second while it connects. The status alone is read when the
    // screen opens, and a count taken then would stay on screen.
    final startingPercent = _connecting
        ? (status != null && status.running && !status.bootstrapped
              ? status.bootstrapPercent
              : null)
        : switch (activity) {
            TorConnecting(:final percent) => percent,
            _ => null,
          };
    // What the connections do now, as the home pill says it: from the
    // transport, never from a client that runs or a test that went
    // through. A built-in Tor still up after the backend left it says
    // nothing of where the syncs go. Left out only where a line below
    // already says it: the start being counted, or the failure of the
    // test just run.
    final said = switch (activity) {
      TorConnecting() => startingPercent != null,
      TorFailed() => _testFailed,
      _ => false,
    };
    final now = activity == null || said ? null : torActivityDetail(activity);
    // With a Tor of its own, the line under the choice says which one
    // each mode uses: the intro does not say it a second time.
    final intro = embedded
        ? 'A .onion address goes through Tor, and so do the public '
              'servers with Through Tor on.'
        : 'A .onion address goes through Tor, and so do the public '
              'servers with Through Tor on. This build has no '
              'Tor of its own: choose System below, with a Tor app such as '
              'Orbot running on this device.';

    // No semantic label on the glyph: the title beside it already
    // says the word, and a screen reader would say it twice.
    return SectionCard.glyph(
      glyph: const OnionIcon(),
      title: 'Tor',
      foot: Align(
        alignment: Alignment.centerLeft,
        child: PrimaryButton(
          label: _connecting ? 'Connecting…' : 'Test the connection',
          icon: LucideIcons.plug,
          busy: _connecting,
          onPressed: _connect,
        ),
      ),
      children: [
        Text(
          '$intro $priceRoute',
          style: tokens.bodySmall.copyWith(color: tokens.textMuted),
        ),
        const SizedBox(height: GerfautSpacing.md),
        ChoiceGroup<TorMode>(
          label: 'Tor',
          value: tor.mode,
          options: [
            for (final mode in TorMode.values)
              ChoiceOption(
                value: mode,
                label: mode.label,
                // Nothing built in means nothing to choose.
                enabled: embedded || mode != TorMode.embedded,
              ),
          ],
          onChanged: _setMode,
        ),
        const SizedBox(height: GerfautSpacing.sm),
        // The system proxy is whatever answers on a local port. On a
        // desktop that is the user's own daemon; on a phone the port is
        // first come, first served, and the app holding it learns every
        // .onion name and can answer for the server. The core says which
        // it is: where the port is not trusted, Automatic is the built-in
        // client and nothing else, and choosing the system one is said
        // for what it is. Until the status is in, the card assumes the
        // port is not.
        Text(switch ((tor.mode, status?.systemSocksTrusted ?? false)) {
          (TorMode.auto, true) =>
            'The Tor on this device if it answers, the built-in one '
                'otherwise.',
          (TorMode.auto, false) =>
            'The built-in Tor. A Tor app on this device is used only '
                'when you choose it below.',
          (TorMode.system, true) =>
            'Only the Tor on this device, at '
                '${tor.socksProxy ?? status?.socksProxy ?? '127.0.0.1:9050'}.',
          (TorMode.system, false) =>
            'Only the Tor on this device, at '
                '${tor.socksProxy ?? status?.socksProxy ?? '127.0.0.1:9050'}. '
                'On a phone any app can answer on that port and pose as '
                'Tor, which is why Automatic never falls back to it on a '
                'phone.',
          (TorMode.embedded, _) =>
            'Only the built-in Tor. The first connection takes a little '
                'longer while it starts.',
        }, style: tokens.bodySmall.copyWith(color: tokens.textMuted)),
        if (now != null) ...[
          const SizedBox(height: GerfautSpacing.sm),
          Text(now, style: tokens.bodySmall.copyWith(color: tokens.textMuted)),
        ],
        if (startingPercent != null) ...[
          const SizedBox(height: GerfautSpacing.sm),
          // A live region, read out in steps of ten: one fed every
          // second would have TalkBack say every step of the way.
          Semantics(
            liveRegion: true,
            child: Text(
              torStartingLine(startingPercent),
              style: tokens.bodySmall.copyWith(color: tokens.textMuted),
            ),
          ),
        ],
        if (_route != null) ...[
          const SizedBox(height: GerfautSpacing.sm),
          Text(
            'Reached through the ${_route!.via.label}.',
            style: tokens.bodySmall.copyWith(color: tokens.textMuted),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: GerfautSpacing.sm),
          Text(
            _error!,
            style: tokens.bodySmall.copyWith(color: tokens.textMuted),
          ),
        ],
      ],
    );
  }
}
