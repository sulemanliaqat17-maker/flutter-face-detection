import '../utils/decision_window.dart';

import 'identity_decider.dart';

enum FaceVerdictKind { spoof, accepted, unknown }

/// What one tracked face's attempt ended as.
class FaceVerdict {
  const FaceVerdict({
    required this.kind,
    required this.liveVotes,
    this.identity,
  });

  final FaceVerdictKind kind;

  /// Live frames out of the anti-spoof window when it closed.
  final int liveVotes;

  /// The confirmed identity, present only for [FaceVerdictKind.accepted].
  final IdentityDecision? identity;
}

/// One tracked face's evidence for one attempt.
///
/// The anti-spoof window and the identity votes are recorded side by side on
/// the same frames, but only the anti-spoof window decides *whether* there is
/// a verdict. A spoof verdict is returned without consulting the identity
/// votes at all, so no confirmed name from earlier frames can turn a spoofed
/// window into an acceptance.
///
/// A session belongs to one tracking id and is thrown away with it; it is not
/// a place to remember people between attempts.
class FaceSession {
  FaceSession({
    this.frames = 10,
    IdentityThresholds thresholds = const IdentityThresholds(),
  })  : antiSpoof = DecisionWindow(frames: frames),
        identity = IdentityVoteSession(thresholds: thresholds);

  final int frames;
  final DecisionWindow antiSpoof;
  final IdentityVoteSession identity;

  /// Scored frames this face has produced, by model call.
  ///
  /// These are the counters the screen shows. They live on the session rather
  /// than on the run, so a face that leaves takes its numbers with it and the
  /// next face starts at zero. They are kept separately from the majority
  /// window because the window discards its votes every ten frames while the
  /// counter describes the whole evaluation.
  int liveFrames = 0;
  int spoofFrames = 0;

  /// The detector's id for the face this session was last seen as.
  ///
  /// The tracker keeps its own id while it follows a box, so the detector id
  /// is the only evidence that the person inside that box was replaced. A
  /// change makes the flow start this face's evaluation again.
  int? mlKitId;

  /// Identity decision as of the last frame that carried an identity pass.
  IdentityDecision? lastIdentity;

  /// True once a full anti-spoof window has closed live on a live frame.
  ///
  /// This is the gate the camera state machine uses before it will call a face
  /// "being recognised": no name is shown as live before the models have
  /// passed the face for a whole window. It is reset with the session, so a
  /// face that had to be re-verified starts behind the same gate.
  bool antiSpoofPassed = false;

  void reset() {
    antiSpoof.reset();
    identity.reset();
    lastIdentity = null;
    antiSpoofPassed = false;
    liveFrames = 0;
    spoofFrames = 0;
    mlKitId = null;
  }

  /// Records one scored frame. [identityOutcome] is null when this frame had
  /// no identity pass (spoofed frame, empty gallery, sample mode), which also
  /// means it cannot contribute an identity vote.
  ///
  /// Returns a verdict exactly when the anti-spoof window closes. Null means
  /// "keep scoring this face": either the window is still open, or it closed
  /// live but the identity has not gathered enough votes yet.
  FaceVerdict? add({
    required bool live,
    required int trackId,
    MatchOutcome? identityOutcome,
    double? score,
    double? threshold,
  }) {
    if (live) {
      liveFrames++;
    } else {
      spoofFrames++;
    }

    if (identityOutcome != null) {
      lastIdentity =
          identity.add(identityOutcome, frameCount: identity.frames + 1);
    }

    final ({bool real, int liveVotes, int frames})? anti =
        antiSpoof.add(live, trackId: trackId, score: score, threshold: threshold);
    if (anti == null) return null;

    // A spoofed window is a rejection regardless of who the identity votes
    // pointed at.
    if (!anti.real) {
      return FaceVerdict(kind: FaceVerdictKind.spoof, liveVotes: anti.liveVotes);
    }

    // The frame that closes the window has to be live itself. Accepting on a
    // frame the models just called a spoof would let older evidence speak for
    // a frame that contradicts it.
    if (!live) return null;

    antiSpoofPassed = true;

    final IdentityDecision? decided = lastIdentity;
    if (decided != null && decided.status == IdentityStatus.confirmed) {
      return FaceVerdict(
        kind: FaceVerdictKind.accepted,
        liveVotes: anti.liveVotes,
        identity: decided,
      );
    }
    if (decided == null || decided.status == IdentityStatus.unknown) {
      return FaceVerdict(
          kind: FaceVerdictKind.unknown, liveVotes: anti.liveVotes);
    }
    return null;
  }
}
