import 'package:camera/camera.dart';
import 'package:face_detection_app/FaceEmbedding.dart';
import 'package:face_detection_app/RegisterFaceScreen.dart';
import 'package:face_detection_app/a.dart';
import 'package:face_detection_app/providers/api_face_detector_notifier.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_state.dart';
import 'register_screens.dart';
import 'verify_result_screen.dart';

/// The two user journeys, shared by Home, Settings and the result screens.
///
/// Model lifetime is owned here: loaded once at the start of a journey, kept
/// while the person retries, released when they return home.
bool _flowBusy = false;

Future<List<CameraDescription>> _camerasAndModels() async {
  final List<CameraDescription> cameras = await availableCameras();
  if (cameras.isEmpty) throw "No camera found on this device";
  await FaceEmbedding1.instance.loadModel();
  if (!FaceEmbedding1.instance.isReady) throw "Face models failed to load";
  return cameras;
}

Future<void> _showError(BuildContext context, Object e) => showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text("Can't start the camera"),
        content: Text("$e"),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text("OK"))
        ],
      ),
    );

/// Check-in: camera -> result screen, repeating on "Try again".
Future<void> startCheckIn(BuildContext context, WidgetRef ref) async {
  if (_flowBusy) return;
  _flowBusy = true;
  String? registerAfter;
  try {
    final cameras = await _camerasAndModels();
    while (context.mounted) {
      ref.invalidate(fakeCountProvider);
      ref.invalidate(realCountProvider);
      final VerifyOutcome? outcome = await Navigator.of(context).push(
        PageRouteBuilder<VerifyOutcome>(
          pageBuilder: (_, __, ___) =>
              CameraScreen7a(cameras: cameras, name: ""),
          transitionsBuilder: (_, a, __, child) =>
              FadeTransition(opacity: a, child: child),
        ),
      );
      if (outcome == null || !context.mounted) break;

      final s = ref.read(sessionStatsProvider);
      ref.read(sessionStatsProvider.notifier).state = SessionStats(
        checkIns: s.checkIns + (outcome.kind == VerifyResultKind.verified ? 1 : 0),
        blocked: s.blocked + (outcome.kind == VerifyResultKind.spoof ? 1 : 0),
      );

      final ResultAction? action = await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => VerifyResultScreen(outcome: outcome)),
      );
      if (action == ResultAction.retry) continue;
      if (action == ResultAction.register) registerAfter = "";
      break;
    }
  } catch (e) {
    if (context.mounted) await _showError(context, e);
  } finally {
    await FaceEmbedding1.instance.dispose();
    _flowBusy = false;
  }
  if (registerAfter != null && context.mounted) {
    await startRegistration(context, ref);
  }
}

/// Registration: name -> 5-pose capture -> success / already registered.
Future<void> startRegistration(BuildContext context, WidgetRef ref) async {
  if (_flowBusy) return;
  final String? name = await Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => const RegisterNameScreen()));
  if (name == null || !context.mounted) return;

  _flowBusy = true;
  bool checkInAfter = false;
  try {
    await _camerasAndModels();
    if (!context.mounted) return;
    final RegisterOutcome? outcome = await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => RegisterFaceScreen(name: name)),
    );
    if (outcome == null || !context.mounted) return;
    final bool sheet = outcome.kind == RegisterResultKind.duplicate;
    final ResultAction? action = await Navigator.of(context).push(
      PageRouteBuilder<ResultAction>(
        opaque: !sheet,
        barrierColor: Colors.transparent,
        pageBuilder: (_, __, ___) => RegisterResultScreen(outcome: outcome),
        transitionsBuilder: (_, a, __, child) => sheet
            ? SlideTransition(
                position: Tween(begin: const Offset(0, 1), end: Offset.zero)
                    .animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
                child: child)
            : FadeTransition(opacity: a, child: child),
      ),
    );
    if (action == ResultAction.retry) checkInAfter = true;
    if (action == ResultAction.register) {
      _flowBusy = false;
      await FaceEmbedding1.instance.dispose();
      if (context.mounted) await startRegistration(context, ref);
      return;
    }
  } catch (e) {
    if (context.mounted) await _showError(context, e);
  } finally {
    await FaceEmbedding1.instance.dispose();
    _flowBusy = false;
  }
  if (checkInAfter && context.mounted) await startCheckIn(context, ref);
}
