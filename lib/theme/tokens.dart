// Toundra design tokens, mapped from the Gerfaut design system.
//
// This file is the only place in the app where raw color values may
// appear. Everything else references a role on [GerfautTokens] through
// `Theme.of(context).extension<GerfautTokens>()`.

import 'package:flutter/material.dart';

/// Spacing scale, base 4px.
abstract final class GerfautSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
  static const double xxl = 48;

  /// Mobile gutter between cards (a layout constant of the design system).
  static const double gutter = 12;
}

/// Window widths that change a layout. They are read from the window
/// the app is given, never from the device: a foldable resizes it while
/// the app runs.
abstract final class GerfautLayout {
  /// From this width on, the window counts as wide: a list of options
  /// opens as a menu by its field rather than as a bottom sheet.
  static const double wideFrom = 600;

  /// The widest a screen's content grows. A wider window, the inner
  /// display of a foldable or a tablet, centres the content at this
  /// width rather than stretching rows and buttons edge to edge.
  static const double readableWidth = 640;
}

/// Touch targets, Android's figure.
abstract final class GerfautTouch {
  /// The smallest hit area of anything a finger can press, both ways.
  /// What is drawn may be smaller; what answers the finger never is.
  static const double target = 48;

  /// How tall a button, a select or a choice is drawn. The hit area
  /// around it is still [target]: the difference is invisible padding.
  static const double control = 44;
}

/// Corner radii. Nothing above [lg] on a container; [canvas] is shell
/// geometry, kept for the top edge of a bottom sheet.
abstract final class GerfautRadius {
  static const double sm = 4;
  static const double md = 8;
  static const double lg = 12;
  static const double canvas = 16;
  static const double full = 9999;
}

/// A floating list: the panel and the sheet of a select, the overflow
/// menu.
abstract final class GerfautPanel {
  /// Between the edge of the panel and its rows.
  static const double padding = 6;

  /// Inside a row. With [padding], the text of a row starts where the
  /// text of a card does.
  static const double rowInset = GerfautSpacing.md - padding;
}

/// How long a change takes to show. Nothing runs longer than [slow].
abstract final class GerfautMotion {
  /// An answer to the finger: a panel that fades in under its button.
  static const Duration fast = Duration(milliseconds: 150);

  /// A change of state in place.
  static const Duration base = Duration(milliseconds: 200);

  /// A surface or a page that arrives.
  static const Duration slow = Duration(milliseconds: 250);

  /// The one curve of everything that travels: quick off the mark, a
  /// long settle, no overshoot. Nothing bounces.
  static const Curve ease = Cubic(0.2, 0, 0, 1);

  /// One turn of the icon of an action under way: the only loop of the
  /// app, on [linear]. Slow enough to read as steady work.
  static const Duration turn = Duration(milliseconds: 1200);

  /// How long an acknowledgement stays in place ("Copied" on the button)
  /// before the control comes back to what it was.
  static const Duration hold = Duration(milliseconds: 1500);

  /// The curve of the loop, and of nothing else.
  static const Curve linear = Curves.linear;

  /// The scale of a filled button under the finger. Never less.
  static const double press = 0.96;

  /// How far a dialog, a menu anchored from the top or a toast rises as
  /// it arrives, in logical pixels.
  static const double rise = 8;

  /// How far a page travels as it arrives on Android, in logical
  /// pixels. The page it covers gives half of it.
  static const double travel = 24;

  /// The share of a page transition the fade takes: the page is opaque
  /// by the middle of the way in and gone by the middle of the way out.
  static const double pageFade = 0.5;

  /// [parent] on [ease], whichever way it runs: what leaves starts as
  /// briskly as what arrives. The caller disposes of it.
  static CurvedAnimation eased(Animation<double> parent) =>
      CurvedAnimation(parent: parent, curve: ease, reverseCurve: ease.flipped);

  /// The one place that reads whether the device asks for less motion
  /// (Android's "Remove animations"). Then nothing
  /// travels, nothing loops and a sequence jumps to its end; fades,
  /// colour changes and the press stay.
  static bool reduced(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context);

  /// A surface that arrives in [slow] and leaves in [base] on [ease];
  /// none at all with animations reduced, where the framework cannot
  /// fade a bottom sheet and it has to appear and leave at once.
  static AnimationStyle sheet(BuildContext context) => reduced(context)
      ? AnimationStyle.noAnimation
      : AnimationStyle(
          curve: ease,
          duration: slow,
          reverseCurve: ease.flipped,
          reverseDuration: base,
        );

