import 'dart:math';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../models/models.dart';
import '../../theme/app_colors.dart';
import '../../utils/loan_math.dart';
import '../../utils/money_format.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/section_header.dart';
import 'loan_balance_chart.dart';

/// "4 yr 8 mo"
String _duration(int months) => [
  if (months >= 12) '${months ~/ 12} yr',
  if (months % 12 != 0 || months == 0) '${months % 12} mo',
].join(' ');

enum _Extra {
  percent('% of principal', '1'),
  emi('EMIs', '1'),
  amount('Amount', '10000');

  const _Extra(this.label, this.start);
  final String label;

  /// What the box holds when this is first picked.
  final String start;
}

enum _Often {
  once('Once, now'),
  monthly('Every month'),
  yearly('Every year');

  const _Often(this.label);
  final String label;
}

/// Where a loan stands, what is still to come, and what paying extra changes.
class LoanReportScreen extends StatefulWidget {
  final Loan loan;
  final String currency;

  const LoanReportScreen({
    super.key,
    required this.loan,
    required this.currency,
  });

  @override
  State<LoanReportScreen> createState() => _LoanReportScreenState();
}

class _LoanReportScreenState extends State<LoanReportScreen> {
  late final Loan _loan = widget.loan;
  late final LoanPlan? _plan = _loan.plan();
  late final DateTime _nextEmi = _loan.nextEmiDate(DateTime.now());

  _Extra _extra = _Extra.percent;
  _Often _often = _Often.once;
  final _valueCtrl = TextEditingController(text: _Extra.percent.start);

  @override
  void dispose() {
    _valueCtrl.dispose();
    super.dispose();
  }

  String _money(double amount) =>
      formatMoney(amount, widget.currency, decimals: 0);

  /// The month the last of [months] EMIs is paid.
  String _lastEmi(int months) => months == 0
      ? 'Today'
      : DateFormat('MMM yyyy').format(addMonths(_nextEmi, months - 1));

  LoanPlan? _planWith(double extra, _Often often) => _loan.plan(
    once: often == _Often.once ? extra : 0,
    monthly: often == _Often.monthly ? extra : 0,
    yearly: often == _Often.yearly ? extra : 0,
  );

  /// The extra as typed in the calculator, in money. Null while it isn't a
  /// number above 0.
  double? get _extraMoney {
    final value = double.tryParse(_valueCtrl.text.trim());
    if (value == null || !value.isFinite || value <= 0) return null;
    return switch (_extra) {
      _Extra.percent => _loan.principalLeft * value / 100,
      _Extra.emi => _loan.effectiveEmi * value,
      _Extra.amount => value,
    };
  }

