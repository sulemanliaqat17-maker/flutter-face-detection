// v2.1.5 research: screen-colour reflection probe.
//
// While the check-in screen is open its overlay slowly alternates between a
// soft blue and a soft amber of similar brightness. A real face a few
// centimetres from the screen reflects that light: its chroma (U = blue-ness,
// V = red-ness) follows the overlay. A phone or laptop screen held up to the
// camera makes its own light and reflects very little. The face is compared
// with the frame border so the camera's white balance cancels out.

class ChromaSample {
  const ChromaSample(this.faceU, this.faceV, this.edgeU, this.edgeV);
  final double faceU, faceV, edgeU, edgeV;
  double get du => faceU - edgeU;
  double get dv => faceV - edgeV;
}

class ColorProbe {
  /// Mean U/V of the centre box (middle 40% of both sides, where the oval
  /// puts the face; rotation does not move the centre) and of the outer 12%
  /// ring of an NV21 buffer (Y plane, then interleaved V,U at half size).
  static ChromaSample? sampleNv21(List<int> bytes, int width, int height, int stride) {
    final int uvBase = stride * height;
    if (bytes.length < uvBase + stride * (height ~/ 2)) return null;
    double fu = 0, fv = 0, eu = 0, ev = 0;
    int fn = 0, en = 0;
    final int cw = width ~/ 2, ch = height ~/ 2;
    for (int y = 0; y < ch; y += 4) {
      for (int x = 0; x < cw; x += 4) {
        final int i = uvBase + y * stride + 2 * x;
        final int v = bytes[i], u = bytes[i + 1];
        final double rx = x / cw, ry = y / ch;
        if (rx > 0.30 && rx < 0.70 && ry > 0.30 && ry < 0.70) {
          fu += u; fv += v; fn++;
        } else if (rx < 0.12 || rx > 0.88 || ry < 0.12 || ry > 0.88) {
          eu += u; ev += v; en++;
        }
      }
    }
    if (fn == 0 || en == 0) return null;
    return ChromaSample(fu / fn, fv / fn, eu / en, ev / en);
  }

  /// Reflection score: how much the face's chroma, relative to the border,
  /// follows the overlay. Blue overlay raises U and lowers V; amber the
  /// opposite. Positive = reflects like a real face. Null if either phase
  /// has fewer than [minPerPhase] samples.
  static double? score(List<ChromaSample> blue, List<ChromaSample> amber, {int minPerPhase = 6}) {
    if (blue.length < minPerPhase || amber.length < minPerPhase) return null;
    double m(List<ChromaSample> s, double Function(ChromaSample) f) =>
        s.map(f).reduce((double a, double b) => a + b) / s.length;
    final double dU = m(blue, (ChromaSample s) => s.du) - m(amber, (ChromaSample s) => s.du);
    final double dV = m(amber, (ChromaSample s) => s.dv) - m(blue, (ChromaSample s) => s.dv);
    return dU + dV;
  }
}
