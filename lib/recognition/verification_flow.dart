import 'camera_state.dart';
import 'face_presence.dart';
import 'face_session.dart';
import 'face_tracker.dart';
import 'identity_decider.dart';
import 'session_counters.dart';

/// How one face looked in one processed frame.
///
/// [verdict] is set exactly when that face's anti-spoof window closed; it is
/// the only thing a caller may act on. [state] is what the screen may say
/// about the frame that was just scored.
class FaceAssessment {
  const FaceAssessment({
    required this.track,
    required this.primary,
    required this.state,
    this.live,
    this.skipped,
    this.identity,
    this.verdict,
    this.antiSpoofFrames = 0,
    this.antiSpoofLiveVotes = 0,
    this.antiSpoofPassed = false,
  });

  final TrackedFace track;

  /// True for the largest face, the one whose verdict ends the attempt.
  final bool primary;

  final CameraState state;

  /// This frame's anti-spoof call; null when the frame was not scored.
  final bool? live;

  /// Quality-gate reason when the frame was refused.
  final String? skipped;

  /// Identity votes as of the last frame that carried an identity pass.
  final IdentityDecision? identity;

  final FaceVerdict? verdict;

  /// Progress of the anti-spoof window this frame belongs to.
  final int antiSpoofFrames;
  final int antiSpoofLiveVotes;

  /// Whether a full anti-spoof window has already passed for this face.
  final bool antiSpoofPassed;
}

/// Turns camera frames into tracked, scored, decided faces.
///
/// This is the part of the verification screen that has to be right: which
/// faces are present, which state each of them is in, when a session starts
/// and when it is thrown away. It holds no Flutter types, so the rules can be
/// driven frame by frame in a plain `dart test` instead of only by pointing a
/// phone at a wall.
///
/// Session lifecycle:
///  * a face seen in this frame owns a session keyed by its tracker id;
///  * a frame with no face ends the evaluation: every session is cleared, the
///    prediction counters restart at zero and [generation] advances, so an
///    inference still in flight from the previous face is dropped when it
///    lands;
///  * the same reset happens when the primary face is gone while another face
///    stays in view, or when the detector gives the primary face a new id,
///    because either one means the person being evaluated was replaced;
///  * a face that misses frames while another face keeps the frame occupied
///    loses only its own session; the remaining face's evidence is untouched;
///  * a track the tracker itself has dropped loses its session with it.
class VerificationFlow {
  VerificationFlow({
    this.thresholds = const IdentityThresholds(),
    this.frames = 10,
    this.maxFaces = 3,
    Duration grace = const Duration(milliseconds: 400),
    this.gapTolerance = 0,
  }) : presence = FacePresence(grace: grace);

  final IdentityThresholds thresholds;
  final int frames;
  final int maxFaces;

  /// Consecutive missed frames a face may have and keep its session.
  ///
  /// Zero by default: a face that is not in this frame is a face whose
  /// evaluation has ended. A detection the tracker only briefly lost must not
  /// hand the next person the previous one's votes or counters.
  final int gapTolerance;

  final FaceTracker tracker = FaceTracker();
  final FacePresence presence;
  final CameraStateMachine screen = CameraStateMachine();
  final SessionCounters counters = SessionCounters();
  final Map<int, FaceSession> sessions = <int, FaceSession>{};

  /// Ids shown in the previous frame, used to notice a face that came back.
  final Set<int> _seenLastFrame = <int>{};
  int? _lastVisibleTrackId;

  /// Bumped every time the liveness evaluation restarts.
  ///
  /// A scored frame carries the generation it began under. If the face
  /// disappears while its model result is still being produced, the reset
  /// moves this number on and the late result is refused instead of being
  /// written into the next person's session.
  int _generation = 0;

  int get generation => _generation;

  /// The session whose counters the screen shows: the face currently judged.
  FaceSession? get primarySession {
    final int? id = _lastVisibleTrackId;
    return id == null ? null : sessions[id];
  }

