import 'package:flutter/material.dart';

import '../../models/investment.dart';
import '../../utils/loan_math.dart' show addMonths;
import '../../utils/money_format.dart';
import '../../widgets/app_bottom_sheet.dart';
import 'investment_groups.dart';

enum MaturityFilter {
  matured('Matured'),
  threeMonths('Matures within 3 months', 3),
  year('Matures within a year', 12);

  const MaturityFilter(this.label, [this.months = 0]);
  final String label;
  final int months;

  bool matches(Investment i, DateTime now) {
    final maturity = i.maturityDate;
    if (maturity == null) return false;
    final today = DateUtils.dateOnly(now);
    final day = DateUtils.dateOnly(maturity);
    if (this == matured) return !day.isAfter(today);
    return day.isAfter(today) && !day.isAfter(addMonths(today, months));
  }
}

enum ReturnsFilter {
  profit('In profit'),
  loss('In loss');

  const ReturnsFilter(this.label);
  final String label;

  bool matches(Investment i) =>
      this == profit ? i.gainLoss > 0 : i.gainLoss < 0;
}

/// Which investments to show. Any of the chosen types and any of the chosen
/// banks will do; everything else has to match.
@immutable
class InvestmentFilter {
  final Set<String> types;

  /// Banks, brokers and fund houses, as [holderKey] gives them.
  final Set<String> holders;
  final MaturityFilter? maturity;
  final ReturnsFilter? returns;

  const InvestmentFilter({
    this.types = const {},
    this.holders = const {},
    this.maturity,
    this.returns,
  });

  /// The same for "HDFC Bank" and "hdfc bank"; empty without one.
  static String holderKey(Investment i) =>
      InvestmentGrouping.holderOf(i).toLowerCase();

  int get count =>
      types.length +
      holders.length +
      (maturity == null ? 0 : 1) +
      (returns == null ? 0 : 1);
  bool get isActive => count > 0;

  /// Whether it goes further than the one type a tab stands for.
  bool get isNarrowed => count > 1 || (isActive && types.isEmpty);

  bool matches(Investment i, DateTime now) =>
      (types.isEmpty || types.contains(i.type)) &&
      (holders.isEmpty || holders.contains(holderKey(i))) &&
      (maturity?.matches(i, now) ?? true) &&
      (returns?.matches(i) ?? true);

  static Set<String> _toggled(Set<String> set, String value) =>
      set.contains(value) ? ({...set}..remove(value)) : {...set, value};

  InvestmentFilter withTypes(Set<String> types) => InvestmentFilter(
    types: types,
    holders: holders,
    maturity: maturity,
    returns: returns,
  );
  InvestmentFilter toggleType(String type) => withTypes(_toggled(types, type));

  InvestmentFilter withHolders(Set<String> holders) => InvestmentFilter(
    types: types,
    holders: holders,
    maturity: maturity,
    returns: returns,
  );
  InvestmentFilter toggleHolder(String key) =>
      withHolders(_toggled(holders, key));

  InvestmentFilter withMaturity(MaturityFilter? maturity) => InvestmentFilter(
    types: types,
    holders: holders,
    maturity: maturity,
    returns: returns,
  );

  InvestmentFilter withReturns(ReturnsFilter? returns) => InvestmentFilter(
    types: types,
    holders: holders,
    maturity: maturity,
    returns: returns,
  );

  /// Without types and banks that none of [investments] has any more, as
  /// there would be no way to take those off.
  InvestmentFilter keeping(List<Investment> investments) =>
      withTypes(
        types.intersection({for (final i in investments) i.type}),
      ).withHolders(
        holders.intersection({for (final i in investments) holderKey(i)}),
      );
}

/// Opens the filter sheet; its badge counts the filters in effect.
class InvestmentFilterButton extends StatelessWidget {
  final InvestmentFilter filter;
  final List<Investment> investments;
  final String currency;
  final ValueChanged<InvestmentFilter> onChanged;

  const InvestmentFilterButton({
    super.key,
    required this.filter,
    required this.investments,
    required this.currency,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Filter investments',
    icon: Badge(
      isLabelVisible: filter.isActive,
      label: Text('${filter.count}'),
      child: const Icon(Icons.filter_list),
    ),
    color: Theme.of(context).colorScheme.primary,
    onPressed: () async {
      final picked = await showModalBottomSheet<InvestmentFilter>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => _FilterSheet(
          initial: filter,
          investments: investments,
          currency: currency,
        ),
      );
      if (picked != null && context.mounted) onChanged(picked);
    },
  );
}

/// What a bank's key stands for, as first written.
String _holderName(String key, List<Investment> investments) => key.isEmpty
    ? 'No bank or broker'
    : InvestmentGrouping.holderOf(
        investments.firstWhere((i) => InvestmentFilter.holderKey(i) == key),
      );

