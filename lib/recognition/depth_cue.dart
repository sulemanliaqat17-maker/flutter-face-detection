// v2.1.1 research: hidden passive 3D cue (no user action, nothing on screen).
//
// A flat photo or a face on a screen is a plane. Any motion of a plane
// (shift, rotation, tilt of the paper or phone) keeps the nose tip at the
// same position relative to the eyes and mouth: that position is an affine
// invariant. On a real 3D head the nose sticks out, so the smallest turn of
// the head moves it relative to the eye-mouth triangle (parallax).
//
// noseCoords() gives the nose's barycentric coordinates in the triangle
// (right eye, left eye, mouth bottom). parallax() is the spread of those
// coordinates over the decision window, and spread() of the eye distance /
// face width tells whether the face moved at all.
import 'dart:math' as math;

class DepthCue {
  /// Barycentric (u, v) of [nose] in triangle (a, b, c); null if degenerate.
  static List<double>? noseCoords(
      List<double> a, List<double> b, List<double> c, List<double> nose) {
    final double v0x = b[0] - a[0], v0y = b[1] - a[1];
    final double v1x = c[0] - a[0], v1y = c[1] - a[1];
    final double v2x = nose[0] - a[0], v2y = nose[1] - a[1];
    final double den = v0x * v1y - v1x * v0y;
    if (den.abs() < 1e-6) return null;
    final double u = (v2x * v1y - v1x * v2y) / den;
    final double v = (v0x * v2y - v2x * v0y) / den;
    return <double>[u, v];
  }

  /// Max minus min of a series (robust enough for a 10-frame window).
  static double range(List<double> xs) {
    if (xs.length < 2) return 0;
    double lo = xs.first, hi = xs.first;
    for (final double x in xs) {
      lo = math.min(lo, x);
      hi = math.max(hi, x);
    }
    return hi - lo;
  }

  /// Calibrated on the OPPO (Dec 14, v2.1.1-v2.1.2 logs). Nose range did not
  /// separate a hand-held screen photo (0.024-0.053) from live (0.049-0.104),
  /// but the head angle ML Kit reads did: yaw range + pitch range over the
  /// window was 2.0-2.2 deg for screen photos and 6.7-16.7 deg for live
  /// hand-held check-ins. A flat face cannot change its apparent head angle.
  static const double maxFlatAngleRange = 4.0;
  static const int minFrames = 8;

  /// [window] rows are [u, v, yaw, pitch] per frame.
  static bool isFlat(List<List<double>> window) {
    if (window.length < minFrames) return false;
    final double ry = range(window.map((List<double> g) => g[2]).toList());
    final double rp = range(window.map((List<double> g) => g[3]).toList());
    return ry + rp < maxFlatAngleRange;
  }
}
