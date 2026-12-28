import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// One part of the bar on a [GlassCard].
typedef SharePart = ({String label, double share, Color color});

/// A share such as "42%". What is there but tiny says so.
String percent(double share) =>
    share > 0 && share < 0.005 ? '<1%' : '${(share * 100).toStringAsFixed(0)}%';

/// The dark card at the top of a page: its main number, a few others, and
/// optionally how it splits up. Dark in both themes, so the colours on it
/// always look the same.
class GlassCard extends StatelessWidget {
  final String label;

  /// Beside [label], such as "3 accounts".
  final String? count;
  final String amount;
  final Color amountColor;

  /// Directly below [amount].
  final Widget? note;

  /// Smaller numbers next to each other.
  final List<(String, String, Color?)> stats;
  final List<SharePart> parts;

  /// Called with the place in [stats] of the one tapped.
  final ValueChanged<int>? onStat;

  const GlassCard({
    super.key,
    required this.label,
    required this.amount,
    this.count,
    this.amountColor = Colors.white,
    this.note,
    this.stats = const [],
    this.parts = const [],
    this.onStat,
  });

  static const _base = Color(0xFF141024);

  // Tested to stand out on the card and from the ones next to them, also for
  // the colour blind.
  static const blue = Color(0xFF338CED);
  static const orange = Color(0xFFE76624);
  static const aqua = Color(0xFF00A888);

  /// For what is left over.
  static const rest = Color(0x29FFFFFF);

  static TextStyle get faded => TextStyle(
    fontSize: 12.5,
    fontWeight: FontWeight.w500,
    color: Colors.white.withValues(alpha: 0.72),
  );

  @override
  Widget build(BuildContext context) {
    final glow = HeaderColors.gradientOf(context).colors;
    BoxDecoration light(Color color, Alignment from, double radius) =>
        BoxDecoration(
          gradient: RadialGradient(
            center: from,
            radius: radius,
            colors: [color.withValues(alpha: 0.72), color.withValues(alpha: 0)],
          ),
        );

    return Material(
      color: _base,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Ink(
        decoration: light(glow.first, Alignment.topLeft, 1.5),
        child: Ink(
          decoration: light(glow.last, Alignment.topRight, 1.1),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        label.toUpperCase(),
                        style: faded.copyWith(
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1,
                        ),
                      ),
                    ),
                    if (count != null) ...[
                      const SizedBox(width: 8),
                      Text(count!, style: faded),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    amount,
                    style: TextStyle(
                      color: amountColor,
                      fontSize: 36,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.8,
                    ),
                  ),
                ),
                if (note != null) ...[const SizedBox(height: 6), note!],
                if (stats.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final (i, stat) in stats.indexed) ...[
                        if (i > 0) const SizedBox(width: 12),
                        Expanded(
                          child: onStat == null
                              ? _stat(stat)
                              : InkWell(
                                  onTap: () => onStat!(i),
                                  child: _stat(stat),
                                ),
                        ),
                      ],
                    ],
                  ),
                ],
                if (parts.length > 1) ...[
                  const SizedBox(height: 18),
                  ShareBar(parts: parts),
                  const SizedBox(height: 12),
                  ShareLegend(
                    parts: parts,
                    style: faded.copyWith(
                      color: Colors.white.withValues(alpha: 0.88),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _stat((String, String, Color?) stat) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(stat.$1, style: faded.copyWith(fontSize: 12)),
      const SizedBox(height: 2),
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(
          stat.$2,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: stat.$3 ?? Colors.white,
          ),
        ),
      ),
    ],
  );
}

/// How a whole splits up, as one slim bar.
class ShareBar extends StatelessWidget {
  final List<SharePart> parts;

  const ShareBar({super.key, required this.parts});

  @override
  Widget build(BuildContext context) {
    const gap = 3.0, thinnest = 3.0;
    return ExcludeSemantics(
      child: SizedBox(
        height: 8,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final room = constraints.maxWidth - gap * (parts.length - 1);
            if (room <= 0) return const SizedBox.shrink();
            // A sliver stays visible; the others make room for it.
            final wide = [
              for (final p in parts)
                (p.share * room).clamp(thinnest, double.infinity),
            ];
            final whole = wide.fold(0.0, (s, w) => s + w);
            return TweenAnimationBuilder<double>(
              // Grows once, when the page opens.
              tween: Tween(begin: 0, end: 1),
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 500),
              curve: Curves.easeOutCubic,
              builder: (_, grown, _) => Row(
                children: [
                  for (final (i, p) in parts.indexed) ...[
                    if (i > 0) const SizedBox(width: gap),
                    Container(
                      // Rounded down, so they never add up to too much.
                      width: (wide[i] / whole * room * grown * 10).floor() / 10,
                      decoration: BoxDecoration(
                        color: p.color,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// What the colours of a [ShareBar] stand for.
class ShareLegend extends StatelessWidget {
  final List<SharePart> parts;
  final TextStyle style;

  const ShareLegend({super.key, required this.parts, required this.style});

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 14,
    runSpacing: 6,
    children: [
      for (final p in parts)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: p.color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text('${p.label} ${percent(p.share)}', style: style),
            ),
          ],
        ),
    ],
  );
}
