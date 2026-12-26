import 'dart:math' as math;

import 'embedding_codec.dart';

/// The five poses the registration screen asks for, in capture order.
///
/// The straight sample is captured first and is the anchor every later pose is
/// compared against: it is the pose that was checked against the database for a
/// duplicate, and the one a face turned back towards the camera should always
/// resemble.
enum EnrolPose {
  straight,
  left,
  right,
  up,
  down,
}

extension EnrolPoseText on EnrolPose {
  String get label => switch (this) {
        EnrolPose.straight => 'Straight',
        EnrolPose.left => 'Left',
        EnrolPose.right => 'Right',
        EnrolPose.up => 'Up',
        EnrolPose.down => 'Down',
      };

  /// What to tell the user when this pose is requested.
  String get instruction => switch (this) {
        EnrolPose.straight => 'Look straight at the camera',
        EnrolPose.left => 'Turn your head to your left',
        EnrolPose.right => 'Turn your head to your right',
        EnrolPose.up => 'Lift your chin and look up slightly',
        EnrolPose.down => 'Lower your chin and look down slightly',
      };
}

/// Head rotation in the upright camera image, in degrees.
///
/// Signs follow the detector: yaw is positive with the nose towards the right
/// side of the image (the subject's own left, because the raw front-camera
/// frame is not mirrored), pitch is positive when the face is turned upward,
/// roll is positive counter-clockwise. [PoseBands.alignYaw] re-derives the yaw
/// sign from landmarks, so a detector that reports the opposite convention
/// cannot make the guidance point the wrong way.
class HeadAngles {
  const HeadAngles({required this.yaw, required this.pitch, required this.roll});

  final double yaw;
  final double pitch;
  final double roll;

  @override
  String toString() =>
      'yaw ${yaw.toStringAsFixed(1)}, pitch ${pitch.toStringAsFixed(1)}, '
      'roll ${roll.toStringAsFixed(1)}';
}

/// Which way the head is turned, measured from the face's own landmarks.
enum HeadSide { left, right, center }

typedef LandmarkPoint = ({double x, double y});

/// Side of the head from the nose position relative to the eye pair.
///
/// In an unmirrored upright frame the subject's left eye is the one at larger
/// x, so a nose displaced towards larger x means the head is turned towards the
/// subject's own left. That is the "Left" reference image: the user matches the
/// mirrored preview, which mirrors the raw frame back.
///
/// The threshold is a fraction of the eye distance, so it does not depend on
/// how close the face is to the camera.
HeadSide sideFromLandmarks({
  required LandmarkPoint leftEye,
  required LandmarkPoint rightEye,
  required LandmarkPoint nose,
  double minOffset = 0.08,
}) {
  final double dx = leftEye.x - rightEye.x;
  final double dy = leftEye.y - rightEye.y;
  final double eyeDistance = math.sqrt(dx * dx + dy * dy);
  if (eyeDistance < 1.0) return HeadSide.center;
  final double offset = (nose.x - (leftEye.x + rightEye.x) / 2) / eyeDistance;
  if (offset > minOffset) return HeadSide.left;
  if (offset < -minOffset) return HeadSide.right;
  return HeadSide.center;
}

/// Angle bands that decide whether the head is in the requested pose.
///
/// The bands are not contiguous on purpose: between straight and a side pose
/// there is a gap, so a sample cannot be stored as "left" at 11 degrees after
/// "straight" was stored at 10. A pose has to be a real pose change, and the
/// capture window has to hold it.
///
/// Starting values, not universal constants: the detector reports whole-head
/// Euler angles, and the phone is usually held slightly above or below eye
/// level. The straight bands are the widest the range can be while still
/// leaving the guided poses measurable; the outer limits are where the face
/// starts turning away from a usable embedding. They are verified against the
/// on-device log rather than assumed.
///
/// [sideMax] was 35 until b264. That was chosen for a frontal corpus, and the
/// first phone measurement of a natural "turn your head to your left" read
/// 43.1 degrees: inside a comfortable turn, outside the band, so every side
/// frame classified as nothing and the challenge never advanced. The side band
/// now ends at 50, the nearest 5 degree step above the measured turn. It is
/// still a hard limit, not an open one: past 50 the face is closer to profile
/// than to a view the frontal-trained embedding can match, so the user is asked
/// to come back. The vertical bands are unchanged - pitch poses already work
/// on the device.
class PoseBands {
  const PoseBands({
    this.straightYaw = 10,
    this.straightPitch = 15,
    this.sideMin = 15,
    this.sideMax = 50,
    this.sidePitch = 15,
    this.verticalMin = 18,
    this.verticalMax = 35,
    this.verticalYaw = 12,
    this.maxRoll = 12,
  });

