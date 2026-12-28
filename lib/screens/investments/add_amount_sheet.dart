import 'dart:math';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../models/investment.dart';
import '../../utils/deposit_math.dart';
import '../../utils/form_validators.dart';
import '../../utils/money_format.dart';
import '../../widgets/app_bottom_sheet.dart';

/// Asks for an extra amount to put into [investment]. Returns what the
/// investment is with it, not saved yet, or null when nothing was added.
Future<Investment?> showAddAmount(
  BuildContext context,
  Investment investment,
  String currency,
) => showModalBottomSheet<Investment>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  builder: (_) => _AddAmountSheet(investment: investment, currency: currency),
);

class _AddAmountSheet extends StatefulWidget {
  final Investment investment;
  final String currency;

  const _AddAmountSheet({required this.investment, required this.currency});

  @override
  State<_AddAmountSheet> createState() => _AddAmountSheetState();
}

class _AddAmountSheetState extends State<_AddAmountSheet> {
  final _formKey = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _units = TextEditingController();
  final _worth = TextEditingController();
  bool _worthTyped = false;
  late final DateTime _first, _last;
  late DateTime _date;

  Investment get _before => widget.investment;

  /// Whether its value follows from its rate, and needn't be asked for.
  bool get _worksItselfOut => _before.deposit != null;

  /// A quantity can only be added to when there is one.
  bool get _hasUnits => (_before.units ?? 0) > 0;

  @override
  void initState() {
    super.initState();
    DateTime day(DateTime d) => DateTime(d.year, d.month, d.day);
    _first = day(_before.startDate);
    var last = day(DateTime.now());
    final maturity = _before.maturityDate;
    if (_worksItselfOut && maturity!.isBefore(last)) last = day(maturity);
    _last = last.isBefore(_first) ? _first : last;
    _date = _last;
  }

  @override
  void dispose() {
    for (final c in [_amount, _units, _worth]) {
      c.dispose();
    }
    super.dispose();
  }

  static double? _number(TextEditingController c) {
    final number = double.tryParse(c.text.trim());
    return number != null && number.isFinite ? number : null;
  }

  Investment? get _after {
    final amount = _number(_amount) ?? 0;
    if (amount <= 0) return null;
    return _before.adding((
      date: _date,
      amount: amount,
      units: _hasUnits ? max(0, _number(_units) ?? 0) : null,
    ), worth: _worksItselfOut ? null : _number(_worth));
  }

  void _amountChanged(String _) => setState(() {
    if (!_worthTyped) {
      _worth.text = editableNumber(
        _before.currentValue + (_number(_amount) ?? 0),
      );
    }
  });

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: _first,
      lastDate: _last,
    );
    if (picked != null) setState(() => _date = picked);
  }

  void _add() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(context, _after);
  }

  @override
  Widget build(BuildContext context) {
    final after = _after;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: AppBottomSheetShell(
        title: 'Add Amount',
        subtitle: 'To ${_before.name.isEmpty ? 'this investment' : _before.name}',
        footer: SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _add,
            icon: const Icon(Icons.add),
            label: const Text('Add'),
          ),
        ),
        child: SingleChildScrollView(
          // Room for the first field's label.
          padding: const EdgeInsets.only(top: 6),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _field(
                  _amount,
                  'Extra Amount *',
                  autofocus: true,
                  prefix: widget.currency,
                  validator: validateAmount,
                  onChanged: _amountChanged,
                ),
                const SizedBox(height: 12),
                InkWell(
                  onTap: _pickDate,
                  child: InputDecorator(
                    decoration: InputDecoration(
                      labelText: 'Added On',
                      border: const OutlineInputBorder(),
                      prefixIcon: const Icon(Icons.calendar_today, size: 18),
                      isDense: true,
                      helperText: _worksItselfOut
                          ? 'It earns interest from this day'
                          : null,
                    ),
                    child: Text(DateFormat('dd MMM yyyy').format(_date)),
                  ),
                ),
                if (_hasUnits) ...[
                  const SizedBox(height: 12),
                  _field(
                    _units,
                    'Quantity / Units Bought',
                    validator: validateOptionalNotNegative,
                    onChanged: (_) => setState(() {}),
                  ),
                ],
                if (!_worksItselfOut) ...[
                  const SizedBox(height: 12),
                  _field(
                    _worth,
                    'Current Value After This *',
                    prefix: widget.currency,
                    helper: 'Change it if the price has moved',
                    validator: validateNotNegative,
                    onChanged: (_) => setState(() => _worthTyped = true),
                  ),
                ],
                if (after != null) ...[
                  const SizedBox(height: 14),
                  _Changes(
                    before: _before,
                    after: after,
                    currency: widget.currency,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    required String? Function(String?) validator,
    required ValueChanged<String> onChanged,
    String? prefix,
    String? helper,
    bool autofocus = false,
  }) => TextFormField(
    controller: controller,
    autofocus: autofocus,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    validator: validator,
    onChanged: onChanged,
    decoration: InputDecoration(
      labelText: label,
      prefixText: prefix,
      helperText: helper,
      border: const OutlineInputBorder(),
      isDense: true,
    ),
  );
}

