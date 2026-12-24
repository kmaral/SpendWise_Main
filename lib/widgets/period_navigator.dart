import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'month_year_picker.dart';
import '../theme/app_colors.dart';
import '../theme/app_customization.dart';
import '../utils/period.dart';

/// For pages that show one [Period] at a time. Opens on the current period in
/// the user's usual view, and follows view changes made on other pages.
mixin PeriodPage<T extends StatefulWidget> on State<T> {
  Period period = Period.current(AppCustomization.activePeriod.value);

  @override
  void initState() {
    super.initState();
    AppCustomization.activePeriod.addListener(_followView);
  }

  @override
  void dispose() {
    AppCustomization.activePeriod.removeListener(_followView);
    super.dispose();
  }

  void _followView() {
    final unit = AppCustomization.activePeriod.value;
    if (unit != period.unit) setState(() => period = period.withUnit(unit));
  }

  void setPeriod(Period value) {
    setState(() => period = value);
    AppCustomization.activePeriod.value = value.unit;
  }
}

/// Period switcher: previous/next arrows around a tappable label (opens a
/// picker), and below it the Daily/Weekly/Monthly/Yearly menu next to a strip
/// of nearby periods for one-tap navigation.
class PeriodNavigator extends StatefulWidget {
  final Period selected;
  final ValueChanged<Period> onChanged;

  /// Optional action shown at the end of the top row.
  final Widget? trailing;

  const PeriodNavigator({
    super.key,
    required this.selected,
    required this.onChanged,
    this.trailing,
  });

  @override
  State<PeriodNavigator> createState() => _PeriodNavigatorState();
}

class _PeriodNavigatorState extends State<PeriodNavigator> {
  static const _tileGap = 8.0;
  static const _stripPadding = 2.0;
  static final _firstDate = DateTime(2000);
  static DateTime get _lastDate => DateTime(DateTime.now().year + 10, 12, 31);

  final _stripController = ScrollController();

  double get _tileWidth =>
      widget.selected.unit == PeriodUnit.week ? 72.0 : 56.0;

  @override
  void initState() {
    super.initState();
    _revealSelected(animate: false);
  }

