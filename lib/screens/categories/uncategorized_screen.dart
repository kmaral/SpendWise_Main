import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../data/data_manager.dart';
import '../../models/models.dart';
import '../../services/message_import_service.dart';
import '../../services/sms_reader_service.dart';
import '../../theme/app_colors.dart';
import '../../utils/money_format.dart';
import '../../utils/uncategorized.dart';
import '../../widgets/empty_state.dart';
import 'category_picker_sheet.dart';

/// Sorts transactions that were imported without a category. They're grouped
/// by payee, so one choice covers every payment to the same place.
class UncategorizedScreen extends StatefulWidget {
  final String currency;

  const UncategorizedScreen({super.key, required this.currency});

  @override
  State<UncategorizedScreen> createState() => _UncategorizedScreenState();
}

class _UncategorizedScreenState extends State<UncategorizedScreen> {
  bool _loading = true;
  bool _failed = false;
  bool _saving = false;
  List<Transaction> _transactions = [];
  List<Category> _categories = [];

  /// Account and card names by the id used in [Transaction.accountId].
  Map<String, String> _accountNames = {};

  /// Original bank messages by transaction id.
  Map<String, String> _messages = {};
  String _type = 'expense';

  /// Ids of the ticked transactions.
  final Set<String> _selected = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final (transactions, categories, accounts, cards, messages) = await (
        DataManager.getTransactions(),
        DataManager.getCategories(),
        DataManager.getAccounts(),
        DataManager.getCreditCards(),
        MessageImportService.messageTexts(),
      ).wait;
      if (!mounted) return;
      setState(() {
        _transactions = transactions.where(needsCategory).toList();
        _categories = categories;
        _accountNames = {
          for (final a in accounts) a.id: a.name,
          for (final c in cards) 'card_${c.id}': c.name,
        };
        _messages = messages;
        _showTypeWithWork();
      });
      _findMissingMessages();
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Transactions imported before messages were kept: read their SMS again.
  Future<void> _findMissingMessages() async {
    try {
      if (_transactions.isNotEmpty) {
        await MessageImportService.keepMessageTexts({
          for (final t in _transactions) t.id,
        });
      }
      final missing = {
        for (final t in _transactions)
          if (t.id.startsWith('sms_') && !_messages.containsKey(t.id))
            t.id: t.date,
      };
      if (missing.isEmpty ||
          await MessageImportSettings.smsEnabled() == false ||
          !await SmsReaderService.hasPermission()) {
        return;
      }
      final oldest = missing.values.reduce((a, b) => a.isBefore(b) ? a : b);
      final found = {
        for (final m in await SmsReaderService.read(
          from: oldest.subtract(const Duration(days: 1)),
        ))
          if (missing.containsKey(m.id)) m.id: m.snippet,
      };
      await MessageImportService.addMessageTexts(found);
      if (mounted) setState(() => _messages = {..._messages, ...found});
    } catch (_) {
      // The amount, date and account are still shown.
    }
  }

  PickerTransaction _details(Transaction t) => PickerTransaction(
    name: t.description.trim().isEmpty ? 'Payment' : t.description,
    amount: t.amount,
    date: t.date,
    account: _accountNames[t.accountId],
    message: _messages[t.id] ?? t.notes,
  );

  int _count(String type) => _transactions.where((t) => t.type == type).length;

  /// Moves to the other tab once this one is finished.
  void _showTypeWithWork() {
    final other = _type == 'expense' ? 'income' : 'expense';
    if (_count(_type) == 0 && _count(other) > 0) _type = other;
  }

  Category? _existing(String? name) =>
      MessageImportService.findCategory(_categories, name, _type);

