import 'package:flutter/material.dart';

import '../../data/data_manager.dart';
import '../../models/models.dart';
import '../../theme/app_colors.dart';
import '../../utils/money_format.dart';
import '../../utils/recently_deleted.dart';
import '../accounts/account_details.dart';
import '../cards/card_details.dart';
import '../investments/investment_groups.dart' show InvestmentMeta;
import '../investments/investments_screen.dart';
import '../loans/loan_details.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/soft_panel.dart';

class NetWorthScreen extends StatefulWidget {
  final List<Account> accounts;
  final List<Investment> investments;
  final List<Loan> loans;
  final List<CreditCard> creditCards;
  final String currency;

  /// Called after a page opened from here closes, as it may have saved.
  final VoidCallback? onChanged;

  const NetWorthScreen({
    super.key,
    required this.accounts,
    required this.investments,
    required this.loans,
    required this.creditCards,
    required this.currency,
    this.onChanged,
  });

  @override
  State<NetWorthScreen> createState() => _NetWorthScreenState();
}

class _NetWorthScreenState extends State<NetWorthScreen>
    with ReloadsRestored {
  @override
  void reloadRestored() => _reload();

  // Kept here rather than read from the widget: this is a pushed route, so
  // the lists it was opened with never refresh on their own.
  late List<Account> accounts = widget.accounts;
  late List<Loan> loans = widget.loans;
  late List<CreditCard> creditCards = widget.creditCards;

  late List<Investment> investments = widget.investments;
  String get currency => widget.currency;

  /// The sections folded open, by title.
  final Set<String> _unfolded = {};

  Future<void> _open(Widget page) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => page),
    );
    await _reload();
  }

  Future<void> _reload() async {
    widget.onChanged?.call();
    final (
      latestAccounts,
      latestLoans,
      latestCards,
      latestInvestments,
    ) = await (
      DataManager.getAccounts(),
      DataManager.getLoans(),
      DataManager.getCreditCards(),
      DataManager.getInvestments(),
    ).wait;
    if (!mounted) return;
    setState(() {
      accounts = latestAccounts;
      loans = latestLoans;
      creditCards = latestCards;
      investments = latestInvestments;
    });
  }

  @override
  Widget build(BuildContext context) {
    // ── Calculations ─────────────────────────────────────────────────────────
    final accountBalance = accounts.fold(0.0, (s, a) => s + a.balance);
    final investmentValue = investments.fold(0.0, (s, i) => s + i.currentValue);
    final investmentInvested = investments.fold(
      0.0,
      (s, i) => s + i.investedAmount,
    );
    final totalAssets = accountBalance + investmentValue;

    final activeLoans = loans.where((l) => l.status == 'active').toList();
    final totalLoanRemaining = activeLoans.fold(
      0.0,
      (s, l) => s + l.remainingAmount,
    );
    final activeCards = creditCards.where((c) => c.isActive).toList();
    final totalCardOutstanding = activeCards.fold(
      0.0,
      (s, c) => s + c.outstandingAmount,
    );
    final totalCardLimit = activeCards.fold(0.0, (s, c) => s + c.creditLimit);
    final totalLiabilities = totalLoanRemaining + totalCardOutstanding;

    final netWorth = totalAssets - totalLiabilities;

    final everything = totalAssets + totalLiabilities;
    // Overdrawn accounts can leave less than nothing.
    final owned = everything > 0
        ? (totalAssets / everything).clamp(0.0, 1.0)
        : 1.0;
    String money(double v) => formatMoney(v, currency, compact: true);

    // Investments grouped by type
    final invByType = <String, List<Investment>>{};
    for (final inv in investments) {
      invByType.putIfAbsent(inv.type, () => []).add(inv);
    }

    return Scaffold(
      appBar: AppBar(
        title: const LogoTitle(
          'Assets & Liabilities',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        centerTitle: false,
        iconTheme: const IconThemeData(color: Colors.white),
        elevation: 0,
        flexibleSpace: Container(
          decoration: BoxDecoration(gradient: HeaderColors.gradientOf(context)),
        ),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          32 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          GlassCard(
            label: 'Net worth',
            amount: money(netWorth),
            stats: [
              ('You own', money(totalAssets), AppColors.incomeDark),
              ('You owe', money(totalLiabilities), AppColors.expenseDark),
            ],
            parts: [
              if (everything > 0) ...[
                (label: 'Assets', share: owned, color: GlassCard.aqua),
                (
                  label: 'Liabilities',
                  share: 1 - owned,
                  color: GlassCard.orange,
                ),
              ],
            ],
          ),
          const SizedBox(height: 22),

          ListTitle('Assets', amount: money(totalAssets)),
          _section(
            title: 'Bank & Cash Accounts',
            caption:
                '${accounts.length} account${accounts.length != 1 ? 's' : ''}',
            icon: Icons.account_balance_wallet,
            color: const Color(0xFF3B82F6),
            total: accountBalance,
            empty: 'No accounts added',
            rows: [
              for (final a in accounts)
                AccountRow(
                  account: a,
                  currency: currency,
                  onTap: () =>
                      _show(openAccount(context, a, currency, creditCards)),
                ),
            ],
          ),
          _section(
            title: 'Investments',
            caption:
                '${investments.length} holding${investments.length != 1 ? 's' : ''}'
                ' · invested ${money(investmentInvested)}',
            icon: Icons.show_chart,
            color: const Color(0xFF8B5CF6),
            total: investmentValue,
            gain: investmentValue - investmentInvested,
            invested: investmentInvested,
            empty: 'No investments added',
            rows: [
              for (final MapEntry(key: type, value: held) in invByType.entries)
                _investmentRow(type, held),
            ],
          ),
          const SizedBox(height: 14),

          ListTitle('Liabilities', amount: money(totalLiabilities)),
          _section(
            title: 'Active Loans',
            caption:
                '${activeLoans.length} loan${activeLoans.length != 1 ? 's' : ''}'
                ' · EMI ${money(activeLoans.fold(0.0, (s, l) => s + l.emiAmount))}',
            icon: Icons.request_quote,
            color: const Color(0xFFE76624),
            total: totalLoanRemaining,
            empty: 'No active loans',
            rows: [
              for (final l in activeLoans)
                LoanRow(
                  loan: l,
                  currency: currency,
                  onTap: () => _show(openLoan(context, l, currency)),
                ),
            ],
          ),
          _section(
            title: 'Credit Cards',
            caption:
                '${activeCards.length} card${activeCards.length != 1 ? 's' : ''}'
                ' · limit ${money(totalCardLimit)}',
            icon: Icons.credit_card,
            color: const Color(0xFFDB3F7F),
            total: totalCardOutstanding,
            empty: 'No active credit cards',
            rows: [
              for (final c in activeCards)
                CreditCardRow(
                  card: c,
                  currency: currency,
                  onTap: () => _show(openCreditCard(context, c, currency)),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// Reloads once a page opened from here may have changed something.
  Future<void> _show(Future<bool> opened) async {
    if (await opened) await _reload();
  }

  Widget _section({
    required String title,
    required String caption,
    required IconData icon,
    required Color color,
    required double total,
    double? gain,
    double invested = 0,
    required String empty,
    required List<Widget> rows,
  }) => FoldingPanel(
    logo: BrandLogo(null, icon: icon, color: color, size: 42),
    title: title,
    caption: caption,
    amount: AmountAndNote(
      formatMoney(total, currency, compact: true),
      note: gain == null || invested <= 0 ? null : _pct(gain / invested),
      noteColor: gain == null ? null : _tint(gain),
    ),
    open: _unfolded.contains(title),
    onToggle: () =>
        setState(() => _unfolded.remove(title) || _unfolded.add(title)),
    rows: () => rows.isEmpty
        ? [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Text(empty, style: fadedText(context, size: 13)),
            ),
          ]
        : rows,
  );

  Color _tint(double gain) =>
      gain >= 0 ? AppColors.income(context) : AppColors.expense(context);

  static String _pct(double share) =>
      '${share >= 0 ? '+' : ''}${(share * 100).toStringAsFixed(1)}%';

  Widget _investmentRow(String type, List<Investment> held) {
    final meta = InvestmentMeta.of(type);
    final value = held.fold(0.0, (s, i) => s + i.currentValue);
    final invested = held.fold(0.0, (s, i) => s + i.investedAmount);
    final gain = value - invested;
    return SoftRow(
      logo: BrandLogo(null, icon: meta.icon, color: meta.color, size: 42),
      title: Investment.typeLabel(type),
      caption:
          '${held.length} holding${held.length != 1 ? 's' : ''}'
          ' · invested ${formatMoney(invested, currency, compact: true)}',
      amount: AmountAndNote(
        formatMoney(value, currency, compact: true),
        note:
            '${gain >= 0 ? '+' : ''}${formatMoney(gain, currency, compact: true)}',
        noteColor: _tint(gain),
      ),
      onTap: () => _open(
        InvestmentsScreen(currency: currency, type: type, investments: held),
      ),
    );
  }
}
