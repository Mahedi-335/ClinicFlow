import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../app/theme.dart';
import '../models/models.dart';

/// Premium shield + pulse brand mark, drawn so it stays crisp at any size.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 52, this.onDark = true});

  final double size;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'ClinicFlow logo',
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: onDark
              ? LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Colors.white.withValues(alpha: 0.24),
                    Colors.white.withValues(alpha: 0.07),
                  ],
                )
              : heroGradient,
          borderRadius: BorderRadius.circular(size * 0.32),
          border: Border.all(
            color: onDark
                ? Colors.white.withValues(alpha: 0.38)
                : Colors.transparent,
          ),
          boxShadow: [
            BoxShadow(
              color: ClinicColors.teal.withValues(alpha: onDark ? 0.35 : 0.28),
              blurRadius: size * 0.36,
              offset: Offset(0, size * 0.14),
            ),
          ],
        ),
        child: CustomPaint(
          painter: _ShieldPulsePainter(),
          size: Size.square(size),
        ),
      ),
    );
  }
}

class _ShieldPulsePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final shield = Path()
      ..moveTo(w * 0.50, w * 0.16)
      ..lineTo(w * 0.76, w * 0.26)
      ..lineTo(w * 0.76, w * 0.50)
      ..quadraticBezierTo(w * 0.76, w * 0.72, w * 0.50, w * 0.86)
      ..quadraticBezierTo(w * 0.24, w * 0.72, w * 0.24, w * 0.50)
      ..lineTo(w * 0.24, w * 0.26)
      ..close();
    canvas.drawPath(
      shield,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.055
        ..strokeJoin = StrokeJoin.round
        ..color = Colors.white,
    );
    final pulse = Path()
      ..moveTo(w * 0.33, w * 0.52)
      ..lineTo(w * 0.44, w * 0.52)
      ..lineTo(w * 0.50, w * 0.38)
      ..lineTo(w * 0.57, w * 0.64)
      ..lineTo(w * 0.62, w * 0.52)
      ..lineTo(w * 0.68, w * 0.52);
    canvas.drawPath(
      pulse,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.06
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = ClinicColors.mint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Subtle ECG pulse line + soft mesh glows used inside hero headers.
class PulseMotif extends StatelessWidget {
  const PulseMotif({super.key, this.opacity = 0.5});

  final double opacity;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: CustomPaint(
        painter: _PulseMotifPainter(opacity),
        size: Size.infinite,
      ),
    );
  }
}

class _PulseMotifPainter extends CustomPainter {
  _PulseMotifPainter(this.opacity);

  final double opacity;

  @override
  void paint(Canvas canvas, Size size) {
    final glow = Paint()
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 42);
    glow.color = ClinicColors.mint.withValues(alpha: 0.20 * opacity);
    canvas.drawCircle(
      Offset(size.width * 0.92, size.height * 0.05),
      size.width * 0.34,
      glow,
    );
    glow.color = ClinicColors.sky.withValues(alpha: 0.14 * opacity);
    canvas.drawCircle(
      Offset(size.width * 0.08, size.height * 1.05),
      size.width * 0.30,
      glow,
    );
    final y = size.height * 0.82;
    final path = Path()..moveTo(-10, y);
    final step = size.width / 6;
    for (var i = 0; i < 6; i++) {
      final x = step * i;
      path
        ..lineTo(x + step * 0.42, y)
        ..lineTo(x + step * 0.52, y - size.height * 0.16)
        ..lineTo(x + step * 0.62, y + size.height * 0.10)
        ..lineTo(x + step * 0.70, y);
    }
    path.lineTo(size.width + 10, y);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = ClinicColors.mint.withValues(alpha: 0.34 * opacity),
    );
  }

  @override
  bool shouldRepaint(covariant _PulseMotifPainter old) =>
      old.opacity != opacity;
}

class GradientHeader extends StatelessWidget {
  const GradientHeader({
    super.key,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.child,
  });

