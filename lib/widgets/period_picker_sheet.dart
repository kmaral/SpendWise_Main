import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../utils/period.dart';
import 'app_bottom_sheet.dart';

/// Lets the user pick any number of days, weeks, months or years, whichever
/// [initial] is made of. Returns null if closed without choosing.
Future<Period?> showSeveralPeriodsPicker(
  BuildContext context, {
  required Period initial,
  required DateTime firstDate,
  required DateTime lastDate,
}) => showModalBottomSheet<Period>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  builder: (_) => _SeveralPeriodsSheet(
    initial: initial,
    firstDate: firstDate,
    lastDate: lastDate,
  ),
);

class _SeveralPeriodsSheet extends StatefulWidget {
  final Period initial;
  final DateTime firstDate, lastDate;

  const _SeveralPeriodsSheet({
    required this.initial,
    required this.firstDate,
    required this.lastDate,
  });

  @override
  State<_SeveralPeriodsSheet> createState() => _SeveralPeriodsSheetState();
}

class _SeveralPeriodsSheetState extends State<_SeveralPeriodsSheet> {
  static const _yearsPerPage = 12;

  late final PeriodUnit _unit = widget.initial.unit;
  late final Set<Period> _selected = {...widget.initial.parts};

  /// Holding another tile selects everything between it and this one.
  late Period? _lastTapped = widget.initial.parts.last;

  /// Any date on the page being shown: a month of days or weeks, a year of
  /// months, or twelve years.
  late DateTime _page = widget.initial.parts.last.start;

  int get _firstYear => _page.year - _page.year % _yearsPerPage;

  bool _enabled(Period p) =>
      p.end.isAfter(widget.firstDate) && !p.start.isAfter(widget.lastDate);

  DateTime _pageAt(int offset) => switch (_unit) {
    PeriodUnit.day ||
    PeriodUnit.week => DateTime(_page.year, _page.month + offset),
    PeriodUnit.month => DateTime(_page.year + offset),
    PeriodUnit.year => DateTime(_firstYear + offset * _yearsPerPage),
  };

  bool _pageEnabled(DateTime page) =>
      page.year + (_unit == PeriodUnit.year ? _yearsPerPage : 1) >
          widget.firstDate.year &&
      page.year <= widget.lastDate.year;

  String get _pageLabel => switch (_unit) {
    PeriodUnit.day || PeriodUnit.week => DateFormat('MMMM yyyy').format(_page),
    PeriodUnit.month => '${_page.year}',
    PeriodUnit.year => '$_firstYear – ${_firstYear + _yearsPerPage - 1}',
  };

  List<Period> get _tiles {
    final y = _page.year, m = _page.month;
    switch (_unit) {
      case PeriodUnit.day:
        return [
          for (var d = 1; d <= DateUtils.getDaysInMonth(y, m); d++)
            Period(_unit, DateTime(y, m, d)),
        ];
      case PeriodUnit.week:
        var week = Period(_unit, DateTime(y, m));
        if (week.start.month != m) week = week.next;
        return [for (; week.start.month == m; week = week.next) week];
      case PeriodUnit.month:
        return [for (var i = 1; i <= 12; i++) Period(_unit, DateTime(y, i))];
      case PeriodUnit.year:
        return [
          for (var i = 0; i < _yearsPerPage; i++)
            Period(_unit, DateTime(_firstYear + i)),
        ];
    }
  }

  String _tileLabel(Period p) => switch (_unit) {
    PeriodUnit.day => '${p.start.day}',
    PeriodUnit.week =>
      '${DateFormat('d MMM').format(p.start)} – '
          '${DateFormat('d MMM').format(DateTime(p.end.year, p.end.month, p.end.day - 1))}',
    PeriodUnit.month => DateFormat('MMM').format(p.start),
    PeriodUnit.year => p.label,
  };

  void _toggle(Period p) => setState(() {
    if (!_selected.remove(p)) _selected.add(p);
    _lastTapped = p;
  });