  final double straightYaw;
  final double straightPitch;
  final double sideMin;
  final double sideMax;
  final double sidePitch;
  final double verticalMin;
  final double verticalMax;
  final double verticalYaw;
  final double maxRoll;

  /// The pose this reading belongs to, or null when the head is between bands
  /// or past the outer limit.
  EnrolPose? classify(HeadAngles a) {
    if (a.roll.abs() > maxRoll) return null;
    final double yaw = a.yaw.abs();
    final double pitch = a.pitch.abs();
    if (yaw <= straightYaw && pitch <= straightPitch) return EnrolPose.straight;
    if (pitch <= sidePitch && yaw >= sideMin && yaw <= sideMax) {
      return a.yaw > 0 ? EnrolPose.left : EnrolPose.right;
    }
    if (yaw <= verticalYaw && pitch >= verticalMin && pitch <= verticalMax) {
      return a.pitch > 0 ? EnrolPose.up : EnrolPose.down;
    }
    return null;
  }

  /// The yaw magnitude from the detector with the side taken from landmarks.
  ///
  /// The detector documentation only guarantees Euler Y in accurate mode and
  /// describes the sign loosely, so the side is re-derived from the eye/nose
  /// geometry whenever the landmarks are available and the head is turned far
  /// enough for the sign to matter. Magnitude stays the detector's number.
  double alignYaw(double yaw, HeadSide side) {
    if (side == HeadSide.center || yaw.abs() < straightYaw) return yaw;
    return side == HeadSide.left ? yaw.abs() : -yaw.abs();
  }

  /// What the user should do to reach [target] from [a].
  ///
  /// Always names the movement, never a generic "try again": the screenshot
  /// that prompted this work showed "Straight" as the requested pose while the
  /// person was 30 degrees down, and the old text never said to look up.
  String guidance(EnrolPose target, HeadAngles a) {
    if (a.roll.abs() > maxRoll) {
      return 'Keep your head upright - do not tilt it';
    }
    switch (target) {
      case EnrolPose.straight:
        if (a.pitch < -straightPitch) {
          return 'Look up a little - raise the phone to eye level';
        }
        if (a.pitch > straightPitch) {
          return 'Look down a little - lower the phone to eye level';
        }
        if (a.yaw > straightYaw) return 'Turn your head slightly to your right';
        if (a.yaw < -straightYaw) return 'Turn your head slightly to your left';
        return 'Look straight at the camera';
      case EnrolPose.left:
        if (a.yaw < 0) return 'Turn the other way - to your left';
        if (a.yaw > sideMax) return 'That is too far - come back a little';
        if (a.yaw < sideMin) return 'Turn your head a little more to your left';
        if (a.pitch.abs() > sidePitch) return 'Keep your head level while you turn';
        return 'Hold still';
      case EnrolPose.right:
        if (a.yaw > 0) return 'Turn the other way - to your right';
        if (a.yaw < -sideMax) return 'That is too far - come back a little';
        if (a.yaw > -sideMin) return 'Turn your head a little more to your right';
        if (a.pitch.abs() > sidePitch) return 'Keep your head level while you turn';
        return 'Hold still';
      case EnrolPose.up:
        if (a.pitch < 0) return 'Lift your chin and look up';
        if (a.pitch > verticalMax) return 'That is too far - come back a little';
        if (a.pitch < verticalMin) return 'Lift your chin a little more';
        if (a.yaw.abs() > verticalYaw) return 'Keep facing the camera while you look up';
        return 'Hold still';
      case EnrolPose.down:
        if (a.pitch > 0) return 'Lower your chin and look down';
        if (a.pitch < -verticalMax) return 'That is too far - come back a little';
        if (a.pitch > -verticalMin) return 'Lower your chin a little more';
        if (a.yaw.abs() > verticalYaw) return 'Keep facing the camera while you look down';
        return 'Hold still';
    }
  }
}

