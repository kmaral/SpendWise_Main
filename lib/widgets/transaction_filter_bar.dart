import 'package:flutter/material.dart';

import '../models/models.dart';
import '../utils/money_format.dart';
import '../utils/transaction_filter.dart';
import 'app_bottom_sheet.dart';

/// Lets the user change [filter]. [transactions] is what the page shows
/// without a filter: categories and tags come from there, so there is never
/// one to choose that finds nothing. Returns null if closed.
Future<TransactionFilter?> showTransactionFilter(
  BuildContext context, {
  required TransactionFilter filter,
  required List<Transaction> transactions,
  required String currency,
  List<MoneySource> sources = MoneySource.values,
}) => showModalBottomSheet<TransactionFilter>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  builder: (_) => _FilterSheet(
    initial: filter,
    transactions: transactions,
    currency: currency,
    sources: sources,
  ),
);

/// Opens the filter sheet; its badge counts the filters in effect. Meant for
/// the end of a page's period row, with [ActiveFilterChips] below it.
class TransactionFilterButton extends StatelessWidget {
  final TransactionFilter filter;
  final ValueChanged<TransactionFilter> onChanged;

  /// See [showTransactionFilter].
  final List<Transaction> transactions;
  final String currency;
  final List<MoneySource> sources;

  const TransactionFilterButton({
    super.key,
    required this.filter,
    required this.onChanged,
    required this.transactions,
    required this.currency,
    this.sources = MoneySource.values,
  });

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Filter transactions',
    icon: Badge(
      isLabelVisible: filter.isActive,
      label: Text('${filter.count}'),
      child: const Icon(Icons.filter_list),
    ),
    color: Theme.of(context).colorScheme.primary,
    onPressed: () async {
      final picked = await showTransactionFilter(
        context,
        filter: filter,
        transactions: transactions,
        currency: currency,
        sources: sources,
      );
      if (picked != null && context.mounted) onChanged(picked);
    },
  );
}

/// The filters in effect, each removable. Takes no room without any.
class ActiveFilterChips extends StatelessWidget {
  final TransactionFilter filter;
  final ValueChanged<TransactionFilter> onChanged;

  const ActiveFilterChips({
    super.key,
    required this.filter,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    if (!filter.isActive) return const SizedBox.shrink();
    final source = filter.source;
    return Align(
      alignment: Alignment.centerLeft,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Row(
          spacing: 8,
          children: [
            if (source != null)
              InputChip(
                avatar: Icon(source.icon, size: 16),
                label: Text('Only ${source.label}'),
                deleteButtonTooltipMessage: 'Show all sources',
                onDeleted: () => onChanged(filter.withSource(null)),
              ),
            for (final name in filter.categories)
              InputChip(
                label: Text(name),
                deleteButtonTooltipMessage: 'Remove $name',
                onDeleted: () => onChanged(filter.toggleCategory(name)),
              ),
            for (final name in filter.tags)
              InputChip(
                avatar: const Icon(Icons.local_offer_outlined, size: 16),
                label: Text(name),
                deleteButtonTooltipMessage: 'Remove tag $name',
                onDeleted: () => onChanged(filter.toggleTag(name)),
              ),
            if (filter.count > 1)
              TextButton(
                onPressed: () => onChanged(const TransactionFilter()),
                child: const Text('Clear all'),
              ),
          ],
        ),
      ),
    );
  }
}

class _FilterSheet extends StatefulWidget {
  final TransactionFilter initial;
  final List<Transaction> transactions;
  final String currency;
  final List<MoneySource> sources;

  const _FilterSheet({
    required this.initial,
    required this.transactions,
    required this.currency,
    required this.sources,
  });

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late TransactionFilter _filter = widget.initial;

  late final List<String> _categories = _mostUsed(
    widget.initial.categories,
    (t) => [?TransactionFilter.categoryOf(t)],
  );
  late final List<String> _tags = _mostUsed(widget.initial.tags, (t) => t.tags);

