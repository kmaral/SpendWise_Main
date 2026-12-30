import 'dart:async';
import 'package:flutter/material.dart';

import '../../data/data_manager.dart';
import '../../data/ready_categories.dart';
import '../../models/models.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/details_sheet.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/logo_image.dart';
import '../../widgets/logo_picker.dart';
import '../../widgets/online_store.dart';
import '../../widgets/ready_category_row.dart';
import '../../widgets/soft_panel.dart';
import '../../utils/logos.dart';
import '../../utils/online_orders.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_customization.dart';
import '../../utils/budget.dart';
import '../../utils/period.dart';
import '../../widgets/budget_fields.dart';
import '../budget/budget_screen.dart';
import '../../widgets/period_navigator.dart';
import '../../utils/copy_item.dart';
import '../../utils/form_validators.dart';
import '../../utils/money_format.dart';
import '../../utils/recently_deleted.dart';
import '../../utils/save_once.dart';

class CategoriesScreen extends StatefulWidget {
  final String currency;

  const CategoriesScreen({super.key, required this.currency});

  @override
  State<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends State<CategoriesScreen>
    with
        SingleTickerProviderStateMixin,
        PeriodPage,
        ReloadsRestored,
        SaveOnce {
  @override
  void reloadRestored() {
    _load();
    _loadTransactions();
  }

  @override
  PeriodArea get periodArea => PeriodArea.dashboard;

  /// A day or week shows how its whole month is doing.
  bool get _wholeMonth => period.budgetMonths == null;

  BudgetUse? _useOf(Category c) => budgetUse(c, period, _transactions);

  List<Category> _categories = [];

  /// For what each category came to.
  List<Transaction> _transactions = [];
  StreamSubscription<List<Category>>? _categoriesSubscription;
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(() {
      if (!_tabController.indexIsChanging) setState(() {});
    });
    _setupRealtimeListeners();
    // Fallback one-shot load only if streams aren't available (e.g. Firebase
    // disabled). When streams are wired, their first emission fills the list.
    if (DataManager.watchCategories() == null) _load();
    _loadTransactions();
  }

  @override
  void dispose() {
    _categoriesSubscription?.cancel();
    _tabController.dispose();
    super.dispose();
  }

  void _setupRealtimeListeners() {
    final categoriesStream = DataManager.watchCategories();
    if (categoriesStream != null) {
      _categoriesSubscription = categoriesStream.listen((categories) {
        if (mounted) {
          setState(() {
            _categories = categories;
          });
        }
      });
    }
  }

  Future<void> _loadTransactions() async {
    final all = await DataManager.getTransactions();
    // Firestore reads come back empty when they fail; keep what was shown.
    if (mounted && all.isNotEmpty) setState(() => _transactions = all);
  }

  Future<void> _load() async {
    final cats = await DataManager.getCategories();
    if (!mounted) return;
    setState(() => _categories = cats);
  }

