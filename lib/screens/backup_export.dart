import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../src/bridge.dart';
import '../src/documents.dart';
import '../src/format.dart' show formatBytes;
import '../src/lock.dart';
import '../src/models.dart';
import '../src/sentence.dart';
import '../src/share.dart';
import '../src/state.dart';
import '../theme/tokens.dart';
import '../widgets/app_bar.dart';
import '../widgets/buttons.dart';
import '../widgets/choice_group.dart';
import '../widgets/facts.dart';
import '../widgets/load_failure.dart';
import '../widgets/motion.dart';
import '../widgets/notice.dart';
import '../widgets/password_field.dart';
import '../widgets/pinned_action_form.dart';
import '../widgets/setting_switch.dart';
import 'backup_qr.dart';
import '../widgets/toast.dart';
import '../widgets/readable_width.dart';

/// Shortest password the core accepts, after trimming. Checked here too
/// so a short one is told before anything is sealed.
const int minPasswordChars = 8;

/// Which wallets a backup takes.
enum _Scope { all, network }

/// The system screen a backup leaves by.
enum _Trip { save, share }

/// Sealing the wallet list: what goes in and the password, then the
/// ways out: a file saved where the user points, the share sheet, and an
/// animated QR code for the other device. Nothing leaves this device
/// until one of them is used.
class BackupExportScreen extends ConsumerStatefulWidget {
  const BackupExportScreen({super.key});

  @override
  ConsumerState<BackupExportScreen> createState() => _BackupExportScreenState();
}

class _BackupExportScreenState extends ConsumerState<BackupExportScreen> {
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  _Scope _scope = _Scope.all;
  bool _includeSettings = false;
  bool _creating = false;
  String? _error;
  BackupBundle? _bundle;

  /// The system screen the backup is leaving by, while it is up: the
  /// save dialog or the share sheet. One at a time, and the buttons
  /// that open one are held until it has answered.
  _Trip? _trip;

  /// Why the last trip went nowhere: a sentence for the screen, and
  /// under it the platform's own words when it had any. Under the
  /// buttons that were pressed, never in a toast that vanishes before
  /// it is read.
  ({String message, String? detail})? _failure;

  /// Every wallet on every network, fetched once: the choice counts
  /// them, and the network option lists their ids. Without the list the
  /// button stays off, and a failed read says why.
  _WalletList _wallets = const _ListLoading();

  List<WalletMeta>? get _all => switch (_wallets) {
    _ListLoaded(:final wallets) => wallets,
    _ => null,
  };

  @override
  void initState() {
    super.initState();
    _loadWallets();
  }

  void _loadWallets() {
    ref
        .read(bridgeProvider)
        .listWallets()
        .then(
          (wallets) {
            if (mounted) setState(() => _wallets = _ListLoaded(wallets));
          },
          onError: (Object error) {
            if (mounted) setState(() => _wallets = _ListFailed(error));
          },
        );
  }

