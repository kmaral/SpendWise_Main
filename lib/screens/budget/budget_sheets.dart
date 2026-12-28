import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../data/data_manager.dart';
import '../../models/models.dart';
import '../../utils/budget.dart';
import '../../utils/form_validators.dart';
import '../../utils/money_format.dart';
import '../../utils/period.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/budget_fields.dart';
import '../../widgets/details_sheet.dart';
import '../../widgets/logo_image.dart';
import '../../widgets/soft_panel.dart';

/// Sets the whole budget and how it is divided. Returns whether it changed.
Future<bool> showBudgetSheet(
  BuildContext context, {
  required Period period,
  required String currency,
}) async =>
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _BudgetSheet(period, currency),
    ) ??
    false;

/// Sets the budget and section of one category. Returns it as saved.
Future<Category?> showCategoryBudgetSheet(
  BuildContext context, {
  required Category category,
  required Period period,
  required String currency,
}) => showModalBottomSheet<Category>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  builder: (_) => _CategoryBudgetSheet(category, period, currency),
);

/// The month a budget set while [period] is shown starts with.
DateTime _monthIn(Period period) {
  final now = DateTime.now();
  final day = period.contains(now) ? now : period.parts.last.start;
  return DateTime(day.year, day.month);
}

class _BudgetSheet extends StatefulWidget {
  final Period period;
  final String currency;

  const _BudgetSheet(this.period, this.currency);

  @override
  State<_BudgetSheet> createState() => _BudgetSheetState();
}

