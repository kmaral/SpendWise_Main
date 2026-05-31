import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../models/models.dart';

class NetWorthScreen extends StatelessWidget {
  final List<Account> accounts;
  final List<Investment> investments;
  final List<Loan> loans;
  final List<CreditCard> creditCards;
  final String currency;

  const NetWorthScreen({
    super.key,
    required this.accounts,
    required this.investments,
    required this.loans,
    required this.creditCards,
    required this.currency,
  });

  @override
  Widget build(BuildContext context) {
    // ── Calculations ─────────────────────────────────────────────────────────
    final accountBalance =
        accounts.fold(0.0, (s, a) => s + a.balance);
    final investmentValue =
        investments.fold(0.0, (s, i) => s + i.currentValue);
    final investmentInvested =
        investments.fold(0.0, (s, i) => s + i.investedAmount);
    final totalAssets = accountBalance + investmentValue;

    final activeLoans = loans.where((l) => l.status == 'active').toList();
    final totalLoanRemaining =
        activeLoans.fold(0.0, (s, l) => s + l.remainingAmount);
    final activeCards = creditCards.where((c) => c.isActive).toList();
    final totalCardOutstanding =
        activeCards.fold(0.0, (s, c) => s + c.outstandingAmount);
    final totalCardLimit =
        activeCards.fold(0.0, (s, c) => s + c.creditLimit);
    final totalLiabilities = totalLoanRemaining + totalCardOutstanding;

    final netWorth = totalAssets - totalLiabilities;
    final netWorthColor =
        netWorth >= 0 ? const Color(0xFF10B981) : const Color(0xFFEF4444);

    // Asset ratio for progress indicator (clamp to [0,1])
    final assetRatio = (totalAssets + totalLiabilities) > 0
        ? (totalAssets / (totalAssets + totalLiabilities)).clamp(0.0, 1.0)
        : 1.0;

    // Investments grouped by type
    final invByType = <String, List<Investment>>{};
    for (final inv in investments) {
      invByType.putIfAbsent(inv.type, () => []).add(inv);
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Assets & Liabilities',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        centerTitle: false,
        iconTheme: const IconThemeData(color: Colors.white),
        elevation: 0,
        flexibleSpace: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                Theme.of(context).colorScheme.primary,
                Theme.of(context).colorScheme.secondary,
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
        ),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
            16, 16, 16, 32 + MediaQuery.paddingOf(context).bottom),
        children: [
          // ── Net Worth summary ───────────────────────────────────────────────
          _NetWorthCard(
            netWorth: netWorth,
            totalAssets: totalAssets,
            totalLiabilities: totalLiabilities,
            assetRatio: assetRatio,
            currency: currency,
          ),
          const SizedBox(height: 20),

          // ── ASSETS ──────────────────────────────────────────────────────────
          _sectionHeader(context, 'Assets', totalAssets, currency,
              const Color(0xFF10B981), Icons.trending_up),
          const SizedBox(height: 10),

          // Bank & Cash Accounts
          _ExpandableCard(
            title: 'Bank & Cash Accounts',
            subtitle: '${accounts.length} account${accounts.length != 1 ? 's' : ''}',
            icon: Icons.account_balance_wallet,
            color: const Color(0xFF3B82F6),
            total: accountBalance,
            currency: currency,
            children: accounts.map((a) => _AccountTile(
                  account: a,
                  currency: currency,
                )).toList(),
          ),
          const SizedBox(height: 10),

          // Investments
          _ExpandableCard(
            title: 'Investments',
            subtitle: '${investments.length} holding${investments.length != 1 ? 's' : ''}',
            icon: Icons.show_chart,
            color: const Color(0xFF8B5CF6),
            total: investmentValue,
            currency: currency,
            extraInfo: investmentInvested > 0
                ? _gainBadge(
                    investmentValue - investmentInvested,
                    (investmentValue - investmentInvested) /
                        investmentInvested *
                        100,
                    currency)
                : null,
            children: investments.isEmpty
                ? [_emptyTile('No investments added')]
                : invByType.entries.map((e) {
                    final typeTotal =
                        e.value.fold(0.0, (s, i) => s + i.currentValue);
                    return _InvestmentTypeTile(
                      type: e.key,
                      investments: e.value,
                      typeTotal: typeTotal,
                      currency: currency,
                    );
                  }).toList(),
          ),
          const SizedBox(height: 24),

          // ── LIABILITIES ─────────────────────────────────────────────────────
          _sectionHeader(context, 'Liabilities', totalLiabilities, currency,
              const Color(0xFFEF4444), Icons.trending_down),
          const SizedBox(height: 10),

          // Loans
          _ExpandableCard(
            title: 'Active Loans',
            subtitle: '${activeLoans.length} loan${activeLoans.length != 1 ? 's' : ''}',
            icon: Icons.request_quote,
            color: const Color(0xFFF59E0B),
            total: totalLoanRemaining,
            currency: currency,
            children: activeLoans.isEmpty
                ? [_emptyTile('No active loans')]
                : activeLoans
                    .map((l) => _LoanTile(loan: l, currency: currency))
                    .toList(),
          ),
          const SizedBox(height: 10),

          // Credit Cards
          _ExpandableCard(
            title: 'Credit Cards',
            subtitle: '${activeCards.length} card${activeCards.length != 1 ? 's' : ''}',
            icon: Icons.credit_card,
            color: const Color(0xFF9C27B0),
            total: totalCardOutstanding,
            currency: currency,
            extraInfo: totalCardLimit > 0
                ? Text(
                    'Limit: $currency${_fmt(totalCardLimit)}',
                    style: TextStyle(
                        fontSize: 11, color: Colors.grey[500]),
                  )
                : null,
            children: activeCards.isEmpty
                ? [_emptyTile('No active credit cards')]
                : activeCards
                    .map((c) =>
                        _CreditCardTile(card: c, currency: currency))
                    .toList(),
          ),
          const SizedBox(height: 24),

          // ── Bottom net worth recap ───────────────────────────────────────────
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: netWorthColor.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                  color: netWorthColor.withValues(alpha: 0.3), width: 1.5),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Net Worth',
                          style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color: netWorthColor)),
                      const SizedBox(height: 2),
                      Text(
                        '$currency${_fmt(totalAssets)} − $currency${_fmt(totalLiabilities)}',
                        style: TextStyle(
                            fontSize: 12, color: Colors.grey[500]),
                      ),
                    ],
                  ),
                ),
                Text(
                  '${netWorth >= 0 ? '+' : ''}$currency${_fmt(netWorth)}',
                  style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: netWorthColor),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(BuildContext context, String title, double total,
      String currency, Color color, IconData icon) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(8)),
          child: Icon(icon, color: color, size: 18),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(title,
              style: TextStyle(
                  fontWeight: FontWeight.bold, fontSize: 16, color: color)),
        ),
        Container(
          padding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10)),
          child: Text(
            '$currency${_fmt(total)}',
            style: TextStyle(
                fontWeight: FontWeight.bold, fontSize: 14, color: color),
          ),
        ),
      ],
    );
  }

  Widget _gainBadge(double gain, double pct, String currency) {
    final color =
        gain >= 0 ? const Color(0xFF10B981) : const Color(0xFFEF4444);
    return Text(
      '${gain >= 0 ? '+' : ''}$currency${_fmt(gain)} (${pct.toStringAsFixed(1)}%)',
      style: TextStyle(
          fontSize: 11, color: color, fontWeight: FontWeight.w600),
    );
  }

  ListTile _emptyTile(String msg) => ListTile(
        dense: true,
        title: Text(msg,
            style: TextStyle(fontSize: 13, color: Colors.grey[500])),
      );

  static String _fmt(double v) {
    if (v.abs() >= 10000000) {
      return '${(v / 10000000).toStringAsFixed(2)}Cr';
    } else if (v.abs() >= 100000) {
      return '${(v / 100000).toStringAsFixed(2)}L';
    } else if (v.abs() >= 1000) {
      return NumberFormat('#,##0').format(v.truncate());
    }
    return v.toStringAsFixed(0);
  }
}

