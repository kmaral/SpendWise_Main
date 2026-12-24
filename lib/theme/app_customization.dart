import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/period.dart';

/// Brand colour pairs the user can choose from.
///
/// Light-mode [primaryLight] and both header colours are dark enough for
/// white text; the dark-mode pair is bright enough to read on near-black.
enum AppAccent {
  violet(
    'Violet',
    Color(0xFF7C3AED),
    Color(0xFF22D3A6),
    Color(0xFFA78BFA),
    Color(0xFF4FE8C4),
    Color(0xFF6D28D9),
    Color(0xFF0F766E),
  ),
  ocean(
    'Ocean',
    Color(0xFF2563EB),
    Color(0xFF22D3EE),
    Color(0xFF7DB0FF),
    Color(0xFF67E8F9),
    Color(0xFF1D4ED8),
    Color(0xFF0E7490),
  ),
  forest(
    'Forest',
    Color(0xFF047857),
    Color(0xFFA3E635),
    Color(0xFF4ADE9A),
    Color(0xFFBEF264),
    Color(0xFF065F46),
    Color(0xFF4D7C0F),
  ),
  sunset(
    'Sunset',
    Color(0xFFC2410C),
    Color(0xFFFBBF24),
    Color(0xFFFF9D6B),
    Color(0xFFFCD34D),
    Color(0xFFB91C1C),
    Color(0xFFB45309),
  ),
  rose(
    'Rose',
    Color(0xFFBE185D),
    Color(0xFFC084FC),
    Color(0xFFF58BBB),
    Color(0xFFD8B4FE),
    Color(0xFFBE185D),
    Color(0xFF7E22CE),
  );

  const AppAccent(
    this.label,
    this.primaryLight,
    this.secondaryLight,
    this.primaryDark,
    this.secondaryDark,
    this.headerStart,
    this.headerEnd,
  );

  final String label;
  final Color primaryLight, secondaryLight;
  final Color primaryDark, secondaryDark;

  /// Gradient behind white text (app bars, hero cards), in both modes.
  final Color headerStart, headerEnd;
}

enum AppTextSize {
  compact('Compact', 0.9),
  standard('Default', 1.0),
  large('Large', 1.15);

  const AppTextSize(this.label, this.scale);
  final String label;
  final double scale;
}

/// Tabs the app can open on, in bottom-bar order.
enum AppStartPage {
  dashboard('Dashboard'),
  transactions('Transactions'),
  accounts('Accounts'),
  reports('Reports');

  const AppStartPage(this.label);
  final String label;
}

/// The user's look-and-feel choices. Kept only on this device.
@immutable
class AppCustomization {
  final AppAccent accent;
  final AppTextSize textSize;
  final AppStartPage startPage;

  /// The view spending pages open in.
  final PeriodUnit period;

  const AppCustomization({
    this.accent = AppAccent.violet,
    this.textSize = AppTextSize.standard,
    this.startPage = AppStartPage.dashboard,
    this.period = PeriodUnit.month,
  });

  static const _accentKey = 'customAccent';
  static const _textSizeKey = 'customTextSize';
  static const _startPageKey = 'customStartPage';
  static const _periodKey = 'customPeriod';

  /// The live choices; the app rebuilds when this changes.
  static final current = ValueNotifier(const AppCustomization());

  /// The view in use right now. Starts as [period]; switching it on one page
  /// carries over to the others until the app restarts.
  static final activePeriod = ValueNotifier(PeriodUnit.month);

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    T read<T extends Enum>(String key, List<T> values, T fallback) =>
        values.asNameMap()[prefs.getString(key)] ?? fallback;
    current.value = AppCustomization(
      accent: read(_accentKey, AppAccent.values, AppAccent.violet),
      textSize: read(_textSizeKey, AppTextSize.values, AppTextSize.standard),
      startPage: read(
        _startPageKey,
        AppStartPage.values,
        AppStartPage.dashboard,
      ),
      period: read(_periodKey, PeriodUnit.values, PeriodUnit.month),
    );
    activePeriod.value = current.value.period;
  }

  static Future<void> save(AppCustomization value) async {
    if (value.period != current.value.period) {
      activePeriod.value = value.period;
    }
    current.value = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_accentKey, value.accent.name);
    await prefs.setString(_textSizeKey, value.textSize.name);
    await prefs.setString(_startPageKey, value.startPage.name);
    await prefs.setString(_periodKey, value.period.name);
  }

  AppCustomization copyWith({
    AppAccent? accent,
    AppTextSize? textSize,
    AppStartPage? startPage,
    PeriodUnit? period,
  }) => AppCustomization(
    accent: accent ?? this.accent,
    textSize: textSize ?? this.textSize,
    startPage: startPage ?? this.startPage,
    period: period ?? this.period,
  );
}
