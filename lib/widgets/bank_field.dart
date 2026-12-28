import 'package:flutter/material.dart';

import '../data/indian_banks.dart';
import '../data/stock_brokers.dart';
import 'app_bottom_sheet.dart';
import 'brand_logo.dart';

/// A dropdown of the banks in India, or its stock brokers, with search. A name
/// that isn't listed (a finance company, say) can be typed there too.
class BankField extends StatelessWidget {
  final TextEditingController controller;
  final InputDecoration decoration;
  final Map<String, List<String>> _names;

  /// What is chosen: "bank" or "broker".
  final String _what;

  const BankField({
    super.key,
    required this.controller,
    required this.decoration,
  }) : _names = indianBanks,
       _what = 'bank';

  const BankField.broker({
    super.key,
    required this.controller,
    required this.decoration,
  }) : _names = stockBrokers,
       _what = 'broker';

  Future<void> _pick(BuildContext context) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _NameSheet(
        names: _names,
        what: _what,
        current: controller.text.trim(),
      ),
    );
    if (picked != null) controller.text = picked;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => TextFormField(
      controller: controller,
      readOnly: true,
      onTap: () => _pick(context),
      decoration: decoration.copyWith(
        hintText: 'Choose a $_what',
        prefixIcon: Brands.named(controller.text) == null
            ? decoration.prefixIcon
            : BrandFieldIcon(
                controller: controller,
                icon: Icons.account_balance,
              ),
        suffixIcon: controller.text.isEmpty
            ? const Icon(Icons.arrow_drop_down)
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Clear $_what',
                    icon: const Icon(Icons.clear, size: 18),
                    onPressed: controller.clear,
                  ),
                  const Icon(Icons.arrow_drop_down),
                  const SizedBox(width: 12),
                ],
              ),
      ),
    ),
  );
}

/// Lower case without punctuation, so "cooperative" finds "Co-operative".
String _plain(String text) => text
    .toLowerCase()
    .replaceAll(RegExp(r"[-.,'()]"), '')
    .replaceAll('&', 'and')
    .trim();

Map<String, List<String>> searchBanks(String query) =>
    searchNames(indianBanks, query);

/// Those of [names] that [query] finds, by kind. Every word has to be in the
/// name, or the query is its initials: SBI, PNB, BOB.
Map<String, List<String>> searchNames(
  Map<String, List<String>> names,
  String query,
) {
  final plain = _plain(query);
  if (plain.isEmpty) return names;
  final words = plain.split(RegExp(r'\s+'));

  bool matches(String listed) {
    final name = _plain(listed);
    if (words.every(name.contains)) return true;
    final parts = name.split(RegExp(r'\s+'));
    String initials(Iterable<String> of) => of.map((w) => w[0]).join();
    return initials(parts) == plain ||
        initials(parts.where((w) => w != 'of' && w != 'and')) == plain;
  }

  return {
    for (final MapEntry(key: kind, value: of) in names.entries)
      if (of.where(matches).toList() case final found when found.isNotEmpty)
        kind: found,
  };
}

class _NameSheet extends StatefulWidget {
  final Map<String, List<String>> names;
  final String what;
  final String current;

  const _NameSheet({
    required this.names,
    required this.what,
    required this.current,
  });

  @override
  State<_NameSheet> createState() => _NameSheetState();
}

class _NameSheetState extends State<_NameSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final found = searchNames(widget.names, _query);
    final typed = _query.trim();
    final listed = found.values.any(
      (names) => names.any((n) => n.toLowerCase() == typed.toLowerCase()),
    );
    // Built as they scroll into view: there are over a thousand.
    final rows = <({String text, bool isKind})>[
      for (final MapEntry(key: kind, value: names) in found.entries) ...[
        (text: kind, isKind: true),
        for (final name in names) (text: name, isKind: false),
      ],
    ];
    final canUseTyped = typed.isNotEmpty && !listed;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: AppBottomSheetShell(
        title: 'Choose a ${widget.what}',
        child: Column(
          children: [
            TextField(
              onChanged: (v) => setState(() => _query = v),
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                hintText: 'Search, or type another name',
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: Material(
                color: Colors.transparent,
                child: ListView.builder(
                  // Back to the top for each new search.
                  key: ValueKey(_query),
                  itemCount: rows.length + (canUseTyped ? 1 : 0),
                  itemBuilder: (context, i) {
                    if (i == rows.length) {
                      return ListTile(
                        leading: const Icon(Icons.add),
                        title: Text('Use "$typed"'),
                        subtitle: const Text('Not in the list'),
                        onTap: () => Navigator.pop(context, typed),
                      );
                    }
                    final row = rows[i];
                    if (row.isKind) {
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                        child: Text(
                          row.text,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: cs.primary,
                          ),
                        ),
                      );
                    }
                    final selected = row.text == widget.current;
                    return ListTile(
                      dense: true,
                      leading: BrandLogo(
                        Brands.named(row.text),
                        icon: widget.what == 'bank'
                            ? Icons.account_balance
                            : Icons.storefront,
                        color: cs.primary,
                        size: 32,
                      ),
                      title: Text(
                        row.text,
                        style: const TextStyle(fontSize: 14),
                      ),
                      selected: selected,
                      trailing: selected ? const Icon(Icons.check) : null,
                      onTap: () => Navigator.pop(context, row.text),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