  @override
  void didUpdateWidget(PeriodNavigator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) {
      _revealSelected(animate: oldWidget.selected.unit == widget.selected.unit);
    }
  }

  @override
  void dispose() {
    _stripController.dispose();
    super.dispose();
  }

  /// The selected period's neighbours: the days or weeks of its month, the
  /// months of its year, or every year.
  List<Period> _stripPeriods() {
    final selected = widget.selected;
    final start = selected.start;
    switch (selected.unit) {
      case PeriodUnit.day:
        return [
          for (
            var d = DateTime(start.year, start.month);
            d.month == start.month;
            d = DateTime(d.year, d.month, d.day + 1)
          )
            Period(PeriodUnit.day, d),
        ];
      case PeriodUnit.week:
        var week = selected;
        while (week.previous.start.month == start.month) {
          week = week.previous;
        }
        return [for (; week.start.month == start.month; week = week.next) week];
      case PeriodUnit.month:
        return [
          for (var m = 1; m <= 12; m++)
            Period(PeriodUnit.month, DateTime(start.year, m)),
        ];
      case PeriodUnit.year:
        return [
          for (var y = _firstDate.year; y <= _lastDate.year; y++)
            Period(PeriodUnit.year, DateTime(y)),
        ];
    }
  }

  String _tileLabel(Period p) {
    switch (p.unit) {
      case PeriodUnit.day:
        return DateFormat('EEE d').format(p.start);
      case PeriodUnit.week:
        final last = DateTime(p.end.year, p.end.month, p.end.day - 1);
        return '${p.start.day}–${last.day}';
      case PeriodUnit.month:
        return DateFormat('MMM').format(p.start);
      case PeriodUnit.year:
        return p.label;
    }
  }

  // Centres the selected period in the strip, after layout so the strip's
  // dimensions are known.
  void _revealSelected({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_stripController.hasClients) return;
      final position = _stripController.position;
      final index = _stripPeriods().indexOf(widget.selected);
      final tileCenter =
          _stripPadding + index * (_tileWidth + _tileGap) + _tileWidth / 2;
      final target = (tileCenter - position.viewportDimension / 2)
          .clamp(0.0, position.maxScrollExtent)
          .toDouble();
      if (animate) {
        _stripController.animateTo(
          target,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      } else {
        _stripController.jumpTo(target);
      }
    });
  }

  bool _enabled(Period p) =>
      p.end.isAfter(_firstDate) && !p.start.isAfter(_lastDate);

  Future<void> _openPicker() async {
    final unit = widget.selected.unit;
    final picked = unit == PeriodUnit.day || unit == PeriodUnit.week
        ? await showDatePicker(
            context: context,
            initialDate: widget.selected.anchor,
            firstDate: _firstDate,
            lastDate: _lastDate,
            helpText: unit == PeriodUnit.week
                ? 'Pick any day of the week'
                : null,
          )
        : await showMonthYearPicker(
            context,
            initialDate: widget.selected.start,
            firstDate: _firstDate,
            lastDate: _lastDate,
            mode: unit == PeriodUnit.year
                ? MonthYearPickerMode.yearOnly
                : MonthYearPickerMode.monthYear,
          );
    if (picked != null && mounted) widget.onChanged(Period(unit, picked));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final selected = widget.selected;
    final unitName = selected.unit.name;
    final tiles = _stripPeriods();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 12, 0),
          child: Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Previous $unitName',
                      icon: const Icon(Icons.chevron_left_rounded),
                      color: cs.primary,
                      onPressed: _enabled(selected.previous)
                          ? () => widget.onChanged(selected.previous)
                          : null,
                    ),
                    Flexible(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: _openPicker,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 8,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  selected.label,
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                    color: cs.onSurface,
                                  ),
                                ),
                                Icon(
                                  Icons.expand_more,
                                  size: 20,
                                  color: cs.onSurface.withValues(alpha: 0.6),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Next $unitName',
                      icon: const Icon(Icons.chevron_right_rounded),
                      color: cs.primary,
                      onPressed: _enabled(selected.next)
                          ? () => widget.onChanged(selected.next)
                          : null,
                    ),
                  ],
                ),
              ),
              if (!selected.isCurrent)
                IconButton(
                  tooltip: selected.unit == PeriodUnit.day
                      ? 'Back to today'
                      : 'Back to current $unitName',
                  icon: const Icon(Icons.today_rounded, size: 20),
                  color: cs.primary,
                  onPressed: () =>
                      widget.onChanged(Period.current(selected.unit)),
                ),
              if (widget.trailing != null) widget.trailing!,
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 0, 8),
          child: Row(
            children: [
              _buildUnitMenu(cs),
              const SizedBox(width: 6),
              Expanded(
                child: SingleChildScrollView(
                  controller: _stripController,
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.only(
                    left: _stripPadding,
                    right: 16,
                  ),
                  child: Row(
                    children: [
                      for (final (i, p) in tiles.indexed) ...[
                        if (i > 0) const SizedBox(width: _tileGap),
                        _buildTile(cs, p),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildUnitMenu(ColorScheme cs) {
    return PopupMenuButton<PeriodUnit>(
      tooltip: 'Show by day, week, month or year',
      initialValue: widget.selected.unit,
      position: PopupMenuPosition.under,
      onSelected: (unit) => widget.onChanged(widget.selected.withUnit(unit)),
      itemBuilder: (_) => [
        for (final unit in PeriodUnit.values)
          CheckedPopupMenuItem(
            value: unit,
            checked: unit == widget.selected.unit,
            child: Text(unit.label),
          ),
      ],
      child: Container(
        width: 92,
        height: 40,
        padding: const EdgeInsets.only(left: 12, right: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: cs.primary.withValues(alpha: 0.12),
        ),
        child: Row(
          children: [
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  widget.selected.unit.label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: cs.primary,
                  ),
                ),
              ),
            ),
            Icon(Icons.arrow_drop_down, size: 20, color: cs.primary),
          ],
        ),
      ),
    );
  }

  Widget _buildTile(ColorScheme cs, Period p) {
    final isSelected = p == widget.selected;
    final enabled = _enabled(p);

    return Semantics(
      button: true,
      selected: isSelected,
      child: Container(
        width: _tileWidth,
        height: 40,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          gradient: isSelected ? HeaderColors.gradientOf(context) : null,
          color: isSelected
              ? null
              : cs.surfaceContainerHighest.withValues(alpha: 0.4),
          border: p.isCurrent && !isSelected
              ? Border.all(color: cs.primary, width: 1.5)
              : null,
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: enabled && !isSelected ? () => widget.onChanged(p) : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    _tileLabel(p),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: isSelected
                          ? Colors.white
                          : cs.onSurface.withValues(
                              alpha: enabled ? 0.8 : 0.25,
                            ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
