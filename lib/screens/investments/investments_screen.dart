import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../data/data_manager.dart';
import '../../models/investment.dart';
import '../../theme/app_colors.dart';
import '../../utils/excel_helper.dart';
import '../../widgets/empty_state.dart';
import '../../utils/money_format.dart';

// ── Type metadata ─────────────────────────────────────────────────────────────

class _TypeMeta {
  final String label;
  final IconData icon;
  final Color color;
  const _TypeMeta(this.label, this.icon, this.color);
}

const _typeMeta = <String, _TypeMeta>{
  'mutual_fund': _TypeMeta('Mutual Fund',       Icons.auto_graph,       Color(0xFF8B5CF6)),
  'sip':         _TypeMeta('SIP',               Icons.repeat,           Color(0xFF3B82F6)),
  'stocks':      _TypeMeta('Stocks',            Icons.show_chart,       Color(0xFF16A34A)),
  'gold':        _TypeMeta('Gold',              Icons.workspace_premium, Color(0xFFD97706)),
  'silver':      _TypeMeta('Silver',            Icons.circle_outlined,  Color(0xFF6B7280)),
  'fd':          _TypeMeta('Fixed Deposit',     Icons.lock_clock,       Color(0xFFF59E0B)),
  'rd':          _TypeMeta('Recurring Deposit', Icons.savings,          Color(0xFF14B8A6)),
  'ppf':         _TypeMeta('PPF',               Icons.account_balance,  Color(0xFF6366F1)),
  'nps':         _TypeMeta('NPS',               Icons.elderly,          Color(0xFFEA580C)),
  'bonds':       _TypeMeta('Bonds',             Icons.receipt_long,     Color(0xFF92400E)),
  'crypto':      _TypeMeta('Crypto',            Icons.currency_bitcoin, Color(0xFFF97316)),
  'other':       _TypeMeta('Other',             Icons.folder_open,      Color(0xFF6B7280)),
};

_TypeMeta _meta(String type) =>
    _typeMeta[type] ?? const _TypeMeta('Other', Icons.folder_open, Color(0xFF6B7280));

// ── Main screen ───────────────────────────────────────────────────────────────

class InvestmentsScreen extends StatefulWidget {
  final String currency;
  final VoidCallback? onChanged;

  const InvestmentsScreen({
    super.key,
    required this.currency,
    this.onChanged,
  });

  @override
  State<InvestmentsScreen> createState() => _InvestmentsScreenState();
}

class _InvestmentsScreenState extends State<InvestmentsScreen> {
  List<Investment> _investments = [];
  StreamSubscription<List<Investment>>? _sub;

  @override
  void initState() {
    super.initState();
    _load();
    final stream = DataManager.watchInvestments();
    if (stream != null) {
      _sub = stream.listen((list) {
        if (mounted) setState(() => _investments = list);
      });
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final list = await DataManager.getInvestments();
    if (mounted) setState(() => _investments = list);
  }

  Future<void> _delete(Investment inv) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete Investment'),
        content: Text('Delete "${inv.name}"?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: AppColors.expense(context)),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    await DataManager.deleteInvestment(inv.id);
    await _load();
    widget.onChanged?.call();
  }

  Future<void> _exportExcel() async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    final filePath = await ExcelHelper.exportInvestments(
        _investments, widget.currency);
    if (!mounted) return;
    Navigator.pop(context);

    if (filePath == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to export investments')),
      );
      return;
    }

