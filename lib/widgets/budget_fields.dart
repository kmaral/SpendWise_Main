import 'package:flutter/material.dart';

import '../utils/budget.dart';

/// Whether an amount is for a month or a year.
class MonthOrYear extends StatelessWidget {
  final bool yearly;
  final ValueChanged<bool> onChanged;

  const MonthOrYear({super.key, required this.yearly, required this.onChanged});

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: SegmentedButton<bool>(
      showSelectedIcon: false,
      segments: const [
        ButtonSegment(value: false, label: Text('Per month')),
        ButtonSegment(value: true, label: Text('Per year')),
      ],
      selected: {yearly},
      onSelectionChanged: (v) => onChanged(v.first),
    ),
  );
}

/// Which part of the budget a category is in.
class SectionChoice extends StatelessWidget {
  final BudgetSection selected;
  final ValueChanged<BudgetSection> onChanged;

  const SectionChoice({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    children: [
      for (final s in BudgetSection.values)
        ChoiceChip(
          label: Text(s.label),
          selected: s == selected,
          showCheckmark: false,
          onSelected: (_) => onChanged(s),
        ),
    ],
  );
}
