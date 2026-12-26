import 'package:face_detection_app/recognition/camera_state.dart';
import 'package:face_detection_app/recognition/face_session.dart';
import 'package:face_detection_app/recognition/face_tracker.dart';
import 'package:face_detection_app/recognition/identity_decider.dart';
import 'package:face_detection_app/recognition/verification_flow.dart';
import 'package:flutter_test/flutter_test.dart';

/// One face to show to the flow in one frame.
class ShownFace {
  ShownFace(this.box, {this.identity, this.live = true});

  final FaceRect box;
  final MatchOutcome? identity;
  final bool live;
}

/// Drives [VerificationFlow] frame by frame, the way the camera does: boxes
/// in, one scored result per visible face out.
class Sim {
  Sim() {
    flow = VerificationFlow(
      frames: 10,
      grace: const Duration(milliseconds: 400),
    );
  }

  late final VerificationFlow flow;
  DateTime _now = DateTime.utc(2026, 11, 18, 12);

  void advance(int milliseconds) {
    _now = _now.add(Duration(milliseconds: milliseconds));
  }

  /// One camera frame. Faces are matched back to the tracker by the box object
  /// they were handed in with, which the tracker keeps by reference.
  List<FaceAssessment> frame(List<ShownFace> faces) {
    advance(33);
    final List<TrackedFace> visible = flow.observe(
      <FaceDetection>[for (final ShownFace f in faces) FaceDetection(box: f.box)],
      _now,
    );
    final List<FaceAssessment> out = <FaceAssessment>[];
    for (final TrackedFace track in visible) {
      final ShownFace input =
          faces.firstWhere((ShownFace f) => identical(f.box, track.box));
      out.add(flow.record(
        track: track,
        primary: track.id == visible.first.id,
        live: input.live,
        identityOutcome: input.identity,
      ));
    }
    return out;
  }

  List<FaceAssessment> repeat(int n, List<ShownFace> faces) =>
      <FaceAssessment>[for (int i = 0; i < n; i++) ...frame(faces)];
}

(MatchOutcome, GalleryEntry) acceptedIdentity(String name, int id) {
  final GalleryEntry entry = GalleryEntry(
    id: id,
    name: name,
    samples: <List<double>>[
      List<double>.generate(8, (int i) => i == 0 ? 1.0 : 0.0),
    ],
  );
  return (
    MatchOutcome(entry: entry, best: 0.93, second: 0.21, accepted: true),
    entry,
  );
}

MatchOutcome stranger() => MatchOutcome.none;