/// Where the face sits in the upright frame, for size and drift checks.
class FaceGeometry {
  const FaceGeometry({
    required this.angles,
    required this.centerX,
    required this.centerY,
    required this.span,
    this.trackingId,
  });

  final HeadAngles angles;

  /// Box centre as a fraction of the upright frame, 0..1.
  final double centerX;
  final double centerY;

  /// `max(width fraction, height fraction)` of the detector box.
  final double span;

  /// Detector tracking id, when tracking is enabled.
  final int? trackingId;
}

/// Consecutive frames of one pose that do not move.
///
/// A single qualifying frame is not evidence: the head can pass through a pose
/// on its way somewhere else, and a frame taken during that pass is blurred and
/// off-angle. The window re-anchors on any pose change, tracking-id change or
/// drift, so the four frames it finally reports are four frames the person
/// actually held.
class StabilityWindow {
  StabilityWindow({
    this.requiredFrames = 4,
    this.maxAngleDrift = 6,
    this.maxCenterDrift = 0.03,
    this.maxSpanDrift = 0.12,
  });

  final int requiredFrames;
  final double maxAngleDrift;
  final double maxCenterDrift;
  final double maxSpanDrift;

  int _count = 0;
  EnrolPose? _pose;
  int? _trackingId;
  double _minYaw = 0, _maxYaw = 0;
  double _minPitch = 0, _maxPitch = 0;
  double _minCenterX = 0, _maxCenterX = 0;
  double _minCenterY = 0, _maxCenterY = 0;
  double _minSpan = 0, _maxSpan = 0;

  int get count => _count;
  bool get ready => _count >= requiredFrames;
  double get progress => (_count / requiredFrames).clamp(0.0, 1.0);

  /// Adds one frame and reports whether the window is now complete.
  ///
  /// Returns false (and keeps the window) while it is still filling.
  bool add(EnrolPose pose, FaceGeometry face) {
    final bool restart = _count == 0 ||
        pose != _pose ||
        (_trackingId != null &&
            face.trackingId != null &&
            face.trackingId != _trackingId);
    if (restart) {
      _begin(pose, face);
      return false;
    }

    final double minYaw = math.min(_minYaw, face.angles.yaw);
    final double maxYaw = math.max(_maxYaw, face.angles.yaw);
    final double minPitch = math.min(_minPitch, face.angles.pitch);
    final double maxPitch = math.max(_maxPitch, face.angles.pitch);
    final double minCenterX = math.min(_minCenterX, face.centerX);
    final double maxCenterX = math.max(_maxCenterX, face.centerX);
    final double minCenterY = math.min(_minCenterY, face.centerY);
    final double maxCenterY = math.max(_maxCenterY, face.centerY);
    final double minSpan = math.min(_minSpan, face.span);
    final double maxSpan = math.max(_maxSpan, face.span);

    final bool drifted = maxYaw - minYaw > maxAngleDrift ||
        maxPitch - minPitch > maxAngleDrift ||
        maxCenterX - minCenterX > maxCenterDrift ||
        maxCenterY - minCenterY > maxCenterDrift ||
        maxSpan - minSpan > maxSpanDrift;
    if (drifted) {
      _begin(pose, face);
      return false;
    }

    _count++;
    _minYaw = minYaw;
    _maxYaw = maxYaw;
    _minPitch = minPitch;
    _maxPitch = maxPitch;
    _minCenterX = minCenterX;
    _maxCenterX = maxCenterX;
    _minCenterY = minCenterY;
    _maxCenterY = maxCenterY;
    _minSpan = minSpan;
    _maxSpan = maxSpan;
    return _count >= requiredFrames;
  }

