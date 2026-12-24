import 'package:flutter/material.dart';

/// The glyph that stands before or after words. It grows with them, up
/// to half as large again: past that the words need the room more than
/// their glyph does.
class WordGlyph extends StatelessWidget {
  const WordGlyph(
    this.icon, {
    super.key,
    required this.size,
    this.color,
    this.semanticLabel,
  });

  final IconData? icon;

  /// Its side at the default text size.
  final double size;

  final Color? color;
  final String? semanticLabel;

  /// [size] at the reader's text size.
  static double sizeAt(BuildContext context, double size) =>
      MediaQuery.textScalerOf(context).scale(size).clamp(size, size * 1.5);

  @override
  Widget build(BuildContext context) => Icon(
    icon,
    size: sizeAt(context, size),
    color: color,
    semanticLabel: semanticLabel,
  );
}
