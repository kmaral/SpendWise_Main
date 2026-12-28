import 'package:flutter/material.dart';

/// Shared chrome for every modal bottom sheet in the app: rounded-28
/// container, drag handle, title row with an optional badge and a close
/// button, optional subtitle, scrollable body, optional footer actions.
///
/// This is the visual language [showMonthYearPicker] and the transaction
/// category tag picker established first — pulled out here so it's defined
/// once instead of hand-copied per sheet.
class AppBottomSheetShell extends StatelessWidget {
  final String title;
  final Widget? titleBadge;
  final String? subtitle;
  final Widget child;
  final Widget? footer;
  final VoidCallback? onClose;
  final double maxHeightFraction;

  const AppBottomSheetShell({
    super.key,
    required this.title,
    required this.child,
    this.titleBadge,
    this.subtitle,
    this.footer,
    this.onClose,
    this.maxHeightFraction = 0.85,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SafeArea(
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * maxHeightFraction,
        ),
        decoration: BoxDecoration(
          color: cs.surface,
          borderRadius: BorderRadius.circular(28),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.15),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: cs.onSurface.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: cs.onSurface,
                            ),
                          ),
                        ),
                        if (titleBadge != null) ...[
                          const SizedBox(width: 8),
                          titleBadge!,
                        ],
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: onClose ?? () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                    visualDensity: VisualDensity.compact,
                    color: cs.onSurface.withValues(alpha: 0.6),
                  ),
                ],
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    subtitle!,
                    style: TextStyle(
                      fontSize: 12,
                      color: cs.onSurface.withValues(alpha: 0.6),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Flexible(child: child),
              if (footer != null) ...[
                const SizedBox(height: 14),
                footer!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Convenience wrapper for simple, non-stateful sheet content — pushes an
/// [AppBottomSheetShell] as a modal bottom sheet. For sheets that need their
/// own local state (search, multi-select…), build a `StatefulWidget` that
/// renders `AppBottomSheetShell` directly instead (see `_CategoryTagSheet`).
Future<T?> showAppBottomSheet<T>(
  BuildContext context, {
  required String title,
  required WidgetBuilder builder,
  String? subtitle,
  Widget? footer,
  double maxHeightFraction = 0.85,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => AppBottomSheetShell(
      title: title,
      subtitle: subtitle,
      footer: footer,
      maxHeightFraction: maxHeightFraction,
      child: Builder(builder: builder),
    ),
  );
}
