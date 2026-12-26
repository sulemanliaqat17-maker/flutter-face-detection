import 'face_session.dart';

/// Which counters one verification screen keeps.
///
/// Three different things used to share one number: camera frames, model runs
/// and verdicts. They are kept apart here, so an empty frame can be proved to
/// touch none of the inference or decision counters and a blurred frame can be
/// proved not to count as a spoof.
class SessionCounters {
  /// Frames the detector actually looked at.
  int frames = 0;

  /// Frames with at least one face.
  int framesWithFace = 0;

  /// Frames with no face at all. These are not attempts.
  int emptyFrames = 0;

  /// Faces seen, summed over frames.
  int faceObservations = 0;

  /// Anti-spoof model runs whose frame the models called live.
  int liveInferences = 0;

  /// Anti-spoof model runs whose frame the models called a spoof.
  int spoofInferences = 0;

  /// Frames a face was present but the quality gate refused to score.
  int qualitySkips = 0;

  /// Closed anti-spoof windows that ended in an accepted identity.
  int acceptedWindows = 0;

  /// Closed anti-spoof windows that ended in a spoof rejection.
  int spoofWindows = 0;

  /// Closed anti-spoof windows that ended live but without a known identity.
  int unknownWindows = 0;

  /// Transitions the state machine refused. Expected to stay at zero; a
  /// non-zero value in a session log means a code path tried to skip a stage.
  int refusedTransitions = 0;

  int get inferences => liveInferences + spoofInferences;

  int get windows => acceptedWindows + spoofWindows + unknownWindows;

  void frame({required int faces}) {
    frames++;
    if (faces <= 0) {
      emptyFrames++;
      return;
    }
    framesWithFace++;
    faceObservations += faces;
  }

  void inference({required bool live}) {
    if (live) {
      liveInferences++;
    } else {
      spoofInferences++;
    }
  }

  void qualitySkip() {
    qualitySkips++;
  }

  void verdict(FaceVerdictKind kind) {
    switch (kind) {
      case FaceVerdictKind.spoof:
        spoofWindows++;
      case FaceVerdictKind.accepted:
        acceptedWindows++;
      case FaceVerdictKind.unknown:
        unknownWindows++;
    }
  }

  void refusedTransition() {
    refusedTransitions++;
  }

  /// Zeroes everything that describes a face's evaluation, keeping the camera
  /// statistics. A disappearance is a new evaluation, not a new camera run:
  /// the frame counts may keep moving while every prediction count restarts.
  void resetPredictions() {
    liveInferences = 0;
    spoofInferences = 0;
    qualitySkips = 0;
    acceptedWindows = 0;
    spoofWindows = 0;
    unknownWindows = 0;
  }

  void reset() {
    frames = 0;
    framesWithFace = 0;
    emptyFrames = 0;
    faceObservations = 0;
    refusedTransitions = 0;
    resetPredictions();
  }
}
