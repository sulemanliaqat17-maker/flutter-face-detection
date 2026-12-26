import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'package:camera/camera.dart';
import 'package:face_detection_app/FaceEmbedding.dart';
import 'package:face_detection_app/utils/camera_decode.dart';
import 'package:image/image.dart' as img;
import 'package:opencv_dart/opencv.dart' as cv;

/// Fused live probability of one face in one frame, scored exactly as the
/// check-in screen scores it: slot 1 on the detector box padded 20% / 30%,
/// slot 2 on the 4x wide square, both 128x128 raw 0-255, softmax[1] averaged.
/// Used by registration (v2.17.5), which previously had no liveness check, so
/// a photo or a screen could be registered.
Future<double> fusedLiveness(
    CameraImage image, int rotation, Rect detector) async {
  final ({int width, int height}) fs =
      uprightFrameSize(image.width, image.height, rotation);
  final FaceBox det = FaceBox(detector.left.round(), detector.top.round(),
      detector.width.round(), detector.height.round());
  final FaceBox padBox = paddedFaceBox(det, fs.width, fs.height, 0.20, 0.30);
  final FaceBox wideBox = wideFaceBox(det, fs.width, fs.height, 4.0);
  final img.Image padded = decodeUprightRect(image, rotation, padBox);
  final img.Image wide = decodeUprightRect(image, rotation, wideBox);
  final cv.Mat a = _toMat(padded), b = _toMat(wide);
  final cv.Mat ai = await _resize128(a), bi = await _resize128(b);
  try {
    final List<double> l1 = (await FaceEmbedding1.instance
            .getDataFromModel1(ai.clone()))
        .map((dynamic v) => (v as num).toDouble())
        .toList();
    final List<double> l2 = (await FaceEmbedding1.instance
            .getDataFromModel2(bi.clone()))
        .map((dynamic v) => (v as num).toDouble())
        .toList();
    return (_softmax(l1)[1] + _softmax(l2)[1]) / 2;
  } finally {
    for (final cv.Mat m in <cv.Mat>[a, b, ai, bi]) {
      m.release();
      m.dispose();
    }
  }
}

cv.Mat _toMat(img.Image i) => cv.Mat.fromList(
    i.height, i.width, cv.MatType.CV_8UC3, i.getBytes(format: img.Format.bgr));

Future<cv.Mat> _resize128(cv.Mat src) async {
  final cv.Mat out = cv.Mat.empty();
  await cv.resizeAsync(src, (128, 128),
      dst: out,
      interpolation: src.rows > 128 ? cv.INTER_AREA : cv.INTER_LINEAR);
  return out;
}

List<double> _softmax(List<double> x) {
  final double m = x.reduce(math.max);
  final List<double> e = x.map((double v) => math.exp(v - m)).toList();
  final double s = e.reduce((double a, double b) => a + b);
  return e.map((double v) => v / s).toList();
}