  @override
  Widget build(BuildContext context) {
    final expenseCats = _categories.where((c) => !c.isIncome).toList();
    final incomeCats = _categories.where((c) => c.isIncome).toList();

    return Scaffold(
      appBar: AppBar(
        title: const LogoTitle('Manage Categories'),
        actions: [
          IconButton(
            tooltip: 'Budget',
            icon: const Icon(Icons.donut_large_outlined),
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) =>
                      BudgetScreen(currency: widget.currency, period: period),
                ),
              );
              if (mounted) _load();
            },
          ),
        ],
        elevation: 0,
        flexibleSpace: Container(
          decoration: BoxDecoration(
            gradient: HeaderColors.gradientOf(context),
          ),
        ),
        bottom: TabBar(
          controller: _tabController,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white.withValues(alpha: 0.65),
          indicatorColor: Colors.white,
          indicatorWeight: 3,
          tabs: [
            Tab(text: 'Expense (${expenseCats.length})'),
            Tab(text: 'Income (${incomeCats.length})'),
          ],
        ),
      ),
      body: Column(
        children: [
          PeriodNavigator(selected: period, onChanged: setPeriod),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildCategoryList(expenseCats, 'expense'),
                _buildCategoryList(incomeCats, 'income'),
              ],
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final activeType = _tabController.index == 0 ? 'expense' : 'income';
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => AddCategoryScreen(
                currency: widget.currency,
                initialType: activeType,
              ),
            ),
          );
          if (mounted) _load();
        },
        icon: const Icon(Icons.add),
        label: Text(
          'Add ${_tabController.index == 0 ? 'Expense' : 'Income'}',
        ),
      ),
    );
  }

  /// The groups below that are open.
  final _openGroups = <String>{};

  /// The categories the app knows that aren't in [own] yet.
  List<Widget> _more(List<Category> own, String type) {
    final groups = ReadyCategory.missingIn(own, type);
    final all = [for (final g in groups) ...g.categories];
    return [
      const SizedBox(height: 8),
      Row(
        children: [
          Expanded(child: ListTitle('More categories (${all.length})')),
          if (all.isNotEmpty)
            TextButton(
              onPressed: () => _addAll(all, own, type),
              child: const Text('Add all'),
            ),
        ],
      ),
      for (final g in groups)
        FoldingPanel(
          logo: LogoImage(
            g.categories.first.logo,
            name: g.name,
            color: Color(g.categories.first.color),
          ),
          title: g.name,
          caption: '${g.categories.length} to add',
          amount: const SizedBox.shrink(),
          open: _openGroups.contains(g.name),
          onToggle: () => setState(
            () => _openGroups.contains(g.name)
                ? _openGroups.remove(g.name)
                : _openGroups.add(g.name),
          ),
          rows: () => [
            for (final r in g.categories)
              ReadyCategoryRow(
                r,
                alike: r.alike(own, type),
                onTap: () => _addOne(r, own, type),
              ),
            if (g.categories.length > 1)
              TextButton(
                onPressed: () => _addAll(g.categories, own, type),
                child: Text('Add these ${g.categories.length}'),
              ),
          ],
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
        child: Row(
          children: [
            LogoImage(
              Logos.named(kUncategorizedLabel),
              name: kUncategorizedLabel,
              color: ColorChoice.colors[11],
              size: 34,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '$kUncategorizedLabel is always there: choose it in a '
                'transaction to decide later.',
                style: fadedText(context),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  Future<void> _addOne(
    ReadyCategory ready,
    List<Category> own,
    String type,
  ) async {
    final alike = ready.alike(own, type);
    if (alike == null) return _addReady([ready], type);
    final rename = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('You already have "${alike.name}"'),
        content: Text(
          'Rename it to "${ready.name}"? Its transactions and budget stay '
          'with it. Or keep both.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep both'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Rename'),
          ),
        ],
      ),
    );
    if (rename == null || !mounted) return;
    if (!rename) return _addReady([ready], type);
    await saveOnce(() async {
      await DataManager.updateCategory(
        alike,
        alike.copyWith(
          name: ready.name,
          icon: Category.iconOfLogo(ready.logo),
          updatedAt: DateTime.now(),
        ),
      );
      await Future.wait([_load(), _loadTransactions()]);
      _say('"${alike.name}" is now "${ready.name}"');
    });
  }

  /// Leaves out what the user has under another name.
  Future<void> _addAll(
    List<ReadyCategory> all,
    List<Category> own,
    String type,
  ) async {
    final wanted = [
      for (final r in all)
        if (r.alike(own, type) == null) r,
    ];
    if (wanted.isEmpty) {
      return _say('You have these under other names. Tap one to add it.');
    }
    await _addReady(wanted, type, left: all.length - wanted.length);
  }

  Future<void> _addReady(
    List<ReadyCategory> ready,
    String type, {
    int left = 0,
  }) => saveOnce(() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final added = [
      for (final (i, r) in ready.indexed) r.create(type, id: '${now + i}'),
    ];
    await DataManager.addCategories(added).timeout(const Duration(seconds: 15));
    await _load();
    _say(
      [
        added.length == 1
            ? '"${added.single.name}" added'
            : '${added.length} categories added',
        if (left > 0) '$left left out: you have them under other names',
      ].join('. '),
      undo: () => saveOnce(() async {
        for (final c in added) {
          await DataManager.deleteCategory(c.id);
        }
        await _load();
      }),
    );
  });

  void _say(String text, {VoidCallback? undo}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          action: undo == null
              ? null
              : SnackBarAction(label: 'Undo', onPressed: undo),
        ),
      );
  }

  Widget _buildCategoryList(List<Category> cats, String type) {
    if (cats.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
        children: [
          EmptyState(
            icon: type == 'expense' ? Icons.arrow_upward : Icons.arrow_downward,
            title:
                'No ${type == 'expense' ? 'expense' : 'income'} categories yet',
            subtitle: 'Tap + to make one, or add some from below',
          ),
          ..._more(cats, type),
        ],
      );
    }
    final used = <String, List<Transaction>>{};
    for (final t in _transactions) {
      if (t.type == type && period.contains(t.date)) {
        used.putIfAbsent(t.category, () => []).add(t);
      }
    }
    double spent(Category c) =>
        used[c.name]?.fold<double>(0, (s, t) => s + t.amount) ?? 0;
    // The ones used most first, then the rest by name.
    final sorted = [...cats]
      ..sort((a, b) {
        final byAmount = spent(b).compareTo(spent(a));
        return byAmount != 0
            ? byAmount
            : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    // Those nothing was ever recorded under are kept apart.
    final unused = [
      if (_transactions.isNotEmpty)
        for (final c in sorted)
          if (!_isUsed(c)) c,
    ];
    final inUse = sorted.where((c) => !unused.contains(c));
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
      children: [
        _summary(cats, spent, income: type == 'income'),
        const SizedBox(height: 18),
        if (inUse.isNotEmpty)
          SoftPanel(
            child: Column(
              children: [
                for (final c in inUse)
                  _row(c, used[c.name] ?? const [], spent(c)),
              ],
            ),
          ),
        if (unused.isNotEmpty) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: ListTitle('Not used yet (${unused.length})')),
              TextButton(
                onPressed: () => _removeUnused(unused),
                child: const Text('Remove…'),
              ),
            ],
          ),
          SoftPanel(
            child: Column(
              children: [for (final c in unused) _row(c, const [], 0)],
            ),
          ),
        ],
        ..._more(cats, type),
      ],
    );
  }

  bool _isUsed(Category c) =>
      (c.budgetLimit ?? 0) > 0 ||
      _transactions.any(
        (t) =>
            t.category == c.name && c.isFor(t.type) || t.tags.contains(c.name),
      );

  Future<void> _removeUnused(List<Category> unused) async {
    final chosen = await showDialog<Set<String>>(
      context: context,
      builder: (_) => _RemoveCategoriesDialog(unused),
    );
    if (chosen == null || chosen.isEmpty || !mounted) return;
    final deleted = <DeletedItem>[];
    try {
      for (final category in unused.where((c) => chosen.contains(c.id))) {
        deleted.add(await RecentlyDeleted.category(category));
        if (!mounted) return;
        setState(() => _categories = [
          for (final c in _categories)
            if (c.id != category.id) c,
        ]);
      }
      if (mounted) showDeleted(context, deleted);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Couldn't remove all of them")),
      );
    }
  }

  String _money(double v) => formatMoney(v, widget.currency, decimals: 0);

  Widget _summary(
    List<Category> cats,
    double Function(Category) spent, {
    required bool income,
  }) {
    final total = cats.fold(0.0, (s, c) => s + spent(c));
    // Those set for a year only count when a year is shown.
    final uses = [
      for (final c in cats)
        if (!c.budgetYearly || period.unit == PeriodUnit.year) ?_useOf(c),
    ];
    final budget = uses.fold(0.0, (s, u) => s + u.limit);
    final against = uses.fold(0.0, (s, u) => s + u.spent);
    final share = budget > 0 ? against / budget : 0.0;
    final left = budget - against;
    return GlassCard(
      label: income ? 'Received' : 'Spent',
      count: '${cats.length} categor${cats.length == 1 ? 'y' : 'ies'}',
      amount: _money(total),
      stats: [
        if (budget > 0) ...[
          (_wholeMonth ? 'Month budgets' : 'Budgets', _money(budget), null),
          (
            left < 0
                ? 'Over budget'
                : _wholeMonth
                ? 'Left in the month'
                : 'Budget left',
            _money(left.abs()),
            left < 0 ? AppColors.expenseDark : null,
          ),
        ],
      ],
      parts: [
        if (budget > 0 && share <= 1) ...[
          (label: 'Used', share: share, color: GlassCard.orange),
          (label: 'Left', share: 1 - share, color: GlassCard.aqua),
        ],
      ],
    );
  }

  Color _budgetColor(double spent, double limit) => spent > limit
      ? AppColors.expense(context)
      : spent > limit * 0.7
      ? AppColors.warning(context)
      : AppColors.income(context);

  Widget _row(Category c, List<Transaction> used, double spent) {
    final use = _useOf(c);
    final limit = use?.limit ?? 0, towards = use?.spent ?? 0;
    final elsewhere = use != null && use.period != period;
    final count = '${used.length} transaction${used.length == 1 ? '' : 's'}';
    final stores = {for (final t in used) ?OnlineStores.of(t)};
    return SoftRow(
      logo: CategoryLogo(c, size: 42),
      title: c.name,
      caption: [
        if (used.isNotEmpty)
          count
        else if (limit == 0 && _isUsed(c))
          'Not used ${period.inWords}',
        if (elsewhere)
          '${_money(towards)} of ${_money(limit)} in ${use.period.label}'
        else if (limit > 0 && used.isEmpty)
          'Budget ${_money(limit)}',
      ].join(' · '),
      progress: limit > 0 ? towards / limit : null,
      progressColor: limit > 0 ? _budgetColor(towards, limit) : null,
      amount: used.isEmpty
          ? null
          : AmountAndNote(
              _money(spent),
              note: limit > 0 && !elsewhere ? 'of ${_money(limit)}' : null,
            ),
      // Where the money of this category went.
      below: stores.isEmpty
          ? null
          : Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                spacing: 6,
                children: [
                  for (final s in stores.take(6)) StoreLogo.small(s, size: 20),
                ],
              ),
            ),
      onTap: () => _open(c, used, spent),
    );
  }

  Future<void> _open(Category c, List<Transaction> used, double spent) async {
    final use = _useOf(c);
    final ever = _transactions.where((t) => t.category == c.name);
    final tags = {for (final t in ever) ...t.tags}.toList()..sort();
    final stores = {for (final t in ever) ?OnlineStores.of(t)?.name}.toList()
      ..sort();
    final income = c.isIncome;
    final action = await DetailsSheet<String>(
      kind: income ? 'Income category' : 'Expense category',
      logo: CategoryLogo(c, size: 48),
      title: c.name,
      amount: _money(spent),
      note: '${income ? 'Received' : 'Spent'} ${period.inWords}',
      facts: [
        (
          c.budgetYearly ? 'Yearly budget' : 'Monthly budget',
          use == null ? 'Not set' : _money(c.budgetAmount!),
        ),
        if (use != null)
          (
            '${use.spent > use.limit ? 'Over budget' : 'Budget left'}'
                '${use.period != period ? ' in ${use.period.label}' : ''}',
            _money((use.limit - use.spent).abs()),
          ),
        ('Section', income ? null : BudgetSection.of(c).label),
        ('Transactions ${period.inWords}', '${used.length}'),
        ('Transactions in all', '${ever.length}'),
        ('Tags', tags.join(', ')),
        ('Stores', stores.join(', ')),
      ],
      actions: const [
        (
          value: 'edit',
          label: 'Edit',
          icon: Icons.edit_outlined,
          danger: false,
        ),
        (value: 'copy', label: 'Copy', icon: Icons.copy, danger: false),
        (
          value: 'delete',
          label: 'Delete',
          icon: Icons.delete_outline,
          danger: true,
        ),
      ],
    ).show(context);
    if (action == null || !mounted) return;
    if (action == 'delete') return _delete(c);
    await Navigator.push<Object?>(
      context,
      MaterialPageRoute<Object?>(
        builder: (_) => action == 'edit'
            ? EditCategoryScreen(category: c, currency: widget.currency)
            : AddCategoryScreen(
                currency: widget.currency,
                initialType: income ? 'income' : 'expense',
                copyFrom: c,
              ),
      ),
    );
    if (!mounted) return;
    _load();
    _loadTransactions();
  }

  Future<void> _delete(Category cat) async {
    final linked = _transactions
        .where((t) => t.category == cat.name && cat.isFor(t.type))
        .length;
    final confirmed = await confirmDelete(
      context,
      kind: DeletedKind.category,
      name: cat.name,
      linked: linked,
    );
    if (!confirmed) return;
    final deleted = await RecentlyDeleted.category(cat);
    if (!mounted) return;
    setState(() => _categories.removeWhere((c) => c.id == cat.id));
    showDeleted(context, [deleted]);
  }
}

