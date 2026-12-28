import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../data/data_manager.dart';
import '../../models/models.dart';
import '../../services/transaction_balance_service.dart';
import '../../theme/app_colors.dart';
import '../../utils/copy_item.dart';
import '../../utils/transaction_filter.dart';
import '../../utils/uncategorized.dart';
import '../../utils/online_orders.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/online_store.dart';
import '../../utils/logos.dart';
import '../../widgets/details_sheet.dart';
import '../../widgets/logo_image.dart';
import '../../widgets/logo_picker.dart';
import '../../widgets/needs_category_banner.dart';
import '../../widgets/tag_picker.dart';
import '../../widgets/period_navigator.dart';
import '../../theme/app_customization.dart';
import '../../widgets/transaction_filter_bar.dart';
import '../../utils/form_validators.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/soft_panel.dart';
import '../../utils/money_format.dart';
import '../../utils/save_once.dart';
import 'transaction_details.dart';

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
  @override
  PeriodArea get periodArea => PeriodArea.transactions;

  TransactionFilter _filter = const TransactionFilter();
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
    final filtered = monthTransactions.where(_filter.matches).toList();

    // Sort by date+time (newest first); fall back to createdAt for ties
    // (e.g. older records saved at midnight with no time component).
    filtered.sort((a, b) {
      final byDate = b.date.compareTo(a.date);
      if (byDate != 0) return byDate;
      return b.createdAt.compareTo(a.createdAt);
    });
    final days = <List<Transaction>>[];
    for (final t in filtered) {
      if (days.isEmpty || !DateUtils.isSameDay(days.last.first.date, t.date)) {
        days.add([]);
      }
      days.last.add(t);
    }

    return Column(
      children: [
        PeriodNavigator(
          selected: period,
          onChanged: setPeriod,
          trailing: TransactionFilterButton(
            currency: widget.currency,
            filter: _filter,
            transactions: monthTransactions,
            onChanged: (f) => setState(() => _filter = f),
          ),
        ),
        ActiveFilterChips(
          filter: _filter,
          onChanged: (f) => setState(() => _filter = f),
        ),
        Expanded(
          child: ListView.builder(
            // Room for the Add button below the last entry.
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
            itemCount: days.isEmpty ? 2 : days.length + 1,
            itemBuilder: (context, i) => i == 0
                ? _summary(filtered)
                : days.isEmpty
                ? _empty()
                : _day(days[i - 1]),
          ),
        ),
      ],
    );
  }

  Widget _empty() => Padding(
    padding: const EdgeInsets.only(top: 24),
    child: !_filter.isActive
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
            onAction: () => setState(() => _filter = const TransactionFilter()),
          ),
  );

  static double _sum(Iterable<Transaction> list, String type) =>
      list.where((t) => t.type == type).fold(0, (sum, t) => sum + t.amount);

  Widget _summary(List<Transaction> shown) {
    final income = _sum(shown, 'income'), expense = _sum(shown, 'expense');
    return Column(
      children: [
        NeedsCategoryBanner(
          count: widget.transactions.where(needsCategory).length,
          currency: widget.currency,
          margin: const EdgeInsets.only(bottom: 12),
          onDone: widget.onChanged,
        ),
        GlassCard(
          label: 'Balance',
          count: '${shown.length} transaction${shown.length == 1 ? '' : 's'}',
          amount: formatMoney(income - expense, widget.currency),
          stats: [
            (
              'Income',
              formatMoney(income, widget.currency),
              AppColors.incomeDark,
            ),
            (
              'Expense',
              formatMoney(expense, widget.currency),
              AppColors.expenseDark,
            ),
          ],
        ),
        const SizedBox(height: 18),
      ],
    );
  }

  /// The transactions of one day, with what the day came to.
  Widget _day(List<Transaction> list) {
    final net = _sum(list, 'income') - _sum(list, 'expense');
    final style = fadedText(
      context,
      size: 12.5,
    ).copyWith(fontWeight: FontWeight.w700);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Row(
            children: [
              Expanded(child: Text(_dayName(list.first.date), style: style)),
              if (net != 0 && list.length > 1)
                Text(
                  formatMoney(net, widget.currency, decimals: 0),
                  style: style,
                ),
            ],
          ),
        ),
        SoftPanel(
          margin: const EdgeInsets.only(bottom: 18),
          child: Column(children: [for (final t in list) _row(t)]),
        ),
      ],
    );
  }

  Widget _row(Transaction t) {
    // A category can be deleted or renamed after it was used; show a neutral
    // icon then, not another category's.
    final category =
        widget.categories.where((c) => c.name == t.category).firstOrNull ??
        Category(id: '0', name: t.category, icon: 'Category', color: '#607D8B');
    final sources = MoneySources(
      accounts: _accounts,
      cards: _creditCards,
      loans: _loans,
      methods: _paymentMethods,
    );
    return TransactionRow(
      transaction: t,
      category: category,
      sources: sources,
      currency: widget.currency,
      onTap: () async {
        final changed = await openTransaction(
          context,
          t,
          category: category,
          categories: widget.categories,
          sources: sources,
          currency: widget.currency,
        );
        if (changed) widget.onChanged();
      },
    );
  }

  static String _dayName(DateTime date) {
    final today = DateUtils.dateOnly(DateTime.now());
    final day = DateUtils.dateOnly(date);
    return day == today
        ? 'Today'
        : day == DateTime(today.year, today.month, today.day - 1)
        ? 'Yesterday'
        : DateFormat('EEE, d MMM').format(date);
  }
}