/// What the extra amount changes, before and after.
class _Changes extends StatelessWidget {
  final Investment before, after;
  final String currency;

  const _Changes({
    required this.before,
    required this.after,
    required this.currency,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    String money(double v) => formatMoney(v, currency, decimals: 0);
    Widget line(String label, String from, String to) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 12,
        children: [
          Text(label, style: const TextStyle(fontSize: 13)),
          Text.rich(
            TextSpan(
              children: [
                if (from != to)
                  TextSpan(
                    text: '$from  →  ',
                    style: TextStyle(
                      color: cs.onSurface.withValues(alpha: 0.6),
                    ),
                  ),
                TextSpan(
                  text: to,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ],
            ),
            style: const TextStyle(fontSize: 13),
          ),
        ],
      ),
    );
    final (was, now) = (before.deposit, after.deposit);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          line(
            'Invested',
            money(before.investedAmount),
            money(after.investedAmount),
          ),
          line(
            'Current value',
            money(before.currentValue),
            money(after.currentValue),
          ),
          if (was != null && now != null)
            line(
              'Maturity amount',
              money(was.maturityValue),
              money(now.maturityValue),
            ),
          if (after.units case final units? when units != before.units)
            line('Quantity', _plain(before.units!), _plain(units)),
          if ((before.avgBuyPrice, after.avgBuyPrice) case (
            final from?,
            final to?,
          ) when from != to)
            line(
              'Average price',
              formatMoney(from, currency),
              formatMoney(to, currency),
            ),
        ],
      ),
    );
  }

  static String _plain(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v';
}

/// The extra amounts of an investment being edited.
class AddedAmounts extends StatelessWidget {
  final List<AddedAmount> added;
  final String currency;
  final VoidCallback onAdd;
  final ValueChanged<AddedAmount> onRemove;

  const AddedAmounts({
    super.key,
    required this.added,
    required this.currency,
    required this.onAdd,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final a in added)
        Row(
          children: [
            Expanded(
              child: Text(
                [
                  DateFormat('dd MMM yyyy').format(a.date),
                  if ((a.units ?? 0) > 0) '${_Changes._plain(a.units!)} bought',
                ].join(' · '),
                style: const TextStyle(fontSize: 13),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '+${formatMoney(a.amount, currency, decimals: 0)}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            IconButton(
              tooltip: 'Remove this amount',
              icon: Icon(
                Icons.delete_outline,
                size: 20,
                color: Theme.of(context).colorScheme.error,
              ),
              onPressed: () => onRemove(a),
            ),
          ],
        ),
      OutlinedButton.icon(
        onPressed: onAdd,
        icon: const Icon(Icons.add, size: 18),
        label: const Text('Add Extra Amount'),
      ),
    ],
  );
}
