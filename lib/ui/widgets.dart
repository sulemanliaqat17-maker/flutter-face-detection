import 'dart:math' as math;
import 'dart:ui' show ImageFilter;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'app_state.dart';
import 'theme.dart';

class PrimaryButton extends StatelessWidget {
  const PrimaryButton(this.label,
      {super.key, required this.onPressed, this.icon, this.busy = false,
      this.background = AppColors.brand, this.foreground = Colors.white,
      this.trailingArrow = false});

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool busy;
  final bool trailingArrow;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 56,
      width: double.infinity,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.button),
          boxShadow: onPressed == null || background != AppColors.brand
              ? null
              : [
                  BoxShadow(
                      color: AppColors.brand.withOpacity(0.45),
                      blurRadius: 24,
                      offset: const Offset(0, 10),
                      spreadRadius: -10)
                ],
        ),
        child: FilledButton(
          onPressed: busy ? null : onPressed,
          style: FilledButton.styleFrom(
            backgroundColor: background,
            foregroundColor: foreground,
            disabledBackgroundColor: background.withOpacity(0.5),
            disabledForegroundColor: foreground.withOpacity(0.8),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.button)),
            textStyle: AppText.button,
          ),
          child: busy
              ? SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                      strokeWidth: 2.4, color: foreground))
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (icon != null) ...[
                      Icon(icon, size: 20),
                      const SizedBox(width: 8)
                    ],
                    Text(label),
                    if (trailingArrow) ...[
                      const SizedBox(width: 8),
                      const Icon(Icons.arrow_forward_rounded, size: 20)
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}

class SecondaryButton extends StatelessWidget {
  const SecondaryButton(this.label, {super.key, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 52,
      width: double.infinity,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.label,
          backgroundColor: Colors.white,
          side: const BorderSide(color: AppColors.border),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.button)),
          textStyle: AppText.button,
        ),
        child: Text(label),
      ),
    );
  }
}

class AppCard extends StatelessWidget {
  const AppCard({super.key, required this.child, this.padding,
      this.onTap, this.color = Colors.white});

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final VoidCallback? onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(AppRadius.card),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.card),
        onTap: onTap,
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.card),
            border: Border.all(color: AppColors.line),
          ),
          child: child,
        ),
      ),
    );
  }
}

class IconTile extends StatelessWidget {
  const IconTile(this.icon,
      {super.key, this.size = 44, this.color = AppColors.brand,
      this.background = AppColors.brandTint, this.radius = 14});

  final IconData icon;
  final double size;
  final double radius;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
          color: background, borderRadius: BorderRadius.circular(radius)),
      child: Icon(icon, color: color, size: size * 0.5),
    );
  }
}

class StatusPill extends StatelessWidget {
  const StatusPill(this.text,
      {super.key, required this.foreground, required this.background,
      this.border, this.icon, this.dot = false});

  final String text;
  final Color foreground;
  final Color background;
  final Color? border;
  final IconData? icon;
  final bool dot;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
        border: border == null ? null : Border.all(color: border!),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot)
            Container(
              width: 8,
              height: 8,
              margin: const EdgeInsets.only(right: 8),
              decoration:
                  BoxDecoration(color: foreground, shape: BoxShape.circle),
            ),
          if (icon != null) ...[
            Icon(icon, size: 16, color: foreground),
            const SizedBox(width: 8)
          ],
          Flexible(
            child: Text(text,
                style: AppText.small.copyWith(
                    color: foreground, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}

/// A round face photo from PNG bytes, or a neutral placeholder.
class FacePhoto extends StatelessWidget {
  const FacePhoto(this.png,
      {super.key, this.size = 116, this.borderColor = Colors.white,
      this.borderWidth = 4});

  final Uint8List? png;
  final double size;
  final Color borderColor;
  final double borderWidth;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppColors.line,
        border: Border.all(color: borderColor, width: borderWidth),
      ),
      child: ClipOval(
        child: png == null
            ? Icon(Icons.person_rounded,
                size: size * 0.5, color: AppColors.muted)
            : Image.memory(png!, fit: BoxFit.cover, gaplessPlayback: true),
      ),
    );
  }
}

/// Dims the camera outside a face oval and draws its ring.
///
/// [progress] null draws a dashed guide (positioning); 0..1 draws a solid ring
/// filling clockwise from the top (analysing / capture progress).
///
/// [oval] is read at paint time and repaints the painter when it changes, so
/// it can come straight from [OvalCameraLayout].
class FaceOvalPainter extends CustomPainter {
  FaceOvalPainter({required this.oval, this.progress, this.ringColor = Colors.white,
      this.progressColor = AppColors.brand, this.dim = 0.74})
      : super(repaint: oval);

