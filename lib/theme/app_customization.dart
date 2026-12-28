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

/// Pages that show one period at a time, each with its own usual view.
enum PeriodArea {
  /// The dashboard, UPI, payment methods, online orders and categories. They
  /// stay on the same view.
  dashboard('Dashboard'),
  transactions('Transactions'),
  reports('Reports');

  const PeriodArea(this.label);
  final String label;
}

/// The user's look-and-feel choices. Kept only on this device.
@immutable
class AppCustomization {
  final AppAccent accent;
  final AppTextSize textSize;
  final AppStartPage startPage;

  /// The view each area opens in, where the user chose one; see [viewOf].
  final Map<PeriodArea, PeriodUnit> views;

  const AppCustomization({
    this.accent = AppAccent.violet,
    this.textSize = AppTextSize.standard,
    this.startPage = AppStartPage.dashboard,
    this.views = const {},
  });

  PeriodUnit viewOf(PeriodArea area) => views[area] ?? PeriodUnit.month;

  static const _accentKey = 'customAccent';
  static const _textSizeKey = 'customTextSize';
  static const _startPageKey = 'customStartPage';

  /// One view for all pages, from before each area had its own.
  static const _sharedViewKey = 'customPeriod';
  static String _viewKey(PeriodArea area) => 'customPeriod.${area.name}';

  /// The live choices; the app rebuilds when this changes.
  static final current = ValueNotifier(const AppCustomization());

  /// The view in use right now in each area. Starts as [viewOf]; switching it
  /// on a page lasts until the app restarts.
  static final activeViews = {
    for (final area in PeriodArea.values) area: ValueNotifier(PeriodUnit.month),
  };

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
      views: {
        for (final area in PeriodArea.values)
          area: read(
            _viewKey(area),
            PeriodUnit.values,
            read(_sharedViewKey, PeriodUnit.values, PeriodUnit.month),
          ),
      },
    );
    for (final area in PeriodArea.values) {
      activeViews[area]!.value = current.value.viewOf(area);
    }
  }

  static Future<void> save(AppCustomization value) async {
    for (final area in PeriodArea.values) {
      final view = value.viewOf(area);
      if (view != current.value.viewOf(area)) activeViews[area]!.value = view;
    }
    current.value = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_accentKey, value.accent.name);
    await prefs.setString(_textSizeKey, value.textSize.name);
    await prefs.setString(_startPageKey, value.startPage.name);
    for (final area in PeriodArea.values) {
      await prefs.setString(_viewKey(area), value.viewOf(area).name);
    }
  }

  AppCustomization copyWith({
    AppAccent? accent,
    AppTextSize? textSize,
    AppStartPage? startPage,
    Map<PeriodArea, PeriodUnit>? views,
  }) => AppCustomization(
    accent: accent ?? this.accent,
    textSize: textSize ?? this.textSize,
    startPage: startPage ?? this.startPage,
    views: views ?? this.views,
  );
}
