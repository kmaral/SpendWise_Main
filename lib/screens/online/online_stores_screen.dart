import 'package:flutter/material.dart';

import '../../data/data_manager.dart';
import '../../theme/app_colors.dart';
import '../../utils/logos.dart';
import '../../utils/online_orders.dart';
import '../../utils/save_once.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/details_sheet.dart';
import '../../widgets/logo_image.dart';
import '../../widgets/logo_picker.dart';
import '../../widgets/online_store.dart';
import '../../widgets/soft_panel.dart';

/// The stores online orders are recognised by, to add, change and delete.
class OnlineStoresScreen extends StatefulWidget {
  const OnlineStoresScreen({super.key});

  @override
  State<OnlineStoresScreen> createState() => _OnlineStoresScreenState();
}

class _OnlineStoresScreenState extends State<OnlineStoresScreen> {
  /// The store of every order.
  List<String> _orders = const [];

  @override
  void initState() {
    super.initState();
    _count();
  }

  /// Done again after every change, since that can make a payment another
  /// store's.
  Future<void> _count() async {
    final all = await DataManager.getTransactions();
    if (!mounted || (all.isEmpty && _orders.isNotEmpty)) return;
    setState(() => _orders = [for (final t in all) ?OnlineStores.of(t)?.name]);
  }

  int _ordersOf(OnlineStore s) => _orders.where((n) => n == s.name).length;

  static String _counted(int orders) => switch (orders) {
    0 => 'No orders yet',
    1 => '1 order',
    _ => '$orders orders',
  };

  Future<void> _edit([OnlineStore? store]) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => EditStoreScreen(store: store)),
    );
    if (!mounted) return;
    setState(() {});
    _count();
  }

  Future<void> _open(OnlineStore store) async {
    final action = await DetailsSheet<String>(
      kind: store.kind.label,
      logo: StoreLogo(store, size: 48),
      title: store.name,
      amount: _counted(_ordersOf(store)),
      facts: [('Other names on payments', store.aliases.join(', '))],
      actions: const [
        (
          value: 'edit',
          label: 'Edit',
          icon: Icons.edit_outlined,
          danger: false,
        ),
        (
          value: 'delete',
          label: 'Delete',
          icon: Icons.delete_outline,
          danger: true,
        ),
      ],
    ).show(context);
    if (!mounted) return;
    if (action == 'edit') return _edit(store);
    if (action == 'delete') await _delete(store);
  }

  Future<void> _delete(OnlineStore store) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${store.name}?'),
        content: const Text(
          'Its payments stay in your transactions. They are just no longer '
          'counted as online orders.',
        ),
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
    if (confirmed != true) return;
    await OnlineStores.remove(store);
    if (!mounted) return;
    setState(() {});
    _count();
  }

  @override
  Widget build(BuildContext context) {
    final stores = OnlineStores.all.toList();
    final deleted = OnlineStores.deleted;
    return Scaffold(
      appBar: AppBar(
        title: const LogoTitle('Online Stores'),
        flexibleSpace: Container(
          decoration: BoxDecoration(gradient: HeaderColors.gradientOf(context)),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _edit,
        icon: const Icon(Icons.add),
        label: const Text('Add store'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
        children: [
          Text(
            'Payments with one of these names count as online orders. Tap a '
            'store to change or delete it.',
            style: fadedText(context, size: 13),
          ),
          for (final kind in StoreKind.values)
            if (stores.any((s) => s.kind == kind)) ...[
              const SizedBox(height: 18),
              ListTitle(kind.label),
              SoftPanel(
                child: Column(
                  children: [
                    for (final s in stores.where((s) => s.kind == kind))
                      SoftRow(
                        logo: StoreLogo(s, size: 42),
                        title: s.name,
                        caption: _counted(_ordersOf(s)),
                        onTap: () => _open(s),
                      ),
                  ],
                ),
              ),
            ],
          if (deleted.isNotEmpty) ...[
            const SizedBox(height: 18),
            const ListTitle('Deleted'),
            SoftPanel(
              child: Column(
                children: [
                  for (final s in deleted)
                    SoftRow(
                      logo: Opacity(
                        opacity: 0.5,
                        child: StoreLogo(s, size: 42),
                      ),
                      title: s.name,
                      amount: TextButton(
                        onPressed: () async {
                          await OnlineStores.restore(s);
                          if (!mounted) return;
                          setState(() {});
                          _count();
                        },
                        child: const Text('Put back'),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Adds a store, or changes [store].
class EditStoreScreen extends StatefulWidget {
  final OnlineStore? store;

  const EditStoreScreen({super.key, this.store});

  @override
  State<EditStoreScreen> createState() => _EditStoreScreenState();
}

class _EditStoreScreenState extends State<EditStoreScreen> with SaveOnce {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.store?.name);
  late final _aliases = TextEditingController(
    text: widget.store?.aliases.join(', '),
  );
  late StoreKind _kind = widget.store?.kind ?? StoreKind.shopping;
  late String? _logo = widget.store?.chosenLogo;

  @override
  void dispose() {
    _name.dispose();
    _aliases.dispose();
    super.dispose();
  }

  String? get _automatic => switch (widget.store) {
    // Its own logo, also under another name.
    final s? when s.original != null => OnlineStore.custom(
      s.name,
      changing: s,
    ).logo,
    _ => Logos.named(_name.text),
  };

  String? _validateName(String? text) {
    final name = text?.trim() ?? '';
    if (name.length < 2) return 'Enter at least 2 letters';
    final taken = OnlineStores.called(name, except: widget.store);
    return taken == null ? null : 'You already have ${taken.name}';
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final old = widget.store, name = _name.text.trim();
    final aliases = <String>{
      for (final a in _aliases.text.split(','))
        if (a.trim().length > 1) a.trim(),
      // Past payments still have the name it had.
      if (old != null && old.original == null) old.name,
    }..removeWhere((a) => a.toLowerCase() == name.toLowerCase());
    await OnlineStores.save(
      OnlineStore.custom(
        name,
        kind: _kind,
        aliases: [...aliases],
        chosenLogo: _logo,
      ),
      old: old,
    );
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return Scaffold(
      appBar: AppBar(
        title: LogoTitle(widget.store == null ? 'Add Store' : 'Edit Store'),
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
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LogoImage(
                  _logo ?? _automatic,
                  name: _name.text,
                  color: color,
                  size: 56,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _name,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Store Name',
                      border: OutlineInputBorder(),
                    ),
                    validator: _validateName,
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 6,
              children: [
                for (final kind in StoreKind.values)
                  ChoiceChip(
                    label: Text(kind == StoreKind.other ? 'Other' : kind.label),
                    selected: kind == _kind,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _kind = kind),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _aliases,
              decoration: const InputDecoration(
                labelText: 'Other names on payments (optional)',
                helperText: 'Separate them with commas',
                border: OutlineInputBorder(),
              ),
            ),
            DetailsSheet.heading('Logo'),
            LogoPicker(
              selected: _logo,
              automatic: _automatic,
              name: _name.text,
              color: color,
              stores: true,
              onChanged: (logo) => setState(() => _logo = logo),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            onPressed: () => saveOnce(_save),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
            ),
            child: Text(widget.store == null ? 'Save Store' : 'Update Store'),
          ),
        ),
      ),
    );
  }
}