  /// The colours of one theme turn into the other's in [base].
  static const AnimationStyle theme = AnimationStyle(
    curve: ease,
    duration: base,
  );
}

/// QR codes stay dark-on-light in every theme: scanners expect it, and
/// inverting hurts contrast for cameras. These are the only theme-fixed
/// colors of the system.
abstract final class GerfautQr {
  static const Color background = Color(0xFFFFFFFF);
  static const Color foreground = Color(0xFF0D1317);
}

/// Font families bundled from brand assets.
abstract final class GerfautFonts {
  /// Bricolage Grotesque: display, h1, h2. Never body text.
  static const String display = 'Bricolage Grotesque';

  /// Instrument Sans: everything interface, figures included.
  static const String ui = 'Instrument Sans';

  /// JetBrains Mono: identifiers and code only — txids, addresses,
  /// descriptors, raw hex, OP_RETURN payloads, backend host and port.
  static const String data = 'JetBrains Mono';
}

/// The Toundra role palette and type scale, one instance per theme.
@immutable
class GerfautTokens extends ThemeExtension<GerfautTokens> {
  const GerfautTokens({
    required this.background,
    required this.surface,
    required this.surfaceSunken,
    required this.border,
    required this.text,
    required this.textMuted,
    required this.primary,
    required this.onPrimary,
    required this.primaryPressed,
    required this.alert,
    required this.onAlert,
    required this.alertPressed,
    required this.alertSurface,
    required this.confirmed,
    required this.confirmedSurface,
    required this.confirmedChip,
    required this.pending,
    required this.pendingSurface,
    required this.pendingChip,
    required this.shadowOverlay,
    required this.display,
    required this.h1,
    required this.h2,
    required this.body,
    required this.bodySmall,
    required this.label,
    required this.amount,
    required this.figure,
    required this.data,
  });

  // --- color roles -----------------------------------------------------

  /// Page canvas.
  final Color background;

  /// Cards, panels, lists.
  final Color surface;

  /// Fields, chips, hovered states (a recess in light, a relief in dark).
  final Color surfaceSunken;

  /// Separators and outlines, always 1px.
  final Color border;

  /// Main text.
  final Color text;

  /// Metadata, labels, timestamps. The floor for text contrast.
  final Color textMuted;

  /// Action and selection only: the fill of every button that stands on
  /// its own, and what is chosen.
  final Color primary;

  /// Text on [primary].
  final Color onPrimary;

  /// A [primary] button under the finger: darker in light, lighter in
  /// dark, where every relief brightens.
  final Color primaryPressed;

  /// Strictly reserved for an unexpected outflow or monitoring anomaly.
  final Color alert;

  /// Text on [alert]: the yes of a destructive confirmation.
  final Color onAlert;

  /// An [alert] button under the finger, as [primaryPressed].
  final Color alertPressed;

  /// Tinted surface behind [alert] content.
  final Color alertSurface;

  /// Confirmed incoming transaction, timelock expired as planned.
  final Color confirmed;

  /// Tinted surface behind [confirmed] content.
  final Color confirmedSurface;

  /// The fill of the chip that says "received". The dark theme has no
  /// tinted surface: a pill gets by on its coloured ink, a chip without
  /// a fill is a glyph adrift. There it takes the fill of every other
  /// chip and keeps its green.
  final Color confirmedChip;

  /// Awaiting confirmation, approaching timelock.
  final Color pending;

  /// Tinted surface behind [pending] content.
  final Color pendingSurface;

  /// The fill of a chip in the [pending] tone, the square of a data
  /// output. The tinted surface in the light theme; in the dark one
  /// that surface is the card's own and a chip on it would vanish, so
  /// it takes the ink at 10 %, as on the desktop.
  final Color pendingChip;

  /// The one shadow: surfaces that really float, a menu or a modal. A
  /// card never has one.
  final BoxShadow shadowOverlay;

  /// What a row, a card or a glyph wears under the finger: the border
  /// tone at half strength, laid over whatever it sits on. On a card
  /// it lands near the sunken surface, on a sunken surface a shade
  /// past it, in both themes. A flat tint and no ripple: the answer to
  /// a touch is a change of surface, never a wave across it.
  Color get pressed => border.withValues(alpha: 0.5);

  /// The same under a pointer that only hovers, half as strong.
  Color get hovered => pressed.withValues(alpha: 0.25);

  /// The ruled band at the foot of a card and over a group of rows:
  /// halfway between the sunken surface and the card, so it reads as a
  /// part of the card and a chip still shows on it.
  Color get strip => Color.lerp(surfaceSunken, surface, 0.5)!;

