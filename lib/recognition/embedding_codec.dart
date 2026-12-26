import 'dart:math' as math;

/// Storage and comparison of face-embedding galleries.
///
/// A registered identity is a gallery of embeddings, not a single vector:
/// one sample cannot cover glasses on/off, a beard, a hairstyle change or a
/// different room. Rows written before galleries existed hold one vector as a
/// comma-separated string; the format below keeps them readable and appends
/// further samples after `|`, so no database migration is needed and an
/// existing registration keeps working.
class EmbeddingCodec {
  /// Separates the samples of one identity.
  static const String sampleSeparator = '|';

  /// Separates the two values of one sample inside a gallery row.
  static const String _valueSeparator = ',';

  /// Parses a stored row into its samples. Always returns at least one entry
  /// when the text holds any numbers, so a legacy single-vector row is a
  /// one-sample gallery.
  static List<List<double>> parseSamples(String encoded) {
    final List<List<double>> samples = [];
    for (final String part
        in encoded.replaceAll(sectionSeparator, sampleSeparator).split(sampleSeparator)) {
      final List<double> sample = _parseVector(part);
      if (sample.isNotEmpty) samples.add(sample);
    }
    return samples;
  }

  /// First sample of a row, for callers that expect a single vector.
  static List<double> parse(String encoded) {
    final List<List<double>> samples = parseSamples(encoded);
    if (samples.isEmpty) {
      throw const FormatException('Embedding row holds no numbers');
    }
    return samples.first;
  }

  static List<double> _parseVector(String part) {
    final List<double> values = [];
    for (final String token in part.split(_valueSeparator)) {
      final String trimmed = token.trim();
      if (trimmed.isEmpty) continue;
      final double? value = double.tryParse(trimmed);
      if (value == null) continue;
      values.add(value);
    }
    return values;
  }

  /// Separates the sections of a v2.17.8 row: registration samples, relit
  /// copies of them (see Relight), then samples learned from check-ins.
  /// Rows without it are read as before: everything is a sample.
  static const String sectionSeparator = '#';

  static ({List<List<double>> samples, List<List<double>> relit}) parseSections(
      String encoded) {
    if (!encoded.contains(sectionSeparator)) {
      return (samples: parseSamples(encoded), relit: const <List<double>>[]);
    }
    final List<String> parts = encoded.split(sectionSeparator);
    List<List<double>> read(String t) =>
        t.isEmpty ? <List<double>>[] : parseSamples(t);
    return (
      samples: <List<double>>[
        ...read(parts[0]),
        if (parts.length > 2) ...read(parts[2]),
      ],
      relit: parts.length > 1 ? read(parts[1]) : const <List<double>>[],
    );
  }

  /// [samples] = registration anchors followed by learned samples, exactly as
  /// GalleryLearning keeps them; the first [anchors] are written before the
  /// relit section and the rest after it.
  static String encodeSections(List<List<double>> samples,
      List<List<double>> relit, {int anchors = 5}) {
    if (relit.isEmpty) return encode(samples);
    final int a = samples.length < anchors ? samples.length : anchors;
    return '${encode(samples.sublist(0, a))}$sectionSeparator'
        '${encode(relit)}$sectionSeparator${encode(samples.sublist(a))}';
  }

  static String encode(List<List<double>> samples) {
    return samples
        .map((List<double> s) => s.join(_valueSeparator))
        .join(sampleSeparator);
  }

  /// L2 normalisation. Cosine similarity of unnormalised vectors is the same
  /// number, but normalising once at the source keeps galleries comparable
  /// when a sample is later blended into a centroid.
  static List<double> normalize(List<double> vector) {
    double sum = 0.0;
    for (final double v in vector) {
      sum += v * v;
    }
    final double norm = math.sqrt(sum);
    if (norm == 0.0) return List<double>.filled(vector.length, 0.0);
    return List<double>.generate(vector.length, (int i) => vector[i] / norm,
        growable: false);
  }

  /// Cosine similarity in [-1, 1]. Returns -1 for a zero vector so a failed
  /// inference can never match anything.
  static double cosine(List<double> a, List<double> b) {
    if (a.length != b.length) {
      throw ArgumentError('Embedding lengths differ: ${a.length} vs ${b.length}');
    }
    double dot = 0.0;
    double na = 0.0;
    double nb = 0.0;
    for (int i = 0; i < a.length; i++) {
      dot += a[i] * b[i];
      na += a[i] * a[i];
      nb += b[i] * b[i];
    }
    if (na == 0.0 || nb == 0.0) return -1.0;
    return dot / (math.sqrt(na) * math.sqrt(nb));
  }

  /// Mean vector of a gallery, renormalised. Used only as an extra probe in
  /// matching; max-over-samples stays the primary rule because a centroid
  /// washes out a single unusual appearance (glasses) instead of matching it.
  static List<double> centroid(List<List<double>> samples) {
    if (samples.isEmpty) return const <double>[];
    final List<double> sum = List<double>.filled(samples.first.length, 0.0);
    for (final List<double> sample in samples) {
      for (int i = 0; i < sample.length; i++) {
        sum[i] += sample[i];
      }
    }
    return normalize(sum);
  }

  /// Number of samples in a stored row, for diagnostics.
  static int sampleCount(String encoded) => parseSamples(encoded).length;
}
