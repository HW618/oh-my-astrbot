import 'package:material_ui/material_ui.dart';
import 'package:oh_my_astrbot/app/theme/app_colors.dart';

class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 34, this.radius});

  final double size;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: colors.accent,
        borderRadius: BorderRadius.circular(radius ?? size * 0.31),
        boxShadow: [
          BoxShadow(
            color: colors.accent.withValues(alpha: 0.24),
            blurRadius: size * 0.42,
            offset: Offset(0, size * 0.14),
          ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Icon(
            Icons.auto_awesome_rounded,
            size: size * 0.56,
            color: colors.onAccent,
          ),
          Positioned(
            right: size * 0.2,
            bottom: size * 0.2,
            child: Container(
              width: size * 0.1,
              height: size * 0.1,
              decoration: BoxDecoration(
                color: colors.onAccent.withValues(alpha: 0.85),
                shape: BoxShape.circle,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class StatusDot extends StatelessWidget {
  const StatusDot({
    super.key,
    this.color,
    this.size = 6,
    this.glow = false,
  });

  final Color? color;
  final double size;
  final bool glow;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final resolved = color ?? colors.success;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: resolved,
        shape: BoxShape.circle,
        boxShadow: glow
            ? [
                BoxShadow(
                  color: resolved.withValues(alpha: 0.5),
                  blurRadius: 6,
                ),
              ]
            : null,
      ),
    );
  }
}

class AppPill extends StatelessWidget {
  const AppPill({
    super.key,
    required this.label,
    this.color,
    this.background,
    this.dot = false,
    this.compact = false,
    this.icon,
  });

  final String label;
  final Color? color;
  final Color? background;
  final bool dot;
  final bool compact;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final foreground = color ?? colors.muted;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 7 : 9,
        vertical: compact ? 3 : 4,
      ),
      decoration: BoxDecoration(
        color: background ?? colors.surfaceSoft,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot) ...[
            StatusDot(color: foreground, size: 5),
            const SizedBox(width: 5),
          ],
          if (icon != null) ...[
            Icon(icon, size: 11, color: foreground),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              color: foreground,
              fontSize: compact ? 10 : 10.5,
              fontWeight: FontWeight.w600,
              height: 1.2,
              letterSpacing: 0.1,
            ),
          ),
        ],
      ),
    );
  }
}

class SectionLabel extends StatelessWidget {
  const SectionLabel({
    super.key,
    required this.label,
    this.trailing,
    this.padding = const EdgeInsets.only(bottom: 10),
  });

  final String label;
  final Widget? trailing;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(
            child: Text(
              label.toUpperCase(),
              style: TextStyle(
                color: colors.subtle,
                fontSize: 10,
                fontWeight: FontWeight.w500,
                letterSpacing: 1.2,
              ),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class DashedAction extends StatelessWidget {
  const DashedAction({
    super.key,
    required this.label,
    required this.onTap,
    this.icon = Icons.add_rounded,
    this.height = 48,
    this.color,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData icon;
  final double height;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final foreground = color ?? colors.ink2;
    return CustomPaint(
      painter: _DashedBorderPainter(
        color: color ?? colors.lineStrong,
        radius: 14,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(
            height: height,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 18, color: foreground),
                const SizedBox(width: 7),
                Text(
                  label,
                  style: TextStyle(
                    color: foreground,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          Radius.circular(radius),
        ),
      );
    const dash = 5.0;
    const gap = 4.0;
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        canvas.drawPath(
          metric.extractPath(distance, distance + dash),
          paint,
        );
        distance += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}

class LoadingDots extends StatefulWidget {
  const LoadingDots({super.key, this.size = 5, this.color});

  final double size;
  final Color? color;

  @override
  State<LoadingDots> createState() => _LoadingDotsState();
}

class _LoadingDotsState extends State<LoadingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final color = widget.color ?? colors.accent;
    final step = widget.size * 0.56;
    final width = widget.size * 3 + step * 3;
    return RepaintBoundary(
      child: CustomPaint(
        size: Size(width, widget.size),
        painter: _LoadingDotsPainter(
          animation: _controller,
          size: widget.size,
          color: color,
        ),
      ),
    );
  }
}

class _LoadingDotsPainter extends CustomPainter {
  _LoadingDotsPainter({
    required this.animation,
    required this.size,
    required this.color,
  }) : super(repaint: animation);

  final Animation<double> animation;
  final double size;
  final Color color;

  @override
  void paint(Canvas canvas, Size canvasSize) {
    final radius = size / 2;
    final hPad = size * 0.28;
    final paint = Paint();
    final value = animation.value;
    for (var index = 0; index < 3; index++) {
      final phase = (value - index * 0.18) % 1;
      final opacity =
          0.25 + 0.75 * (1 - (phase - 0.5).abs() * 2).clamp(0.0, 1.0);
      paint.color = color.withValues(alpha: opacity);
      final cx = hPad + radius + index * (size + hPad * 2);
      canvas.drawCircle(Offset(cx, radius), radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _LoadingDotsPainter oldDelegate) =>
      oldDelegate.size != size || oldDelegate.color != color;
}

void showAppSnack(BuildContext context, String message, {bool error = false}) {
  final colors = AppColors.of(context);
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      content: Row(
        children: [
          Icon(
            error
                ? Icons.error_outline_rounded
                : Icons.check_circle_outline_rounded,
            size: 17,
            color: error ? colors.danger : colors.success,
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(message)),
        ],
      ),
    ),
  );
}
