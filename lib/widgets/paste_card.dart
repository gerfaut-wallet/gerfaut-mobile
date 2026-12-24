import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme/tokens.dart';
import 'buttons.dart';
import 'facts.dart';
import 'section_card.dart';
import 'strip.dart';

/// Where a long string enters the app: pasted in the middle of the card,
/// or brought by one of the two ways on the band at its foot. One card,
/// so the three read as the same question.
class PasteCard extends StatefulWidget {
  const PasteCard({
    super.key,
    required this.label,
    required this.controller,
    required this.example,
    required this.onChanged,
    required this.filesHint,
    required this.onImport,
    required this.onScan,
    this.minLines = 4,
    this.maxLines = 6,
  });

  /// What the field takes, in the words a screen reader says too.
  final String label;
  final TextEditingController controller;

  /// Shown in the empty field: an example, not its name.
  final String example;
  final ValueChanged<String> onChanged;

  /// Which files the picker opens, under the button and read with it.
  final String filesHint;

  /// Null while what was pasted is being read.
  final VoidCallback? onImport;
  final VoidCallback? onScan;
  final int minLines;
  final int maxLines;

  @override
  State<PasteCard> createState() => _PasteCardState();
}

class _PasteCardState extends State<PasteCard> {
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _onFocus() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<GerfautTokens>()!;
    final mono = tokens.data.copyWith(fontSize: tokens.body.fontSize);
    return Container(
      decoration: SectionCard.frame(tokens),
      // The field has no edge of its own: the card says it is typed in.
      // Always there, and clear without the focus: a decoration that comes
      // and goes wraps the field anew, which drops the keyboard the tap
      // has just called.
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(GerfautRadius.lg),
        border: Border.all(
          color: _focus.hasFocus ? tokens.primary : Colors.transparent,
          width: 2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Strip(
            place: StripPlace.head,
            padding: const EdgeInsets.symmetric(
              horizontal: GerfautSpacing.md,
              vertical: GerfautSpacing.sm,
            ),
            // Read once, on the field.
            child: ExcludeSemantics(
              child: FieldLabel(widget.label, tokens: tokens),
            ),
          ),
          Semantics(
            label: widget.label,
            child: TextField(
              controller: widget.controller,
              focusNode: _focus,
              minLines: widget.minLines,
              maxLines: widget.maxLines,
              autocorrect: false,
              enableSuggestions: false,
              enableIMEPersonalizedLearning: false,
              keyboardType: TextInputType.multiline,
              style: mono,
              onChanged: widget.onChanged,
              decoration: InputDecoration(
                hintText: widget.example,
                hintStyle: mono.copyWith(color: tokens.textMuted),
                contentPadding: const EdgeInsets.all(GerfautSpacing.md),
                border: InputBorder.none,
              ),
            ),
          ),
          Strip(
            place: StripPlace.foot,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Two equal choices, neither in the blue the action of
                // the page holds.
                Wrap(
                  spacing: GerfautSpacing.sm,
                  runSpacing: GerfautSpacing.sm,
                  children: [
                    MergeSemantics(
                      child: Semantics(
                        hint: widget.filesHint,
                        child: SecondaryButton(
                          label: 'Import a file',
                          icon: LucideIcons.fileUp,
                          onPressed: widget.onImport,
                        ),
                      ),
                    ),
                    SecondaryButton(
                      label: 'Scan a QR code',
                      icon: LucideIcons.scanLine,
                      onPressed: widget.onScan,
                    ),
                  ],
                ),
                const SizedBox(height: GerfautSpacing.sm),
                // Said before the picker opens, in sight: a tooltip would
                // wait for a long press nobody thinks of.
                ExcludeSemantics(
                  child: Text(
                    widget.filesHint,
                    style: tokens.bodySmall.copyWith(color: tokens.textMuted),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
