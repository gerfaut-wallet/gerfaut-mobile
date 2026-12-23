import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../src/bridge.dart';
import '../src/clipboard.dart';
import '../src/descriptor.dart';
import '../src/models.dart';
import '../src/policy_text.dart';
import '../src/sentence.dart';
import '../src/state.dart';
import '../src/timelocks.dart';
import '../theme/tokens.dart';
import '../widgets/address_chip.dart';
import '../widgets/app_bar.dart';
import '../widgets/buttons.dart';
import '../widgets/facts.dart';
import '../widgets/load_failure.dart';
import '../widgets/motion.dart';
import '../widgets/notice.dart';
import '../widgets/status_pill.dart';
import '../widgets/toast.dart';
import '../widgets/readable_width.dart';

/// What the descriptor says: who can spend, under which locks, and
/// whether each path is open right now. One page per wallet, a tap
/// from the balance, and the same page for every wallet: a single key
/// gets three lines, a watched address one sentence and its address.
///
/// Nothing here is a balance, so the masked mode has nothing to hide:
/// a policy is structure, and the coin counts are structure too.
class PolicyScreen extends ConsumerWidget {
  const PolicyScreen({super.key, required this.walletId});

  final String walletId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final meta = ref.watch(snapshotProvider(walletId)).value?.meta;
    final name = meta?.name;
    final policy = ref.watch(policyProvider(walletId));

    return Scaffold(
      appBar: GerfautAppBar.text('Policy'),
      body: SafeArea(
        child: ReadableWidth(
          child: ListView(
            padding: const EdgeInsets.all(GerfautSpacing.md),
            children: [
              // The header carries the wallet's name: the bar says what the
              // page is, the body says whose policy it reads.
              if (name != null) ...[
                // As its owner wrote it: a name set in capitals is no
                // longer the name on the wallet list.
                Text(
                  name,
                  style: tokens.bodySmall.copyWith(color: tokens.textMuted),
                ),
                const SizedBox(height: GerfautSpacing.sm),
              ],
              switch (policy) {
                // A read that failed says so, whatever it carried before;
                // once Try again is under way, the placeholder shows it.
                // The failure and the placeholder fade into one another;
                // the cards stay out of any fade, being most of the page.
                AsyncError(:final error, isLoading: false) => FadeInPlace(
                  state: 'error',
                  child: LoadFailure(
                    what: 'The policy',
                    error: error,
                    centered: false,
                    onRetry: () => ref.invalidate(policyProvider(walletId)),
                  ),
                ),
                // Whatever the page has read stays up: a sync refetches the
                // policy, and a refresh under way still carries the last
                // snapshot, which is no reason to swap the cards for the
                // placeholder. Only a page that never had one waits.
                AsyncValue(value: final snapshot?) => _Loaded(
                  walletId: walletId,
                  snapshot: snapshot,
                  wallet: meta?.kind,
                ),
                _ => const FadeInPlace(
                  state: 'loading',
                  child: PolicyPlaceholder(),
                ),
              },
            ],
          ),
        ),
      ),
    );
  }
}

/// Two quiet blocks where the sentence and the first card will be: no
/// spinner, no shimmer, the shape of what is coming.
class PolicyPlaceholder extends StatelessWidget {
  const PolicyPlaceholder({super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    Widget block({required double height, double? width}) => Container(
      height: height,
      width: width,
      decoration: BoxDecoration(
        color: tokens.surfaceSunken,
        borderRadius: BorderRadius.circular(GerfautRadius.md),
      ),
    );
    return Semantics(
      label: 'Loading the policy',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          block(height: 20, width: 240),
          const SizedBox(height: GerfautSpacing.lg),
          block(height: 140),
        ],
      ),
    );
  }
}

/// The descriptor the page shows and copies: the wallet whole, its
/// receive and change branches as one multipath descriptor (`<0;1>`),
/// the form it was most likely imported in. The core reads the policy
/// from the receive branch alone, and that one copied elsewhere would
/// watch the wallet without its change. When the two do not make one
/// descriptor, the receive one, as before.
String shownDescriptor(PolicySnapshot snapshot, WalletKind? wallet) {
  if (wallet is! DescriptorsKind) return snapshot.descriptor;
  final internal = wallet.internal;
  if (internal == null || wallet.external != snapshot.descriptor) {
    return snapshot.descriptor;
  }
  return multipathDescriptor(wallet.external, internal) ?? snapshot.descriptor;
}

class _Loaded extends StatelessWidget {
  const _Loaded({required this.walletId, required this.snapshot, this.wallet});