// ── Net Worth summary card ────────────────────────────────────────────────────

class _NetWorthCard extends StatelessWidget {
  final double netWorth;
  final double totalAssets;
  final double totalLiabilities;
  final double assetRatio;
  final String currency;

  const _NetWorthCard({
    required this.netWorth,
    required this.totalAssets,
    required this.totalLiabilities,
    required this.assetRatio,
    required this.currency,
  });

  @override
  Widget build(BuildContext context) {
    final netColor =
        netWorth >= 0 ? const Color(0xFF10B981) : const Color(0xFFEF4444);
    final cs = Theme.of(context).colorScheme;
    return Card(
      elevation: 4,
      shadowColor: cs.primary.withValues(alpha: 0.3),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [cs.primary, cs.secondary],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(20),
        ),
        padding: const EdgeInsets.all(22),
        child: Column(
          children: [
            Text(
              'Net Worth',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 14,
                color: Colors.white.withValues(alpha: 0.85),
                letterSpacing: 0.5,
              ),
            ),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '${netWorth >= 0 ? '+' : ''}$currency${NetWorthScreen._fmt(netWorth)}',
                style: TextStyle(
                  fontSize: 36,
                  fontWeight: FontWeight.bold,
                  color: netWorth == 0 ? Colors.white : netColor,
                ),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                    child: _chip('Assets', totalAssets,
                        const Color(0xFF34D399), currency)),
                const SizedBox(width: 10),
                Expanded(
                    child: _chip('Liabilities', totalLiabilities,
                        const Color(0xFFF87171), currency)),
              ],
            ),
            const SizedBox(height: 16),
            // Asset vs Liability ratio bar
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Assets',
                        style: TextStyle(
                            fontSize: 11,
                            color: Colors.white.withValues(alpha: 0.7))),
                    Text('Liabilities',
                        style: TextStyle(
                            fontSize: 11,
                            color: Colors.white.withValues(alpha: 0.7))),
                  ],
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Stack(
                    children: [
                      Container(
                          height: 8,
                          color: Colors.white.withValues(alpha: 0.2)),
                      FractionallySizedBox(
                        widthFactor: assetRatio,
                        child: Container(
                          height: 8,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.75),
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${(assetRatio * 100).toStringAsFixed(1)}% assets',
                  style: TextStyle(
                      fontSize: 10,
                      color: Colors.white.withValues(alpha: 0.7)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip(String label, double amount, Color color, String currency) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            color: Colors.white.withValues(alpha: 0.25), width: 1.5),
      ),
      child: Column(
        children: [
          Text(
            label,
            style: TextStyle(
                fontSize: 11,
                color: Colors.white.withValues(alpha: 0.8),
                fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '$currency${NetWorthScreen._fmt(amount)}',
              style: TextStyle(
                  fontSize: 16, fontWeight: FontWeight.bold, color: color),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Expandable category card ──────────────────────────────────────────────────

class _ExpandableCard extends StatefulWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final double total;
  final String currency;
  final List<Widget> children;
  final Widget? extraInfo;

  const _ExpandableCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.total,
    required this.currency,
    required this.children,
    this.extraInfo,
  });

  @override
  State<_ExpandableCard> createState() => _ExpandableCardState();
}

class _ExpandableCardState extends State<_ExpandableCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
            color: widget.color.withValues(alpha: 0.25), width: 1.5),
      ),
      child: Column(
        children: [
          // Header
          InkWell(
            borderRadius: _expanded
                ? const BorderRadius.vertical(top: Radius.circular(16))
                : BorderRadius.circular(16),
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                        color: widget.color.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10)),
                    child:
                        Icon(widget.icon, color: widget.color, size: 18),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.title,
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 14)),
                        Text(widget.subtitle,
                            style: TextStyle(
                                fontSize: 11, color: Colors.grey[500])),
                        if (widget.extraInfo != null) widget.extraInfo!,
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '${widget.currency}${NetWorthScreen._fmt(widget.total)}',
                        style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: widget.color),
                      ),
                      Icon(
                        _expanded
                            ? Icons.keyboard_arrow_up
                            : Icons.keyboard_arrow_down,
                        size: 18,
                        color: Colors.grey[500],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          // Expandable content
          if (_expanded) ...[
            Divider(
                height: 1,
                color: widget.color.withValues(alpha: 0.2)),
            ...widget.children,
          ],
        ],
      ),
    );
  }
}

