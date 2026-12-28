import 'package:flutter/material.dart';

TextStyle fadedText(BuildContext context, {double size = 12}) => TextStyle(
  fontSize: size,
  color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65),
);

/// The soft tile that rows sit on.
class SoftPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsets margin;

  const SoftPanel({
    super.key,
    required this.child,
    this.margin = const EdgeInsets.only(bottom: 10),
  });

  @override
  Widget build(BuildContext context) => Card(
    margin: margin,
    elevation: 0,
    clipBehavior: Clip.antiAlias,
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    child: child,
  );
}

/// A plain title above a list, with what it adds up to.
class ListTitle extends StatelessWidget {
  final String title;
  final String? amount;

  const ListTitle(this.title, {super.key, this.amount});

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(fontSize: 16, fontWeight: FontWeight.w800);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
      child: Row(
        children: [
          Expanded(child: Text(title, style: style)),
          if (amount != null) ...[
            const SizedBox(width: 8),
            Text(amount!, style: style),
          ],
        ],
      ),
    );
  }
}

/// An amount with something smaller said about it, at the end of a row.
class AmountAndNote extends StatelessWidget {
  final String amount;
  final Color? amountColor;
  final String? note;
  final Color? noteColor;

  const AmountAndNote(
    this.amount, {
    super.key,
    this.amountColor,
    this.note,
    this.noteColor,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      Text(
        amount,
        style: TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: 15,
          color: amountColor,
        ),
      ),
      if (note != null) ...[
        const SizedBox(height: 2),
        Text(
          note!,
          style: noteColor == null
              ? fadedText(context)
              : TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: noteColor,
                ),
        ),
      ],
    ],
  );
}

/// One thing in short: what it is on the left, its amount on the right.
/// Tapping it shows the rest.
class SoftRow extends StatelessWidget {
  final Widget? logo;
  final String title;
  final String? caption;

  /// Said in [alertColor] below the caption, such as "Overdue".
  final String? alert;
  final Color? alertColor;
  final Widget? amount;

  /// How far along it is, 0 to 1.
  final double? progress;
  final Color? progressColor;

  /// Below everything else.
  final Widget? below;
  final VoidCallback? onTap;

  const SoftRow({
    super.key,
    this.logo,
    required this.title,
    this.caption,
    this.alert,
    this.alertColor,
    this.amount,
    this.progress,
    this.progressColor,
    this.below,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bar = progressColor ?? cs.primary;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 11, 10, 11),
        child: Row(
          children: [
            if (logo != null) ...[logo!, const SizedBox(width: 12)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 14.5,
                    ),
                  ),
                  if (caption?.isNotEmpty ?? false) ...[
                    const SizedBox(height: 2),
                    Text(
                      caption!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: fadedText(context),
                    ),
                  ],
                  if (alert != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      alert!,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: alertColor ?? cs.error,
                      ),
                    ),
                  ],
                  if (progress != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 7),
                      child: ExcludeSemantics(
                        child: LinearProgressIndicator(
                          value: progress!.clamp(0.0, 1.0),
                          minHeight: 3,
                          color: bar,
                          backgroundColor: bar.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                  ?below,
                ],
              ),
            ),
            if (amount != null) ...[const SizedBox(width: 12), amount!],
            if (onTap != null) ...[
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right,
                size: 20,
                color: cs.onSurface.withValues(alpha: 0.4),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Rows that fold away under a name and what they add up to.
class FoldingPanel extends StatelessWidget {
  final Widget logo;
  final String title;
  final String caption;
  final Widget amount;
  final bool open;
  final VoidCallback onToggle;

  /// Only built while [open].
  final List<Widget> Function() rows;

  const FoldingPanel({
    super.key,
    required this.logo,
    required this.title,
    required this.caption,
    required this.amount,
    required this.open,
    required this.onToggle,
    required this.rows,
  });

  @override
  Widget build(BuildContext context) => SoftPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: open,
          child: InkWell(
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
              child: Row(
                children: [
                  logo,
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(caption, style: fadedText(context)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  amount,
                  const SizedBox(width: 4),
                  AnimatedRotation(
                    turns: open ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Icon(
                      Icons.expand_more,
                      size: 20,
                      color: Theme.of(
                        context,
                      ).colorScheme.onSurface.withValues(alpha: 0.5),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          alignment: Alignment.topCenter,
          curve: Curves.easeOut,
          child: open
              ? Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: rows(),
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    ),
  );
}
