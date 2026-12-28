import 'package:flutter/material.dart';

/// The SpendWise logo as a rounded tile.
class AppLogo extends StatelessWidget {
  final double size;

  const AppLogo({super.key, required this.size});

  // The artwork is 1024 px wide with a white margin around a 794 px tile;
  // drawn this much larger than the tile, the margin falls outside the clip.
  static const _zoom = 1024 / 780;

  @override
  Widget build(BuildContext context) {
    final drawn = size * _zoom;
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.26),
        child: SizedBox.square(
          dimension: size,
          child: OverflowBox(
            maxWidth: drawn,
            maxHeight: drawn,
            child: Image.asset(
              'assets/icon/spendwise.png',
              width: drawn,
              height: drawn,
              // The file is far larger than any place it is shown in.
              cacheWidth: (drawn * MediaQuery.devicePixelRatioOf(context))
                  .ceil(),
              filterQuality: FilterQuality.medium,
            ),
          ),
        ),
      ),
    );
  }
}

/// A page's title in its app bar, with the logo in front. Where the two don't
/// fit side by side the logo gives way, so it never cuts the title short.
class LogoTitle extends StatelessWidget {
  final String title;
  final TextStyle? style;

  const LogoTitle(this.title, {super.key, this.style});

  static const _logo = 28.0;
  static const _gap = 10.0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final text = TextPainter(
          text: TextSpan(
            text: title,
            style: DefaultTextStyle.of(context).style.merge(style),
          ),
          maxLines: 1,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final fits = text.width.ceil() + _logo + _gap <= constraints.maxWidth;
        text.dispose();
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (fits) ...[
              const AppLogo(size: _logo),
              const SizedBox(width: _gap),
            ],
            Flexible(
              child: Text(title, style: style, overflow: TextOverflow.ellipsis),
            ),
          ],
        );
      },
    );
  }
}
