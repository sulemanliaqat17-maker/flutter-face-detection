import 'dart:math' as math;
import 'dart:typed_data';

/// Relit copies of an aligned 112x112 BGR face, made at registration (v2.17.8).
///
/// A person registers once, in one room. Check-ins later happen with a phone
/// torch in a dark room, under a harsh lamp, or with a light behind them, and
/// the embedding of the same face moves far enough to miss. Storing these
/// relit copies next to the registration closed most of that gap offline
/// (ROSE, 19 people): flash-in-dark 87 -> 94%, harsh lamp 90 -> 98%, glare
/// 91 -> 96% right-person, 0 wrong-person matches in every condition.
/// v2.17.9 adds a dim ceiling-light copy (the app no longer boosts camera
/// exposure): dim + overhead 86 -> 91%, overhead 91 -> 95% right-person,
/// still 0 wrong-person matches.
/// The transforms mirror the training-time `hardlight.py` ones, with fixed
/// mid-range parameters so a registration is reproducible.
class Relight {
  static const double _cx = 56, _cy = 60, _r = 40;

  static List<Uint8List> variants(Uint8List bgr) =>
      <Uint8List>[_flashDark(bgr), _lowLight(bgr), _glare(bgr), _harsh(bgr), _topDim(bgr)];

  static int _c(double v) => v < 0 ? 0 : (v > 255 ? 255 : v.round());

  static Uint8List _flashDark(Uint8List s) {
    final Uint8List o = Uint8List(s.length);
    final math.Random rnd = math.Random(11);
    for (int y = 0; y < 112; y++) {
      for (int x = 0; x < 112; x++) {
        final double d2 = (math.pow(x - _cx, 2) + math.pow(y - (_cy - 4), 2)) /
            math.pow(_r * 1.2, 2);
        final double gain = 4.5 * math.exp(-d2);
        final double spot = 150 *
            math.exp(-(math.pow(x - _cx, 2) + math.pow(y - 38, 2)) / 49.0);
        for (int ch = 0; ch < 3; ch++) {
          final int i = (y * 112 + x) * 3 + ch;
          double v = s[i] * 0.12 + s[i] * gain * 0.24 + spot;
          v *= ch == 0 ? 1.06 : (ch == 2 ? 0.92 : 1.0); // cool LED
          v = math.pow((v.clamp(0, 255)) / 255.0, 0.85) * 255;
          o[i] = _c(v + (rnd.nextDouble() - 0.5) * 14);
        }
      }
    }
    return o;
  }

  static Uint8List _lowLight(Uint8List s) {
    final Uint8List o = Uint8List(s.length);
    final math.Random rnd = math.Random(12);
    double mean = 0;
    final Float64List t = Float64List(s.length);
    for (int i = 0; i < s.length; i++) {
      t[i] = math.pow(s[i] * 0.12 / 255.0, 0.6) * 255 * 0.85;
      mean += t[i];
    }
    mean /= s.length;
    for (int i = 0; i < s.length; i++) {
      final int ch = i % 3;
      double v = (t[i] - mean) * 0.8 + mean;
      v *= ch == 0 ? 0.9 : (ch == 2 ? 1.12 : 1.0); // warm bulb
      o[i] = _c(v + (rnd.nextDouble() - 0.5) * 20);
    }
    return o;
  }

  static Uint8List _glare(Uint8List s) {
    final Uint8List o = Uint8List(s.length);
    const double lx = 104, ly = 22, core = 12;
    for (int y = 0; y < 112; y++) {
      for (int x = 0; x < 112; x++) {
        final double d = math.sqrt(math.pow(x - lx, 2) + math.pow(y - ly, 2));
        final double bloom = 255 * 2.5 * math.exp(-math.pow(d / core, 2)) +
            120 * math.exp(-d / (core * 3));
        for (int ch = 0; ch < 3; ch++) {
          final int i = (y * 112 + x) * 3 + ch;
          final double v = (s[i] * 1.6 + 20 + bloom).clamp(0, 255) * 0.78 + 0.22 * 235;
          o[i] = _c(v);
        }
      }
    }
    return o;
  }

  static double _tanh(double x) {
    final double e = math.exp(2 * x);
    return (e - 1) / (e + 1);
  }

  static Uint8List _harsh(Uint8List s) {
    final Uint8List o = Uint8List(s.length);
    for (int y = 0; y < 112; y++) {
      for (int x = 0; x < 112; x++) {
        final double proj = ((x - _cx) * 0.94 - (y - _cy) * 0.34) / _r;
        final double g = (0.25 + 1.2 * (1 + _tanh(proj * 2.2))).clamp(0.12, 2.6);
        for (int ch = 0; ch < 3; ch++) {
          final int i = (y * 112 + x) * 3 + ch;
          o[i] = _c(s[i] * g);
        }
      }
    }
    return o;
  }

  /// Dim room, light from the ceiling: face about 1 EV darker, forehead lit,
  /// eye sockets and lower face in shade, flatter contrast.
  static Uint8List _topDim(Uint8List s) {
    final Float64List t = Float64List(s.length);
    double mean = 0;
    for (int y = 0; y < 112; y++) {
      final double g = (1.15 - 0.9 * (y - 20) / 92).clamp(0.35, 1.15);
      for (int x = 0; x < 112; x++) {
        final double eyes = 1 -
            0.35 * math.exp(-(math.pow(x - 38, 2) + math.pow(y - 52, 2)) / 90) -
            0.35 * math.exp(-(math.pow(x - 74, 2) + math.pow(y - 52, 2)) / 90);
        for (int ch = 0; ch < 3; ch++) {
          final int i = (y * 112 + x) * 3 + ch;
          final double v = s[i] * g * eyes;
          final double lin = (math.pow(v / 255.0, 2.2) * 0.5).clamp(0.0, 1.0);
          t[i] = math.pow(lin, 1 / 2.2) * 255;
          mean += t[i];
        }
      }
    }
    mean /= s.length;
    final Uint8List o = Uint8List(s.length);
    for (int i = 0; i < s.length; i++) {
      o[i] = _c((t[i] - mean) * 0.85 + mean);
    }
    return o;
  }
}