// ── Individual tiles ──────────────────────────────────────────────────────────

class _AccountTile extends StatelessWidget {
  final Account account;
  final String currency;
  const _AccountTile({required this.account, required this.currency});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
                color: account.color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8)),
            child: Icon(account.icon, color: account.color, size: 16),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(account.name,
                    style: const TextStyle(
                        fontWeight: FontWeight.w600, fontSize: 13)),
                Text(account.type.replaceAll('_', ' ').toUpperCase(),
                    style: TextStyle(fontSize: 10, color: Colors.grey[500])),
              ],
            ),
          ),
          Text(
            '$currency${NetWorthScreen._fmt(account.balance)}',
            style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 14,
                color: account.balance >= 0
                    ? const Color(0xFF10B981)
                    : const Color(0xFFEF4444)),
          ),
        ],
      ),
    );
  }
}

class _InvestmentTypeTile extends StatelessWidget {
  final String type;
  final List<Investment> investments;
  final double typeTotal;
  final String currency;

  const _InvestmentTypeTile({
    required this.type,
    required this.investments,
    required this.typeTotal,
    required this.currency,
  });

  @override
  Widget build(BuildContext context) {
    final typeInvested =
        investments.fold(0.0, (s, i) => s + i.investedAmount);
    final gain = typeTotal - typeInvested;
    final gainColor =
        gain >= 0 ? const Color(0xFF10B981) : const Color(0xFFEF4444);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(Investment.typeLabel(type),
                    style: const TextStyle(
                        fontWeight: FontWeight.w600, fontSize: 13)),
                Text(
                    '${investments.length} holding${investments.length != 1 ? 's' : ''}'
                    ' · invested $currency${NetWorthScreen._fmt(typeInvested)}',
                    style: TextStyle(fontSize: 11, color: Colors.grey[500])),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('$currency${NetWorthScreen._fmt(typeTotal)}',
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 14)),
              Text(
                '${gain >= 0 ? '+' : ''}$currency${NetWorthScreen._fmt(gain)}',
                style: TextStyle(
                    fontSize: 11,
                    color: gainColor,
                    fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LoanTile extends StatelessWidget {
  final Loan loan;
  final String currency;
  const _LoanTile({required this.loan, required this.currency});

  @override
  Widget build(BuildContext context) {
    final paidPct = loan.principalAmount > 0
        ? (loan.totalPaid / loan.principalAmount).clamp(0.0, 1.0)
        : 0.0;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(loan.name,
                        style: const TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 13)),
                    if (loan.lender != null)
                      Text(loan.lender!,
                          style: TextStyle(
                              fontSize: 11, color: Colors.grey[500])),
                    Text(
                        'EMI: $currency${NetWorthScreen._fmt(loan.emiAmount)}'
                        ' · ${loan.paymentsRemaining} payments left',
                        style: TextStyle(
                            fontSize: 11, color: Colors.grey[500])),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '$currency${NetWorthScreen._fmt(loan.remainingAmount)}',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: Color(0xFFEF4444)),
                  ),
                  Text(
                    'of $currency${NetWorthScreen._fmt(loan.principalAmount)}',
                    style:
                        TextStyle(fontSize: 10, color: Colors.grey[500]),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: paidPct,
              backgroundColor:
                  const Color(0xFFEF4444).withValues(alpha: 0.2),
              valueColor: const AlwaysStoppedAnimation<Color>(
                  Color(0xFF10B981)),
              minHeight: 4,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '${(paidPct * 100).toStringAsFixed(0)}% paid',
            style: TextStyle(fontSize: 10, color: Colors.grey[500]),
          ),
        ],
      ),
    );
  }
}

