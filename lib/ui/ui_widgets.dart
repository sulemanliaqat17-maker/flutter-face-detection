// ─────────────────────────────────────────────────────────────────────────────
// Professional Enterprise UI Widgets
// V3 Final — clean, minimal, no over-decoration
// UI-only file. No inference or model logic here.
// ─────────────────────────────────────────────────────────────────────────────
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import 'app_theme.dart';

// ── GlassCard — bordered surface card ────────────────────────────────────────
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.padding,
    this.borderRadius = 12,
    this.borderColor,
    this.backgroundColor,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double borderRadius;
  final Color? borderColor;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding ?? EdgeInsets.all(16.w),
      decoration: BoxDecoration(
        color: backgroundColor ?? AppColors.card,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: borderColor ?? AppColors.cardBorder,
          width: 1,
        ),
      ),
      child: child,
    );
  }
}

// ── GradientButton — primary action button ────────────────────────────────────
class GradientButton extends StatefulWidget {
  const GradientButton({
    super.key,
    required this.label,
    this.icon,
    this.onTap,
    this.isLoading = false,
    this.width = double.infinity,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool isLoading;
  final double width;

  @override
  State<GradientButton> createState() => _GradientButtonState();
}

class _GradientButtonState extends State<GradientButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final bool enabled = widget.onTap != null && !widget.isLoading;

    return GestureDetector(
      onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
      onTapUp: enabled
          ? (_) {
              setState(() => _pressed = false);
              widget.onTap!();
            }
          : null,
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedOpacity(
        opacity: enabled ? 1.0 : 0.5,
        duration: const Duration(milliseconds: 150),
        child: AnimatedScale(
          scale: _pressed ? 0.98 : 1.0,
          duration: const Duration(milliseconds: 100),
          child: Container(
            width: widget.width,
            padding: EdgeInsets.symmetric(vertical: 14.h),
            decoration: BoxDecoration(
              gradient: enabled ? AppColors.primaryGradient : null,
              color: enabled ? null : AppColors.card,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (widget.isLoading)
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
                    ),
                  )
                else if (widget.icon != null) ...[
                  Icon(widget.icon, color: Colors.white, size: 18.sp),
                  SizedBox(width: 8.w),
                ],
                Text(widget.label, style: AppTextStyles.button),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── StatusBadge — LIVE / SPOOF / SCANNING ─────────────────────────────────────
class StatusBadge extends StatelessWidget {
  const StatusBadge._({
    required this.label,
    required this.color,
    required this.icon,
    this.pulsing = false,
  });

  factory StatusBadge.live() => const StatusBadge._(
        label: 'VERIFIED — LIVE',
        color: AppColors.live,
        icon: Icons.check_circle_outline_rounded,
      );

  factory StatusBadge.spoof() => const StatusBadge._(
        label: 'SPOOF DETECTED',
        color: AppColors.spoof,
        icon: Icons.block_rounded,
      );

  factory StatusBadge.scanning() => const StatusBadge._(
        label: 'SCANNING',
        color: AppColors.textSecondary,
        icon: Icons.radio_button_checked_rounded,
        pulsing: true,
      );

  final String label;
  final Color color;
  final IconData icon;
  final bool pulsing;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 8.h),
      decoration: BoxDecoration(
        color: color.withOpacity(0.10),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withOpacity(0.35), width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 15.sp),
          SizedBox(width: 7.w),
          Text(
            label,
            style: AppTextStyles.label.copyWith(
              color: color,
              letterSpacing: 1.0,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

// ── ConfidenceBar — single-line liveness confidence ──────────────────────────
class ConfidenceBar extends StatelessWidget {
  const ConfidenceBar({super.key, required this.value});

  /// 0.0–1.0 (probability of LIVE)
  final double value;

  @override
  Widget build(BuildContext context) {
    final Color barColor = value >= 0.6
        ? AppColors.live
        : value >= 0.35
            ? AppColors.warning
            : AppColors.spoof;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('LIVENESS SCORE', style: AppTextStyles.label),
            Text(
              '${(value * 100).toStringAsFixed(0)}%',
              style: AppTextStyles.caption.copyWith(
                color: barColor,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        SizedBox(height: 6.h),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: value.clamp(0.0, 1.0),
            minHeight: 5,
            backgroundColor: AppColors.divider,
            valueColor: AlwaysStoppedAnimation<Color>(barColor),
          ),
        ),
      ],
    );
  }
}

// ── StatChip — small labelled numeric stat ────────────────────────────────────
class StatChip extends StatelessWidget {
  const StatChip({
    super.key,
    required this.label,
    required this.value,
    this.valueColor = AppColors.textPrimary,
  });

  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value,
          style: AppTextStyles.headline3.copyWith(
            color: valueColor,
            fontSize: 20.sp,
          ),
        ),
        SizedBox(height: 2.h),
        Text(label, style: AppTextStyles.label, textAlign: TextAlign.center),
      ],
    );
  }
}

// ── FaceFramePainter — corner-bracket scanning frame ──────────────────────────
class FaceFramePainter extends CustomPainter {
  FaceFramePainter({
    required this.color,
    this.cornerLength = 24,
    this.strokeWidth = 3,
  });

  final Color color;
  final double cornerLength;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final r = const Radius.circular(4);
    final w = size.width;
    final h = size.height;
    final cl = cornerLength;

    // Top-left
    canvas.drawPath(
      Path()
        ..moveTo(0, cl)
        ..arcToPoint(Offset(cl, 0), radius: r),
      paint,
    );
    // Top-right
    canvas.drawPath(
      Path()
        ..moveTo(w - cl, 0)
        ..arcToPoint(Offset(w, cl), radius: r),
      paint,
    );
    // Bottom-left
    canvas.drawPath(
      Path()
        ..moveTo(0, h - cl)
        ..arcToPoint(Offset(cl, h), radius: r),
      paint,
    );
    // Bottom-right
    canvas.drawPath(
      Path()
        ..moveTo(w - cl, h)
        ..arcToPoint(Offset(w, h - cl), radius: r),
      paint,
    );
  }

  @override
  bool shouldRepaint(FaceFramePainter old) =>
      old.color != color || old.cornerLength != cornerLength;
}

// ── ScanRingPainter — rotating arc (camera screen only) ──────────────────────
class ScanRingPainter extends CustomPainter {
  ScanRingPainter({required this.progress, required this.color});

  final double progress; // 0.0–1.0
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 4;

    // Track ring
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = color.withOpacity(0.12)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    // Active arc
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -pi / 2,
      2 * pi * progress,
      false,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(ScanRingPainter old) =>
      old.progress != progress || old.color != color;
}

// ── PremiumLoader — full-screen loading state ─────────────────────────────────
class PremiumLoader extends StatelessWidget {
  const PremiumLoader({super.key, this.message = 'Loading…'});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 32,
            height: 32,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
            ),
          ),
          SizedBox(height: 16.h),
          Text(message, style: AppTextStyles.body2),
        ],
      ),
    );
  }
}