  final String title;
  final String subtitle;
  final Widget? trailing;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: EdgeInsets.zero,
      decoration: BoxDecoration(
        gradient: heroGradient,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(36)),
        boxShadow: [
          BoxShadow(
            color: ClinicColors.navy.withValues(alpha: 0.32),
            blurRadius: 32,
            offset: const Offset(0, 16),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(36)),
        child: Stack(
          children: [
            const Positioned.fill(child: PulseMotif()),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.page,
                Space.xl,
                Space.page,
                Space.xxl,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const BrandMark(size: 46),
                      const SizedBox(width: Space.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                title,
                                maxLines: 1,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 24,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.3,
                                ),
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              subtitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.84),
                                fontSize: 13,
                                height: 1.35,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (trailing != null) ...[
                        const SizedBox(width: Space.sm),
                        trailing!,
                      ],
                    ],
                  ),
                  if (child != null) ...[
                    const SizedBox(height: Space.lg),
                    child!,
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class DemoBadge extends StatelessWidget {
  const DemoBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(Radii.pill),
        border: Border.all(color: Colors.white.withValues(alpha: 0.30)),
      ),
      child: Text(
        'demo_data'.tr.toUpperCase(),
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.7,
        ),
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontFamily: 'Roboto',
                  fontFamilyFallback: ['Noto Sans Bengali', 'sans-serif'],
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: ClinicColors.ink,
                  letterSpacing: -0.2,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 3),
                Text(subtitle!, style: Theme.of(context).textTheme.bodySmall),
              ],
            ],
          ),
        ),
        if (actionLabel != null)
          TextButton(onPressed: onAction, child: Text(actionLabel!)),
      ],
    );
  }
}

/// Slim per-screen title on the light canvas — the pattern real clinic
/// apps use: large title left, small subtitle, ONE icon action right.
/// No branded header blob, ever, on tab screens.
class SlimTitle extends StatelessWidget {
  const SlimTitle({
    super.key,
    required this.title,
    this.subtitle,
    this.actionIcon,
    this.actionTooltip,
    this.onAction,
    this.trailing,
  });
  final String title;
  final String? subtitle;
  final IconData? actionIcon;
  final String? actionTooltip;
  final VoidCallback? onAction;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'Roboto',
                  fontFamilyFallback: ['Noto Sans Bengali', 'sans-serif'],
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  color: ClinicColors.ink,
                  letterSpacing: -0.6,
                  height: 1.1,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 3),
                Text(
                  subtitle!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Roboto',
                    fontFamilyFallback: ['Noto Sans Bengali', 'sans-serif'],
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: ClinicColors.slate,
                    height: 1.3,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (trailing != null) trailing!,
        if (actionIcon != null)
          Semantics(
            button: true,
            label: actionTooltip ?? title,
            child: Material(
              color: Colors.white,
              shape: const CircleBorder(
                side: BorderSide(color: ClinicColors.cardBorder),
              ),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onAction,
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: Icon(
                    actionIcon,
                    size: 23,
                    color: ClinicColors.tealDark,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Small avatar + greeting row, home screen only.
class GreetingRow extends StatelessWidget {
  const GreetingRow({
    super.key,
    required this.greeting,
    required this.subtitle,
    required this.initials,
    this.onBell,
  });
  final String greeting;
  final String subtitle;
  final String initials;
  final VoidCallback? onBell;
  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        CircleAvatar(
          radius: 24,
          backgroundColor: ClinicColors.tealSoft,
          child: Text(
            initials,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: ClinicColors.tealDark,
            ),
          ),
        ),
        const SizedBox(width: Space.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                greeting,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'Roboto',
                  fontFamilyFallback: ['Noto Sans Bengali', 'sans-serif'],
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: ClinicColors.ink,
                  letterSpacing: -0.3,
                ),
              ),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'Roboto',
                  fontFamilyFallback: ['Noto Sans Bengali', 'sans-serif'],
                  fontSize: 13,
                  color: ClinicColors.slate,
                ),
              ),
            ],
          ),
        ),
        if (onBell != null)
          Material(
            color: Colors.white,
            shape: const CircleBorder(
              side: BorderSide(color: ClinicColors.cardBorder),
            ),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onBell,
              child: const SizedBox(
                width: 48,
                height: 48,
                child: Icon(
                  Icons.notifications_none_rounded,
                  size: 23,
                  color: ClinicColors.tealDark,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class PremiumCard extends StatelessWidget {
  const PremiumCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(Space.lg),
    this.accent,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;

  /// Optional luminous top accent strip.
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final padded = Padding(padding: padding, child: child);
    final content = accent == null
        ? padded
        : Stack(
            children: [
              padded,
              Positioned(
                top: 0,
                left: 22,
                right: 22,
                child: Container(
                  height: 4,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [accent!, accent!.withValues(alpha: 0.25)],
                    ),
                    borderRadius: const BorderRadius.vertical(
                      bottom: Radius.circular(4),
                    ),
                  ),
                ),
              ),
            ],
          );
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white, Color(0xFFF8FBFD)],
        ),
        borderRadius: BorderRadius.circular(Radii.card),
        border: Border.all(color: ClinicColors.cardBorder),
        boxShadow: [
          BoxShadow(
            color: ClinicColors.navy.withValues(alpha: 0.10),
            blurRadius: 26,
            offset: const Offset(0, 12),
          ),
          BoxShadow(
            color: ClinicColors.teal.withValues(alpha: 0.06),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: onTap == null
          ? content
          : Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(Radii.card),
                child: content,
              ),
            ),
    );
  }
}

