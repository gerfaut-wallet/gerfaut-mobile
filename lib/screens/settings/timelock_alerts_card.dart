import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../src/bridge.dart';
import '../../src/disguise.dart';
import '../../src/models.dart';
import '../../src/notifications.dart';
import '../../src/sentence.dart';
import '../../src/state.dart';
import '../../src/timelocks.dart';
import '../../theme/tokens.dart';
import '../../widgets/choice_group.dart';
import '../../widgets/load_failure.dart';
import '../../widgets/motion.dart';
import '../../widgets/section_card.dart';
import '../../widgets/select_field.dart';
import '../../widgets/setting_switch.dart';
import '../../widgets/wallet_icon.dart';
import 'fields.dart';
import 'notifications_section.dart';

/// The reminders on offer, in days before a path opens.
const List<int> offeredReminders = [90, 30, 14, 7, 3, 1];

/// The reminders the settings list: those on offer and any other already
/// set in [alerts], furthest first. They hold for every wallet, so the
/// furthest threshold in use decides, the settings' or the one a wallet
/// has of its [own]. One that none of them reaches would say nothing, and
/// is left out.
List<int> listedReminders(
  TimelockAlerts alerts, [
  Iterable<WalletTimelockAlerts> own = const [],
]) {
  final reach = [
    alerts.threshold.seconds,
    for (final rules in own)
      if (rules.enabled) ?rules.threshold?.seconds,
  ].reduce(math.max);
  final all = {...offeredReminders, ...alerts.reminders}.toList()
    ..sort((a, b) => b.compareTo(a));
  return [
    for (final days in all)
      if (days * ThresholdUnit.days.seconds < reach) days,
  ];
}

/// The settings card of the timelock alerts: what tells that a path is
/// about to open, how near is near, for which paths, and what one wallet
/// does its own way. Every way to be told is off until asked for.
class TimelockAlertsCard extends ConsumerStatefulWidget {
  const TimelockAlertsCard({super.key});

  @override
  ConsumerState<TimelockAlertsCard> createState() => _TimelockAlertsCardState();
}

class _TimelockAlertsCardState extends ConsumerState<TimelockAlertsCard> {
  /// The vault refused the last change: the control is back at what it
  /// holds, and the card says so until a change goes through.
  bool _refused = false;

  Future<void> _offer(TimelockAlertsChange change) async {
    final shown = await ref
        .read(timelockSettingsProvider.notifier)
        .offer(change);
    if (!mounted || shown == Shown.overtaken) return;
    setState(() => _refused = shown == Shown.refused);
  }