  /// The hairline inside a card, between its rows and over its foot:
  /// the border at 60 %, so the frame stays the stronger line.
  Color get rule => border.withValues(alpha: 0.6);

  /// What a modal dims the page with.
  Color get scrim => shadowOverlay.color.withValues(alpha: 0.4);

  // --- type scale ------------------------------------------------------

  /// 32px Bricolage 600.
  final TextStyle display;

  /// 24px Bricolage 600.
  final TextStyle h1;

  /// 18px Bricolage 600.
  final TextStyle h2;

  /// 16px Instrument 400.
  final TextStyle body;

  /// 14px Instrument 400.
  final TextStyle bodySmall;

  /// 12px Instrument 500, +0.04em.
  final TextStyle label;

  /// 32px Instrument Sans 600, tabular figures: the headline figure.
  final TextStyle amount;

  /// 13px Instrument Sans 400, tabular figures: every other figure.
  final TextStyle figure;

  /// 13px JetBrains Mono 400, tabular figures: identifiers and code.
  final TextStyle data;

  /// A figure in the UI face at an arbitrary size and weight, in this
  /// theme's text color unless [color] says otherwise.
  TextStyle figureOf({
    double size = 13,
    FontWeight weight = FontWeight.w400,
    Color? color,
  }) => figureStyle(size: size, weight: weight, color: color ?? text);

  // --- instances -------------------------------------------------------

  /// Light theme (default): a pale background, white surfaces, a teal
  /// primary.
  static final GerfautTokens light = GerfautTokens(
    background: const Color(0xFFF4F7F9),
    surface: const Color(0xFFFFFFFF),
    surfaceSunken: const Color(0xFFEBF0F4),
    border: const Color(0xFFC7D2DB),
    text: const Color(0xFF0D1317),
    textMuted: const Color(0xFF55636F),
    primary: const Color(0xFF0E7490),
    onPrimary: const Color(0xFFFFFFFF),
    primaryPressed: const Color(0xFF0A5D75),
    alert: const Color(0xFFB3261E),
    onAlert: const Color(0xFFFFFFFF),
    alertPressed: const Color(0xFF8F1E18),
    alertSurface: const Color(0xFFFDE7E7),
    confirmed: const Color(0xFF116B41),
    confirmedSurface: const Color(0xFFDCF5E6),
    confirmedChip: const Color(0xFFDCF5E6),
    pending: const Color(0xFF745400),
    pendingSurface: const Color(0xFFFDF0CF),
    pendingChip: const Color(0xFFFDF0CF),
    shadowOverlay: const BoxShadow(
      color: Color(0x240D1317),
      offset: Offset(0, 8),
      blurRadius: 24,
    ),
    display: _display(const Color(0xFF0D1317)),
    h1: _h1(const Color(0xFF0D1317)),
    h2: _h2(const Color(0xFF0D1317)),
    body: _body(const Color(0xFF0D1317)),
    bodySmall: _bodySmall(const Color(0xFF0D1317)),
    label: _label(const Color(0xFF55636F)),
    amount: _amount(const Color(0xFF0D1317)),
    figure: figureStyle(color: const Color(0xFF0D1317)),
    data: _data(const Color(0xFF0D1317)),
  );

  /// Dark theme (option): a near-black background, slate surfaces, an
  /// ice-blue primary.
  static final GerfautTokens dark = GerfautTokens(
    background: const Color(0xFF0B0F14),
    surface: const Color(0xFF161E27),
    surfaceSunken: const Color(0xFF1F2933),
    border: const Color(0xFF2A3440),
    text: const Color(0xFFE6ECF2),
    textMuted: const Color(0xFF8A98A6),
    primary: const Color(0xFF7DD3E8),
    onPrimary: const Color(0xFF06232B),
    primaryPressed: const Color(0xFFA5E1F0),
    alert: const Color(0xFFFF706D),
    onAlert: const Color(0xFF0B0F14),
    alertPressed: const Color(0xFFFF8F8C),
    alertSurface: const Color(0xFF161E27),
    confirmed: const Color(0xFF50B771),
    confirmedSurface: const Color(0xFF161E27),
    confirmedChip: const Color(0xFF1F2933),
    pending: const Color(0xFFC1983A),
    pendingSurface: const Color(0xFF161E27),
    pendingChip: const Color(0xFFC1983A).withValues(alpha: 0.10),
    shadowOverlay: const BoxShadow(
      color: Color(0x80000000),
      offset: Offset(0, 8),
      blurRadius: 24,
    ),
    display: _display(const Color(0xFFE6ECF2)),
    h1: _h1(const Color(0xFFE6ECF2)),
    h2: _h2(const Color(0xFFE6ECF2)),
    body: _body(const Color(0xFFE6ECF2)),
    bodySmall: _bodySmall(const Color(0xFFE6ECF2)),
    label: _label(const Color(0xFF8A98A6)),
    amount: _amount(const Color(0xFFE6ECF2)),
    figure: figureStyle(color: const Color(0xFFE6ECF2)),
    data: _data(const Color(0xFFE6ECF2)),
  );

