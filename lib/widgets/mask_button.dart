import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../src/state.dart';
import '../theme/tokens.dart';

/// Hides every amount of the app, or shows them again: the entry of the
/// menu, one tap away, under the same words and the same icon.
class MaskButton extends ConsumerWidget {
  const MaskButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final masked = ref.watch(maskedProvider);
    return IconButton(
      tooltip: masked ? 'Show balances' : 'Hide balances',
      onPressed: () => ref.read(maskedProvider.notifier).toggle(),
      style: IconButton.styleFrom(foregroundColor: tokens.textMuted),
      icon: Icon(masked ? LucideIcons.eye : LucideIcons.eyeOff, size: 20),
    );
  }
}
