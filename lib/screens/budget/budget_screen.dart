import 'package:flutter/material.dart';

import '../../data/data_manager.dart';
import '../../models/models.dart';
import '../../theme/app_colors.dart';
import '../../utils/budget.dart';
import '../../utils/money_format.dart';
import '../../utils/recently_deleted.dart';
import '../../utils/period.dart';
import '../../utils/uncategorized.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/logo_image.dart';
import '../../widgets/online_store.dart';
import '../../widgets/period_navigator.dart';
import '../../widgets/soft_panel.dart';
import '../categories/uncategorized_screen.dart';
import 'budget_sheets.dart';

/// What may be spent in a month or year, divided into the three sections and
/// their categories, and how that is going.
class BudgetScreen extends StatefulWidget {
  final String currency;

  /// What to show first. Null, a day or a week shows its month.
  final Period? period;

  const BudgetScreen({super.key, required this.currency, this.period});

  @override
  State<BudgetScreen> createState() => _BudgetScreenState();
}

class _BudgetScreenState extends State<BudgetScreen>
    with ReloadsRestored {
  @override
  void reloadRestored() => _load();

  late Period _period = switch (widget.period) {
    null => Period.current(PeriodUnit.month),
    final p when p.budgetMonths == null => p.withUnit(PeriodUnit.month),
    final p => p,
  };
  List<Category> _categories = const [];
  List<Transaction> _transactions = const [];
  bool _loading = true;
  final _open = {...BudgetSection.values};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final (categories, transactions, _) = await (
      DataManager.getCategories(),
      DataManager.getTransactions(),
      BudgetPlans.load(),
    ).wait;
    if (!mounted) return;
    setState(() {
      // Firestore reads come back empty when they fail; keep what was shown.
      if (categories.isNotEmpty) _categories = categories;
      if (transactions.isNotEmpty) _transactions = transactions;
      _loading = false;
    });
  }

  String _money(double v) => formatMoney(v, widget.currency, decimals: 0);

  static const _colors = {
    BudgetSection.needs: GlassCard.blue,
    BudgetSection.required: GlassCard.orange,
    BudgetSection.investment: GlassCard.aqua,
  };

  Future<void> _setBudget() async {
    if (await showBudgetSheet(
          context,
          period: _period,
          currency: widget.currency,
        ) &&
        mounted) {
      setState(() {});
    }
  }

  Future<void> _editCategory(Category c) async {
    final updated = await showCategoryBudgetSheet(
      context,
      category: c,
      period: _period,
      currency: widget.currency,
    );
    if (updated == null || !mounted) return;
    setState(
      () => _categories = [
        for (final other in _categories) other.id == c.id ? updated : other,
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const LogoTitle('Budget'),
      flexibleSpace: Container(
        decoration: BoxDecoration(gradient: HeaderColors.gradientOf(context)),
      ),
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : Column(
            children: [
              PeriodNavigator(
                selected: _period,
                units: const [PeriodUnit.month, PeriodUnit.year],
                onChanged: (p) => setState(() => _period = p),
              ),
              Expanded(child: _body()),
            ],
          ),
  );

  Widget _body() {
    final spent = <String, double>{};
    for (final t in _transactions) {
      if (t.type != 'expense' || !_period.contains(t.date)) continue;
      final name = needsCategory(t) ? kUncategorized : t.category;
      spent[name] = (spent[name] ?? 0) + t.amount;
    }
    final unsorted = spent.remove(kUncategorized) ?? 0;
    final known = {
      for (final c in _categories)
        if (!c.isIncome) c.name: c,
    };
    final bySection = {for (final s in BudgetSection.values) s: <Category>[]};
    for (final c in [
      ...known.values,
      // Deleted ones that still have payments.
      for (final name in spent.keys)
        if (!known.containsKey(name))
          Category(id: '', name: name, icon: 'Category', color: '#607D8B'),
    ]) {
      bySection[BudgetSection.of(c)]!.add(c);
    }
    double spentOn(Category c) => spent[c.name] ?? 0;
    double sum(BudgetSection s) =>
        bySection[s]!.fold(0.0, (all, c) => all + spentOn(c));

    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        4,
        16,
        24 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        _summary({for (final s in BudgetSection.values) s: sum(s)}, unsorted),
        const SizedBox(height: 12),
        FilledButton.tonalIcon(
          onPressed: _setBudget,
          icon: const Icon(Icons.tune),
          label: Text(
            BudgetPlans.limit(_period) == null
                ? 'Set a budget'
                : 'Change budget and percentages',
          ),
        ),
        const SizedBox(height: 18),
        for (final s in BudgetSection.values)
          _section(s, bySection[s]!, spentOn, sum(s)),
        if (unsorted > 0)
          SoftPanel(
            child: SoftRow(
              logo: const LogoImage(
                'pictures/other',
                name: kUncategorized,
                color: Colors.blueGrey,
                size: 42,
              ),
              title: 'Not sorted yet',
              caption: 'Choose categories to count these in a section',
              amount: AmountAndNote(_money(unsorted)),
              onTap: () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        UncategorizedScreen(currency: widget.currency),
                  ),
                );
                _load();
              },
            ),
          ),
      ],
    );
  }

  Widget _summary(Map<BudgetSection, double> sections, double unsorted) {
    final spent = sections.values.fold(unsorted, (a, b) => a + b);
    final limit = BudgetPlans.limit(_period);
    final (covered, months) = BudgetPlans.coverage(_period);
    final left = (limit ?? 0) - spent;
    final whole = limit == null || spent > limit ? spent : limit;
    return GlassCard(
      label: limit == null ? 'Spent' : 'Budget',
      count: _period.label,
      amount: _money(limit ?? spent),
      note: limit == null
          ? Text('No budget set ${_period.inWords} yet', style: GlassCard.faded)
          : covered < months
          ? Text('Set for $covered of $months months', style: GlassCard.faded)
          : null,
      stats: [
        if (limit != null) ...[
          ('Spent', _money(spent), null),
          (
            left < 0 ? 'Over budget' : 'Left',
            _money(left.abs()),
            left < 0 ? AppColors.expenseDark : null,
          ),
        ],
      ],
      parts: [
        if (whole > 0) ...[
          for (final s in BudgetSection.values)
            if (sections[s]! > 0)
              (label: s.label, share: sections[s]! / whole, color: _colors[s]!),
          if (whole > sections.values.fold(0.0, (a, b) => a + b))
            (
              label: limit == null ? 'Not sorted' : 'Left',
              share: 1 - sections.values.fold(0.0, (a, b) => a + b) / whole,
              color: GlassCard.rest,
            ),
        ],
      ],
    );
  }

  /// Putting aside more than planned is nothing to warn about.
  Color _barColor(BudgetSection s, double spent, double limit) =>
      s == BudgetSection.investment
      ? AppColors.income(context)
      : spent > limit
      ? AppColors.expense(context)
      : spent > limit * 0.7
      ? AppColors.warning(context)
      : AppColors.income(context);

  Widget _section(
    BudgetSection s,
    List<Category> categories,
    double Function(Category) spentOn,
    double spent,
  ) {
    final limit = BudgetPlans.limit(_period, s);
    final all = BudgetPlans.limit(_period) ?? 0;
    final months = _period.budgetMonths!;
    final given = categories.fold(
      0.0,
      (sum, c) => sum + (c.budgetLimit ?? 0) * months,
    );
    final uses = {
      for (final c in categories) c: budgetUse(c, _period, _transactions),
    };
    final rows = [...categories]
      ..sort((a, b) {
        final bySpent = spentOn(b).compareTo(spentOn(a));
        if (bySpent != 0) return bySpent;
        final byLimit = (b.budgetLimit ?? 0).compareTo(a.budgetLimit ?? 0);
        return byLimit != 0
            ? byLimit
            : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    final left = (limit ?? 0) - spent;
    return FoldingPanel(
      logo: LogoImage(s.logo, name: s.label, color: _colors[s]!, size: 44),
      title: s.label,
      caption: limit == null
          ? s.hint
          : [
              if (all > 0) percent(limit / all),
              left >= 0
                  ? '${_money(left)} left'
                  : s == BudgetSection.investment
                  ? '${_money(-left)} more than planned'
                  : '${_money(-left)} over',
            ].join(' · '),
      amount: AmountAndNote(
        _money(spent),
        note: limit == null ? null : 'of ${_money(limit)}',
      ),
      open: _open.contains(s),
      onToggle: () => setState(() => _open.remove(s) || _open.add(s)),
      rows: () => [
        if (limit != null && limit > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
            child: ExcludeSemantics(
              child: LinearProgressIndicator(
                value: (spent / limit).clamp(0.0, 1.0),
                minHeight: 6,
                color: _barColor(s, spent, limit),
                backgroundColor: _barColor(
                  s,
                  spent,
                  limit,
                ).withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          ),
        for (final c in rows) _row(s, c, uses[c], spentOn(c)),
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
            child: Text(
              'No categories here yet. Open one from another section to move '
              'it.',
              style: fadedText(context),
            ),
          )
        else if (limit != null && given > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
            child: Text(
              given > limit + 0.5
                  ? 'The category budgets add up to ${_money(given)}, '
                        '${_money(given - limit)} more than this section has.'
                  : 'The category budgets add up to ${_money(given)} of '
                        '${_money(limit)}.',
              style: fadedText(context),
            ),
          ),
      ],
    );
  }

  Widget _row(BudgetSection s, Category c, BudgetUse? use, double spent) =>
      SoftRow(
        logo: CategoryLogo(c, size: 38),
        title: c.name,
        caption: use == null
            ? c.id.isEmpty
                  ? 'Deleted category'
                  : 'No budget'
            : use.period == _period
            ? '${_money(use.spent)} of ${_money(use.limit)}'
            : '${_money(use.spent)} of ${_money(use.limit)} '
                  'in ${use.period.label}',
        progress: use == null ? null : use.spent / use.limit,
        progressColor: use == null ? null : _barColor(s, use.spent, use.limit),
        amount: spent > 0 ? AmountAndNote(_money(spent)) : null,
        onTap: c.id.isEmpty ? null : () => _editCategory(c),
      );
}
