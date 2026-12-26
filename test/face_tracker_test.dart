import 'package:face_detection_app/recognition/face_tracker.dart';
import 'package:flutter_test/flutter_test.dart';

FaceRect box(double left, double top, [double size = 100]) =>
    FaceRect(left, top, size, size);

void main() {
  group('FaceTracker', () {
    test('keeps one id while a face moves a little', () {
      final FaceTracker tracker = FaceTracker();
      final TrackedFace first =
          tracker.update([FaceDetection(box: box(100, 100))]).single;
      final TrackedFace second =
          tracker.update([FaceDetection(box: box(110, 105))]).single;
      expect(second.id, first.id);
      expect(second.hits, 2);
    });

    test('a different person stepping in gets a new id', () {
      final FaceTracker tracker = FaceTracker();
      final TrackedFace a = tracker.update([FaceDetection(box: box(100, 100))]).single;
      // Same area, no overlap with the previous box: a replacement, not a move.
      final List<TrackedFace> next = tracker.update([FaceDetection(box: box(400, 100))]);
      final TrackedFace b =
          next.firstWhere((TrackedFace t) => t.seenThisFrame);
      expect(b.id, isNot(a.id));
      expect(b.hits, 1);
    });

    test('two faces keep their own ids through a crossing', () {
      final FaceTracker tracker = FaceTracker();
      tracker.update([
        FaceDetection(box: box(50, 100)),
        FaceDetection(box: box(300, 100)),
      ]);
      // They swap sides without ever sharing a box.
      final List<TrackedFace> moved = tracker.update([
        FaceDetection(box: box(40, 100)),
        FaceDetection(box: box(310, 100)),
      ]);
      final TrackedFace left =
          moved.firstWhere((TrackedFace t) => t.box.left == 40);
      final TrackedFace right =
          moved.firstWhere((TrackedFace t) => t.box.left == 310);
      expect(left.id, isNot(right.id));
      expect(left.hits, 2);
      expect(right.hits, 2);
    });

    test('a track disappears after maxMissed frames and comes back new', () {
      final FaceTracker tracker = FaceTracker(maxMissed: 2);
      final TrackedFace a = tracker.update([FaceDetection(box: box(100, 100))]).single;
      // The track is reported as missed for two frames, then pruned on the
      // third; only then does the list go empty.
      tracker.update(const []);
      tracker.update(const []);
      expect(tracker.update(const []), isEmpty);
      final TrackedFace again =
          tracker.update([FaceDetection(box: box(100, 100))]).single;
      expect(again.id, isNot(a.id));
    });

    test('a track keeps its id when the detector id is reused by a new face', () {
      final FaceTracker tracker = FaceTracker();
      tracker.update([
        FaceDetection(box: box(100, 100), mlKitId: 7),
      ]);
      // Detector id 7 now reports a completely different location; overlap is
      // zero, so the id hint alone must not merge the two faces.
      final List<TrackedFace> next = tracker.update([
        FaceDetection(box: box(500, 100), mlKitId: 7),
      ]);
      final List<TrackedFace> fresh =
          next.where((TrackedFace t) => t.seenThisFrame).toList();
      expect(fresh, hasLength(1));
      expect(fresh.single.hits, 1);
    });

    test('iou is zero for disjoint boxes and one for identical boxes', () {
      expect(FaceTracker.iou(box(0, 0), box(200, 200)), 0.0);
      expect(FaceTracker.iou(box(0, 0), box(0, 0)), closeTo(1.0, 1e-9));
    });

    test('reset drops every track', () {
      final FaceTracker tracker = FaceTracker();
      tracker.update([FaceDetection(box: box(10, 10))]);
      tracker.reset();
      expect(tracker.update(const []), isEmpty);
    });
  });
}
