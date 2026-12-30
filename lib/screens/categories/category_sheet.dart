import 'package:flutter/material.dart';

import '../../data/ready_categories.dart';
import '../../models/models.dart';
import '../../utils/logos.dart';
import '../../utils/uncategorized.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/logo_image.dart';
import '../../widgets/online_store.dart';
import '../../widgets/ready_category_row.dart';
import '../../widgets/soft_panel.dart';
import '../transactions/transactions_screens.dart'
    show saveNewCategory, showCategorySaveError, showQuickAddCategoryDialog;

/// What stands for "not sorted yet" in place of a category.
final _unsorted = Category(
  id: '',
  name: kUncategorized,
  icon: 'Category',
  color: '#8B5CF6',
);

/// Lets the user choose one of their categories, one the app knows, or make
/// their own. A new one is saved before it is returned. Null if they back out.
Future<Category?> showCategorySheet(
  BuildContext context, {
  required String type,
  required List<Category> categories,
  String? selected,
  bool offerUnsorted = false,
}) => showModalBottomSheet<Category>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  builder: (context) => Padding(
    // Keeps the sheet above the keyboard.
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: _CategorySheet(
      type: type,
      categories: categories,
      selected: selected,
      offerUnsorted: offerUnsorted,
    ),
  ),
);

class _CategorySheet extends StatefulWidget {
  final String type;
  final List<Category> categories;
  final String? selected;
  final bool offerUnsorted;

  const _CategorySheet({
    required this.type,
    required this.categories,
    required this.selected,
    required this.offerUnsorted,
  });

  @override
  State<_CategorySheet> createState() => _CategorySheetState();
}

class _CategorySheetState extends State<_CategorySheet> {
  final _search = TextEditingController();
  bool _saving = false;

  late final List<Category> _own = () {
    final seen = <String>{};
    return [
      for (final c in widget.categories)
        if (c.isFor(widget.type) && seen.add(c.name)) c,
    ];
  }();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _use(ReadyCategory ready) async {
    if (_saving) return;
    setState(() => _saving = true);
    final created = ready.create(
      widget.type,
      id: DateTime.now().millisecondsSinceEpoch.toString(),
    );
    try {
      await saveNewCategory(created);
      if (mounted) Navigator.pop(context, created);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      showCategorySaveError(context);
    }
  }

  Future<void> _make() async {
    final created = await showQuickAddCategoryDialog(
      context,
      type: widget.type,
      existingNames: [for (final c in _own) c.name],
      initialName: _search.text.trim(),
    );
    if (created != null && mounted) Navigator.pop(context, created);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final search = _search.text.trim().toLowerCase();
    final own = _own.where((c) => c.name.toLowerCase().contains(search));
    final groups = [
      for (final g in ReadyCategory.missingIn(_own, widget.type))
        (
          name: g.name,
          categories: g.categories.where((r) => r.has(search)).toList(),
        ),
    ].where((g) => g.categories.isNotEmpty);
    final unsorted =
        widget.offerUnsorted &&
        kUncategorizedLabel.toLowerCase().contains(search);
    return AppBottomSheetShell(
      title: 'Choose a category',
      maxHeightFraction: 0.9,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              hintText: 'Search categories',
              prefixIcon: Icon(Icons.search),
              isDense: true,
              border: OutlineInputBorder(),
            ),
          ),
          if (_saving) const LinearProgressIndicator(minHeight: 2),
          const SizedBox(height: 12),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (own.isNotEmpty) const ListTitle('Your categories'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 2,
                    children: [
                      for (final c in own)
                        ChoiceChip(
                          avatar: CategoryLogo.small(c),
                          label: Text(c.name),
                          showCheckmark: false,
                          selected: c.name == widget.selected,
                          onSelected: (_) => Navigator.pop(context, c),
                        ),
                      ActionChip(
                        avatar: Icon(Icons.add, size: 16, color: cs.primary),
                        label: Text(
                          search.isEmpty
                              ? 'Add New Category'
                              : 'Add "${_search.text.trim()}"',
                        ),
                        onPressed: _make,
                      ),
                    ],
                  ),
                  if (unsorted)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 4,
                        ),
                        leading: LogoImage(
                          Logos.of(_unsorted),
                          name: kUncategorized,
                          color: _unsorted.colorData,
                        ),
                        title: const Text(kUncategorizedLabel),
                        subtitle: const Text('Decide later'),
                        selected: widget.selected == kUncategorized,
                        onTap: () => Navigator.pop(context, _unsorted),
                      ),
                    ),
                  for (final g in groups) ...[
                    const SizedBox(height: 16),
                    ListTitle(g.name),
                    SoftPanel(
                      margin: EdgeInsets.zero,
                      child: Column(
                        children: [
                          for (final r in g.categories)
                            ReadyCategoryRow(
                              r,
                              alike: r.alike(_own, widget.type),
                              onTap: _saving ? null : () => _use(r),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The category of a transaction in a form. Tapping it opens the sheet above.
class CategoryField extends StatelessWidget {
  final String type;
  final List<Category> categories;

  /// Its name. Null when nothing is chosen.
  final String? value;

  /// Called with what was chosen, which may not be in [categories] yet.
  final ValueChanged<Category> onChanged;

  const CategoryField({
    super.key,
    required this.type,
    required this.categories,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final category = value == kUncategorized
        ? _unsorted
        : categories.where((c) => c.name == value && c.isFor(type)).firstOrNull;
    final ownMoney =
        category != null &&
        (ReadyCategory.named(category.name)?.ownMoney ?? false);
    return Semantics(
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          // So the keyboard doesn't come back after the sheet.
          FocusScope.of(context).unfocus();
          final chosen = await showCategorySheet(
            context,
            type: type,
            categories: categories,
            selected: value,
            offerUnsorted: true,
          );
          if (chosen != null && context.mounted) onChanged(chosen);
        },
        child: InputDecorator(
          isEmpty: category == null,
          decoration: InputDecoration(
            labelText: 'Category',
            hintText: 'Choose a category',
            floatingLabelBehavior: FloatingLabelBehavior.always,
            border: const OutlineInputBorder(),
            suffixIcon: const Icon(Icons.arrow_drop_down),
            helperText: ownMoney
                ? 'This counts as spent. If the money only moved between your '
                      'own accounts and cards, choose Transfer above.'
                : null,
            helperMaxLines: 4,
          ),
          child: category == null
              ? null
              : Row(
                  children: [
                    CategoryLogo.small(category, size: 24),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        category.name,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
