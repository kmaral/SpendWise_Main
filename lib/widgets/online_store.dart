import 'package:flutter/material.dart';

import '../models/models.dart';
import '../screens/online/online_stores_screen.dart';
import '../utils/logos.dart';
import '../utils/online_orders.dart';
import 'app_bottom_sheet.dart';
import 'brand_logo.dart';
import 'logo_image.dart';

/// A store's logo, or its first letter if it has none.
class StoreLogo extends StatelessWidget {
  final OnlineStore store;
  final double size;

  /// Next to small text or in a menu.
  final bool small;

  const StoreLogo(this.store, {super.key, this.size = 40}) : small = false;

  const StoreLogo.small(this.store, {super.key, this.size = 20}) : small = true;

  @override
  Widget build(BuildContext context) => LogoImage(
    store.logo,
    name: store.name,
    color: Theme.of(context).colorScheme.primary,
    size: size,
    small: small,
  );
}

/// What starts a transaction's row: the logo of the store it was an order
/// from, or else its category's.
class TransactionLogo extends StatelessWidget {
  final Transaction transaction;
  final Category category;
  final double size;

  const TransactionLogo(
    this.transaction, {
    super.key,
    required this.category,
    this.size = 40,
  });

  @override
  Widget build(BuildContext context) {
    final store = OnlineStores.of(transaction);
    return store == null
        ? CategoryLogo(category, size: size)
        : StoreLogo(store, size: size);
  }
}

/// A category's logo: the one chosen for it, or what goes with its name.
class CategoryLogo extends StatelessWidget {
  final Category category;
  final double size;

  /// Next to small text or in a menu.
  final bool small;

  const CategoryLogo(this.category, {super.key, this.size = 40})
    : small = false;

  const CategoryLogo.small(this.category, {super.key, this.size = 20})
    : small = true;

  @override
  Widget build(BuildContext context) => LogoImage(
    Logos.of(category),
    name: category.name,
    color: category.colorData,
    size: size,
    small: small,
  );
}

/// Asks which store an order is from.
Future<OnlineStore?> pickOnlineStore(BuildContext context) =>
    showModalBottomSheet<OnlineStore>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _StorePickerSheet(),
    );

/// Makes a transaction an online order, by asking for the store and putting
/// its name in the title: that is what orders are recognised by.
class OnlineOrderField extends StatelessWidget {
  final TextEditingController title;
  final TextEditingController notes;

  /// Called with the store once the title has its name.
  final ValueChanged<OnlineStore>? onPicked;

  const OnlineOrderField({
    super.key,
    required this.title,
    required this.notes,
    this.onPicked,
  });

  /// The title without the name of [store] at its start.
  String _without(OnlineStore? store) {
    final text = title.text.trim();
    if (store == null ||
        !text.toLowerCase().startsWith(store.name.toLowerCase())) {
      return text;
    }
    return text
        .substring(store.name.length)
        .replaceFirst(RegExp(r'^[\s\-–:·*/]+'), '');
  }

  Future<void> _pick(BuildContext context, OnlineStore? current) async {
    final store = await pickOnlineStore(context);
    if (store == null) return;
    final rest = _without(current);
    title.text = rest.isEmpty ? store.name : '${store.name} - $rest';
    onPicked?.call(store);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([title, notes]),
    builder: (context, _) {
      final cs = Theme.of(context).colorScheme;
      final store = OnlineStores.inText('${title.text}\n${notes.text}');
      // Named only in the notes, there is nothing in the title to take out.
      final canClear = store != null && _without(store) != title.text.trim();
      return Material(
        color: cs.primary.withValues(alpha: store == null ? 0.06 : 0.12),
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          contentPadding: const EdgeInsets.fromLTRB(12, 2, 8, 2),
          leading: store == null
              ? BrandLogo(
                  null,
                  icon: Icons.shopping_bag_outlined,
                  color: cs.primary,
                  size: 40,
                )
              : StoreLogo(store),
          title: Text(
            store == null ? 'Online order' : store.name,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: Text(
            store == null
                ? 'Tap to choose Amazon, Swiggy, Zomato…'
                : 'Online order · tap to change',
            style: const TextStyle(fontSize: 12),
          ),
          trailing: canClear
              ? IconButton(
                  tooltip: 'Not an online order',
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () => title.text = _without(store),
                )
              : const Padding(
                  padding: EdgeInsets.only(right: 8),
                  child: Icon(Icons.chevron_right),
                ),
          onTap: () => _pick(context, store),
        ),
      );
    },
  );
}

/// Picks the store for a new order; pops with it.
class _StorePickerSheet extends StatefulWidget {
  const _StorePickerSheet();

  @override
  State<_StorePickerSheet> createState() => _StorePickerSheetState();
}

class _StorePickerSheetState extends State<_StorePickerSheet> {
  final _nameCtrl = TextEditingController();

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _addStore() async {
    final name = _nameCtrl.text.trim();
    if (name.length < 2) return;
    final store = await OnlineStores.add(name);
    if (mounted) Navigator.pop(context, store);
  }

  Future<void> _manage() async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => const OnlineStoresScreen()),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final stores = OnlineStores.all.toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: AppBottomSheetShell(
        title: 'Where did you order?',
        maxHeightFraction: 0.75,
        footer: TextField(
          controller: _nameCtrl,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _addStore(),
          decoration: InputDecoration(
            labelText: 'Another store',
            helperText: 'Its past payments will be found too',
            suffixIcon: IconButton(
              tooltip: 'Add store',
              icon: const Icon(Icons.arrow_forward),
              onPressed: _addStore,
            ),
          ),
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextButton.icon(
                onPressed: _manage,
                icon: const Icon(Icons.tune, size: 18),
                label: const Text('Add, edit or delete stores'),
              ),
              for (final kind in StoreKind.values)
                if (stores.any((s) => s.kind == kind)) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 4),
                    child: Text(
                      kind.label,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final s in stores.where((s) => s.kind == kind))
                        InputChip(
                          avatar: StoreLogo.small(s),
                          label: Text(s.name),
                          onPressed: () => Navigator.pop(context, s),
                        ),
                    ],
                  ),
                ],
            ],
          ),
        ),
      ),
    );
  }
}