/// The filters in effect, each removable. A single type has its tab and isn't
/// repeated here.
class ActiveInvestmentFilters extends StatelessWidget {
  final InvestmentFilter filter;
  final List<Investment> investments;
  final ValueChanged<InvestmentFilter> onChanged;

  const ActiveInvestmentFilters({
    super.key,
    required this.filter,
    required this.investments,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    if (!filter.isNarrowed) return const SizedBox.shrink();
    Widget chip(String label, InvestmentFilter without) => InputChip(
      label: Text(label),
      deleteButtonTooltipMessage: 'Remove $label',
      onDeleted: () => onChanged(without),
    );
    return Align(
      alignment: Alignment.centerLeft,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
        child: Row(
          spacing: 8,
          children: [
            if (filter.types.length > 1)
              for (final t in filter.types)
                chip(Investment.typeLabel(t), filter.toggleType(t)),
            for (final h in filter.holders)
              chip(_holderName(h, investments), filter.toggleHolder(h)),
            if (filter.maturity case final m?)
              chip(m.label, filter.withMaturity(null)),
            if (filter.returns case final r?)
              chip(r.label, filter.withReturns(null)),
            TextButton(
              onPressed: () => onChanged(const InvestmentFilter()),
              child: const Text('Clear all'),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterSheet extends StatefulWidget {
  final InvestmentFilter initial;
  final List<Investment> investments;
  final String currency;

  const _FilterSheet({
    required this.initial,
    required this.investments,
    required this.currency,
  });

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late InvestmentFilter _filter = widget.initial;
  final _now = DateTime.now();

  late final List<String> _types = [
    for (final g in InvestmentGroup.of(
      widget.investments,
      InvestmentGrouping.type,
    ))
      g.items.first.type,
  ];
  late final List<String> _holders = [
    for (final g in InvestmentGroup.of(
      widget.investments,
      InvestmentGrouping.holder,
    ))
      g.key,
  ];

  List<Investment> _found(InvestmentFilter filter) =>
      widget.investments.where((i) => filter.matches(i, _now)).toList();

  /// A choice with how many it finds along with the other choices made.
  Widget _choice(
    String label, {
    required bool selected,
    required InvestmentFilter toggled,
    required InvestmentFilter alone,
    IconData? icon,
  }) => FilterChip(
    avatar: icon == null || selected ? null : Icon(icon, size: 16),
    label: Text(
      '$label (${_found(alone).length})',
      overflow: TextOverflow.ellipsis,
    ),
    selected: selected,
    onSelected: (_) => setState(() => _filter = toggled),
  );

  List<Widget> _section(String title, List<Widget> choices) => [
    Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 4),
      child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
    ),
    Wrap(spacing: 8, children: choices),
  ];

  @override
  Widget build(BuildContext context) {
    final f = _filter;
    final found = _found(f);
    final value = found.fold(0.0, (s, i) => s + i.currentValue);
    return AppBottomSheetShell(
      title: 'Filter',
      subtitle: 'Choose as many types and banks as you like',
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Worth ${formatMoney(value, widget.currency, decimals: 0)}',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              TextButton(
                onPressed: f.isActive
                    ? () => setState(() => _filter = const InvestmentFilter())
                    : null,
                child: const Text('Clear'),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: () => Navigator.pop(context, f),
                  child: Text(
                    'Show ${found.length} investment${found.length == 1 ? '' : 's'}',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_types.length > 1)
              ..._section('Type', [
                for (final t in _types)
                  _choice(
                    Investment.typeLabel(t),
                    icon: InvestmentMeta.of(t).icon,
                    selected: f.types.contains(t),
                    toggled: f.toggleType(t),
                    alone: f.withTypes({t}),
                  ),
              ]),
            if (_holders.length > 1)
              ..._section('Bank / broker', [
                for (final h in _holders)
                  _choice(
                    _holderName(h, widget.investments),
                    selected: f.holders.contains(h),
                    toggled: f.toggleHolder(h),
                    alone: f.withHolders({h}),
                  ),
              ]),
            if (widget.investments.any((i) => i.maturityDate != null))
              ..._section('Maturity', [
                for (final m in MaturityFilter.values)
                  _choice(
                    m.label,
                    selected: f.maturity == m,
                    toggled: f.withMaturity(f.maturity == m ? null : m),
                    alone: f.withMaturity(m),
                  ),
              ]),
            ..._section('Returns', [
              for (final r in ReturnsFilter.values)
                _choice(
                  r.label,
                  selected: f.returns == r,
                  toggled: f.withReturns(f.returns == r ? null : r),
                  alone: f.withReturns(r),
                ),
            ]),
          ],
        ),
      ),
    );
  }
}
