import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

/// How much time a page shows at once.
enum PeriodUnit {
  day('Daily'),
  week('Weekly'),
  month('Monthly'),
  year('Yearly');

  const PeriodUnit(this.label);
  final String label;
}

/// One day, week (Monday to Sunday), calendar month or calendar year, or
/// [several] of one kind, which don't have to follow each other.
class Period {
  final PeriodUnit unit;

  /// The date the user is looking at; stays put when only the unit changes,
  /// so Monthly → Weekly → Monthly comes back to the same month.
  final DateTime anchor;

  /// First moment of the period, and first moment after it. With gaps between
  /// [parts] not everything in here belongs to the period; see [contains].
  final DateTime start, end;

  final List<Period>? _several;

  Period._(this.unit, this.anchor, this.start, this.end, [this._several]);

  factory Period(PeriodUnit unit, DateTime date) {
    final y = date.year, m = date.month, d = date.day;
    // Calendar arithmetic rather than Durations: days aren't always 24 hours.
    final (start, end) = switch (unit) {
      PeriodUnit.day => (DateTime(y, m, d), DateTime(y, m, d + 1)),
      PeriodUnit.week => (
        DateTime(y, m, d - date.weekday + 1),
        DateTime(y, m, d - date.weekday + 8),
      ),
      PeriodUnit.month => (DateTime(y, m), DateTime(y, m + 1)),
      PeriodUnit.year => (DateTime(y), DateTime(y + 1)),
    };
    return Period._(unit, DateTime(y, m, d), start, end);
  }

  factory Period.current(PeriodUnit unit) => Period(unit, DateTime.now());

  /// [periods] together; they must all have the same unit. [anchor] is the
  /// one to stay near, by default the last.
  factory Period.several(Iterable<Period> periods, {DateTime? anchor}) {
    final parts = {for (final p in periods) ...p.parts}.toList()
      ..sort((a, b) => a.start.compareTo(b.start));
    if (parts.length == 1) return parts.single;
    return Period._(
      parts.first.unit,
      anchor ?? parts.last.anchor,
      parts.first.start,
      parts.last.end,
      List.unmodifiable(parts),
    );
  }

  /// The single days, weeks, months or years in this period, oldest first.
  List<Period> get parts => _several ?? [this];

  bool get isSeveral => _several != null;

  bool contains(DateTime date) =>
      !date.isBefore(start) &&
      date.isBefore(end) &&
      (_several?.any((p) => p.contains(date)) ?? true);

  /// Whether this is today, this week, this month or this year.
  bool get isCurrent => !isSeveral && contains(DateTime.now());

  /// This period with the single period [part] added, or taken out if it was
  /// already in. The last one can't be taken out.
  Period toggled(Period part) {
    final rest = parts.where((p) => p != part).toList();
    if (rest.isEmpty) return this;
    return Period.several(
      rest.length < parts.length ? rest : [...rest, part],
      anchor: part.start,
    );
  }

  bool get _hasGaps {
    for (var i = 1; i < parts.length; i++) {
      if (parts[i].start != parts[i - 1].end) return true;
    }
    return false;
  }

  /// Days and weeks. Income seldom falls in one, so pages show what was spent
  /// there instead of a balance.
  bool get isShort => unit == PeriodUnit.day || unit == PeriodUnit.week;

  /// How many monthly budgets this covers; null for days and weeks.
  int? get budgetMonths => switch (unit) {
    PeriodUnit.month => parts.length,
    PeriodUnit.year => parts.length * 12,
    _ => null,
  };

  Period get previous =>
      Period(unit, DateTime(start.year, start.month, start.day - 1));
  Period get next => Period(unit, end);

  Period withUnit(PeriodUnit unit) => Period(
    unit,
    isCurrent
        ? DateTime.now()
        : contains(anchor)
        ? anchor
        : parts.last.start,
  );

  /// "Thu, 24 Dec 2026", "21 – 27 Dec 2026", "December 2026" or "2026"; for
  /// several "Jan – Mar 2026", "Jan, Mar 2026" or "5 months".
  String get label => isSeveral
      ? _severalLabel
      : switch (unit) {
          PeriodUnit.day => DateFormat('EEE, d MMM yyyy').format(start),
          PeriodUnit.week => _range(start, end, withYear: true),
          PeriodUnit.month => DateFormat('MMMM yyyy').format(start),
          PeriodUnit.year => '${start.year}',
        };

  String get _severalLabel {
    final last = parts.last.start;
    if (!_hasGaps) {
      return switch (unit) {
        PeriodUnit.day || PeriodUnit.week => _range(start, end, withYear: true),
        PeriodUnit.month =>
          '${DateFormat(start.year == last.year ? 'MMM' : 'MMM yyyy').format(start)}'
              ' – ${DateFormat('MMM yyyy').format(last)}',
        PeriodUnit.year => '${start.year} – ${last.year}',
      };
    }
    if (parts.length > 3 || unit == PeriodUnit.week) {
      return '${parts.length} ${unit.name}s';
    }
    if (unit == PeriodUnit.year) {
      return parts.map((p) => '${p.start.year}').join(', ');
    }
    final format = unit == PeriodUnit.day ? 'd MMM' : 'MMM';
    final sameYear = start.year == last.year;
    final names = parts.map(
      (p) => DateFormat(sameYear ? format : '$format yy').format(p.start),
    );
    return '${names.join(', ')}${sameYear ? ' ${start.year}' : ''}';
  }

