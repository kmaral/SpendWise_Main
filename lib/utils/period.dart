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

/// One day, week (Monday to Sunday), calendar month or calendar year.
class Period {
  final PeriodUnit unit;

  /// The date the user is looking at; stays put when only the unit changes,
  /// so Monthly → Weekly → Monthly comes back to the same month.
  final DateTime anchor;

  /// First moment of the period, and first moment after it.
  final DateTime start, end;

  Period._(this.unit, this.anchor, this.start, this.end);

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

  bool contains(DateTime date) => !date.isBefore(start) && date.isBefore(end);

  bool get isCurrent => contains(DateTime.now());

  Period get previous =>
      Period(unit, DateTime(start.year, start.month, start.day - 1));
  Period get next => Period(unit, end);

  Period withUnit(PeriodUnit unit) =>
      Period(unit, isCurrent ? DateTime.now() : anchor);

  /// "Thu, 24 Dec 2026", "21 – 27 Dec 2026", "December 2026" or "2026".
  String get label => switch (unit) {
    PeriodUnit.day => DateFormat('EEE, d MMM yyyy').format(start),
    PeriodUnit.week => _range(start, end, withYear: true),
    PeriodUnit.month => DateFormat('MMMM yyyy').format(start),
    PeriodUnit.year => '${start.year}',
  };

  /// Completes a sentence: "No expenses …this week / in December 2026".
  String get inWords {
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
  /// days. A single day has none.
  List<PeriodSlice> get slices {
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

  /// What [slices] are called: "day", "week" or "month".
  String get sliceName => switch (unit) {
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
      other is Period && other.unit == unit && other.start == start;

  @override
  int get hashCode => Object.hash(unit, start);
}

class PeriodSlice {
  final DateTime start, end;

  /// [label] fits under a chart bar; [fullLabel] stands on its own.
  final String label, fullLabel;

  const PeriodSlice(this.start, this.end, this.label, this.fullLabel);

  bool contains(DateTime date) => !date.isBefore(start) && date.isBefore(end);
}
