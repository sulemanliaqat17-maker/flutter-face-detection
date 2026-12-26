/// The state of one verification run, from camera start to a verdict.
///
/// The screen used to have no state at all: it kept the last scored values and
/// repainted whatever the previous frame had produced, so an empty frame looked
/// exactly like the frame before it. These nine states make "no face" a first
/// class outcome rather than a silence.
enum CameraState {
  /// The camera or the stream is being (re)started.
  initializing,

  /// The last processed frame contained no face. Not a spoof, not a person.
  noFace,

  /// A face is on screen and has not been scored yet.
  faceDetected,

  /// A face was scored but the frame was refused by the quality gate.
  faceQualityInsufficient,

  /// A face is being scored frame by frame; no verdict yet.
  antiSpoofChecking,

  /// The newest frame looks like a spoof. A single frame is not a verdict.
  spoofDetected,

  /// The anti-spoof window passed; identity votes are being collected.
  faceRecognitionChecking,

  /// Identity votes are exhausted without a match.
  faceNotRegistered,

  /// The anti-spoof window and the identity votes both passed.
  identityConfirmed,
}

/// Guards the order in which a run may move between [CameraState]s.
///
/// Only the transitions in [allowed] are accepted. Everything else is refused
/// and the machine stays where it is, so a late result or a new code path can
/// never paint an impossible sequence such as NO_FACE -> IDENTITY_CONFIRMED.
///
/// The forward path is the pipeline itself: a face has to be detected, scored
/// by the anti-spoof pair and passed by it before identity is consulted. The
/// downward edges exist because the newest frame can change its mind: a face
/// can blur, the person can walk away, and the next frame has to say so.
class CameraStateMachine {
  CameraStateMachine([CameraState state = CameraState.initializing])
      : _state = state;

  CameraState _state;

  CameraState get state => _state;

  /// Transitions a run may take. A state that is absent here is terminal for
  /// that run and only [reset] leaves it.
  static const Map<CameraState, Set<CameraState>> allowed =
      <CameraState, Set<CameraState>>{
    CameraState.initializing: <CameraState>{
      CameraState.noFace,
      CameraState.faceDetected,
    },
    CameraState.noFace: <CameraState>{CameraState.faceDetected},
    CameraState.faceDetected: <CameraState>{
      CameraState.noFace,
      CameraState.faceQualityInsufficient,
      CameraState.antiSpoofChecking,
    },
    CameraState.faceQualityInsufficient: <CameraState>{
      CameraState.noFace,
      CameraState.faceDetected,
      CameraState.antiSpoofChecking,
    },
    CameraState.antiSpoofChecking: <CameraState>{
      CameraState.noFace,
      CameraState.faceDetected,
      CameraState.faceQualityInsufficient,
      CameraState.spoofDetected,
      CameraState.faceRecognitionChecking,
    },
    CameraState.spoofDetected: <CameraState>{
      CameraState.noFace,
      CameraState.faceDetected,
      CameraState.faceQualityInsufficient,
      // Deliberately not faceRecognitionChecking: the path back to identity
      // work runs through another anti-spoof pass.
      CameraState.antiSpoofChecking,
    },
    CameraState.faceRecognitionChecking: <CameraState>{
      CameraState.noFace,
      CameraState.faceDetected,
      CameraState.faceQualityInsufficient,
      CameraState.spoofDetected,
      CameraState.faceNotRegistered,
      CameraState.identityConfirmed,
    },
    CameraState.faceNotRegistered: <CameraState>{
      CameraState.noFace,
      CameraState.faceDetected,
    },
    CameraState.identityConfirmed: <CameraState>{CameraState.noFace},
  };

  static bool canMoveTo(CameraState from, CameraState to) =>
      allowed[from]?.contains(to) ?? false;

  /// Applies [next] if it is legal. Returns false and keeps the current state
  /// otherwise, so callers can count refused transitions instead of throwing
  /// on a frame race.
  bool moveTo(CameraState next) {
    if (next == _state) return true;
    if (!canMoveTo(_state, next)) return false;
    _state = next;
    return true;
  }

  /// Starts a fresh run (camera switch, stream restart, session end).
  void reset() {
    _state = CameraState.initializing;
  }
}

/// Sequence numbers for camera frames.
///
/// Two things make a result stale: a newer frame started processing, or the
/// run was invalidated (camera switch, stream restart, verdict). A result
/// carries the pair it was started with and is dropped unless both still
/// match, so a slow inference can never write over a frame that has already
/// replaced it.
class FrameGuard {
  int _epoch = 0;
  int _sequence = 0;

  int get epoch => _epoch;
  int get sequence => _sequence;

  /// Starts a new frame and returns its sequence number.
  int beginFrame() => ++_sequence;

  /// Makes every result started before this call stale.
  void invalidate() {
    _epoch++;
  }

  /// Clears the sequence too: a new run starts counting from zero.
  void reset() {
    _epoch++;
    _sequence = 0;
  }

  bool isCurrent(int epoch, int sequence) =>
      epoch == _epoch && sequence == _sequence;
}
