// v2.1.4 research: hidden planar-motion check on ML Kit face contours.
//
// A photo or a screen is a plane. However it is shaken, tilted or turned in
// front of the camera, every point on it moves by one homography (a plane
// seen from any viewpoint). A real head is not a plane: when the head or the
// phone turns, the nose, the eye sockets and the face outline move by
// different amounts, so no single homography fits all ~100 contour points.
//
// motion = how far the points moved beyond a plain 2D shift/rotate/scale.
// planarResidual = what is left after the best homography: ~ML Kit noise for
// a plane, larger for a 3D head that turned.
import 'dart:math' as math;

class PlanarFit {
  const PlanarFit(this.motion, this.planarResidual);
  final double motion;
  final double planarResidual;
}

class PlanarCheck {
  /// RMS of [b] minus the best similarity transform of [a], over [scale].
  static double similarityResidual(List<List<double>> a, List<List<double>> b, double scale) {
    final int n = a.length;
    double ax = 0, ay = 0, bx = 0, by = 0;
    for (int i = 0; i < n; i++) { ax += a[i][0]; ay += a[i][1]; bx += b[i][0]; by += b[i][1]; }
    ax /= n; ay /= n; bx /= n; by /= n;
    double sxx = 0, sxy = 0, na = 0;
    for (int i = 0; i < n; i++) {
      final double px = a[i][0] - ax, py = a[i][1] - ay, qx = b[i][0] - bx, qy = b[i][1] - by;
      sxx += px * qx + py * qy;
      sxy += px * qy - py * qx;
      na += px * px + py * py;
    }
    if (na < 1e-9) return 0;
    final double c = sxx / na, s = sxy / na;
    double e = 0;
    for (int i = 0; i < n; i++) {
      final double px = a[i][0] - ax, py = a[i][1] - ay;
      final double dx = c * px - s * py + bx - b[i][0];
      final double dy = s * px + c * py + by - b[i][1];
      e += dx * dx + dy * dy;
    }
    return math.sqrt(e / n) / scale;
  }

  /// RMS of [b] minus the best homography of [a] (normalized DLT), over [scale].
  static double homographyResidual(List<List<double>> a, List<List<double>> b, double scale) {
    final int n = a.length;
    if (n < 5) return 0;
    List<double> norm(List<List<double>> p) {
      double mx = 0, my = 0;
      for (final List<double> q in p) { mx += q[0]; my += q[1]; }
      mx /= n; my /= n;
      double d = 0;
      for (final List<double> q in p) { d += math.sqrt((q[0] - mx) * (q[0] - mx) + (q[1] - my) * (q[1] - my)); }
      d /= n;
      final double k = d < 1e-9 ? 1 : math.sqrt2 / d;
      return <double>[mx, my, k];
    }
    final List<double> ta = norm(a), tb = norm(b);
    // Normal equations for h (8 unknowns, h33 = 1).
    final List<List<double>> m = List<List<double>>.generate(8, (_) => List<double>.filled(9, 0));
    void addRow(List<double> r, double rhs) {
      for (int i = 0; i < 8; i++) {
        for (int j = 0; j < 8; j++) { m[i][j] += r[i] * r[j]; }
        m[i][8] += r[i] * rhs;
      }
    }
    for (int i = 0; i < n; i++) {
      final double x = (a[i][0] - ta[0]) * ta[2], y = (a[i][1] - ta[1]) * ta[2];
      final double u = (b[i][0] - tb[0]) * tb[2], v = (b[i][1] - tb[1]) * tb[2];
      addRow(<double>[x, y, 1, 0, 0, 0, -u * x, -u * y], u);
      addRow(<double>[0, 0, 0, x, y, 1, -v * x, -v * y], v);
    }
    // Gaussian elimination with partial pivoting.
    for (int c = 0; c < 8; c++) {
      int p = c;
      for (int r = c + 1; r < 8; r++) { if (m[r][c].abs() > m[p][c].abs()) p = r; }
      final List<double> t = m[c]; m[c] = m[p]; m[p] = t;
      if (m[c][c].abs() < 1e-12) return 0;
      for (int r = 0; r < 8; r++) {
        if (r == c) continue;
        final double f = m[r][c] / m[c][c];
        for (int k = c; k < 9; k++) { m[r][k] -= f * m[c][k]; }
      }
    }
    final List<double> h = List<double>.generate(8, (int i) => m[i][8] / m[i][i]);
    double e = 0;
    for (int i = 0; i < n; i++) {
      final double x = (a[i][0] - ta[0]) * ta[2], y = (a[i][1] - ta[1]) * ta[2];
      final double w = h[6] * x + h[7] * y + 1;
      final double u = (h[0] * x + h[1] * y + h[2]) / w, v = (h[3] * x + h[4] * y + h[5]) / w;
      final double ux = u / tb[2] + tb[0], vy = v / tb[2] + tb[1];
      final double dx = ux - b[i][0], dy = vy - b[i][1];
      e += dx * dx + dy * dy;
    }
    return math.sqrt(e / n) / scale;
  }

  static PlanarFit fit(List<List<double>> a, List<List<double>> b, double scale) =>
      PlanarFit(similarityResidual(a, b, scale), homographyResidual(a, b, scale));

  /// A frame counts only if the face moved (beyond 2D shift/rotate/scale) by
  /// at least [minMotion] of the face width. A plane is explained by one
  /// homography (residual ~0); a 3D head leaves a residual close to the
  /// motion itself (synthetic: 0.98x). ML Kit jitter also leaves residual ~
  /// motion, so noise reads as 3D: the check never blocks a still person.
  static const double minMotion = 0.02;
  static const double maxPlanarRatio = 0.4;

  /// 1 = moved like a plane, -1 = moved like a 3D head, 0 = too little motion.
  static int classify(PlanarFit f) {
    if (f.motion < minMotion) return 0;
    return f.planarResidual < maxPlanarRatio * f.motion ? 1 : -1;
  }

  /// Flat only with clear evidence: at least 3 plane-like moving frames and
  /// more than twice as many as 3D-like ones.
  static bool isFlat(int planarFrames, int solidFrames) =>
      planarFrames >= 3 && planarFrames > 2 * solidFrames;
}