  void _selectUpTo(Period p) => setState(() {
    final from = _lastTapped ?? p;
    final (first, last) = from.start.isBefore(p.start) ? (from, p) : (p, from);
    for (var x = first; !x.start.isAfter(last.start); x = x.next) {
      _selected.add(x);
    }
    _lastTapped = p;
  });

  void _selectLast(int count) => setState(() {
    _selected.clear();
    var p = Period.current(_unit);
    _lastTapped = p;
    _page = p.start;
    for (var i = 0; i < count; i++, p = p.previous) {
      _selected.add(p);
    }
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final name = _unit.name;
    final count = _selected.length;
    final presets = switch (_unit) {
      PeriodUnit.day => const [7, 14, 30],
      PeriodUnit.week => const [2, 4, 8],
      PeriodUnit.month => const [3, 6, 12],
      PeriodUnit.year => const [2, 3, 5],
    };

    return AppBottomSheetShell(
      title: 'Select ${name}s',
      subtitle:
          'Tap each $name you want. Hold one to select everything up to it.',
      footer: Row(
        children: [
          TextButton(
            onPressed: count == 0
                ? null
                : () => setState(() {
                    _selected.clear();
                    _lastTapped = null;
                  }),
            child: const Text('Clear'),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton(
              onPressed: count == 0
                  ? null
                  : () => Navigator.pop(context, Period.several(_selected)),
              child: Text(
                count == 0
                    ? 'Select at least one'
                    : 'Show $count $name${count == 1 ? '' : 's'}',
              ),
            ),
          ),
        ],
      ),
      child: SingleChildScrollView(
        child: Column(
          children: [
            Wrap(
              spacing: 8,
              alignment: WrapAlignment.center,
              children: [
                for (final n in presets)
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    label: Text('Last $n ${name}s'),
                    onPressed: () => _selectLast(n),
                  ),
              ],
            ),
            Row(
              children: [
                _pageButton(Icons.chevron_left_rounded, 'Earlier', -1),
                Expanded(
                  child: Text(
                    _pageLabel,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                _pageButton(Icons.chevron_right_rounded, 'Later', 1),
              ],
            ),
            GridView(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(vertical: 8),
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: switch (_unit) {
                  PeriodUnit.day => 7,
                  PeriodUnit.week => 2,
                  _ => 4,
                },
                mainAxisExtent: 44,
                mainAxisSpacing: 6,
                crossAxisSpacing: _unit == PeriodUnit.day ? 4 : 8,
              ),
              children: [
                if (_unit == PeriodUnit.day) ...[
                  for (final d in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                    Center(
                      child: Text(
                        d,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: cs.onSurface.withValues(alpha: 0.6),
                        ),
                      ),
                    ),
                  for (
                    var i = 1;
                    i < DateTime(_page.year, _page.month).weekday;
                    i++
                  )
                    const SizedBox.shrink(),
                ],
                for (final p in _tiles) _buildTile(cs, p),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _pageButton(IconData icon, String tooltip, int offset) => IconButton(
    tooltip: tooltip,
    icon: Icon(icon),
    onPressed: _pageEnabled(_pageAt(offset))
        ? () => setState(() => _page = _pageAt(offset))
        : null,
  );

  Widget _buildTile(ColorScheme cs, Period p) {
    final selected = _selected.contains(p);
    final enabled = _enabled(p);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected
            ? cs.primary
            : cs.surfaceContainerHighest.withValues(alpha: 0.4),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: p.isCurrent && !selected
              ? BorderSide(color: cs.primary, width: 1.5)
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? () => _toggle(p) : null,
          onLongPress: enabled ? () => _selectUpTo(p) : null,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  _tileLabel(p),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: selected
                        ? cs.onPrimary
                        : cs.onSurface.withValues(alpha: enabled ? 0.8 : 0.25),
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
