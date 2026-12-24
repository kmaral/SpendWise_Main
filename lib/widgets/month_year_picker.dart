import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

/// What the picker lets the user pick.
enum MonthYearPickerMode {
  /// Month + year (e.g. report filters). Returns the 1st of the picked month.
  monthYear,

  /// Year only (e.g. yearly report filters). Returns Jan 1st of the picked year.
  yearOnly,
}

/// A fast, thumb-friendly bottom sheet for picking a month or a year.
///
/// Replaces the old pattern of reusing the full Material [showDatePicker]
/// with `initialDatePickerMode: DatePickerMode.year` — that forced a
/// "pick a year, then land on a full day calendar and pick a day too" flow,
/// which is a lot of friction for something that only ever needed a month
/// and a year. This picker is one tap to change year, one tap to land on
/// the month (or year), done — no day, no OK button.
Future<DateTime?> showMonthYearPicker(
  BuildContext context, {
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
  MonthYearPickerMode mode = MonthYearPickerMode.monthYear,
}) {
  return showModalBottomSheet<DateTime>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) => _MonthYearPickerSheet(
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: lastDate,
      mode: mode,
    ),
  );
}

class _MonthYearPickerSheet extends StatefulWidget {
  final DateTime initialDate;
  final DateTime firstDate;
  final DateTime lastDate;
  final MonthYearPickerMode mode;

  const _MonthYearPickerSheet({
    required this.initialDate,
    required this.firstDate,
    required this.lastDate,
    required this.mode,
  });

  @override
  State<_MonthYearPickerSheet> createState() => _MonthYearPickerSheetState();
}

class _MonthYearPickerSheetState extends State<_MonthYearPickerSheet> {
  late int _year;
  // For monthYear mode: tapping the year header flips to a scrollable year
  // grid (same trick Material 3's own date picker uses), so jumping from
  // e.g. 2026 to 2019 is still just two taps instead of 84 chevron taps.
  bool _showYearGrid = false;

  static const _monthLabels = [
    'JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN',
    'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC',
  ];

  @override
  void initState() {
    super.initState();
    _year = widget.initialDate.year;
    _showYearGrid = widget.mode == MonthYearPickerMode.yearOnly;
  }

  bool _monthEnabled(int month) {
    final start = DateTime(widget.firstDate.year, widget.firstDate.month);
    final end = DateTime(widget.lastDate.year, widget.lastDate.month);
    final candidate = DateTime(_year, month);
    return !candidate.isBefore(start) && !candidate.isAfter(end);
  }

  bool _yearEnabled(int year) =>
      year >= widget.firstDate.year && year <= widget.lastDate.year;

  void _changeYear(int delta) {
    final next = _year + delta;
    if (_yearEnabled(next)) setState(() => _year = next);
  }

  void _pickMonth(int month) {
    Navigator.pop(context, DateTime(_year, month, 1));
  }