  /// Live frames of the primary face's current evaluation. Zero when no face
  /// is in view, and zero again for a face that has just started.
  int get liveInferences => primarySession?.liveFrames ?? 0;

  /// Spoof frames of the primary face's current evaluation.
  int get spoofInferences => primarySession?.spoofFrames ?? 0;

  /// Faces seen in the latest frame before [maxFaces] capping.
  ///
  /// The screen uses this to tell "one person" from "a crowd": more than one
  /// face cannot be attributed to a single evaluation, so the caller pauses
  /// scoring instead of picking the largest box.
  int get visibleFaces => _visibleFaces;
  int _visibleFaces = 0;

  /// Feeds one frame of detections. Returns the faces to score, largest first.
  ///
  /// Also advances the camera state: an empty frame becomes [CameraState.noFace]
  /// here, so "no face" cannot be forgotten by a caller that only repaints the
  /// rows it has.
  List<TrackedFace> observe(
    List<FaceDetection> detections,
    DateTime now, {
    bool collectMode = false,
  }) {
    final List<TrackedFace> tracked = tracker.update(detections);

    for (final TrackedFace track in tracked) {
      if (track.seenThisFrame) presence.touch(track.id, now);
    }

    // Wall-clock bound on unseen faces, independent of the frame rate.
    for (final int id in presence.prune(now)) {
      sessions.remove(id)?.reset();
      _seenLastFrame.remove(id);
    }

    // A track the tracker has dropped describes pixels that are gone.
    final Set<int> trackedIds = <int>{for (final TrackedFace t in tracked) t.id};
    for (final int id in sessions.keys.toList(growable: false)) {
      if (!trackedIds.contains(id)) {
        sessions.remove(id)?.reset();
        _seenLastFrame.remove(id);
      }
    }

    // A gap longer than the tolerated one is a new attempt, even if the
    // tracker re-uses the id for the same box.
    for (final TrackedFace track in tracked) {
      if (track.missed > gapTolerance) sessions.remove(track.id)?.reset();
    }

    final List<TrackedFace> visible = tracked
        .where((TrackedFace t) => t.seenThisFrame)
        .toList()
      ..sort((TrackedFace a, TrackedFace b) => b.box.area.compareTo(a.box.area));
    _visibleFaces = visible.length;
    final List<TrackedFace> capped =
        visible.take(collectMode ? 1 : maxFaces).toList(growable: false);

    // The evaluation belongs to the face this frame is judged on. If that face
    // is gone, every vote, counter and pending decision about it is gone too.
    // An empty frame is the obvious case; the subtler one is the primary face
    // leaving while a smaller face stays in view, which starts a new
    // evaluation for the person who is still there.
    final Set<int> cappedIds = <int>{for (final TrackedFace t in capped) t.id};
    final int? previousPrimary = _lastVisibleTrackId;
    if (capped.isEmpty ||
        (previousPrimary != null && !cappedIds.contains(previousPrimary))) {
      resetLiveness();
    } else {
      // A new detector id on the primary face without an empty frame means
      // the detector re-acquired a different person in the same box. On a
      // secondary face only that face's evidence is discarded.
      for (final TrackedFace track in capped) {
        final FaceSession? session = sessions[track.id];
        final int? was = session?.mlKitId;
        final int? now = track.mlKitId;
        if (was == null || now == null || was == now) continue;
        if (track.id == capped.first.id) {
          resetLiveness();
          break;
        }
        session!.reset();
      }
    }

    // Every surviving session remembers the detector id it was built from, so
    // a replacement can be noticed on the next frame.
    for (final TrackedFace track in capped) {
      final FaceSession? session = sessions[track.id];
      if (session != null && track.mlKitId != null) {
        session.mlKitId = track.mlKitId;
      }
    }

    _seenLastFrame
      ..clear()
      ..addAll(cappedIds);
    _lastVisibleTrackId = capped.isEmpty ? null : capped.first.id;

    counters.frame(faces: capped.length);
    if (capped.isEmpty) {
      _moveTo(CameraState.noFace);
    }
    return capped;
  }