  /// Completes a sentence: "No expenses …this week / in December 2026".
  String get inWords {
    if (isSeveral) {
      final on = unit == PeriodUnit.day ? 'on' : 'in';
      return '$on the ${parts.length} chosen ${unit.name}s';
    }
    if (isCurrent) {
      return unit == PeriodUnit.day ? 'today' : 'this ${unit.name}';
    }
    return switch (unit) {
      PeriodUnit.day => 'on $label',
      PeriodUnit.week => 'from $label',
      _ => 'in $label',
    };
  }

  /// The smaller steps inside this period, for charts and breakdowns: a
  /// year's months, a month's weeks (cut off at the month's ends) or a week's
  /// days. A single day has none. Several periods are compared with each
  /// other, or added up by week, month or year if there are too many to fit.
  List<PeriodSlice> get slices {
    if (isSeveral) return _severalSlices;
    switch (unit) {
      case PeriodUnit.day:
        return const [];
      case PeriodUnit.week:
        return [
          for (var i = 0; i < 7; i++)
            _daySlice(DateTime(start.year, start.month, start.day + i)),
        ];
      case PeriodUnit.month:
        final result = <PeriodSlice>[];
        var from = start;
        while (from.isBefore(end)) {
          final weekEnd = Period(PeriodUnit.week, from).end;
          final to = weekEnd.isBefore(end) ? weekEnd : end;
          final last = DateTime(to.year, to.month, to.day - 1);
          result.add(
            PeriodSlice(
              from,
              to,
              from.day == last.day ? '${from.day}' : '${from.day}–${last.day}',
              _range(from, to),
            ),
          );
          from = to;
        }
        return result;
      case PeriodUnit.year:
        return [
          for (var m = 1; m <= 12; m++)
            PeriodSlice(
              DateTime(start.year, m),
              DateTime(start.year, m + 1),
              DateFormat.MMM().format(DateTime(start.year, m)),
              DateFormat('MMMM yyyy').format(DateTime(start.year, m)),
            ),
        ];
    }
  }

  /// The parts, grouped by the first unit that leaves few enough to chart.
  (PeriodUnit, List<List<Period>>) get _groups {
    for (final by in PeriodUnit.values.skip(unit.index)) {
      final groups = <Period, List<Period>>{};
      for (final p in parts) {
        groups.putIfAbsent(Period(by, p.start), () => []).add(p);
      }
      final short = by == PeriodUnit.day || by == PeriodUnit.week;
      if (groups.length <= (short ? 7 : 12) || by == PeriodUnit.year) {
        return (by, groups.values.toList());
      }
    }
    throw StateError('unreachable');
  }

  List<PeriodSlice> get _severalSlices {
    final (by, groups) = _groups;
    final months = {for (final g in groups) g.first.start.month};
    return [
      for (final g in groups)
        PeriodSlice(
          g.first.start,
          g.last.end,
          switch (by) {
            PeriodUnit.day ||
            PeriodUnit.week => DateFormat('d/M').format(g.first.start),
            // The year only matters if a month name comes up twice.
            PeriodUnit.month => DateFormat(
              months.length == groups.length ? 'MMM' : 'M/yy',
            ).format(g.first.start),
            PeriodUnit.year => '${g.first.start.year}',
          },
          switch (by) {
            PeriodUnit.day => g.first.label,
            PeriodUnit.week => _range(
              g.first.start,
              g.last.end,
              withYear: true,
            ),
            _ => Period(by, g.first.start).label,
          },
        ),
    ];
  }

  /// What [slices] are called: "day", "week", "month" or "year".
  String get sliceName => isSeveral
      ? _groups.$1.name
      : switch (unit) {
          PeriodUnit.day || PeriodUnit.week => 'day',
          PeriodUnit.month => 'week',
          PeriodUnit.year => 'month',
        };

  static PeriodSlice _daySlice(DateTime day) => PeriodSlice(
    day,
    DateTime(day.year, day.month, day.day + 1),
    DateFormat.E().format(day),
    DateFormat('EEE, d MMM').format(day),
  );

  static String _range(DateTime from, DateTime end, {bool withYear = false}) {
    final last = DateTime(end.year, end.month, end.day - 1);
    final year = withYear ? ' yyyy' : '';
    if (from.day == last.day && from.month == last.month) {
      return DateFormat('d MMM$year').format(from);
    }
    final first = from.month == last.month
        ? '${from.day}'
        : DateFormat('d MMM').format(from);
    return '$first – ${DateFormat('d MMM$year').format(last)}';
  }

  @override
  bool operator ==(Object other) =>
      other is Period &&
      other.unit == unit &&
      other.start == start &&
      listEquals(other._several, _several);

  @override
  int get hashCode => Object.hash(unit, start, parts.length);
}

class PeriodSlice {
  final DateTime start, end;

  /// [label] fits under a chart bar; [fullLabel] stands on its own.
  final String label, fullLabel;

  const PeriodSlice(this.start, this.end, this.label, this.fullLabel);

  bool contains(DateTime date) => !date.isBefore(start) && date.isBefore(end);
}