  final String walletId;
  final PolicySnapshot snapshot;

  /// What the vault holds of the wallet: its two branches, when it has.
  final WalletKind? wallet;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final sentence = Text(describePolicy(snapshot), style: tokens.body);

    if (snapshot.kind == PolicyKind.address) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          sentence,
          const SizedBox(height: GerfautSpacing.md),
          Align(
            alignment: Alignment.centerLeft,
            child: AddressChip(value: snapshot.descriptor, head: 10, tail: 8),
          ),
        ],
      );
    }

    // A single key has one path and it is open: a card would say the
    // sentence a second time. The page keeps to its three lines. The
    // others come in the core's reading order, the primary path first.
    final cards = snapshot.kind == PolicyKind.singleKey
        ? const <Widget>[]
        : [
            for (final branch in snapshot.branches)
              Padding(
                padding: const EdgeInsets.only(bottom: GerfautSpacing.gutter),
                child: _BranchCard(branch: branch, snapshot: snapshot),
              ),
          ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        sentence,
        _TimelockNote(walletId: walletId),
        const SizedBox(height: GerfautSpacing.lg),
        ...cards,
        if (snapshot.hasTimeBasedLocks) ...[
          // Said once, under the cards: every clock on this page is this
          // device's, and the chain's median time trails it.
          Text(
            "Time locks compare against this device's clock; "
            'the chain can lag by up to two hours.',
            style: tokens.bodySmall.copyWith(color: tokens.textMuted),
          ),
          const SizedBox(height: GerfautSpacing.lg),
        ] else if (cards.isNotEmpty)
          const SizedBox(height: GerfautSpacing.sm + GerfautSpacing.xs),
        _KeysSection(keys: snapshot.keys),
        const SizedBox(height: GerfautSpacing.lg),
        _DescriptorSection(
          descriptor: shownDescriptor(snapshot, wallet),
          policy: snapshot.policy,
        ),
      ],
    );
  }
}

/// The timelock alert of the wallet, when the core has one: what opens
/// and when, with a way to mute it. Muted, it turns neutral and says
/// what brings it back.
class _TimelockNote extends ConsumerStatefulWidget {
  const _TimelockNote({required this.walletId});

  final String walletId;

  @override
  ConsumerState<_TimelockNote> createState() => _TimelockNoteState();
}

class _TimelockNoteState extends ConsumerState<_TimelockNote> {
  bool _saving = false;

  /// The answer to a tap is said aloud; the note found on the page as it
  /// opens is not.
  bool _answered = false;
  String? _failure;