  /// Ends the current liveness evaluation and starts a fresh one.
  ///
  /// This is the single place the evaluation is thrown away: the anti-spoof
  /// window, the majority votes, the identity votes, the last identity
  /// decision, the anti-spoof gate and the per-face Live/Spoof counters are
  /// all cleared together, because they are all evidence about one face. The
  /// run's prediction counters are zeroed and [generation] advances, so an
  /// inference that started under the old evaluation is refused when it
  /// lands instead of reopening the numbers it was meant to clear.
  ///
  /// The tracker itself is not reset: it must keep following the same pixels
  /// so a returning face is recognised as the same track. The primary track id
  /// is kept because it names the face the current frame belongs to; the next
  /// [record] opens a fresh session under it. A full [reset] forgets it too.
  void resetLiveness() {
    _generation++;
    for (final FaceSession session in sessions.values) {
      session.reset();
    }
    sessions.clear();
    presence.clear();
    _seenLastFrame.clear();
    counters.resetPredictions();
  }

  int? get primaryTrackId => _lastVisibleTrackId;

  /// Drops the votes of [trackId] without dropping the track. Used when the
  /// framing changed (too near, too far): the new view is different evidence.
  void resetFace(int trackId) {
    sessions[trackId]?.reset();
  }

  /// True when a result started at [generation] still belongs to the current
  /// evaluation. A null generation means the caller is not tracking one.
  bool isCurrentGeneration(int? generation) =>
      generation == null || generation == _generation;

  /// Records a frame that was not scored at all, because the face was framed
  /// too near, too far or too blurred. Nothing is added to any window, and the
  /// face's earlier votes are discarded: the next scored frame starts fresh.
  ///
  /// A result from a generation that has already been reset touches nothing.
  FaceAssessment refuse({
    required TrackedFace track,
    required bool primary,
    required String reason,
    int? generation,
  }) {
    if (!isCurrentGeneration(generation)) {
      return FaceAssessment(
          track: track, primary: primary, state: CameraState.faceDetected);
    }
    final FaceSession session = sessions.putIfAbsent(
      track.id,
      () => FaceSession(frames: frames, thresholds: thresholds),
    )..reset();
    if (track.mlKitId != null) session.mlKitId = track.mlKitId;
    counters.qualitySkip();
    final FaceAssessment assessment = FaceAssessment(
      track: track,
      primary: primary,
      state: CameraState.faceQualityInsufficient,
      skipped: reason,
    );
    if (primary) _moveTo(assessment.state);
    return assessment;
  }

