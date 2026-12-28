import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../models/models.dart';
import '../../theme/app_colors.dart';
import '../../utils/money_format.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/details_sheet.dart';
import '../../widgets/soft_panel.dart';
import 'loan_report_screen.dart';
import 'loans_screens.dart';

/// A loan in short, wherever loans are listed.
class LoanRow extends StatelessWidget {
  final Loan loan;
  final String currency;
  final VoidCallback onTap;

  /// Whether to say who it is from; not below a heading that does.
  final bool showLender;

  const LoanRow({
    super.key,
    required this.loan,
    required this.currency,
    required this.onTap,
    this.showLender = true,
  });

  @override
  Widget build(BuildContext context) {
    final lender = loan.lender?.trim() ?? '';
    final left = loan.isActive ? loan.plan()?.length : null;
    return SoftRow(
      logo: BrandLogo(
        Brands.ofLoan(loan),
        icon: Icons.account_balance,
        color: Theme.of(context).colorScheme.primary,
        size: 42,
      ),
      title: loan.name,
      caption: [
        if (showLender && lender.isNotEmpty && lender != loan.name) lender,
        if (!loan.isActive)
          'Closed'
        else
          '${formatMoney(loan.emiAmount, currency, decimals: 0)} a month',
        if (left != null && left > 0) '$left EMI${left == 1 ? '' : 's'} left',
      ].join(' · '),
      progress: loan.progress,
      progressColor: loan.progress >= 1
          ? AppColors.income(context)
          : Theme.of(context).colorScheme.primary,
      amount: AmountAndNote(
        formatMoney(
          loan.isActive ? loan.remainingAmount : loan.principalAmount,
          currency,
          decimals: 0,
        ),
        note: '${(loan.progress * 100).toStringAsFixed(0)}% repaid',
      ),
      onTap: onTap,
    );
  }
}

enum _LoanAction { report, edit, copy }

/// Shows everything known about [loan], and opens its report, or it to edit
/// or copy, when asked. Returns whether it may have changed.
Future<bool> openLoan(BuildContext context, Loan loan, String currency) async {
  String money(double v) => formatMoney(v, currency, decimals: 0);
  final day = DateFormat('dd MMM yyyy');
  final left = loan.isActive ? loan.plan()?.length : null;
  final extra = loan.paymentHistory
      .where((p) => p.isExtra)
      .fold(0.0, (s, p) => s + p.amount);
  final type = loan.type?.trim() ?? '';
  final action = await DetailsSheet<_LoanAction>(
    kind: loan.isActive ? 'Active loan' : 'Closed loan',
    logo: BrandLogo(
      Brands.ofLoan(loan),
      icon: Icons.account_balance,
      color: Theme.of(context).colorScheme.primary,
      size: 48,
    ),
    title: loan.name,
    subtitle: loan.lender == loan.name ? null : loan.lender,
    amount: money(loan.remainingAmount),
    note:
        'Principal left · ${(loan.progress * 100).toStringAsFixed(1)}% repaid',
    facts: [
      ('Loan amount', money(loan.principal)),
      ('Paid so far', money(loan.paidAmount)),
      ('Principal repaid', money(loan.principalRepaid)),
      ('Interest paid', money(loan.interestPaid)),
      ('EMI', '${money(loan.emiAmount)} a month'),
      (
        'Interest rate',
        loan.interestRate == null
            ? null
            : '${editableNumber(loan.interestRate)}% a year',
      ),
      if (loan.isActive) ...[
        ('Next EMI', day.format(loan.nextEmiDate(DateTime.now()))),
        ('EMIs left', left == null ? null : '$left'),
      ],
      ('Tenure', '${loan.tenureMonths} months'),
      (
        'Payments recorded',
        loan.paymentHistory.isEmpty ? null : '${loan.paymentsCompleted}',
      ),
      ('Extra payments', extra > 0 ? money(extra) : null),
      ('Started on', day.format(loan.startDate)),
      ('Ends on', day.format(loan.endDate)),
      (
        'Type',
        type.isEmpty ? null : '${type[0].toUpperCase()}${type.substring(1)}',
      ),
    ],
    actions: const [
      (
        value: _LoanAction.report,
        label: 'Report & calculator',
        icon: Icons.calculate_outlined,
        danger: false,
      ),
      (
        value: _LoanAction.edit,
        label: 'Edit',
        icon: Icons.edit_outlined,
        danger: false,
      ),
      (value: _LoanAction.copy, label: 'Copy', icon: Icons.copy, danger: false),
    ],
  ).show(context);
  if (action == null || !context.mounted) return false;
  await Navigator.push<Object?>(
    context,
    MaterialPageRoute<Object?>(
      builder: (_) => switch (action) {
        _LoanAction.report => LoanReportScreen(loan: loan, currency: currency),
        _LoanAction.edit => EditLoanScreen(loan: loan, currency: currency),
        _LoanAction.copy => AddLoanScreen(currency: currency, copyFrom: loan),
      },
    ),
  );
  return true;
}
