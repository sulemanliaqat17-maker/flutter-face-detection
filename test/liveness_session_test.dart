import 'package:face_detection_app/recognition/camera_state.dart';
import 'package:face_detection_app/recognition/face_session.dart';
import 'package:face_detection_app/recognition/face_tracker.dart';
import 'package:face_detection_app/recognition/verification_flow.dart';
import 'package:flutter_test/flutter_test.dart';

/// One face shown to the flow. Mutating [box] or [mlKitId] between frames is
/// the same thing the detector does: the same person moving, or a different
/// person the detector re-acquired.
class Shown {
  Shown(this.box, {this.mlKitId, this.live = true});

  FaceRect box;
  int? mlKitId;
  bool live;
}

/// Drives [VerificationFlow] one camera frame at a time, recording one scored
/// result per visible face exactly as the verification screen does.
class Sim {
  Sim() {
    flow = VerificationFlow(
      frames: 10,
      grace: const Duration(milliseconds: 400),
    );
  }

  late final VerificationFlow flow;
  DateTime _now = DateTime.utc(2026, 11, 18, 12);

  List<TrackedFace> observe(List<Shown> faces) {
    _now = _now.add(const Duration(milliseconds: 33));
    return flow.observe(
      <FaceDetection>[
        for (final Shown f in faces)
          FaceDetection(box: f.box, mlKitId: f.mlKitId),
      ],
      _now,
    );
  }

  List<FaceAssessment> frame(List<Shown> faces) {
    final List<TrackedFace> visible = observe(faces);
    final int generation = flow.generation;
    final List<FaceAssessment> out = <FaceAssessment>[];
    for (final TrackedFace track in visible) {
      final Shown input =
          faces.firstWhere((Shown f) => identical(f.box, track.box));
      out.add(flow.record(
        track: track,
        primary: track.id == visible.first.id,
        live: input.live,
        generation: generation,
      ));
    }
    return out;
  }

  List<FaceAssessment> repeat(int n, List<Shown> faces) =>
      <FaceAssessment>[for (int i = 0; i < n; i++) ...frame(faces)];
}

