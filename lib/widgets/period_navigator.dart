import 'package:flutter/material.dart';

import 'month_year_picker.dart';
import 'period_picker_sheet.dart';
import '../theme/app_customization.dart';
import '../utils/period.dart';

/// For pages that show one [Period] at a time. Opens on the current period in
/// the usual view of its [periodArea], and follows changes to that view.
mixin PeriodPage<T extends StatefulWidget> on State<T> {
  PeriodArea get periodArea;

  late final _view = AppCustomization.activeViews[periodArea]!;
  late Period period = Period.current(_view.value);

  @override
  void initState() {
    super.initState();
    _view.addListener(_followView);
  }

  @override
  void dispose() {
    _view.removeListener(_followView);
    super.dispose();
  }

  void _followView() {
    final unit = _view.value;
    if (unit != period.unit) setState(() => period = period.withUnit(unit));
  }

  void setPeriod(Period value) {
    setState(() => period = value);
    _view.value = value.unit;
  }
}

/// Period switcher: previous/next arrows around a tappable label (opens a
/// picker), and below it the views (daily to yearly) side by side. Several
/// periods can be chosen in a sheet.
class PeriodNavigator extends StatefulWidget {
  final Period selected;
  final ValueChanged<Period> onChanged;

  /// Optional action shown at the end of the top row.
  final Widget? trailing;

  /// The views to choose from.
  final List<PeriodUnit> units;

  const PeriodNavigator({
    super.key,
    required this.selected,
    required this.onChanged,
    this.trailing,
    this.units = PeriodUnit.values,
  });

  @override
  State<PeriodNavigator> createState() => _PeriodNavigatorState();
}

class _PeriodNavigatorState extends State<PeriodNavigator> {
  static final _firstDate = DateTime(2000);
  static DateTime get _lastDate => DateTime(DateTime.now().year + 10, 12, 31);

  bool _enabled(Period p) =>
      p.end.isAfter(_firstDate) && !p.start.isAfter(_lastDate);

  Future<void> _openSeveralPicker() async {
    final picked = await showSeveralPeriodsPicker(
      context,
      initial: widget.selected,
      firstDate: _firstDate,
      lastDate: _lastDate,
    );
    if (picked != null && mounted) widget.onChanged(picked);
  }

  Future<void> _openPicker() async {
    if (widget.selected.isSeveral) return _openSeveralPicker();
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
    final several = selected.isSeveral;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 8, 0),
          child: Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    if (several)
                      const SizedBox(width: 12)
                    else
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
                    if (several)
                      IconButton(
                        tooltip: 'Back to one $unitName',
                        icon: const Icon(Icons.close_rounded, size: 20),
                        color: cs.primary,
                        onPressed: () =>
                            widget.onChanged(selected.withUnit(selected.unit)),
                      )
                    else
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
              if (!selected.isCurrent && !several)
                IconButton(
                  tooltip: selected.unit == PeriodUnit.day
                      ? 'Back to today'
                      : 'Back to current $unitName',
                  icon: const Icon(Icons.today_rounded, size: 20),
                  color: cs.primary,
                  onPressed: () =>
                      widget.onChanged(Period.current(selected.unit)),
                ),
              _buildSeveralButton(cs),
              if (widget.trailing != null) widget.trailing!,
            ],
          ),
        ),
        _buildViews(),
      ],
    );
  }

  Widget _buildSeveralButton(ColorScheme cs) => IconButton(
    tooltip: 'Select several ${widget.selected.unit.name}s',
    isSelected: widget.selected.isSeveral,
    icon: const Icon(Icons.library_add_check_outlined, size: 20),
    selectedIcon: const Icon(Icons.library_add_check, size: 20),
    color: cs.primary,
    onPressed: _openSeveralPicker,
  );

  Widget _buildViews() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
    child: SizedBox(
      width: double.infinity,
      child: SegmentedButton<PeriodUnit>(
        showSelectedIcon: false,
        style: const ButtonStyle(
          visualDensity: VisualDensity.compact,
          padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 4)),
        ),
        segments: [
          for (final unit in widget.units)
            ButtonSegment(
              value: unit,
              label: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(unit.label, maxLines: 1),
              ),
            ),
        ],
        selected: {widget.selected.unit},
        onSelectionChanged: (units) =>
            widget.onChanged(widget.selected.withUnit(units.first)),
      ),
    ),
  );
}