void main() {
  final MatchOutcome sul = acceptedIdentity('Sul', 1).$1;
  final MatchOutcome none = stranger();

  group('A - a recognized face followed by an empty wall', () {
    test('the attempt is accepted, then the screen says NO_FACE', () {
      final Sim sim = Sim();
      final FaceRect face = FaceRect(100, 100, 220, 220);
      final List<ShownFace> shown = <ShownFace>[
        ShownFace(face, identity: sul),
      ];

      final List<FaceAssessment> frames = sim.repeat(9, shown);
      for (final FaceAssessment a in frames) {
        expect(a.verdict, isNull);
        expect(a.state, CameraState.antiSpoofChecking);
      }
      expect(sim.flow.screen.state, CameraState.antiSpoofChecking);

      final FaceAssessment tenth = sim.frame(shown).single;
      expect(tenth.verdict!.kind, FaceVerdictKind.accepted);
      expect(tenth.verdict!.identity!.name, 'Sul');
      expect(tenth.state, CameraState.identityConfirmed);
      expect(sim.flow.screen.state, CameraState.identityConfirmed);

      // The wall. No detection at all.
      for (int i = 0; i < 3; i++) {
        final List<FaceAssessment> empty = sim.frame(const <ShownFace>[]);
        expect(empty, isEmpty);
        expect(sim.flow.screen.state, CameraState.noFace,
            reason: 'empty frame $i must be NO_FACE');
      }

      expect(sim.flow.counters.frames, 13,
          reason: 'camera statistics keep moving during the wall');
      expect(sim.flow.counters.emptyFrames, 3);
      expect(sim.flow.counters.inferences, 0,
          reason: 'the abandoned face took its predictions with it');
      expect(sim.flow.counters.liveInferences, 0);
      expect(sim.flow.counters.spoofInferences, 0);
      expect(sim.flow.counters.acceptedWindows, 0,
          reason: 'a verdict about a face that left is not kept');
      expect(sim.flow.counters.windows, 0);
      expect(sim.flow.liveInferences, 0, reason: 'no face, no counters');
      expect(sim.flow.spoofInferences, 0);
      expect(sim.flow.sessions, isEmpty,
          reason: 'the abandoned face must lose its session');
      expect(sim.flow.counters.refusedTransitions, 0);
    });
  });

  group('B - an empty chair', () {
    test('an empty frame is NO_FACE and never a verdict', () {
      final Sim sim = Sim();
      final List<ShownFace> chair = const <ShownFace>[];

      for (int i = 0; i < 10; i++) {
        expect(sim.frame(chair), isEmpty);
        expect(sim.flow.screen.state, CameraState.noFace);
      }
      expect(sim.flow.counters.windows, 0);
      expect(sim.flow.counters.inferences, 0);
      expect(sim.flow.counters.spoofWindows, 0);
      expect(sim.flow.counters.frames, 10);
    });
  });

  group('C - the registered person is replaced by a stranger', () {
    test('the stranger gets a new track and no name', () {
      final Sim sim = Sim();
      final FaceRect boxesA = FaceRect(100, 100, 220, 220);
      final FaceRect boxesB = FaceRect(420, 100, 200, 200);

      // Sul is confirmed (six agreeing live frames) but the window is not
      // closed yet, so the screen is still checking liveness.
      for (int i = 0; i < 6; i++) {
        sim.frame(<ShownFace>[ShownFace(boxesA, identity: sul)]);
      }
      final int sulTrackId = sim.flow.sessions.keys.single;
      expect(sim.flow.sessions[sulTrackId]!.lastIdentity!.name, 'Sul');

      // Sul steps out; a stranger steps in, not where Sul was.
      sim.frame(const <ShownFace>[]);
      expect(sim.flow.screen.state, CameraState.noFace);

      List<FaceAssessment> strangerFrames =
          sim.repeat(10, <ShownFace>[ShownFace(boxesB, identity: none)]);
      final int strangerTrackId =
          sim.flow.sessions.keys.firstWhere((int id) => id != sulTrackId);
      expect(strangerTrackId, isNot(sulTrackId),
          reason: 'a different face must not reuse the track');
      for (final FaceAssessment a in strangerFrames) {
        expect(a.identity?.name, isNull, reason: 'never named');
        expect(a.verdict?.kind, isNot(FaceVerdictKind.accepted));
      }
      final FaceAssessment last = strangerFrames.last;
      expect(last.verdict!.kind, FaceVerdictKind.unknown);
      expect(last.state, CameraState.faceNotRegistered);
      expect(sim.flow.screen.state, CameraState.faceNotRegistered);
      expect(sim.flow.counters.acceptedWindows, 0);
      expect(sim.flow.counters.unknownWindows, 1);
      expect(sim.flow.counters.refusedTransitions, 0);
    });
  });

  group('D - a brief disappearance', () {
    test('one empty frame discards the whole evaluation', () {
      final Sim sim = Sim();
      final FaceRect face = FaceRect(100, 100, 220, 220);
      final List<ShownFace> shown = <ShownFace>[
        ShownFace(face, identity: sul),
      ];

      for (int i = 0; i < 6; i++) {
        sim.frame(shown);
      }
      final int id = sim.flow.sessions.keys.single;
      final FaceSession session = sim.flow.sessions[id]!;
      expect(session.lastIdentity!.name, 'Sul');
      expect(session.antiSpoof.length, 6);
      expect(session.liveFrames, 6);
      expect(sim.flow.liveInferences, 6);

      sim.frame(const <ShownFace>[]);
      expect(sim.flow.screen.state, CameraState.noFace);
      expect(sim.flow.liveInferences, 0);
      expect(sim.flow.spoofInferences, 0);
      expect(sim.flow.sessions, isEmpty);

      // The same person comes back. The tracker keeps the box, but the
      // evaluation starts from the first frame again.
      final FaceAssessment back = sim.frame(shown).single;
      expect(back.track.id, id, reason: 'a brief loss keeps the track');
      final FaceSession fresh = sim.flow.sessions[id]!;
      expect(fresh, isNot(same(session)));
      expect(fresh.antiSpoof.length, 1);
      expect(fresh.liveFrames, 1);
      expect(fresh.spoofFrames, 0);
      expect(fresh.lastIdentity, isNotNull,
          reason: 'one frame of the new visit has been voted on');
      expect(fresh.lastIdentity!.status, isNot(IdentityStatus.confirmed));
      expect(fresh.lastIdentity!.votes, 1);
      expect(back.state, CameraState.antiSpoofChecking);

      // Nine more fresh frames are still short of the ten-frame window; the
      // old six votes must not make it close early.
      for (final FaceAssessment a in sim.repeat(8, shown)) {
        expect(a.verdict, isNull);
      }
      expect(fresh.antiSpoof.length, 9);
      final FaceAssessment tenth = sim.frame(shown).single;
      expect(tenth.verdict!.kind, FaceVerdictKind.accepted,
          reason: 'ten frames of this visit, not four');
      expect(sim.flow.counters.refusedTransitions, 0);
    });

    test('a long absence drops the session even if the box returns', () {
      final Sim sim = Sim();
      final FaceRect face = FaceRect(100, 100, 220, 220);
      final List<ShownFace> shown = <ShownFace>[
        ShownFace(face, identity: sul),
      ];

      sim.repeat(4, shown);
      final int id = sim.flow.sessions.keys.single;

      // Nothing in front of the camera for half a second.
      sim.advance(500);
      sim.frame(const <ShownFace>[]);
      expect(sim.flow.sessions, isEmpty,
          reason: 'the grace period is a time bound, not just a frame count');

      final FaceAssessment again = sim.frame(shown).single;
      expect(again.track.id, id, reason: 'the tracker still knows the box');
      expect(again.identity?.status, isNot(IdentityStatus.confirmed));
      expect(again.identity?.votes, lessThan(2));
    });
  });

  group('E - several independent faces', () {
    test('two faces are scored independently and one leaving spares the other',
        () {
      final Sim sim = Sim();
      final FaceRect big = FaceRect(50, 100, 220, 220); // 48400 px
      final FaceRect small = FaceRect(380, 100, 140, 140); // 19600 px
      final List<ShownFace> both = <ShownFace>[
        ShownFace(big, identity: sul),
        ShownFace(small, identity: none),
      ];

      List<FaceAssessment> first = sim.frame(both);
      expect(first, hasLength(2));
      expect(first.first.primary, isTrue);
      expect(first.last.primary, isFalse);
      expect(sim.flow.counters.faceObservations, 2);

      final int bigId = first.first.track.id;
      final int smallId = first.last.track.id;
      expect(bigId, isNot(smallId));

      for (int i = 0; i < 4; i++) {
        sim.frame(both);
      }
      expect(sim.flow.sessions[bigId]!.antiSpoof.length, 5);
      expect(sim.flow.sessions[smallId]!.antiSpoof.length, 5);

      // The small face leaves for two frames. Its session is dropped; the
      // large face's evidence is untouched.
      sim.frame(<ShownFace>[ShownFace(big, identity: sul)]);
      sim.frame(<ShownFace>[ShownFace(big, identity: sul)]);
      expect(sim.flow.sessions[smallId], isNull);
      expect(sim.flow.sessions[bigId]!.antiSpoof.length, 7,
          reason: 'one face leaving must not reset another');

      final FaceAssessment bigFrame = sim.frame(
          <ShownFace>[ShownFace(big, identity: sul)]).single;
      expect(bigFrame.track.id, bigId);
      expect(bigFrame.identity!.name, 'Sul');
      expect(sim.flow.counters.refusedTransitions, 0);
    });

    test('three faces are counted and tracked separately', () {
      final Sim sim = Sim();
      final FaceRect a = FaceRect(20, 100, 200, 200);
      final FaceRect b = FaceRect(260, 100, 160, 160);
      final FaceRect c = FaceRect(460, 100, 120, 120);

      final List<FaceAssessment> frame = sim.frame(<ShownFace>[
        ShownFace(a, identity: sul),
        ShownFace(b, identity: none),
        ShownFace(c, identity: none),
      ]);
      expect(frame, hasLength(3));
      expect(frame.map((FaceAssessment f) => f.track.id).toSet(), hasLength(3));
      expect(sim.flow.counters.framesWithFace, 1);
      expect(sim.flow.counters.faceObservations, 3);

      // A fourth face is beyond the limit and is not scored.
      final FaceRect d = FaceRect(600, 100, 60, 60);
      final List<FaceAssessment> four = sim.frame(<ShownFace>[
        ShownFace(a, identity: sul),
        ShownFace(b, identity: none),
        ShownFace(c, identity: none),
        ShownFace(d, identity: none),
      ]);
      expect(four, hasLength(3));
    });

    test('the primary verdict decides; the second face keeps its own state',
        () {
      final Sim sim = Sim();
      final FaceRect big = FaceRect(50, 100, 220, 220);
      final FaceRect small = FaceRect(380, 100, 140, 140);
      final List<ShownFace> both = <ShownFace>[
        ShownFace(big, identity: sul),
        ShownFace(small, identity: none),
      ];

      List<FaceAssessment> frame = const <FaceAssessment>[];
      for (int i = 0; i < 10; i++) {
        frame = sim.frame(both);
      }
      expect(frame.first.verdict!.kind, FaceVerdictKind.accepted);
      expect(frame.first.state, CameraState.identityConfirmed);
      expect(frame.last.state, CameraState.faceNotRegistered,
          reason: 'the second face is judged on its own evidence');
      expect(frame.last.identity!.name, isNull);
      expect(sim.flow.screen.state, CameraState.identityConfirmed);
    });
  });

  group('F - a spoof that is then removed', () {
    test('the verdict is spoof, but removing it returns to NO_FACE', () {
      final Sim sim = Sim();
      final FaceRect phone = FaceRect(100, 100, 220, 220);

      final List<FaceAssessment> frames =
          sim.repeat(10, <ShownFace>[ShownFace(phone, live: false)]);
      expect(frames.last.verdict!.kind, FaceVerdictKind.spoof);
      expect(sim.flow.screen.state, CameraState.spoofDetected);
      expect(sim.flow.counters.spoofInferences, 10);
      expect(sim.flow.counters.liveInferences, 0);
      expect(sim.flow.counters.windows, 1);
      expect(sim.flow.counters.spoofWindows, 1);

      sim.frame(const <ShownFace>[]);
      expect(sim.flow.screen.state, CameraState.noFace,
          reason: 'a removed spoof is not a spoof forever');
      expect(sim.flow.counters.spoofWindows, 0,
          reason: 'the verdict belonged to the face that was removed');
      expect(sim.flow.counters.spoofInferences, 0);
      expect(sim.flow.spoofInferences, 0);
      expect(sim.flow.liveInferences, 0);
    });
  });

  group('G - switching camera', () {
    test('every id, vote and count belongs to the old camera', () {
      final Sim sim = Sim();
      final FaceRect face = FaceRect(100, 100, 220, 220);
      sim.repeat(6, <ShownFace>[ShownFace(face, identity: sul)]);
      expect(sim.flow.sessions, isNotEmpty);
      expect(sim.flow.counters.frames, 6);

      sim.flow.reset();
      expect(sim.flow.screen.state, CameraState.initializing);
      expect(sim.flow.sessions, isEmpty);
      expect(sim.flow.counters.frames, 0);
      expect(sim.flow.tracker.nextId, greaterThan(1),
          reason: 'the tracker restarts its boxes but ids keep counting');

      final FaceAssessment first =
          sim.frame(<ShownFace>[ShownFace(face, identity: sul)]).single;
      expect(first.state, CameraState.antiSpoofChecking);
      expect(first.identity?.status, isNot(IdentityStatus.confirmed),
          reason: 'a name needs votes from this camera');
      expect(first.identity?.name, isNull);
      expect(first.verdict, isNull);
      expect(sim.flow.counters.frames, 1);
      expect(sim.flow.counters.refusedTransitions, 0);
    });
  });

  group('quality gate', () {
    test('a refused frame is neither a live nor a spoof sample', () {
      final Sim sim = Sim();
      final FaceRect face = FaceRect(100, 100, 220, 220);
      final List<TrackedFace> visible = sim.flow.observe(
          <FaceDetection>[FaceDetection(box: face)], DateTime.now());
      final FaceAssessment refused = sim.flow.record(
        track: visible.single,
        primary: true,
        live: false,
        skipped: 'too dark',
      );
      expect(refused.state, CameraState.faceQualityInsufficient);
      expect(refused.skipped, 'too dark');
      expect(sim.flow.counters.qualitySkips, 1);
      expect(sim.flow.counters.inferences, 0);
      expect(sim.flow.counters.windows, 0);
    });
  });
}
