import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../data/data_manager.dart';
import '../../models/models.dart';
import '../../theme/app_colors.dart';
import '../../utils/money_format.dart';
import '../../utils/recently_deleted.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/online_store.dart';
import '../../widgets/empty_state.dart';
import 'transactions_screens.dart';

/// The transactions behind a number: those of [transactions] that [belongs]
/// picks, newest first. Tapping one opens it.
class TransactionGroupScreen extends StatefulWidget {
  final String title;

  /// When they are from, such as "December 2026".
  final String periodLabel;
  final List<Transaction> transactions;
  final bool Function(Transaction) belongs;
  final List<Category> categories;
  final String currency;

  /// Shown at the top; without them the page uses the app's own colour.
  final IconData icon;
  final Color? color;

  /// Whether the total leaves out money that came in, as for a UPI app. It is
  /// still in the list.
  final bool spentOnly;

  /// Called after a transaction opened from here may have changed.
  final VoidCallback? onChanged;

  const TransactionGroupScreen({
    super.key,
    required this.title,
    required this.periodLabel,
    required this.transactions,
    required this.belongs,
    required this.categories,
    required this.currency,
    this.icon = Icons.receipt_long,
    this.color,
    this.brand,
    this.logo,
    this.spentOnly = false,
    this.onChanged,
  });

  /// Whose transactions these are, to show its logo instead of [icon].
  final String? brand;

  /// Shown instead of either.
  final Widget? logo;

  @override
  State<TransactionGroupScreen> createState() => _TransactionGroupScreenState();
}

class _TransactionGroupScreenState extends State<TransactionGroupScreen>
    with ReloadsRestored {
  // Kept here rather than read from the widget: this is a pushed route, so
  // the list it was opened with never refreshes on its own.
  late List<Transaction> _shown = _pick(widget.transactions);

  List<Transaction> _pick(List<Transaction> all) =>
      all.where(widget.belongs).toList()
        ..sort((a, b) => b.date.compareTo(a.date));

  Future<void> _open(Transaction t) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => EditTransactionScreen(
          transaction: t,
          categories: widget.categories,
          currency: widget.currency,
        ),
      ),
    );
    await reloadRestored();
  }

  @override
  Future<void> reloadRestored() async {
    widget.onChanged?.call();
    final latest = await DataManager.getTransactions();
    // Firestore reads come back empty when they fail; keep what was shown.
    if (!mounted || (latest.isEmpty && _shown.length > 1)) return;
    setState(() => _shown = _pick(latest));
  }

  double _sum(String type) =>
      _shown.where((t) => t.type == type).fold(0.0, (s, t) => s + t.amount);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = widget.color ?? cs.primary;
    final faded = cs.onSurface.withValues(alpha: 0.6);
    final income = _sum('income'), expense = _sum('expense');
    final mixed = income > 0 && expense > 0;
    final total = mixed
        ? (widget.spentOnly ? expense : income - expense)
        : income + expense > 0
        ? income + expense
        : _sum('transfer');

    return Scaffold(
      appBar: AppBar(
        title: LogoTitle(widget.title),
        flexibleSpace: Container(
          decoration: BoxDecoration(
            gradient: widget.color == null
                ? HeaderColors.gradientOf(context)
                : LinearGradient(
                    colors: [color, color.withValues(alpha: 0.8)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
          ),
        ),
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            color: color.withValues(alpha: 0.08),
            child: Column(
              children: [
                widget.logo ??
                    BrandLogo.small(
                      widget.brand,
                      icon: widget.icon,
                      color: color,
                      size: 40,
                    ),
                const SizedBox(height: 12),
                Text(
                  '${_shown.length} transaction${_shown.length == 1 ? '' : 's'} • ${widget.periodLabel}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 15,
                    color: cs.onSurface.withValues(alpha: 0.7),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    formatMoney(total, widget.currency),
                    style: TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.bold,
                      color: color,
                    ),
                  ),
                ),
                if (mixed) ...[
                  const SizedBox(height: 4),
                  Text(
                    widget.spentOnly
                        ? 'Paid'
                        : 'Income ${formatMoney(income, widget.currency, decimals: 0)}'
                              ' • Expense ${formatMoney(expense, widget.currency, decimals: 0)}',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: faded),
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: _shown.isEmpty
                ? const Center(
                    child: EmptyState(
                      icon: Icons.receipt_long_outlined,
                      title: 'No transactions',
                    ),
                  )
                : ListView.builder(
                    padding: EdgeInsets.fromLTRB(
                      16,
                      16,
                      16,
                      16 + MediaQuery.paddingOf(context).bottom,
                    ),
                    itemCount: _shown.length,
                    itemBuilder: (context, i) => _tile(_shown[i], faded),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _tile(Transaction t, Color faded) {
    // A category can be deleted or renamed after it was used.
    final category =
        widget.categories.where((c) => c.name == t.category).firstOrNull ??
        Category(id: '0', name: t.category, icon: 'Category', color: '#607D8B');
    final (sign, color) = switch (t.type) {
      'income' => ('+', AppColors.income(context)),
      'expense' => ('-', AppColors.expense(context)),
      _ => ('', Theme.of(context).colorScheme.onSurface),
    };
    final notes = t.notes ?? '';
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: category.colorData.withValues(alpha: 0.2)),
      ),
      child: ListTile(
        onTap: () => _open(t),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        leading: TransactionLogo(t, category: category, size: 42),
        title: Text(
          t.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 4),
            Text(
              DateFormat('dd MMM yyyy, hh:mm a').format(t.date),
              style: TextStyle(fontSize: 12, color: faded),
            ),
            if (notes.isNotEmpty)
              Text(
                notes,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: faded,
                  fontStyle: FontStyle.italic,
                ),
              ),
          ],
        ),
        trailing: Text(
          '$sign${formatMoney(t.amount, widget.currency)}',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 14,
            color: color,
          ),
        ),
      ),
    );
  }
}
