// v2.1.0 research build: wired into lib/a.dart. Dart port of the v3cd fusion rules fitted on VAL by
// research/scripts/fusion_v3.py (exact parameters: research/dart/fusion_params.json).
// Inputs are each model's P(live) = softmax(logits)[1], exactly what lib/a.dart computes as p1[1], p2[1].
import 'dart:math' as math;

class FusionRules {
  /// weighted: w * p1 + (1 - w) * p2, w fitted on VAL (balanced-error at val EER, grid step 0.01).
  static const double weightS1 = 0.14;

  /// logistic: sigmoid(a * logit(p1) + b * logit(p2) + c), class-balanced IRLS fit on VAL.
  static const double a = 0.37941672437036822;
  static const double b = 0.75756541078015804;
  static const double c = -1.435272701886686;

  /// Same clip as fas_eval.lg(): p in [1e-7, 1 - 1e-7].
  static const double _eps = 1e-7;

  /// VAL-equivalent thresholds: macro val BPCER matched to the mean rule at 0.50 / 0.55.
  static const double weightedBalanced = 0.21560561400000003;
  static const double weightedStrict = 0.36294786;
  static const double logisticBalanced = 0.13449538223068627;
  static const double logisticStrict = 0.27194195033644075;

  static double _logit(double p) {
    final double q = p < _eps ? _eps : (p > 1 - _eps ? 1 - _eps : p);
    return math.log(q / (1 - q));
  }

  static double mean(double p1, double p2) => (p1 + p2) / 2;

  /// v2.2.9: equal-weight logit fusion for the v3k slot 1 + v2.10 slot 2 pair:
  /// sigmoid(0.5 * logit(p1) + 0.5 * logit(p2)). Held-out bank at 0.4: live reject 4.4%,
  /// UniData 8.0%, Axon phone replay 9.5%, CelebA-Spoof 8.6%, phone spoofs 0%.
  static double equalLogit(double p1, double p2) {
    final double z = 0.5 * _logit(p1) + 0.5 * _logit(p2);
    return 1 / (1 + math.exp(-z));
  }

  static double weighted(double p1, double p2) =>
      weightS1 * p1 + (1 - weightS1) * p2;

  static double logistic(double p1, double p2) {
    final double z = a * _logit(p1) + b * _logit(p2) + c;
    return 1 / (1 + math.exp(-z));
  }

  /// v2.2.3: Model 1 (face crop) veto. Below this P(live) Model 1 is sure it
  /// sees a screen or print, and Model 2 may not outvote it.
  /// Field test (Dec 15): a photo on a phone screen passed with Model 1 spoof on
  /// 15/15 frames and Model 2 live on 15/15. On every OPPO/Samsung spoof
  /// capture Model 1 < 0.3 on 80-100 % of frames; on live captures on 0-22 %.
  /// Held-out bank: live reject 2.5 % -> 2.9 %, print 1.3 % -> 0.6 %.
  static const double model1Veto = 0.30;

  /// Frame score used for the decision: the logistic fusion, capped by
  /// Model 1's own score when Model 1 is below [model1Veto].
  static double decide(double p1, double p2) {
    final double f = logistic(p1, p2);
    return p1 < model1Veto && p1 < f ? p1 : f;
  }
}