  final ValueListenable<Rect> oval;
  final double? progress;
  final Color ringColor;
  final Color progressColor;
  final double dim;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect oval = this.oval.value;
    final Path outside = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addOval(oval);
    canvas.drawPath(outside,
        Paint()..color = AppColors.camera.withOpacity(dim));
    if (oval.isEmpty) return;

    if (progress == null) {
      final Paint dash = Paint()
        ..color = ringColor.withOpacity(0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round;
      final metric = (Path()..addOval(oval)).computeMetrics().first;
      double d = 0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, d + 10), dash);
        d += 19;
      }
      return;
    }
    final Paint track = Paint()
      ..color = Colors.white.withOpacity(0.18)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6;
    canvas.drawOval(oval, track);
    final double p = progress!.clamp(0.0, 1.0);
    if (p > 0) {
      canvas.drawArc(
        oval,
        -math.pi / 2,
        2 * math.pi * p,
        false,
        Paint()
          ..color = progressColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(FaceOvalPainter old) =>
      old.oval != oval ||
      old.progress != progress ||
      old.ringColor != ringColor ||
      old.progressColor != progressColor;
}

/// Round translucent button used on camera screens.
class GlassIconButton extends StatelessWidget {
  const GlassIconButton(this.icon, {super.key, required this.onTap});

  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withOpacity(0.14),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: SizedBox(
            width: 44, height: 44, child: Icon(icon, color: Colors.white, size: 22)),
      ),
    );
  }
}

/// Grabber + rounded top used by bottom sheets on camera screens.
class SheetHandle extends StatelessWidget {
  const SheetHandle({super.key});

  @override
  Widget build(BuildContext context) => Center(
        child: Container(
          width: 40,
          height: 4,
          decoration: BoxDecoration(
              color: AppColors.line, borderRadius: BorderRadius.circular(999)),
        ),
      );
}

/// Rects shared by every camera screen, so the oval sits in the same place.
Rect faceOvalRect(Size size, {double top = 0.44}) {
  // v2.17: the preview is cover-cropped, so a face at arm's length already
  // fills most of the width; a small oval made people hold the phone far away,
  // where the face is small and dim and reads as fake and doesn't match.
  final double w = math.min(size.width * 0.84, 400);
  final double h = math.min(w * 1.32, size.height * 0.62);
  final Offset c = Offset(size.width / 2, size.height * top);
  return Rect.fromCenter(center: c, width: w, height: h);
}

/// Lays out a camera screen: [top] at the top, [bottom] at the bottom,
/// [header] just above the face oval, and the oval itself sized to whatever
/// space is left between them. Every piece is measured, so the oval never
/// runs under the top bar, the instruction or the bottom panel on any screen
/// size, notch, navigation bar or system font scale.
///
/// The oval rect (in this widget's coordinates) is published to [oval] during
/// layout; painters take it as their `repaint` listenable. [ovalChild] is laid
/// out exactly over the oval (countdown, spinner, pose arrow).
class OvalCameraLayout extends StatelessWidget {
  const OvalCameraLayout({
    super.key,
    required this.oval,
    required this.top,
    required this.bottom,
    this.header,
    this.ovalChild,
    this.aspect = 1.25,
    this.widthFraction = 0.86,
    this.maxWidth = 400,
    this.gap = 28,
    this.sideGap = 16,
  });

  final ValueNotifier<Rect> oval;
  final Widget top;
  final Widget bottom;
  final Widget? header;
  final Widget? ovalChild;

  /// Oval height / width.
  final double aspect;
  final double widthFraction;
  final double maxWidth;

  /// Clear space kept above and below the oval (ticks, arrow).
  final double gap;

  /// Clear space kept left and right of the oval.
  final double sideGap;

  @override
  Widget build(BuildContext context) {
    return CustomMultiChildLayout(
      delegate: _OvalLayoutDelegate(
          oval: oval, aspect: aspect, widthFraction: widthFraction,
          maxWidth: maxWidth, gap: gap, sideGap: sideGap),
      children: [
        LayoutId(id: _OvalSlot.oval, child: ovalChild ?? const SizedBox.shrink()),
        if (header != null) LayoutId(id: _OvalSlot.header, child: header!),
        LayoutId(id: _OvalSlot.bottom, child: bottom),
        LayoutId(id: _OvalSlot.top, child: top),
      ],
    );
  }
}

enum _OvalSlot { top, header, bottom, oval }

class _OvalLayoutDelegate extends MultiChildLayoutDelegate {
  _OvalLayoutDelegate({required this.oval, required this.aspect,
      required this.widthFraction, required this.maxWidth, required this.gap,
      required this.sideGap});

  final ValueNotifier<Rect> oval;
  final double aspect, widthFraction, maxWidth, gap, sideGap;