  Future<void> _mute(bool muted) async {
    if (_saving) return;
    // Held before the await: the alerts are read again even if the page
    // was left meanwhile.
    final container = ProviderScope.containerOf(context, listen: false);
    setState(() {
      _saving = true;
      _answered = true;
      _failure = null;
    });
    String? failure;
    try {
      await ref.read(bridgeProvider).muteTimelockAlert(widget.walletId, muted);
      if (!mounted) return container.invalidate(timelockAlertsProvider);
      ref.invalidate(timelockAlertsProvider);
      await ref.read(timelockAlertsProvider.future);
    } on BridgeException catch (error) {
      failure = sentence(error.message);
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          _failure = failure;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final alert = ref.watch(timelockAlertProvider(widget.walletId));
    final muted = alert?.muted;
    final failure = _failure;
    return OpeningPlace(
      child: alert == null
          ? null
          : Padding(
              padding: const EdgeInsets.only(top: GerfautSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (muted == null)
                    GerfautNotice(
                      tone: NoticeTone.info,
                      icon: timelockGlyph(alert),
                      liveRegion: _answered,
                      message: '${timelockSentence(alert, counted: true)}.',
                      actionsBelow: true,
                      action: SecondaryButton(
                        label: 'Mute',
                        icon: LucideIcons.bellOff,
                        busy: _saving,
                        onPressed: _saving ? null : () => _mute(true),
                      ),
                    )
                  else
                    _MutedPanel(
                      message: mutedSentence(muted),
                      liveRegion: _answered,
                      action: SecondaryButton(
                        label: 'Unmute',
                        icon: LucideIcons.bell,
                        busy: _saving,
                        onPressed: _saving ? null : () => _mute(false),
                      ),
                    ),
                  if (failure != null)
                    Padding(
                      padding: const EdgeInsets.only(top: GerfautSpacing.xs),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          failure,
                          style: tokens.bodySmall.copyWith(
                            color: tokens.textMuted,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}

/// The note once muted, in the anatomy of a [GerfautNotice] and in
/// neutrals: nothing here asks for attention any more.
class _MutedPanel extends StatelessWidget {
  const _MutedPanel({
    required this.message,
    required this.action,
    required this.liveRegion,
  });

  final String message;
  final Widget action;
  final bool liveRegion;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final style = tokens.bodySmall.copyWith(color: tokens.textMuted);
    return Semantics(
      container: true,
      liveRegion: liveRegion,
      child: Container(
        padding: const EdgeInsets.all(GerfautSpacing.sm + GerfautSpacing.xs),
        decoration: BoxDecoration(
          color: tokens.surfaceSunken,
          borderRadius: BorderRadius.circular(GerfautRadius.md),
          border: Border.all(color: tokens.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FirstLine(
                  style: style,
                  child: Icon(
                    LucideIcons.bellOff,
                    size: 16,
                    color: tokens.textMuted,
                  ),
                ),
                const SizedBox(width: GerfautSpacing.sm),
                Expanded(child: Text(message, style: style)),
              ],
            ),
            const SizedBox(height: GerfautSpacing.sm),
            Align(
              alignment: Alignment.centerRight,
              child: TintedSurface(child: action),
            ),
          ],
        ),
      ),
    );
  }
}

/// One way to spend: its role, its condition in words, the keys it
/// names, its locks one a line, and where it stands.
class _BranchCard extends StatelessWidget {
  const _BranchCard({required this.branch, required this.snapshot});

  final PolicyBranch branch;
  final PolicySnapshot snapshot;

  /// The keys the condition names, in order of first mention.
  List<PolicyKey> _keysOf(PolicyCondition condition) {
    final ids = <String>{};
    void walk(PolicyCondition c) {
      switch (c) {
        case KeyCondition(:final keyId):
          ids.add(keyId);
        case ThreshCondition(:final items):
          items.forEach(walk);
        case AfterCondition() || OlderCondition() || PreimageCondition():
          break;
      }
    }

    walk(condition);
    return [for (final id in ids) ?snapshot.keyById(id)];
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final keys = _keysOf(branch.condition);
    final status = describeBranchState(branch);
    final date = status.date;
    final progress = status.progress;
    final nextCoin = status.nextCoin;
    final waiting = status.waiting;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(GerfautSpacing.md),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(GerfautRadius.lg),
        border: Border.all(color: tokens.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FieldLabel(branch.label, tokens: tokens),
          const SizedBox(height: GerfautSpacing.sm),
          _ConditionText(
            line: describeCondition(branch.condition, snapshot),
            tokens: tokens,
          ),
          if (keys.isNotEmpty) ...[
            const SizedBox(height: GerfautSpacing.sm + GerfautSpacing.xs),
            Wrap(
              spacing: GerfautSpacing.sm,
              runSpacing: GerfautSpacing.sm,
              children: [for (final key in keys) _KeyPill(policyKey: key)],
            ),
          ],
          if (branch.timelocks.isNotEmpty) ...[
            const SizedBox(height: GerfautSpacing.sm + GerfautSpacing.xs),
            for (final lock in branch.timelocks)
              Padding(
                padding: const EdgeInsets.only(bottom: GerfautSpacing.xs),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FirstLine(
                      style: tokens.bodySmall,
                      child: Icon(
                        LucideIcons.clock,
                        size: 14,
                        color: tokens.textMuted,
                        semanticLabel: 'Timelock',
                      ),
                    ),
                    const SizedBox(width: GerfautSpacing.sm),
                    Expanded(
                      child: Text(
                        describeTimelock(lock),
                        style: tokens.bodySmall.copyWith(
                          color: tokens.textMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: GerfautSpacing.sm + GerfautSpacing.xs),
          _StatePill(status: status),
          if (waiting != null) ...[
            const SizedBox(height: GerfautSpacing.sm),
            // Counted as locked by the pill, and a block from open.
            Text(
              waiting,
              style: tokens.label.copyWith(color: tokens.textMuted),
            ),
          ],
          if (nextCoin != null) ...[
            const SizedBox(height: GerfautSpacing.sm),
            // What the pill leaves out: how long the coin that opens
            // first still waits, in blocks and in time.
            Wrap(
              spacing: GerfautSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FieldLabel('Next coin', tokens: tokens),
                Text(
                  nextCoin,
                  style: tokens.bodySmall.copyWith(color: tokens.text),
                ),
              ],
            ),
          ],
          if (date != null) ...[
            const SizedBox(height: GerfautSpacing.sm),
            Text(
              'Around $date',
              style: tokens.label.copyWith(color: tokens.textMuted),
            ),
          ],
          if (progress != null) ...[
            const SizedBox(height: GerfautSpacing.sm),
            LockProgress(progress: progress),
          ],
        ],
      ),
    );
  }
}

/// The condition as a phrase; a nested threshold puts its parts on
/// their own lines, one level in.
class _ConditionText extends StatelessWidget {
  const _ConditionText({
    required this.line,
    required this.tokens,
    this.depth = 0,
  });

  final ConditionLine line;
  final GerfautTokens tokens;
  final int depth;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          line.text,
          style: depth == 0
              ? tokens.body
              : tokens.bodySmall.copyWith(color: tokens.textMuted),
        ),
        for (final child in line.children)
          Padding(
            padding: const EdgeInsets.only(
              left: GerfautSpacing.md,
              top: GerfautSpacing.xs,
            ),
            child: _ConditionText(
              line: child,
              tokens: tokens,
              depth: depth + 1,
            ),
          ),
      ],
    );
  }
}

/// A key as a neutral chip: its label, then its fingerprint in the
/// data face. No colour: a key is not a state.
class _KeyPill extends StatelessWidget {
  const _KeyPill({required this.policyKey});

