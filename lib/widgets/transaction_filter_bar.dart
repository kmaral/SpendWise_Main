import 'package:flutter/material.dart';

import '../data/data_manager.dart';
import '../models/models.dart';
import '../screens/transactions/transaction_details.dart' show MoneySources;
import '../utils/money_format.dart';
import '../utils/transaction_filter.dart';
import 'app_bottom_sheet.dart';
import 'brand_logo.dart';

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
  // The amounts are typed in, so it stays above the keyboard.
  builder: (context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: _FilterSheet(
      initial: filter,
      transactions: transactions,
      currency: currency,
      sources: sources,
    ),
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

  /// For on a coloured background.
  final Color? color;

  const TransactionFilterButton({
    super.key,
    required this.filter,
    required this.onChanged,
    required this.transactions,
    required this.currency,
    this.sources = MoneySource.values,
    this.color,
  });

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Filter transactions',
    icon: Badge(
      isLabelVisible: filter.isActive,
      label: Text('${filter.count}'),
      child: const Icon(Icons.filter_list),
    ),
    color: color ?? Theme.of(context).colorScheme.primary,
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
  final String currency;
  final TransactionFilter filter;
  final ValueChanged<TransactionFilter> onChanged;

  const ActiveFilterChips({
    super.key,
    required this.currency,
    required this.filter,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    if (!filter.isActive) return const SizedBox.shrink();
    final source = filter.source;
    String money(double v) =>
        formatMoney(v, currency, decimals: v == v.roundToDouble() ? 0 : 2);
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
            for (final type in filter.types)
              InputChip(
                label: Text(TransactionFilter.typeLabels[type]!),
                deleteButtonTooltipMessage:
                    'Remove ${TransactionFilter.typeLabels[type]}',
                onDeleted: () => onChanged(filter.toggleType(type)),
              ),
            if (filter.hasAmount)
              InputChip(
                label: Text(switch ((filter.from, filter.to)) {
                  (final from?, final to?) when from == to => money(from),
                  (final from?, final to?) => '${money(from)} – ${money(to)}',
                  (final from?, _) => 'From ${money(from)}',
                  (_, final to) => 'Up to ${money(to!)}',
                }),
                deleteButtonTooltipMessage: 'Any amount',
                onDeleted: () => onChanged(filter.withAmount(null, null)),
              ),
            for (final MapEntry(key: id, value: name)
                in filter.accounts.entries)
              InputChip(
                avatar: const Icon(
                  Icons.account_balance_wallet_outlined,
                  size: 16,
                ),
                label: Text(name),
                deleteButtonTooltipMessage: 'Remove $name',
                onDeleted: () => onChanged(filter.toggleAccount(id, name)),
              ),
            for (final MapEntry(key: id, value: name) in filter.methods.entries)
              InputChip(
                avatar: const Icon(Icons.payment, size: 16),
                label: Text(name),
                deleteButtonTooltipMessage: 'Remove $name',
                onDeleted: () => onChanged(filter.toggleMethod(id, name)),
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
  late final _from = TextEditingController(
    text: editableNumber(widget.initial.from),
  );
  late final _to = TextEditingController(
    text: editableNumber(widget.initial.to),
  );

  /// Known once they are loaded.
  MoneySources? _sources;

  @override
  void initState() {
    super.initState();
    _loadSources();
  }

  @override
  void dispose() {
    _from.dispose();
    _to.dispose();
    super.dispose();
  }

  Future<void> _loadSources() async {
    final (accounts, cards, loans, methods) = await (
      DataManager.getAccounts(),
      DataManager.getCreditCards(),
      DataManager.getLoans(),
      DataManager.getPaymentMethods(),
    ).wait;
    if (!mounted) return;
    setState(
      () => _sources = MoneySources(
        accounts: accounts,
        cards: cards,
        loans: loans,
        methods: methods,
      ),
    );
  }

  /// The accounts, cards and loans these transactions use, or that are chosen.
  late final Set<String> _usedAccounts = {
    ...widget.initial.accounts.keys,
    for (final t in widget.transactions) ...TransactionFilter.accountsOf(t),
  };
  late final Set<String?> _usedMethods = {
    ...widget.initial.methods.keys,
    for (final t in widget.transactions) t.paymentMethodId,
  };

  void _setAmount() => setState(
    () => _filter = _filter.withAmount(
      double.tryParse(_from.text.replaceAll(',', '')),
      double.tryParse(_to.text.replaceAll(',', '')),
    ),
  );

  void _clear() {
    _from.clear();
    _to.clear();
    setState(() => _filter = const TransactionFilter());
  }

  Widget _amountField(String label, TextEditingController controller) =>
      TextField(
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onChanged: (_) => _setAmount(),
        decoration: InputDecoration(
          labelText: label,
          prefixText: widget.currency,
          isDense: true,
          border: const OutlineInputBorder(),
        ),
      );

  Widget _chip(
    String label, {
    String? brand,
    IconData? icon,
    Color? color,
    required bool selected,
    required TransactionFilter Function() toggled,
  }) => FilterChip(
    avatar: icon == null || selected
        ? null
        : BrandLogo.small(
            brand,
            icon: icon,
            color: color ?? Theme.of(context).colorScheme.primary,
            size: 18,
          ),
    label: Text(label, overflow: TextOverflow.ellipsis),
    selected: selected,
    onSelected: (_) => setState(() => _filter = toggled()),
  );

  List<Widget> _accountChoices(MoneySources sources) {
    final accounts = [
      for (final a in sources.accounts) (a.id, a.name),
      for (final c in sources.cards) ('card_${c.id}', c.name),
      for (final l in sources.loans) ('loan_${l.id}', l.name),
    ].where((a) => _usedAccounts.contains(a.$1)).toList();
    final methods = [
      for (final m in sources.methods)
        if (_usedMethods.contains(m.id)) m,
    ];
    return [
      // With just one there is nothing to choose.
      if (accounts.length > 1 || _filter.accounts.isNotEmpty) ...[
        _heading('Accounts, cards and loans'),
        Wrap(
          spacing: 8,
          children: [
            for (final (id, name) in accounts)
              if (sources.of(id) case final s?)
                _chip(
                  name,
                  brand: s.brand,
                  icon: s.icon,
                  color: s.color,
                  selected: _filter.accounts.containsKey(id),
                  toggled: () => _filter.toggleAccount(id, name),
                ),
          ],
        ),
      ],
      if (methods.length > 1 || _filter.methods.isNotEmpty) ...[
        _heading('Payment methods'),
        Wrap(
          spacing: 8,
          children: [
            for (final m in methods)
              _chip(
                m.name,
                brand: sources.brandOf(m),
                icon: m.icon,
                color: m.color,
                selected: _filter.methods.containsKey(m.id),
                toggled: () => _filter.toggleMethod(m.id, m.name),
              ),
          ],
        ),
      ],
    ];
  }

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
      subtitle: 'Choose as many as you like',
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildTotals(matching),
          Row(
            children: [
              TextButton(
                onPressed: _filter.isActive ? _clear : null,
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
            _heading('Type'),
            Wrap(
              spacing: 8,
              children: [
                for (final MapEntry(key: type, value: label)
                    in TransactionFilter.typeLabels.entries)
                  _chip(
                    label,
                    selected: _filter.types.contains(type),
                    toggled: () => _filter.toggleType(type),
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
                others: _filter.anyCategory,
                namesOf: (t) => [?TransactionFilter.categoryOf(t)],
              ),
            if (_tags.isNotEmpty) ...[
              _heading('Tags'),
              _choices(
                _tags,
                _filter.tags,
                _filter.toggleTag,
                others: _filter.anyTag,
                namesOf: (t) => t.tags,
              ),
            ],
            if (_sources case final sources?) ..._accountChoices(sources),
            _heading('Amount'),
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 6),
              child: Row(
                children: [
                  Expanded(child: _amountField('From', _from)),
                  const SizedBox(width: 12),
                  Expanded(child: _amountField('Up to', _to)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
