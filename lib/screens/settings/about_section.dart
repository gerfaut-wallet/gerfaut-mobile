import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../src/bridge.dart';
import '../../src/models.dart';
import '../../src/onboarding.dart';
import '../../src/updates.dart';
import '../../theme/tokens.dart';
import '../../widgets/buttons.dart';
import '../../widgets/section_card.dart';
import '../../widgets/setting_switch.dart';
import '../../widgets/status_pill.dart';
import '../welcome.dart';
import 'diagnostics_dialog.dart';

export '../../src/updates.dart' show appVersion;

/// What Gerfaut sends and to whom, on the site.
const String privacyPolicyUrl = 'https://gerfaut-wallet.com/privacy';

/// The About card: the version, a release check on demand and the
/// switch of the automatic one, the way back to the welcome tour and
/// the privacy policy.
///
/// Every 0.x version is a public beta: the card says so next to the
/// version, with one line on what that asks of you and a button to
/// report a problem. Both go away by themselves at 1.0.0; the button
/// that copies the diagnostics, beside it, stays.
class AboutSection extends ConsumerStatefulWidget {
  const AboutSection({super.key});

  @override
  ConsumerState<AboutSection> createState() => _AboutSectionState();
}

class _AboutSectionState extends ConsumerState<AboutSection> {
  bool _checkingUpdate = false;
  UpdateStatus? _updateResult;
  bool _updateFailed = false;

  @override
  void initState() {
    super.initState();
    // The switch and the Tor line say what the core holds now.
    ref.read(updateProvider.notifier).load();
  }

  Future<void> _checkForUpdates() async {
    setState(() {
      _checkingUpdate = true;
      _updateFailed = false;
      _updateResult = null;
    });
    try {
      final result = await ref.read(updateProvider.notifier).checkNow();
      if (!mounted) return;
      setState(() => _updateResult = result);
    } on BridgeException catch (error) {
      if (!mounted) return;
      // With a server reached through Tor the request only ever leaves
      // through Tor, and the core says so itself when Tor stood in the
      // way.
      setState(() => _updateFailed = error.kind != 'tor');
    } catch (_) {
      if (mounted) setState(() => _updateFailed = true);
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final result = _updateResult;
    // The core names the release, and the page it opens is ours to
    // choose, not the answer's.
    final newer = result?.available;
    final updates = ref.watch(updateProvider);
    final automatic = updates.automatic;
    final torDown = updates.status.torUnavailable;
    final beta = isBetaVersion(appVersion);
    // A Wrap for every pair of buttons: at a large text size the two
    // stack instead of running past the card.
    final version = SectionCard.untitled(
      // The diagnostics stay after the beta.
      foot: Wrap(
        spacing: GerfautSpacing.sm,
        runSpacing: GerfautSpacing.sm,
        children: [
          if (beta)
            PrimaryButton(
              label: 'Report a problem',
              icon: LucideIcons.messageSquareWarning,
              onPressed: () => launchUrl(
                Uri.parse(issuesPageUrl),
                mode: LaunchMode.externalApplication,
              ),
            ),
          SecondaryButton(
            label: 'Copy diagnostics',
            icon: LucideIcons.clipboardList,
            onPressed: () => showDiagnostics(context),
          ),
        ],
      ),
      children: [
        Wrap(
          spacing: GerfautSpacing.sm,
          runSpacing: GerfautSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Gerfaut $appVersion', style: tokens.bodySmall),
            if (beta)
              const StatusPill.tone(
                tone: PillTone.pending,
                icon: LucideIcons.flaskConical,
                label: 'Beta',
              ),
            Text(
              'for Android',
              style: tokens.bodySmall.copyWith(color: tokens.textMuted),
            ),
          ],
        ),
        if (beta) ...[
          const SizedBox(height: GerfautSpacing.sm),
          Text(
            'This is a public beta. Check addresses and amounts on your '
            'signing device, and report anything that looks wrong.',
            style: tokens.bodySmall.copyWith(color: tokens.textMuted),
          ),
        ],
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        version,
        _updates(tokens, result, newer, automatic, torDown),
        Wrap(
          spacing: GerfautSpacing.sm,
          runSpacing: GerfautSpacing.sm,
          children: [
            PrimaryButton(
              label: 'Show the welcome tour',
              icon: LucideIcons.compass,
              onPressed: () {
                ref.read(onboardingSeenProvider.notifier).replay();
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const WelcomeScreen(),
                  ),
                );
              },
            ),
            SecondaryButton(
              label: 'Privacy policy',
              icon: LucideIcons.shieldCheck,
              onPressed: () => launchUrl(
                Uri.parse(privacyPolicyUrl),
                mode: LaunchMode.externalApplication,
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// The release check: the automatic switch, then on the foot the
  /// button and what it found. Only where Gerfaut asks the site for its
  /// releases.
  Widget _updates(
    GerfautTokens tokens,
    UpdateStatus? result,
    String? newer,
    bool automatic,
    bool torDown,
  ) {
    final found = [
      if (_updateFailed)
        Padding(
          padding: const EdgeInsets.only(bottom: GerfautSpacing.sm),
          child: Text(
            'Could not check for updates. Try again later.',
            style: tokens.bodySmall.copyWith(color: tokens.textMuted),
          ),
        ),
      if (torDown)
        Padding(
          padding: const EdgeInsets.only(bottom: GerfautSpacing.sm),
          child: Text(
            'Tor could not be reached, so nothing was asked. Your server '
            'is reached through Tor, and this request only goes through '
            'Tor.',
            style: tokens.bodySmall.copyWith(color: tokens.textMuted),
          ),
        ),
      // Worded as on the desktop; the version is the one the site names.
      if (result != null)
        Padding(
          padding: const EdgeInsets.only(bottom: GerfautSpacing.sm),
          child: Text(
            newer == null
                ? 'You are up to date.'
                : 'Gerfaut $newer is available.',
            style: tokens.bodySmall.copyWith(color: tokens.textMuted),
          ),
        ),
      Wrap(
        spacing: GerfautSpacing.sm,
        runSpacing: GerfautSpacing.sm,
        children: [
          if (newer != null)
            PrimaryButton(
              label: 'Get $newer',
              onPressed: () => launchUrl(
                Uri.parse(releasePageUrl),
                mode: LaunchMode.externalApplication,
              ),
            ),
          // Beside "Get" it is the second choice; alone, the action
          // of the line.
          if (newer != null)
            SecondaryButton(
              label: _checkingUpdate ? 'Checking…' : 'Check for updates',
              icon: LucideIcons.refreshCw,
              busy: _checkingUpdate,
              onPressed: _checkForUpdates,
            )
          else
            PrimaryButton(
              label: _checkingUpdate ? 'Checking…' : 'Check for updates',
              icon: LucideIcons.refreshCw,
              busy: _checkingUpdate,
              onPressed: _checkForUpdates,
            ),
        ],
      ),
    ];
    return SectionCard(
      icon: LucideIcons.refreshCw,
      title: 'Updates',
      foot: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: found,
      ),
      children: [
        SettingSwitch(
          title: 'Check automatically',
          // Worded as on the desktop; the disguise is the phone's alone.
          hint:
              'Asks gerfaut-wallet.com for the latest version at most once '
              'a day while Gerfaut is unlocked, and downloads nothing. '
              'With a server reached through Tor it goes through Tor or not '
              'at all, and '
              'never while the app is disguised.',
          value: automatic,
          onChanged: (on) => ref.read(updateProvider.notifier).setAutomatic(on),
        ),
      ],
    );
  }
}
