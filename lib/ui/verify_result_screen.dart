import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_state.dart';
import 'theme.dart';
import 'widgets.dart';

/// Verified / blocked / not registered, each with one clear next action.
/// Pops with a [ResultAction].
class VerifyResultScreen extends StatelessWidget {
  const VerifyResultScreen({super.key, required this.outcome});

  final VerifyOutcome outcome;

  @override
  Widget build(BuildContext context) {
    switch (outcome.kind) {
      case VerifyResultKind.verified:
        return _VerifiedView(outcome: outcome);
      case VerifyResultKind.spoof:
        return _BlockedView(outcome: outcome);
      case VerifyResultKind.notRegistered:
        return _UnknownView(outcome: outcome);
    }
  }
}

String _weekdayTime(DateTime t) {
  const days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
  final int h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final String m = t.minute.toString().padLeft(2, '0');
  return "${days[t.weekday - 1]} · $h:$m ${t.hour < 12 ? 'AM' : 'PM'}";
}

class _VerifiedView extends StatefulWidget {
  const _VerifiedView({required this.outcome});
  final VerifyOutcome outcome;

  @override
  State<_VerifiedView> createState() => _VerifiedViewState();
}

class _VerifiedViewState extends State<_VerifiedView> {
  int _left = 3;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    HapticFeedback.mediumImpact();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      if (_left <= 1) {
        t.cancel();
        Navigator.pop(context, ResultAction.home);
      } else {
        setState(() => _left--);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.outcome;
    final String first = (o.name ?? '').trim().split(RegExp(r'\s+')).first;
    final int pct = ((o.matchScore ?? 0) * 100).round().clamp(0, 100);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF079455), AppColors.successDeep],
            ),
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 10),
              child: Column(
                children: [
                  const Spacer(flex: 3),
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      FacePhoto(o.facePng, size: 136, borderWidth: 5),
                      Positioned(
                        right: -2,
                        bottom: 2,
                        child: Container(
                          width: 48,
                          height: 48,
                          decoration: const BoxDecoration(
                              color: Colors.white, shape: BoxShape.circle,
                              boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 16, offset: Offset(0, 6))]),
                          child: const Icon(Icons.check_rounded,
                              color: Color(0xFF079455), size: 28),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 28),
                  Text("CHECKED IN",
                      style: AppText.caption.copyWith(
                          color: Colors.white70, fontSize: 14, letterSpacing: 1)),
                  const SizedBox(height: 6),
                  Text(first.isEmpty ? "Welcome" : "Welcome, $first",
                      textAlign: TextAlign.center,
                      style: AppText.h1.copyWith(color: Colors.white, fontSize: 32, height: 38 / 32)),
                  const SizedBox(height: 8),
                  Text(_weekdayTime(o.at ?? DateTime.now()),
                      style: AppText.body.copyWith(color: Colors.white70)),
                  const SizedBox(height: 28),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      StatusPill("Live person",
                          icon: Icons.verified_user_outlined,
                          foreground: Colors.white,
                          background: Colors.white.withOpacity(0.16)),
                      if (o.matchScore != null)
                        StatusPill("$pct% match",
                            icon: Icons.person_outline_rounded,
                            foreground: Colors.white,
                            background: Colors.white.withOpacity(0.16)),
                    ],
                  ),
                  const Spacer(flex: 4),
                  Text("Returning to home in ${_left}s",
                      style: AppText.small.copyWith(color: Colors.white70)),
                  const SizedBox(height: 12),
                  PrimaryButton("Done",
                      background: Colors.white,
                      foreground: AppColors.successDeep,
                      onPressed: () => Navigator.pop(context, ResultAction.home)),
                  const SizedBox(height: 12),
                  DiagnosticsLine(widget.outcome.diagnostics,
                      color: Colors.white.withOpacity(0.45)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BlockedView extends StatefulWidget {
  const _BlockedView({required this.outcome});
  final VerifyOutcome outcome;

  @override
  State<_BlockedView> createState() => _BlockedViewState();
}

class _BlockedViewState extends State<_BlockedView> {
  @override
  void initState() {
    super.initState();
    HapticFeedback.heavyImpact();
  }

  Widget _tip(IconData icon, String title, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconTile(icon,
                size: 36, radius: 10,
                color: AppColors.cautionDark,
                background: AppColors.cautionTint),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppText.title.copyWith(fontSize: 14)),
                  const SizedBox(height: 2),
                  Text(text, style: AppText.small),
                ],
              ),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.white,
        body: Column(
          children: [
            Container(
              width: double.infinity,
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFFD92D20), AppColors.dangerDeep],
                ),
                borderRadius: BorderRadius.vertical(bottom: Radius.circular(32)),
              ),
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 32, 24, 32),
                  child: Column(
                    children: [
                      Container(
                        width: 96,
                        height: 96,
                        decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.16),
                            shape: BoxShape.circle),
                        alignment: Alignment.center,
                        child: Container(
                          width: 68,
                          height: 68,
                          decoration: const BoxDecoration(
                              color: Colors.white, shape: BoxShape.circle),
                          child: const Icon(Icons.gpp_bad_outlined,
                              color: Color(0xFFD92D20), size: 36),
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text("Check-in blocked",
                          style: AppText.h1.copyWith(color: Colors.white, fontSize: 26)),
                      const SizedBox(height: 8),
                      Text(
                          "We couldn't confirm a live face. Photos, screens and videos can't be used to check in.",
                          textAlign: TextAlign.center,
                          style: AppText.body.copyWith(color: Colors.white.withOpacity(0.85))),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text("If this is really you, try again:",
                          style: AppText.title.copyWith(fontSize: 15)),
                      const SizedBox(height: 14),
                      _tip(Icons.face_retouching_natural_outlined,
                          "Keep your face fully visible",
                          "Hands, masks and hair away from your face"),
                      _tip(Icons.wb_sunny_outlined, "Face the light",
                          "Avoid bright windows or lamps behind you"),
                      _tip(Icons.crop_free_rounded, "Fill the oval",
                          "Hold the phone at arm's length, eye level"),
                      _tip(Icons.timer_outlined, "Hold still for 3 seconds",
                          "Keep the camera lens clean"),
                      const Spacer(),
                      PrimaryButton("Try again",
                          icon: Icons.refresh_rounded,
                          onPressed: () => Navigator.pop(context, ResultAction.retry)),
                      const SizedBox(height: 10),
                      SecondaryButton("Back to home",
                          onPressed: () => Navigator.pop(context, ResultAction.home)),
                      const SizedBox(height: 12),
                      SizedBox(
                          width: double.infinity,
                          child: DiagnosticsLine(widget.outcome.diagnostics)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UnknownView extends StatelessWidget {
  const _UnknownView({required this.outcome});
  final VerifyOutcome outcome;

  Widget _row(IconData icon, Color color, String text, {bool strong = true}) =>
      Row(children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Text(text,
              style: AppText.small.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: strong ? AppColors.ink : AppColors.body)),
        ),
      ]);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 10),
          child: Column(
            children: [
              const Spacer(flex: 2),
              Stack(
                clipBehavior: Clip.none,
                children: [
                  FacePhoto(outcome.facePng, size: 128, borderWidth: 5),
                  Positioned(
                    right: -4,
                    bottom: 0,
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                          color: AppColors.body,
                          shape: BoxShape.circle,
                          border: Border.all(color: AppColors.canvas, width: 4)),
                      child: const Icon(Icons.question_mark_rounded,
                          color: Colors.white, size: 20),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 28),
              Text("We don't recognise you yet",
                  textAlign: TextAlign.center,
                  style: AppText.h1.copyWith(fontSize: 26)),
              const SizedBox(height: 10),
              Text(
                  "Your face passed the liveness check, but it isn't registered on this device.",
                  textAlign: TextAlign.center,
                  style: AppText.body),
              const SizedBox(height: 24),
              AppCard(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Column(children: [
                  _row(Icons.check_rounded, AppColors.success, "Live person confirmed"),
                  const SizedBox(height: 10),
                  _row(Icons.close_rounded, AppColors.muted,
                      "No matching registered face", strong: false),
                ]),
              ),
              const Spacer(flex: 3),
              PrimaryButton("Register this face",
                  icon: Icons.add_rounded,
                  onPressed: () => Navigator.pop(context, ResultAction.register)),
              const SizedBox(height: 10),
              SecondaryButton("Try again",
                  onPressed: () => Navigator.pop(context, ResultAction.retry)),
              const SizedBox(height: 12),
              DiagnosticsLine(outcome.diagnostics),
            ],
          ),
        ),
      ),
    );
  }
}
