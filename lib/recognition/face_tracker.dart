/// Axis-aligned rectangle in upright-frame pixels.
///
/// Deliberately not `dart:ui Rect`: the tracking and identity logic is pure
/// arithmetic and must stay runnable under `dart test`, away from a device and
/// away from Flutter's native libraries.
class FaceRect {
  const FaceRect(this.left, this.top, this.width, this.height);

  final double left;
  final double top;
  final double width;
  final double height;

  double get right => left + width;
  double get bottom => top + height;

  double get area => width * height;

  FaceRect inflate(double dx, double dy) =>
      FaceRect(left - dx, top - dy, width + 2 * dx, height + 2 * dy);

  @override
  String toString() =>
      'FaceRect(${left.toStringAsFixed(1)}, ${top.toStringAsFixed(1)}, '
      '${width.toStringAsFixed(1)}, ${height.toStringAsFixed(1)})';
}

/// One face as reported by the detector for the current frame.
class FaceDetection {
  const FaceDetection({
    required this.box,
    this.mlKitId,
    this.rollDegrees = 0,
  });

  /// Detector box in upright-frame coordinates.
  final FaceRect box;

  /// The detector's own tracking id, used only as a hint. It is never trusted
  /// across frames on its own: the same id is reused for a different person
  /// when the detector re-acquires, which is exactly how an identity used to
  /// follow a face it did not belong to.
  final int? mlKitId;

  /// Head roll from the detector, if available.
  final double rollDegrees;
}

/// A face followed across frames, with an id owned by this tracker.
class TrackedFace {
  const TrackedFace({
    required this.id,
    required this.box,
    required this.rollDegrees,
    required this.mlKitId,
    required this.hits,
    required this.missed,
    required this.seenThisFrame,
  });

  final int id;
  final FaceRect box;
  final double rollDegrees;
  final int? mlKitId;

  /// Frames in which this face was matched.
  final int hits;

  /// Consecutive frames without a match.
  final int missed;
  final bool seenThisFrame;
}

/// Short-term multi-face tracker.
///
/// Faces are associated by box overlap with a preference for the detector's
/// id, so a face keeps its id while it moves and a *different* face stepping
/// into the same area gets a new id. A track that is not matched for
/// [maxMissed] frames is dropped; its recognition state is dropped with it, so
/// a person who leaves and returns is verified again from scratch.
class FaceTracker {
  FaceTracker({this.iouThreshold = 0.3, this.maxMissed = 10});

  /// Minimum overlap for two boxes to be considered the same face.
  final double iouThreshold;

  /// Frames a track survives without a match.
  final int maxMissed;

  final List<_Track> _tracks = [];
  int _nextId = 1;
  int _frame = 0;

  int get nextId => _nextId;

  List<TrackedFace> update(List<FaceDetection> detections) {
    _frame++;

    // Score every (track, detection) pair, then assign greedily by IoU. A
    // global assignment matters when two faces cross: matching detections
    // one at a time in list order can hand one face's track to the other.
    final List<_Pair> pairs = [];
    for (int t = 0; t < _tracks.length; t++) {
      for (int d = 0; d < detections.length; d++) {
        final double overlap = iou(_tracks[t].box, detections[d].box);
        final bool sameId = _tracks[t].mlKitId != null &&
            detections[d].mlKitId == _tracks[t].mlKitId;
        if (overlap < iouThreshold && !(sameId && overlap > 0.1)) continue;
        pairs.add(_Pair(t, d, overlap, sameId ? 1 : 0));
      }
    }
    pairs.sort((_Pair a, _Pair b) {
      if (a.sameId != b.sameId) return b.sameId - a.sameId;
      return b.iou.compareTo(a.iou);
    });

    final Set<int> usedTracks = {};
    final Set<int> usedDetections = {};
    for (final _Pair pair in pairs) {
      if (usedTracks.contains(pair.track) ||
          usedDetections.contains(pair.detection)) {
        continue;
      }
      usedTracks.add(pair.track);
      usedDetections.add(pair.detection);
      final _Track track = _tracks[pair.track];
      final FaceDetection detection = detections[pair.detection];
      track
        ..box = detection.box
        ..rollDegrees = detection.rollDegrees
        ..mlKitId = detection.mlKitId
        ..missed = 0
        ..hits += 1
        ..lastSeenFrame = _frame;
    }

    for (int t = 0; t < _tracks.length; t++) {
      if (!usedTracks.contains(t)) _tracks[t].missed++;
    }
    _tracks.removeWhere((_Track t) => t.missed > maxMissed);

    // New tracks for detections nobody claimed. A face appearing for the
    // first time always starts with a fresh id and no recognition history.
    for (int d = 0; d < detections.length; d++) {
      if (usedDetections.contains(d)) continue;
      final FaceDetection detection = detections[d];
      _tracks.add(_Track(
        id: _nextId++,
        box: detection.box,
        rollDegrees: detection.rollDegrees,
        mlKitId: detection.mlKitId,
        lastSeenFrame: _frame,
      ));
    }

    return _tracks
        .map((_Track t) => TrackedFace(
              id: t.id,
              box: t.box,
              rollDegrees: t.rollDegrees,
              mlKitId: t.mlKitId,
              hits: t.hits,
              missed: t.missed,
              seenThisFrame: t.lastSeenFrame == _frame,
            ))
        .toList(growable: false);
  }

  /// Drops every track, e.g. when the camera is switched.
  void reset() {
    _tracks.clear();
    _frame = 0;
  }

  /// Intersection over union of two boxes, 0 when they do not overlap.
  static double iou(FaceRect a, FaceRect b) {
    final double left = a.left > b.left ? a.left : b.left;
    final double top = a.top > b.top ? a.top : b.top;
    final double right = a.right < b.right ? a.right : b.right;
    final double bottom = a.bottom < b.bottom ? a.bottom : b.bottom;
    final double w = right - left;
    final double h = bottom - top;
    if (w <= 0 || h <= 0) return 0.0;
    final double intersection = w * h;
    final double union = a.area + b.area - intersection;
    return union <= 0 ? 0.0 : intersection / union;
  }
}

class _Track {
  _Track({
    required this.id,
    required this.box,
    required this.rollDegrees,
    required this.mlKitId,
    required this.lastSeenFrame,
  });

  final int id;
  FaceRect box;
  double rollDegrees;
  int? mlKitId;
  int hits = 1;
  int missed = 0;
  int lastSeenFrame;
}

class _Pair {
  const _Pair(this.track, this.detection, this.iou, this.sameId);

  final int track;
  final int detection;
  final double iou;
  final int sameId;
}