    final open = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Export Successful'),
        content: Text(
          'Exported ${_investments.length} investment${_investments.length == 1 ? '' : 's'}.\n\n$filePath',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Close'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.open_in_new),
            label: const Text('Open File'),
          ),
        ],
      ),
    );
    if (open == true) await ExcelHelper.openExcelFile(filePath);
  }

  void _openForm([Investment? existing, Investment? prefill]) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _InvestmentFormScreen(
          currency: widget.currency,
          existing: existing,
          prefill: prefill,
        ),
      ),
    );
    await _load();
    widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final totalInvested =
        _investments.fold(0.0, (s, i) => s + i.investedAmount);
    final totalCurrent =
        _investments.fold(0.0, (s, i) => s + i.currentValue);
    final totalGain = totalCurrent - totalInvested;
    final gainPct =
        totalInvested > 0 ? (totalGain / totalInvested * 100) : 0.0;

    // Group by type
    final grouped = <String, List<Investment>>{};
    for (final inv in _investments) {
      grouped.putIfAbsent(inv.type, () => []).add(inv);
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Investments'),
        centerTitle: false,
        elevation: 0,
        flexibleSpace: Container(
          decoration: BoxDecoration(
            gradient: HeaderColors.gradientOf(context),
          ),
        ),
        actions: [
          if (_investments.isNotEmpty)
            IconButton(
              tooltip: 'Export to Excel',
              icon: const Icon(Icons.download),
              onPressed: _exportExcel,
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(),
        icon: const Icon(Icons.add),
        label: const Text('Add'),
      ),
      body: _investments.isEmpty
          ? _emptyState()
          : CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                    child: _SummaryCard(
                      totalInvested: totalInvested,
                      totalCurrent: totalCurrent,
                      totalGain: totalGain,
                      gainPct: gainPct,
                      count: _investments.length,
                      currency: widget.currency,
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final type =
                            grouped.keys.elementAt(index);
                        final list = grouped[type]!;
                        return _TypeSection(
                          type: type,
                          investments: list,
                          currency: widget.currency,
                          onEdit: _openForm,
                          onDelete: _delete,
                          onAddPurchase: (inv) => _openForm(null, inv),
                        );
                      },
                      childCount: grouped.length,
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _emptyState() {
    return Center(
      child: EmptyState(
        icon: Icons.show_chart,
        title: 'No investments yet',
        subtitle: 'Tap + to add mutual funds, SIPs, stocks, FDs and more',
        actionLabel: 'Add Investment',
        onAction: _openForm,
      ),
    );
  }
}

// ── Summary card ──────────────────────────────────────────────────────────────

class _SummaryCard extends StatelessWidget {
  final double totalInvested;
  final double totalCurrent;
  final double totalGain;
  final double gainPct;
  final int count;
  final String currency;

  const _SummaryCard({
    required this.totalInvested,
    required this.totalCurrent,
    required this.totalGain,
    required this.gainPct,
    required this.count,
    required this.currency,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final gainColor = totalGain >= 0
        ? AppColors.income(context)
        : AppColors.expense(context);
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              cs.primary.withValues(alpha: 0.15),
              cs.secondary.withValues(alpha: 0.10),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(20),
        ),
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    gradient: HeaderColors.gradientOf(context),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.show_chart,
                      color: Colors.white, size: 20),
                ),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Portfolio Overview',
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.bold)),
                    Text('$count investment${count != 1 ? 's' : ''}',
                        style: TextStyle(
                            fontSize: 12,
                            color: cs.onSurface.withValues(alpha: 0.6))),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                    child: _chip('Invested', totalInvested,
                        cs.primary, currency)),
                const SizedBox(width: 8),
                Expanded(
                    child: _chip('Current', totalCurrent,
                        cs.onSurface, currency)),
                const SizedBox(width: 8),
                Expanded(
                    child: _gainChip(
                        totalGain, gainPct, gainColor, currency)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip(String label, double amount, Color color, String currency) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3), width: 1.5),
      ),
      child: Column(
        children: [
          Text(label,
              style: TextStyle(
                  fontSize: 10,
                  color: color.withValues(alpha: 0.85),
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(formatMoney(amount, currency, decimals: 0),
                style: TextStyle(
                    fontSize: 13, fontWeight: FontWeight.bold, color: color)),
          ),
        ],
      ),
    );
  }

  Widget _gainChip(
      double gain, double pct, Color color, String currency) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3), width: 1.5),
      ),
      child: Column(
        children: [
          Text('Gain/Loss',
              style: TextStyle(
                  fontSize: 10,
                  color: color.withValues(alpha: 0.85),
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('${gain >= 0 ? '+' : ''}${formatMoney(gain, currency, decimals: 0)}',
                style: TextStyle(
                    fontSize: 13, fontWeight: FontWeight.bold, color: color)),
          ),
          Text('${pct >= 0 ? '+' : ''}${pct.toStringAsFixed(1)}%',
              style: TextStyle(fontSize: 9, color: color)),
        ],
      ),
    );
  }
}

