import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:face_detection_app/recognition/planar_check.dart';

// A crude 3D face: outline ring at depth 0, nose points sticking out.
List<List<double>> face3d() {
  final List<List<double>> p = <List<double>>[];
  for (int i = 0; i < 36; i++) {
    final double a = 2 * math.pi * i / 36;
    p.add(<double>[60 * math.sin(a), 80 * math.cos(a), -20]);
  }
  for (int i = 0; i < 10; i++) { p.add(<double>[-25.0 + 5 * i, -15, 0]); p.add(<double>[-25.0 + 5 * i, 35, 5]); }
  for (int i = 0; i < 6; i++) { p.add(<double>[0, -10.0 + 8 * i, 15.0 + 5 * i]); }
  return p;
}

List<List<double>> project(List<List<double>> pts, double yaw, double pitch, double dist, {bool flat = false}) {
  final double cy = math.cos(yaw), sy = math.sin(yaw), cp = math.cos(pitch), sp = math.sin(pitch);
  return pts.map((List<double> q) {
    final double z0 = flat ? 0 : q[2];
    final double x1 = cy * q[0] + sy * z0, z1 = -sy * q[0] + cy * z0;
    final double y2 = cp * q[1] - sp * z1, z2 = sp * q[1] + cp * z1;
    final double f = 500 / (dist + z2);
    return <double>[240 + f * x1, 320 + f * y2];
  }).toList();
}

void main() {
  final List<List<double>> f = face3d();
  test('flat photo tilted and turned: homography explains it', () {
    final PlanarFit r = PlanarCheck.fit(project(f, 0, 0, 400, flat: true), project(f, 0.35, -0.2, 380, flat: true), 60);
    expect(r.motion > 0.01, isTrue);
    expect(r.planarResidual < 1e-6, isTrue);
  });
  test('real 3D head turned: homography leaves a residual', () {
    final PlanarFit r = PlanarCheck.fit(project(f, 0, 0, 400), project(f, 0.15, 0.05, 400), 60);
    expect(r.planarResidual > 0.01, isTrue);
  });
  test('no motion: both zero', () {
    final PlanarFit r = PlanarCheck.fit(project(f, 0, 0, 400), project(f, 0, 0, 400), 60);
    expect(r.motion < 1e-9 && r.planarResidual < 1e-6, isTrue);
  });
  test('classify and isFlat', () {
    expect(PlanarCheck.classify(const PlanarFit(0.01, 0.0)), 0); // still: no say
    expect(PlanarCheck.classify(const PlanarFit(0.04, 0.002)), 1); // shaken photo
    expect(PlanarCheck.classify(const PlanarFit(0.025, 0.024)), -1); // live turn
    expect(PlanarCheck.isFlat(3, 2), isFalse);
    expect(PlanarCheck.isFlat(4, 1), isTrue);
    expect(PlanarCheck.isFlat(2, 0), isFalse);
    expect(PlanarCheck.isFlat(0, 0), isFalse); // still person never blocked
  });
}
