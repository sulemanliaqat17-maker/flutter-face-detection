import 'embedding_codec.dart';

/// Learn-over-time templates (v2.17.2).
///
/// Registration stores [anchors] samples; they are never replaced. After a
/// check-in that passed the liveness window AND confirmed the identity with
/// the margin rule, one frame of that check-in may be appended as a learned
/// sample, so the next check-in in glasses, a cap, another light or another
/// background has seen that look before. This is how Face ID adapts.
///
/// Safety:
/// * only confirmed, live check-ins teach; a spoof or an unknown never does;
/// * the frame must still be close to the registration itself
///   ([minAnchorScore] against the anchors), so learned samples cannot drift
///   step by step towards another person;
/// * near-duplicates ([duplicateScore]) are skipped, so the slots go to new
///   looks; at most [maxLearned] learned samples, oldest replaced first.
class GalleryLearning {
  static const int anchors = 5;
  static const int maxLearned = 10;
  static const double minAnchorScore = 0.35; // ArcFace scale
  static const double duplicateScore = 0.80; // ArcFace scale

  /// Picks the frame to learn from a confirmed check-in, or null.
  /// [frames] are this check-in's probe embeddings that matched the person.
  /// The most novel frame (lowest best score to the current samples) that is
  /// still anchored to the registration is chosen.
  static List<List<double>>? learn(
      List<List<double>> samples, List<List<double>> frames) {
    if (samples.isEmpty || frames.isEmpty) return null;
    final int nAnchors = samples.length < anchors ? samples.length : anchors;
    final List<List<double>> anchorSet = samples.sublist(0, nAnchors);
    List<double>? pick;
    double pickScore = 2.0;
    for (final List<double> f in frames) {
      if (f.length != samples.first.length) continue;
      double toAnchors = -1.0, toAll = -1.0;
      for (int i = 0; i < samples.length; i++) {
        final double c = EmbeddingCodec.cosine(f, samples[i]);
        if (c > toAll) toAll = c;
        if (i < nAnchors && c > toAnchors) toAnchors = c;
      }
      if (toAnchors < minAnchorScore) continue;
      if (toAll >= duplicateScore) continue;
      if (toAll < pickScore) {
        pickScore = toAll;
        pick = f;
      }
    }
    if (pick == null) return null;
    final List<List<double>> learned = samples.sublist(nAnchors).toList();
    learned.add(pick);
    while (learned.length > maxLearned) {
      learned.removeAt(0);
    }
    return <List<double>>[...anchorSet, ...learned];
  }
}
