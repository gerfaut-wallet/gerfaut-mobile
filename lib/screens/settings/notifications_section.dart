import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../src/disguise.dart';
import '../../src/live.dart';
import '../../src/lock.dart';
import '../../src/models.dart';
import '../../src/notifications.dart';
import '../../src/format.dart';
import '../../src/state.dart';
import '../../theme/tokens.dart';
import '../../widgets/buttons.dart';
import '../../widgets/facts.dart';
import '../../widgets/section_card.dart';
import '../../widgets/select_field.dart';
import '../../widgets/setting_switch.dart';
import 'live_sheet.dart';

/// Live is explained before it is turned on, and only turned on from
/// the sheet that explains it. Every other choice applies at once.
Future<void> _choose(
  BuildContext context,
  WidgetRef ref,
  BackgroundCheck check,
) async {
  final current = ref.read(backgroundCheckProvider);
  if (check == BackgroundCheck.live) {
    if (current != BackgroundCheck.live) await showLiveSheet(context);
    return;
  }
  await ref.read(backgroundCheckProvider.notifier).set(check);
}

/// Turns [notice], the one of transactions or the one of timelocks, on
/// or off. On while nothing looks in the background, it would only ever
/// speak with the app open: the choice of how to look is put at once,
/// and closing the sheet keeps Off.
Future<void> turnNotice(
  BuildContext context,
  WidgetRef ref,
  NotifierProvider<NoticeNotifier, bool> notice,
  bool on,
) async {
  await ref.read(notice.notifier).set(on);
  if (!on || !context.mounted) return;
  if (!ref.read(notice)) return;
  if (ref.read(backgroundCheckProvider) != BackgroundCheck.off) return;
  final picked = await showGerfautChoiceSheet<BackgroundCheck>(
    context: context,
    heading: 'Check while Gerfaut is closed?',
    message: 'With Off, Gerfaut only notifies you while it is open.',
    value: BackgroundCheck.off,
    items: [for (final check in startingChecks) backgroundCheckItem(check)],
  );
  if (picked == null || picked == BackgroundCheck.off || !context.mounted) {
    return;
  }
  await _choose(context, ref, picked);
}

/// The settings card for what Gerfaut says on its own: a notice when a
/// sync finds a transaction, whether a notice names the wallet and the
/// amount, and how often to look while the app is closed. The last two
/// serve the notice of timelocks too, whose switch is on the card of
/// their alerts. The notices and the cadence are off until asked for;
/// the details are on.
class NotificationsSection extends ConsumerWidget {
  const NotificationsSection({super.key});

