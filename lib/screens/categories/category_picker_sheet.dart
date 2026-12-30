import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../data/ready_categories.dart';
import '../../models/models.dart';
import '../../services/message_import_service.dart';
import '../../theme/app_colors.dart';
import '../../utils/money_format.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/logo_image.dart';
import '../../widgets/online_store.dart';
import '../../widgets/tag_picker.dart';
import '../transactions/transactions_screens.dart'
    show saveNewCategory, showCategorySaveError, showQuickAddCategoryDialog;
import 'category_sheet.dart';

/// A transaction shown above the categories, so the user can recognise it.
class PickerTransaction {
  final String name;
  final double amount;
  final DateTime date;

  /// The account or card it went through.
  final String? account;

  /// The bank's message, or whatever else is known about it.
  final String? message;

  const PickerTransaction({
    required this.name,
    required this.amount,
    required this.date,
    this.account,
    this.message,
  });
}

/// What the user chose: one category, and any tags under it.
typedef CategoryChoice = ({Category category, List<String> tags});

/// Lets the user pick or create a category and, if they like, add tags. Null
/// if they back out. [missing] is a suggested name that isn't in [categories]
/// yet. [onCreated] is called for every category made here, even if the user
/// then backs out, since it's already saved.
Future<CategoryChoice?> showCategoryPicker(
  BuildContext context, {
  required String type,
  required List<Category> categories,
  required List<PickerTransaction> transactions,
  required String currency,
  required ValueChanged<Category> onCreated,
  String? missing,
  String? selected,
  List<String> tags = const [],
}) => showModalBottomSheet<CategoryChoice>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  builder: (_) => _CategoryPickerSheet(
    type: type,
    categories: categories,
    transactions: transactions,
    currency: currency,
    onCreated: onCreated,
    missing: missing,
    selected: selected,
    tags: tags,
  ),
);

class _CategoryPickerSheet extends StatefulWidget {
  final String type;
  final List<Category> categories;
  final List<PickerTransaction> transactions;
  final String currency;
  final ValueChanged<Category> onCreated;
  final String? missing;
  final String? selected;
  final List<String> tags;

  const _CategoryPickerSheet({
    required this.type,
    required this.categories,
    required this.transactions,
    required this.currency,
    required this.onCreated,
    required this.missing,
    required this.selected,
    required this.tags,
  });

  @override
  State<_CategoryPickerSheet> createState() => _CategoryPickerSheetState();
}

class _CategoryPickerSheetState extends State<_CategoryPickerSheet> {
  late final List<Category> _categories = [...widget.categories];
  late String? _selected = widget.selected;
  late List<String> _tags = [...widget.tags];

  Category? get _category =>
      _categories.where((c) => c.name == _selected).firstOrNull;

  void _select(String name) => setState(() {
    _selected = name;
    _tags = _tags.where((t) => t != name).toList();
  });

  void _add(Category created) {
    widget.onCreated(created);
    if (mounted) setState(() => _categories.add(created));
  }

  Future<void> _create(String name) async {
    final created = await showQuickAddCategoryDialog(
      context,
      type: widget.type,
      existingNames: [for (final c in _categories) c.name],
      initialName: name,
    );
    if (created == null) return;
    _add(created);
    if (mounted) _select(created.name);
  }

  bool _saving = false;

  /// Adds the one the app has for what was suggested.
  Future<void> _use(ReadyCategory ready) async {
    if (_saving) return;
    _saving = true;
    final created = ready.create(
      widget.type,
      id: DateTime.now().millisecondsSinceEpoch.toString(),
    );
    try {
      await saveNewCategory(created);
      _add(created);
      if (mounted) _select(created.name);
    } catch (_) {
      if (mounted) showCategorySaveError(context);
    } finally {
      _saving = false;
    }
  }

  Future<void> _more() async {
    final chosen = await showCategorySheet(
      context,
      type: widget.type,
      categories: _categories,
      selected: _selected,
    );
    if (chosen == null) return;
    if (!_categories.any((c) => c.id == chosen.id)) _add(chosen);
    if (mounted) _select(chosen.name);
  }

