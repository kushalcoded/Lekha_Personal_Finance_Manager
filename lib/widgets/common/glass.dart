import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// The app's standard block: a flat, rounded surface. (Once frosted glass, then
/// a bordered card; the name stayed to keep call sites stable.)
/// Accent cards pass an explicit [gradient] or [border].
class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Border? border;
  final Gradient? gradient;

  /// Overrides the default solid fill — used for semantic tint washes
  /// (e.g. positive/negative banners at ~7% alpha over the ground).
  final Color? color;
  final VoidCallback? onTap;

  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = AppTheme.blockRadius,
    this.border,
    this.gradient,
    this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final br = BorderRadius.circular(radius);

    Widget content = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: gradient == null ? (color ?? AppTheme.surface) : null,
        gradient: gradient,
        borderRadius: br,
        border: border,
      ),
      child: child,
    );

    if (onTap != null) {
      content = Stack(
        children: [
          content,
          Positioned.fill(
            child: Material(
              color: Colors.transparent,
              child: InkWell(borderRadius: br, onTap: onTap),
            ),
          ),
        ],
      );
    }

    return content;
  }
}