class _RemoveCategoriesDialog extends StatefulWidget {
  final List<Category> categories;

  const _RemoveCategoriesDialog(this.categories);

  @override
  State<_RemoveCategoriesDialog> createState() =>
      _RemoveCategoriesDialogState();
}

class _RemoveCategoriesDialogState extends State<_RemoveCategoriesDialog> {
  late final _chosen = {for (final c in widget.categories) c.id};

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Remove unused categories'),
    contentPadding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
    content: SizedBox(
      width: double.maxFinite,
      child: ListView(
        shrinkWrap: true,
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'No transaction uses these. Untick the ones to keep. The rest '
              'can be brought back for 30 days, in Settings under Backup.',
            ),
          ),
          for (final c in widget.categories)
            CheckboxListTile(
              value: _chosen.contains(c.id),
              secondary: CategoryLogo(c, size: 34),
              title: Text(c.name),
              onChanged: (keep) => setState(
                () => keep! ? _chosen.add(c.id) : _chosen.remove(c.id),
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      TextButton(
        onPressed: _chosen.isEmpty
            ? null
            : () => Navigator.pop(context, _chosen),
        style: TextButton.styleFrom(
          foregroundColor: Theme.of(context).colorScheme.error,
        ),
        child: Text('Delete ${_chosen.length}'),
      ),
    ],
  );
}

