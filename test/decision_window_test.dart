import 'package:face_detection_app/utils/decision_window.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DecisionWindow', () {
    test('closes after ten frames and passes on five live votes', () {
      final w = DecisionWindow();
      for (var i = 0; i < 9; i++) {
        expect(w.add(i.isEven), isNull);
      }
      final v = w.add(false);
      expect(v, isNotNull);
      expect(v!.frames, 10);
      expect(v.liveVotes, 5);
      expect(v.real, isTrue);
    });

    test('four live votes out of ten is a spoof verdict', () {
      final w = DecisionWindow();
      ({bool real, int liveVotes, int frames})? v;
      for (var i = 0; i < 10; i++) {
        v = w.add(i < 4);
      }
      expect(v!.liveVotes, 4);
      expect(v.real, isFalse);
    });

    test('trimmed mean ignores the two lowest and two highest frames', () {
      expect(DecisionWindow.trimmedMean([0.0, 0.0, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 1.0, 1.0]), 0.5);
    });

    test('with scores the window decides on the trimmed mean, not votes', () {
      // 4 live votes (would fail the majority vote) but a high trimmed mean.
      final w = DecisionWindow();
      ({bool real, int liveVotes, int frames})? v;
      const scores = [0.9, 0.9, 0.9, 0.9, 0.34, 0.34, 0.34, 0.34, 0.34, 0.34];
      for (final s in scores) {
        v = w.add(s >= 0.36, score: s, threshold: 0.36);
      }
      expect(v!.liveVotes, 4);
      expect(v.real, isTrue); // trimmed mean = (4*0.34 + 2*0.9)/6 = 0.527
    });

    test('one glare frame cannot carry a spoof window', () {
      final w = DecisionWindow();
      ({bool real, int liveVotes, int frames})? v;
      for (var i = 0; i < 10; i++) {
        final s = i == 0 ? 0.99 : 0.05;
        v = w.add(s >= 0.36, score: s, threshold: 0.36);
      }
      expect(v!.real, isFalse);
    });

    test('reset discards the frames collected so far', () {
      final w = DecisionWindow();
      for (var i = 0; i < 9; i++) {
        w.add(true);
      }
      w.reset();
      expect(w.length, 0);
      for (var i = 0; i < 9; i++) {
        expect(w.add(true), isNull);
      }
      expect(w.add(true)!.liveVotes, 10);
    });

    test('a new tracking id does not inherit the previous face votes', () {
      final w = DecisionWindow();
      for (var i = 0; i < 9; i++) {
        w.add(true, trackId: 7);
      }
      final v = w.add(false, trackId: 8);
      expect(v, isNull);
      expect(w.length, 1);
    });

    test('the same tracking id keeps accumulating', () {
      final w = DecisionWindow();
      for (var i = 0; i < 9; i++) {
        w.add(true, trackId: 7);
      }
      expect(w.add(true, trackId: 7)!.frames, 10);
    });
  });
}