  /// Gerfaut's page in the system settings, where its notifications
  /// are turned back on. A trip out of the app the user asked for: the
  /// lock does not land on the way back.
  Future<void> _openSystemSettings(WidgetRef ref) async {
    final platform = ref.read(livePlatformProvider);
    await ref
        .read(lockProvider.notifier)
        .excursion(platform.openAppSettings, shown: (opened) => opened);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final transactions = ref.watch(notifyNewTxProvider);
    final on = ref.watch(noticesOnProvider);
    final details = ref.watch(notifyDetailsProvider);
    final refused = ref.watch(notificationsRefusedProvider);
    final cadence = ref.watch(backgroundCheckProvider);
    final disguised = ref.watch(disguiseProvider).disguised;

    return SectionCard(
      icon: LucideIcons.bell,
      title: 'Notifications',
      children: [
        // Disguised, nothing of the app's own is posted: a notification
        // is headed with its name. The switch reads off, as the
        // notifications are, and both settings are greyed, the line
        // under the first saying why. The choice itself is not touched:
        // it is back as it was once the disguise comes off.
        SettingSwitch(
          title: 'New transactions',
          hint: disguised
              ? disguisedNotificationsHint
              : 'A notification when a sync finds a transaction you have '
                    'not seen. Amounts follow the display unit and stay '
                    'hidden while balances are masked.',
          value: transactions && !disguised,
          onChanged: disguised
              ? null
              : (next) => turnNotice(context, ref, notifyNewTxProvider, next),
        ),
        if (refused && !disguised) ...[
          const SizedBox(height: GerfautSpacing.sm),
          // Amber: the setting says on, and nothing reaches the user.
          Semantics(
            liveRegion: true,
            child: Text(
              'Notifications are off for Gerfaut in the system settings.',
              style: tokens.bodySmall.copyWith(color: tokens.pending),
            ),
          ),
          const SizedBox(height: GerfautSpacing.sm),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: PrimaryButton(
              label: 'Open system settings',
              icon: LucideIcons.externalLink,
              onPressed: () => _openSystemSettings(ref),
            ),
          ),
        ],
        const SizedBox(height: GerfautSpacing.md),
        // What a notification says, the app lock aside: the switch alone
        // decides. Greyed while nothing is posted, both notices off or
        // the app disguised, and drawn as chosen, for when it is back.
        SettingSwitch(
          title: 'Show wallet and amount',
          hint:
              'Even while Gerfaut is locked. Off, a notification only says '
              'that a transaction came in or went out, or that a timelock '
              'is near.',
          value: details,
          onChanged: on && !disguised
              ? (next) => ref.read(notifyDetailsProvider.notifier).set(next)
              : null,
        ),
        const SizedBox(height: GerfautSpacing.md),
        FieldLabel('Check in the background', tokens: tokens),
        const SizedBox(height: GerfautSpacing.xs),
        GerfautSelect<BackgroundCheck>.items(
          label: 'Check in the background',
          value: cadence,
          items: [
            for (final check in BackgroundCheck.values)
              // Nothing to schedule while nothing would be said.
              backgroundCheckItem(check, enabled: on),
          ],
          onChanged: disguised ? null : (check) => _choose(context, ref, check),
        ),
        // When the check last looked, and what holds it back: the
        // reason a notice comes late, said where the cadence is chosen.
        if (on &&
            cadence.seconds > 0 &&
            cadence != BackgroundCheck.live &&
            !disguised &&
            !refused) ...[
          const SizedBox(height: GerfautSpacing.sm),
          const BackgroundCheckStatus(),
        ],
        // While the notices are blocked, Live waits for them: the line
        // above says why, and a status would only say it is stopped.
        if (on &&
            cadence == BackgroundCheck.live &&
            !disguised &&
            !refused) ...[
          const SizedBox(height: GerfautSpacing.sm),
          const _LiveStatus(),
        ],
        const SizedBox(height: GerfautSpacing.sm),
        Text(
          cadence == BackgroundCheck.live
              ? 'Live talks to your configured backend and to nothing '
                    'else. A check every 15 minutes stays scheduled under '
                    'it, for whenever Android stops Live.'
              : 'Syncs with your configured backend even when Gerfaut is '
                    'closed: the same servers, nothing else. Android checks '
                    'at most every 15 minutes and may delay it to save '
                    'battery.',
          style: tokens.bodySmall.copyWith(color: tokens.textMuted),
        ),
      ],
    );
  }
}

/// One cadence as the settings list it, in the field's menu and in the
/// choice put when the notice goes on.
GerfautSelectItem<BackgroundCheck> backgroundCheckItem(
  BackgroundCheck check, {
  bool enabled = true,
}) => GerfautSelectItem(
  value: check,
  title: check.label,
  subtitle: switch (check) {
    BackgroundCheck.live => 'A connection kept open, told within seconds',
    BackgroundCheck.off => 'Only while Gerfaut is open',
    _ => null,
  },
  enabled: enabled,
);

/// The choice put when the notice goes on with nothing looking in the
/// background: Live, a check every quarter hour, or Off as it stands.
/// The longer cadences stay in the field.
const List<BackgroundCheck> startingChecks = [
  BackgroundCheck.live,
  BackgroundCheck.quarterHour,
  BackgroundCheck.off,
];

/// Under a periodic cadence: when the background check last looked, and,
/// in amber with the way out, when Android holds it back.
class BackgroundCheckStatus extends ConsumerWidget {
  const BackgroundCheckStatus({super.key});

