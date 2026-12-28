import 'package:flutter/material.dart';

import 'brand_logo.dart';

/// A logo by its path (see `Logos`), or the first letter of [name] without
/// one. The name is always written next to it, so screen readers skip it.
class LogoImage extends StatelessWidget {
  final String? path;
  final String name;
  final Color color;
  final double size;

  /// Next to small text or in a menu.
  final bool small;

  const LogoImage(
    this.path, {
    super.key,
    required this.name,
    required this.color,
    this.size = 40,
    this.small = false,
  });

  static const _brands = 'brands/';

  @override
  Widget build(BuildContext context) {
    final path = this.path;
    if (path == null) return _letter();
    if (path.startsWith(_brands)) {
      return BrandLogo(
        path.substring(_brands.length),
        icon: Icons.storefront_outlined,
        color: color,
        size: size,
        tile: !small,
      );
    }
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        padding: EdgeInsets.all(small ? 0 : size * 0.15),
        decoration: small
            ? null
            : BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(size * 0.28),
              ),
        child: Image.asset(
          'assets/$path.png',
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, _, _) => _letter(),
        ),
      ),
    );
  }

  Widget _letter() => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      child: Text(
        name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase(),
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          fontSize: size * 0.5,
          height: 1,
          fontWeight: FontWeight.w800,
          color: color.computeLuminance() > 0.45
              ? Colors.black87
              : Colors.white,
        ),
      ),
    ),
  );
}