  void _remind(List<int> reminders, int days, bool on) {
    final next = {...reminders};
    on ? next.add(days) : next.remove(days);
    _offer(
      TimelockAlertsChange(
        reminders: next.toList()..sort((a, b) => b.compareTo(a)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    if (ref.watch(settingsProvider).value == null) {
      return const SectionCard(
        icon: LucideIcons.clock,
        title: 'Timelock alerts',
        children: [SettingsPending(what: 'The timelock alerts')],
      );
    }
    final alerts = ref.watch(timelockSettingsProvider);
    final notify = ref.watch(notifyTimelocksProvider);
    final disguised = ref.watch(disguiseProvider).disguised;
    final told = notify || alerts.badge || alerts.onTop;
    final wallets = ref.watch(walletsProvider).value ?? const [];
    final reminders = listedReminders(
      alerts,
      wallets.map((wallet) => wallet.timelockAlerts),
    );

    return SectionCard(
      icon: LucideIcons.clock,
      title: 'Timelock alerts',
      children: [
        SettingSwitch(
          title: 'Notify me',
          hint: disguised
              ? disguisedNotificationsHint
              : 'When a timelock gets near, at each reminder, and when its '
                    'path opens.',
          value: notify && !disguised,
          onChanged: disguised
              ? null
              : (next) =>
                    turnNotice(context, ref, notifyTimelocksProvider, next),
        ),
        const SizedBox(height: GerfautSpacing.md),
        SettingSwitch(
          title: 'Mark in the wallet list',
          hint: 'The time left, next to the wallet.',
          value: alerts.badge,
          onChanged: (next) => _offer(TimelockAlertsChange(badge: next)),
        ),
        const SizedBox(height: GerfautSpacing.md),
        SettingSwitch(
          title: 'Move to the top of the list',
          hint:
              'Only while the alert lasts. Your own order stays as it '
              'is.',
          value: alerts.onTop,
          onChanged: (next) => _offer(TimelockAlertsChange(onTop: next)),
        ),
        const SizedBox(height: GerfautSpacing.md),
        // Never greyed: the pages named under it follow it with every
        // alert off.
        ThresholdField(
          label: 'Near means less than',
          hint: 'Also what the Policy page and the UTXO list show in amber.',
          value: alerts.threshold,
          onChanged: (next) => _offer(TimelockAlertsChange(threshold: next)),
        ),
        const SizedBox(height: GerfautSpacing.md),
        _PathsChoice(
          label: 'Paths',
          value: alerts.paths,
          onChanged: told
              ? (next) => _offer(TimelockAlertsChange(paths: next))
              : null,
        ),
        OpeningPlace(
          child: reminders.isEmpty
              ? null
              : Padding(
                  padding: const EdgeInsets.only(top: GerfautSpacing.md),
                  child: _Reminders(
                    days: reminders,
                    set: alerts.reminders,
                    onChanged: notify && !disguised
                        ? (days, on) => _remind(alerts.reminders, days, on)
                        : null,
                  ),
                ),
        ),
        OpeningPlace(
          child: _refused
              ? Padding(
                  padding: const EdgeInsets.only(top: GerfautSpacing.sm),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      'The setting could not be saved.',
                      style: tokens.bodySmall.copyWith(color: tokens.textMuted),
                    ),
                  ),
                )
              : null,
        ),
        const SizedBox(height: GerfautSpacing.lg),
        _PerWallet(alerts: alerts, told: told),
      ],
    );
  }
}

/// The name of a setting, in the weight of the switches' names.
class _SettingName extends StatelessWidget {
  const _SettingName(this.name);

  final String name;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    return Text(
      name,
      style: tokens.bodySmall.copyWith(
        fontWeight: FontWeight.w500,
        fontVariations: const [FontVariation('wght', 500)],
      ),
    );
  }
}

/// A number and its unit: under how much left a timelock is near.
///
/// Seeded from the vault, committed on blur or submit, as the gap limit
/// is; a number out of bounds gives way to the one in place. Another
/// unit keeps about the same wait: 30 days read as 4,320 blocks, not as
/// the five hours of 30 blocks.
class ThresholdField extends StatefulWidget {
  const ThresholdField({
    super.key,
    required this.label,
    this.hint,
    this.semanticLabel,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final String? hint;

  /// Read in place of [label], for a field that repeats in a list.
  final String? semanticLabel;
  final TimelockThreshold value;

  /// Called with a value within the bounds, other than [value].
  final ValueChanged<TimelockThreshold> onChanged;

  @override
  State<ThresholdField> createState() => _ThresholdFieldState();
}

class _ThresholdFieldState extends State<ThresholdField> {
  late final TextEditingController _number = TextEditingController(
    text: '${widget.value.value}',
  );
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
    });
  }

  @override
  void didUpdateWidget(ThresholdField old) {
    super.didUpdateWidget(old);
    // A number being typed is left alone; a unit just picked is not
    // typed, and brings its own number. Compared with what is written,
    // not with the value before: a number the vault refused goes even
    // when the value never moved.
    if (_focus.hasFocus && old.value.unit == widget.value.unit) return;
    final held = '${widget.value.value}';
    if (_number.text != held) _number.text = held;
  }

  @override
  void dispose() {
    _focus.dispose();
    _number.dispose();
    super.dispose();
  }

  /// The value typed, or null when it is no value of the unit.
  TimelockThreshold? get _typed {
    final unit = widget.value.unit;
    final number = int.tryParse(_number.text.trim());
    if (number == null || number < 1 || number > unit.max) return null;
    return TimelockThreshold(unit, number);
  }

  void _commit() {
    final typed = _typed;
    _number.text = '${(typed ?? widget.value).value}';
    if (typed != null && typed != widget.value) widget.onChanged(typed);
  }

  void _pick(ThresholdUnit unit) {
    if (unit == widget.value.unit) return;
    widget.onChanged((_typed ?? widget.value).inUnit(unit));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final spoken = widget.semanticLabel ?? widget.label;
    final hint = widget.hint;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SettingName(widget.label),
        const SizedBox(height: GerfautSpacing.xs),
        Row(
          children: [
            SizedBox(
              // The most blocks it takes is the widest it holds.
              width: CountField.widthFor(
                context,
                tokens,
                characters: '${ThresholdUnit.blocks.max}'.length,
              ),
              child: CountField(
                label: spoken,
                controller: _number,
                hint: '1-${widget.value.unit.max}',
                focusNode: _focus,
                onSubmitted: _commit,
                tokens: tokens,
              ),
            ),
            const SizedBox(width: GerfautSpacing.sm),
            Expanded(
              child: ChoiceGroup<ThresholdUnit>(
                label: '$spoken, unit',
                value: widget.value.unit,
                options: [
                  for (final unit in ThresholdUnit.values)
                    ChoiceOption(value: unit, label: unit.label),
                ],
                onChanged: _pick,
              ),
            ),
          ],
        ),
        if (hint != null) ...[
          const SizedBox(height: GerfautSpacing.xs),
          Text(hint, style: tokens.bodySmall.copyWith(color: tokens.textMuted)),
        ],
      ],
    );
  }
}