  @override
  void performLayout(Size size) {
    final BoxConstraints full =
        BoxConstraints(minWidth: size.width, maxWidth: size.width, maxHeight: size.height);
    final double topH = layoutChild(_OvalSlot.top, full).height;
    positionChild(_OvalSlot.top, Offset.zero);
    final double bottomH = layoutChild(_OvalSlot.bottom, full).height;
    positionChild(_OvalSlot.bottom, Offset(0, size.height - bottomH));
    final double headerH =
        hasChild(_OvalSlot.header) ? layoutChild(_OvalSlot.header, full).height : 0;

    // The header and the oval are one block, centred in the free space.
    final double regionTop = topH + (headerH > 0 ? headerH + gap : gap);
    final double regionBottom = size.height - bottomH - gap;
    final double avail = math.max(0.0, regionBottom - regionTop);
    final double w0 = math.max(0.0, math.min(
        math.min(size.width * widthFraction, maxWidth), size.width - 2 * sideGap));
    final double h = math.min(w0 * aspect, avail);
    final double ovalTop = regionTop + (avail - h) / 2;
    final Rect r = Rect.fromLTWH((size.width - h / aspect) / 2, ovalTop, h / aspect, h);

    if (headerH > 0) {
      positionChild(_OvalSlot.header, Offset(0, ovalTop - gap - headerH));
    }
    layoutChild(_OvalSlot.oval, BoxConstraints.tight(r.size));
    positionChild(_OvalSlot.oval, r.topLeft);
    oval.value = r;
  }

  @override
  bool shouldRelayout(_OvalLayoutDelegate old) =>
      old.oval != oval || old.aspect != aspect || old.widthFraction != widthFraction ||
      old.maxWidth != maxWidth || old.gap != gap || old.sideGap != sideGap;
}

/// Shown when the camera cannot start, on both camera screens.
class CameraErrorView extends StatelessWidget {
  const CameraErrorView({super.key, required this.error, required this.onRetry});

  final Object? error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final String raw = "$error";
    final bool denied = raw.contains("AccessDenied") || raw.contains("permission");
    return ColoredBox(
      color: AppColors.camera,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            children: [
              const Spacer(),
              const IconTile(Icons.videocam_off_outlined,
                  size: 64, radius: 20, color: Colors.white,
                  background: Color(0x24FFFFFF)),
              const SizedBox(height: 20),
              Text(denied ? "Camera access needed" : "Camera unavailable",
                  textAlign: TextAlign.center,
                  style: AppText.h2.copyWith(color: Colors.white)),
              const SizedBox(height: 8),
              Text(
                  denied
                      ? "Allow camera access for FaceGuard in your phone's Settings, then try again."
                      : "The camera couldn't start. Close other apps using it and try again.",
                  textAlign: TextAlign.center,
                  style: AppText.body.copyWith(color: Colors.white70)),
              const Spacer(),
              PrimaryButton("Try again", icon: Icons.refresh_rounded, onPressed: onRetry),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: TextButton(
                  onPressed: () => Navigator.maybePop(context),
                  child: Text("Go back", style: AppText.button.copyWith(color: Colors.white)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Face-scan overlay: dims outside the oval, fades the top and bottom for
/// legible text, and draws a ring of ticks around the oval.
///
/// [progress] null: positioning, a soft light sweeps around the ring.
/// [progress] 0..1: the ticks fill clockwise in [fillColor] as the check runs.
class FaceScanOverlay extends StatefulWidget {
  const FaceScanOverlay({super.key, required this.oval, this.progress,
      this.fillColor = const Color(0xFF32D583), this.idleColor = Colors.white});

  /// Read at paint time (see [OvalCameraLayout]).
  final ValueListenable<Rect> oval;
  final double? progress;
  final Color fillColor;
  final Color idleColor;

  @override
  State<FaceScanOverlay> createState() => _FaceScanOverlayState();
}

class _FaceScanOverlayState extends State<FaceScanOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sweep = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2600))
    ..repeat();

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(end: widget.progress ?? 0),
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOut,
      builder: (_, p, __) => AnimatedBuilder(
        animation: _sweep,
        builder: (_, __) => CustomPaint(
          size: Size.infinite,
          painter: _FaceScanPainter(
            oval: widget.oval,
            progress: widget.progress == null ? null : p,
            sweep: _sweep.value,
            fillColor: widget.fillColor,
            idleColor: widget.idleColor,
          ),
        ),
      ),
    );
  }
}

class _FaceScanPainter extends CustomPainter {
  _FaceScanPainter({required this.oval, required this.progress,
      required this.sweep, required this.fillColor, required this.idleColor})
      : super(repaint: oval);

  final ValueListenable<Rect> oval;
  final double? progress;
  final double sweep;
  final Color fillColor;
  final Color idleColor;

  static const int _ticks = 72;

