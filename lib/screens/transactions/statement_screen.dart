import 'package:flutter/material.dart';

import '../../data/data_manager.dart';
import '../../models/models.dart';
import '../../theme/app_colors.dart';
import '../../utils/balance_edits.dart';
import '../../utils/money_format.dart';
import '../../utils/period.dart';
import '../../utils/recently_deleted.dart';
import '../../utils/statement.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/period_navigator.dart';
import '../../widgets/soft_panel.dart';
import 'transaction_days.dart';
import 'transaction_details.dart';

/// Everything that went in and out of one account or card, with the balance
/// after each.
class StatementScreen extends StatefulWidget {
  /// As in [Transaction.accountId].
  final String accountId;
  final String currency;

  const StatementScreen({
    super.key,
    required this.accountId,
    required this.currency,
  });

  @override
  State<StatementScreen> createState() => _StatementScreenState();
}

class _StatementScreenState extends State<StatementScreen>
    with ReloadsRestored {
  Period _period = Period.current(PeriodUnit.month);
  List<Transaction> _transactions = [];
  List<Category> _categories = [];
  List<BalanceEdit> _edits = [];
  MoneySources? _sources;

  bool get _isCard => widget.accountId.startsWith('card_');

  @override
  void initState() {
    super.initState();
    reloadRestored();
  }

  @override
  Future<void> reloadRestored() async {
    final (
      transactions,
      categories,
      accounts,
      cards,
      loans,
      methods,
      edits,
    ) = await (
      DataManager.getTransactions(),
      DataManager.getCategories(),
      DataManager.getAccounts(),
      DataManager.getCreditCards(),
      DataManager.getLoans(),
      DataManager.getPaymentMethods(),
      BalanceEdits.of(widget.accountId),
    ).wait;
    if (!mounted) return;
    setState(() {
      _transactions = transactions;
      _categories = categories;
      _edits = edits;
      _sources = MoneySources(
        accounts: accounts,
        cards: cards,
        loans: loans,
        methods: methods,
      );
    });
  }

  double? _balanceNow(MoneySources sources) => _isCard
      ? sources.cards
            .where((c) => 'card_${c.id}' == widget.accountId)
            .firstOrNull
            ?.outstandingAmount
      : sources.accounts
            .where((a) => a.id == widget.accountId)
            .firstOrNull
            ?.balance;

  @override
  Widget build(BuildContext context) {
    final sources = _sources;
    final balance = sources == null ? null : _balanceNow(sources);
    return Scaffold(
      appBar: AppBar(
        title: LogoTitle(
          balance == null
              ? 'Transactions'
              : sources!.of(widget.accountId)!.name,
        ),
        flexibleSpace: Container(
          decoration: BoxDecoration(gradient: HeaderColors.gradientOf(context)),
        ),
      ),
      body: sources == null
          ? const Center(child: CircularProgressIndicator())
          : balance == null
          ? const Center(
              child: EmptyState(
                icon: Icons.cloud_off,
                title: "Couldn't be loaded",
                subtitle: 'Check the connection and open it again',
              ),
            )
          : _statement(context, sources, balance),
    );
  }

  Widget _statement(
    BuildContext context,
    MoneySources sources,
    double balance,
  ) {
    final s = Statement.of(
      widget.accountId,
      balance: balance,
      transactions: _transactions,
      edits: _edits,
      period: _period,
    );
    final days = <List<StatementLine>>[];
    for (final line in s.lines) {
      // Between several months chosen apart, others count but aren't shown.
      if (!_period.contains(line.at)) continue;
      if (days.isEmpty || !DateUtils.isSameDay(days.last.first.at, line.at)) {
        days.add([]);
      }
      days.last.add(line);
    }
    final count = days.fold(0, (sum, d) => sum + d.length);
    return Column(
      children: [
        PeriodNavigator(
          selected: _period,
          onChanged: (p) => setState(() => _period = p),
        ),
        Expanded(
          child: ListView.builder(
            padding: EdgeInsets.fromLTRB(
              16,
              4,
              16,
              16 + MediaQuery.paddingOf(context).bottom,
            ),
            itemCount: days.isEmpty ? 2 : days.length + 1,
            itemBuilder: (context, i) => i == 0
                ? _summary(s, count)
                : days.isEmpty
                ? EmptyState(
                    icon: Icons.receipt_long_outlined,
                    title: 'No transactions ${_period.inWords}',
                  )
                : _day(days[i - 1], sources),
          ),
        ),
      ],
    );
  }

  Widget _summary(Statement s, int count) {
    String money(double v) => formatMoney(v, widget.currency);
    final running = _period.isCurrent;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: GlassCard(
        label: _isCard
            ? running
                  ? 'Owed now'
                  : 'Owed at the end'
            : running
            ? 'Balance now'
            : 'Balance at the end',
        count: '$count transaction${count == 1 ? '' : 's'}',
        amount: money(s.closing),
        stats: [
          ('At the start', money(s.opening), null),
          if (_isCard) ...[
            ('Spent', money(s.up), AppColors.expenseDark),
            ('Paid', money(s.down), AppColors.incomeDark),
          ] else ...[
            ('In', money(s.up), AppColors.incomeDark),
            ('Out', money(s.down), AppColors.expenseDark),
          ],
        ],
        note: Text(
          _isCard
              ? 'Below each amount: what is owed after it'
              : 'Below each amount: the balance after it',
          style: GlassCard.faded,
        ),
      ),
    );
  }

  Widget _day(List<StatementLine> lines, MoneySources sources) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      DayTitle(lines.first.at),
      SoftPanel(
        margin: const EdgeInsets.only(bottom: 18),
        child: Column(children: [for (final l in lines) _line(l, sources)]),
      ),
    ],
  );

  Widget _line(StatementLine line, MoneySources sources) {
    // Money coming in is good, for a card just the same as for an account.
    final good = _isCard ? line.change < 0 : line.change > 0;
    final amount = AmountAndNote(
      '${good ? '+' : '-'}${formatMoney(line.change.abs(), widget.currency)}',
      amountColor: good ? AppColors.income(context) : null,
      note: formatMoney(line.balance, widget.currency),
    );
    final t = line.transaction;
    if (t == null) {
      return SoftRow(
        logo: BrandLogo(
          null,
          icon: Icons.edit_outlined,
          color: Theme.of(context).colorScheme.primary,
          size: 40,
        ),
        title: 'Balance changed by you',
        amount: amount,
      );
    }
    final category = categoryOf(t, _categories);
    return TransactionRow(
      transaction: t,
      category: category,
      sources: sources,
      currency: widget.currency,
      amount: amount,
      on: widget.accountId,
      onTap: () async {
        final changed = await openTransaction(
          context,
          t,
          category: category,
          categories: _categories,
          sources: sources,
          currency: widget.currency,
        );
        // Tells the pages below as well.
        if (changed) DataManager.changes.value++;
      },
    );
  }
}
