import 'package:face_detection_app/recognition/face_presence.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final DateTime t0 = DateTime.utc(2026, 11, 18, 12, 0, 0);

  group('face presence', () {
    test('a face is present for the grace period and then is not', () {
      final FacePresence presence =
          FacePresence(grace: const Duration(milliseconds: 400));
      presence.touch(7, t0);

      expect(presence.contains(7, t0), isTrue);
      expect(
          presence.contains(
              7, t0.add(const Duration(milliseconds: 400))),
          isTrue,
          reason: 'the boundary itself is still inside the grace period');
      expect(
          presence.contains(
              7, t0.add(const Duration(milliseconds: 401))),
          isFalse);
    });

    test('prune reports only the ids that expired', () {
      final FacePresence presence =
          FacePresence(grace: const Duration(milliseconds: 300));
      presence.touch(1, t0);
      presence.touch(2, t0.add(const Duration(milliseconds: 200)));

      final List<int> dropped =
          presence.prune(t0.add(const Duration(milliseconds: 350)));
      expect(dropped, <int>[1]);
      expect(presence.contains(1, t0), isFalse, reason: 'dropped for good');
      expect(presence.contains(2, t0.add(const Duration(milliseconds: 350))),
          isTrue);
      expect(presence.count, 1);
    });

    test('touching again extends the same id', () {
      final FacePresence presence =
          FacePresence(grace: const Duration(milliseconds: 400));
      presence.touch(5, t0);
      presence.touch(5, t0.add(const Duration(milliseconds: 300)));
      expect(
          presence.prune(t0.add(const Duration(milliseconds: 650))), isEmpty);
      expect(presence.contains(5, t0.add(const Duration(milliseconds: 650))),
          isTrue);
      expect(presence.prune(t0.add(const Duration(milliseconds: 701))),
          <int>[5]);
    });

    test('ids are independent', () {
      final FacePresence presence =
          FacePresence(grace: const Duration(milliseconds: 100));
      presence.touch(1, t0);
      presence.touch(2, t0);
      presence.prune(t0.add(const Duration(milliseconds: 150)));
      expect(presence.ids, isEmpty);
    });

    test('clear forgets everything', () {
      final FacePresence presence = FacePresence();
      presence.touch(1, t0);
      presence.touch(2, t0);
      presence.clear();
      expect(presence.count, 0);
      expect(presence.contains(1, t0), isFalse);
    });

    test('a negative grace is rejected', () {
      expect(
          () => FacePresence(grace: const Duration(milliseconds: -1)),
          throwsArgumentError);
    });

    test('a zero grace means only the current frame is present', () {
      final FacePresence presence = FacePresence(grace: Duration.zero);
      presence.touch(3, t0);
      expect(presence.contains(3, t0), isTrue);
      expect(
          presence.contains(3, t0.add(const Duration(milliseconds: 1))),
          isFalse);
    });
  });
}
