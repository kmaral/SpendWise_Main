import 'dart:math';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../data/data_manager.dart';
import '../../models/models.dart';
import '../../services/auth_service.dart';
import '../../services/bulk_update_service.dart';
import '../../theme/app_colors.dart';
import '../../utils/money_format.dart';
import '../../utils/uncategorized.dart';
import '../../widgets/empty_state.dart';

/// Sets the account, payment method and category of every transaction between
/// two dates. Shows exactly what will change; nothing is saved until the user
/// confirms, and the last update can be undone.
class BulkUpdateScreen extends StatefulWidget {
  final String currency;

  const BulkUpdateScreen({super.key, required this.currency});

  @override
  State<BulkUpdateScreen> createState() => _BulkUpdateScreenState();
}

class _BulkUpdateScreenState extends State<BulkUpdateScreen> {
  bool _loading = true;
  bool _failed = false;
  bool _busy = false;
  List<Transaction> _transactions = [];
  List<Account> _accounts = [];
  List<PaymentMethod> _methods = [];
  List<Category> _categories = [];

  late DateTimeRange _dates = _sinceAugust();
  Account? _account;
  bool _replaceCategories = false;
  bool _updateBalances = true;
  int _undoCount = 0;

  List<TransactionChange> _changes = [];
  int _skipped = 0;
  int _done = 0;
  Set<String> _updatedIds = {};