  final PolicyKey policyKey;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final fingerprint = policyKey.fingerprint;
    return Semantics(
      label: fingerprint == null
          ? policyKey.label
          : '${policyKey.label}, fingerprint $fingerprint',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: GerfautSpacing.sm,
          vertical: GerfautSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: tokens.surfaceSunken,
          borderRadius: BorderRadius.circular(GerfautRadius.full),
          border: Border.all(color: tokens.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              policyKey.label,
              style: tokens.label.copyWith(color: tokens.text),
            ),
            if (fingerprint != null) ...[
              const SizedBox(width: GerfautSpacing.sm),
              Text(
                fingerprint,
                // Compared character by character with a device: the
                // data size, never smaller.
                style: tokens.data.copyWith(color: tokens.textMuted),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The state pill of a branch, its tone mapped to the system's three:
/// the confirmed green with a check when open, the pending amber with a
/// clock when it opens soon, neutral otherwise.
class _StatePill extends StatelessWidget {
  const _StatePill({required this.status});

  final BranchStatus status;

  @override
  Widget build(BuildContext context) {
    final (PillTone tone, IconData icon) = switch (status.tone) {
      StateTone.open => (PillTone.confirmed, LucideIcons.check),
      StateTone.soon => (PillTone.pending, LucideIcons.clock),
      StateTone.far => (PillTone.neutral, LucideIcons.clock),
      StateTone.idle => (PillTone.neutral, LucideIcons.circleDashed),
      StateTone.secret => (PillTone.neutral, LucideIcons.keyRound),
    };
    return StatusPill.tone(
      tone: tone,
      icon: icon,
      label: status.label,
      semanticLabel: 'State: ${status.label}',
    );
  }
}

/// How far along the nearest coin's wait is: a 4px track in the sunken
/// surface, filled in the border colour. Neutrals only; the colour of
/// the state is the pill's to give.
class LockProgress extends StatelessWidget {
  const LockProgress({super.key, required this.progress});

  /// 0 to 1.
  final double progress;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final percent = (progress * 100).round();
    return Semantics(
      label: '$percent% of the wait is behind',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(GerfautRadius.full),
        child: Container(
          height: 4,
          width: double.infinity,
          color: tokens.surfaceSunken,
          child: Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: progress.clamp(0.0, 1.0),
              child: Container(color: tokens.border),
            ),
          ),
        ),
      ),
    );
  }
}

/// The keys of the policy: label and fingerprint, then origin path and
/// the key itself, shortened. Selectable, so a fingerprint can be
/// checked against a signing device by copying it out.
class _KeysSection extends StatelessWidget {
  const _KeysSection({required this.keys});