  @override
  void dispose() {
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  /// What is wrong with the password pair, or null when it can seal.
  String? _passwordProblem() {
    // The core trims before checking: a stray space is not a character.
    final password = _passwordController.text.trim();
    if (password.length < minPasswordChars) {
      return 'Use at least $minPasswordChars characters.';
    }
    if (_confirmController.text.trim() != password) {
      return 'The two passwords differ.';
    }
    return null;
  }

  Future<void> _create() async {
    final problem = _passwordProblem();
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    final active = ref.read(settingsProvider).value?.activeNetwork;
    final ids = _scope == _Scope.all
        ? null
        : [
            for (final wallet in _all ?? const <WalletMeta>[])
              if (wallet.network == active) wallet.id,
          ];
    setState(() {
      _creating = true;
      _error = null;
    });
    try {
      final bundle = await ref
          .read(bridgeProvider)
          .exportBackup(
            BackupOptions(walletIds: ids, includeSettings: _includeSettings),
            _passwordController.text,
          );
      if (mounted) setState(() => _bundle = bundle);
    } on BridgeException catch (error) {
      if (mounted) setState(() => _error = sentence(error.message));
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  /// The name a backup file gets: the day it was made, so two of them
  /// sort in order.
  String _filename() {
    final now = DateTime.now();
    final month = now.month.toString().padLeft(2, '0');
    final day = now.day.toString().padLeft(2, '0');
    return 'gerfaut-backup-${now.year}-$month-$day.gerfaut';
  }

  /// The system's save dialog, then the bytes written where it points.
  ///
  /// One trip at a time. The dialog takes the screen a beat after the
  /// tap, and a thumb that doubles up lands a second call in that beat.
  /// The platform refuses it as busy, and that refusal used to be read
  /// as a dialog that never opened: the announcement below was taken
  /// back while the first dialog was up, the return from it locked the
  /// app, and the lock popped this screen with the backup on it.
  Future<void> _saveFile(BackupBundle bundle) async {
    if (_trip != null) return;
    final toast = Toast.of(context);
    final lock = ref.read(lockProvider.notifier);
    final bytes = base64Decode(bundle.data);
    setState(() {
      _trip = _Trip.save;
      _failure = null;
    });
    // The dialog that picks where the file goes is a screen of the
    // system's: Android pauses Gerfaut behind it, and coming back from
    // it is not coming back from the background.
    final saver = ref.read(documentSaverProvider);
    try {
      final saved = await lock.excursion(
        () => saver.save(
          bytes: bytes,
          filename: _filename(),
          mimeType: 'application/octet-stream',
        ),
        // A save refused before the dialog came up is no trip at all.
        cameUp: (error) => error is DocumentSaveException && error.dialogOpened,
      );
      // A dialog waved away says nothing: the backup is still here.
      if (saved) {
        toast.show('Saved');
      }
    } on DocumentSaveException catch (error) {
      _fail('The file could not be saved.', detail: error.message);
    } finally {
      if (mounted) setState(() => _trip = null);
    }
  }

  void _fail(String message, {String? detail}) {
    if (mounted) setState(() => _failure = (message: message, detail: detail));
  }

  /// The share sheet, for a backup bound straight for another app or
  /// device. A screen of the system's, like the save dialog, and held
  /// the same way: a second sheet asked for while the first is up is
  /// refused by the platform, and a refusal here reads as no sheet.
  Future<void> _share(BackupBundle bundle) async {
    if (_trip != null) return;
    final lock = ref.read(lockProvider.notifier);
    setState(() {
      _trip = _Trip.share;
      _failure = null;
    });
    final sharer = ref.read(backupSharerProvider);
    try {
      await lock.excursion(
        () => sharer.shareBackup(
          bytes: base64Decode(bundle.data),
          filename: _filename(),
        ),
      );
    } catch (_) {
      // No sheet came up.
      _fail('The share sheet could not be opened.');
    } finally {
      if (mounted) setState(() => _trip = null);
    }
  }

  void _showQr(BackupBundle bundle) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BackupQrScreen(frames: bundle.frames),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final bundle = _bundle;
    return Scaffold(
      appBar: GerfautAppBar.text('Export a backup'),
      body: SafeArea(
        child: ReadableWidth(
          child: Padding(
            padding: const EdgeInsets.all(GerfautSpacing.md),
            child: bundle == null
                ? _buildOptions(tokens)
                : _buildResult(tokens, bundle),
          ),
        ),
      ),
    );
  }

  Widget _buildOptions(GerfautTokens tokens) {
    final all = _all;
    final active = ref.watch(settingsProvider).value?.activeNetwork;
    final onNetwork = all == null || active == null
        ? null
        : all.where((w) => w.network == active).length;
    final ready =
        !_creating &&
        all != null &&
        _passwordController.text.isNotEmpty &&
        _confirmController.text.isNotEmpty;
    // Both counts equal means a network scope would seal the same thing
    // under another name: there is no choice to make, and a group of one
    // option would read as a control that does nothing. The scope is
    // said plainly, as on the desktop.
    final choice = all != null && onNetwork != null && onNetwork != all.length;
    return PinnedActionForm(
      action: PrimaryButton(
        label: _creating ? 'Creating…' : 'Create backup',
        expand: true,
        busy: _creating,
        onPressed: ready ? _create : null,
      ),
      children: [
        Text(
          'Descriptors and addresses, sealed under a password. Never a private '
          'key or seed.',
          style: tokens.bodySmall.copyWith(color: tokens.textMuted),
        ),
        const SizedBox(height: GerfautSpacing.md),
        FieldLabel('Wallets', tokens: tokens),
        const SizedBox(height: GerfautSpacing.sm),
        // The list that fails, or arrives as a choice, fades in place.
        FadeInPlace(
          state: _wallets is _ListFailed
              ? 'failed'
              : (choice ? 'choice' : 'plain'),
          child: switch (_wallets) {
            _ListFailed(:final error) => LoadFailure(
              what: 'The wallet list',
              error: error,
              centered: false,
              onRetry: () {
                setState(() => _wallets = const _ListLoading());
                _loadWallets();
              },
            ),
            _ when choice => ChoiceGroup<_Scope>(
              label: 'Wallets',
              value: _scope,
              options: [
                ChoiceOption(
                  value: _Scope.all,
                  label: 'All wallets (${all.length})',
                ),
                ChoiceOption(
                  value: _Scope.network,
                  label: '${active!.label} only ($onNetwork)',
                ),
              ],
              onChanged: (scope) => setState(() => _scope = scope),
            ),
            _ => Text.rich(
              TextSpan(
                text: 'All wallets',
                children: [
                  if (all != null)
                    TextSpan(
                      text: ' (${all.length})',
                      style: TextStyle(
                        color: tokens.textMuted,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                ],
              ),
              style: tokens.body.copyWith(color: tokens.text),
            ),
          },
        ),
        const SizedBox(height: GerfautSpacing.md),
        SettingSwitch(
          title: 'Include node settings',
          hint:
              'Your backend choice, accepted certificates, gap limit and '
              'timelock alerts.',
          value: _includeSettings,
          onChanged: (value) => setState(() => _includeSettings = value),
        ),
        const SizedBox(height: GerfautSpacing.md),
        PasswordField(
          label: 'Password',
          controller: _passwordController,
          onChanged: () => setState(() => _error = null),
        ),
        const SizedBox(height: GerfautSpacing.sm),
        // A password on a phone stands behind the lock screen and a
        // counter that gives up. This one stands in front of a file:
        // whoever holds a copy tries every word they like, as fast as
        // their machine goes, for as long as they care to. Length is
        // the only thing that answers that, and it is said here rather
        // than left to the eight-character floor to imply.
        Text(
          'This file can be copied and guessed offline: use a long '
          'passphrase, several words.',
          style: tokens.bodySmall.copyWith(color: tokens.textMuted),
        ),
        const SizedBox(height: GerfautSpacing.md),
        PasswordField(
          label: 'Confirm password',
          controller: _confirmController,
          onChanged: () => setState(() => _error = null),
          onSubmitted: ready ? _create : null,
        ),
        const SizedBox(height: GerfautSpacing.sm),
        Text(
          'Choose it now and type it on the other device. There is no way '
          'to recover it.',
          style: tokens.bodySmall.copyWith(color: tokens.textMuted),
        ),
        OpeningPlace(
          child: _error == null
              ? null
              : Padding(
                  padding: const EdgeInsets.only(top: GerfautSpacing.sm),
                  child: Text(
                    _error!,
                    style: tokens.bodySmall.copyWith(color: tokens.textMuted),
                  ),
                ),
        ),
        const SizedBox(height: GerfautSpacing.md),
      ],
    );
  }

  Widget _buildResult(GerfautTokens tokens, BackupBundle bundle) {
    final count = bundle.walletCount == 1
        ? '1 wallet'
        : '${bundle.walletCount} wallets';
    return ListView(
      children: [
        Container(
          padding: const EdgeInsets.all(GerfautSpacing.md),
          decoration: BoxDecoration(
            color: tokens.surface,
            borderRadius: BorderRadius.circular(GerfautRadius.lg),
            border: Border.all(color: tokens.border),
          ),
          child: Row(
            children: [
              Icon(LucideIcons.archive, size: 20, color: tokens.textMuted),
              const SizedBox(width: GerfautSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$count · ${formatBytes(bundle.sizeBytes)}',
                      style: tokens.figureOf(size: 16, weight: FontWeight.w500),
                    ),
                    Text(
                      'Sealed with your password.',
                      style: tokens.bodySmall.copyWith(color: tokens.textMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: GerfautSpacing.md),
        // Both held while either system screen is up: the one in
        // flight says so, the other waits its turn.
        Row(
          children: [
            Expanded(
              child: SecondaryButton(
                label: _trip == _Trip.save ? 'Saving…' : 'Save file',
                icon: LucideIcons.save,
                busy: _trip == _Trip.save,
                onPressed: _trip == null ? () => _saveFile(bundle) : null,
              ),
            ),
            const SizedBox(width: GerfautSpacing.sm),
            Expanded(
              child: SecondaryButton(
                label: _trip == _Trip.share ? 'Sharing…' : 'Share',
                icon: LucideIcons.share2,
                busy: _trip == _Trip.share,
                onPressed: _trip == null ? () => _share(bundle) : null,
              ),
            ),
          ],
        ),
        // Amber: the backup is still here, it simply did not get where
        // it was going, and the platform's words say why when it had any.
        OpeningPlace(
          child: _failure == null
              ? null
              : Padding(
                  padding: const EdgeInsets.only(top: GerfautSpacing.sm),
                  child: GerfautNotice(
                    tone: NoticeTone.info,
                    message: _failure!.message,
                    detail: _failure!.detail,
                    liveRegion: true,
                  ),
                ),
        ),
        const SizedBox(height: GerfautSpacing.sm),
        SecondaryButton(
          label: 'Show QR code',
          icon: LucideIcons.qrCode,
          onPressed: () => _showQr(bundle),
        ),
        const SizedBox(height: GerfautSpacing.md),
        // Secondary like the two ways out of the backup above it: in
        // blue it would ask to close before either is used. Full
        // width, where the thumb is.
        SecondaryButton(
          label: 'Done',
          expand: true,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}

/// Where the read of the wallet list stands.
sealed class _WalletList {
  const _WalletList();
}

final class _ListLoading extends _WalletList {
  const _ListLoading();
}

final class _ListLoaded extends _WalletList {
  const _ListLoaded(this.wallets);

  final List<WalletMeta> wallets;
}

final class _ListFailed extends _WalletList {
  const _ListFailed(this.error);

  final Object error;
}