// ── Type section ──────────────────────────────────────────────────────────────

class _TypeSection extends StatelessWidget {
  final String type;
  final List<Investment> investments;
  final String currency;
  final void Function(Investment) onEdit;
  final void Function(Investment) onDelete;
  final void Function(Investment) onAddPurchase;

  const _TypeSection({
    required this.type,
    required this.investments,
    required this.currency,
    required this.onEdit,
    required this.onDelete,
    required this.onAddPurchase,
  });

  @override
  Widget build(BuildContext context) {
    final meta = _meta(type);
    final sectionCurrent =
        investments.fold(0.0, (s, i) => s + i.currentValue);

    // Group by name so multiple lots of the same stock/fund are shown together
    final byName = <String, List<Investment>>{};
    for (final inv in investments) {
      byName.putIfAbsent(inv.name, () => []).add(inv);
    }
    // Sort each group by purchase date ascending
    for (final list in byName.values) {
      list.sort((a, b) => a.startDate.compareTo(b.startDate));
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Section header
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                    color: meta.color.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8)),
                child: Icon(meta.icon, color: meta.color, size: 16),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(meta.label,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 14)),
              ),
              Text(
                formatMoney(sectionCurrent, currency, decimals: 0),
                style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: meta.color),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ...byName.entries.map((entry) {
            final name = entry.key;
            final lots = entry.value;
            if (lots.length == 1) {
              // Single lot — show card as normal
              final inv = lots.first;
              return _InvestmentCard(
                investment: inv,
                currency: currency,
                onEdit: () => onEdit(inv),
                onDelete: () => onDelete(inv),
                onAddPurchase: () => onAddPurchase(inv),
              );
            }
            // Multiple lots — show group header + individual lot cards
            final groupInvested =
                lots.fold(0.0, (s, i) => s + i.investedAmount);
            final groupCurrent =
                lots.fold(0.0, (s, i) => s + i.currentValue);
            final groupGain = groupCurrent - groupInvested;
            final groupGainColor = groupGain >= 0
                ? AppColors.income(context)
                : AppColors.expense(context);
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Group header
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: meta.color.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                          color: meta.color.withValues(alpha: 0.2)),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                              color: meta.color.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(8)),
                          child:
                              Icon(meta.icon, color: meta.color, size: 15),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(name,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13)),
                              Text('${lots.length} lots',
                                  style: TextStyle(
                                      fontSize: 11,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurface
                                          .withValues(alpha: 0.55))),
                            ],
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              formatMoney(groupCurrent, currency, decimals: 0),
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13),
                            ),
                            Text(
                              '${groupGain >= 0 ? '+' : ''}${formatMoney(groupGain, currency, decimals: 0)}',
                              style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: groupGainColor),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 4),
                  // Individual lot cards
                  ...lots.map((inv) => Padding(
                        padding: const EdgeInsets.only(left: 12),
                        child: _InvestmentCard(
                          investment: inv,
                          currency: currency,
                          showNameAsLotDate: true,
                          onEdit: () => onEdit(inv),
                          onDelete: () => onDelete(inv),
                          onAddPurchase: () => onAddPurchase(inv),
                        ),
                      )),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}

// ── Investment card ───────────────────────────────────────────────────────────

class _InvestmentCard extends StatelessWidget {
  final Investment investment;
  final String currency;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onAddPurchase;
  /// When true (inside a multi-lot group), hide the name and show only the date as the header.
  final bool showNameAsLotDate;

  const _InvestmentCard({
    required this.investment,
    required this.currency,
    required this.onEdit,
    required this.onDelete,
    required this.onAddPurchase,
    this.showNameAsLotDate = false,
  });