  final List<PolicyKey> keys;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final mono = tokens.data.copyWith(color: tokens.textMuted);
    final name = tokens.bodySmall.copyWith(
      fontWeight: FontWeight.w500,
      fontVariations: const [FontVariation('wght', 500)],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FieldLabel('Keys', tokens: tokens),
        const SizedBox(height: GerfautSpacing.sm),
        Container(
          decoration: BoxDecoration(
            color: tokens.surface,
            borderRadius: BorderRadius.circular(GerfautRadius.lg),
            border: Border.all(color: tokens.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, key) in keys.indexed) ...[
                if (index > 0)
                  Divider(
                    height: 1,
                    thickness: 1,
                    color: tokens.border.withValues(alpha: 0.5),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: GerfautSpacing.md,
                    vertical: GerfautSpacing.sm + GerfautSpacing.xs,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SelectableText.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: key.label, style: name),
                            if (key.fingerprint != null)
                              TextSpan(
                                text: '  ·  ${key.fingerprint}',
                                style: mono,
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 2),
                      SelectableText(
                        key.originPath == null
                            ? key.keyShort
                            : '${key.originPath}  ·  ${key.keyShort}',
                        style: tokens.data,
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// The descriptor as imported, behind a disclosure closed by default,
/// with the normalized policy under it. Both wrap in a box of their
/// own that scrolls past a set height, the way the raw transaction
/// does: a descriptor is one long string, and a line that scrolls
/// sideways hides most of it behind the edge of the phone.
class _DescriptorSection extends StatefulWidget {
  const _DescriptorSection({required this.descriptor, required this.policy});

  final String descriptor;
  final String policy;

  @override
  State<_DescriptorSection> createState() => _DescriptorSectionState();
}

class _DescriptorSectionState extends State<_DescriptorSection> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          button: true,
          expanded: _open,
          child: InkWell(
            borderRadius: BorderRadius.circular(GerfautRadius.sm),
            onTap: () => setState(() => _open = !_open),
            child: Container(
              // A full touch target around a one-line disclosure.
              constraints: const BoxConstraints(minHeight: GerfautTouch.target),
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _open ? LucideIcons.chevronDown : LucideIcons.chevronRight,
                    size: 14,
                    color: tokens.textMuted,
                  ),
                  const SizedBox(width: GerfautSpacing.xs),
                  Flexible(child: FieldLabel('Descriptor', tokens: tokens)),
                ],
              ),
            ),
          ),
        ),
        // The descriptor opens its place rather than pushing the page
        // down in one jump.
        OpeningPlace(child: _open ? _disclosed(tokens) : null),
      ],
    );
  }

  Widget _disclosed(GerfautTokens tokens) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: GerfautSpacing.xs),
        _CodeBox(
          text: widget.descriptor,
          style: tokens.data,
          copyTooltip: 'Copy descriptor',
        ),
        const SizedBox(height: GerfautSpacing.sm),
        Text('Read as', style: tokens.label.copyWith(color: tokens.textMuted)),
        const SizedBox(height: GerfautSpacing.xs),
        _CodeBox(
          text: widget.policy,
          style: tokens.data.copyWith(color: tokens.textMuted),
          copyTooltip: 'Copy policy',
        ),
      ],
    );
  }
}

/// A string to read whole and to copy: a descriptor, a policy. It wraps
/// to the width of the screen inside a sunken box that scrolls past
/// [maxHeight], and the copy button has a column of its own on the
/// right, reserved by the padding, so it never sits on a character.
class _CodeBox extends ConsumerStatefulWidget {
  const _CodeBox({
    required this.text,
    required this.style,
    required this.copyTooltip,
  });

  /// Tall enough for a multisig descriptor, short enough to leave the
  /// keys above it on screen.
  static const double maxHeight = 180;

  final String text;
  final TextStyle style;
  final String copyTooltip;

  @override
  ConsumerState<_CodeBox> createState() => _CodeBoxState();
}

class _CodeBoxState extends ConsumerState<_CodeBox> {
  bool _copied = false;

  Future<void> _copy() async {
    // A descriptor names every address of a wallet, present and future,
    // and the policy read off it says who can spend and when. Neither
    // belongs in the system's clipboard preview or its history.
    final timed = await ref.read(sensitiveClipboardProvider).copy(widget.text);
    if (!mounted) return;
    setState(() => _copied = true);
    Toast.of(context).show(copiedWords('Copied', timed: timed));
    await Future<void>.delayed(GerfautMotion.hold);
    if (mounted) setState(() => _copied = false);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    return Stack(
      children: [
        Container(
          width: double.infinity,
          constraints: const BoxConstraints(maxHeight: _CodeBox.maxHeight),
          decoration: BoxDecoration(
            color: tokens.surfaceSunken,
            borderRadius: BorderRadius.circular(GerfautRadius.md),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              GerfautSpacing.md,
              GerfautSpacing.md,
              GerfautSpacing.xxl,
              GerfautSpacing.md,
            ),
            child: Text(widget.text, style: widget.style),
          ),
        ),
        Positioned(
          top: GerfautSpacing.xs,
          right: GerfautSpacing.xs,
          child: IconButton(
            onPressed: _copy,
            tooltip: widget.copyTooltip,
            iconSize: 16,
            icon: CopyGlyph(copied: _copied, color: tokens.textMuted),
          ),
        ),
      ],
    );
  }
}