  @override
  Widget build(BuildContext context) {
    final missing =
        MessageImportService.findCategory(
              _categories,
              widget.missing,
              widget.type,
            ) ==
            null
        ? widget.missing
        : null;
    final ready = ReadyCategory.answering(missing, widget.type);
    final category = _category;
    return AppBottomSheetShell(
      title: 'Choose a category',
      subtitle: widget.transactions.length == 1
          ? null
          : 'Applies to these ${widget.transactions.length} transactions.',
      footer: FilledButton(
        onPressed: category == null
            ? null
            : () => Navigator.pop(context, (category: category, tags: _tags)),
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        child: Text(category == null ? 'Choose a category to save' : 'Save'),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _TransactionDetails(
              transactions: widget.transactions,
              income: widget.type == 'income',
              currency: widget.currency,
            ),
            const SizedBox(height: 16),
            const Text(
              'Category',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final c in _categories)
                  ChoiceChip(
                    avatar: CategoryLogo.small(c),
                    label: Text(c.name),
                    showCheckmark: false,
                    selected: c.name == _selected,
                    onSelected: (_) => _select(c.name),
                  ),
                if (ready != null)
                  ActionChip(
                    avatar: LogoImage(
                      ready.logo,
                      name: ready.name,
                      color: Color(ready.color),
                      size: 20,
                      small: true,
                    ),
                    label: Text('Add "${ready.name}"'),
                    onPressed: () => _use(ready),
                  )
                else if (missing != null)
                  ActionChip(
                    avatar: const Icon(Icons.add, size: 16),
                    label: Text('Add "$missing"'),
                    onPressed: () => _create(missing),
                  ),
                ActionChip(
                  avatar: const Icon(Icons.apps, size: 16),
                  label: const Text('More categories'),
                  onPressed: _more,
                ),
              ],
            ),
            const SizedBox(height: 16),
            TagPicker(
              category: _selected ?? '',
              selected: _tags,
              onChanged: (tags) => setState(() => _tags = tags),
            ),
          ],
        ),
      ),
    );
  }
}

class _TransactionDetails extends StatefulWidget {
  final List<PickerTransaction> transactions;
  final bool income;
  final String currency;

  const _TransactionDetails({
    required this.transactions,
    required this.income,
    required this.currency,
  });

  @override
  State<_TransactionDetails> createState() => _TransactionDetailsState();
}

class _TransactionDetailsState extends State<_TransactionDetails> {
  static const _few = 2;
  bool _showAll = false;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final all = widget.transactions;
    final shown = _showAll ? all : all.take(_few).toList();
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, t) in shown.indexed) ...[
            if (i > 0) const Divider(height: 20),
            _row(cs, t),
          ],
          if (all.length > _few)
            TextButton(
              onPressed: () => setState(() => _showAll = !_showAll),
              child: Text(_showAll ? 'Show fewer' : 'Show all ${all.length}'),
            ),
        ],
      ),
    );
  }

  Widget _row(ColorScheme cs, PickerTransaction t) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              t.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${widget.income ? '+' : '-'}${formatMoney(t.amount, widget.currency)}',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: widget.income
                  ? AppColors.income(context)
                  : AppColors.expense(context),
            ),
          ),
        ],
      ),
      const SizedBox(height: 2),
      Text(
        [
          DateFormat('EEE, d MMM yyyy, hh:mm a').format(t.date),
          if (t.account != null) t.account!,
        ].join(' · '),
        style: TextStyle(
          fontSize: 12,
          color: cs.onSurface.withValues(alpha: 0.6),
        ),
      ),
      if (t.message != null) ...[
        const SizedBox(height: 6),
        Text(
          t.message!,
          maxLines: widget.transactions.length == 1 ? null : 3,
          overflow: widget.transactions.length == 1
              ? null
              : TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            color: cs.onSurface.withValues(alpha: 0.8),
          ),
        ),
      ],
    ],
  );
}