  @override
  Widget build(BuildContext context) {
    final meta = _meta(investment.type);
    final cs = Theme.of(context).colorScheme;
    final gainColor = investment.isPositive
        ? AppColors.income(context)
        : AppColors.expense(context);

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
            color: meta.color.withValues(alpha: 0.25), width: 1.5),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onEdit,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                        color: meta.color.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10)),
                    child: Icon(meta.icon, color: meta.color, size: 18),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (showNameAsLotDate)
                          // In a multi-lot group, show the purchase date as the card title
                          Row(
                            children: [
                              Icon(Icons.calendar_today,
                                  size: 12,
                                  color: cs.onSurface.withValues(alpha: 0.55)),
                              const SizedBox(width: 4),
                              Text(
                                DateFormat('dd MMM yyyy')
                                    .format(investment.startDate),
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13),
                              ),
                            ],
                          )
                        else
                          Text(investment.name,
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 14),
                              overflow: TextOverflow.ellipsis),
                        if (!showNameAsLotDate && investment.fundName != null)
                          Text(investment.fundName!,
                              style: TextStyle(
                                  fontSize: 11,
                                  color: cs.onSurface.withValues(alpha: 0.55)),
                              overflow: TextOverflow.ellipsis),
                        if (!showNameAsLotDate && investment.symbol != null)
                          Text(investment.symbol!,
                              style: TextStyle(
                                  fontSize: 11,
                                  color: cs.onSurface.withValues(alpha: 0.55))),
                        if (!showNameAsLotDate)
                          // Show purchase date on single-lot cards too
                          Row(
                            children: [
                              Icon(Icons.calendar_today,
                                  size: 11,
                                  color: cs.onSurface.withValues(alpha: 0.45)),
                              const SizedBox(width: 3),
                              Text(
                                DateFormat('dd MMM yyyy')
                                    .format(investment.startDate),
                                style: TextStyle(
                                    fontSize: 11,
                                    color: cs.onSurface.withValues(alpha: 0.55)),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    onSelected: (v) {
                      if (v == 'add') onAddPurchase();
                      if (v == 'edit') onEdit();
                      if (v == 'delete') onDelete();
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                          value: 'add',
                          child: Row(children: [
                            Icon(Icons.add_circle_outline,
                                size: 18, color: cs.primary),
                            const SizedBox(width: 8),
                            Text('Add Purchase',
                                style: TextStyle(color: cs.primary)),
                          ])),
                      const PopupMenuItem(
                          value: 'edit',
                          child: Row(children: [
                            Icon(Icons.edit_outlined, size: 18),
                            SizedBox(width: 8),
                            Text('Edit'),
                          ])),
                      PopupMenuItem(
                          value: 'delete',
                          child: Row(children: [
                            Icon(Icons.delete_outline,
                                size: 18, color: AppColors.expense(context)),
                            const SizedBox(width: 8),
                            Text('Delete',
                                style: TextStyle(
                                    color: AppColors.expense(context))),
                          ])),
                    ],
                    icon: Icon(Icons.more_vert,
                        size: 20, color: cs.onSurface.withValues(alpha: 0.55)),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                      child: _amtCol(context, 'Invested',
                          investment.investedAmount, meta.color, currency)),
                  Expanded(
                      child: _amtCol(context, 'Current Value',
                          investment.currentValue, cs.onSurface, currency)),
                  Expanded(
                      child: _gainCol(context, investment.gainLoss,
                          investment.gainLossPct, gainColor, currency)),
                ],
              ),
              if (investment.type == 'sip' && investment.sipAmount != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    children: [
                      Icon(Icons.repeat,
                          size: 13, color: cs.onSurface.withValues(alpha: 0.55)),
                      const SizedBox(width: 4),
                      Text(
                        '${formatMoney(investment.sipAmount!, currency, decimals: 0)}/month'
                        '${investment.sipDate != null ? ' · ${_ordinal(investment.sipDate!)}' : ''}',
                        style: TextStyle(
                            fontSize: 11,
                            color: cs.onSurface.withValues(alpha: 0.55)),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: investment.isSipActive
                              ? AppColors.income(context).withValues(alpha: 0.1)
                              : cs.onSurface.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          investment.isSipActive ? 'Active' : 'Paused',
                          style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: investment.isSipActive
                                  ? AppColors.income(context)
                                  : cs.onSurface.withValues(alpha: 0.55)),
                        ),
                      ),
                    ],
                  ),
                ),
              if (investment.maturityDate != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: [
                      Icon(Icons.event,
                          size: 13, color: cs.onSurface.withValues(alpha: 0.55)),
                      const SizedBox(width: 4),
                      Text(
                        'Matures: ${DateFormat('dd MMM yyyy').format(investment.maturityDate!)}',
                        style: TextStyle(
                            fontSize: 11,
                            color: cs.onSurface.withValues(alpha: 0.55)),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _amtCol(
      BuildContext context, String label, double amount, Color color, String currency) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: TextStyle(
                fontSize: 10,
                color: cs.onSurface.withValues(alpha: 0.55),
                fontWeight: FontWeight.w500)),
        const SizedBox(height: 2),
        Text(formatMoney(amount, currency, decimals: 0),
            style: TextStyle(
                fontSize: 13, fontWeight: FontWeight.bold, color: color)),
      ],
    );
  }

  Widget _gainCol(
      BuildContext context, double gain, double pct, Color color, String currency) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Gain/Loss',
            style: TextStyle(
                fontSize: 10,
                color: cs.onSurface.withValues(alpha: 0.55),
                fontWeight: FontWeight.w500)),
        const SizedBox(height: 2),
        Text(
          '${gain >= 0 ? '+' : ''}${formatMoney(gain, currency, decimals: 0)}',
          style: TextStyle(
              fontSize: 13, fontWeight: FontWeight.bold, color: color),
        ),
        Text('${pct >= 0 ? '+' : ''}${pct.toStringAsFixed(1)}%',
            style: TextStyle(fontSize: 10, color: color)),
      ],
    );
  }

  String _ordinal(int n) {
    if (n >= 11 && n <= 13) return '${n}th';
    switch (n % 10) {
      case 1:
        return '${n}st';
      case 2:
        return '${n}nd';
      case 3:
        return '${n}rd';
      default:
        return '${n}th';
    }
  }
}