class MetricCard extends StatelessWidget {
  const MetricCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.accent = ClinicColors.teal,
    this.soft = ClinicColors.tealSoft,
    this.trend,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color accent;
  final Color soft;

  /// Optional mini trend (0..1 values) drawn as a soft sparkline.
  final List<double>? trend;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$label: $value',
      child: PremiumCard(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [accent, ClinicColors.mint],
                    ),
                    borderRadius: BorderRadius.circular(15),
                    boxShadow: [
                      BoxShadow(
                        color: accent.withValues(alpha: 0.35),
                        blurRadius: 12,
                        offset: const Offset(0, 5),
                      ),
                    ],
                  ),
                  child: Icon(icon, color: Colors.white, size: 24),
                ),
                const Spacer(),
                if (trend != null)
                  SizedBox(
                    width: 52,
                    height: 26,
                    child: CustomPaint(painter: _SparkPainter(trend!, accent)),
                  ),
              ],
            ),
            const SizedBox(height: Space.md),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: const TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  color: ClinicColors.ink,
                  letterSpacing: -0.6,
                  height: 1.05,
                ),
              ),
            ),
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: ClinicColors.slate,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                height: 1.25,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SparkPainter extends CustomPainter {
  _SparkPainter(this.values, this.color);

  final List<double> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = size.width * i / (values.length - 1);
      final y = size.height * (1 - values[i].clamp(0.0, 1.0) * 0.85) - 2;
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    final fill = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(fill, Paint()..color = color.withValues(alpha: 0.14));
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _SparkPainter old) =>
      old.values != values || old.color != color;
}

/// Two metric tiles forced to identical height — no unequal blocks.
class EqualMetricRow extends StatelessWidget {
  const EqualMetricRow({super.key, required this.left, required this.right});

  final Widget left;
  final Widget right;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: left),
          const SizedBox(width: Space.md),
          Expanded(child: right),
        ],
      ),
    );
  }
}

/// Circular progress ring with centred label (today summary, BMI, balance).
class ProgressRing extends StatelessWidget {
  const ProgressRing({
    super.key,
    required this.fraction,
    required this.center,
    this.caption,
    this.size = 92,
    this.color = ClinicColors.mint,
    this.trackColor,
    this.centerColor = Colors.white,
    this.captionColor,
  });

  final double fraction;
  final String center;
  final String? caption;
  final double size;
  final Color color;
  final Color? trackColor;
  final Color centerColor;
  final Color? captionColor;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$center ${caption ?? ''}',
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            CustomPaint(
              size: Size.square(size),
              painter: _RingPainter(
                fraction.clamp(0.0, 1.0),
                color,
                trackColor ?? Colors.white.withValues(alpha: 0.18),
              ),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    center,
                    style: TextStyle(
                      color: centerColor,
                      fontSize: size * 0.24,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                      height: 1,
                    ),
                  ),
                  if (caption != null)
                    Text(
                      caption!,
                      style: TextStyle(
                        color:
                            captionColor ?? centerColor.withValues(alpha: 0.75),
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.fraction, this.color, this.track);

  final double fraction;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final stroke = size.width * 0.09;
    canvas.drawArc(
      rect.deflate(stroke / 2),
      0,
      math.pi * 2,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = track,
    );
    canvas.drawArc(
      rect.deflate(stroke / 2),
      -math.pi / 2,
      math.pi * 2 * fraction,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) =>
      old.fraction != fraction || old.color != color;
}

/// Horizontal pipeline: order → collect → processing → result → authorize.
class PipelineStepper extends StatelessWidget {
  const PipelineStepper({
    super.key,
    required this.steps,
    required this.currentIndex,
    this.critical = false,
  });

