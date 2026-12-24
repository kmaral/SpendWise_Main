import 'package:flutter/material.dart';

/// Brand + semantic color tokens for the "bold fintech" redesign.
///
/// [ColorScheme] only has slots for UI chrome (primary/secondary/surface/…),
/// not for domain meaning like "this number is money coming in" — so those
/// live here instead, addressed via [AppColors.of] rather than baked into
/// the theme. Keeping them separate from the brand palette means a future
/// rebrand can't accidentally make income and expense the same color.
class AppColors {
  AppColors._();

  // ── Brand (feeds ColorScheme.primary/secondary/tertiary/surface) ────────
  static const primaryLight = Color(0xFF7C3AED); // electric violet
  static const primaryDark = Color(0xFFA78BFA);
  static const secondaryLight = Color(0xFF22D3A6); // jade / "money" mint
  static const secondaryDark = Color(0xFF4FE8C4);
  static const tertiaryLight = Color(0xFFFF5C7A); // hot coral — sparing use
  static const tertiaryDark = Color(0xFFFF7A93);

  static const surfaceLight = Color(0xFFFFFFFF);
  static const surfaceDark = Color(0xFF121016); // warm near-black, not #000
  static const cardFillLight = Color(0xFFF4F1FB); // violet-tinted, not grey
  static const cardFillDark = Color(0xFF1E1B27);
  static const onSurfaceLight = Color(0xFF15121F);
  static const onSurfaceDark = Color(0xFFF3F1F8);

  static const errorLight = Color(0xFFDC2626);
  static const errorDark = Color(0xFFF87171);

  /// Text/icon ink for content sitting on the secondary (jade) or tertiary
  /// (coral) fills — both are bright enough in *either* brightness mode
  /// that white fails WCAG contrast on them (jade ≈ 1.9:1, coral ≈ 3.0:1
  /// with white); this dark ink clears AA with room to spare on both.
  static const inkOnBrightAccent = Color(0xFF15121F);

  // ── Semantic (money meaning — independent of brand hue) ──────────────────
  static const incomeLight = Color(0xFF16A34A);
  static const incomeDark = Color(0xFF4ADE80);
  static const expenseLight = Color(0xFFE11D48);
  static const expenseDark = Color(0xFFFB7185);
  static const warningLight = Color(0xFFB45309);
  static const warningDark = Color(0xFFFBBF24);

  static Color income(BuildContext context) =>
      _isDark(context) ? incomeDark : incomeLight;
  static Color expense(BuildContext context) =>
      _isDark(context) ? expenseDark : expenseLight;
  static Color warning(BuildContext context) =>
      _isDark(context) ? warningDark : warningLight;

  static bool _isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  // ── Gradients ──────────────────────────────────────────────────────────
  /// The signature brand gradient. Prefer `[cs.primary, cs.secondary]`
  /// directly when you already have a `ColorScheme` in hand (most call
  /// sites) — this constant is for the few spots that want the brand look
  /// without threading a `BuildContext` through.
  static const heroGradient = LinearGradient(
    colors: [primaryLight, secondaryLight],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  /// A warmer accent gradient for celebratory/highlight moments (streaks,
  /// milestones) — used sparingly so it doesn't compete with the brand
  /// gradient's meaning.
  static const warmGradient = LinearGradient(
    colors: [tertiaryLight, warningLight],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static LinearGradient heroGradientFor(ColorScheme cs) => LinearGradient(
        colors: [cs.primary, cs.secondary],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      );
}

/// The gradient behind white text. Separate from primary/secondary, which are
/// bright pastels in dark mode and would make white text unreadable.
@immutable
class HeaderColors extends ThemeExtension<HeaderColors> {
  final Color start;
  final Color end;
  const HeaderColors(this.start, this.end);

  static LinearGradient gradientOf(BuildContext context) {
    final colors = Theme.of(context).extension<HeaderColors>();
    final cs = Theme.of(context).colorScheme;
    return LinearGradient(
      colors: [colors?.start ?? cs.primary, colors?.end ?? cs.secondary],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );
  }

  @override
  HeaderColors copyWith({Color? start, Color? end}) =>
      HeaderColors(start ?? this.start, end ?? this.end);

  @override
  HeaderColors lerp(HeaderColors? other, double t) => other == null
      ? this
      : HeaderColors(
          Color.lerp(start, other.start, t)!,
          Color.lerp(end, other.end, t)!,
        );
}