  void reset() {
    _count = 0;
    _pose = null;
    _trackingId = null;
  }

  void _begin(EnrolPose pose, FaceGeometry face) {
    _count = 1;
    _pose = pose;
    _trackingId = face.trackingId;
    _minYaw = _maxYaw = face.angles.yaw;
    _minPitch = _maxPitch = face.angles.pitch;
    _minCenterX = _maxCenterX = face.centerX;
    _minCenterY = _maxCenterY = face.centerY;
    _minSpan = _maxSpan = face.span;
  }
}

/// Enrolment consistency thresholds, measured by
/// `training/enrolment_calibration.py` on `face_net_512.tflite`.
///
/// Simulated on the 17 CASIA subjects (680 five-frame sets drawn across each
/// subject's recordings, and 680 sets with one frame replaced by another
/// subject):
///
/// * within-subject pairs across recordings: median 0.881, p1 0.625, min 0.391
///   - even a same-person corpus with no pose change has pairs near the old
///   all-pairs floor;
/// * between-subject pairs: median 0.431, p99 0.680, max 0.736;
/// * at [link] the old all-pairs rule refuses 12/680 genuine sets and the
///   nearest-link rule refuses 12/680, but at 0.65 all-pairs refuses 35/680
///   against 13/680 for the link rule: requiring every pair punishes a set for
///   its two most different samples, which is exactly what distinct poses are;
/// * adding [support] on the same data refuses the same 12/680 genuine sets and
///   flags 613/680 intruder sets, against 579/680 for link + front alone: a
///   pose has to resemble two accepted samples, not one lucky axis, and it
///   costs no genuine set at all.
///
/// The link rule is used because a pose is compared to the sample it is closest
/// to, never to its opposite. The measured false-retake rate at 0.60 is 1.8 %
/// on a corpus with no pose variation at all, all of it one subject whose
/// recordings change drastically; the 0.65 band triggers one confirmation
/// retake instead of a refusal.
class EnrolThresholds {
  const EnrolThresholds({
    // v2.17.2: ArcFace scale (face_net_512 values mapped through the ROSE
    // genuine/impostor distributions: 0.60 -> 0.40, 0.65 -> 0.46, 0.50 ->
    // 0.28, 0.55 -> 0.34).
    this.link = 0.40,
    this.support = 0.40,
    this.confirm = 0.46,
    this.front = 0.28,
    this.centroid = 0.34,
  });

  /// Hard floor: the new sample's best similarity to any accepted sample.
  final double link;

  /// Second-best similarity, checked once two accepted samples exist. A
  /// stranger can clear one sample that happens to sit on their strongest axis;
  /// a genuine pose change clears several, and the corpus shows no genuine set
  /// below 0.687 on this score.
  final double support;

  /// Samples between [link] and [confirm] get one confirmation capture.
  final double confirm;

  /// Hard floor against the straight sample. Guards against a lookalike that
  /// matches one side sample and nothing else; measured to cost no additional
  /// genuine set in the simulation.
  final double front;

  /// Floor against the mean of the set, checked over all five poses.
  final double centroid;
}

enum SampleOutcome {
  /// Stored as this pose's sample.
  accepted,

  /// Close enough to retake rather than decide: the screen asks for the pose
  /// once more and only then stores it.
  confirm,

  /// Does not resemble the accepted samples; the pose is not stored.
  retake,
}

class SampleDecision {
  const SampleDecision({
    required this.outcome,
    required this.link,
    required this.support,
    required this.front,
    required this.centroid,
  });

  final SampleOutcome outcome;
  final double link;
  final double support;
  final double front;
  final double centroid;

  bool get accepted => outcome == SampleOutcome.accepted;

  @override
  String toString() => '${outcome.name} link ${link.toStringAsFixed(3)} '
      'support ${support.toStringAsFixed(3)} '
      'front ${front.toStringAsFixed(3)} centroid ${centroid.toStringAsFixed(3)}';
}