  /// Those already [chosen] stay in the list, so they can be taken off.
  List<String> _mostUsed(
    Set<String> chosen,
    List<String> Function(Transaction) namesOf,
  ) {
    final uses = {for (final name in chosen) name: 0};
    for (final name in widget.transactions.expand(namesOf)) {
      uses[name] = (uses[name] ?? 0) + 1;
    }
    return uses.keys.toList()..sort((a, b) {
      final byUse = uses[b]!.compareTo(uses[a]!);
      return byUse != 0 ? byUse : a.compareTo(b);
    });
  }

  static double _total(Iterable<Transaction> list, String type) =>
      list.where((t) => t.type == type).fold(0.0, (sum, t) => sum + t.amount);

  /// [others] is the filter without this group's own choices, so each amount
  /// is what choosing that name adds.
  Widget _choices(
    List<String> names,
    Set<String> chosen,
    TransactionFilter Function(String) toggle, {
    required TransactionFilter others,
    required List<String> Function(Transaction) namesOf,
  }) {
    final matching = widget.transactions.where(others.matches).toList();
    String? amountOf(String name) {
      final list = matching.where((t) => namesOf(t).contains(name));
      final spent = _total(list, 'expense');
      final amount = spent > 0 ? spent : _total(list, 'income');
      return amount == 0
          ? null
          : '${spent > 0 ? '' : '+'}'
                '${formatMoney(amount, widget.currency, decimals: 0)}';
    }

    return Wrap(
      spacing: 8,
      children: [
        for (final name in names)
          FilterChip(
            label: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                Flexible(child: Text(name, overflow: TextOverflow.ellipsis)),
                if (amountOf(name) case final amount?)
                  Text(
                    amount,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
              ],
            ),
            selected: chosen.contains(name),
            onSelected: (_) => setState(() => _filter = toggle(name)),
          ),
      ],
    );
  }

  /// What the current choices add up to, as they are made.
  Widget _buildTotals(List<Transaction> matching) {
    final income = _total(matching, 'income');
    String money(double amount) =>
        formatMoney(amount, widget.currency, decimals: 0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        [
          'Spent ${money(_total(matching, 'expense'))}',
          if (income > 0) 'Received ${money(income)}',
        ].join(' · '),
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
      ),
    );
  }

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 4),
    child: Text(text, style: const TextStyle(fontWeight: FontWeight.w700)),
  );

  @override
  Widget build(BuildContext context) {
    final matching = widget.transactions.where(_filter.matches).toList();
    final count = matching.length;
    return AppBottomSheetShell(
      title: 'Filter',
      subtitle: 'Choose as many categories and tags as you like',
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildTotals(matching),
          Row(
            children: [
              TextButton(
                onPressed: _filter.isActive
                    ? () => setState(() => _filter = const TransactionFilter())
                    : null,
                child: const Text('Clear'),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: () => Navigator.pop(context, _filter),
                  child: Text(
                    'Show $count transaction${count == 1 ? '' : 's'}',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _heading('Paid with'),
            Wrap(
              spacing: 8,
              children: [
                for (final s in [null, ...widget.sources])
                  ChoiceChip(
                    avatar: Icon(s?.icon ?? Icons.all_inclusive, size: 16),
                    label: Text(s?.label ?? 'All'),
                    showCheckmark: false,
                    selected: _filter.source == s,
                    onSelected: (_) =>
                        setState(() => _filter = _filter.withSource(s)),
                  ),
              ],
            ),
            _heading('Categories'),
            if (_categories.isEmpty)
              const Text('No transactions to choose from in this period')
            else
              _choices(
                _categories,
                _filter.categories,
                _filter.toggleCategory,
                others: TransactionFilter(
                  source: _filter.source,
                  tags: _filter.tags,
                ),
                namesOf: (t) => [?TransactionFilter.categoryOf(t)],
              ),
            if (_tags.isNotEmpty) ...[
              _heading('Tags'),
              _choices(
                _tags,
                _filter.tags,
                _filter.toggleTag,
                others: TransactionFilter(
                  source: _filter.source,
                  categories: _filter.categories,
                ),
                namesOf: (t) => t.tags,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
