import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';

class DashboardSkeleton extends StatefulWidget {
  const DashboardSkeleton({super.key});

  @override
  State<DashboardSkeleton> createState() => _DashboardSkeletonState();
}

class _DashboardSkeletonState extends State<DashboardSkeleton>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _anim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat();
    _anim = Tween<double>(
      begin: -2.0,
      end: 3.0,
    ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeInOutSine));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _anim,
    builder: (context, _) => ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // The sections a new dashboard shows, in the same order.
        Container(
          height: 170,
          padding: const EdgeInsets.all(20),
          alignment: Alignment.centerLeft,
          decoration: BoxDecoration(
            gradient: HeaderColors.gradientOf(context),
            borderRadius: BorderRadius.circular(28),
          ),
          child: Opacity(opacity: 0.35, child: _box(180, 34)),
        ),
        for (final section in [
          ('Online Orders', Icons.shopping_bag_outlined),
          ('UPI', Icons.qr_code_scanner),
        ]) ...[const SizedBox(height: 12), _card(_figure(section))],
      ],
    ),
  );

  Widget _box(double width, double height) =>
      _ShimmerBox(shimmerValue: _anim.value, width: width, height: height);

  Widget _card(Widget child) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(20),
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
    ),
    child: child,
  );

  Widget _figure((String, IconData) what) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(what.$2, size: 20, color: cs.primary),
        const SizedBox(height: 12),
        Text(
          what.$1,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: cs.onSurface.withValues(alpha: 0.7),
          ),
        ),
        const SizedBox(height: 6),
        _box(90, 21),
        const SizedBox(height: 6),
        _box(60, 12),
      ],
    );
  }
}

class _ShimmerBox extends StatelessWidget {
  final double shimmerValue;
  final double? width;
  final double height;
  static const radius = 6.0;

  const _ShimmerBox({
    required this.shimmerValue,
    this.width,
    required this.height,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final base = isDark ? Colors.grey.shade700 : Colors.grey.shade300;
    final highlight = isDark ? Colors.grey.shade500 : Colors.grey.shade100;

    return ShaderMask(
      blendMode: BlendMode.srcATop,
      shaderCallback: (bounds) => LinearGradient(
        begin: Alignment(shimmerValue - 1.5, 0),
        end: Alignment(shimmerValue, 0),
        colors: [base, highlight, base],
        stops: const [0.0, 0.5, 1.0],
      ).createShader(Rect.fromLTWH(0, 0, bounds.width, bounds.height)),
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: base,
          borderRadius: BorderRadius.circular(radius),
        ),
      ),
    );
  }
}
