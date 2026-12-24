import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../data/data_manager.dart';
import '../../models/models.dart';
import '../../services/transaction_balance_service.dart';
import '../../theme/app_colors.dart';
import '../../utils/online_orders.dart';
import '../../utils/uncategorized.dart';
import '../../widgets/needs_category_banner.dart';
import '../../widgets/tag_picker.dart';
import '../../widgets/period_navigator.dart';
import '../../utils/form_validators.dart';
import '../../widgets/empty_state.dart';
import '../../utils/money_format.dart';

class TransactionsListScreen extends StatefulWidget {
  final List<Transaction> transactions;
  final List<Category> categories;
  final String currency;
  final VoidCallback onChanged;

  const TransactionsListScreen({
    super.key,
    required this.transactions,
    required this.categories,
    required this.currency,
    required this.onChanged,
  });

  @override
  State<TransactionsListScreen> createState() => _TransactionsListScreenState();
}

class _TransactionsListScreenState extends State<TransactionsListScreen>
    with PeriodPage {
  static const _filters = {
    'all': ('All', Icons.all_inclusive),
    'accounts': ('Accounts', Icons.account_balance_wallet),
    'cards': ('Cards', Icons.credit_card),
    'loans': ('Loans', Icons.account_balance),
    'online': ('Online orders', Icons.shopping_bag_outlined),
  };
  String _selectedFilter = 'all';
  List<Account> _accounts = [];
  List<PaymentMethod> _paymentMethods = [];
  List<CreditCard> _creditCards = [];
  List<Loan> _loans = [];

  StreamSubscription<List<Account>>? _accountsSubscription;
  StreamSubscription<List<PaymentMethod>>? _paymentMethodsSubscription;
  StreamSubscription<List<CreditCard>>? _creditCardsSubscription;
  StreamSubscription<List<Loan>>? _loansSubscription;

  @override
  void initState() {
    super.initState();
    _loadData();
    _setupRealtimeListeners();
  }

  @override
  void dispose() {
    _accountsSubscription?.cancel();
    _paymentMethodsSubscription?.cancel();
    _creditCardsSubscription?.cancel();
    _loansSubscription?.cancel();
    super.dispose();
  }

  void _setupRealtimeListeners() {
    final accountsStream = DataManager.watchAccounts();
    if (accountsStream != null) {
      _accountsSubscription = accountsStream.listen((accounts) {
        if (mounted) {
          setState(() {
            _accounts = accounts;
          });
        }
      });
    }

    final methodsStream = DataManager.watchPaymentMethods();
    if (methodsStream != null) {
      _paymentMethodsSubscription = methodsStream.listen((methods) {
        if (mounted) {
          setState(() {
            _paymentMethods = methods;
          });
        }
      });
    }

    final cardsStream = DataManager.watchCreditCards();
    if (cardsStream != null) {
      _creditCardsSubscription = cardsStream.listen((cards) {
        if (mounted) {
          setState(() {
            _creditCards = cards;
          });
        }
      });
    }

    final loansStream = DataManager.watchLoans();
    if (loansStream != null) {
      _loansSubscription = loansStream.listen((loans) {
        if (mounted) {
          setState(() {
            _loans = loans;
          });
        }
      });
    }
  }

  Future<void> _loadData() async {
    final results = await Future.wait([
      DataManager.getAccounts(),
      DataManager.getPaymentMethods(),
      DataManager.getCreditCards(),
      DataManager.getLoans(),
    ]);
    if (mounted) {
      setState(() {
        _accounts = results[0] as List<Account>;
        _paymentMethods = results[1] as List<PaymentMethod>;
        _creditCards = results[2] as List<CreditCard>;
        _loans = results[3] as List<Loan>;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final monthTransactions = widget.transactions
        .where((t) => period.contains(t.date))
        .toList();
    var filtered = [...monthTransactions];

    // Apply account type filter
    if (_selectedFilter == 'cards') {
      filtered = filtered
          .where((t) => t.accountId?.startsWith('card_') ?? false)
          .toList();
    } else if (_selectedFilter == 'loans') {
      filtered = filtered
          .where((t) => t.accountId?.startsWith('loan_') ?? false)
          .toList();
    } else if (_selectedFilter == 'online') {
      filtered = filtered.where((t) => OnlineStores.of(t) != null).toList();
    } else if (_selectedFilter == 'accounts') {
      filtered = filtered.where((t) {
        final accountId = t.accountId;
        return accountId != null &&
            !accountId.startsWith('card_') &&
            !accountId.startsWith('loan_');
      }).toList();
    }

    final monthIncome = filtered
        .where((t) => t.type == 'income')
        .fold<double>(0, (sum, t) => sum + t.amount);
    final monthExpense = filtered
        .where((t) => t.type == 'expense')
        .fold<double>(0, (sum, t) => sum + t.amount);
    final monthBalance = monthIncome - monthExpense;

    // Sort by date+time (newest first); fall back to createdAt for ties
    // (e.g. older records saved at midnight with no time component).
    filtered.sort((a, b) {
      final byDate = b.date.compareTo(a.date);
      if (byDate != 0) return byDate;
      return b.createdAt.compareTo(a.createdAt);
    });

    return Column(
      children: [
        PeriodNavigator(
          selected: period,
          onChanged: setPeriod,
          trailing: PopupMenuButton<String>(
            tooltip: 'Filter transactions',
            initialValue: _selectedFilter,
            onSelected: (value) => setState(() => _selectedFilter = value),
            icon: Badge(
              isLabelVisible: _selectedFilter != 'all',
              child: Icon(
                Icons.filter_list,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            itemBuilder: (_) => [
              for (final f in _filters.entries)
                PopupMenuItem(
                  value: f.key,
                  child: Row(
                    children: [
                      Icon(f.value.$2, size: 18),
                      const SizedBox(width: 12),
                      Text(f.value.$1),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (_selectedFilter != 'all')
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: InputChip(
                avatar: Icon(_filters[_selectedFilter]!.$2, size: 16),
                label: Text('Only ${_filters[_selectedFilter]!.$1}'),
                deleteButtonTooltipMessage: 'Clear filter',
                onDeleted: () => setState(() => _selectedFilter = 'all'),
              ),
            ),
          ),
        NeedsCategoryBanner(
          count: widget.transactions.where(needsCategory).length,
          currency: widget.currency,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          onDone: widget.onChanged,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: _buildMonthlySummary(
            income: monthIncome,
            expense: monthExpense,
            balance: monthBalance,
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: _selectedFilter == 'all'
                      ? EmptyState(
                          icon: Icons.receipt_long_outlined,
                          title: 'No transactions ${period.inWords}',
                          subtitle: 'Tap the + button to log one',
                        )
                      : EmptyState(
                          icon: Icons.filter_list_off,
                          title: 'Nothing matches this filter',
                          subtitle: 'Try another date or clear the filter',
                          actionLabel: 'Clear filter',
                          onAction: () =>
                              setState(() => _selectedFilter = 'all'),
                        ),
                )
              : ListView.builder(
                  // Room for the Add button below the last entry.
                  padding: const EdgeInsets.only(bottom: 96),
                  itemCount: filtered.length,
                  itemBuilder: (context, i) {
                    final t = filtered[i];
                    // A category can be deleted or renamed after it was used;
                    // show a neutral icon then, not another category's.
                    final cat =
                        widget.categories
                            .where((c) => c.name == t.category)
                            .firstOrNull ??
                        Category(
                          id: '0',
                          name: t.category,
                          icon: 'Category',
                          color: '#607D8B',
                        );
                    // Check if accountId is a credit card or loan
                    final isCreditCard =
                        t.accountId?.startsWith('card_') ?? false;
                    final isLoan = t.accountId?.startsWith('loan_') ?? false;
                    final account =
                        !isCreditCard && !isLoan && t.accountId != null
                        ? _accounts.firstWhere(
                            (a) => a.id == t.accountId,
                            orElse: () => Account(
                              id: '',
                              name: 'Unknown',
                              type: 'cash',
                              balance: 0,
                            ),
                          )
                        : null;
                    final method = t.paymentMethodId != null
                        ? _paymentMethods.firstWhere(
                            (m) => m.id == t.paymentMethodId,
                            orElse: () => PaymentMethod(
                              id: '',
                              name: 'Payment',
                              type: 'cash',
                            ),
                          )
                        : null;
                    final startsDay =
                        i == 0 ||
                        !DateUtils.isSameDay(filtered[i - 1].date, t.date);
                    final tile = Card(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(
                          color: Theme.of(
                            context,
                          ).colorScheme.outline.withValues(alpha: 0.1),
                        ),
                      ),
                      child: ListTile(
                        leading: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                cat.colorData.withValues(alpha: 0.2),
                                cat.colorData.withValues(alpha: 0.1),
                              ],
                            ),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            cat.iconData,
                            color: cat.colorData,
                            size: 20,
                          ),
                        ),
                        title: Text(
                          t.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(DateFormat('hh:mm a').format(t.date)),
                            if (account != null)
                              _sourceRow(
                                account.icon,
                                account.color,
                                account.name,
                              ),
                            if (isCreditCard)
                              _sourceRow(
                                Icons.credit_card,
                                const Color(0xFF9C27B0),
                                _creditCards
                                        .where(
                                          (c) => 'card_${c.id}' == t.accountId,
                                        )
                                        .firstOrNull
                                        ?.name ??
                                    'Credit card',
                              ),
                            if (isLoan)
                              _sourceRow(
                                Icons.account_balance,
                                const Color(0xFFFF9800),
                                _loans
                                        .where(
                                          (l) => 'loan_${l.id}' == t.accountId,
                                        )
                                        .firstOrNull
                                        ?.name ??
                                    'Loan',
                              ),
                            if (t.type == 'transfer' && t.toAccountId != null)
                              Builder(
                                builder: (context) {
                                  final toAccount = _accounts.firstWhere(
                                    (a) => a.id == t.toAccountId,
                                    orElse: () => Account(
                                      id: '',
                                      name:
                                          _creditCards
                                              .where(
                                                (c) =>
                                                    'card_${c.id}' ==
                                                    t.toAccountId,
                                              )
                                              .firstOrNull
                                              ?.name ??
                                          _loans
                                              .where(
                                                (l) =>
                                                    'loan_${l.id}' ==
                                                    t.toAccountId,
                                              )
                                              .firstOrNull
                                              ?.name ??
                                          'Unknown',
                                      type: 'cash',
                                      balance: 0,
                                    ),
                                  );
                                  return Row(
                                    children: [
                                      const Icon(
                                        Icons.arrow_forward,
                                        size: 14,
                                        color: Color(0xFF3B82F6),
                                      ),
                                      const SizedBox(width: 4),
                                      Icon(
                                        toAccount.icon,
                                        size: 14,
                                        color: toAccount.color,
                                      ),
                                      const SizedBox(width: 4),
                                      Flexible(
                                        child: Text(
                                          toAccount.name,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: toAccount.color,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              ),
                            if (method != null)
                              Row(
                                children: [
                                  Icon(
                                    method.icon,
                                    size: 14,
                                    color: method.color,
                                  ),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      method.name,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: method.color,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                  if (method.type == 'upi' &&
                                      method.upiId != null)
                                    Flexible(
                                      child: Text(
                                        ' (${method.upiId})',
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurface
                                              .withValues(alpha: 0.6),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            if (t.tags.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Wrap(
                                  spacing: 4,
                                  runSpacing: 4,
                                  children: t.tags.map((name) {
                                    final tagCat = widget.categories.firstWhere(
                                      (c) => c.name == name,
                                      orElse: () => cat,
                                    );
                                    return Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: tagCat.colorData.withValues(
                                          alpha: 0.1,
                                        ),
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(
                                          color: tagCat.colorData.withValues(
                                            alpha: 0.3,
                                          ),
                                        ),
                                      ),
                                      child: Text(
                                        name,
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w500,
                                          color: tagCat.colorData,
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ),
                          ],
                        ),
                        trailing: t.type == 'transfer'
                            ? Text(
                                formatMoney(t.amount, widget.currency),
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.primary,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                              )
                            : Text(
                                '${t.type == 'expense' ? '-' : '+'}${formatMoney(t.amount, widget.currency)}',
                                style: TextStyle(
                                  color: t.type == 'expense'
                                      ? AppColors.expense(context)
                                      : (isCreditCard && t.type == 'income')
                                      ? const Color(
                                          0xFF9C27B0,
                                        ) // Purple for card payments
                                      : (isLoan && t.type == 'income')
                                      ? const Color(
                                          0xFFFF9800,
                                        ) // Orange for loan payments
                                      : AppColors.income(
                                          context,
                                        ), // Green for regular income
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                              ),
                        onTap: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => EditTransactionScreen(
                                transaction: t,
                                categories: widget.categories,
                                currency: widget.currency,
                              ),
                            ),
                          );
                          widget.onChanged();
                        },
                      ),
                    );
                    if (!startsDay) return tile;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [_dayHeader(t.date), tile],
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _dayHeader(DateTime date) {
    final today = DateUtils.dateOnly(DateTime.now());
    final day = DateUtils.dateOnly(date);
    final label = day == today
        ? 'Today'
        : day == DateTime(today.year, today.month, today.day - 1)
        ? 'Yesterday'
        : DateFormat('EEE, d MMM').format(date);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6),
        ),
      ),
    );
  }

  /// Which account, card or loan the money moved through.
  Widget _sourceRow(IconData icon, Color color, String name) => Row(
    children: [
      Icon(icon, size: 14, color: color),
      const SizedBox(width: 4),
      Flexible(
        child: Text(
          name,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: Theme.of(
              context,
            ).colorScheme.onSurface.withValues(alpha: 0.7),
          ),
        ),
      ),
    ],
  );

  Widget _buildMonthlySummary({
    required double income,
    required double expense,
    required double balance,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.15),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: _buildSummaryTile(
              label: 'Income',
              amount: income,
              color: AppColors.income(context),
              icon: Icons.south_west,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _buildSummaryTile(
              label: 'Expense',
              amount: expense,
              color: AppColors.expense(context),
              icon: Icons.north_east,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _buildSummaryTile(
              label: 'Balance',
              amount: balance,
              color: balance >= 0
                  ? Theme.of(context).colorScheme.primary
                  : AppColors.expense(context),
              icon: Icons.account_balance_wallet,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryTile({
    required String label,
    required double amount,
    required Color color,
    required IconData icon,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(
                    context,
                  ).colorScheme.onSurface.withValues(alpha: 0.6),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            formatMoney(amount, widget.currency),
            style: TextStyle(
              color: color,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }
}

class AddTransactionScreen extends StatefulWidget {
  final List<Category> categories;
  final String currency;

  /// Fills in the title, and picks the expense category whose name contains
  /// [categoryHint] if there is one. Both can be changed in the form.
  final String? initialTitle, categoryHint;

  const AddTransactionScreen({
    super.key,
    required this.categories,
    required this.currency,
    this.initialTitle,
    this.categoryHint,
  });

  @override
  State<AddTransactionScreen> createState() => _AddTransactionScreenState();
}

class _AddTransactionScreenState extends State<AddTransactionScreen> {
  final _formKey = GlobalKey<FormState>();
  final _titleCtrl = TextEditingController();
  final _amountCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  String _type = 'expense'; // expense, income, transfer
  late String _category;
  List<String> _additionalCategories = [];
  // Mutable copy of widget.categories so a category added inline (via the
  // "Add New Category" flow) shows up immediately without leaving this screen.
  late List<Category> _categories;
  DateTime _date = DateTime.now();
  List<Account> _accounts = [];
  String? _selectedAccountId;
  String? _toAccountId; // For transfers
  List<PaymentMethod> _paymentMethods = [];
  String? _selectedPaymentMethodId;
  List<CreditCard> _creditCards = [];
  List<Loan> _loans = [];

  StreamSubscription<List<Account>>? _accountsSubscription;
  StreamSubscription<List<PaymentMethod>>? _paymentMethodsSubscription;
  StreamSubscription<List<CreditCard>>? _creditCardsSubscription;
  StreamSubscription<List<Loan>>? _loansSubscription;

  @override
  void initState() {
    super.initState();
    _categories = List<Category>.from(widget.categories);
    _updateCategoryForType();
    _titleCtrl.text = widget.initialTitle ?? '';
    final hint = widget.categoryHint;
    if (hint != null) {
      _category =
          _getUniqueCategories(_type)
              .where((c) => c.name.toLowerCase().contains(hint))
              .firstOrNull
              ?.name ??
          _category;
    }
    _loadData();
    _setupRealtimeListeners();
  }

  @override
  void dispose() {
    _accountsSubscription?.cancel();
    _paymentMethodsSubscription?.cancel();
    _creditCardsSubscription?.cancel();
    _loansSubscription?.cancel();
    super.dispose();
  }

  void _setupRealtimeListeners() {
    final accountsStream = DataManager.watchAccounts();
    if (accountsStream != null) {
      _accountsSubscription = accountsStream.listen((accounts) {
        if (mounted) {
          setState(() {
            _accounts = accounts;
            if (_selectedAccountId == null && accounts.isNotEmpty) {
              _selectedAccountId = accounts.first.id;
            }
          });
        }
      });
    }

    final methodsStream = DataManager.watchPaymentMethods();
    if (methodsStream != null) {
      _paymentMethodsSubscription = methodsStream.listen((methods) {
        if (mounted) {
          setState(() {
            _paymentMethods = methods;
            if (_selectedPaymentMethodId == null && methods.isNotEmpty) {
              _selectedPaymentMethodId = methods.first.id;
            }
          });
        }
      });
    }

    final cardsStream = DataManager.watchCreditCards();
    if (cardsStream != null) {
      _creditCardsSubscription = cardsStream.listen((cards) {
        if (mounted) {
          setState(() {
            _creditCards = cards;
          });
        }
      });
    }
  }

  void _updateCategoryForType() {
    final filteredCategories = _categories
        .where((c) => c.type == _type)
        .toList();
    if (filteredCategories.isNotEmpty) {
      _category = filteredCategories.first.name;
    } else {
      _category = _categories.isNotEmpty ? _categories.first.name : 'Other';
    }
    _pruneAdditionalCategories();
  }

  // A tag with the category's own name would say nothing.
  void _pruneAdditionalCategories() {
    _additionalCategories = _additionalCategories
        .where((tag) => tag != _category)
        .toList();
  }

  List<Category> _getUniqueCategories(String type) {
    final seen = <String>{};
    return _categories
        .where((c) => c.type == type)
        .where((c) => seen.add(c.name))
        .toList();
  }

  String _normalizedCategoryName(String name) {
    final normalized = name.trim().toLowerCase();
    return normalized == 'others' ? 'other' : normalized;
  }

  String? _categoryValueForType(String type) {
    final categories = _getUniqueCategories(type);
    final exactMatches = categories.where((c) => c.name == _category).toList();
    if (exactMatches.length == 1) return exactMatches.first.name;

    final normalizedCategory = _normalizedCategoryName(_category);
    final normalizedMatches = categories
        .where((c) => _normalizedCategoryName(c.name) == normalizedCategory)
        .toList();
    if (normalizedMatches.length == 1) return normalizedMatches.first.name;

    return null;
  }

  // Opens the quick-add dialog, persists the new category and makes it the
  // primary one. Always triggers a rebuild so the
  // primary-category dropdown (which only resyncs when its `initialValue`
  // actually changes) reverts cleanly if the dialog was cancelled.
  Future<void> _addCategoryInline() async {
    final newCategory = await showQuickAddCategoryDialog(
      context,
      type: _type,
      existingNames: _categories
          .where((c) => c.type == _type)
          .map((c) => c.name)
          .toList(),
    );
    setState(() {
      if (newCategory != null) {
        _categories.add(newCategory);
        _category = newCategory.name;
        _pruneAdditionalCategories();
      }
    });
  }

  Future<void> _loadData() async {
    final accounts = await DataManager.getAccounts();
    final methods = await DataManager.getPaymentMethods();
    final cards = await DataManager.getCreditCards();
    final loans = await DataManager.getLoans();
    if (mounted) {
      setState(() {
        _accounts = accounts;
        _paymentMethods = methods;
        _creditCards = cards;
        _loans = loans;
        if (accounts.isNotEmpty) {
          _selectedAccountId = accounts.first.id;
        }
        if (methods.isNotEmpty) {
          _selectedPaymentMethodId = methods.first.id;
        }
      });
    }
  }

  Widget _buildDateTimeRow() => _DateTimePickerRow(
    date: _date,
    onChanged: (d) => setState(() => _date = d),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Add Transaction'),
        elevation: 0,
        flexibleSpace: Container(
          decoration: BoxDecoration(gradient: HeaderColors.gradientOf(context)),
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          // Keeps every field built, so validate() checks scrolled-off ones.
          cacheExtent: 10000,
          padding: const EdgeInsets.all(16),
          children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'expense', label: Text('Expense')),
                ButtonSegment(value: 'income', label: Text('Income')),
                ButtonSegment(value: 'transfer', label: Text('Transfer')),
              ],
              selected: {_type},
              onSelectionChanged: (v) {
                setState(() {
                  _type = v.first;
                  if (_type != 'transfer') {
                    _toAccountId = null;
                  }
                  _updateCategoryForType();
                });
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _titleCtrl,
              decoration: const InputDecoration(
                labelText: 'Title',
                border: OutlineInputBorder(),
              ),
              validator: (v) => v?.isEmpty ?? true ? 'Required' : null,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _amountCtrl,
              decoration: InputDecoration(
                labelText: 'Amount',
                border: const OutlineInputBorder(),
                prefixText: widget.currency,
              ),
              keyboardType: TextInputType.number,
              validator: validateAmount,
            ),
            const SizedBox(height: 16),
            if (_type != 'transfer')
              DropdownButtonFormField<String>(
                initialValue: _categoryValueForType(_type),
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Category',
                  border: OutlineInputBorder(),
                ),
                selectedItemBuilder: (context) => [
                  ..._getUniqueCategories(
                    _type,
                  ).map((c) => Text(c.name, overflow: TextOverflow.ellipsis)),
                  const Text('Add New Category'),
                ],
                items: [
                  ..._getUniqueCategories(_type).map(
                    (c) => DropdownMenuItem(
                      value: c.name,
                      child: Row(
                        children: [
                          Icon(c.iconData, size: 20, color: c.colorData),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              c.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  DropdownMenuItem(
                    value: _kAddCategoryValue,
                    child: Row(
                      children: [
                        Icon(
                          Icons.add_circle_outline,
                          size: 20,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Add New Category',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                onChanged: (v) async {
                  if (v == _kAddCategoryValue) {
                    await _addCategoryInline();
                    return;
                  }
                  setState(() {
                    _category = v!;
                    _pruneAdditionalCategories();
                  });
                },
              ),
            if (_type != 'transfer') const SizedBox(height: 16),
            if (_type != 'transfer')
              TagPicker(
                category: _categoryValueForType(_type) ?? _category,
                selected: _additionalCategories,
                onChanged: (v) => setState(() => _additionalCategories = v),
              ),
            if (_type != 'transfer') const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue:
                  _accounts.any((a) => a.id == _selectedAccountId) ||
                      _creditCards.any(
                        (c) => 'card_${c.id}' == _selectedAccountId,
                      ) ||
                      _loans.any((l) => 'loan_${l.id}' == _selectedAccountId)
                  ? _selectedAccountId
                  : null,
              decoration: InputDecoration(
                labelText: _type == 'transfer'
                    ? 'From Account'
                    : 'Account / Credit Card / Loan',
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.account_balance_wallet),
              ),
              isExpanded: true,
              items: [
                // Add accounts
                ..._accounts.map((a) {
                  final linkedCard = a.linkedCardId != null
                      ? _creditCards.firstWhere(
                          (c) => c.id == a.linkedCardId,
                          orElse: () => CreditCard(
                            id: '',
                            name: '',
                            creditLimit: 0,
                            dueDate: DateTime.now(),
                          ),
                        )
                      : null;

                  return DropdownMenuItem(
                    value: a.id,
                    child: Row(
                      children: [
                        Icon(a.icon, size: 20, color: a.color),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            linkedCard != null && linkedCard.id.isNotEmpty
                                ? '${a.name}  ·  ${linkedCard.name}'
                                : a.name,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  );
                }),
                // Add credit cards (active only)
                ..._creditCards
                    .where(
                      (card) =>
                          card.outstanding < card.creditLimit ||
                          'card_${card.id}' == _selectedAccountId,
                    )
                    .map((card) {
                      return DropdownMenuItem(
                        value: 'card_${card.id}',
                        child: Row(
                          children: [
                            const Icon(
                              Icons.credit_card,
                              size: 20,
                              color: Color(0xFF9C27B0),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                card.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                // Add loans (active only)
                ..._loans.where((loan) => loan.status == 'active').map((loan) {
                  return DropdownMenuItem(
                    value: 'loan_${loan.id}',
                    child: Row(
                      children: [
                        const Icon(
                          Icons.account_balance,
                          size: 20,
                          color: Color(0xFFFF9800),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            loan.name,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ],
              onChanged: (v) => setState(() => _selectedAccountId = v),
              validator: (v) => v == null
                  ? _type == 'transfer'
                        ? 'Please select source account'
                        : 'Please select an account, credit card, or loan'
                  : null,
            ),
            const SizedBox(height: 16),
            if (_type == 'transfer')
              DropdownButtonFormField<String>(
                initialValue:
                    _toAccountId != _selectedAccountId &&
                        (_accounts.any((a) => a.id == _toAccountId) ||
                            _creditCards.any(
                              (c) => 'card_${c.id}' == _toAccountId,
                            ) ||
                            _loans.any(
                              (l) =>
                                  l.status == 'active' &&
                                  'loan_${l.id}' == _toAccountId,
                            ))
                    ? _toAccountId
                    : null,
                decoration: const InputDecoration(
                  labelText: 'To Account / Card / Loan',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.account_balance_wallet),
                ),
                isExpanded: true,
                items: [
                  // Add regular accounts
                  ..._accounts.where((a) => a.id != _selectedAccountId).map((
                    a,
                  ) {
                    final linkedCard = a.linkedCardId != null
                        ? _creditCards.firstWhere(
                            (c) => c.id == a.linkedCardId,
                            orElse: () => CreditCard(
                              id: '',
                              name: '',
                              creditLimit: 0,
                              dueDate: DateTime.now(),
                            ),
                          )
                        : null;

                    return DropdownMenuItem(
                      value: a.id,
                      child: Row(
                        children: [
                          Icon(a.icon, size: 20, color: a.color),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(a.name, overflow: TextOverflow.ellipsis),
                                if (linkedCard != null &&
                                    linkedCard.id.isNotEmpty)
                                  Text(
                                    linkedCard.name,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurface
                                          .withValues(alpha: 0.6),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                  // Transferring to a card pays its bill
                  ..._creditCards
                      .where((c) => 'card_${c.id}' != _selectedAccountId)
                      .map(
                        (card) => DropdownMenuItem(
                          value: 'card_${card.id}',
                          child: Row(
                            children: [
                              const Icon(
                                Icons.credit_card,
                                size: 20,
                                color: Color(0xFF9C27B0),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  card.name,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  // Add loans (active only)
                  ..._loans.where((loan) => loan.status == 'active').map((
                    loan,
                  ) {
                    return DropdownMenuItem(
                      value: 'loan_${loan.id}',
                      child: Row(
                        children: [
                          const Icon(
                            Icons.account_balance,
                            size: 20,
                            color: Color(0xFFFF9800),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              loan.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
                onChanged: (v) => setState(() => _toAccountId = v),
                validator: (v) => _type == 'transfer' && v == null
                    ? 'Please select where the money goes'
                    : null,
              ),
            if (_type == 'transfer') const SizedBox(height: 16),
            if (_type != 'transfer')
              DropdownButtonFormField<String?>(
                initialValue:
                    _paymentMethods.any((m) => m.id == _selectedPaymentMethodId)
                    ? _selectedPaymentMethodId
                    : null,
                decoration: const InputDecoration(
                  labelText: 'Payment Method (Optional)',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.payment),
                ),
                items: _paymentMethods
                    .map(
                      (m) => DropdownMenuItem(value: m.id, child: Text(m.name)),
                    )
                    .toList(),
                onChanged: (v) => setState(() {
                  _selectedPaymentMethodId = v;
                  // Paying with a credit card is spending from that card.
                  final cardId = _paymentMethods
                      .where((m) => m.id == v)
                      .firstOrNull
                      ?.linkedCreditCardId;
                  if (_creditCards.any((c) => c.id == cardId)) {
                    _selectedAccountId = 'card_$cardId';
                  }
                }),
              ),
            if (_type != 'transfer') const SizedBox(height: 16),
            _buildDateTimeRow(),
            const SizedBox(height: 16),
            TextFormField(
              controller: _notesCtrl,
              decoration: const InputDecoration(
                labelText: 'Notes (Optional)',
                border: OutlineInputBorder(),
              ),
              maxLines: 3,
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _save,
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.all(16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                elevation: 0,
              ),
              child: const Text(
                'Add Transaction',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Not saved yet. Fill in the fields marked in red.'),
          ),
        );
      return;
    }

    final amount = double.parse(_amountCtrl.text);

    // Get UPI ID from selected payment method if it's a UPI payment
    String? upiId;
    if (_selectedPaymentMethodId != null && _paymentMethods.isNotEmpty) {
      final paymentMethod = _paymentMethods.firstWhere(
        (m) => m.id == _selectedPaymentMethodId,
        orElse: () => PaymentMethod(id: '', name: '', type: 'cash'),
      );
      if (paymentMethod.type == 'upi' && paymentMethod.id.isNotEmpty) {
        upiId = paymentMethod.upiId;
      }
    }

    final transaction = Transaction(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      description: _titleCtrl.text,
      amount: amount,
      category: _type == 'transfer'
          ? 'Transfer'
          : (_categoryValueForType(_type) ?? _category),
      type: _type,
      date: _date,
      upiId: upiId,
      notes: _notesCtrl.text.isEmpty ? null : _notesCtrl.text,
      accountId: _selectedAccountId,
      paymentMethodId: _type != 'transfer' ? _selectedPaymentMethodId : null,
      toAccountId: _type == 'transfer' ? _toAccountId : null,
      additionalCategories: _type == 'transfer' ? null : _additionalCategories,
    );

    await DataManager.saveTransaction(transaction);

    await TransactionBalanceService.update(added: [transaction]);

    if (mounted) Navigator.pop(context);
  }
}

class EditTransactionScreen extends StatefulWidget {
  final Transaction transaction;
  final List<Category> categories;
  final String currency;

  const EditTransactionScreen({
    super.key,
    required this.transaction,
    required this.categories,
    required this.currency,
  });

  @override
  State<EditTransactionScreen> createState() => _EditTransactionScreenState();
}

class _EditTransactionScreenState extends State<EditTransactionScreen> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _titleCtrl;
  late TextEditingController _amountCtrl;
  late TextEditingController _notesCtrl;
  late String _type;
  late String _category;
  late List<String> _additionalCategories;
  // Mutable copy of widget.categories so a category added inline (via the
  // "Add New Category" flow) shows up immediately without leaving this screen.
  late List<Category> _categories;
  late DateTime _date;
  List<Account> _accounts = [];
  String? _selectedAccountId;
  String? _toAccountId; // For transfers
  List<PaymentMethod> _paymentMethods = [];
  String? _selectedPaymentMethodId;
  List<CreditCard> _creditCards = [];
  List<Loan> _loans = [];

  StreamSubscription<List<Account>>? _accountsSubscription;
  StreamSubscription<List<PaymentMethod>>? _paymentMethodsSubscription;
  StreamSubscription<List<CreditCard>>? _creditCardsSubscription;
  StreamSubscription<List<Loan>>? _loansSubscription;

  @override
  void initState() {
    super.initState();
    _categories = List<Category>.from(widget.categories);
    _titleCtrl = TextEditingController(text: widget.transaction.title);
    _amountCtrl = TextEditingController(
      text: editableNumber(widget.transaction.amount),
    );
    _notesCtrl = TextEditingController(text: widget.transaction.notes ?? '');
    _type = widget.transaction.type;
    _category = widget.transaction.category;
    _additionalCategories = List<String>.from(
      widget.transaction.additionalCategories,
    );
    _date = widget.transaction.date;
    _selectedAccountId = widget.transaction.accountId;
    _selectedPaymentMethodId = widget.transaction.paymentMethodId;
    _toAccountId = widget.transaction.toAccountId;
    _loadData();
    _setupRealtimeListeners();
  }

  @override
  void dispose() {
    _accountsSubscription?.cancel();
    _paymentMethodsSubscription?.cancel();
    _creditCardsSubscription?.cancel();
    _loansSubscription?.cancel();
    super.dispose();
  }

  void _setupRealtimeListeners() {
    final accountsStream = DataManager.watchAccounts();
    if (accountsStream != null) {
      _accountsSubscription = accountsStream.listen((accounts) {
        if (mounted) {
          setState(() {
            _accounts = accounts;
          });
        }
      });
    }

    final methodsStream = DataManager.watchPaymentMethods();
    if (methodsStream != null) {
      _paymentMethodsSubscription = methodsStream.listen((methods) {
        if (mounted) {
          setState(() {
            _paymentMethods = methods;
          });
        }
      });
    }

    final cardsStream = DataManager.watchCreditCards();
    if (cardsStream != null) {
      _creditCardsSubscription = cardsStream.listen((cards) {
        if (mounted) {
          setState(() {
            _creditCards = cards;
          });
        }
      });
    }

    final loansStream = DataManager.watchLoans();
    if (loansStream != null) {
      _loansSubscription = loansStream.listen((loans) {
        if (mounted) {
          setState(() {
            _loans = loans;
          });
        }
      });
    }
  }

  void _updateCategoryForType() {
    // Don't guess for one the user hasn't sorted yet.
    if (_category == kUncategorized) {
      _pruneAdditionalCategories();
      return;
    }
    final filteredCategories = _categories
        .where((c) => c.type == _type)
        .toList();
    if (filteredCategories.isNotEmpty) {
      // Check if current category matches the type
      final currentCategory = _categories
          .where(
            (c) =>
                _normalizedCategoryName(c.name) ==
                _normalizedCategoryName(_category),
          )
          .firstOrNull;
      if (currentCategory == null || currentCategory.type != _type) {
        _category = filteredCategories.first.name;
      }
    }
    _pruneAdditionalCategories();
  }

  // A tag with the category's own name would say nothing.
  void _pruneAdditionalCategories() {
    _additionalCategories = _additionalCategories
        .where((tag) => tag != _category)
        .toList();
  }

  List<Category> _getUniqueCategories(String type) {
    final seen = <String>{};
    return _categories
        .where((c) => c.type == type)
        .where((c) => seen.add(c.name))
        .toList();
  }

  String _normalizedCategoryName(String name) {
    final normalized = name.trim().toLowerCase();
    return normalized == 'others' ? 'other' : normalized;
  }

  String? _categoryValueForType(String type) {
    final categories = _getUniqueCategories(type);
    final exactMatches = categories.where((c) => c.name == _category).toList();
    if (exactMatches.length == 1) return exactMatches.first.name;

    final normalizedCategory = _normalizedCategoryName(_category);
    final normalizedMatches = categories
        .where((c) => _normalizedCategoryName(c.name) == normalizedCategory)
        .toList();
    if (normalizedMatches.length == 1) return normalizedMatches.first.name;

    return null;
  }

  // Opens the quick-add dialog, persists the new category and makes it the
  // primary one. Always triggers a rebuild so the
  // primary-category dropdown (which only resyncs when its `initialValue`
  // actually changes) reverts cleanly if the dialog was cancelled.
  Future<void> _addCategoryInline() async {
    final newCategory = await showQuickAddCategoryDialog(
      context,
      type: _type,
      existingNames: _categories
          .where((c) => c.type == _type)
          .map((c) => c.name)
          .toList(),
    );
    setState(() {
      if (newCategory != null) {
        _categories.add(newCategory);
        _category = newCategory.name;
        _pruneAdditionalCategories();
      }
    });
  }

  Future<void> _loadData() async {
    final results = await Future.wait([
      DataManager.getAccounts(),
      DataManager.getPaymentMethods(),
      DataManager.getCreditCards(),
      DataManager.getLoans(),
    ]);
    if (mounted) {
      setState(() {
        _accounts = results[0] as List<Account>;
        _paymentMethods = results[1] as List<PaymentMethod>;
        _creditCards = results[2] as List<CreditCard>;
        _loans = results[3] as List<Loan>;
      });
    }
  }

  Widget _buildDateTimeRow() => _DateTimePickerRow(
    date: _date,
    onChanged: (d) => setState(() => _date = d),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Edit Transaction'),
        elevation: 0,
        flexibleSpace: Container(
          decoration: BoxDecoration(gradient: HeaderColors.gradientOf(context)),
        ),
        actions: [
          IconButton(icon: const Icon(Icons.delete), onPressed: _delete),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          // Keeps every field built, so validate() checks scrolled-off ones.
          cacheExtent: 10000,
          padding: const EdgeInsets.all(16),
          children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'expense', label: Text('Expense')),
                ButtonSegment(value: 'income', label: Text('Income')),
                ButtonSegment(value: 'transfer', label: Text('Transfer')),
              ],
              selected: {_type},
              onSelectionChanged: (v) {
                setState(() {
                  _type = v.first;
                  if (_type != 'transfer') {
                    _toAccountId = null;
                  }
                  _updateCategoryForType();
                });
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _titleCtrl,
              decoration: const InputDecoration(
                labelText: 'Title',
                border: OutlineInputBorder(),
              ),
              validator: (v) => v?.isEmpty ?? true ? 'Required' : null,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _amountCtrl,
              decoration: InputDecoration(
                labelText: 'Amount',
                border: const OutlineInputBorder(),
                prefixText: widget.currency,
              ),
              keyboardType: TextInputType.number,
              validator: validateAmount,
            ),
            const SizedBox(height: 16),
            if (_type != 'transfer')
              DropdownButtonFormField<String>(
                initialValue: _categoryValueForType(_type),
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Category',
                  hintText: 'Choose a category',
                  border: OutlineInputBorder(),
                ),
                selectedItemBuilder: (context) => [
                  ..._getUniqueCategories(
                    _type,
                  ).map((c) => Text(c.name, overflow: TextOverflow.ellipsis)),
                  const Text('Add New Category'),
                ],
                items: [
                  ..._getUniqueCategories(_type).map(
                    (c) => DropdownMenuItem(
                      value: c.name,
                      child: Row(
                        children: [
                          Icon(c.iconData, size: 20, color: c.colorData),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              c.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  DropdownMenuItem(
                    value: _kAddCategoryValue,
                    child: Row(
                      children: [
                        Icon(
                          Icons.add_circle_outline,
                          size: 20,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Add New Category',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                onChanged: (v) async {
                  if (v == _kAddCategoryValue) {
                    await _addCategoryInline();
                    return;
                  }
                  setState(() {
                    _category = v!;
                    _pruneAdditionalCategories();
                  });
                },
              ),
            if (_type != 'transfer') const SizedBox(height: 16),
            if (_type != 'transfer')
              TagPicker(
                category: _categoryValueForType(_type) ?? _category,
                selected: _additionalCategories,
                onChanged: (v) => setState(() => _additionalCategories = v),
              ),
            if (_type != 'transfer') const SizedBox(height: 16),
            DropdownButtonFormField<String?>(
              initialValue:
                  _accounts.any((a) => a.id == _selectedAccountId) ||
                      _creditCards.any(
                        (c) => 'card_${c.id}' == _selectedAccountId,
                      ) ||
                      _loans.any((l) => 'loan_${l.id}' == _selectedAccountId)
                  ? _selectedAccountId
                  : null,
              decoration: const InputDecoration(
                labelText: 'Account / Credit Card / Loan',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.account_balance_wallet),
              ),
              isExpanded: true,
              items: [
                // Add accounts
                ..._accounts.map((a) {
                  final linkedCard = a.linkedCardId != null
                      ? _creditCards.firstWhere(
                          (c) => c.id == a.linkedCardId,
                          orElse: () => CreditCard(
                            id: '',
                            name: '',
                            creditLimit: 0,
                            dueDate: DateTime.now(),
                          ),
                        )
                      : null;

                  return DropdownMenuItem(
                    value: a.id,
                    child: Row(
                      children: [
                        Icon(a.icon, size: 20, color: a.color),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            linkedCard != null && linkedCard.id.isNotEmpty
                                ? '${a.name}  ·  ${linkedCard.name}'
                                : a.name,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  );
                }),
                // Add credit cards (active only)
                ..._creditCards
                    .where(
                      (card) =>
                          card.outstanding < card.creditLimit ||
                          'card_${card.id}' == _selectedAccountId,
                    )
                    .map((card) {
                      return DropdownMenuItem(
                        value: 'card_${card.id}',
                        child: Row(
                          children: [
                            const Icon(
                              Icons.credit_card,
                              size: 20,
                              color: Color(0xFF9C27B0),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                card.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                // Add loans (active only)
                ..._loans.where((loan) => loan.status == 'active').map((loan) {
                  return DropdownMenuItem(
                    value: 'loan_${loan.id}',
                    child: Row(
                      children: [
                        const Icon(
                          Icons.account_balance,
                          size: 20,
                          color: Color(0xFFFF9800),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            loan.name,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ],
              onChanged: (v) => setState(() => _selectedAccountId = v),
              // Imported transactions may have no account; other details can
              // still be changed without choosing one.
              validator: (v) =>
                  v == null &&
                      (_type == 'transfer' ||
                          widget.transaction.accountId != null)
                  ? _type == 'transfer'
                        ? 'Please select source account'
                        : 'Please select an account, credit card, or loan'
                  : null,
            ),
            const SizedBox(height: 16),
            if (_type == 'transfer')
              DropdownButtonFormField<String?>(
                initialValue:
                    _toAccountId != _selectedAccountId &&
                        (_accounts.any((a) => a.id == _toAccountId) ||
                            _creditCards.any(
                              (c) => 'card_${c.id}' == _toAccountId,
                            ) ||
                            _loans.any(
                              (l) =>
                                  l.status == 'active' &&
                                  'loan_${l.id}' == _toAccountId,
                            ))
                    ? _toAccountId
                    : null,
                decoration: const InputDecoration(
                  labelText: 'To Account / Card / Loan',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.account_balance_wallet),
                ),
                isExpanded: true,
                items: [
                  // Add regular accounts
                  ..._accounts.where((a) => a.id != _selectedAccountId).map((
                    a,
                  ) {
                    final linkedCard = a.linkedCardId != null
                        ? _creditCards.firstWhere(
                            (c) => c.id == a.linkedCardId,
                            orElse: () => CreditCard(
                              id: '',
                              name: '',
                              creditLimit: 0,
                              dueDate: DateTime.now(),
                            ),
                          )
                        : null;

                    return DropdownMenuItem(
                      value: a.id,
                      child: Row(
                        children: [
                          Icon(a.icon, size: 20, color: a.color),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(a.name, overflow: TextOverflow.ellipsis),
                                if (linkedCard != null &&
                                    linkedCard.id.isNotEmpty)
                                  Text(
                                    linkedCard.name,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurface
                                          .withValues(alpha: 0.6),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                  // Transferring to a card pays its bill
                  ..._creditCards
                      .where((c) => 'card_${c.id}' != _selectedAccountId)
                      .map(
                        (card) => DropdownMenuItem(
                          value: 'card_${card.id}',
                          child: Row(
                            children: [
                              const Icon(
                                Icons.credit_card,
                                size: 20,
                                color: Color(0xFF9C27B0),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  card.name,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  // Add loans (active only)
                  ..._loans.where((loan) => loan.status == 'active').map((
                    loan,
                  ) {
                    return DropdownMenuItem(
                      value: 'loan_${loan.id}',
                      child: Row(
                        children: [
                          const Icon(
                            Icons.account_balance,
                            size: 20,
                            color: Color(0xFFFF9800),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              loan.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
                onChanged: (v) => setState(() => _toAccountId = v),
                validator: (v) => _type == 'transfer' && v == null
                    ? 'Please select where the money goes'
                    : null,
              ),
            if (_type == 'transfer') const SizedBox(height: 16),
            if (_type != 'transfer')
              DropdownButtonFormField<String?>(
                initialValue:
                    _paymentMethods.any((m) => m.id == _selectedPaymentMethodId)
                    ? _selectedPaymentMethodId
                    : null,
                decoration: const InputDecoration(
                  labelText: 'Payment Method',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.payment),
                ),
                items: _paymentMethods
                    .map(
                      (m) => DropdownMenuItem(
                        value: m.id,
                        child: Text(m.name, overflow: TextOverflow.ellipsis),
                      ),
                    )
                    .toList(),
                onChanged: (v) => setState(() {
                  _selectedPaymentMethodId = v;
                  // Paying with a credit card is spending from that card.
                  final cardId = _paymentMethods
                      .where((m) => m.id == v)
                      .firstOrNull
                      ?.linkedCreditCardId;
                  if (_creditCards.any((c) => c.id == cardId)) {
                    _selectedAccountId = 'card_$cardId';
                  }
                }),
              ),
            if (_type != 'transfer') const SizedBox(height: 16),
            _buildDateTimeRow(),
            const SizedBox(height: 16),
            TextFormField(
              controller: _notesCtrl,
              decoration: const InputDecoration(
                labelText: 'Notes (Optional)',
                border: OutlineInputBorder(),
              ),
              maxLines: 3,
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _update,
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.all(16),
              ),
              child: const Text(
                'Update Transaction',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _update() async {
    if (!_formKey.currentState!.validate()) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Not saved yet. Fill in the fields marked in red.'),
          ),
        );
      return;
    }

    final newAmount = double.parse(_amountCtrl.text);

    // Get UPI ID from selected payment method if it's a UPI payment
    String? upiId;
    if (_selectedPaymentMethodId != null && _paymentMethods.isNotEmpty) {
      final paymentMethod = _paymentMethods.firstWhere(
        (m) => m.id == _selectedPaymentMethodId,
        orElse: () => PaymentMethod(id: '', name: '', type: 'cash'),
      );
      if (paymentMethod.type == 'upi' && paymentMethod.id.isNotEmpty) {
        upiId = paymentMethod.upiId;
      }
    }

    final updated = Transaction(
      id: widget.transaction.id,
      description: _titleCtrl.text,
      amount: newAmount,
      category: _type == 'transfer'
          ? 'Transfer'
          : (_categoryValueForType(_type) ?? _category),
      type: _type,
      date: _date,
      createdAt: widget.transaction.createdAt,
      upiId: upiId,
      notes: _notesCtrl.text.isEmpty ? null : _notesCtrl.text,
      accountId: _selectedAccountId,
      paymentMethodId: _type != 'transfer' ? _selectedPaymentMethodId : null,
      toAccountId: _type == 'transfer' ? _toAccountId : null,
      additionalCategories: _type == 'transfer' ? null : _additionalCategories,
      profileId: widget.transaction.profileId,
      groupId: widget.transaction.groupId,
    );

    await DataManager.saveTransaction(updated);
    await TransactionBalanceService.update(
      removed: [widget.transaction],
      added: [updated],
    );

    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Transaction updated')));
      Navigator.pop(context);
    }
  }

  Future<void> _delete() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Transaction'),
        content: const Text('Are you sure?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              'Delete',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await DataManager.deleteTransaction(widget.transaction.id);
      await TransactionBalanceService.update(removed: [widget.transaction]);
      if (mounted) Navigator.pop(context);
    }
  }
}

// ── Shared Date + Time picker row ─────────────────────────────────────────────

class _DateTimePickerRow extends StatelessWidget {
  final DateTime date;
  final ValueChanged<DateTime> onChanged;

  const _DateTimePickerRow({required this.date, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        // Date
        Expanded(
          child: _PickerTile(
            icon: Icons.calendar_today,
            label: 'Date',
            value: DateFormat('dd MMM yyyy').format(date),
            color: cs.primary,
            onTap: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: date,
                firstDate: DateTime(2000),
                lastDate: DateTime(DateTime.now().year + 10),
              );
              if (picked != null) {
                // Keep the existing time component
                onChanged(
                  DateTime(
                    picked.year,
                    picked.month,
                    picked.day,
                    date.hour,
                    date.minute,
                  ),
                );
              }
            },
          ),
        ),
        const SizedBox(width: 12),
        // Time
        Expanded(
          child: _PickerTile(
            icon: Icons.access_time,
            label: 'Time',
            value: DateFormat('hh:mm a').format(date),
            color: cs.secondary,
            onTap: () async {
              final picked = await showTimePicker(
                context: context,
                initialTime: TimeOfDay.fromDateTime(date),
              );
              if (picked != null) {
                // Keep the existing date component
                onChanged(
                  DateTime(
                    date.year,
                    date.month,
                    date.day,
                    picked.hour,
                    picked.minute,
                  ),
                );
              }
            },
          ),
        ),
      ],
    );
  }
}

class _PickerTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color color;
  final VoidCallback onTap;

  const _PickerTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: cs.outlineVariant),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 11,
                      color: cs.onSurface.withValues(alpha: 0.55),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    value,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Sentinel value for the "Add New Category" entry injected into the primary
// Category dropdown. Never collides with a real category name.
const _kAddCategoryValue = ' __add_category__';

// ── Quick-add category dialog ────────────────────────────────────────────
//
// Lets the user create a new category without leaving the transaction form.
// Kept intentionally lighter than the full AddCategoryScreen (name + a
// curated set of icons/colors, no budget limit) since it's meant for a fast
// "oh, I need a category for this" moment mid-entry.

/// Firestore doesn't confirm a save while offline, so don't wait forever.
Future<void> _saveNewCategory(Category category) =>
    DataManager.addCategory(category).timeout(const Duration(seconds: 15));

/// A dialog, because a snackbar would be hidden behind the open sheet.
void _showSaveError(BuildContext context) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: const Text("Couldn't create it"),
    content: const Text('Check your connection and try again.'),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('OK'),
      ),
    ],
  ),
);

Future<Category?> showQuickAddCategoryDialog(
  BuildContext context, {
  required String type,
  required List<String> existingNames,
  String initialName = '',
}) {
  return showDialog<Category>(
    context: context,
    builder: (context) => _QuickAddCategoryDialog(
      type: type,
      existingNames: existingNames,
      initialName: initialName,
    ),
  );
}

class _QuickAddCategoryDialog extends StatefulWidget {
  final String type;
  final List<String> existingNames;
  final String initialName;

  const _QuickAddCategoryDialog({
    required this.type,
    required this.existingNames,
    this.initialName = '',
  });

  @override
  State<_QuickAddCategoryDialog> createState() =>
      _QuickAddCategoryDialogState();
}

class _QuickAddCategoryDialogState extends State<_QuickAddCategoryDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _nameCtrl = TextEditingController(text: widget.initialName);
  late IconData _selectedIcon = _kQuickCategoryIcons.first.icon;
  late String _selectedIconName = _kQuickCategoryIcons.first.name;
  Color _selectedColor = _kQuickCategoryColors.first;
  bool _saving = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  String? _validateName(String? v) {
    final name = v?.trim() ?? '';
    if (name.isEmpty) return 'Required';
    final normalized = name.toLowerCase();
    final isDuplicate = widget.existingNames.any(
      (n) => n.toLowerCase() == normalized,
    );
    if (isDuplicate) return 'A category with this name already exists';
    return null;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

    final colorHex =
        '#${(_selectedColor.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
    final category = Category(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      name: _nameCtrl.text.trim(),
      icon: _selectedIconName,
      color: colorHex,
      type: widget.type,
      iconCode: _selectedIcon.codePoint,
      colorValue: _selectedColor.toARGB32(),
      createdAt: DateTime.now(),
    );

    try {
      await _saveNewCategory(category);
      if (mounted) Navigator.pop(context, category);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showSaveError(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(
        'New ${widget.type == 'income' ? 'Income' : 'Expense'} Category',
      ),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextFormField(
                controller: _nameCtrl,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Category Name',
                  border: OutlineInputBorder(),
                ),
                validator: _validateName,
              ),
              const SizedBox(height: 16),
              Text(
                'Icon',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: cs.onSurface.withValues(alpha: 0.7),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _kQuickCategoryIcons.map((def) {
                  final selected = _selectedIconName == def.name;
                  return GestureDetector(
                    onTap: () => setState(() {
                      _selectedIcon = def.icon;
                      _selectedIconName = def.name;
                    }),
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: selected
                            ? _selectedColor
                            : _selectedColor.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        def.icon,
                        size: 20,
                        color: selected ? Colors.white : _selectedColor,
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              Text(
                'Color',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: cs.onSurface.withValues(alpha: 0.7),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _kQuickCategoryColors.map((color) {
                  final selected =
                      _selectedColor.toARGB32() == color.toARGB32();
                  return GestureDetector(
                    onTap: () => setState(() => _selectedColor = color),
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: selected ? cs.onSurface : Colors.transparent,
                          width: 2.5,
                        ),
                      ),
                      child: selected
                          ? const Icon(
                              Icons.check,
                              color: Colors.white,
                              size: 16,
                            )
                          : null,
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Add'),
        ),
      ],
    );
  }
}

class _QuickIconDef {
  final IconData icon;
  final String name;
  const _QuickIconDef(this.icon, this.name);
}

// A curated subset of the icons already recognised by Category.iconData —
// enough variety for a quick add without the full icon-section browser.
const _kQuickCategoryIcons = <_QuickIconDef>[
  _QuickIconDef(Icons.category, 'Category'),
  _QuickIconDef(Icons.shopping_cart, 'ShoppingCart'),
  _QuickIconDef(Icons.restaurant, 'Restaurant'),
  _QuickIconDef(Icons.local_cafe, 'Cafe'),
  _QuickIconDef(Icons.home, 'Home'),
  _QuickIconDef(Icons.directions_car, 'Car'),
  _QuickIconDef(Icons.local_gas_station, 'GasStation'),
  _QuickIconDef(Icons.directions_bus, 'Bus'),
  _QuickIconDef(Icons.movie, 'Movie'),
  _QuickIconDef(Icons.sports_soccer, 'Sports'),
  _QuickIconDef(Icons.fitness_center, 'Fitness'),
  _QuickIconDef(Icons.medical_services, 'MedicalServices'),
  _QuickIconDef(Icons.school, 'School'),
  _QuickIconDef(Icons.flight, 'Flight'),
  _QuickIconDef(Icons.hotel, 'Hotel'),
  _QuickIconDef(Icons.phone_android, 'Mobile'),
  _QuickIconDef(Icons.wifi, 'Internet'),
  _QuickIconDef(Icons.electric_bolt, 'Electricity'),
  _QuickIconDef(Icons.water_drop, 'Water'),
  _QuickIconDef(Icons.pets, 'Pets'),
  _QuickIconDef(Icons.checkroom, 'Clothing'),
  _QuickIconDef(Icons.work, 'Work'),
  _QuickIconDef(Icons.savings, 'Savings'),
  _QuickIconDef(Icons.credit_card, 'CreditCard'),
  _QuickIconDef(Icons.receipt, 'Receipt'),
];

// Same palette used by the full category editor (categories_screens.dart),
// duplicated here so this dialog stays self-contained.
const _kQuickCategoryColors = <Color>[
  Color(0xFFE11D48), // Red
  Color(0xFFF97316), // Orange
  Color(0xFFF59E0B), // Amber
  Color(0xFFEAB308), // Yellow
  Color(0xFF84CC16), // Lime
  Color(0xFF22C55E), // Green
  Color(0xFF16A34A), // Emerald
  Color(0xFF14B8A6), // Teal
  Color(0xFF06B6D4), // Cyan
  Color(0xFF3B82F6), // Blue
  Color(0xFF6366F1), // Indigo
  Color(0xFF8B5CF6), // Violet
  Color(0xFFA855F7), // Purple
  Color(0xFFEC4899), // Pink
  Color(0xFFF43F5E), // Rose
  Color(0xFF78716C), // Warm Gray
  Color(0xFF6B7280), // Cool Gray
  Color(0xFF92400E), // Brown
  Color(0xFF065F46), // Dark Green
];
