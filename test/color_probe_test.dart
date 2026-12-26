import 'package:flutter_test/flutter_test.dart';
import 'package:face_detection_app/recognition/color_probe.dart';

List<int> nv21(int w, int h, int faceU, int faceV, int edgeU, int edgeV) {
  final List<int> b = List<int>.filled(w * h + w * (h ~/ 2), 0);
  for (int y = 0; y < h ~/ 2; y++) {
    for (int x = 0; x < w ~/ 2; x++) {
      final double rx = x / (w / 2), ry = y / (h / 2);
      final bool face = rx > 0.3 && rx < 0.7 && ry > 0.3 && ry < 0.7;
      final int i = w * h + y * w + 2 * x;
      b[i] = face ? faceV : edgeV;
      b[i + 1] = face ? faceU : edgeU;
    }
  }
  return b;
}

void main() {
  test('sampleNv21 reads face and edge chroma', () {
    final ChromaSample s = ColorProbe.sampleNv21(nv21(160, 120, 140, 120, 128, 128), 160, 120, 160)!;
    expect(s.faceU, closeTo(140, 1e-9));
    expect(s.faceV, closeTo(120, 1e-9));
    expect(s.du, closeTo(12, 1e-9));
    expect(s.dv, closeTo(-8, 1e-9));
  });
  test('short buffer returns null', () {
    expect(ColorProbe.sampleNv21(List<int>.filled(100, 0), 160, 120, 160), isNull);
  });
  test('reflecting face scores positive, screen ~0', () {
    final List<ChromaSample> blue = List<ChromaSample>.filled(8, const ChromaSample(134, 124, 128, 128));
    final List<ChromaSample> amber = List<ChromaSample>.filled(8, const ChromaSample(124, 134, 128, 128));
    expect(ColorProbe.score(blue, amber)!, closeTo(20, 1e-9));
    final List<ChromaSample> flat = List<ChromaSample>.filled(8, const ChromaSample(128, 128, 128, 128));
    expect(ColorProbe.score(flat, flat)!, closeTo(0, 1e-9));
    expect(ColorProbe.score(blue.sublist(0, 3), amber), isNull);
  });
}
