import 'package:face_detection_app/database/dao/face_embeddings_dao.dart';
import 'package:face_detection_app/models/FaceData.dart';
import 'package:face_detection_app/recognition/embedding_codec.dart';
import 'package:face_detection_app/recognition/identity_decider.dart';

/// Turns database rows into galleries for the matcher.
///
/// One row is one identity. Its embedding column holds one or more samples
/// (see [EmbeddingCodec]); rows written before galleries existed are read as
/// one-sample galleries, so an existing registration keeps working without a
/// migration.
class GalleryStore {
  static List<GalleryEntry> fromRows(List<FaceData> rows) {
    final List<GalleryEntry> gallery = [];
    for (final FaceData row in rows) {
      final int? id = row.id;
      final String? encoded = row.embedding;
      final String? name = row.name;
      if (id == null || encoded == null || name == null) continue;
      final parsed = EmbeddingCodec.parseSections(encoded);
      if (parsed.samples.isEmpty) continue;
      gallery.add(GalleryEntry(
          id: id, name: name, samples: parsed.samples, relit: parsed.relit));
    }
    return gallery;
  }

  static Future<List<GalleryEntry>> load(FaceEmbeddingsDao dao) async {
    return fromRows(await dao.getAllFaces());
  }
}