class AddCategoryScreen extends StatefulWidget {
  final String currency;
  final String initialType;

  /// Fills the form in from this one.
  final Category? copyFrom;

  const AddCategoryScreen({
    super.key,
    required this.currency,
    this.initialType = 'expense',
    this.copyFrom,
  });

  @override
  State<AddCategoryScreen> createState() => _AddCategoryScreenState();
}

class _AddCategoryScreenState extends State<AddCategoryScreen>
    with SaveOnce, _CategoryForm {
  @override
  void initState() {
    super.initState();
    _type = widget.initialType;
    if (widget.copyFrom case final from?) _fillIn(from);
  }

  @override
  Widget build(BuildContext context) => _page(
    title: widget.copyFrom == null ? 'Add Category' : 'Copy Category',
    currency: widget.currency,
    button: 'Add Category',
    save: _save,
  );

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final category = _filled(
      Category(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        name: '',
        icon: 'Category',
        color: '',
        createdAt: DateTime.now(),
      ),
    );
    if (await _isNameTaken(category)) {
      if (mounted) _showNameTaken(context, category.name);
      return;
    }
    await DataManager.addCategory(category);

    if (mounted) Navigator.pop(context, true);
  }
}

class EditCategoryScreen extends StatefulWidget {
  final Category category;
  final String currency;