  void _pickYear(int year) {
    if (widget.mode == MonthYearPickerMode.yearOnly) {
      Navigator.pop(context, DateTime(year, 1, 1));
    } else {
      setState(() {
        _year = year;
        _showYearGrid = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final now = DateTime.now();
    final title = widget.mode == MonthYearPickerMode.yearOnly
        ? 'Select Year'
        : 'Select Month';

    return SafeArea(
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        decoration: BoxDecoration(
          color: cs.surface,
          borderRadius: BorderRadius.circular(28),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.15),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Drag handle
              Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: cs.onSurface.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Row(
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: cs.onSurface,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                    visualDensity: VisualDensity.compact,
                    color: cs.onSurface.withValues(alpha: 0.6),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              if (widget.mode == MonthYearPickerMode.monthYear)
                _buildYearHeader(cs)
              else
                const SizedBox(height: 8),
              const SizedBox(height: 16),
              if (_showYearGrid)
                _buildYearGrid(cs, now)
              else
                _buildMonthGrid(cs, now),
              if (widget.mode == MonthYearPickerMode.monthYear &&
                  !_showYearGrid) ...[
                const SizedBox(height: 16),
                _buildQuickChips(cs, now),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildYearHeader(ColorScheme cs) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          onPressed: _yearEnabled(_year - 1) ? () => _changeYear(-1) : null,
          icon: const Icon(Icons.chevron_left),
          color: cs.primary,
        ),
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => _showYearGrid = !_showYearGrid),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$_year',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: cs.onSurface,
                  ),
                ),
                const SizedBox(width: 4),
                AnimatedRotation(
                  turns: _showYearGrid ? 0.5 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: Icon(Icons.expand_more,
                      size: 20, color: cs.onSurface.withValues(alpha: 0.6)),
                ),
              ],
            ),
          ),
        ),
        IconButton(
          onPressed: _yearEnabled(_year + 1) ? () => _changeYear(1) : null,
          icon: const Icon(Icons.chevron_right),
          color: cs.primary,
        ),
      ],
    );
  }

  Widget _buildMonthGrid(ColorScheme cs, DateTime now) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: 12,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 1.5,
      ),
      itemBuilder: (context, index) {
        final month = index + 1;
        final enabled = _monthEnabled(month);
        final selected =
            month == widget.initialDate.month && _year == widget.initialDate.year;
        final isCurrentMonth = month == now.month && _year == now.year;
        return _PickerTile(
          label: _monthLabels[index],
          enabled: enabled,
          selected: selected,
          showRing: isCurrentMonth && !selected,
          onTap: enabled ? () => _pickMonth(month) : null,
        );
      },
    );
  }

  Widget _buildYearGrid(ColorScheme cs, DateTime now) {
    final years = <int>[
      for (var y = widget.firstDate.year; y <= widget.lastDate.year; y++) y,
    ];
    return SizedBox(
      height: 280,
      child: GridView.builder(
        itemCount: years.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.8,
        ),
        itemBuilder: (context, index) {
          final year = years[index];
          final selected = widget.mode == MonthYearPickerMode.yearOnly
              ? year == widget.initialDate.year
              : year == _year;
          return _PickerTile(
            label: '$year',
            enabled: true,
            selected: selected,
            showRing: year == now.year && !selected,
            onTap: () => _pickYear(year),
          );
        },
      ),
    );
  }

  Widget _buildQuickChips(ColorScheme cs, DateTime now) {
    final lastMonth = DateTime(now.year, now.month - 1, 1);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      alignment: WrapAlignment.center,
      children: [
        if (_yearEnabled(now.year) && _monthEnabled(now.month) ||
            _year != now.year)
          ActionChip(
            avatar: Icon(Icons.today, size: 14, color: cs.primary),
            label: const Text('This Month', style: TextStyle(fontSize: 12)),
            onPressed: () {
              if (_year == now.year) {
                _pickMonth(now.month);
              } else {
                setState(() => _year = now.year);
              }
            },
          ),
        ActionChip(
          avatar: Icon(Icons.history, size: 14, color: cs.primary),
          label: const Text('Last Month', style: TextStyle(fontSize: 12)),
          onPressed: () {
            if (_year == lastMonth.year) {
              _pickMonth(lastMonth.month);
            } else {
              setState(() => _year = lastMonth.year);
            }
          },
        ),
      ],
    );
  }
}

class _PickerTile extends StatelessWidget {
  final String label;
  final bool enabled;
  final bool selected;
  final bool showRing;
  final VoidCallback? onTap;

  const _PickerTile({
    required this.label,
    required this.enabled,
    required this.selected,
    required this.showRing,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: selected
            ? HeaderColors.gradientOf(context)
            : null,
        color: selected ? null : cs.surfaceContainerHighest.withValues(alpha: 0.4),
        border: showRing ? Border.all(color: cs.primary, width: 1.5) : null,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: selected
                    ? Colors.white
                    : enabled
                        ? cs.onSurface
                        : cs.onSurface.withValues(alpha: 0.25),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