/// One pose's row in the final report.
class PoseReport {
  const PoseReport({
    required this.pose,
    required this.link,
    required this.support,
    required this.front,
    required this.centroid,
  });

  final EnrolPose pose;
  final double link;
  final double support;
  final double front;
  final double centroid;
}

class EnrolmentReport {
  const EnrolmentReport({
    required this.ok,
    required this.weakestPose,
    required this.poses,
  });

  final bool ok;

  /// Pose to retake when [ok] is false, or null when nothing is wrong.
  final EnrolPose? weakestPose;
  final List<PoseReport> poses;

  PoseReport? report(EnrolPose pose) {
    for (final PoseReport row in poses) {
      if (row.pose == pose) return row;
    }
    return null;
  }

  String describe() => poses
      .map((PoseReport r) =>
          '${r.pose.name} link ${r.link.toStringAsFixed(2)} '
          'support ${r.support.toStringAsFixed(2)} '
          'front ${r.front.toStringAsFixed(2)} '
          'centroid ${r.centroid.toStringAsFixed(2)}')
      .join(' | ');
}

/// Whether a gallery match explains [galleryScore] better than the enrolment's
/// own best link by [margin].
///
/// A pose that resembles a *different* already-registered identity by more than
/// the verification margin (0.08) over the person being enrolled is evidence
/// that someone else stepped into the frame, not a genuine new angle of the
/// same face. The margin is the same one verification uses between the best
/// identity and the runner-up, so a single coincidental resemblance is not
/// enough to accuse the user of swapping.
bool galleryOverridesEnrolment({
  required bool galleryAccepted,
  required double galleryScore,
  required double enrolScore,
  required double margin,
}) =>
    galleryAccepted && galleryScore > enrolScore + margin;

/// The temporary gallery built during one enrolment.
///
/// One sample per pose, never two: retaking a pose replaces its sample only
/// after the new one passes, so a cancelled or restarted enrolment cannot leave
/// a half-written gallery behind and a failed capture cannot damage the poses
/// already accepted.
class EnrolmentSet {
  EnrolmentSet({this.thresholds = const EnrolThresholds()});

  final EnrolThresholds thresholds;
  final Map<EnrolPose, List<double>> _samples =
      <EnrolPose, List<double>>{};

  int get length => _samples.length;
  bool get isEmpty => _samples.isEmpty;
  bool get isComplete => _samples.length == EnrolPose.values.length;

  bool contains(EnrolPose pose) => _samples.containsKey(pose);

  List<double>? sample(EnrolPose pose) => _samples[pose];

  /// Similarity of [embedding] to every accepted sample, for the per-capture
  /// log line.
  Map<EnrolPose, double> similarityTo(List<double> embedding) =>
      <EnrolPose, double>{
        for (final MapEntry<EnrolPose, List<double>> entry in _samples.entries)
          entry.key: EmbeddingCodec.cosine(embedding, entry.value),
      };

  /// First pose still missing, in capture order, or null when all five exist.
  EnrolPose? get nextPose {
    for (final EnrolPose pose in EnrolPose.values) {
      if (!_samples.containsKey(pose)) return pose;
    }
    return null;
  }

  /// Samples in pose order, which is the order written to the database row.
  List<List<double>> get inOrder => <List<double>>[
        for (final EnrolPose pose in EnrolPose.values)
          if (_samples[pose] != null) _samples[pose]!,
      ];

