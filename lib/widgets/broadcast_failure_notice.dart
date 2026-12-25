import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../screens/broadcast.dart';
import '../src/broadcast_desk.dart';
import '../src/format.dart';
import '../src/state.dart';
import '../theme/tokens.dart';
import 'buttons.dart';
import 'motion.dart';
import 'notice.dart';

/// Says a send that failed once Broadcast was gone from the screen, in
/// the words that screen would have used. It stays until it is answered:
/// what became of a payment is not a line that goes away by itself.
/// Amber, as there.
class BroadcastFailureNotice extends ConsumerWidget {
  const BroadcastFailureNotice({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lost = ref.watch(broadcastDeskProvider.select((desk) => desk.lost));
    return OpeningPlace(
      child: lost.isEmpty
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final failed in lost) _notice(context, ref, failed),
              ],
            ),
    );
  }

  Widget _notice(BuildContext context, WidgetRef ref, SendFailed lost) {
    // The transaction still waits on the screen, to be sent again.
    final waits =
        ref.watch(
          broadcastDeskProvider.select((desk) => identical(desk.held, lost)),
        ) &&
        ref.watch(settingsProvider).value?.activeNetwork ==
            lost.preview.network;
    final (:headline, :advice, :detail) = lost.words;
    final words = ref.watch(maskedProvider) ? maskFigures(detail) : detail;
    final dismiss = SecondaryButton(
      label: 'Dismiss',
      onPressed: () =>
          ref.read(broadcastDeskProvider.notifier).dismissLost(lost),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        GerfautSpacing.md,
        GerfautSpacing.sm,
        GerfautSpacing.md,
        0,
      ),
      child: GerfautNotice(
        tone: NoticeTone.info,
        liveRegion: true,
        message: advice == null ? headline : '$headline $advice',
        detail:
            '${truncateMiddle(lost.preview.txid, head: 8, tail: 8)}\n$words',
        actionsBelow: true,
        action: waits
            ? ConfirmActions(
                cancel: dismiss,
                confirm: PrimaryButton(
                  label: 'Open Broadcast',
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const BroadcastScreen(),
                    ),
                  ),
                ),
              )
            : dismiss,
      ),
    );
  }
}