  // --- style constructors ----------------------------------------------

  /// Where the line's spare leading goes. Flutter's default splits it in
  /// proportion to the font's ascent and descent, so a face with a tall
  /// ascender takes more of it above the glyphs and the word ends up
  /// sitting about a pixel low — visible the moment it stands next to a
  /// 16px icon in a row. Splitting it evenly puts the optical centre of
  /// the text on the centre of its box, which is what a `Row` aligns.
  /// Set on every style of the theme so no screen has to correct for it.
  static const TextLeadingDistribution _even = TextLeadingDistribution.even;

  /// A style that sets no tracking of its own does not paint with none:
  /// on a page it takes Material's default body tracking (+0.25) from
  /// the ambient style. Text then runs wider than the design system
  /// draws it, and wider than whatever measured it in the bare style —
  /// an address fitted to its chip lost its last glyph to the fade.
  /// Every style of the theme states its tracking, zero included.
  static const double _untracked = 0;

  static TextStyle _bricolage({
    required double size,
    required double height,
    double tracking = _untracked,
    required Color color,
  }) {
    return TextStyle(
      fontFamily: GerfautFonts.display,
      leadingDistribution: _even,
      fontSize: size,
      height: height,
      letterSpacing: tracking,
      color: color,
      fontWeight: FontWeight.w600,
      fontVariations: const [FontVariation('wght', 600)],
    );
  }

  static TextStyle _display(Color color) =>
      _bricolage(size: 32, height: 1.15, tracking: -0.64, color: color);

  static TextStyle _h1(Color color) =>
      _bricolage(size: 24, height: 1.25, tracking: -0.24, color: color);

  static TextStyle _h2(Color color) =>
      _bricolage(size: 18, height: 1.35, color: color);

  static TextStyle _body(Color color) {
    return TextStyle(
      fontFamily: GerfautFonts.ui,
      leadingDistribution: _even,
      fontSize: 16,
      height: 1.55,
      letterSpacing: _untracked,
      color: color,
      fontWeight: FontWeight.w400,
      fontVariations: const [FontVariation('wght', 400)],
    );
  }

  static TextStyle _bodySmall(Color color) {
    return TextStyle(
      fontFamily: GerfautFonts.ui,
      leadingDistribution: _even,
      fontSize: 14,
      height: 1.5,
      letterSpacing: _untracked,
      color: color,
      fontWeight: FontWeight.w400,
      fontVariations: const [FontVariation('wght', 400)],
    );
  }

  static TextStyle _label(Color color) {
    return TextStyle(
      fontFamily: GerfautFonts.ui,
      leadingDistribution: _even,
      fontSize: 12,
      height: 1.4,
      letterSpacing: 0.48,
      color: color,
      fontWeight: FontWeight.w500,
      fontVariations: const [FontVariation('wght', 500)],
    );
  }