class _BudgetSheetState extends State<_BudgetSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _month = _monthIn(widget.period);
  late final _now = BudgetPlans.on(_month);
  late bool _yearly = _now?.yearly ?? widget.period.unit == PeriodUnit.year;
  late final _amount = TextEditingController(
    text: editableNumber(_now?.amount),
  );
  late final _shares = {
    for (final s in BudgetSection.values)
      s: TextEditingController(
        text: '${(_now?.shares ?? BudgetPlan.usual)[s] ?? 0}',
      ),
  };
  bool _only = false;

  @override
  void dispose() {
    _amount.dispose();
    for (final c in _shares.values) {
      c.dispose();
    }
    super.dispose();
  }

  int _shareOf(BudgetSection s) =>
      (int.tryParse(_shares[s]!.text.trim()) ?? 0).clamp(0, 100);
  int get _total => BudgetSection.values.fold(0, (sum, s) => sum + _shareOf(s));

  Future<void> _save() async {
    if (!_formKey.currentState!.validate() || _total != 100) return;
    await BudgetPlans.put(
      BudgetPlan(
        from: _yearly ? DateTime(_month.year) : _month,
        amount: double.parse(_amount.text.trim()),
        yearly: _yearly,
        shares: {for (final s in BudgetSection.values) s: _shareOf(s)},
      ),
      only: _only,
    );
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final amount = double.tryParse(_amount.text.trim()) ?? 0;
    final off = 100 - _total;
    final when = _yearly
        ? '${_month.year}'
        : DateFormat('MMMM yyyy').format(_month);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: AppBottomSheetShell(
        title: 'Set budget',
        footer: FilledButton(
          onPressed: off == 0 ? _save : null,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          child: Text(
            off == 0
                ? 'Save Budget'
                : off > 0
                ? '$off% left to divide'
                : '${-off}% too much',
          ),
        ),
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 4),
                TextFormField(
                  controller: _amount,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'Total Budget',
                    border: const OutlineInputBorder(),
                    prefixText: widget.currency,
                  ),
                  validator: validateAmount,
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 10),
                MonthOrYear(
                  yearly: _yearly,
                  onChanged: (v) => setState(() => _yearly = v),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final only in [false, true])
                      ChoiceChip(
                        label: Text(only ? 'Only $when' : 'From $when on'),
                        selected: _only == only,
                        showCheckmark: false,
                        onSelected: (_) => setState(() => _only = only),
                      ),
                  ],
                ),
                DetailsSheet.heading('How to divide it'),
                for (final s in BudgetSection.values) _share(s, amount, cs),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _share(BudgetSection s, double amount, ColorScheme cs) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Column(
      children: [
        Row(
          children: [
            LogoImage(s.logo, name: s.label, color: cs.primary, size: 38),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.label,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    amount > 0
                        ? '${formatMoney(amount * _shareOf(s) / 100, widget.currency, decimals: 0)}'
                              ' a ${_yearly ? 'year' : 'month'}'
                        : s.hint,
                    style: fadedText(context),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 84,
              child: TextField(
                key: ValueKey(s),
                controller: _shares[s],
                keyboardType: TextInputType.number,
                textAlign: TextAlign.end,
                decoration: const InputDecoration(
                  isDense: true,
                  suffixText: '%',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        Slider(
          value: _shareOf(s).toDouble(),
          max: 100,
          divisions: 20,
          label: '${_shareOf(s)}%',
          semanticFormatterCallback: (v) => '${s.label} ${v.round()}%',
          onChanged: (v) => setState(() => _shares[s]!.text = '${v.round()}'),
        ),
      ],
    ),
  );
}

class _CategoryBudgetSheet extends StatefulWidget {
  final Category category;
  final Period period;
  final String currency;

  const _CategoryBudgetSheet(this.category, this.period, this.currency);

  @override
  State<_CategoryBudgetSheet> createState() => _CategoryBudgetSheetState();
}

class _CategoryBudgetSheetState extends State<_CategoryBudgetSheet> {
  final _formKey = GlobalKey<FormState>();
  late BudgetSection _section = BudgetSection.of(widget.category);
  late bool _yearly = widget.category.budgetYearly;
  late final _amount = TextEditingController(
    text: editableNumber(widget.category.budgetAmount),
  );

  /// Whether what is typed is a percentage of the section.
  bool _inPercent = false;
  bool _saving = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  double? get _typed => double.tryParse(_amount.text.trim());

  /// What the section has in the same time.
  double? get _sectionLimit {
    final monthly = BudgetPlans.on(
      _monthIn(widget.period),
    )?.monthlyFor(_section);
    return monthly == null ? null : monthly * (_yearly ? 12 : 1);
  }

  String _money(double v) => formatMoney(v, widget.currency, decimals: 0);

  void _measureIn(bool percent) {
    final limit = _sectionLimit, typed = _typed;
    setState(() {
      _inPercent = percent;
      if (typed != null && limit != null && limit > 0) {
        _amount.text = editableNumber(
          percent ? typed / limit * 100 : typed * limit / 100,
        );
      }
    });
  }

  Future<void> _save({bool remove = false}) async {
    if (!remove &&
        _amount.text.trim().isNotEmpty &&
        !_formKey.currentState!.validate()) {
      return;
    }
    final typed = _typed;
    final clear = remove || typed == null;
    final amount = clear
        ? null
        : _inPercent
        ? typed * _sectionLimit! / 100
        : typed;
    final updated = widget.category.copyWith(
      section: _section.name,
      budgetLimit: amount == null ? null : amount / (_yearly ? 12 : 1),
      budgetYearly: _yearly,
      clearBudget: clear,
      updatedAt: DateTime.now(),
    );
    setState(() => _saving = true);
    try {
      await DataManager.updateCategory(widget.category, updated);
      if (mounted) Navigator.pop(context, updated);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text("Couldn't save it"),
          content: const Text('Check your connection and try again.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final limit = _sectionLimit, typed = _typed;
    final canMeasure = limit != null && limit > 0;
    final per = _yearly ? 'year' : 'month';
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: AppBottomSheetShell(
        title: widget.category.name,
        footer: Row(
          children: [
            if (widget.category.budgetLimit != null) ...[
              TextButton(
                onPressed: _saving ? null : () => _save(remove: true),
                child: const Text('Remove budget'),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: FilledButton(
                onPressed: _saving ? null : _save,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                child: const Text('Save'),
              ),
            ),
          ],
        ),
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Section',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                SectionChoice(
                  selected: _section,
                  onChanged: (s) => setState(() {
                    _section = s;
                    if ((_sectionLimit ?? 0) <= 0) _inPercent = false;
                  }),
                ),
                DetailsSheet.heading('Budget'),
                TextFormField(
                  controller: _amount,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: _inPercent
                        ? 'Share of ${_section.label}'
                        : 'Budget Limit',
                    border: const OutlineInputBorder(),
                    prefixText: _inPercent ? null : widget.currency,
                    suffixText: _inPercent ? '%' : null,
                    helperText: !canMeasure || typed == null
                        ? null
                        : _inPercent
                        ? '${_money(typed * limit / 100)} a $per'
                        : '${percentOf(typed, limit)} of the '
                              '${_money(limit)} for ${_section.label}',
                    helperMaxLines: 2,
                  ),
                  validator: validateAmount,
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 10),
                MonthOrYear(
                  yearly: _yearly,
                  onChanged: (v) => setState(() => _yearly = v),
                ),
                if (canMeasure) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final percent in [false, true])
                        ChoiceChip(
                          label: Text(
                            percent ? 'As a percentage' : 'As an amount',
                          ),
                          selected: _inPercent == percent,
                          showCheckmark: false,
                          onSelected: (_) {
                            if (percent != _inPercent) _measureIn(percent);
                          },
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String percentOf(double part, double whole) =>
      '${(part / whole * 100).toStringAsFixed(0)}%';
}
