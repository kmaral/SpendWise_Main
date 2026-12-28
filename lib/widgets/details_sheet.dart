import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import 'app_bottom_sheet.dart';
import 'soft_panel.dart';

/// Something that can be done from a [DetailsSheet]; the sheet closes and
/// returns [value]. The first one stands out.
typedef SheetAction<T> = ({T value, String label, IconData icon, bool danger});

/// Everything there is to know about one thing, and what can be done with it.
class DetailsSheet<T> extends StatelessWidget {
  /// The kind of thing it is.
  final String kind;
  final Widget logo;
  final String title;
  final String? subtitle;
  final String amount;
  final Color? amountColor;

  /// Beside [amount]: what it stands for, or how it changed.
  final String? note;
  final Color? noteColor;

  /// Those without a value are left out.
  final List<(String, String?)> facts;
  final List<Widget> more;
  final List<SheetAction<T>> actions;

  const DetailsSheet({
    super.key,
    required this.kind,
    required this.logo,
    required this.title,
    this.subtitle,
    required this.amount,
    this.amountColor,
    this.note,
    this.noteColor,
    required this.facts,
    this.more = const [],
    required this.actions,
  });

  Future<T?> show(BuildContext context) => showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => this,
  );

  /// Above a part of [more].
  static Widget heading(String text) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 6),
    child: Text(text, style: const TextStyle(fontWeight: FontWeight.w800)),
  );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final known = [
      for (final (label, value) in facts)
        if (value != null && value.trim().isNotEmpty) (label, value.trim()),
    ];
    Widget fact((String, String) f) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(f.$1, style: fadedText(context)),
        const SizedBox(height: 2),
        Text(
          f.$2,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
      ],
    );

    return AppBottomSheetShell(
      title: kind,
      footer: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, action) in actions.indexed)
            Expanded(child: _action(context, action, main: i == 0)),
        ],
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                logo,
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (subtitle?.isNotEmpty ?? false)
                        Text(subtitle!, style: fadedText(context)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                amount,
                style: TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.6,
                  color: amountColor,
                ),
              ),
            ),
            if (note != null)
              Text(
                note!,
                style: noteColor == null
                    ? fadedText(context, size: 13)
                    : TextStyle(fontWeight: FontWeight.w700, color: noteColor),
              ),
            const SizedBox(height: 16),
            if (known.isNotEmpty)
              Container(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 2),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  children: [
                    for (var n = 0; n < known.length; n += 2)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: fact(known[n])),
                            const SizedBox(width: 12),
                            Expanded(
                              child: n + 1 < known.length
                                  ? fact(known[n + 1])
                                  : const SizedBox.shrink(),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ...more,
          ],
        ),
      ),
    );
  }

  Widget _action(
    BuildContext context,
    SheetAction<T> action, {
    required bool main,
  }) {
    final cs = Theme.of(context).colorScheme;
    final ink = action.danger ? AppColors.expense(context) : cs.primary;
    return Semantics(
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.pop(context, action.value),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: Column(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: main ? cs.primary : ink.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  action.icon,
                  size: 20,
                  color: main ? cs.onPrimary : ink,
                ),
              ),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  action.label,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
