import 'package:drift/drift.dart';
import 'package:face_detection_app/database/my_database.dart';
import 'package:face_detection_app/models/FaceData.dart';
import 'package:face_detection_app/recognition/embedding_codec.dart';
import 'package:face_detection_app/utils/utils.dart';

import '../tables/face_embeddings_table.dart';

part 'face_embeddings_dao.g.dart';

@DriftAccessor(tables: [FaceEmbeddingsTable])
class FaceEmbeddingsDao extends DatabaseAccessor<MyDatabase>
    with _$FaceEmbeddingsDaoMixin
    implements IFaceEmbeddingsTableTable {
  FaceEmbeddingsDao(super.db);

  @override
  Future<void> deleteAll() {
    return (delete(faceEmbeddingsTable)).go();
  }

  // Insert face data
  @override
  Future<int> insertFace(String name, List<double> embedding, int faceHeight,
      int faceWidth, Uint8List faceBytes) {
    return insertIdentity(name, [embedding], faceHeight, faceWidth, faceBytes);
  }

  /// Registers one identity with every sample captured for it.
  ///
  /// The samples share a row, so an identity keeps a single database id and
  /// cannot be duplicated by registering the same person again under another
  /// angle. [faceBytes] is the thumbnail shown at verification time.
  Future<int> insertIdentity(String name, List<List<double>> samples,
      int faceHeight, int faceWidth, Uint8List faceBytes,
      {List<List<double>> relit = const <List<double>>[]}) async {
    return into(faceEmbeddingsTable).insert(FaceEmbeddingsTableCompanion(
      name: Value(name),
      embedding: Value(EmbeddingCodec.encodeSections(samples, relit)),
      faceHeight: Value(faceHeight),
      faceWidth: Value(faceWidth),
      faceBytes: Value(faceBytes),
    ));
  }

  /// Replaces every sample of one identity (registration samples first, then
  /// samples learned from confirmed check-ins). See GalleryLearning.
  Future<int> updateSamples(int id, List<List<double>> samples,
      {List<List<double>> relit = const <List<double>>[]}) {
    return (update(faceEmbeddingsTable)..where((tbl) => tbl.id.equals(id)))
        .write(FaceEmbeddingsTableCompanion(
      embedding: Value(EmbeddingCodec.encodeSections(samples, relit)),
    ));
  }

  // Get all faces
  @override
  Future<List<FaceData>> getAllFaces() => select(faceEmbeddingsTable).get();

  // Delete a face
  @override
  Future<int> deleteFace(int id) =>
      (delete(faceEmbeddingsTable)..where((tbl) => tbl.id.equals(id))).go();

  // Update face embedding
  @override
  Future<int> updateFace(int id, List<double> newEmbedding) async {
    return (update(faceEmbeddingsTable)..where((tbl) => tbl.id.equals(id)))
        .write(FaceEmbeddingsTableCompanion(
      embedding: Value(Utils.embeddingToString(newEmbedding)),
    ));
  }
}

abstract class IFaceEmbeddingsTableTable {
  Future<int> insertFace(String name, List<double> embedding, int faceHeight, int faceWidth, Uint8List faceBytes);
  Future<List<FaceData>> getAllFaces();
  Future<int> deleteFace(int id);
  Future<int> updateFace(int id, List<double> newEmbedding);
  Future<void> deleteAll();
}
