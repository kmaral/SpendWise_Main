import 'package:flutter/material.dart';

import '../utils/tags.dart';
import 'app_bottom_sheet.dart';

/// "Tags (optional)" with the chosen tags and a button that opens a sheet to
/// pick or create more. Any number can be added under [category].
class TagPicker extends StatelessWidget {
  final String category;
  final List<String> selected;
  final ValueChanged<List<String>> onChanged;

  const TagPicker({
    super.key,
    required this.category,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Tags (optional)',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: cs.onSurface.withValues(alpha: 0.6),
          ),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final tag in selected)
              InputChip(
                avatar: const Icon(Icons.local_offer_outlined, size: 16),
                label: Text(tag),
                deleteButtonTooltipMessage: 'Remove $tag',
                onDeleted: () =>
                    onChanged(selected.where((t) => t != tag).toList()),
              ),
            ActionChip(
              avatar: Icon(
                selected.isEmpty ? Icons.add : Icons.tune,
                size: 16,
                color: cs.primary,
              ),
              label: Text(selected.isEmpty ? 'Add tags' : 'Edit tags'),
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                backgroundColor: Colors.transparent,
                builder: (context) => Padding(
                  // Keeps the sheet above the keyboard.
                  padding: EdgeInsets.only(
                    bottom: MediaQuery.viewInsetsOf(context).bottom,
                  ),
                  child: _TagSheet(
                    category: category,
                    initial: selected,
                    onChanged: onChanged,
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Every change applies straight away, so closing the sheet in any way keeps
/// what was picked.
class _TagSheet extends StatefulWidget {
  final String category;
  final List<String> initial;
  final ValueChanged<List<String>> onChanged;

  const _TagSheet({
    required this.category,
    required this.initial,
    required this.onChanged,
  });

  @override
  State<_TagSheet> createState() => _TagSheetState();
}

class _TagSheetState extends State<_TagSheet> {
  late final List<String> _selected = [...widget.initial];
  final _search = TextEditingController();
  List<String> _here = [];
  List<String> _others = [];

  /// Created in this sheet.
  final List<String> _created = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final known = await KnownTags.forCategory(widget.category);
      if (!mounted) return;
      setState(() {
        _here = known.here;
        _others = known.others;
      });
    } catch (_) {
      // Typing a tag still works.
    }
  }

  void _toggle(String tag) {
    setState(() {
      if (!_selected.remove(tag)) {
        _selected.add(tag);
        KnownTags.remember(widget.category, tag);
      }
    });
    widget.onChanged([..._selected]);
  }

  /// Adds the typed tag, creating it unless it exists in some other case.
  void _addTyped() {
    final typed = cleanTag(_search.text);
    if (typed.isEmpty) return;
    final existing = {
      ..._selected,
      ..._created,
      ..._here,
      ..._others,
    }.where((t) => t.toLowerCase() == typed.toLowerCase()).firstOrNull;
    if (existing == null) _created.add(typed);
    setState(_search.clear);
    final tag = existing ?? typed;
    if (!_selected.contains(tag)) _toggle(tag);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final typed = cleanTag(_search.text);
    bool matches(String t) => t.toLowerCase().contains(typed.toLowerCase());
    final here = <String>{
      ..._created,
      ..._selected,
      ..._here,
    }.where(matches).toList();
    final others = _others
        .where((t) => matches(t) && !here.contains(t))
        .toList();
    final isNew =
        typed.isNotEmpty &&
        ![
          ...here,
          ...others,
        ].any((t) => t.toLowerCase() == typed.toLowerCase());

    Widget chips(List<String> tags) => Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final tag in tags)
          FilterChip(
            label: Text(tag),
            selected: _selected.contains(tag),
            onSelected: (_) => _toggle(tag),
          ),
      ],
    );
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: cs.onSurface.withValues(alpha: 0.6),
        ),
      ),
    );

    return AppBottomSheetShell(
      title: 'Tags',
      subtitle:
          'Add as many as you like, such as "Goa Trip" or "Family". The '
          'category stays the same.',
      footer: FilledButton(
        onPressed: () {
          // Don't lose a tag that was typed but not added yet.
          if (isNew) _addTyped();
          Navigator.pop(context);
        },
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        child: const Text('Done'),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _search,
              textCapitalization: TextCapitalization.words,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _addTyped(),
              decoration: const InputDecoration(
                hintText: 'Search, or type a new tag',
                prefixIcon: Icon(Icons.search, size: 20),
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            if (isNew) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: ActionChip(
                  avatar: Icon(Icons.add, size: 16, color: cs.primary),
                  label: Text(
                    'Create "$typed"',
                    overflow: TextOverflow.ellipsis,
                  ),
                  onPressed: _addTyped,
                ),
              ),
            ],
            if (here.isNotEmpty) ...[
              if (widget.category.isNotEmpty) heading(widget.category),
              chips(here),
            ],
            if (others.isNotEmpty) ...[heading('Other tags'), chips(others)],
          ],
        ),
      ),
    );
  }
}