// ── Add / Edit form ───────────────────────────────────────────────────────────

class _InvestmentFormScreen extends StatefulWidget {
  final String currency;
  final Investment? existing;
  /// When set, pre-fills static details (name, type, symbol, fund, etc.)
  /// but leaves financial/date fields blank for a new purchase lot.
  final Investment? prefill;

  const _InvestmentFormScreen({
    required this.currency,
    this.existing,
    this.prefill,
  });

  @override
  State<_InvestmentFormScreen> createState() => _InvestmentFormScreenState();
}

class _InvestmentFormScreenState extends State<_InvestmentFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late String _type;
  late TextEditingController _name;
  late TextEditingController _invested;
  late TextEditingController _current;
  late TextEditingController _fundName;
  late TextEditingController _folio;
  late TextEditingController _units;
  late TextEditingController _nav;
  late TextEditingController _sipAmount;
  late TextEditingController _sipDate;
  late TextEditingController _symbol;
  late TextEditingController _avgPrice;
  late TextEditingController _notes;
  late DateTime _startDate;
  DateTime? _maturityDate;
  bool _sipActive = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    // p is the prefill source (static details from an existing lot)
    final p = widget.prefill;

    _type = e?.type ?? p?.type ?? 'mutual_fund';
    _name = TextEditingController(text: e?.name ?? p?.name ?? '');

    // Financial fields: filled only when editing, blank for a new lot
    _invested = TextEditingController(
        text: e != null ? editableNumber(e.investedAmount) : '');
    _current = TextEditingController(
        text: e != null ? editableNumber(e.currentValue) : '');
    _units = TextEditingController(
        text: e?.units != null ? e!.units!.toString() : '');
    _nav = TextEditingController(
        text: e?.nav != null ? e!.nav!.toString() : '');

    // Static details: copied from existing or prefill
    _fundName =
        TextEditingController(text: e?.fundName ?? p?.fundName ?? '');
    _folio =
        TextEditingController(text: e?.folioNumber ?? p?.folioNumber ?? '');
    _sipAmount = TextEditingController(
        text: (e?.sipAmount ?? p?.sipAmount) != null
            ? editableNumber(e?.sipAmount ?? p!.sipAmount)
            : '');
    _sipDate = TextEditingController(
        text: (e?.sipDate ?? p?.sipDate)?.toString() ?? '');
    _symbol =
        TextEditingController(text: e?.symbol ?? p?.symbol ?? '');
    _avgPrice = TextEditingController(
        text: e?.avgBuyPrice != null ? e!.avgBuyPrice!.toString() : '');
    _notes = TextEditingController(text: e?.notes ?? p?.notes ?? '');

    // Date: today for a new purchase lot, preserved when editing
    _startDate = e?.startDate ?? DateTime.now();
    _maturityDate = e?.maturityDate ?? p?.maturityDate;
    _sipActive = e?.isSipActive ?? p?.isSipActive ?? true;
  }

  @override
  void dispose() {
    for (final c in [
      _name, _invested, _current, _fundName, _folio,
      _units, _nav, _sipAmount, _sipDate, _symbol, _avgPrice, _notes
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final inv = Investment(
      id: widget.existing?.id ??
          DateTime.now().millisecondsSinceEpoch.toString(),
      name: _name.text.trim(),
      type: _type,
      investedAmount: double.tryParse(_invested.text) ?? 0,
      currentValue: double.tryParse(_current.text) ?? 0,
      startDate: _startDate,
      maturityDate: _maturityDate,
      fundName: _fundName.text.trim().isEmpty ? null : _fundName.text.trim(),
      folioNumber: _folio.text.trim().isEmpty ? null : _folio.text.trim(),
      units: double.tryParse(_units.text),
      nav: double.tryParse(_nav.text),
      sipAmount: double.tryParse(_sipAmount.text),
      sipDate: int.tryParse(_sipDate.text),
      isSipActive: _sipActive,
      symbol: _symbol.text.trim().isEmpty ? null : _symbol.text.trim().toUpperCase(),
      avgBuyPrice: double.tryParse(_avgPrice.text),
      notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      profileId: widget.existing?.profileId,
      createdAt: widget.existing?.createdAt,
    );
    await DataManager.saveInvestment(inv);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    final isNewLot = widget.prefill != null && !isEdit;
    final showFund = _type == 'mutual_fund' || _type == 'sip';
    final showSip = _type == 'sip';
    final showMaturity = _type == 'fd' || _type == 'rd' || _type == 'bonds';
    final showStock = _type == 'stocks' || _type == 'crypto';

    return Scaffold(
      appBar: AppBar(
        title: Text(isEdit
            ? 'Edit Investment'
            : isNewLot
                ? 'Add Purchase — ${widget.prefill!.name}'
                : 'Add Investment'),
        centerTitle: false,
        elevation: 0,
        flexibleSpace: Builder(
          builder: (ctx) => Container(
            decoration: BoxDecoration(
              gradient: HeaderColors.gradientOf(ctx),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 18, height: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white))
                : const Text('Save',
                    style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Colors.white)),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          // Keeps every field built, so validate() checks scrolled-off ones.
          cacheExtent: 10000,
          padding: const EdgeInsets.all(16),
          children: [
            // ── Type picker ──────────────────────────────────────────────
            _label('Investment Type'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _typeMeta.entries.map((e) {
                final selected = _type == e.key;
                return ChoiceChip(
                  label: Text(e.value.label),
                  avatar: Icon(e.value.icon,
                      size: 14,
                      color: selected ? Colors.white : e.value.color),
                  selected: selected,
                  selectedColor: e.value.color,
                  labelStyle: TextStyle(
                      color: selected ? Colors.white : null,
                      fontWeight: selected ? FontWeight.bold : null,
                      fontSize: 12),
                  onSelected: (_) => setState(() => _type = e.key),
                );
              }).toList(),
            ),
            const SizedBox(height: 20),

            // ── Basic info ───────────────────────────────────────────────
            _label('Basic Details'),
            const SizedBox(height: 8),
            _field(_name, 'Name *', validator: (v) =>
                v == null || v.trim().isEmpty ? 'Required' : null),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                    child: _field(_invested, 'Invested Amount *',
                        prefix: widget.currency,
                        keyboardType: TextInputType.number,
                        validator: (v) =>
                            double.tryParse(v ?? '') == null ? 'Required' : null)),
                const SizedBox(width: 12),
                Expanded(
                    child: _field(_current, 'Current Value *',
                        prefix: widget.currency,
                        keyboardType: TextInputType.number,
                        validator: (v) =>
                            double.tryParse(v ?? '') == null ? 'Required' : null)),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () async {
                      final d = await showDatePicker(
                        context: context,
                        initialDate: _startDate,
                        firstDate: DateTime(2000),
                        lastDate: DateTime.now(),
                      );
                      if (d != null) setState(() => _startDate = d);
                    },
                    child: InputDecorator(
                      decoration: const InputDecoration(
                          labelText: 'Start Date',
                          border: OutlineInputBorder(),
                          prefixIcon: Icon(Icons.calendar_today, size: 18)),
                      child: Text(DateFormat('dd MMM yyyy').format(_startDate)),
                    ),
                  ),
                ),
                if (showMaturity) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: InkWell(
                      onTap: () async {
                        final d = await showDatePicker(
                          context: context,
                          initialDate: _maturityDate ?? DateTime.now().add(const Duration(days: 365)),
                          // From the start date, so an already matured
                          // deposit can still be opened and corrected.
                          firstDate: (_maturityDate?.isBefore(_startDate) ?? false)
                              ? _maturityDate!
                              : _startDate,
                          lastDate: DateTime(2100),
                        );
                        if (d != null) setState(() => _maturityDate = d);
                      },
                      child: InputDecorator(
                        decoration: const InputDecoration(
                            labelText: 'Maturity Date',
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(Icons.lock_clock, size: 18)),
                        child: Text(_maturityDate != null
                            ? DateFormat('dd MMM yyyy').format(_maturityDate!)
                            : 'Select'),
                      ),
                    ),
                  ),
                ],
              ],
            ),

            // ── Fund details ─────────────────────────────────────────────
            if (showFund) ...[
              const SizedBox(height: 20),
              _label('Fund Details'),
              const SizedBox(height: 8),
              _field(_fundName, 'Fund / AMC Name'),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: _field(_folio, 'Folio Number')),
                  const SizedBox(width: 12),
                  Expanded(
                      child: _field(_units, 'Units',
                          keyboardType: TextInputType.number)),
                  const SizedBox(width: 12),
                  Expanded(
                      child: _field(_nav, 'NAV',
                          prefix: widget.currency,
                          keyboardType: TextInputType.number)),
                ],
              ),
            ],

            // ── SIP details ──────────────────────────────────────────────
            if (showSip) ...[
              const SizedBox(height: 20),
              _label('SIP Details'),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                      child: _field(_sipAmount, 'Monthly SIP Amount',
                          prefix: widget.currency,
                          keyboardType: TextInputType.number)),
                  const SizedBox(width: 12),
                  Expanded(
                      child: _field(_sipDate, 'Deduction Date (1–28)',
                          keyboardType: TextInputType.number)),
                ],
              ),
              const SizedBox(height: 12),
              SwitchListTile.adaptive(
                value: _sipActive,
                onChanged: (v) => setState(() => _sipActive = v),
                title: const Text('SIP is Active',
                    style: TextStyle(fontSize: 14)),
                contentPadding: EdgeInsets.zero,
              ),
            ],

            // ── Stock / Crypto details ───────────────────────────────────
            if (showStock) ...[
              const SizedBox(height: 20),
              _label(_type == 'crypto' ? 'Crypto Details' : 'Stock Details'),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: _field(_symbol, 'Ticker Symbol (e.g. INFY)')),
                  const SizedBox(width: 12),
                  Expanded(
                      child: _field(_units, 'Quantity / Shares',
                          keyboardType: TextInputType.number)),
                  const SizedBox(width: 12),
                  Expanded(
                      child: _field(_avgPrice, 'Avg Buy Price',
                          prefix: widget.currency,
                          keyboardType: TextInputType.number)),
                ],
              ),
            ],

            // ── Notes ────────────────────────────────────────────────────
            const SizedBox(height: 20),
            _field(_notes, 'Notes (optional)', maxLines: 2),
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }

  Widget _label(String text) => Text(text,
      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13));

  Widget _field(
    TextEditingController ctrl,
    String label, {
    String? prefix,
    TextInputType? keyboardType,
    String? Function(String?)? validator,
    int maxLines = 1,
  }) {
    return TextFormField(
      controller: ctrl,
      keyboardType: keyboardType,
      maxLines: maxLines,
      validator: validator,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        prefixText: prefix,
        isDense: true,
      ),
    );
  }
}