  final List<String> steps;

  /// Index of the active step; steps before it are complete.
  final int currentIndex;
  final bool critical;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Progress: ${steps[currentIndex.clamp(0, steps.length - 1)]}',
      child: Row(
        children: [
          for (var i = 0; i < steps.length; i++) ...[
            Expanded(
              child: Column(
                children: [
                  Container(
                    width: 26,
                    height: 26,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: i < currentIndex
                          ? tealGradient
                          : i == currentIndex
                              ? LinearGradient(
                                  colors: critical
                                      ? const [
                                          ClinicColors.red,
                                          Color(0xFFE5484D),
                                        ]
                                      : const [
                                          ClinicColors.navy,
                                          ClinicColors.tealDark,
                                        ],
                                )
                              : null,
                      color: i > currentIndex ? ClinicColors.surface : null,
                      border: Border.all(
                        color: i > currentIndex
                            ? ClinicColors.cardBorder
                            : Colors.transparent,
                      ),
                    ),
                    child: Icon(
                      i < currentIndex
                          ? Icons.check_rounded
                          : critical && i == currentIndex
                              ? Icons.priority_high_rounded
                              : Icons.circle,
                      size: i < currentIndex ? 15 : 8,
                      color:
                          i > currentIndex ? ClinicColors.slate : Colors.white,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    steps[i],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight:
                          i == currentIndex ? FontWeight.w800 : FontWeight.w600,
                      color: i == currentIndex
                          ? ClinicColors.ink
                          : ClinicColors.slate,
                    ),
                  ),
                ],
              ),
            ),
            if (i < steps.length - 1)
              Container(
                width: 14,
                height: 3,
                margin: const EdgeInsets.only(bottom: 22),
                decoration: BoxDecoration(
                  color: i < currentIndex
                      ? ClinicColors.teal
                      : ClinicColors.cardBorder,
                  borderRadius: BorderRadius.circular(Radii.pill),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// Fade + rise entrance with optional stagger delay.
class AnimatedEntrance extends StatelessWidget {
  const AnimatedEntrance({
    super.key,
    required this.child,
    this.delay = Duration.zero,
  });

  final Widget child;
  final Duration delay;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 480) + delay,
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        final t = delay == Duration.zero
            ? value
            : ((value - delay.inMilliseconds / 480).clamp(0.0, 1.0));
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, 14 * (1 - t)),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

/// Status is never colour alone: every chip carries icon + text.
class StatusChip extends StatelessWidget {
  const StatusChip({
    super.key,
    required this.label,
    required this.icon,
    required this.color,
    required this.soft,
  });

  final String label;
  final IconData icon;
  final Color color;
  final Color soft;

  factory StatusChip.appointment(AppointmentStatus status) {
    return switch (status) {
      AppointmentStatus.requested => StatusChip(
          label: 'requested'.tr,
          icon: Icons.schedule_rounded,
          color: ClinicColors.violet,
          soft: ClinicColors.violetSoft,
        ),
      AppointmentStatus.confirmed => StatusChip(
          label: 'confirmed'.tr,
          icon: Icons.event_available_rounded,
          color: ClinicColors.blue,
          soft: ClinicColors.blueSoft,
        ),
      AppointmentStatus.checkedIn => StatusChip(
          label: 'checked_in'.tr,
          icon: Icons.how_to_reg_rounded,
          color: ClinicColors.tealDark,
          soft: ClinicColors.tealSoft,
        ),
      AppointmentStatus.inProgress => StatusChip(
          label: 'in_progress'.tr,
          icon: Icons.medical_services_rounded,
          color: ClinicColors.amber,
          soft: ClinicColors.amberSoft,
        ),
      AppointmentStatus.completed => StatusChip(
          label: 'completed'.tr,
          icon: Icons.task_alt_rounded,
          color: ClinicColors.green,
          soft: ClinicColors.greenSoft,
        ),
      AppointmentStatus.cancelled => StatusChip(
          label: 'cancelled'.tr,
          icon: Icons.cancel_rounded,
          color: ClinicColors.red,
          soft: ClinicColors.redSoft,
        ),
      AppointmentStatus.noShow => StatusChip(
          label: 'no_show'.tr,
          icon: Icons.person_off_rounded,
          color: ClinicColors.red,
          soft: ClinicColors.redSoft,
        ),
    };
  }

  factory StatusChip.queue(QueueStatus status) {
    return switch (status) {
      QueueStatus.waiting => StatusChip(
          label: 'waiting'.tr,
          icon: Icons.hourglass_top_rounded,
          color: ClinicColors.blue,
          soft: ClinicColors.blueSoft,
        ),
      QueueStatus.called => StatusChip(
          label: 'called'.tr,
          icon: Icons.campaign_rounded,
          color: ClinicColors.amber,
          soft: ClinicColors.amberSoft,
        ),
      QueueStatus.serving => StatusChip(
          label: 'serving'.tr,
          icon: Icons.medical_services_rounded,
          color: ClinicColors.tealDark,
          soft: ClinicColors.tealSoft,
        ),
      QueueStatus.skipped => StatusChip(
          label: 'skipped'.tr,
          icon: Icons.skip_next_rounded,
          color: ClinicColors.violet,
          soft: ClinicColors.violetSoft,
        ),
      QueueStatus.completed => StatusChip(
          label: 'completed'.tr,
          icon: Icons.task_alt_rounded,
          color: ClinicColors.green,
          soft: ClinicColors.greenSoft,
        ),
      QueueStatus.cancelled => StatusChip(
          label: 'cancelled'.tr,
          icon: Icons.cancel_rounded,
          color: ClinicColors.red,
          soft: ClinicColors.redSoft,
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: soft,
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class AvatarBadge extends StatelessWidget {
  const AvatarBadge({super.key, required this.initials, this.size = 48});

  final String initials;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [ClinicColors.navy, ClinicColors.tealDark, ClinicColors.mint],
        ),
        boxShadow: [
          BoxShadow(
            color: ClinicColors.teal.withValues(alpha: 0.30),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
        borderRadius: BorderRadius.circular(size * 0.34),
      ),
      child: Text(
        initials,
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w800,
          fontSize: size * 0.34,
        ),
      ),
    );
  }
}

class SearchField extends StatelessWidget {
  const SearchField({
    super.key,
    required this.hint,
    required this.onChanged,
    this.controller,
  });

  final String hint;
  final ValueChanged<String> onChanged;
  final TextEditingController? controller;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(Radii.pill),
        border: Border.all(color: ClinicColors.cardBorder),
        boxShadow: softShadow(0.08),
      ),
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: hint,
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          prefixIcon: Container(
            margin: const EdgeInsets.all(8),
            decoration: const BoxDecoration(
              gradient: tealGradient,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.search_rounded,
              color: Colors.white,
              size: 20,
            ),
          ),
        ),
      ),
    );
  }
}

/// Shared empty / loading / error / permission / offline states so no
/// screen ever shows a blank or basic fallback.
class StateView extends StatelessWidget {
  const StateView({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  factory StateView.empty({String title = 'Nothing here yet'}) => StateView(
        icon: Icons.inbox_rounded,
        title: title,
        message: 'New items will appear here as soon as they are added.',
      );

  factory StateView.error({VoidCallback? onRetry}) => StateView(
        icon: Icons.cloud_off_rounded,
        title: 'Could not load',
        message: 'Check the connection and try again. Nothing was lost.',
        actionLabel: 'retry'.tr,
        onAction: onRetry,
      );

  factory StateView.permission() => const StateView(
        icon: Icons.lock_rounded,
        title: 'Not available for your role',
        message:
            'This section is restricted to protect patient privacy. Ask an administrator if you need access.',
      );

  factory StateView.offline() => StateView(
        icon: Icons.wifi_off_rounded,
        title: 'offline'.tr,
        message: 'Changes will sync when the connection returns.',
      );

  @override
  Widget build(BuildContext context) {
    return PremiumCard(
      padding: const EdgeInsets.all(Space.xxl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: 92,
                height: 92,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: ClinicColors.tealSoft.withValues(alpha: 0.45),
                ),
              ),
              Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [ClinicColors.tealSoft, ClinicColors.mintSoft],
                  ),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: ClinicColors.teal.withValues(alpha: 0.22),
                  ),
                ),
                child: Icon(icon, color: ClinicColors.tealDark, size: 31),
              ),
            ],
          ),
          const SizedBox(height: Space.lg),
          Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: Space.sm),
          Text(
            message,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (actionLabel != null) ...[
            const SizedBox(height: Space.lg),
            OutlinedButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
  }
}

