// A send outlives the screen it was pressed on: through Tor a server can
// take a minute to answer, and the lock or the system's Back takes the
// screen away meanwhile. Held here, out of the screen, a send goes on
// wherever the user is. The screen opened again shows it still under
// way, or what came of it, and a failure that lands on no screen is said
// over the home page and the wallet's (`BroadcastFailureNotice`).
//
// Only a send is held. Leaving the screen drops anything else, as
// closing a form does.

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'bridge.dart';
import 'lock.dart';
import 'models.dart';
import 'state.dart';

/// How a send that failed is named, with the core's own words. Only a
/// failure known to come before any server had the transaction says it
/// was not sent; one nobody can place counts as maybe gone, the reading
/// that never leads to paying twice.
typedef SendFailureWords = ({String headline, String? advice, String detail});

SendFailureWords sendFailureWords(String? kind, String detail) =>
    switch (kind) {
      'broadcast' => (
        headline: 'The network refused this transaction.',
        advice: null,
        detail: detail,
      ),
      'broadcast_unsent' ||
      'backend_unavailable' ||
      'tor' ||
      'invalid_input' ||
      'private_material' ||
      'network_mismatch' => (
        headline: 'This transaction was not sent.',
        advice: null,
        detail: detail,
      ),
      _ => (
        headline: 'This transaction may have been sent.',
        advice:
            'No server confirmed that it took it. Sync before you pay again. '
            'Broadcasting this same transaction again is safe.',
        detail: detail,
      ),
    };

/// Where a send stands.
sealed class HeldSend {
  const HeldSend(this.preview);

  final TxPreview preview;
}

/// The transaction is on its way to the backend.
final class SendUnderWay extends HeldSend {
  const SendUnderWay(super.preview);
}

/// The backend took it.
final class SendDone extends HeldSend {
  const SendDone(super.preview, this.record);

  final RecentBroadcast record;
}

/// It failed; the transaction waits, to be sent again.
final class SendFailed extends HeldSend {
  const SendFailed(super.preview, this.words);

  final SendFailureWords words;
}

/// The last send, and those that failed with nobody to see it: oldest
/// first, one for each transaction.
typedef BroadcastDeskState = ({HeldSend? held, List<SendFailed> lost});

/// Whether the Broadcast screen is in front of the user, on a network.
typedef BroadcastInSight = bool Function(Network network);

class BroadcastDesk extends Notifier<BroadcastDeskState> {
  BroadcastInSight? _inSight;

  /// What came of the held send, not seen yet.
  bool _unseen = false;

  /// The transactions a server took since the start.
  final Set<(Network, String)> _landed = {};

  @override
  BroadcastDeskState build() => (held: null, lost: const []);

  /// A Broadcast screen is open. [inSight] also stands for the screen in
  /// [leave]: one still sliding away must not close the next one.
  void open(BroadcastInSight inSight) => _inSight = inSight;

  /// What came of the held send was drawn: seen, unless the screen that
  /// drew it was sliding away.
  void seen() {
    if (!ref.mounted || !_unseen) return;
    final held = state.held;
    if (held == null || !(_inSight?.call(held.preview.network) ?? false)) {
      return;
    }
    _unseen = false;
    if (held is SendFailed) dismissLost(held);
  }

  /// The screen of [inSight] is gone, and with it what it showed. A send
  /// under way stays held, as does an outcome nobody saw.
  void leave(BroadcastInSight inSight) {
    if (_inSight == inSight) _inSight = null;
    if (!ref.mounted || _inSight != null || _unseen) return;
    final held = state.held;
    if (held is SendUnderWay) return;
    // The lock is not the user leaving: nobody may have been there to
    // read the failure it takes away.
    if (held is SendFailed && ref.read(lockProvider).locked) {
      _unseen = true;
      state = (held: held, lost: _with(held));
      return;
    }
    _drop();
  }

  /// The user moves on from what came of the send held for [network].
  /// One held for another chain stays.
  void drop(Network network) {
    if (state.held?.preview.network == network) _drop();
  }

  void _drop() {
    _unseen = false;
    if (state.held != null) state = (held: null, lost: state.lost);
  }

  void dismissLost(SendFailed failure) {
    if (!state.lost.contains(failure)) return;
    state = (
      held: state.held,
      lost: [
        for (final lost in state.lost)
          if (lost != failure) lost,
      ],
    );
  }

  /// Every one is said until answered: what became of a payment is not
  /// for the next failure to hide.
  List<SendFailed> _with(SendFailed failure) => [
    ..._without(failure.preview),
    failure,
  ];

  List<SendFailed> _without(TxPreview preview) => [
    for (final lost in state.lost)
      if (lost.preview.network != preview.network ||
          lost.preview.txid != preview.txid)
        lost,
  ];

  /// Hands [preview] to its network. True when it went through with the
  /// screen no longer there to say so.
  Future<bool> send(TxPreview preview, String hex) async {
    final underWay = SendUnderWay(preview);
    _unseen = false;
    state = (held: underWay, lost: state.lost);
    // Held before the await: the vault keeps a transaction sent while
    // the lock took the screen away, and the list is read again all the
    // same, so its status is followed.
    final recent = ref.read(recentBroadcastsProvider(preview.network).notifier);
    HeldSend outcome;
    try {
      final report = await ref
          .read(bridgeProvider)
          .broadcastTransaction(preview.network, hex);
      recent.reload();
      outcome = SendDone(
        preview,
        RecentBroadcast(
          txid: report.txid,
          network: preview.network,
          hex: hex,
          backend: report.backend,
          at: report.at,
        ),
      );
    } on BridgeException catch (error) {
      outcome = SendFailed(
        preview,
        sendFailureWords(error.kind, error.message),
      );
    } catch (error, stack) {
      debugPrint('broadcast: $error\n$stack');
      outcome = SendFailed(preview, sendFailureWords(null, internalFailure));
    }
    if (!ref.mounted) return false;
    if (outcome is SendDone) _landed.add((preview.network, preview.txid));
    // Another send, on another network, took its place meanwhile.
    final current = identical(state.held, underWay);
    final sighted = current && (_inSight?.call(preview.network) ?? false);
    if (current) _unseen = !sighted;
    // What failed for a transaction that went through, before or since,
    // is no longer true.
    final landed = _landed.contains((preview.network, preview.txid));
    state = (
      held: current ? outcome : state.held,
      lost: switch (outcome) {
        SendDone() => _without(preview),
        final SendFailed failed when !sighted && (current || !landed) => _with(
          failed,
        ),
        _ => state.lost,
      },
    );
    return !sighted && outcome is SendDone;
  }
}

final broadcastDeskProvider =
    NotifierProvider<BroadcastDesk, BroadcastDeskState>(BroadcastDesk.new);