  /// Figures live in the UI face: amounts, fiat values, dates, block
  /// heights, sizes, counts, fee rates. Mono is kept for identifiers
  /// and code, where telling `0` from `O` is a security requirement.
  /// Tabular figures keep columns aligned and a value that updates from
  /// shifting the layout; the slight negative tracking stops long
  /// numbers from sprawling. The only place that feature list is set.
  static TextStyle figureStyle({
    double size = 13,
    FontWeight weight = FontWeight.w400,
    required Color color,
  }) {
    return TextStyle(
      fontFamily: GerfautFonts.ui,
      leadingDistribution: _even,
      fontSize: size,
      height: size >= 24 ? 1.1 : 1.4,
      // The design system: -0.01em under 24px, -0.02em above, the way a
      // large figure needs more tightening than a table cell.
      letterSpacing: size >= 24 ? -size * 0.02 : -size * 0.01,
      color: color,
      fontWeight: weight,
      fontVariations: [FontVariation('wght', weight.value.toDouble())],
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  static TextStyle _amount(Color color) =>
      figureStyle(size: 32, weight: FontWeight.w600, color: color);

  static TextStyle _data(Color color) {
    return TextStyle(
      fontFamily: GerfautFonts.data,
      leadingDistribution: _even,
      fontSize: 13,
      height: 1.6,
      letterSpacing: _untracked,
      color: color,
      fontWeight: FontWeight.w400,
      fontVariations: const [FontVariation('wght', 400)],
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  // --- ThemeExtension --------------------------------------------------

  @override
  GerfautTokens copyWith({
    Color? background,
    Color? surface,
    Color? surfaceSunken,
    Color? border,
    Color? text,
    Color? textMuted,
    Color? primary,
    Color? onPrimary,
    Color? primaryPressed,
    Color? alert,
    Color? onAlert,
    Color? alertPressed,
    Color? alertSurface,
    Color? confirmed,
    Color? confirmedSurface,
    Color? confirmedChip,
    Color? pending,
    Color? pendingSurface,
    Color? pendingChip,
    BoxShadow? shadowOverlay,
    TextStyle? display,
    TextStyle? h1,
    TextStyle? h2,
    TextStyle? body,
    TextStyle? bodySmall,
    TextStyle? label,
    TextStyle? amount,
    TextStyle? figure,
    TextStyle? data,
  }) {
    return GerfautTokens(
      background: background ?? this.background,
      surface: surface ?? this.surface,
      surfaceSunken: surfaceSunken ?? this.surfaceSunken,
      border: border ?? this.border,
      text: text ?? this.text,
      textMuted: textMuted ?? this.textMuted,
      primary: primary ?? this.primary,
      onPrimary: onPrimary ?? this.onPrimary,
      primaryPressed: primaryPressed ?? this.primaryPressed,
      alert: alert ?? this.alert,
      onAlert: onAlert ?? this.onAlert,
      alertPressed: alertPressed ?? this.alertPressed,
      alertSurface: alertSurface ?? this.alertSurface,
      confirmed: confirmed ?? this.confirmed,
      confirmedSurface: confirmedSurface ?? this.confirmedSurface,
      confirmedChip: confirmedChip ?? this.confirmedChip,
      pending: pending ?? this.pending,
      pendingSurface: pendingSurface ?? this.pendingSurface,
      pendingChip: pendingChip ?? this.pendingChip,
      shadowOverlay: shadowOverlay ?? this.shadowOverlay,
      display: display ?? this.display,
      h1: h1 ?? this.h1,
      h2: h2 ?? this.h2,
      body: body ?? this.body,
      bodySmall: bodySmall ?? this.bodySmall,
      label: label ?? this.label,
      amount: amount ?? this.amount,
      figure: figure ?? this.figure,
      data: data ?? this.data,
    );
  }

  @override
  GerfautTokens lerp(GerfautTokens? other, double t) {
    if (other == null) return this;
    return GerfautTokens(
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceSunken: Color.lerp(surfaceSunken, other.surfaceSunken, t)!,
      border: Color.lerp(border, other.border, t)!,
      text: Color.lerp(text, other.text, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      onPrimary: Color.lerp(onPrimary, other.onPrimary, t)!,
      primaryPressed: Color.lerp(primaryPressed, other.primaryPressed, t)!,
      alert: Color.lerp(alert, other.alert, t)!,
      onAlert: Color.lerp(onAlert, other.onAlert, t)!,
      alertPressed: Color.lerp(alertPressed, other.alertPressed, t)!,
      alertSurface: Color.lerp(alertSurface, other.alertSurface, t)!,
      confirmed: Color.lerp(confirmed, other.confirmed, t)!,
      confirmedSurface: Color.lerp(
        confirmedSurface,
        other.confirmedSurface,
        t,
      )!,
      confirmedChip: Color.lerp(confirmedChip, other.confirmedChip, t)!,
      pending: Color.lerp(pending, other.pending, t)!,
      pendingSurface: Color.lerp(pendingSurface, other.pendingSurface, t)!,
      pendingChip: Color.lerp(pendingChip, other.pendingChip, t)!,
      shadowOverlay: BoxShadow.lerp(shadowOverlay, other.shadowOverlay, t)!,
      display: TextStyle.lerp(display, other.display, t)!,
      h1: TextStyle.lerp(h1, other.h1, t)!,
      h2: TextStyle.lerp(h2, other.h2, t)!,
      body: TextStyle.lerp(body, other.body, t)!,
      bodySmall: TextStyle.lerp(bodySmall, other.bodySmall, t)!,
      label: TextStyle.lerp(label, other.label, t)!,
      amount: TextStyle.lerp(amount, other.amount, t)!,
      figure: TextStyle.lerp(figure, other.figure, t)!,
      data: TextStyle.lerp(data, other.data, t)!,
    );
  }
}
