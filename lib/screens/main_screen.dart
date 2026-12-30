import 'dart:async';
import 'package:flutter/material.dart';
import 'package:connectivity_plus/connectivity_plus.dart';

import '../data/data_manager.dart';
import '../models/models.dart';
import 'accounts/accounts_screens.dart';
import 'cards/cards_screens.dart';
import 'categories/categories_screens.dart';
import 'dashboard/dashboard_screen.dart';
import 'dashboard/dashboard_skeleton.dart';
import 'loans/loans_screens.dart';
import 'payment_methods/payment_methods_screens.dart';
import 'reports/reports_screen.dart';
import 'transactions/repeating_screen.dart';
import 'transactions/transaction_search_screen.dart';
import 'transactions/transactions_screens.dart';
import 'upi/upi_reports_screen.dart';
import 'dashboard/net_worth_screen.dart';
import 'budget/budget_screen.dart';
import 'online/online_orders_screen.dart';
import 'online/online_stores_screen.dart';
import 'investments/investments_screen.dart';
import 'reports/payment_method_report_screen.dart';
import 'settings/backup_screen.dart';
import 'settings/notification_settings_screen.dart';
import 'settings/settings_screen.dart';
import 'sms/message_import_screen.dart';
import '../services/auth_service.dart';
import '../services/backup.dart';
import '../services/budget_warnings.dart';
import '../services/reminders.dart';
import '../services/sms_auto_sync.dart';
import '../utils/period.dart';
import '../utils/permission_utils.dart';
import '../utils/repeats.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/app_logo.dart';
import '../widgets/floating_nav_bar.dart';
import '../widgets/section_header.dart';
import '../theme/app_colors.dart';
import '../theme/app_customization.dart';