/// Which paths are followed. A null [onChanged] greys the choice, drawn
/// as chosen, at the opacity of every disabled control.
class _PathsChoice extends StatelessWidget {
  const _PathsChoice({
    required this.label,
    this.semanticLabel,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final String? semanticLabel;
  final AlertPaths value;
  final ValueChanged<AlertPaths>? onChanged;

  @override
  Widget build(BuildContext context) {
    final onChanged = this.onChanged;
    final enabled = onChanged != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SettingName(label),
        const SizedBox(height: GerfautSpacing.xs),
        Opacity(
          opacity: enabled ? 1 : 0.45,
          child: ChoiceGroup<AlertPaths>(
            label: semanticLabel ?? label,
            value: value,
            options: [
              for (final paths in AlertPaths.values)
                ChoiceOption(
                  value: paths,
                  label: paths.label,
                  enabled: enabled,
                ),
            ],
            onChanged: (next) {
              if (next != value) onChanged?.call(next);
            },
          ),
        ),
      ],
    );
  }
}

/// The boxes of the reminders, on one line while they fit it, two to a
/// line past three.
class _Reminders extends StatelessWidget {
  const _Reminders({
    required this.days,
    required this.set,
    required this.onChanged,
  });

  final List<int> days;
  final List<int> set;