class _CreditCardTile extends StatelessWidget {
  final CreditCard card;
  final String currency;
  const _CreditCardTile({required this.card, required this.currency});

  @override
  Widget build(BuildContext context) {
    final utilPct =
        (card.utilizationPercent / 100).clamp(0.0, 1.0);
    final utilColor = utilPct > 0.9
        ? const Color(0xFFEF4444)
        : utilPct > 0.7
            ? const Color(0xFFF59E0B)
            : const Color(0xFF10B981);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(card.name,
                        style: const TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 13)),
                    if (card.bank != null)
                      Text(card.bank!,
                          style: TextStyle(
                              fontSize: 11, color: Colors.grey[500])),
                    Text(
                        'Limit: $currency${NetWorthScreen._fmt(card.creditLimit)}'
                        ' · Due: ${DateFormat('dd MMM').format(card.dueDate)}',
                        style: TextStyle(
                            fontSize: 11, color: Colors.grey[500])),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '$currency${NetWorthScreen._fmt(card.outstandingAmount)}',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: Color(0xFF9C27B0)),
                  ),
                  Text(
                    '${card.utilizationPercent.toStringAsFixed(0)}% used',
                    style: TextStyle(fontSize: 10, color: utilColor),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: utilPct,
              backgroundColor: Colors.grey.withValues(alpha: 0.15),
              valueColor: AlwaysStoppedAnimation<Color>(utilColor),
              minHeight: 4,
            ),
          ),
        ],
      ),
    );
  }
}
