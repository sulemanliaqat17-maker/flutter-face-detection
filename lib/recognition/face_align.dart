import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

/// The five ArcFace alignment points from an ML Kit face, in the same upright
/// frame coordinates as its bounding box, shifted by [offX]/[offY] into a
/// crop. Ordered as FaceEmbedding1.arcRef: eye on the image's left, eye on
/// the image's right, nose, mouth corner left, mouth corner right. Sorting by
/// x keeps the order right whatever ML Kit calls left and right, and whether
/// or not the front camera image is mirrored. Null when a point is missing.
List<List<double>>? arcLandmarks(Face f, {double offX = 0, double offY = 0}) {
  final FaceLandmark? e1 = f.landmarks[FaceLandmarkType.leftEye];
  final FaceLandmark? e2 = f.landmarks[FaceLandmarkType.rightEye];
  final FaceLandmark? n = f.landmarks[FaceLandmarkType.noseBase];
  final FaceLandmark? m1 = f.landmarks[FaceLandmarkType.leftMouth];
  final FaceLandmark? m2 = f.landmarks[FaceLandmarkType.rightMouth];
  if (e1 == null || e2 == null || n == null || m1 == null || m2 == null) {
    return null;
  }
  List<double> p(FaceLandmark l) =>
      <double>[l.position.x - offX, l.position.y - offY];
  final List<List<double>> eyes = <List<double>>[p(e1), p(e2)]
    ..sort((a, b) => a[0].compareTo(b[0]));
  final List<List<double>> mouth = <List<double>>[p(m1), p(m2)]
    ..sort((a, b) => a[0].compareTo(b[0]));
  return <List<double>>[eyes[0], eyes[1], p(n), mouth[0], mouth[1]];
}