class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      color: cs.surfaceContainerHighest,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Icon(Icons.cloud_off, size: 16, color: AppColors.warning(context)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              "You're offline. Changes will sync when you reconnect.",
              style: TextStyle(fontSize: 12, color: cs.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}

class MainScreen extends StatefulWidget {
  final String currency;
  final VoidCallback onSettingsChanged;

  const MainScreen({
    super.key,
    required this.currency,
    required this.onSettingsChanged,
  });

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  // AppStartPage lists the tabs in the same order as the bottom bar.
  int _selectedIndex = AppCustomization.current.value.startPage.index;

  /// The period whose categories Reports was opened for from the dashboard.
  Period? _categoriesOf;
  bool _isFirstLoad = true;
  List<Transaction> _transactions = [];
  List<Category> _categories = [];
  List<Loan> _loans = [];
  List<CreditCard> _creditCards = [];
  List<Account> _accounts = [];
  List<PaymentMethod> _paymentMethods = [];
  List<Investment> _investments = [];
  bool _isConnected = true;

  // Stream subscriptions for real-time updates
  StreamSubscription<List<Transaction>>? _transactionsSubscription;
  StreamSubscription<List<Category>>? _categoriesSubscription;
  StreamSubscription<List<Loan>>? _loansSubscription;
  StreamSubscription<List<CreditCard>>? _creditCardsSubscription;
  StreamSubscription<List<Account>>? _accountsSubscription;
  StreamSubscription<List<PaymentMethod>>? _paymentMethodsSubscription;
  StreamSubscription<List<Investment>>? _investmentsSubscription;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;

  late final VoidCallback _stopSmsSync;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _loadData().then((_) => _daily());
    _setupRealtimeListeners();
    _checkConnectivity();
    _stopSmsSync = SmsAutoSync.attach(_onSmsSynced);
    _lifecycle = AppLifecycleListener(onResume: _daily);
    DataManager.changes.addListener(_loadData);
    Repeats.all.addListener(_addRepeats);
  }

  /// What the app does by itself on a day it is opened.
  Future<void> _daily() async {
    await AutoBackups.daily();
    await _addRepeats();
  }

  Future<void> _addRepeats() async {
    if (!mounted) return;
    try {
      final added = await Repeats.addDue();
      if (added == 0 || !mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '$added repeating transaction${added == 1 ? '' : 's'} added',
          ),
          action: SnackBarAction(label: 'See', onPressed: _openRepeating),
        ),
      );
    } catch (e) {
      // Tried again the next time the app is opened.
      debugPrint('Repeating transactions not added: $e');
    }
  }

  void _openRepeating() {
    // The snackbar can outlive this page.
    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => RepeatingScreen(currency: widget.currency),
      ),
    );
  }

  void _onSmsSynced(SmsSyncResult result) {
    if (!mounted || result.isEmpty) return;
    _loadData();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result.text),
        action: result.toCheck == 0
            ? null
            : SnackBarAction(label: 'Check', onPressed: _openMessageImport),
      ),
    );
  }

  @override
  void dispose() {
    _stopSmsSync();
    _lifecycle.dispose();
    DataManager.changes.removeListener(_loadData);
    Repeats.all.removeListener(_addRepeats);
    _transactionsSubscription?.cancel();
    _categoriesSubscription?.cancel();
    _loansSubscription?.cancel();
    _creditCardsSubscription?.cancel();
    _accountsSubscription?.cancel();
    _paymentMethodsSubscription?.cancel();
    _investmentsSubscription?.cancel();
    _connectivitySubscription?.cancel();
    super.dispose();
  }

  void _setupRealtimeListeners() {
    // Setup real-time listeners for Firestore data
    final transactionsStream = DataManager.watchTransactions();
    if (transactionsStream != null) {
      _transactionsSubscription = transactionsStream.listen((transactions) {
        if (mounted) {
          setState(() {
            _transactions = transactions;
          });
          _checkBudgets();
        }
      });
    }

    final categoriesStream = DataManager.watchCategories();
    if (categoriesStream != null) {
      _categoriesSubscription = categoriesStream.listen((categories) {
        if (mounted) {
          setState(() {
            _categories = categories;
          });
          _checkBudgets();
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
          _refreshReminders();
        }
      });
    }

    final creditCardsStream = DataManager.watchCreditCards();
    if (creditCardsStream != null) {
      _creditCardsSubscription = creditCardsStream.listen((cards) {
        if (mounted) {
          setState(() {
            _creditCards = cards;
          });
          _refreshReminders();
        }
      });
    }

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

    final paymentMethodsStream = DataManager.watchPaymentMethods();
    if (paymentMethodsStream != null) {
      _paymentMethodsSubscription = paymentMethodsStream.listen((methods) {
        if (mounted) setState(() => _paymentMethods = methods);
      });
    }

    final investmentsStream = DataManager.watchInvestments();
    if (investmentsStream != null) {
      _investmentsSubscription = investmentsStream.listen((list) {
        if (mounted) setState(() => _investments = list);
      });
    }
  }

  Future<void> _checkConnectivity() async {
    // Check initial connectivity
    final connectivityResult = await Connectivity().checkConnectivity();
    _updateConnectionStatus(connectivityResult);

    // Listen to connectivity changes
    _connectivitySubscription = Connectivity().onConnectivityChanged.listen(
      _updateConnectionStatus,
    );
  }

  void _updateConnectionStatus(List<ConnectivityResult> result) {
    if (mounted) {
      setState(() {
        _isConnected =
            result.isNotEmpty && !result.contains(ConnectivityResult.none);
      });
    }
  }

  /// What the due reminders were last planned for.
  String? _remindersFor;

  void _refreshReminders() {
    if (_isFirstLoad) return;
    final now = [
      for (final l in _loans)
        '${l.name}|${l.status}|${l.emiAmount}|${l.nextDueDate}',
      for (final c in _creditCards)
        '${c.name}|${c.isActive}|${c.outstandingAmount}|${c.dueDate}',
    ].join('\n');
    if (now == _remindersFor) return;
    _remindersFor = now;
    refreshReminders(
      loans: _loans,
      cards: _creditCards,
      currency: widget.currency,
    ).catchError((Object e) => debugPrint('Reminders not refreshed: $e'));
  }

  void _checkBudgets() {
    if (_isFirstLoad) return;
    BudgetWarnings.check(
      _categories,
      _transactions,
      currency: widget.currency,
    );
  }

  Future<void> _loadData() async {
    final results = await Future.wait([
      DataManager.getTransactions(),
      DataManager.getCategories(),
      DataManager.getLoans(),
      DataManager.getCreditCards(),
      DataManager.getAccounts(),
      DataManager.getPaymentMethods(),
      DataManager.getInvestments(),
    ]);
    if (mounted) {
      setState(() {
        _transactions = results[0] as List<Transaction>;
        _categories = results[1] as List<Category>;
        _loans = results[2] as List<Loan>;
        _creditCards = results[3] as List<CreditCard>;
        _accounts = results[4] as List<Account>;
        _paymentMethods = results[5] as List<PaymentMethod>;
        _investments = results[6] as List<Investment>;
        _isFirstLoad = false;
      });
      _refreshReminders();
      _checkBudgets();
    }
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      _isFirstLoad
          ? const DashboardSkeleton()
          : DashboardScreen(
              transactions: _transactions,
              categories: _categories,
              creditCards: _creditCards,
              loans: _loans,
              accounts: _accounts,
              paymentMethods: _paymentMethods,
              investments: _investments,
              currency: widget.currency,
              onChanged: _loadData,
              onOpenAccounts: () => setState(() => _selectedIndex = 2),
              onOpenCategories: (period) => setState(() {
                _categoriesOf = period;
                _selectedIndex = 3;
              }),
            ),
      TransactionsListScreen(
        transactions: _transactions,
        categories: _categories,
        currency: widget.currency,
        onChanged: _loadData,
      ),
      AccountsScreen(
        accounts: _accounts,
        currency: widget.currency,
        onChanged: _loadData,
        creditCards: _creditCards,
      ),
      ReportsScreen(
        transactions: _transactions,
        categories: _categories,
        currency: widget.currency,
        byCategory: _categoriesOf != null,
        period: _categoriesOf,
        onChanged: _loadData,
      ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const LogoTitle(
          'SpendWise',
          style: TextStyle(
            fontWeight: FontWeight.w900,
            letterSpacing: -0.3,
            color: Colors.white,
            fontSize: 21,
          ),
        ),
        flexibleSpace: Container(
          decoration: BoxDecoration(
            gradient: HeaderColors.gradientOf(context),
          ),
        ),
        elevation: 0,
        actions: [
          IconButton(
            tooltip: 'Search transactions',
            icon: const Icon(Icons.search, color: Colors.white),
            onPressed: _isFirstLoad
                ? null
                : () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => TransactionSearchScreen(
                        transactions: _transactions,
                        categories: _categories,
                        currency: widget.currency,
                        onChanged: _loadData,
                      ),
                    ),
                  ),
          ),
        ],
      ),
      body: Column(
        children: [
          if (!_isConnected && DataManager.usesFirebase) const _OfflineBanner(),
          Expanded(child: screens[_selectedIndex]),
        ],
      ),
      bottomNavigationBar: FloatingPillNavBar(
        selectedIndex: _selectedIndex,
        // "More" is the last item and opens a sheet rather than a tab, so the
        // current tab stays selected behind it.
        onDestinationSelected: (i) => i < screens.length
            ? setState(() {
                _selectedIndex = i;
                _categoriesOf = null;
              })
            : _openMoreSheet(context),
        destinations: const [
          FloatingNavDestination(
            icon: Icons.dashboard_outlined,
            selectedIcon: Icons.dashboard,
            label: 'Dashboard',
          ),
          FloatingNavDestination(
            icon: Icons.receipt_long_outlined,
            selectedIcon: Icons.receipt_long,
            label: 'Transactions',
          ),
          FloatingNavDestination(
            icon: Icons.account_balance_wallet_outlined,
            selectedIcon: Icons.account_balance_wallet,
            label: 'Accounts',
          ),
          FloatingNavDestination(
            icon: Icons.bar_chart_outlined,
            selectedIcon: Icons.bar_chart,
            label: 'Reports',
          ),
          FloatingNavDestination(
            icon: Icons.more_horiz_rounded,
            selectedIcon: Icons.more_horiz_rounded,
            label: 'More',
          ),
        ],
      ),
      floatingActionButton: _selectedIndex <= 1
          ? FloatingActionButton.extended(
              tooltip: 'Add transaction',
              onPressed: () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => AddTransactionScreen(
                      categories: _categories,
                      currency: widget.currency,
                    ),
                  ),
                );
                _loadData();
              },
              icon: const Icon(Icons.add),
              label: const Text('Add'),
              elevation: 4,
            )
          : _selectedIndex == 2
          ? FloatingActionButton.extended(
              onPressed: () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => AddAccountScreen(
                      currency: widget.currency,
                      creditCards: _creditCards,
                    ),
                  ),
                );
                _loadData();
              },
              icon: const Icon(Icons.add),
              label: const Text('Add'),
              elevation: 4,
            )
          : null,
    );
  }

  Future<void> _openMessageImport() async {
    // The snackbar can outlive this page.
    if (!mounted) return;
    // Group admins can switch SMS import off for members.
    if (AuthService.currentGroupId != null &&
        !await checkPermissionWithFeedback(context, 'importSMS')) {
      return;
    }
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MessageImportScreen(currency: widget.currency),
      ),
    );
    _loadData();
  }

  // Opens the "More" destinations sheet. Kept as a bottom sheet rather than
  // a side Drawer — a hamburger-drawer full of ListTiles is the most
  // stock-Material artifact in the app; a grid of shortcut tiles behind a
  // labelled "More" item in the bottom bar (Cash App/Revolut both do this) reads far more bespoke for
  // the same ~10 destinations. Navigation contract is unchanged: same
  // `Navigator.push`/`MaterialPageRoute` calls, same post-push callbacks —
  // only the chrome that opens them changed.
  void _openMoreSheet(BuildContext context) {
    showAppBottomSheet<void>(
      context,
      title: 'More',
      maxHeightFraction: 0.75,
      builder: (_) => SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionHeader(
              title: 'Overview',
              padding: EdgeInsets.only(bottom: 8),
            ),
            _MoreMenuGrid(
              tiles: [
                _MoreMenuItem(
                  icon: Icons.account_balance,
                  label: 'Assets &\nLiabilities',
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => NetWorthScreen(
                          accounts: _accounts,
                          investments: _investments,
                          loans: _loans,
                          creditCards: _creditCards,
                          currency: widget.currency,
                          onChanged: _loadData,
                        ),
                      ),
                    );
                  },
                ),
                _MoreMenuItem(
                  icon: Icons.show_chart,
                  label: 'Investments',
                  onTap: () async {
                    Navigator.pop(context);
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => InvestmentsScreen(
                          currency: widget.currency,
                          investments: _investments,
                          onChanged: _loadData,
                        ),
                      ),
                    );
                    _loadData();
                  },
                ),
                _MoreMenuItem(
                  icon: Icons.credit_card,
                  label: 'Credit Cards',
                  onTap: () async {
                    Navigator.pop(context);
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => CreditCardsScreen(
                          cards: _creditCards,
                          currency: widget.currency,
                          onChanged: _loadData,
                        ),
                      ),
                    );
                  },
                ),
                _MoreMenuItem(
                  icon: Icons.account_balance_outlined,
                  label: 'Loans',
                  onTap: () async {
                    Navigator.pop(context);
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => LoansScreen(
                          loans: _loans,
                          currency: widget.currency,
                          onChanged: _loadData,
                        ),
                      ),
                    );
                  },
                ),
                _MoreMenuItem(
                  icon: Icons.shopping_bag_outlined,
                  label: 'Online\nOrders',
                  onTap: () async {
                    Navigator.pop(context);
                    await Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            OnlineOrdersScreen(
                              currency: widget.currency,
                              transactions: _transactions,
                              categories: _categories,
                            ),
                      ),
                    );
                    _loadData();
                  },
                ),
                _MoreMenuItem(
                  icon: Icons.donut_large_outlined,
                  label: 'Budget',
                  onTap: () async {
                    Navigator.pop(context);
                    await Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => BudgetScreen(currency: widget.currency),
                      ),
                    );
                    _loadData();
                  },
                ),
              ],
            ),
            const SizedBox(height: 20),
            const SectionHeader(
              title: 'Manage',
              padding: EdgeInsets.only(bottom: 8),
            ),
            _MoreMenuGrid(
              tiles: [
                _MoreMenuItem(
                  icon: Icons.sms_outlined,
                  label: 'Import\nfrom SMS',
                  onTap: () {
                    Navigator.pop(context);
                    _openMessageImport();
                  },
                ),
                _MoreMenuItem(
                  icon: Icons.event_repeat,
                  label: 'Repeating',
                  onTap: () {
                    Navigator.pop(context);
                    _openRepeating();
                  },
                ),
                _MoreMenuItem(
                  icon: Icons.payment,
                  label: 'Payment\nMethods',
                  onTap: () async {
                    Navigator.pop(context);
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => PaymentMethodsScreen(
                          accounts: _accounts,
                          creditCards: _creditCards,
                          currency: widget.currency,
                          onChanged: _loadData,
                        ),
                      ),
                    );
                  },
                ),
                _MoreMenuItem(
                  icon: Icons.category,
                  label: 'Categories',
                  onTap: () async {
                    Navigator.pop(context);
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) =>
                            CategoriesScreen(currency: widget.currency),
                      ),
                    );
                    _loadData();
                  },
                ),
                _MoreMenuItem(
                  icon: Icons.storefront_outlined,
                  label: 'Online\nStores',
                  onTap: () async {
                    Navigator.pop(context);
                    await Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => const OnlineStoresScreen(),
                      ),
                    );
                    _loadData();
                  },
                ),
                _MoreMenuItem(
                  icon: Icons.qr_code,
                  label: 'UPI Reports',
                  onTap: () async {
                    Navigator.pop(context);
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => UpiReportsScreen(
                          transactions: _transactions,
                          paymentMethods: _paymentMethods,
                          categories: _categories,
                          currency: widget.currency,
                          onChanged: _loadData,
                        ),
                      ),
                    );
                  },
                ),
                _MoreMenuItem(
                  icon: Icons.assessment,
                  label: 'Payment\nMethod Report',
                  onTap: () async {
                    Navigator.pop(context);
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => PaymentMethodReportScreen(
                          currency: widget.currency,
                          onChanged: _loadData,
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 20),
            const SectionHeader(
              title: 'Preferences',
              padding: EdgeInsets.only(bottom: 8),
            ),
            _MoreMenuGrid(
              tiles: [
                _MoreMenuItem(
                  icon: Icons.notifications_outlined,
                  label: 'Notifications',
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => NotificationSettingsScreen(
                          loans: _loans,
                          creditCards: _creditCards,
                          currency: widget.currency,
                        ),
                      ),
                    );
                  },
                ),
                _MoreMenuItem(
                  icon: Icons.settings_backup_restore,
                  label: 'Backup',
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => BackupScreen(
                          currency: widget.currency,
                          onSettingsChanged: widget.onSettingsChanged,
                        ),
                      ),
                    );
                  },
                ),
                _MoreMenuItem(
                  icon: Icons.settings,
                  label: 'Settings',
                  onTap: () async {
                    Navigator.pop(context);
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => SettingsScreen(
                          currency: widget.currency,
                          onSettingsChanged: widget.onSettingsChanged,
                        ),
                      ),
                    );
                    widget.onSettingsChanged();
                    _loadData();
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MoreMenuItem {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _MoreMenuItem({
    required this.icon,
    required this.label,
    required this.onTap,
  });
}

/// A 4-across grid of icon-in-tinted-circle shortcut tiles — the app-launcher
/// idiom that replaces the drawer's stacked `ListTile`s.
class _MoreMenuGrid extends StatelessWidget {
  final List<_MoreMenuItem> tiles;

  const _MoreMenuGrid({required this.tiles});

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      crossAxisCount: 4,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 4,
      crossAxisSpacing: 4,
      childAspectRatio: 0.8,
      children: tiles.map((t) => _MoreMenuTile(item: t)).toList(),
    );
  }
}

class _MoreMenuTile extends StatelessWidget {
  final _MoreMenuItem item;

  const _MoreMenuTile({required this.item});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: item.onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    cs.primary.withValues(alpha: 0.14),
                    cs.secondary.withValues(alpha: 0.14),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                shape: BoxShape.circle,
              ),
              child: Icon(item.icon, size: 22, color: cs.primary),
            ),
            const SizedBox(height: 6),
            Text(
              item.label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: cs.onSurface.withValues(alpha: 0.8),
                height: 1.15,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