  static DateTimeRange _sinceAugust() {
    final now = DateTime.now();
    final year = now.month >= 8 ? now.year : now.year - 1;
    return DateTimeRange(
      start: DateTime(year, 8),
      end: DateTime(now.year, now.month, now.day),
    );
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final (transactions, accounts, methods, categories, undo, ids) = await (
        DataManager.getTransactions(),
        DataManager.getAccounts(),
        DataManager.getPaymentMethods(),
        DataManager.getCategories(),
        BulkUpdateService.undoCount(),
        BulkUpdateService.updatedIds(),
      ).wait;
      if (!mounted) return;
      setState(() {
        _transactions = transactions;
        _accounts = accounts;
        _methods = methods;
        _categories = categories;
        _undoCount = undo;
        _updatedIds = ids;
        _account =
            accounts.where((a) => a.id == _account?.id).firstOrNull ??
            accounts.firstOrNull;
        _failed = false;
        _replan();
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<PaymentMethod> get _usableMethods =>
      _account == null ? [] : BulkUpdateService.methodsFor(_account!, _methods);

  /// Works out the preview; what's shown is exactly what gets saved.
  void _replan() {
    final account = _account;
    if (account == null) {
      _changes = [];
      return;
    }
    final end = DateTime(_dates.end.year, _dates.end.month, _dates.end.day + 1);
    final inRange =
        _transactions
            .where(
              (t) => !t.date.isBefore(_dates.start) && t.date.isBefore(end),
            )
            .toList()
          ..sort((a, b) => b.date.compareTo(a.date));
    final mine = inRange
        .where(
          (t) =>
              BulkUpdateService.canChange(t, userId: AuthService.currentUserId),
        )
        .toList();
    _skipped = inRange.length - mine.length;
    final methods = _usableMethods;
    final todo = mine
        .where(
          (t) => !BulkUpdateService.isDone(
            t,
            account: account,
            methods: methods,
            replaceCategories: _replaceCategories,
            updatedIds: _updatedIds,
          ),
        )
        .toList();
    _done = mine.length - todo.length;
    _changes = BulkUpdateService.plan(
      transactions: todo,
      history: _transactions,
      account: account,
      methods: methods,
      categories: _categories,
      replaceCategories: _replaceCategories,
      random: Random(),
    );
  }

  void _showMessage(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _pickDates() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 5),
      lastDate: now,
      initialDateRange: _dates,
    );
    if (picked != null && mounted) {
      setState(() {
        _dates = picked;
        _replan();
      });
    }
  }

  Future<bool> _confirm(String title, String text, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  /// Runs [save] unless offline, then reloads. Firestore waits for a
  /// connection before it confirms a save.
  Future<void> _run(Future<String> Function() save) async {
    setState(() => _busy = true);
    var message = "Couldn't finish. Check your connection and transactions.";
    try {
      final offline =
          DataManager.usesFirebase &&
          (await Connectivity().checkConnectivity()).every(
            (n) => n == ConnectivityResult.none,
          );
      message = offline
          ? "You're offline. Connect and try again."
          : await save();
    } catch (_) {
      // Reported below; the reload shows what was saved.
    }
    if (!mounted) return;
    await _load();
    if (!mounted) return;
    setState(() => _busy = false);
    _showMessage(message);
  }

  Future<void> _apply() async {
    final changes = _changes;
    final n = changes.length;
    final ok = await _confirm(
      'Update $n transaction${n == 1 ? '' : 's'}?',
      'They will all move to ${_account!.name}, with the payment methods and '
          'categories shown in the list. You can undo this from this page.',
      'Update',
    );
    if (!ok || !mounted) return;
    await _run(() async {
      final balances = await BulkUpdateService.apply(
        changes,
        updateBalances: _updateBalances,
      );
      return balances
          ? 'Updated $n transaction${n == 1 ? '' : 's'}'
          : "Updated $n, but account balances couldn't be updated. "
                'Please check them.';
    });
  }

  Future<void> _undo() async {
    final ok = await _confirm(
      'Undo the last bulk update?',
      'Transactions go back to how they were. Any you edited or deleted '
          'since then are left alone.',
      'Undo',
    );
    if (!ok || !mounted) return;
    await _run(() async {
      final n = await BulkUpdateService.undo();
      return 'Restored $n transaction${n == 1 ? '' : 's'}';
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bulk update'),
        flexibleSpace: Container(
          decoration: BoxDecoration(gradient: HeaderColors.gradientOf(context)),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _failed
          ? Center(
              child: TextButton(
                onPressed: _load,
                child: const Text("Couldn't load. Try again"),
              ),
            )
          : _account == null
          ? const Center(
              child: EmptyState(
                icon: Icons.account_balance_wallet_outlined,
                title: 'Add an account first',
                subtitle: 'Transactions need an account to move to',
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              itemCount: _changes.length + 1,
              itemBuilder: (_, i) =>
                  i == 0 ? _buildOptions() : _buildChange(_changes[i - 1]),
            ),
      bottomNavigationBar: _loading || _changes.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: FilledButton(
                  onPressed: _busy ? null : _apply,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                  ),
                  child: Text(
                    _busy
                        ? 'Working…'
                        : 'Update ${_changes.length} transaction${_changes.length == 1 ? '' : 's'}',
                  ),
                ),
              ),
            ),
    );
  }

  Widget _buildOptions() {
    final cs = Theme.of(context).colorScheme;
    final date = DateFormat('d MMM yyyy');
    final methods = _usableMethods;
    final moves = BulkUpdateService.balanceChanges(_changes);
    final small = TextStyle(
      fontSize: 13,
      color: cs.onSurface.withValues(alpha: 0.65),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_undoCount > 0) ...[
          OutlinedButton.icon(
            onPressed: _busy ? null : _undo,
            icon: const Icon(Icons.undo, size: 18),
            label: Text('Undo last update ($_undoCount)'),
          ),
          const SizedBox(height: 16),
        ],
        InkWell(
          borderRadius: BorderRadius.circular(4),
          onTap: _busy ? null : _pickDates,
          child: InputDecorator(
            decoration: const InputDecoration(
              labelText: 'Dates',
              border: OutlineInputBorder(),
              suffixIcon: Icon(Icons.date_range),
            ),
            child: Text(
              '${date.format(_dates.start)} – ${date.format(_dates.end)}',
            ),
          ),
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          initialValue: _account!.id,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Account',
            border: OutlineInputBorder(),
          ),
          items: [
            for (final a in _accounts)
              DropdownMenuItem(
                value: a.id,
                child: Text(a.name, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: _busy
              ? null
              : (id) => setState(() {
                  _account = _accounts.firstWhere((a) => a.id == id);
                  _replan();
                }),
        ),
        const SizedBox(height: 12),
        Text(
          methods.isEmpty
              ? 'Payment method: unchanged. None of yours can pay from this '
                    'account.'
              : 'Payment method: picked at random from '
                    '${methods.map((m) => m.name).join(', ')}. '
                    'Credit cards are never used.',
          style: small,
        ),
        const SizedBox(height: 4),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Replace categories already chosen'),
          subtitle: const Text(
            'Off: only transactions without a category get one',
          ),
          value: _replaceCategories,
          onChanged: _busy
              ? null
              : (v) => setState(() {
                  _replaceCategories = v;
                  _replan();
                }),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Update account balances'),
          subtitle: const Text('Turn off if your balances are already correct'),
          value: _updateBalances,
          onChanged: _busy ? null : (v) => setState(() => _updateBalances = v),
        ),
        if (_updateBalances)
          for (final a in _accounts.where((a) => moves.containsKey(a.id)))
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '${a.name}: ${formatMoney(a.balance, widget.currency)} → '
                '${formatMoney(a.balance + moves[a.id]!, widget.currency)}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
        const SizedBox(height: 16),
        Text(
          _changes.isEmpty
              ? _done > 0
                    ? 'All up to date'
                    : 'Nothing to update between these dates'
              : 'What will change (${_changes.length})',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        if (_done > 0) Text('$_done already updated, not listed', style: small),
        if (_skipped > 0)
          Text(
            '$_skipped left alone: credit card, loan, transfer or someone '
            "else's",
            style: small,
          ),
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _buildChange(TransactionChange change) {
    final t = change.after;
    final cs = Theme.of(context).colorScheme;
    final income = t.type == 'income';
    final method = _methods.where((m) => m.id == t.paymentMethodId).firstOrNull;
    final old = change.before.category;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      child: ListTile(
        title: Text(
          t.description.trim().isEmpty ? 'Payment' : t.description,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          [
            DateFormat('d MMM').format(t.date),
            old == t.category
                ? t.category
                : '${old.isEmpty ? kUncategorized : old} → ${t.category}',
            if (method != null) method.name,
          ].join(' · '),
          style: TextStyle(
            fontSize: 12,
            color: cs.onSurface.withValues(alpha: 0.65),
          ),
        ),
        trailing: Text(
          '${income ? '+' : '-'}${formatMoney(t.amount, widget.currency)}',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: income
                ? AppColors.income(context)
                : AppColors.expense(context),
          ),
        ),
      ),
    );
  }
}