DropdownMenuItem<String> _paymentMethodItem(
  PaymentMethod m,
  List<Account> accounts,
  List<CreditCard> cards,
) => DropdownMenuItem(
  value: m.id,
  child: Row(
    children: [
      BrandLogo.small(
        Brands.ofMethod(m, accounts: accounts, cards: cards),
        icon: m.icon,
        color: m.color,
      ),
      const SizedBox(width: 8),
      Expanded(child: Text(m.name, overflow: TextOverflow.ellipsis)),
    ],
  ),
);

/// A card in the account lists, with what can still be spent on it.
DropdownMenuItem<String> _creditCardItem(CreditCard card, String currency) =>
    DropdownMenuItem(
      value: 'card_${card.id}',
      child: Row(
        children: [
          BrandLogo.small(
            Brands.ofCard(card),
            icon: Icons.credit_card,
            color: const Color(0xFF9C27B0),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(card.name, overflow: TextOverflow.ellipsis)),
          const SizedBox(width: 8),
          Text(
            '${formatMoney(card.availableLimit, currency, decimals: 0)} left',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );

class AddTransactionScreen extends StatefulWidget {
  final List<Category> categories;
  final String currency;

  /// Fills in the title, and picks the expense category whose name contains
  /// [categoryHint] if there is one. Both can be changed in the form.
  final String? initialTitle, categoryHint;

  /// Fills the form in from this one, dated today.
  final Transaction? copyFrom;

  const AddTransactionScreen({
    super.key,
    required this.categories,
    required this.currency,
    this.initialTitle,
    this.categoryHint,
    this.copyFrom,
  });

  @override
  State<AddTransactionScreen> createState() => _AddTransactionScreenState();
}

class _AddTransactionScreenState extends State<AddTransactionScreen>
    with SaveOnce {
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

  /// On top of the EMI, when this pays a loan.
  late bool _extraPayment = widget.copyFrom?.extraPayment ?? false;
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
    if (widget.categoryHint case final hint?) _useCategoryLike(hint);
    final from = widget.copyFrom;
    if (from != null) {
      _type = from.type;
      _titleCtrl.text = from.description;
      _amountCtrl.text = editableNumber(from.amount);
      _notesCtrl.text = from.notes ?? '';
      if (from.type != 'transfer') _category = from.category;
      _categoryChosen = true;
      _additionalCategories = from.tags;
      _selectedAccountId = from.accountId;
      _toAccountId = from.toAccountId;
      _selectedPaymentMethodId = from.paymentMethodId;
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
            if (widget.copyFrom == null &&
                _selectedAccountId == null &&
                accounts.isNotEmpty) {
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
            if (widget.copyFrom == null &&
                _selectedPaymentMethodId == null &&
                methods.isNotEmpty) {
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
        .where((c) => c.isFor(_type))
        .toList();
    if (filteredCategories.isNotEmpty) {
      _category = filteredCategories.first.name;
    } else {
      _category = _categories.isNotEmpty ? _categories.first.name : 'Other';
    }
    _pruneAdditionalCategories();
  }

  /// Whether the user chose the category, which a store then leaves alone.
  bool _categoryChosen = false;

  void _useCategoryLike(String hint) {
    _category =
        _getUniqueCategories(
          _type,
        ).where((c) => c.name.toLowerCase().contains(hint)).firstOrNull?.name ??
        _category;
  }

  void _useCategoryOf(OnlineStore store) {
    if (_categoryChosen) return;
    setState(() {
      _useCategoryLike(store.kind.categoryHint);
      _pruneAdditionalCategories();
    });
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
        .where((c) => c.isFor(type))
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
          .where((c) => c.isFor(_type))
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

  /// The page this was opened from may have an older list.
  void _useCategories(List<Category> latest) {
    if (latest.isEmpty) return;
    _categories = latest;
    if (!_categoryChosen && _categoryValueForType(_type) == null) {
      _updateCategoryForType();
    }
  }

  Future<void> _loadData() async {
    final accounts = await DataManager.getAccounts();
    final methods = await DataManager.getPaymentMethods();
    final cards = await DataManager.getCreditCards();
    final loans = await DataManager.getLoans();
    final categories = await DataManager.getCategories();
    if (mounted) {
      setState(() {
        _useCategories(categories);
        _accounts = accounts;
        _paymentMethods = methods;
        _creditCards = cards;
        _loans = loans;
        if (widget.copyFrom != null) {
          // What it used may have been deleted, or be a closed loan.
          final usable = {
            for (final a in accounts) a.id,
            for (final c in cards) 'card_${c.id}',
            for (final l in loans)
              if (l.isActive) 'loan_${l.id}',
          };
          if (!usable.contains(_selectedAccountId)) _selectedAccountId = null;
          if (!usable.contains(_toAccountId)) _toAccountId = null;
          if (!methods.any((m) => m.id == _selectedPaymentMethodId)) {
            _selectedPaymentMethodId = null;
          }
          return;
        }
        if (accounts.isNotEmpty) {
          _selectedAccountId = accounts.first.id;
        }
        if (methods.isNotEmpty) {
          _selectedPaymentMethodId = methods.first.id;
        }
      });
    }
  }

  /// The loan this pays, if any.
  Loan? get _paidLoan {
    final id = Transaction.loanPaidBy(_type, _selectedAccountId, _toAccountId);
    return _loans.where((l) => 'loan_${l.id}' == id).firstOrNull;
  }

  String _suggestedTitle = '', _suggestedAmount = '';

  /// Fills in the EMI of the loan chosen, where nothing else was typed.
  void _suggestEmi() {
    final loan = _paidLoan;
    if (loan == null) return;
    if (_titleCtrl.text.isEmpty || _titleCtrl.text == _suggestedTitle) {
      _titleCtrl.text = _suggestedTitle = '${loan.name} EMI';
    }
    if (loan.emiAmount > 0 &&
        (_amountCtrl.text.isEmpty || _amountCtrl.text == _suggestedAmount)) {
      _amountCtrl.text = _suggestedAmount = editableNumber(loan.emiAmount);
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
        title: LogoTitle(
          widget.copyFrom == null ? 'Add Transaction' : 'Copy Transaction',
        ),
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
            if (_type != 'transfer') ...[
              OnlineOrderField(
                title: _titleCtrl,
                notes: _notesCtrl,
                onPicked: _useCategoryOf,
              ),
              const SizedBox(height: 16),
            ],
            TextFormField(
              controller: _titleCtrl,
              decoration: const InputDecoration(
                labelText: 'Title',
                border: OutlineInputBorder(),
              ),
              validator: (v) => v?.trim().isEmpty ?? true ? 'Required' : null,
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
                          CategoryLogo.small(c, size: 24),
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
                    _categoryChosen = true;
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
                        BrandLogo.small(
                          Brands.ofAccount(a),
                          icon: a.icon,
                          color: a.color,
                        ),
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
                // Credit cards, also when used up: a refund can still come in
                for (final card in _creditCards)
                  _creditCardItem(card, widget.currency),
                // Add loans (active only)
                ..._loans.where((loan) => loan.status == 'active').map((loan) {
                  return DropdownMenuItem(
                    value: 'loan_${loan.id}',
                    child: Row(
                      children: [
                        BrandLogo.small(
                          Brands.ofLoan(loan),
                          icon: Icons.account_balance,
                          color: const Color(0xFFFF9800),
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
              onChanged: (v) => setState(() {
                _selectedAccountId = v;
                _suggestEmi();
              }),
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
                          BrandLogo.small(
                            Brands.ofAccount(a),
                            icon: a.icon,
                            color: a.color,
                          ),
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
                      .map((card) => _creditCardItem(card, widget.currency)),
                  // Add loans (active only)
                  ..._loans.where((loan) => loan.status == 'active').map((
                    loan,
                  ) {
                    return DropdownMenuItem(
                      value: 'loan_${loan.id}',
                      child: Row(
                        children: [
                          BrandLogo.small(
                            Brands.ofLoan(loan),
                            icon: Icons.account_balance,
                            color: const Color(0xFFFF9800),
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
                onChanged: (v) => setState(() {
                  _toAccountId = v;
                  _suggestEmi();
                }),
                validator: (v) => _type == 'transfer' && v == null
                    ? 'Please select where the money goes'
                    : null,
              ),
            if (_type == 'transfer') const SizedBox(height: 16),
            if (_paidLoan != null) ...[
              _LoanPaymentOption(
                extra: _extraPayment,
                onChanged: (v) => setState(() => _extraPayment = v),
              ),
              const SizedBox(height: 16),
            ],
            if (_type != 'transfer')
              DropdownButtonFormField<String?>(
                isExpanded: true,
                initialValue:
                    _paymentMethods.any((m) => m.id == _selectedPaymentMethodId)
                    ? _selectedPaymentMethodId
                    : null,
                decoration: const InputDecoration(
                  labelText: 'Payment Method (Optional)',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.payment),
                ),
                items: [
                  for (final m in _paymentMethods)
                    _paymentMethodItem(m, _accounts, _creditCards),
                ],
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
              onPressed: () => saveOnce(_save),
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

  /// The same when saving is tried again, so it can't be added twice.
  final _id = DateTime.now().millisecondsSinceEpoch.toString();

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
      id: _id,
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
      extraPayment: _paidLoan != null && _extraPayment,
    );

    if (widget.copyFrom != null &&
        (await DataManager.getTransactions()).any(
          (t) => transactionKey(t) == transactionKey(transaction),
        )) {
      if (mounted) {
        showSameItem(
          context,
          transaction.description,
          'date, amount, notes or anything else',
        );
      }
      return;
    }

    await DataManager.saveTransaction(transaction);

    await TransactionBalanceService.update(added: [transaction]);

    if (mounted) Navigator.pop(context, true);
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

class _EditTransactionScreenState extends State<EditTransactionScreen>
    with SaveOnce {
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

  /// On top of the EMI, when this pays a loan.
  late bool _extraPayment = widget.transaction.extraPayment;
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
        .where((c) => c.isFor(_type))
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
      if (currentCategory == null || !currentCategory.isFor(_type)) {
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
        .where((c) => c.isFor(type))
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
          .where((c) => c.isFor(_type))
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

  /// The page this was opened from may have an older list.
  void _useCategories(List<Category> latest) {
    if (latest.isNotEmpty) _categories = latest;
  }

  Future<void> _loadData() async {
    final results = await Future.wait([
      DataManager.getAccounts(),
      DataManager.getPaymentMethods(),
      DataManager.getCreditCards(),
      DataManager.getLoans(),
      DataManager.getCategories(),
    ]);
    if (mounted) {
      setState(() {
        _useCategories(results[4] as List<Category>);
        _accounts = results[0] as List<Account>;
        _paymentMethods = results[1] as List<PaymentMethod>;
        _creditCards = results[2] as List<CreditCard>;
        _loans = results[3] as List<Loan>;
      });
    }
  }

  /// The loan this pays, if any. Not for an old expense that never counted.
  Loan? get _paidLoan {
    final id = Transaction.loanPaidBy(_type, _selectedAccountId, _toAccountId);
    if (id == widget.transaction.paidLoanId &&
        !TransactionBalanceService.countsTowardsLoan(
          widget.transaction,
          _loans,
        )) {
      return null;
    }
    return _loans.where((l) => 'loan_${l.id}' == id).firstOrNull;
  }

  Widget _buildDateTimeRow() => _DateTimePickerRow(
    date: _date,
    onChanged: (d) => setState(() => _date = d),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const LogoTitle('Edit Transaction'),
        elevation: 0,
        flexibleSpace: Container(
          decoration: BoxDecoration(gradient: HeaderColors.gradientOf(context)),
        ),
        actions: [
          CopyButton(
            onPressed: () => saveOnce(
              () => openCopy(
                context,
                AddTransactionScreen(
                  categories: _categories,
                  currency: widget.currency,
                  copyFrom: widget.transaction,
                ),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.delete),
            onPressed: () => saveOnce(_delete),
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
            if (_type != 'transfer') ...[
              OnlineOrderField(title: _titleCtrl, notes: _notesCtrl),
              const SizedBox(height: 16),
            ],
            TextFormField(
              controller: _titleCtrl,
              decoration: const InputDecoration(
                labelText: 'Title',
                border: OutlineInputBorder(),
              ),
              validator: (v) => v?.trim().isEmpty ?? true ? 'Required' : null,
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
                          CategoryLogo.small(c, size: 24),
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
                        BrandLogo.small(
                          Brands.ofAccount(a),
                          icon: a.icon,
                          color: a.color,
                        ),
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
                // Credit cards, also when used up: a refund can still come in
                for (final card in _creditCards)
                  _creditCardItem(card, widget.currency),
                // Add loans (active only)
                ..._loans.where((loan) => loan.status == 'active').map((loan) {
                  return DropdownMenuItem(
                    value: 'loan_${loan.id}',
                    child: Row(
                      children: [
                        BrandLogo.small(
                          Brands.ofLoan(loan),
                          icon: Icons.account_balance,
                          color: const Color(0xFFFF9800),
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
                          BrandLogo.small(
                            Brands.ofAccount(a),
                            icon: a.icon,
                            color: a.color,
                          ),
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
                      .map((card) => _creditCardItem(card, widget.currency)),
                  // Add loans (active only)
                  ..._loans.where((loan) => loan.status == 'active').map((
                    loan,
                  ) {
                    return DropdownMenuItem(
                      value: 'loan_${loan.id}',
                      child: Row(
                        children: [
                          BrandLogo.small(
                            Brands.ofLoan(loan),
                            icon: Icons.account_balance,
                            color: const Color(0xFFFF9800),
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
            if (_paidLoan != null) ...[
              _LoanPaymentOption(
                extra: _extraPayment,
                onChanged: (v) => setState(() => _extraPayment = v),
              ),
              const SizedBox(height: 16),
            ],
            if (_type != 'transfer')
              DropdownButtonFormField<String?>(
                isExpanded: true,
                initialValue:
                    _paymentMethods.any((m) => m.id == _selectedPaymentMethodId)
                    ? _selectedPaymentMethodId
                    : null,
                decoration: const InputDecoration(
                  labelText: 'Payment Method',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.payment),
                ),
                items: [
                  for (final m in _paymentMethods)
                    _paymentMethodItem(m, _accounts, _creditCards),
                ],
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
              onPressed: () => saveOnce(_update),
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
      extraPayment: _paidLoan != null && _extraPayment,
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

/// Below the loan a transaction pays: what that does, and whether it is on
/// top of the EMI.
class _LoanPaymentOption extends StatelessWidget {
  final bool extra;
  final ValueChanged<bool> onChanged;

  const _LoanPaymentOption({required this.extra, required this.onChanged});

  @override
  Widget build(BuildContext context) => SoftPanel(
    margin: EdgeInsets.zero,
    child: SwitchListTile(
      value: extra,
      onChanged: onChanged,
      title: const Text('Extra payment'),
      subtitle: Text(
        extra
            ? 'All of it comes off the loan. The next EMI date stays.'
            : 'Counts as an EMI: lowers the loan and moves the next EMI date.',
        style: fadedText(context),
      ),
    ),
  );
}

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
// Lighter than the full AddCategoryScreen (no budget), since it's meant for a
// fast "oh, I need a category for this" moment mid-entry.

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

  /// The logo chosen; null goes by the name.
  String? _logo;
  Color _color = ColorChoice.colors.first;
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

    final color = _color.toARGB32();
    final category = Category(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      name: _nameCtrl.text.trim(),
      icon: _logo == null ? 'Category' : Category.iconOfLogo(_logo!),
      color: '#${(color & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}',
      type: widget.type,
      colorValue: color,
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
    final automatic = Logos.named(_nameCtrl.text);
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      contentPadding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      title: Text(
        'New ${widget.type == 'income' ? 'Income' : 'Expense'} Category',
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LogoImage(
                      _logo ?? automatic,
                      name: _nameCtrl.text,
                      color: _color,
                      size: 56,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _nameCtrl,
                        autofocus: true,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'Category Name',
                          border: OutlineInputBorder(),
                        ),
                        validator: _validateName,
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  ],
                ),
                DetailsSheet.heading('Logo'),
                LogoPicker(
                  selected: _logo,
                  automatic: automatic,
                  name: _nameCtrl.text,
                  color: _color,
                  income: widget.type == 'income',
                  onChanged: (logo) => setState(() => _logo = logo),
                ),
                DetailsSheet.heading('Colour in charts'),
                ColorChoice(
                  selected: _color,
                  onChanged: (color) => setState(() => _color = color),
                ),
                const SizedBox(height: 8),
              ],
            ),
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