  /// The way out Android leaves: its own battery question for an app it
  /// runs rarely, the app's page in the system settings for a restricted
  /// one. Away and back, the reading follows by itself.
  Future<void> _fix(WidgetRef ref, BackgroundLimit held) async {
    if (held == BackgroundLimit.rare) {
      await ref.read(liveProvider.notifier).requestBatteryExemption();
    } else {
      final platform = ref.read(livePlatformProvider);
      await ref
          .read(lockProvider.notifier)
          .excursion(platform.openAppSettings, shown: (opened) => opened);
    }
    ref.invalidate(backgroundHeldProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    ref.watch(relativeClockProvider);
    // Nothing drawn until the vault answers: a line that would only say
    // "no check yet" for a frame is a line that lies.
    final last = ref.watch(lastBackgroundCheckProvider);
    final held =
        ref.watch(backgroundHeldProvider).value ?? BackgroundLimit.none;
    final heldText = heldLine(held);
    final muted = tokens.bodySmall.copyWith(color: tokens.textMuted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (last.hasValue)
          Semantics(
            liveRegion: true,
            child: Row(
              children: [
                Icon(LucideIcons.history, size: 16, color: tokens.textMuted),
                const SizedBox(width: GerfautSpacing.sm),
                Expanded(child: Text(lastCheckLine(last.value), style: muted)),
              ],
            ),
          ),
        if (heldText != null) ...[
          const SizedBox(height: GerfautSpacing.xs),
          Row(
            children: [
              Expanded(
                child: Text(
                  heldText,
                  style: tokens.bodySmall.copyWith(color: tokens.pending),
                ),
              ),
              const SizedBox(width: GerfautSpacing.sm),
              PrimaryButton(
                label: held == BackgroundLimit.rare ? 'Fix' : 'Open app info',
                onPressed: () => _fix(ref, held),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// When the background check last looked, in the words of the sync
/// lines.
String lastCheckLine(DateTime? at, {DateTime? now}) => at == null
    ? 'No background check yet'
    : 'Last background check: '
          '${relativeTime(at.millisecondsSinceEpoch ~/ 1000, now: now)}';

/// What Android's hold on the app means for the checks; null when it
/// holds nothing back.
String? heldLine(BackgroundLimit held) => switch (held) {
  BackgroundLimit.none => null,
  BackgroundLimit.rare =>
    'Android rarely runs background checks for apps you seldom open.',
  BackgroundLimit.restricted =>
    'Battery use is restricted for Gerfaut, so background checks may not '
        'run at all.',
};

/// Why the notification settings are greyed while the app is disguised.
const String disguisedNotificationsHint =
    'Off while the app is disguised: a notification would show the name '
    'Gerfaut. Live stops, and background checks post nothing.';

/// Where Live stands, always on screen while Live is chosen: how the
/// connection fares, a way to restart a service Android stopped, and
/// whether the battery exemption is missing.
class _LiveStatus extends ConsumerStatefulWidget {
  const _LiveStatus();

  @override
  ConsumerState<_LiveStatus> createState() => _LiveStatusState();
}

class _LiveStatusState extends ConsumerState<_LiveStatus> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(liveProvider.notifier).refresh());
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final live = ref.watch(liveProvider);
    final line = liveStatusLine(live);
    if (line == null) return const SizedBox.shrink();
    // No wallet to watch: off, said in grey, and no tap restarts it.
    final idle = live.noWallet;
    final stopped = !idle && !live.serviceRunning;
    final note = idle || stopped ? null : liveCoverageNote(live.status);
    final connected =
        !idle &&
        !stopped &&
        (live.status.state == WatchState.connected ||
            live.status.state == WatchState.polling);
    final color = idle
        ? tokens.textMuted
        : connected
        ? tokens.text
        : tokens.pending;
    final icon = idle || stopped
        ? LucideIcons.circlePause
        : connected
        ? LucideIcons.radio
        : LucideIcons.refreshCw;
    final row = Row(
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: GerfautSpacing.sm),
        Expanded(
          child: Text(line, style: tokens.bodySmall.copyWith(color: color)),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          liveRegion: true,
          button: stopped,
          child: stopped
              // Its own Material: the card is a decorated box, and a
              // ripple drawn under it would never show.
              ? Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(GerfautRadius.sm),
                    onTap: () => ref.read(liveProvider.notifier).restart(),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minHeight: GerfautTouch.target,
                      ),
                      child: row,
                    ),
                  ),
                )
              : Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: GerfautSpacing.xs,
                  ),
                  child: row,
                ),
        ),
        if (note != null) ...[
          const SizedBox(height: GerfautSpacing.xs),
          // Amber words, no panel: Live works, only not for everything,
          // and the line sits with the status it qualifies.
          Text(
            note.fact,
            style: tokens.bodySmall.copyWith(color: tokens.pending),
          ),
          if (note.remedy != null)
            Text(
              note.remedy!,
              style: tokens.bodySmall.copyWith(color: tokens.textMuted),
            ),
          const SizedBox(height: GerfautSpacing.xs),
        ],
        if (!live.batteryExempt)
          Row(
            children: [
              Expanded(
                child: Text(
                  'Battery: restricted. Android may stop Live and will '
                  'not let it restart by itself.',
                  style: tokens.bodySmall.copyWith(color: tokens.pending),
                ),
              ),
              const SizedBox(width: GerfautSpacing.sm),
              PrimaryButton(
                label: 'Fix',
                onPressed: () =>
                    ref.read(liveProvider.notifier).requestBatteryExemption(),
              ),
            ],
          ),
      ],
    );
  }
}