class LoadingView extends StatefulWidget {
  const LoadingView({super.key, this.label = 'Loading…'});

  final String label;

  @override
  State<LoadingView> createState() => _LoadingViewState();
}

class _LoadingViewState extends State<LoadingView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _bar(double widthFraction, double height) {
    return FractionallySizedBox(
      alignment: Alignment.centerLeft,
      widthFactor: widthFraction,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = _controller.value;
          return Container(
            height: height,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(Radii.pill),
              gradient: LinearGradient(
                begin: Alignment(-1 + 2 * t, 0),
                end: Alignment(1 + 2 * t, 0),
                colors: const [
                  Color(0xFFE4EDF5),
                  Color(0xFFF4F9FB),
                  Color(0xFFE4EDF5),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: widget.label,
      child: PremiumCard(
        padding: const EdgeInsets.all(Space.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                // Fixed width: a fractional bar inside a Row gets
                // unbounded width and crashes layout.
                SizedBox(width: 56, child: _bar(1, 44)),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _bar(0.72, 14),
                      const SizedBox(height: Space.sm),
                      _bar(0.46, 12),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.lg),
            _bar(1, 14),
            const SizedBox(height: Space.sm),
            _bar(0.84, 14),
            const SizedBox(height: Space.lg),
            Text(widget.label, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: ClinicColors.amberSoft,
        borderRadius: BorderRadius.circular(Radii.inner),
        border: Border.all(color: ClinicColors.amber.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.wifi_off_rounded,
            color: ClinicColors.amber,
            size: 19,
          ),
          const SizedBox(width: Space.sm),
          Expanded(
            child: Text(
              'offline'.tr,
              style: const TextStyle(
                color: ClinicColors.amber,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: Container(
        width: double.infinity,
        height: 58,
        decoration: BoxDecoration(
          gradient: enabled ? heroGradient : null,
          color: enabled ? null : ClinicColors.cardBorder,
          borderRadius: BorderRadius.circular(Radii.inner + 2),
          boxShadow: enabled
              ? [
                  BoxShadow(
                    color: ClinicColors.navy.withValues(alpha: 0.30),
                    blurRadius: 18,
                    offset: const Offset(0, 8),
                  ),
                ]
              : null,
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(Radii.inner + 2),
            onTap: enabled
                ? () {
                    HapticFeedback.lightImpact();
                    onPressed!();
                  }
                : null,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 20, color: Colors.white),
                  const SizedBox(width: Space.sm),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.1,
                    ),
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

void showClinicSnack(String message) {
  Get.snackbar(
    'ClinicFlow',
    message,
    snackPosition: SnackPosition.BOTTOM,
    margin: const EdgeInsets.all(Space.lg),
    backgroundColor: ClinicColors.navy,
    colorText: Colors.white,
    duration: const Duration(seconds: 3),
  );
}

/// Page scaffold for pushed screens: gradient mini-header + scroll body.
class ClinicPage extends StatelessWidget {
  const ClinicPage({
    super.key,
    required this.title,
    required this.subtitle,
    required this.children,
    this.floatingActionButton,
  });

  final String title;
  final String subtitle;
  final List<Widget> children;
  final Widget? floatingActionButton;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: floatingActionButton,
      body: ColoredBox(
        color: ClinicColors.surface,
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.only(bottom: Space.xxl),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.sm,
                  Space.sm,
                  Space.page,
                  0,
                ),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Back',
                      onPressed: () => Get.back<void>(),
                      icon: const Icon(
                        Icons.arrow_back_rounded,
                        color: ClinicColors.ink,
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'Roboto',
                              fontFamilyFallback: [
                                'Noto Sans Bengali',
                                'sans-serif',
                              ],
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: ClinicColors.ink,
                              letterSpacing: -0.4,
                            ),
                          ),
                          if (subtitle.isNotEmpty)
                            Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: ClinicColors.slate,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.page,
                  Space.xl,
                  Space.page,
                  0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: children,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