void main() {
  group('the counters follow one face evaluation', () {
    test('a newly detected face is at 0/0 before anything is scored', () {
      final Sim sim = Sim();
      final Shown face = Shown(FaceRect(100, 100, 220, 220));
      sim.observe(<Shown>[face]);

      expect(sim.flow.liveInferences, 0);
      expect(sim.flow.spoofInferences, 0);
      expect(sim.flow.sessions, isEmpty);
    });

    test('live predictions raise only the live counter', () {
      final Sim sim = Sim();
      final Shown face = Shown(FaceRect(100, 100, 220, 220));
      sim.repeat(4, <Shown>[face]);

      expect(sim.flow.liveInferences, 4);
      expect(sim.flow.spoofInferences, 0);
    });

    test('spoof predictions raise only the spoof counter', () {
      final Sim sim = Sim();
      final Shown phone = Shown(FaceRect(100, 100, 220, 220), live: false);
      sim.repeat(4, <Shown>[phone]);

      expect(sim.flow.liveInferences, 0);
      expect(sim.flow.spoofInferences, 4);
    });

    test('a live run that turns into a spoof keeps both counts apart', () {
      final Sim sim = Sim();
      final Shown face = Shown(FaceRect(100, 100, 220, 220));
      sim.repeat(3, <Shown>[face]);
      face.live = false;
      final List<FaceAssessment> rest = sim.repeat(7, <Shown>[face]);

      expect(sim.flow.liveInferences, 3);
      expect(sim.flow.spoofInferences, 7);
      expect(rest.last.verdict!.kind, FaceVerdictKind.spoof,
          reason: '3 live votes of 10 is still a spoof window');
    });
  });

  group('the face disappears', () {
    test('both counters and every buffer go to zero on the empty frame', () {
      final Sim sim = Sim();
      final Shown face = Shown(FaceRect(100, 100, 220, 220));
      sim.repeat(6, <Shown>[face]);
      expect(sim.flow.liveInferences, 6);
      expect(sim.flow.sessions, isNotEmpty);

      sim.observe(const <Shown>[]);

      expect(sim.flow.liveInferences, 0);
      expect(sim.flow.spoofInferences, 0);
      expect(sim.flow.sessions, isEmpty,
          reason: 'the window and identity votes died with the session');
      expect(sim.flow.counters.liveInferences, 0);
      expect(sim.flow.counters.windows, 0);
      expect(sim.flow.screen.state, CameraState.noFace);
    });

    test('a returning face starts its own ten-frame window', () {
      final Sim sim = Sim();
      final Shown face = Shown(FaceRect(100, 100, 220, 220));
      sim.repeat(6, <Shown>[face]);
      final int id = sim.flow.sessions.keys.single;

      sim.observe(const <Shown>[]);
      final FaceAssessment back = sim.frame(<Shown>[face]).single;

      expect(back.track.id, id, reason: 'the tracker still follows the box');
      expect(sim.flow.liveInferences, 1);
      expect(sim.flow.spoofInferences, 0);
      expect(sim.flow.sessions[id]!.antiSpoof.length, 1);
      expect(back.state, CameraState.antiSpoofChecking);
    });

    test('a different face after the gap also starts at zero', () {
      final Sim sim = Sim();
      final Shown first = Shown(FaceRect(100, 100, 220, 220));
      final Shown second = Shown(FaceRect(420, 100, 200, 200));
      sim.repeat(4, <Shown>[first]);
      sim.observe(const <Shown>[]);
      sim.repeat(2, <Shown>[second]);

      expect(sim.flow.liveInferences, 2);
      expect(sim.flow.spoofInferences, 0);
    });
  });

  group('a genuinely new face', () {
    test('the detector handing the primary box a new id restarts it', () {
      final Sim sim = Sim();
      final Shown face = Shown(FaceRect(100, 100, 220, 220), mlKitId: 7);
      sim.repeat(4, <Shown>[face]);
      expect(sim.flow.liveInferences, 4);

      // Same box and same tracker track, but the detector re-acquired the
      // face: a different person is inside it now.
      face.mlKitId = 8;
      sim.frame(<Shown>[face]);

      expect(sim.flow.liveInferences, 1,
          reason: 'four old predictions cannot count for the new face');
      expect(sim.flow.sessions, hasLength(1));
      expect(sim.flow.sessions.values.single.antiSpoof.length, 1);
    });

    test('a missing detector id does not count as a change', () {
      final Sim sim = Sim();
      final Shown face = Shown(FaceRect(100, 100, 220, 220), mlKitId: 7);
      sim.repeat(2, <Shown>[face]);
      face.mlKitId = null;
      sim.frame(<Shown>[face]);
      expect(sim.flow.liveInferences, 3,
          reason: 'a lost id is unknown, not evidence of a new person');
    });
  });

  group('the same face moving', () {
    test('a small move keeps the counters', () {
      final Sim sim = Sim();
      final Shown face = Shown(FaceRect(100, 100, 220, 220));
      sim.repeat(3, <Shown>[face]);
      face.box = FaceRect(112, 106, 220, 220);
      sim.frame(<Shown>[face]);

      expect(sim.flow.liveInferences, 4);
      expect(sim.flow.sessions, hasLength(1));
    });

    test('a larger temporary move on the same track also keeps them', () {
      final Sim sim = Sim();
      final Shown face = Shown(FaceRect(100, 100, 220, 220));
      sim.repeat(3, <Shown>[face]);
      face.box = FaceRect(140, 100, 220, 220); // about half the box overlaps
      sim.frame(<Shown>[face]);

      expect(sim.flow.liveInferences, 4);
      expect(sim.flow.sessions, hasLength(1));
    });
  });

  group('several faces', () {
    test('every visible face is counted, not just the scored ones', () {
      final Sim sim = Sim();
      final List<TrackedFace> scored = sim.observe(<Shown>[
        Shown(FaceRect(40, 100, 200, 200)),
        Shown(FaceRect(260, 100, 180, 180)),
        Shown(FaceRect(460, 100, 160, 160)),
        Shown(FaceRect(640, 100, 140, 140)),
      ]);

      expect(scored, hasLength(3), reason: 'maxFaces caps the scored list');
      expect(sim.flow.visibleFaces, 4,
          reason: 'the screen needs the real count to pause on a crowd');

      sim.observe(const <Shown>[]);
      expect(sim.flow.visibleFaces, 0);
    });

    test('the counters belong to the primary face, never to a sum', () {
      final Sim sim = Sim();
      final Shown big = Shown(FaceRect(50, 100, 220, 220));
      final Shown small = Shown(FaceRect(380, 100, 140, 140), live: false);
      sim.repeat(3, <Shown>[big, small]);

      final int bigId = sim.flow.primaryTrackId!;
      final int smallId =
          sim.flow.sessions.keys.firstWhere((int id) => id != bigId);
      expect(sim.flow.sessions[bigId]!.liveFrames, 3);
      expect(sim.flow.sessions[bigId]!.spoofFrames, 0);
      expect(sim.flow.sessions[smallId]!.liveFrames, 0);
      expect(sim.flow.sessions[smallId]!.spoofFrames, 3);
      expect(sim.flow.liveInferences, 3,
          reason: 'the small face spoof frames are not added to the big count');
      expect(sim.flow.spoofInferences, 0);
    });

    test('a second face leaving does not reset the first', () {
      final Sim sim = Sim();
      final Shown big = Shown(FaceRect(50, 100, 220, 220));
      final Shown small = Shown(FaceRect(380, 100, 140, 140), live: false);
      sim.repeat(3, <Shown>[big, small]);
      final int bigId = sim.flow.primaryTrackId!;

      sim.frame(<Shown>[big]);
      expect(sim.flow.liveInferences, 4);
      expect(sim.flow.sessions.keys, contains(bigId));
      expect(sim.flow.sessions, hasLength(1),
          reason: 'only the face that left lost its session');
    });
  });

  group('late results', () {
    test('an inference from before the reset cannot update the counters', () {
      final Sim sim = Sim();
      final Shown face = Shown(FaceRect(100, 100, 220, 220));
      final List<TrackedFace> first = sim.observe(<Shown>[face]);
      final int generation = sim.flow.generation;
      final TrackedFace track = first.single;

      sim.flow.record(
          track: track, primary: true, live: true, generation: generation);
      expect(sim.flow.liveInferences, 1);

      // The face left while the next frame's model was still running.
      sim.observe(const <Shown>[]);
      final FaceAssessment late = sim.flow.record(
          track: track, primary: true, live: true, generation: generation);

      expect(late.live, isNull, reason: 'a stale result is not a scored frame');
      expect(sim.flow.liveInferences, 0);
      expect(sim.flow.spoofInferences, 0);
      expect(sim.flow.sessions, isEmpty,
          reason: 'the late result must not recreate the session');
      expect(sim.flow.counters.liveInferences, 0);
    });

    test('a stale quality refusal cannot recreate a session either', () {
      final Sim sim = Sim();
      final Shown face = Shown(FaceRect(100, 100, 220, 220));
      final TrackedFace track = sim.observe(<Shown>[face]).single;
      final int generation = sim.flow.generation;
      sim.observe(const <Shown>[]);

      sim.flow.refuse(
          track: track,
          primary: true,
          reason: 'move closer',
          generation: generation);

      expect(sim.flow.sessions, isEmpty);
      expect(sim.flow.counters.qualitySkips, 0);
    });
  });
}
