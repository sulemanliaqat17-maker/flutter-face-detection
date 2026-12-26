import 'package:face_detection_app/recognition/face_session.dart';
import 'package:face_detection_app/recognition/session_counters.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('session counters', () {
    test('an empty frame is counted as a frame and nothing else', () {
      final SessionCounters counters = SessionCounters();
      for (int i = 0; i < 5; i++) {
        counters.frame(faces: 0);
      }
      expect(counters.frames, 5);
      expect(counters.emptyFrames, 5);
      expect(counters.framesWithFace, 0);
      expect(counters.faceObservations, 0);
      expect(counters.inferences, 0);
      expect(counters.windows, 0);
    });

    test('faces and model runs are counted separately', () {
      final SessionCounters counters = SessionCounters();
      counters.frame(faces: 2);
      counters.inference(live: true);
      counters.inference(live: false);
      counters.qualitySkip();

      expect(counters.frames, 1);
      expect(counters.framesWithFace, 1);
      expect(counters.faceObservations, 2);
      expect(counters.liveInferences, 1);
      expect(counters.spoofInferences, 1);
      expect(counters.qualitySkips, 1);
      expect(counters.inferences, 2);
      expect(counters.windows, 0, reason: 'inferences are not decisions');
    });

    test('verdict kinds are kept apart', () {
      final SessionCounters counters = SessionCounters();
      counters.verdict(FaceVerdictKind.accepted);
      counters.verdict(FaceVerdictKind.spoof);
      counters.verdict(FaceVerdictKind.spoof);
      counters.verdict(FaceVerdictKind.unknown);

      expect(counters.acceptedWindows, 1);
      expect(counters.spoofWindows, 2);
      expect(counters.unknownWindows, 1);
      expect(counters.windows, 4);
    });

    test('resetPredictions clears decisions but keeps camera statistics', () {
      final SessionCounters counters = SessionCounters();
      counters.frame(faces: 3);
      counters.frame(faces: 0);
      counters.inference(live: true);
      counters.inference(live: false);
      counters.qualitySkip();
      counters.verdict(FaceVerdictKind.spoof);
      counters.refusedTransition();

      counters.resetPredictions();

      expect(counters.frames, 2);
      expect(counters.emptyFrames, 1);
      expect(counters.faceObservations, 3);
      expect(counters.inferences, 0);
      expect(counters.qualitySkips, 0);
      expect(counters.windows, 0);
      expect(counters.refusedTransitions, 1,
          reason: 'a refused transition is not a prediction');
    });

    test('reset clears the active session', () {
      final SessionCounters counters = SessionCounters();
      counters.frame(faces: 1);
      counters.inference(live: true);
      counters.verdict(FaceVerdictKind.accepted);
      counters.refusedTransition();

      counters.reset();
      expect(counters.frames, 0);
      expect(counters.inferences, 0);
      expect(counters.windows, 0);
      expect(counters.refusedTransitions, 0);
    });
  });
}