  void _showMessage(String text, {SnackBarAction? action}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), action: action));
  }

  Future<void> _choose(List<Transaction> items, {String? suggestion}) async {
    final missing = _existing(suggestion) == null ? suggestion : null;
    final choice = await showCategoryPicker(
      context,
      type: _type,
      categories: _categories.where((c) => c.type == _type).toList(),
      missing: missing,
      selected: _existing(suggestion)?.name,
      currency: widget.currency,
      transactions: items.map(_details).toList(),
      tags: commonTags(items),
      onCreated: (c) {
        if (mounted) setState(() => _categories.add(c));
      },
    );
    if (choice == null || !mounted) return;
    await _save({choice.category.name: items}, tags: choice.tags);
  }

  Future<bool> _canSave() async {
    if (!DataManager.usesFirebase) return true;
    // Firestore waits for a connection before it confirms a save.
    final network = await Connectivity().checkConnectivity();
    return network.any((n) => n != ConnectivityResult.none);
  }

  Future<void> _save(
    Map<String, List<Transaction>> byCategory, {
    List<String>? tags,
  }) async {
    if (_saving) return;
    setState(() => _saving = true);
    final done = <Transaction>[];
    var message = "Couldn't save. Please try again.";
    try {
      if (await _canSave()) {
        for (final e in byCategory.entries) {
          done.addAll(await setCategory(e.value, e.key, tags: tags));
        }
        message = byCategory.length == 1
            ? '${done.length} added to '
                  '${[byCategory.keys.single, ...?tags].join(' · ')}'
            : '${done.length} transactions sorted';
      } else {
        message = "You're offline. Connect and try again.";
      }
    } catch (_) {
      // Whatever was saved before the error still counts; see [done].
    }
    if (!mounted) return;
    final ids = {for (final t in done) t.id};
    final originals = [
      for (final list in byCategory.values)
        ...list.where((t) => ids.contains(t.id)),
    ];
    setState(() {
      _saving = false;
      _transactions.removeWhere((t) => ids.contains(t.id));
      _selected.removeAll(ids);
      _showTypeWithWork();
    });
    _showMessage(
      message,
      action: done.isEmpty
          ? null
          : SnackBarAction(label: 'Undo', onPressed: () => _undo(originals)),
    );
  }

  Future<void> _undo(List<Transaction> originals) async {
    // The snackbar can outlive this page.
    try {
      if (!await _canSave()) {
        if (mounted) _showMessage("You're offline. Connect and try again.");
        return;
      }
      final restored = [for (final t in originals) t.copyWith()];
      await DataManager.updateTransactions(restored);
      if (!mounted) return;
      setState(() {
        _transactions.addAll(restored);
        _type = restored.first.type;
        _selected.clear();
      });
    } catch (_) {
      if (mounted) _showMessage("Couldn't undo. Please try again.");
    }
  }

  void _toggle(List<Transaction> items, bool select) => setState(() {
    for (final t in items) {
      select ? _selected.add(t.id) : _selected.remove(t.id);
    }
  });

  @override
  Widget build(BuildContext context) {
    final groups = UncategorizedGroup.of(
      _transactions.where((t) => t.type == _type).toList(),
    );
    // Suggestions that need no more questions: the category already exists.
    final ready = <String, List<Transaction>>{};
    for (final g in groups) {
      final category = _existing(g.suggestion);
      if (category != null) {
        ready.putIfAbsent(category.name, () => []).addAll(g.transactions);
      }
    }
    final chosen = _transactions
        .where((t) => _selected.contains(t.id))
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Choose categories'),
        flexibleSpace: Container(
          decoration: BoxDecoration(gradient: HeaderColors.gradientOf(context)),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _failed
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text("Couldn't load your transactions"),
                  TextButton(onPressed: _load, child: const Text('Try again')),
                ],
              ),
            )
          : _transactions.isEmpty
          ? const Center(
              child: EmptyState(
                icon: Icons.done_all,
                title: 'All sorted',
                subtitle: 'Every transaction has a category',
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              itemCount: groups.length + 1,
              itemBuilder: (_, i) => i == 0
                  ? _buildHeader(groups, ready)
                  : _buildGroup(groups[i - 1]),
            ),
      bottomNavigationBar: chosen.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: FilledButton.icon(
                  onPressed: _saving ? null : () => _choose(chosen),
                  icon: const Icon(Icons.sell_outlined),
                  label: Text(
                    'Choose category for ${chosen.length} selected',
                    textAlign: TextAlign.center,
                  ),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                  ),
                ),
              ),
            ),
    );
  }

  Widget _buildHeader(
    List<UncategorizedGroup> groups,
    Map<String, List<Transaction>> ready,
  ) {
    final cs = Theme.of(context).colorScheme;
    final shown = _count(_type);
    final all = _selected.length == shown;
    final readyCount = ready.values.fold(0, (sum, l) => sum + l.length);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_count('expense') > 0 && _count('income') > 0) ...[
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: 'expense',
                label: Text('Expense (${_count('expense')})'),
              ),
              ButtonSegment(
                value: 'income',
                label: Text('Income (${_count('income')})'),
              ),
            ],
            selected: {_type},
            onSelectionChanged: _saving
                ? null
                : (v) => setState(() {
                    _type = v.first;
                    _selected.clear();
                  }),
          ),
          const SizedBox(height: 12),
        ],
        Text(
          'Tap a name to choose its category. Tick several to sort them '
          'together.',
          style: TextStyle(
            fontSize: 13,
            color: cs.onSurface.withValues(alpha: 0.65),
          ),
        ),
        if (readyCount > 0) ...[
          const SizedBox(height: 12),
          FilledButton.tonalIcon(
            onPressed: _saving ? null : () => _save(ready),
            icon: const Icon(Icons.auto_awesome, size: 18),
            label: Text('Use suggestions for $readyCount'),
          ),
        ],
        Row(
          children: [
            Expanded(
              child: Text(
                '$shown left',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            TextButton(
              onPressed: _saving
                  ? null
                  : () => _toggle([
                      for (final g in groups) ...g.transactions,
                    ], !all),
              child: Text(all ? 'Clear' : 'Select all'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildGroup(UncategorizedGroup g) {
    final cs = Theme.of(context).colorScheme;
    final muted = cs.onSurface.withValues(alpha: 0.6);
    final items = g.transactions;
    final ticked = items.where((t) => _selected.contains(t.id)).length;
    final all = ticked == items.length;
    final suggested = _existing(g.suggestion);
    final date = DateFormat('d MMM yyyy');

    return Card(
      key: ValueKey('${g.type}|${items.last.id}'),
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      color: ticked > 0 ? cs.primaryContainer.withValues(alpha: 0.5) : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: ticked > 0 ? cs.primary : cs.outline.withValues(alpha: 0.2),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: _saving
                ? null
                : () => _choose(items, suggestion: g.suggestion),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 14, 8),
              child: Row(
                children: [
                  Checkbox(
                    tristate: true,
                    value: all
                        ? true
                        : ticked == 0
                        ? false
                        : null,
                    onChanged: _saving ? null : (_) => _toggle(items, !all),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          g.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          items.length == 1
                              ? date.format(items.single.date)
                              : '${items.length} transactions',
                          style: TextStyle(fontSize: 12, color: muted),
                        ),
                        if (items.length == 1 &&
                            _messages[items.single.id] != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            _messages[items.single.id]!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: muted),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    formatMoney(g.total, widget.currency),
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: g.type == 'income'
                          ? AppColors.income(context)
                          : AppColors.expense(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (g.suggestion != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(52, 0, 14, 8),
              child: ActionChip(
                visualDensity: VisualDensity.compact,
                avatar: Icon(
                  suggested?.iconData ?? Icons.add,
                  size: 16,
                  color: suggested?.colorData ?? cs.primary,
                ),
                label: Text(
                  suggested?.name ?? 'Add "${g.suggestion}"',
                  overflow: TextOverflow.ellipsis,
                ),
                onPressed: _saving
                    ? null
                    : () => suggested != null
                          ? _save({suggested.name: items})
                          : _choose(items, suggestion: g.suggestion),
              ),
            ),
          if (items.length > 1)
            ExpansionTile(
              dense: true,
              shape: const Border(),
              tilePadding: const EdgeInsets.fromLTRB(52, 0, 14, 0),
              title: Text(
                'Choose one by one',
                style: TextStyle(fontSize: 12, color: muted),
              ),
              children: [
                for (final t in items)
                  ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.fromLTRB(52, 0, 14, 0),
                    title: Text(
                      DateFormat('d MMM yyyy, hh:mm a').format(t.date),
                    ),
                    trailing: Text(
                      formatMoney(t.amount, widget.currency),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    onTap: _saving
                        ? null
                        : () => _choose([t], suggestion: g.suggestion),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
