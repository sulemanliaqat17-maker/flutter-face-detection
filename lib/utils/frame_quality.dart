import 'package:opencv_dart/opencv.dart' as cv;

/// Sharpness and exposure gate shared by verification and enrolment.
///
/// A frame that is motion-blurred or near-black carries no recapture evidence,
/// and an embedding taken from it matches nobody. The bounds are deliberately
/// loose: a dim room must still be scored, since the models normalise exposure
/// themselves.
class FrameQuality {
  /// Variance of the Laplacian. Below this the face is visibly blurred.
  static const double minSharpness = 50.0; // v2.2.8: 10 -> 50. Phone captures: live 1st pct 92, so only motion-blurred frames are skipped (retried, never counted as fake).

  /// Mean grey level, 0-255. Below this the crop has no usable detail.
  static const double minLuma = 18.0;

  static Future<FrameQualityResult> ofMat(cv.Mat img) async {
    final gray = cv.Mat.empty();
    await cv.cvtColorAsync(img, dst: gray, cv.COLOR_BGR2GRAY);
    final lap = cv.Mat.empty();
    await cv.laplacianAsync(gray, cv.MatType.CV_64F, dst: lap);
    final (grayMean, _) = cv.meanStdDev(gray);
    final (_, lapStd) = cv.meanStdDev(lap);
    gray.release();
    lap.release();
    final double luma = grayMean.val1;
    final double sharpness = lapStd.val1 * lapStd.val1;
    if (luma < minLuma) {
      return FrameQualityResult(
          false, "Too dark - find some light", sharpness, luma);
    }
    if (sharpness < minSharpness) {
      return FrameQualityResult(
          false, "Frame is blurred - hold still", sharpness, luma);
    }
    return FrameQualityResult(true, null, sharpness, luma);
  }
}

class FrameQualityResult {
  const FrameQualityResult(this.ok, this.reason, this.sharpness, this.luma);

  final bool ok;
  final String? reason;
  final double sharpness;
  final double luma;
}
