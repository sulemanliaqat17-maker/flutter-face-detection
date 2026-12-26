import 'package:face_detection_app/recognition/camera_state.dart';
import 'package:flutter_test/flutter_test.dart';

/// Walks a state machine along [path] and reports the first illegal step.
String? walk(CameraStateMachine machine, List<CameraState> path) {
  for (final CameraState next in path) {
    if (!machine.moveTo(next)) {
      return '${machine.state} -> $next refused';
    }
  }
  return null;
}

void main() {
  group('camera state machine', () {
    test('all nine states exist', () {
      expect(CameraState.values, hasLength(9));
      expect(
        CameraState.values.map((CameraState s) => s.name),
        containsAll(<String>[
          'initializing',
          'noFace',
          'faceDetected',
          'faceQualityInsufficient',
          'antiSpoofChecking',
          'spoofDetected',
          'faceRecognitionChecking',
          'faceNotRegistered',
          'identityConfirmed',
        ]),
      );
    });

    test('the canonical path is legal end to end', () {
      final CameraStateMachine machine = CameraStateMachine();
      final String? refused = walk(machine, <CameraState>[
        CameraState.noFace,
        CameraState.faceDetected,
        CameraState.antiSpoofChecking,
        CameraState.faceRecognitionChecking,
        CameraState.identityConfirmed,
      ]);
      expect(refused, isNull);
      expect(machine.state, CameraState.identityConfirmed);
    });

    test('NO_FACE cannot jump to IDENTITY_CONFIRMED', () {
      final CameraStateMachine machine =
          CameraStateMachine(CameraState.noFace);
      expect(machine.moveTo(CameraState.identityConfirmed), isFalse);
      expect(machine.state, CameraState.noFace);
    });

    test('NO_FACE cannot skip anti-spoof', () {
      final CameraStateMachine machine =
          CameraStateMachine(CameraState.noFace);
      for (final CameraState skip in <CameraState>[
        CameraState.antiSpoofChecking,
        CameraState.faceRecognitionChecking,
        CameraState.spoofDetected,
        CameraState.faceNotRegistered,
      ]) {
        expect(machine.moveTo(skip), isFalse, reason: '$skip from noFace');
        expect(machine.state, CameraState.noFace);
      }
    });

    test('a face has to be detected before it can be checked', () {
      final CameraStateMachine machine = CameraStateMachine();
      expect(machine.moveTo(CameraState.antiSpoofChecking), isFalse);
      expect(machine.moveTo(CameraState.noFace), isTrue);
      expect(machine.moveTo(CameraState.faceDetected), isTrue);
      expect(machine.moveTo(CameraState.antiSpoofChecking), isTrue);
    });

    test('anti-spoof failure lands in spoofDetected', () {
      final CameraStateMachine machine = CameraStateMachine();
      walk(machine, <CameraState>[
        CameraState.noFace,
        CameraState.faceDetected,
        CameraState.antiSpoofChecking,
        CameraState.spoofDetected,
      ]);
      expect(machine.state, CameraState.spoofDetected);
    });

    test('identity is never confirmed without a recognition pass', () {
      final CameraStateMachine machine = CameraStateMachine();
      walk(machine, <CameraState>[
        CameraState.noFace,
        CameraState.faceDetected,
        CameraState.antiSpoofChecking,
        CameraState.faceRecognitionChecking,
      ]);
      expect(machine.moveTo(CameraState.identityConfirmed), isTrue);
    });

    test('identityConfirmed only leaves through NO_FACE', () {
      final CameraStateMachine machine =
          CameraStateMachine(CameraState.identityConfirmed);
      for (final CameraState next in CameraState.values) {
        if (next == CameraState.identityConfirmed ||
            next == CameraState.noFace) {
          continue;
        }
        expect(machine.moveTo(next), isFalse, reason: 'identityConfirmed -> $next');
        expect(machine.state, CameraState.identityConfirmed);
      }
      expect(machine.moveTo(CameraState.noFace), isTrue);
    });

    test('a face disappearing from every state reaches NO_FACE', () {
      for (final CameraState from in CameraState.values) {
        if (from == CameraState.noFace) continue;
        expect(CameraStateMachine.canMoveTo(from, CameraState.noFace), isTrue,
            reason: '$from should be able to become noFace');
      }
    });

    test('identityConfirmed cannot be reached without a recognition pass', () {
      // Breadth-first over the legal graph: every route to identityConfirmed
      // has to come through faceRecognitionChecking, and every route to that
      // has to come through antiSpoofChecking.
      final Set<CameraState> seen = <CameraState>{CameraState.initializing};
      final Map<CameraState, Set<CameraState>> parents =
          <CameraState, Set<CameraState>>{};
      final List<CameraState> queue = <CameraState>[CameraState.initializing];
      while (queue.isNotEmpty) {
        final CameraState from = queue.removeAt(0);
        for (final CameraState to
            in CameraStateMachine.allowed[from] ?? const <CameraState>{}) {
          parents.putIfAbsent(to, () => <CameraState>{}).add(from);
          if (seen.add(to)) queue.add(to);
        }
      }

      expect(seen, containsAll(CameraState.values),
          reason: 'every state must be reachable from initializing');
      expect(parents[CameraState.identityConfirmed],
          <CameraState>{CameraState.faceRecognitionChecking});
      expect(parents[CameraState.faceRecognitionChecking],
          <CameraState>{CameraState.antiSpoofChecking});
    });

    test('reset starts a new run', () {
      final CameraStateMachine machine = CameraStateMachine();
      walk(machine, <CameraState>[
        CameraState.noFace,
        CameraState.faceDetected,
        CameraState.antiSpoofChecking,
      ]);
      machine.reset();
      expect(machine.state, CameraState.initializing);
      expect(machine.moveTo(CameraState.noFace), isTrue);
    });
  });

  group('frame guard', () {
    test('a frame is current until a newer one starts', () {
      final FrameGuard guard = FrameGuard();
      final int epoch = guard.epoch;
      final int frame = guard.beginFrame();
      expect(guard.isCurrent(epoch, frame), isTrue);

      final int next = guard.beginFrame();
      expect(guard.isCurrent(epoch, frame), isFalse,
          reason: 'a result for an older frame must not land');
      expect(guard.isCurrent(epoch, next), isTrue);
    });

    test('invalidate makes every result in flight stale', () {
      final FrameGuard guard = FrameGuard();
      final int epoch = guard.epoch;
      final int frame = guard.beginFrame();
      guard.invalidate();
      expect(guard.isCurrent(epoch, frame), isFalse,
          reason: 'a result stamped before the invalidation must not land');

      final int fresh = guard.beginFrame();
      expect(guard.isCurrent(guard.epoch, fresh), isTrue,
          reason: 'a frame started after the invalidation is current');
      expect(guard.isCurrent(epoch, fresh), isFalse,
          reason: 'the same sequence under the old epoch is not the new frame');
    });

    test('reset also restarts the sequence', () {
      final FrameGuard guard = FrameGuard();
      final int epoch = guard.epoch;
      guard.beginFrame();
      final int frame = guard.beginFrame();
      guard.reset();
      expect(guard.sequence, 0);
      expect(guard.isCurrent(epoch, frame), isFalse);

      final int restarted = guard.beginFrame();
      expect(restarted, 1);
      expect(guard.isCurrent(guard.epoch, restarted), isTrue);
    });
  });
}