  /// Records one scored frame for one face.
  ///
  /// [skipped] is the quality-gate reason when the frame was refused before
  /// the models ran. [identityOutcome] is null when this frame had no identity
  /// pass, which also means it cannot contribute an identity vote.
  ///
  /// [generation] is the value [generation] had when the frame began. A result
  /// that lands after the evaluation was reset is dropped here: it cannot add
  /// a vote, move a counter, create a session or move the camera state.
  FaceAssessment record({
    required TrackedFace track,
    required bool primary,
    required bool live,
    String? skipped,
    MatchOutcome? identityOutcome,
    bool collectMode = false,
    int? generation,
    double? score,
    double? threshold,
  }) {
    if (!isCurrentGeneration(generation)) {
      return FaceAssessment(
          track: track, primary: primary, state: CameraState.faceDetected);
    }
    final FaceSession session = sessions.putIfAbsent(
      track.id,
      () => FaceSession(frames: frames, thresholds: thresholds),
    );
    if (track.mlKitId != null) session.mlKitId = track.mlKitId;

    if (skipped != null) {
      counters.qualitySkip();
      final FaceAssessment assessment = FaceAssessment(
        track: track,
        primary: primary,
        state: CameraState.faceQualityInsufficient,
        skipped: skipped,
        antiSpoofFrames: session.antiSpoof.length,
        antiSpoofLiveVotes: session.antiSpoof.liveVotes,
        antiSpoofPassed: session.antiSpoofPassed,
      );
      if (primary) _moveTo(assessment.state);
      return assessment;
    }

    counters.inference(live: live);

    final FaceVerdict? verdict = collectMode
        ? null
        : session.add(
            live: live,
            trackId: track.id,
            identityOutcome: identityOutcome,
            score: score,
            threshold: threshold,
          );
    final CameraState state = collectMode
        ? CameraState.faceDetected
        : _stateFor(session, live);
    final FaceAssessment assessment = FaceAssessment(
      track: track,
      primary: primary,
      state: state,
      live: live,
      identity: session.lastIdentity,
      verdict: verdict,
      antiSpoofFrames: session.antiSpoof.length,
      antiSpoofLiveVotes: session.antiSpoof.liveVotes,
      antiSpoofPassed: session.antiSpoofPassed,
    );

    if (primary) {
      _moveTo(state);
      if (verdict != null) counters.verdict(verdict.kind);
    }
    return assessment;
  }

  /// The state implied by one scored frame. A name is only reported as live
  /// after a full anti-spoof window has passed, so the displayed sequence is
  /// always NO_FACE -> FACE_DETECTED -> ANTI_SPOOF_CHECKING ->
  /// FACE_RECOGNITION_CHECKING -> IDENTITY_CONFIRMED.
  CameraState _stateFor(FaceSession session, bool live) {
    if (!live) return CameraState.spoofDetected;
    if (!session.antiSpoofPassed) return CameraState.antiSpoofChecking;
    final IdentityDecision? decided = session.lastIdentity;
    if (decided == null) return CameraState.antiSpoofChecking;
    switch (decided.status) {
      case IdentityStatus.confirmed:
        return CameraState.identityConfirmed;
      case IdentityStatus.unknown:
        return CameraState.faceNotRegistered;
      case IdentityStatus.pending:
        return CameraState.faceRecognitionChecking;
    }
  }

  /// How far along the pipeline a state sits. A forward move walks through the
  /// stages it skipped; a state already at or past the target's stage is never
  /// walked through them again, which would be a refused transition on every
  /// frame after a verdict.
  static int _stage(CameraState state) => switch (state) {
        CameraState.initializing => 0,
        CameraState.noFace => 1,
        CameraState.faceDetected || CameraState.faceQualityInsufficient => 2,
        CameraState.antiSpoofChecking || CameraState.spoofDetected => 3,
        CameraState.faceRecognitionChecking ||
        CameraState.faceNotRegistered ||
        CameraState.identityConfirmed =>
          4,
      };

  /// Moves the screen to [target], inserting the states the pipeline really
  /// passes through so the canonical order holds even when the verdict is
  /// reached in a single frame.
  void _moveTo(CameraState target) {
    final int want = _stage(target);
    if (_stage(screen.state) < 2 && want > _stage(screen.state)) {
      _step(CameraState.faceDetected);
    }
    if (_stage(screen.state) < 3 && want >= 3) {
      _step(CameraState.antiSpoofChecking);
    }
    if (_stage(screen.state) < 4 && want >= 4) {
      _step(CameraState.faceRecognitionChecking);
    }
    _step(target);
  }

  void _step(CameraState target) {
    if (screen.state == target) return;
    if (!screen.moveTo(target)) counters.refusedTransition();
  }

  /// Starts a new run: camera switch, stream restart or the end of an attempt.
  /// Every id, vote and count belonged to the old run.
  void reset() {
    resetLiveness();
    _lastVisibleTrackId = null;
    tracker.reset();
    screen.reset();
    counters.reset();
  }
}