  /// Null greys them, drawn as ticked.
  final void Function(int days, bool on)? onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SettingName('Remind me again'),
        Semantics(
          container: true,
          explicitChildNodes: true,
          label: 'Remind me again',
          child: Opacity(
            opacity: onChanged == null ? 0.45 : 1,
            // The boxes' own margin stands in for the gap between them;
            // the first of each line lines up with the names above.
            child: Transform.translate(
              offset: const Offset(-GerfautSpacing.gutter, 0),
              child: LayoutBuilder(
                builder: (context, room) => Wrap(
                  children: [
                    for (final item in days)
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          minWidth: days.length > 3
                              ? (room.maxWidth / 2).floorToDouble()
                              : 0,
                        ),
                        child: _ReminderBox(
                          days: item,
                          ticked: set.contains(item),
                          onChanged: onChanged == null
                              ? null
                              : (on) => onChanged!(item, on),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ReminderBox extends StatelessWidget {
  const _ReminderBox({
    required this.days,
    required this.ticked,
    required this.onChanged,
  });

  final int days;
  final bool ticked;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final onChanged = this.onChanged;
    void turn() {
      // The click of a box ticked or cleared.
      HapticFeedback.selectionClick();
      onChanged!(!ticked);
    }

    // One node, and one keyboard stop, the box's: it is read with its
    // days. The ripple needs a Material over the card's fill.
    return MergeSemantics(
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          canRequestFocus: false,
          borderRadius: BorderRadius.circular(GerfautRadius.sm),
          onTap: onChanged == null ? null : turn,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: GerfautTouch.target),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Checkbox(
                  value: ticked,
                  // Greyed by the group's opacity: its own grey under it
                  // would hide which ones are ticked.
                  fillColor: WidgetStateProperty.resolveWith(
                    (states) => states.contains(WidgetState.selected)
                        ? tokens.primary
                        : Colors.transparent,
                  ),
                  checkColor: tokens.onPrimary,
                  side: BorderSide(color: tokens.textMuted, width: 2),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(GerfautRadius.sm),
                  ),
                  onChanged: onChanged == null ? null : (_) => turn(),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: GerfautSpacing.sm),
                  child: Text(reminderWords(days), style: tokens.bodySmall),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// How one wallet stands against the settings above.
enum _Follows {
  settings('Same as above'),
  own('Its own settings'),
  nothing('Off');

  const _Follows(this.label);

  final String label;

  static _Follows of(WalletTimelockAlerts alerts) => !alerts.enabled
      ? nothing
      : alerts.threshold != null || alerts.paths != null
      ? own
      : settings;
}

/// The wallets of the network with a timelock, in the order of the
/// list, each with what it does its own way.
class _PerWallet extends ConsumerStatefulWidget {
  const _PerWallet({required this.alerts, required this.told});

  /// What a wallet follows until it has settings of its own, and what
  /// those start from.
  final TimelockAlerts alerts;

  /// Something tells of a timelock: the paths can be chosen.
  final bool told;

  @override
  ConsumerState<_PerWallet> createState() => _PerWalletState();
}

class _PerWalletState extends ConsumerState<_PerWallet> {
  /// The choices on their way to the vault, by wallet, shown until the
  /// list read again carries them.
  final Map<String, WalletTimelockAlerts> _pending = {};

  /// What the vault refused, under the wallet it was for.
  ({String id, String message})? _failure;

  Future<void> _save(String id, WalletTimelockAlerts alerts) async {
    // Held before the await: the lists are read again even if the page
    // was left meanwhile.
    final container = ProviderScope.containerOf(context, listen: false);
    final bridge = ref.read(bridgeProvider);
    final writes = ref.read(vaultWritesProvider);
    setState(() {
      _pending[id] = alerts;
      _failure = null;
    });
    String? refusal;
    try {
      await writes.queue(() => bridge.setWalletTimelockAlerts(id, alerts));
      // Its Policy page and its coins follow its own threshold.
      container
        ..invalidate(policyProvider(id))
        ..invalidate(utxosProvider(id))
        ..invalidate(walletsProvider);
      await container.read(walletsProvider.future);
    } on BridgeException catch (error) {
      refusal = sentence(error.message);
    } finally {
      // A newer choice for the same wallet has its own way back.
      if (mounted && identical(_pending[id], alerts)) {
        setState(() {
          _pending.remove(id);
          if (refusal != null) _failure = (id: id, message: refusal);
        });
      }
    }
  }

  void _follow(WalletMeta wallet, _Follows follows) {
    if (follows == _Follows.of(_heldBy(wallet))) return;
    _save(wallet.id, switch (follows) {
      _Follows.settings => const WalletTimelockAlerts(),
      // From where it stood: nothing changes until a value does.
      _Follows.own => WalletTimelockAlerts(
        threshold: widget.alerts.threshold,
        paths: widget.alerts.paths,
      ),
      _Follows.nothing => const WalletTimelockAlerts(enabled: false),
    });
  }

  WalletTimelockAlerts _heldBy(WalletMeta wallet) =>
      _pending[wallet.id] ?? wallet.timelockAlerts;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final muted = tokens.bodySmall.copyWith(color: tokens.textMuted);
    final ids = ref.watch(timelockWalletsProvider);
    final wallets = ref.watch(walletsProvider);
    final (Object state, Widget body) = switch ((ids, wallets)) {
      (AsyncValue(value: final ids?), AsyncValue(value: final wallets?)) =>
        _rows(tokens, [
          for (final wallet in wallets)
            if (ids.contains(wallet.id)) wallet,
        ]),
      (AsyncError(:final error, isLoading: false), _) ||
      (_, AsyncError(:final error, isLoading: false)) => (
        #failed,
        LoadFailure(
          what: 'The wallets',
          error: error,
          onRetry: () => ref
            ..invalidate(walletsProvider)
            ..invalidate(timelockWalletsProvider),
          centered: false,
        ),
      ),
      _ => (#loading, Text('Loading…', style: muted)),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SettingName('Per wallet'),
        const SizedBox(height: GerfautSpacing.xs),
        FadeInPlace(state: state, child: body),
      ],
    );
  }

  (Object, Widget) _rows(GerfautTokens tokens, List<WalletMeta> wallets) {
    if (wallets.isEmpty) {
      return (
        #none,
        Text(
          'No wallet on this network has a timelock.',
          style: tokens.bodySmall.copyWith(color: tokens.textMuted),
        ),
      );
    }
    return (
      #rows,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, wallet) in wallets.indexed) ...[
            if (index > 0) const SizedBox(height: GerfautSpacing.md),
            _row(tokens, wallet),
          ],
        ],
      ),
    );
  }

  Widget _row(GerfautTokens tokens, WalletMeta wallet) {
    final held = _heldBy(wallet);
    final follows = _Follows.of(held);
    final threshold = held.threshold ?? widget.alerts.threshold;
    final paths = held.paths ?? widget.alerts.paths;
    final withoutRecovery =
        ref.watch(walletsWithoutRecoveryProvider).value ?? const [];
    final silent =
        widget.told &&
        follows != _Follows.nothing &&
        paths == AlertPaths.recovery &&
        withoutRecovery.contains(wallet.id);
    return Column(
      key: ValueKey(wallet.id),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            WalletGlyph(wallet.icon, size: 16, color: tokens.textMuted),
            const SizedBox(width: GerfautSpacing.sm),
            Expanded(
              child: Text(
                wallet.name,
                style: tokens.bodySmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        const SizedBox(height: GerfautSpacing.xs),
        GerfautSelect<_Follows>.items(
          label: 'Timelock alerts of ${wallet.name}',
          value: follows,
          items: [
            for (final choice in _Follows.values)
              GerfautSelectItem(value: choice, title: choice.label),
          ],
          onChanged: (choice) => _follow(wallet, choice),
        ),
        OpeningPlace(
          child: follows == _Follows.own
              ? Padding(
                  padding: const EdgeInsets.only(top: GerfautSpacing.sm),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ThresholdField(
                        label: 'Near means less than',
                        semanticLabel:
                            'Near means less than, for ${wallet.name}',
                        value: threshold,
                        onChanged: (next) => _save(
                          wallet.id,
                          WalletTimelockAlerts(threshold: next, paths: paths),
                        ),
                      ),
                      const SizedBox(height: GerfautSpacing.md),
                      _PathsChoice(
                        label: 'Paths',
                        semanticLabel: 'Paths, for ${wallet.name}',
                        value: paths,
                        onChanged: widget.told
                            ? (next) => _save(
                                wallet.id,
                                WalletTimelockAlerts(
                                  threshold: threshold,
                                  paths: next,
                                ),
                              )
                            : null,
                      ),
                    ],
                  ),
                )
              : null,
        ),
        OpeningPlace(
          child: silent
              ? Padding(
                  padding: const EdgeInsets.only(top: GerfautSpacing.xs),
                  // Read on its own, after the wallet it is about, not with
                  // the rest of the card.
                  child: Semantics(
                    container: true,
                    child: Text(
                      'No path of this wallet is named Recovery, so it gets no '
                      'alert.',
                      style: tokens.bodySmall.copyWith(color: tokens.textMuted),
                    ),
                  ),
                )
              : null,
        ),
        if (_failure case (:final id, :final message) when id == wallet.id)
          Padding(
            padding: const EdgeInsets.only(top: GerfautSpacing.xs),
            child: Semantics(
              liveRegion: true,
              child: Text(
                message,
                style: tokens.bodySmall.copyWith(color: tokens.textMuted),
              ),
            ),
          ),
      ],
    );
  }
}