  const EditCategoryScreen({
    super.key,
    required this.category,
    required this.currency,
  });

  @override
  State<EditCategoryScreen> createState() => _EditCategoryScreenState();
}

class _EditCategoryScreenState extends State<EditCategoryScreen>
    with SaveOnce, _CategoryForm {
  @override
  void initState() {
    super.initState();
    _fillIn(widget.category);
  }

  @override
  Widget build(BuildContext context) => _page(
    title: 'Edit Category',
    currency: widget.currency,
    button: 'Update Category',
    save: _update,
    actions: [
      CopyButton(
        onPressed: () => saveOnce(
          () => openCopy(
            context,
            AddCategoryScreen(
              currency: widget.currency,
              copyFrom: widget.category,
            ),
          ),
        ),
      ),
    ],
  );

  Future<void> _update() async {
    if (!_formKey.currentState!.validate()) return;
    final updated = _filled(widget.category).copyWith(updatedAt: DateTime.now());

    if (await _isNameTaken(updated)) {
      if (mounted) _showNameTaken(context, updated.name);
      return;
    }
    await DataManager.updateCategory(widget.category, updated);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Category "${updated.name}" updated')),
      );
      Navigator.pop(context);
    }
  }
}

/// The form both pages above share.
mixin _CategoryForm<T extends StatefulWidget> on State<T>, SaveOnce<T> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _budgetCtrl = TextEditingController();
  Color _color = ColorChoice.colors[5];
  String _type = 'expense';
  bool _hasBudget = false, _yearly = false;

  /// The part of the budget chosen; null goes by the name.
  BudgetSection? _section;

  /// The logo chosen; null goes by the name.
  String? _logo;

  /// What it had before there were logos, for one whose name says nothing.
  String _icon = '';

  void _fillIn(Category from) {
    _type = from.isIncome ? 'income' : 'expense';
    _nameCtrl.text = from.name;
    _color = from.colorData;
    _logo = from.logo;
    if (_logo == null) _icon = from.icon;
    _hasBudget = from.budgetLimit != null;
    _yearly = from.budgetYearly;
    _budgetCtrl.text = editableNumber(from.budgetAmount);
    _section = BudgetSection.values.asNameMap()[from.section];
  }

  Category _filled(Category category) {
    final color = _color.toARGB32();
    return category.copyWith(
      name: _nameCtrl.text.trim(),
      icon: _logo != null
          ? Category.iconOfLogo(_logo!)
          : _icon.isEmpty
          ? 'Category'
          : _icon,
      color: '#${(color & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}',
      type: _type,
      colorValue: color,
      budgetLimit: _hasBudget
          ? double.parse(_budgetCtrl.text) / (_yearly ? 12 : 1)
          : null,
      budgetYearly: _yearly,
      clearBudget: !_hasBudget,
      section: _section?.name,
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _budgetCtrl.dispose();
    super.dispose();
  }

  Widget _page({
    required String title,
    required String currency,
    required String button,
    required Future<void> Function() save,
    List<Widget> actions = const [],
  }) {
    final automatic = Logos.named(_nameCtrl.text, was: _icon);
    return Scaffold(
      appBar: AppBar(
        title: LogoTitle(title),
        actions: actions,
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
              ],
              selected: {_type},
              onSelectionChanged: (v) => setState(() => _type = v.first),
            ),
            const SizedBox(height: 16),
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
                    decoration: const InputDecoration(
                      labelText: 'Category Name',
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) =>
                        v?.trim().isEmpty ?? true ? 'Enter a name' : null,
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
            SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              title: const Text('Set Budget Limit'),
              value: _hasBudget,
              onChanged: (v) => setState(() => _hasBudget = v),
            ),
            if (_hasBudget) ...[
              TextFormField(
                controller: _budgetCtrl,
                decoration: InputDecoration(
                  labelText: 'Budget Limit',
                  border: const OutlineInputBorder(),
                  prefixText: currency,
                ),
                keyboardType: TextInputType.number,
                validator: validateAmount,
              ),
              const SizedBox(height: 10),
              MonthOrYear(
                yearly: _yearly,
                onChanged: (v) => setState(() => _yearly = v),
              ),
            ],
            if (_type == 'expense') ...[
              DetailsSheet.heading('Budget section'),
              SectionChoice(
                selected:
                    _section ??
                    BudgetSection.of(
                      Category(
                        id: '',
                        name: _nameCtrl.text,
                        icon: _icon,
                        color: '',
                      ),
                    ),
                onChanged: (s) => setState(() => _section = s),
              ),
            ],
            DetailsSheet.heading('Logo'),
            LogoPicker(
              selected: _logo,
              automatic: automatic,
              name: _nameCtrl.text,
              color: _color,
              income: _type == 'income',
              onChanged: (logo) => setState(() => _logo = logo),
            ),
            DetailsSheet.heading('Colour in charts'),
            ColorChoice(
              selected: _color,
              onChanged: (color) => setState(() => _color = color),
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
              onPressed: () => saveOnce(save),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.all(16),
              ),
              child: Text(button),
            ),
          ),
        ),
      ),
    );
  }
}

/// Transactions refer to a category by name, so two can't share one.
Future<bool> _isNameTaken(Category category) async =>
    (await DataManager.getCategories()).any(
      (c) =>
          c.id != category.id &&
          c.isIncome == category.isIncome &&
          c.name.trim().toLowerCase() == category.name.toLowerCase(),
    );

void _showNameTaken(BuildContext context, String name) =>
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text('You already have a category named "$name"')),
      );
