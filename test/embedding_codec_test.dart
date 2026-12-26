import 'package:face_detection_app/recognition/embedding_codec.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('EmbeddingCodec', () {
    test('reads a legacy single-vector row as a one-sample gallery', () {
      final List<List<double>> samples =
          EmbeddingCodec.parseSamples('0.1,0.2,-0.3');
      expect(samples, hasLength(1));
      expect(samples.first, [0.1, 0.2, -0.3]);
      expect(EmbeddingCodec.sampleCount('0.1,0.2,-0.3'), 1);
    });

    test('round-trips a multi-sample gallery', () {
      final List<List<double>> gallery = [
        [0.1, 0.2],
        [0.3, -0.4],
        [1.0, 0.0],
      ];
      final String encoded = EmbeddingCodec.encode(gallery);
      expect(EmbeddingCodec.parseSamples(encoded), gallery);
    });

    test('parse returns the first sample of a gallery', () {
      final String encoded = EmbeddingCodec.encode([
        [1.0, 2.0],
        [3.0, 4.0],
      ]);
      expect(EmbeddingCodec.parse(encoded), [1.0, 2.0]);
    });

    test('normalize gives unit length and leaves a zero vector alone', () {
      final List<double> unit = EmbeddingCodec.normalize([3.0, 4.0]);
      expect(unit[0], closeTo(0.6, 1e-9));
      expect(unit[1], closeTo(0.8, 1e-9));
      expect(EmbeddingCodec.normalize([0.0, 0.0]), [0.0, 0.0]);
    });

    test('cosine is 1 for identical, -1 for opposite, -1 for zero', () {
      expect(EmbeddingCodec.cosine([1.0, 0.0], [1.0, 0.0]), closeTo(1.0, 1e-9));
      expect(
          EmbeddingCodec.cosine([1.0, 0.0], [-1.0, 0.0]), closeTo(-1.0, 1e-9));
      expect(EmbeddingCodec.cosine([0.0, 0.0], [1.0, 0.0]), -1.0);
    });

    test('cosine rejects mismatched dimensions instead of guessing', () {
      expect(() => EmbeddingCodec.cosine([1.0], [1.0, 2.0]), throwsArgumentError);
    });

    test('centroid of identical vectors is that vector', () {
      final List<double> c = EmbeddingCodec.centroid([
        [1.0, 0.0],
        [1.0, 0.0],
      ]);
      expect(c[0], closeTo(1.0, 1e-9));
      expect(c[1], closeTo(0.0, 1e-9));
    });
  });
}