  /// Compares [embedding] with the accepted samples and stores it when it
  /// belongs to the same person.
  ///
  /// [acceptAmbiguous] is set only when the screen already asked for this pose
  /// once more and the second capture landed in the same ambiguous band, so a
  /// decision is never taken on a single borderline frame.
  SampleDecision add(
    EnrolPose pose,
    List<double> embedding, {
    bool acceptAmbiguous = false,
  }) {
    final List<List<double>> others = <List<double>>[
      for (final MapEntry<EnrolPose, List<double>> entry in _samples.entries)
        if (entry.key != pose) entry.value,
    ];
    final List<double>? front = _samples[EnrolPose.straight];

    final List<double> links = <double>[
      for (final List<double> other in others)
        EmbeddingCodec.cosine(embedding, other),
    ]..sort((double a, double b) => b.compareTo(a));
    final double link = links.isEmpty ? 1.0 : links.first;
    // Second-best only exists from the third pose on; until then the sample is
    // judged on the one accepted neighbour it has.
    final double support = links.length < 2 ? link : links[1];
    final double frontScore = links.isEmpty
        ? 1.0
        : pose == EnrolPose.straight || front == null
            ? link
            : EmbeddingCodec.cosine(embedding, front);

    final List<List<double>> all = <List<double>>[...others, embedding];
    final double centroidScore =
        EmbeddingCodec.cosine(embedding, EmbeddingCodec.centroid(all));

    if (links.isNotEmpty &&
        (link < thresholds.link ||
            support < thresholds.support ||
            frontScore < thresholds.front)) {
      return SampleDecision(
        outcome: SampleOutcome.retake,
        link: link,
        support: support,
        front: frontScore,
        centroid: centroidScore,
      );
    }

    final bool ambiguous = links.isNotEmpty &&
        (link < thresholds.confirm ||
            frontScore < thresholds.front + 0.05);
    if (ambiguous && !acceptAmbiguous) {
      return SampleDecision(
        outcome: SampleOutcome.confirm,
        link: link,
        support: support,
        front: frontScore,
        centroid: centroidScore,
      );
    }

    _samples[pose] = embedding;
    return SampleDecision(
      outcome: SampleOutcome.accepted,
      link: link,
      support: support,
      front: frontScore,
      centroid: centroidScore,
    );
  }

  /// Removes one pose so only that pose has to be captured again.
  void drop(EnrolPose pose) => _samples.remove(pose);

  void clear() => _samples.clear();

  /// Final rule over the complete set.
  ///
  /// Each pose's link is its best similarity to any other pose in the set, the
  /// front score is its similarity to the straight sample, and the centroid
  /// score is its similarity to the set's mean. The set passes when all three
  /// hold for every pose; the pose with the smallest margin is named so only it
  /// is retaken.
  EnrolmentReport check() {
    final EnrolPose? missing = nextPose;
    if (missing != null) {
      return EnrolmentReport(ok: false, weakestPose: missing, poses: const []);
    }
    final List<double> centroid = EmbeddingCodec.centroid(inOrder);
    final List<PoseReport> rows = <PoseReport>[];
    EnrolPose weakest = EnrolPose.straight;
    double weakestMargin = double.infinity;
    bool ok = true;
    for (final EnrolPose pose in EnrolPose.values) {
      final List<double> sample = _samples[pose]!;
      final List<double> links = <double>[
        for (final EnrolPose other in EnrolPose.values)
          if (other != pose)
            EmbeddingCodec.cosine(sample, _samples[other]!),
      ]..sort((double a, double b) => b.compareTo(a));
      final double link = links.first;
      final double support = links[1];
      final double front = pose == EnrolPose.straight
          ? 1.0
          : EmbeddingCodec.cosine(sample, _samples[EnrolPose.straight]!);
      final double score = EmbeddingCodec.cosine(sample, centroid);
      rows.add(PoseReport(
        pose: pose,
        link: link,
        support: support,
        front: front,
        centroid: score,
      ));
      final double margin = <double>[
        link - thresholds.link,
        support - thresholds.support,
        front - thresholds.front,
        score - thresholds.centroid,
      ].reduce(math.min);
      if (margin < weakestMargin) {
        weakestMargin = margin;
        weakest = pose;
      }
      if (link < thresholds.link ||
          support < thresholds.support ||
          front < thresholds.front ||
          score < thresholds.centroid) {
        ok = false;
      }
    }
    return EnrolmentReport(
      ok: ok,
      weakestPose: ok ? null : weakest,
      poses: rows,
    );
  }
}