  @override
  Widget build(BuildContext context) {
    final plan = _plan;
    // Worked out on every change, so the chart and the EMIs follow it.
    final extra = _extraMoney;
    final after = extra == null ? null : _planWith(extra, _often);
    return Scaffold(
      appBar: AppBar(
        title: const LogoTitle('Loan Report'),
        flexibleSpace: Container(
          decoration: BoxDecoration(gradient: HeaderColors.gradientOf(context)),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _summary(plan),
            if (plan == null)
              const _Section(
                title: 'Payments still to come',
                children: [
                  Text(
                    "This EMI doesn't cover the interest, so the loan would "
                    'never be paid off. Check the EMI, rate and tenure in '
                    'Edit Loan.',
                  ),
                ],
              )
            else if (plan.length > 0) ...[
              _calculator(plan, extra, after),
              _chart(plan, extra, after),
              _monthByMonth(after ?? plan, after == null ? null : extra),
              _comparison(plan),
            ],
          ],
        ),
      ),
    );
  }

  Widget _summary(LoanPlan? plan) {
    final cs = Theme.of(context).colorScheme;
    final loan = _loan;
    return _Section(
      title: loan.name,
      subtitle: [
        _money(loan.principal),
        if (loan.interestRate != null) '${editableNumber(loan.interestRate)}%',
        '${loan.tenureMonths} months',
        'EMI ${_money(loan.effectiveEmi)}',
      ].join(' · '),
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: loan.progress,
            minHeight: 10,
            backgroundColor: cs.onSurface.withValues(alpha: 0.1),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '${(loan.progress * 100).toStringAsFixed(1)}% of the principal repaid',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 12),
        _Line('Total paid', _money(loan.totalPaid), strong: true),
        _Line('Principal paid', _money(loan.principalRepaid)),
        _Line('Interest paid', _money(loan.interestPaid)),
        if (loan.isActive) ...[
          const Divider(),
          if (plan != null)
            _Line(
              'Total still to pay',
              _money(loan.principalLeft + plan.interest),
              strong: true,
            ),
          _Line('Principal remaining', _money(loan.principalLeft)),
          if (plan != null) ...[
            _Line('Interest remaining', _money(plan.interest)),
            if (plan.length > 0) ...[
              _Line('EMIs left', '${plan.length} (${_duration(plan.length)})'),
              _Line('Last EMI', _lastEmi(plan.length)),
            ],
            const Divider(),
            _Line(
              'Total interest on this loan',
              _money(loan.interestPaid + plan.interest),
              strong: true,
            ),
          ],
          if (loan.principalPaid == null && loan.totalPaid > 0) ...[
            const SizedBox(height: 8),
            _note(
              'The principal and interest paid are worked out from the rate '
              'and EMI. To match your bank exactly, enter Principal Paid from '
              'its statement in Edit Loan.',
            ),
          ],
        ],
      ],
    );
  }

  Widget _note(String text) => Text(
    text,
    style: TextStyle(
      fontSize: 12,
      color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65),
    ),
  );

  Widget _calculator(LoanPlan plan, double? extra, LoanPlan? after) {
    return _Section(
      title: 'Pay extra calculator',
      subtitle: 'Change anything here and the whole page follows',
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final e in _Extra.values)
              ChoiceChip(
                label: Text(e.label),
                selected: _extra == e,
                onSelected: (_) => setState(() {
                  if (_extra != e) _valueCtrl.text = e.start;
                  _extra = e;
                }),
              ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _valueCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: switch (_extra) {
              _Extra.percent => 'Percent of the remaining principal',
              _Extra.emi => 'Number of extra EMIs',
              _Extra.amount => 'Extra amount',
            },
            prefixText: _extra == _Extra.amount ? widget.currency : null,
            suffixText: _extra == _Extra.percent ? '%' : null,
            errorText: extra != null ? null : 'Enter more than 0',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final o in _Often.values)
              ChoiceChip(
                label: Text(o.label),
                selected: _often == o,
                onSelected: (_) => setState(() => _often = o),
              ),
          ],
        ),
        if (extra != null && after != null) ..._result(plan, extra, after),
      ],
    );
  }

  List<Widget> _result(LoanPlan plan, double extra, LoanPlan after) {
    final saved = plan.interest - after.interest;
    final sooner = plan.length - after.length;
    final green = AppColors.income(context);
    final left = _loan.principalLeft - extra;

    return [
      const SizedBox(height: 12),
      _Line('You pay extra', switch (_often) {
        _Often.once => _money(extra),
        _Often.monthly => '${_money(extra)} a month',
        _Often.yearly => '${_money(extra)} a year',
      }, strong: true),
      const SizedBox(height: 8),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: green.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: green.withValues(alpha: 0.3)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'You save ${_money(saved)} in interest',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: green,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              sooner > 0
                  ? 'and finish ${_duration(sooner)} sooner'
                  : 'The number of EMIs stays the same, but the last one is '
                        'smaller',
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      _Columns(const ['', 'Now', 'With extra'], header: true),
      _Columns([
        'Interest left',
        _money(plan.interest),
        _money(after.interest),
      ]),
      _Columns(['EMIs left', '${plan.length}', '${after.length}']),
      _Columns(['Last EMI', _lastEmi(plan.length), _lastEmi(after.length)]),
      if (_often == _Often.yearly) ...[
        const SizedBox(height: 8),
        _note('The extra is paid with every 12th EMI from now.'),
      ],
      if (_often == _Often.once && left > 0) ...[
        const SizedBox(height: 8),
        _note(
          'This keeps your EMI the same. If the bank lowers the EMI instead '
          'and keeps ${plan.length} EMIs, it becomes about '
          '${_money(emiFor(left, _loan.planRate, plan.length))}.',
        ),
      ],
      const SizedBox(height: 8),
      _note(
        "Doesn't include any prepayment fee. Check with your bank before "
        'paying extra.',
      ),
    ];
  }

  Widget _comparison(LoanPlan plan) {
    final emi = _loan.effectiveEmi;
    final onePercent = _loan.principalLeft / 100;
    return _Section(
      title: 'What a little extra does',
      children: [
        const _Columns(['Extra', 'Interest saved', 'Sooner by'], header: true),
        for (final (label, extra, often) in [
          ('1% of principal, once', onePercent, _Often.once),
          ('1 EMI, once', emi, _Often.once),
          ('1% of principal, every year', onePercent, _Often.yearly),
          ('1 EMI, every year', emi, _Often.yearly),
        ])
          if (_planWith(extra, often) case final after?)
            _Columns([
              label,
              _money(plan.interest - after.interest),
              _duration(plan.length - after.length),
            ]),
      ],
    );
  }

  Widget _chart(LoanPlan plan, double? extra, LoanPlan? after) => _Section(
    title: 'Balance over time',
    subtitle: 'Principal left after each EMI. Touch the chart for a month.',
    children: [
      LoanBalanceChart(
        balance: _loan.principalLeft,
        now: plan,
        withExtra: after,
        once: _often == _Often.once ? extra ?? 0 : 0,
        nextEmi: _nextEmi,
        currency: widget.currency,
      ),
    ],
  );

  /// Every payment in [plan], under its year. [extra] is the calculator's,
  /// already counted in [plan].
  Widget _monthByMonth(LoanPlan plan, double? extra) {
    final once = extra != null && _often == _Often.once
        ? min(extra, _loan.principalLeft)
        : 0.0;
    final years = <int, List<(DateTime, PlanMonth)>>{};
    for (final (i, m) in plan.months.indexed) {
      final date = addMonths(_nextEmi, i);
      years.putIfAbsent(date.year, () => []).add((date, m));
    }
    double total(
      List<(DateTime, PlanMonth)> months,
      double Function(PlanMonth) of,
    ) => months.fold(0.0, (sum, m) => sum + of(m.$2));

    return _Section(
      title: 'Month by month',
      subtitle: extra == null
          ? 'Without any extra. Tap a year to open it.'
          : 'With ${_money(extra)} extra ${switch (_often) {
              _Often.once => 'now',
              _Often.monthly => 'every month',
              _Often.yearly => 'every year',
            }}. Tap a year to open it.',
      children: [
        if (once > 0) _Line('Extra paid now', _money(once), strong: true),
        for (final MapEntry(key: year, value: months) in years.entries)
          ExpansionTile(
            // Keeps an open year open while the calculator changes.
            key: ValueKey(year),
            initiallyExpanded: year == _nextEmi.year,
            tilePadding: EdgeInsets.zero,
            shape: const Border(),
            title: Text(
              '$year',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              'Principal ${_money(total(months, (m) => m.principal))} · '
              'interest ${_money(total(months, (m) => m.interest))} · '
              'left ${_money(months.last.$2.balance)}',
              style: const TextStyle(fontSize: 12),
            ),
            children: [
              const _Columns([
                'Month',
                'You pay',
                'Principal',
                'Interest',
                'Left',
              ], header: true),
              for (final (date, m) in months)
                _Columns([
                  DateFormat('MMM').format(date),
                  _money(m.principal + m.interest),
                  _money(m.principal),
                  _money(m.interest),
                  _money(m.balance),
                ]),
            ],
          ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget> children;

  const _Section({required this.title, this.subtitle, required this.children});

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 16),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(title: title, subtitle: subtitle),
          ...children,
        ],
      ),
    ),
  );
}

class _Line extends StatelessWidget {
  final String label;
  final String value;
  final bool strong;

  const _Line(this.label, this.value, {this.strong = false});

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontWeight: strong ? FontWeight.w800 : FontWeight.w500,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(flex: 5, child: Text(label, style: style)),
          const SizedBox(width: 8),
          Expanded(
            flex: 4,
            child: Text(value, textAlign: TextAlign.end, style: style),
          ),
        ],
      ),
    );
  }
}

/// A table row: the first cell is its label, the others are figures.
class _Columns extends StatelessWidget {
  final List<String> cells;
  final bool header;

  const _Columns(this.cells, {this.header = false});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final style = TextStyle(
      fontSize: header ? 12 : 13,
      fontWeight: header ? FontWeight.w700 : FontWeight.w500,
      color: header ? cs.onSurface.withValues(alpha: 0.65) : cs.onSurface,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            flex: cells.length > 3 ? 2 : 4,
            child: Text(cells.first, style: style),
          ),
          for (final cell in cells.skip(1))
            Expanded(
              flex: 3,
              child: Padding(
                padding: const EdgeInsets.only(left: 6),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(cell, style: style),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
