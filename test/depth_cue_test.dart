import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:face_detection_app/recognition/depth_cue.dart';

List<double> _affine(List<double> p, double ang, double sc, double tx, double ty, double shear) {
  final double c = math.cos(ang), s = math.sin(ang);
  final double x = p[0] + shear * p[1], y = p[1];
  return <double>[sc * (c * x - s * y) + tx, sc * (s * x + c * y) + ty];
}

void main() {
  final List<double> re = <double>[-30, 0], le = <double>[30, 0], mb = <double>[0, 60], nose = <double>[0, 35];
  test('flat face: nose coords invariant under any affine move', () {
    final List<double> base = DepthCue.noseCoords(re, le, mb, nose)!;
    for (final List<double> t in <List<double>>[
      <double>[0.3, 1.2, 50, -20, 0.1], <double>[-0.5, 0.7, -5, 9, -0.2], <double>[1.0, 2.0, 0, 0, 0.3]]) {
      List<double> m(List<double> p) => _affine(p, t[0], t[1], t[2], t[3], t[4]);
      final List<double> uv = DepthCue.noseCoords(m(re), m(le), m(mb), m(nose))!;
      expect(uv[0], closeTo(base[0], 1e-9));
      expect(uv[1], closeTo(base[1], 1e-9));
    }
  });
  test('3D head turn shifts the nose (parallax)', () {
    // nose sticks out 25 units; yaw 10 deg moves it sideways more than the eyes plane
    List<double> yaw(List<double> p, double z, double a) => <double>[p[0] * math.cos(a) + z * math.sin(a), p[1]];
    final List<double> uv0 = DepthCue.noseCoords(re, le, mb, nose)!;
    const double a = 10 * math.pi / 180;
    final List<double> uv1 = DepthCue.noseCoords(yaw(re, 0, a), yaw(le, 0, a), yaw(mb, 0, a), yaw(nose, 25, a))!;
    expect((uv1[0] - uv0[0]).abs() > 0.05, isTrue);
  });
  test('range and degenerate triangle', () {
    expect(DepthCue.range(<double>[0.1, 0.5, 0.3]), closeTo(0.4, 1e-12));
    expect(DepthCue.noseCoords(<double>[0, 0], <double>[1, 1], <double>[2, 2], <double>[1, 0]), isNull);
  });
  test('isFlat on the OPPO calibration windows', () {
    List<List<double>> win(double ru, double ry, double rp) => List<List<double>>.generate(
        10, (int i) => <double>[0.25 + ru * (i.isEven ? 0 : 1), 0.5, -1 + ry * (i.isEven ? 0 : 1), -9 + rp * (i.isEven ? 0 : 1)]);
    expect(DepthCue.isFlat(win(0.024, 1.0, 1.2)), isTrue); // screen photos
    expect(DepthCue.isFlat(win(0.025, 1.1, 0.9)), isTrue);
    expect(DepthCue.isFlat(win(0.053, 1.7, 0.5)), isTrue);
    expect(DepthCue.isFlat(win(0.049, 3.1, 4.0)), isFalse); // live
    expect(DepthCue.isFlat(win(0.060, 5.0, 1.7)), isFalse);
    expect(DepthCue.isFlat(win(0.064, 5.4, 5.3)), isFalse);
    expect(DepthCue.isFlat(win(0.020, 1.0, 1.0).sublist(0, 5)), isFalse); // too few frames
  });
}
