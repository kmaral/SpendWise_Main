import 'package:flutter/material.dart';

import '../../data/data_manager.dart';
import '../../models/models.dart';
import '../../theme/app_colors.dart';
import '../../utils/money_format.dart';
import '../../utils/recently_deleted.dart';
import '../../utils/transaction_filter.dart';
import '../../utils/transaction_search.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/soft_panel.dart';
import '../../widgets/transaction_filter_bar.dart';
import 'transaction_days.dart';
import 'transaction_details.dart';

/// Finds any transaction, from whenever it is.
class TransactionSearchScreen extends StatefulWidget {
  final List<Transaction> transactions;
  final List<Category> categories;
  final String currency;

  /// Called after one opened from here may have changed.
  final VoidCallback onChanged;

  const TransactionSearchScreen({
    super.key,
    required this.transactions,
    required this.categories,
    required this.currency,
    required this.onChanged,
  });

  @override
  State<TransactionSearchScreen> createState() =>
      _TransactionSearchScreenState();
}

class _TransactionSearchScreenState extends State<TransactionSearchScreen>
    with ReloadsRestored {
  final _query = TextEditingController();
  late List<Transaction> _all = widget.transactions;
  late List<Category> _categories = widget.categories;
  TransactionFilter _filter = const TransactionFilter();
  MoneySources _sources = const MoneySources(
    accounts: [],
    cards: [],
    loans: [],
    methods: [],
  );
  late TransactionSearch _search = _newSearch();

  TransactionSearch _newSearch() => TransactionSearch(
    accountName: (id) => _sources.of(id)?.name,
    methodName: (t) => _sources.methodOf(t)?.name,
  );

  @override
  void initState() {
    super.initState();
    _loadSources();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _loadSources() async {
    final (accounts, cards, loans, methods, categories) = await (
      DataManager.getAccounts(),
      DataManager.getCreditCards(),
      DataManager.getLoans(),
      DataManager.getPaymentMethods(),
      DataManager.getCategories(),
    ).wait;
    if (!mounted) return;
    setState(() {
      _categories = categories;
      _sources = MoneySources(
        accounts: accounts,
        cards: cards,
        loans: loans,
        methods: methods,
      );
      _search = _newSearch();
    });
  }

  @override
  Future<void> reloadRestored() async {
    final latest = await DataManager.getTransactions();
    // Firestore reads come back empty when they fail; keep what was shown.
    if (!mounted || (latest.isEmpty && _all.length > 1)) return;
    setState(() {
      _all = latest;
      _search = _newSearch();
    });
  }

  void _changed() {
    widget.onChanged();
    reloadRestored();
  }

  @override
  Widget build(BuildContext context) {
    final asked = _query.text.trim().isNotEmpty;
    final matching = asked ? _search.find(_all, _query.text) : _all;
    final found = asked || _filter.isActive
        ? matching.where(_filter.matches).toList()
        : const <Transaction>[];
    final days = transactionsByDay(found);
    return Scaffold(
      appBar: AppBar(
        foregroundColor: Colors.white,
        flexibleSpace: Container(
          decoration: BoxDecoration(gradient: HeaderColors.gradientOf(context)),
        ),
        titleSpacing: 0,
        title: TextField(
          controller: _query,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onChanged: (_) => setState(() {}),
          cursorColor: Colors.white,
          style: const TextStyle(color: Colors.white, fontSize: 17),
          decoration: InputDecoration(
            hintText: 'Search transactions',
            hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.75)),
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
          ),
        ),
        actions: [
          if (asked)
            IconButton(
              tooltip: 'Clear',
              icon: const Icon(Icons.close),
              onPressed: () => setState(_query.clear),
            ),
          TransactionFilterButton(
            currency: widget.currency,
            color: Colors.white,
            filter: _filter,
            transactions: matching,
            onChanged: (f) => setState(() => _filter = f),
          ),
        ],
      ),
      body: Column(
        children: [
          const SizedBox(height: 8),
          ActiveFilterChips(
            currency: widget.currency,
            filter: _filter,
            onChanged: (f) => setState(() => _filter = f),
          ),
          Expanded(
            child: days.isEmpty
                ? SingleChildScrollView(child: _nothing(asked))
                : ListView.builder(
                    padding: EdgeInsets.fromLTRB(
                      16,
                      8,
                      16,
                      16 + MediaQuery.paddingOf(context).bottom,
                    ),
                    itemCount: days.length + 1,
                    itemBuilder: (context, i) => i == 0
                        ? _totals(found)
                        : TransactionDay(
                            transactions: days[i - 1],
                            categories: _categories,
                            sources: _sources,
                            currency: widget.currency,
                            onChanged: _changed,
                          ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _nothing(bool asked) => asked || _filter.isActive
      ? EmptyState(
          icon: Icons.search_off,
          title: 'Nothing found',
          subtitle: _filter.isActive
              ? 'Try fewer words, or take a filter off'
              : 'Try fewer or other words',
        )
      : const EmptyState(
          icon: Icons.search,
          title: 'Search all your transactions',
          subtitle:
              'By name, amount, category, tag, notes, account or date. '
              'Such as "swiggy october" or "1500 rent".',
        );

  Widget _totals(List<Transaction> found) {
    double sum(String type) => found
        .where((t) => t.type == type)
        .fold(0, (total, t) => total + t.amount);
    final spent = sum('expense'), received = sum('income');
    String money(double v) => formatMoney(v, widget.currency, decimals: 0);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
      child: Text(
        [
          '${found.length} found',
          if (spent > 0) 'Spent ${money(spent)}',
          if (received > 0) 'Received ${money(received)}',
        ].join(' · '),
        style: fadedText(
          context,
          size: 14,
        ).copyWith(fontWeight: FontWeight.w700),
      ),
    );
  }
}
