import 'package:flutter/material.dart';

import '../../theme/app_customization.dart';
import '../../utils/period.dart';

/// Accent colour, text size, start page and the view each page opens in. Every
/// choice applies straight away and is remembered on this device only.
class CustomizationSettings extends StatelessWidget {
  /// Whether to show how the app looks, and how its pages open.
  final bool look, pages;

  const CustomizationSettings({super.key, this.look = true, this.pages = true});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: AppCustomization.current,
      builder: (context, current, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (look) ...[
            const _Label('Accent colour'),
            Row(
              children: [
                for (final accent in AppAccent.values)
                  Expanded(
                    child: _AccentSwatch(
                      accent: accent,
                      selected: accent == current.accent,
                      onTap: () => AppCustomization.save(
                        current.copyWith(accent: accent),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            const _Label('Text size'),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<AppTextSize>(
                showSelectedIcon: false,
                segments: [
                  for (final size in AppTextSize.values)
                    ButtonSegment(
                      value: size,
                      label: FittedBox(child: Text(size.label)),
                    ),
                ],
                selected: {current.textSize},
                onSelectionChanged: (v) =>
                    AppCustomization.save(current.copyWith(textSize: v.first)),
              ),
            ),
          ],
          if (look && pages) const SizedBox(height: 16),
          if (pages) ...[
            const _Label('Open the app on'),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final page in AppStartPage.values)
                  ChoiceChip(
                    label: Text(page.label),
                    selected: page == current.startPage,
                    onSelected: (_) => AppCustomization.save(
                      current.copyWith(startPage: page),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            for (final area in PeriodArea.values) ...[
              _Label('${area.label} view'),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<PeriodUnit>(
                  showSelectedIcon: false,
                  segments: [
                    for (final unit in PeriodUnit.values)
                      ButtonSegment(
                        value: unit,
                        label: FittedBox(child: Text(unit.label)),
                      ),
                  ],
                  selected: {current.viewOf(area)},
                  onSelectionChanged: (v) => AppCustomization.save(
                    current.copyWith(views: {...current.views, area: v.first}),
                  ),
                ),
              ),
              if (area != PeriodArea.values.last) const SizedBox(height: 16),
            ],
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'What each page opens on; you can still switch there. The '
                'dashboard view is also used for UPI, payment methods, online '
                'orders and categories.',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(
                    context,
                  ).colorScheme.onSurface.withValues(alpha: 0.6),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text, style: const TextStyle(fontWeight: FontWeight.w500)),
  );
}

class _AccentSwatch extends StatelessWidget {
  final AppAccent accent;
  final bool selected;
  final VoidCallback onTap;

  const _AccentSwatch({
    required this.accent,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    width: 2,
                    color: selected ? cs.primary : Colors.transparent,
                  ),
                ),
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [accent.headerStart, accent.headerEnd],
                    ),
                  ),
                  child: selected
                      ? const Icon(Icons.check, color: Colors.white, size: 20)
                      : null,
                ),
              ),
              const SizedBox(height: 4),
              FittedBox(
                child: Text(
                  accent.label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: cs.onSurface.withValues(alpha: selected ? 1 : 0.7),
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