  @override
  void paint(Canvas canvas, Size size) {
    const Color shade = Color(0xFF05070D);
    final Rect oval = this.oval.value;
    final Path outside = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addOval(oval);
    canvas.drawPath(outside,
        Paint()..color = shade.withOpacity(0.78));
    final Rect top = Rect.fromLTWH(0, 0, size.width, size.height * 0.26);
    canvas.drawRect(
        top,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [shade.withOpacity(0.85), shade.withOpacity(0)],
          ).createShader(top));
    final Rect bottom =
        Rect.fromLTWH(0, size.height * 0.68, size.width, size.height * 0.32);
    canvas.drawRect(
        bottom,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [shade.withOpacity(0.95), shade.withOpacity(0)],
          ).createShader(bottom));
    if (oval.isEmpty) return;

    final double rx = oval.width / 2, ry = oval.height / 2;
    final Offset c = oval.center;
    final int lit = progress == null ? -1 : (progress!.clamp(0.0, 1.0) * _ticks).round();
    final Paint p = Paint()
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < _ticks; i++) {
      final double a = -math.pi / 2 + 2 * math.pi * i / _ticks;
      final double ca = math.cos(a), sa = math.sin(a);
      final Offset on = Offset(c.dx + rx * ca, c.dy + ry * sa);
      double nx = ca / rx, ny = sa / ry;
      final double l = math.sqrt(nx * nx + ny * ny);
      nx /= l;
      ny /= l;
      double len = 12;
      if (progress == null) {
        // a bright head with a 12-tick fading tail, travelling clockwise
        double behind = (sweep * _ticks - i) % _ticks;
        if (behind < 0) behind += _ticks;
        final double t = behind < 12 ? 1 - behind / 12 : 0;
        p.color = idleColor.withOpacity(0.26 + 0.64 * t);
        len += 4 * t;
      } else if (i < lit) {
        p.color = fillColor;
        len = 16;
      } else {
        p.color = Colors.white.withOpacity(0.22);
      }
      canvas.drawLine(Offset(on.dx + nx * 10, on.dy + ny * 10),
          Offset(on.dx + nx * (10 + len), on.dy + ny * (10 + len)), p);
    }
  }

  @override
  bool shouldRepaint(_FaceScanPainter old) =>
      old.progress != progress || old.sweep != sweep || old.oval != oval ||
      old.idleColor != idleColor;
}

/// Frosted-glass card used on the camera screens.
class GlassCard extends StatelessWidget {
  const GlassCard({super.key, required this.child,
      this.padding = const EdgeInsets.all(14)});

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.09),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Colors.white.withOpacity(0.14)),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// One small, low-contrast line of numbers at the bottom of a result screen:
/// `v2.17.12 · SM-A515F · L 0.32/0.41 (0.37) · ID 0.52/0.31 · Y82 · R:liveness`.
/// Testers send screen recordings, not logs, so the line is always shown
/// (release builds too), single line, ellipsized.
class DiagnosticsLine extends StatelessWidget {
  const DiagnosticsLine(this.diagnostics, {super.key, this.color});

  final ResultDiagnostics? diagnostics;
  final Color? color;

  static const MethodChannel _channel = MethodChannel('face_samples/save');
  static final Future<String> _version = PackageInfo.fromPlatform()
      .then((p) => 'v${p.version}')
      .catchError((_) => 'v?');
  static final Future<String> _model = _channel
      .invokeMethod<String>('deviceModel')
      .then((m) => m ?? '')
      .catchError((_) => '');

  static String _f(double v) => v.toStringAsFixed(2);

  static String format(String version, String model, ResultDiagnostics? d) {
    final List<String> parts = [version];
    if (model.isNotEmpty) parts.add(model);
    if (d != null) {
      if (d.model1 != null && d.model2 != null && d.fused != null) {
        parts.add('L ${_f(d.model1!)}/${_f(d.model2!)} (${_f(d.fused!)})');
      }
      if (d.idBest != null) {
        parts.add(d.idSecond == null
            ? 'ID ${_f(d.idBest!)}'
            : 'ID ${_f(d.idBest!)}/${_f(d.idSecond!)}');
      }
      if (d.luma != null) parts.add('Y${d.luma!.round()}');
      parts.add('R:${d.reason}');
    }
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<String>>(
      future: Future.wait([_version, _model]),
      builder: (context, snap) {
        final List<String> v = snap.data ?? const ['', ''];
        return Text(
          format(v[0], v[1], diagnostics),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          // never grows with the system font: it has to stay one line
          textScaler: TextScaler.noScaling,
          style: AppText.small.copyWith(
              fontSize: 10.5,
              fontWeight: FontWeight.w500,
              letterSpacing: 0.1,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: color ?? AppColors.muted.withOpacity(0.8)),
        );
      },
    );
  }
}
