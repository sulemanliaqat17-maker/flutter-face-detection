import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:face_detection_app/recognition/fusion_rules.dart';
import 'package:face_detection_app/ui/app_state.dart';

void main() {
  test('logistic fusion matches the Python fixture exactly', () {
    final Map<String, dynamic> d = jsonDecode(
        File('test/fixtures/fusion_scores.json').readAsStringSync()) as Map<String, dynamic>;
    final List<dynamic> p1 = d['p1'] as List, p2 = d['p2'] as List, lg = d['logistic'] as List;
    expect(p1.length, 200);
    for (int i = 0; i < p1.length; i++) {
      expect(FusionRules.logistic((p1[i] as num).toDouble(), (p2[i] as num).toDouble()),
          closeTo((lg[i] as num).toDouble(), 1e-9));
    }
  });
  test('v2.2.0 thresholds (v3i pair, chosen on held-out phone data)', () {
    expect(kBalancedThreshold, closeTo(0.35, 1e-9));
    expect(kStrictThreshold, closeTo(0.45, 1e-9));
    expect(kStrictThreshold > kBalancedThreshold, isTrue);
  });
  test('logistic is monotone in both model scores', () {
    expect(FusionRules.logistic(0.9, 0.5) > FusionRules.logistic(0.5, 0.5), isTrue);
    expect(FusionRules.logistic(0.5, 0.9) > FusionRules.logistic(0.5, 0.5), isTrue);
  });

  test('Model 1 veto: phone-screen photo with Model 2 fooled is rejected', () {
    // Field video: Model 1 spoof, Model 2 live -> must not pass.
    expect(FusionRules.decide(0.10, 0.99) < 0.4, isTrue);
    expect(FusionRules.logistic(0.10, 0.99) >= 0.4, isTrue);
  });

  test('Model 1 veto leaves confident live frames unchanged', () {
    expect(FusionRules.decide(0.95, 0.95), FusionRules.logistic(0.95, 0.95));
    expect(FusionRules.decide(0.35, 0.99), FusionRules.logistic(0.35, 0.99));
  });

  test('equalLogit: v2.10 slot 2 confident spoof blocks a confident slot 1 live', () {
    expect(FusionRules.equalLogit(0.95, 0.01) < 0.4, isTrue);
    expect(FusionRules.equalLogit(0.9, 0.9), closeTo(0.9, 1e-9));
    expect(FusionRules.equalLogit(0.5, 0.5), closeTo(0.5, 1e-9));
  });
}
