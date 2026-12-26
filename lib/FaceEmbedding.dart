import 'package:face_detection_app/recognition/relight.dart';
import 'package:face_detection_app/anti_spoof_variant.dart';
import 'package:flutter/foundation.dart';
import 'package:face_detection_app/recognition/embedding_codec.dart';
import 'package:image/image.dart' as Image;
import 'package:opencv_dart/opencv.dart' as cv;
import 'package:synchronized/synchronized.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

class FaceEmbedding {
  static final FaceEmbedding _instance = FaceEmbedding._internal();

  // Private constructor
  FaceEmbedding._internal();

  // Public access point
  static FaceEmbedding get instance => _instance;
  late Interpreter interpreter;
  late Interpreter interpreter1;
  late Interpreter interpreter2;
  bool _isInitialized = false;
  final _lock = Lock();

  Future<void> loadModel() async {
    await _lock.synchronized(() async {
      if (_isInitialized) return;
      try {
        interpreter = await Interpreter.fromAsset(kIdentityModelAsset);
        interpreter1 = await Interpreter.fromAsset(kFirstModelAsset);
        interpreter2 = await Interpreter.fromAsset(kSecondModelAsset);
        _isInitialized = true;
      } catch (e) {
        print('Failed to load model: $e');
      }
    });
  }

  /// Check if models are loaded
  bool get isReady => _isInitialized;

  /// Dispose resources
  Future<void> dispose() async {
    await _lock.synchronized(() {
      interpreter.close();
      interpreter1.close();
      interpreter2.close();
      _isInitialized = false;
    });
  }

  List<double> preprocessFrame(Image.Image image) {
    // Resize the image to 160x160 (FaceNet input size)
    image = Image.copyResize(image, width: 160, height: 160);

    // Convert image to RGB and normalize pixel values to [-1, 1]
    List<double> input = [];
    int y = 0;
    int x = 0;
    int pixel;
    double r;
    double g;
    double b;
    for (y = 0; y < image.height; y++) {
      for (x = 0; x < image.width; x++) {
        pixel = image.getPixel(x, y);
        r = (Image.getRed(pixel) / 127.5) - 1.0;
        g = (Image.getGreen(pixel) / 127.5) - 1.0;
        b = (Image.getBlue(pixel) / 127.5) - 1.0;
        input.addAll([r, g, b]);
      }
    }

    // Add batch dimension
    return input;
  }

  Future<List<double>> getFaceEmbedding(Image.Image image) async {
    if (!_isInitialized) throw Exception("Models not loaded");
    // Preprocess the frame
    List<double> input = preprocessFrame(image);

    // Prepare input tensor
    var inputTensor = input.reshape([1, 160, 160, 3]);

    // Prepare output tensor with the correct shape [1, 512]
    var outputTensor = List<double>.filled(512, 0).reshape([1, 512]);

    // Run inference
    interpreter.run(inputTensor, outputTensor);

    // Return the face embedding
    return outputTensor[0];
  }

  Float32List preprocessImage(cv.Mat image, int targetWidth, int targetHeight) {
    const IMAGE_CHANNELS = 3; // RGB channels

    // Resize the image to target dimensions
    final resizedImage = cv.Mat.empty();
    cv.resize(
      image,
      (targetWidth, targetHeight),
      dst: resizedImage,
      interpolation: cv.INTER_LINEAR,
    );

    // Convert BGR to RGB
    final rgbImage = cv.Mat.empty();
    cv.cvtColor(resizedImage, dst: rgbImage, cv.COLOR_BGR2RGB);

    // Prepare float array for normalized pixel data
    final floatArray = Float32List(targetWidth * targetHeight * IMAGE_CHANNELS);

    // Get raw pixel data (more efficient than pixel-by-pixel access)
    // final data = rgbImage.data;
    // final channels = rgbImage.channels;
    // final step = rgbImage.step;

    var index = 0;
    var i = 0;
    var j = 0;
    List<num> pixelIndex;
    for (i = 0; i < targetHeight; i++) {
      for (j = 0; j < targetWidth; j++) {
        pixelIndex = rgbImage.atPixel(i, j);
        floatArray[index++] = pixelIndex[0].toDouble(); // R
        floatArray[index++] = pixelIndex[1].toDouble(); // G
        floatArray[index++] = pixelIndex[2].toDouble(); // B
      }
    }

    // Release temporary Mats (important for memory management)
    resizedImage.release();
    // resizedImage.dispose();
    rgbImage.release();
    // rgbImage.dispose();

    return floatArray;
  }

  Future<List<double>> getDataFromModel1(
      Uint8List image, cv.Mat matImage) async {
    if (!_isInitialized) throw Exception("Models not loaded");
    // Preprocess the frame
    // final inputBuffer = Float32List(80 * 80 * 3); // 80x80 RGB image
    // for (int i = 0; i < image.length; i++) {
    //   inputBuffer[i] = image[i] / 1.0; // Normalize to [0, 1]
    // }
    final inputBuffer =
        preprocessImage(matImage, kAntiSpoofSize, kAntiSpoofSize);

    // Reshape to match the model's input shape
    var inputTensor =
        inputBuffer.reshape([1, kAntiSpoofSize, kAntiSpoofSize, 3]);

    // Prepare output tensor with the correct shape [1, 512]
    var outputTensor = List<double>.filled(3, 0).reshape([1, 3]);
    checkOutputShape(interpreter1);

    // Run inference
    interpreter1.run(inputTensor, outputTensor);

    // Return the face embedding
    return outputTensor[0];
  }

  Future<List<double>> getDataFromModel2(
      Uint8List image, cv.Mat matImage) async {
    if (!_isInitialized) throw Exception("Models not loaded");
    // Preprocess the frame
    /*final inputBuffer = Float32List(80 * 80 * 3); // 80x80 RGB image
    for (int i = 0; i < image.length; i++) {
      inputBuffer[i] = image[i] / 255.0; // Normalize to [0, 1]
    }*/

    final inputBuffer =
        preprocessImage(matImage, kAntiSpoofSize, kAntiSpoofSize);

    // Reshape to match the model's input shape
    var inputTensor =
        inputBuffer.reshape([1, kAntiSpoofSize, kAntiSpoofSize, 3]);

    // Prepare output tensor with the correct shape [1, 512]
    var outputTensor = List<double>.filled(3, 0).reshape([1, 3]);
    checkOutputShape(interpreter2);

    // Run inference
    interpreter2.run(inputTensor, outputTensor);

    // Return the face embedding
    return outputTensor[0];
  }

  void checkOutputShape(Interpreter interpreter) {
    if (!_isInitialized) throw Exception("Models not loaded");
    // Get output tensor details
    final outputTensors = interpreter.getOutputTensors();

    // Print output tensor details
    for (var tensor in outputTensors) {
      print('Output Tensor Name: ${tensor.name}');
      print('Output Tensor Shape: ${tensor.shape}');
      print('Output Tensor Type: ${tensor.type}');
    }
  }
}

class FaceEmbedding1 {
  static final FaceEmbedding1 _instance = FaceEmbedding1._internal();

  // Private constructor
  FaceEmbedding1._internal();

  // Public access point
  static FaceEmbedding1 get instance => _instance;
  late Interpreter interpreter;
  late Interpreter interpreter1;
  late Interpreter interpreter2;
  late IsolateInterpreter isolateInterpreter;
  late IsolateInterpreter isolateInterpreter1;
  late IsolateInterpreter isolateInterpreter2;
  bool _isInitialized = false;
  final _lock = Lock();

  /// Inferences running right now. dispose() waits for them: closing an
  /// interpreter while a frame was still being scored freed it under the
  /// running inference and crashed the app natively (SIGSEGV in
  /// TfLiteInterpreterInvoke / AllocateTensors, seen on device in v2.17.5).
  int _inFlight = 0;
  bool _closing = false;

  Future<void> _guarded(Future<void> Function() run) async {
    if (!_isInitialized || _closing) throw Exception("Models not loaded");
    _inFlight++;
    try {
      await run();
    } finally {
      _inFlight--;
    }
  }

  Future<void> loadModel() async {
    await _lock.synchronized(() async {
      if (_isInitialized) return;
      try {
        interpreter = await Interpreter.fromAsset(kIdentityModelAsset);
        interpreter1 = await Interpreter.fromAsset(kFirstModelAsset);
        interpreter2 = await Interpreter.fromAsset(kSecondModelAsset);
        isolateInterpreter =
            await IsolateInterpreter.create(address: interpreter.address);
        isolateInterpreter1 =
            await IsolateInterpreter.create(address: interpreter1.address);
        isolateInterpreter2 =
            await IsolateInterpreter.create(address: interpreter2.address);
        _isInitialized = true;
        // One line per process so a logcat capture states which pair ran.
        print('Anti-spoof variant $kAntiSpoofVariant: '
            '$kFirstModelName + $kSecondModelName');
      } catch (e) {
        print('Failed to load model: $e');
      }
    });
  }

  bool get isReady => _isInitialized;

  /// Dispose resources
  Future<void> dispose() async {
    await _lock.synchronized(() async {
      // Idempotent: the UI flows may release the models more than once, and
      // a failed load leaves the late interpreters unassigned.
      if (!_isInitialized) return;
      _closing = true;
      final DateTime until = DateTime.now().add(const Duration(seconds: 5));
      while (_inFlight > 0 && DateTime.now().isBefore(until)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await isolateInterpreter.close();
      await isolateInterpreter1.close();
      await isolateInterpreter2.close();
      interpreter.close();
      interpreter1.close();
      interpreter2.close();
      _isInitialized = false;
      _closing = false;
    });
  }

  Future<List<double>> getFaceEmbedding(Image.Image image) async {
    if (!_isInitialized) throw Exception("Models not loaded");
    // Convert once and share the Mat path with verification, so enrolment and
    // recognition cannot drift apart in resize filter, channel order or
    // normalisation. The previous Image-based path resized with nearest
    // neighbour while the anti-spoof path used OpenCV.
    final cv.Mat mat = cv.Mat.fromList(image.height, image.width,
        cv.MatType.CV_8UC3, image.getBytes(format: Image.Format.bgr));
    try {
      return await getFaceEmbeddingFromMat(mat);
    } finally {
      mat.release();
      mat.dispose();
    }
  }

  /// ArcFace reference landmarks for a 112x112 crop: eye on the image's
  /// left, eye on the image's right, nose tip, mouth left, mouth right.
  static const List<List<double>> arcRef = <List<double>>[
    <double>[38.2946, 51.6963],
    <double>[73.5318, 51.5014],
    <double>[56.0252, 71.7366],
    <double>[41.5493, 92.3655],
    <double>[70.7299, 92.2041],
  ];

  /// Least-squares similarity transform (rotation, uniform scale, shift)
  /// taking [src] onto [arcRef] (Umeyama). Returns the 2x3 matrix row-major.
  static List<double> similarityToRef(List<List<double>> src) {
    final int n = src.length;
    double mx = 0, my = 0, rx = 0, ry = 0;
    for (int i = 0; i < n; i++) {
      mx += src[i][0]; my += src[i][1]; rx += arcRef[i][0]; ry += arcRef[i][1];
    }
    mx /= n; my /= n; rx /= n; ry /= n;
    double a = 0, b = 0, var0 = 0;
    for (int i = 0; i < n; i++) {
      final double sx = src[i][0] - mx, sy = src[i][1] - my;
      final double dx = arcRef[i][0] - rx, dy = arcRef[i][1] - ry;
      a += sx * dx + sy * dy;
      b += sx * dy - sy * dx;
      var0 += sx * sx + sy * sy;
    }
    final double c = a / var0, s = b / var0; // scale*cos, scale*sin
    final double tx = rx - (c * mx - s * my);
    final double ty = ry - (s * mx + c * my);
    return <double>[c, -s, tx, s, c, ty];
  }

  /// Embedding of a face aligned on its five landmarks ([landmarks] in
  /// [image] pixel coordinates, ordered as [arcRef]).
  Future<List<double>> getAlignedEmbedding(
      Image.Image image, List<List<double>> landmarks) async {
    if (!_isInitialized) throw Exception("Models not loaded");
    final cv.Mat mat = cv.Mat.fromList(image.height, image.width,
        cv.MatType.CV_8UC3, image.getBytes(format: Image.Format.bgr));
    final cv.Mat m = cv.Mat.fromList(
        2, 3, cv.MatType.CV_64FC1, similarityToRef(landmarks));
    final cv.Mat warped = cv.warpAffine(mat, m, (112, 112));
    try {
      return await getFaceEmbeddingFromMat(warped);
    } finally {
      mat.release(); mat.dispose();
      m.release(); m.dispose();
      warped.release(); warped.dispose();
    }
  }

  /// The aligned embedding plus one embedding per relit copy (see Relight).
  /// Used at registration only.
  Future<({List<double> embedding, List<List<double>> relit})>
      getAlignedEmbeddingWithRelit(
          Image.Image image, List<List<double>> landmarks) async {
    if (!_isInitialized) throw Exception("Models not loaded");
    final cv.Mat mat = cv.Mat.fromList(image.height, image.width,
        cv.MatType.CV_8UC3, image.getBytes(format: Image.Format.bgr));
    final cv.Mat m = cv.Mat.fromList(
        2, 3, cv.MatType.CV_64FC1, similarityToRef(landmarks));
    final cv.Mat warped = cv.warpAffine(mat, m, (112, 112));
    try {
      final List<double> base = await getFaceEmbeddingFromMat(warped);
      final List<List<double>> relit = [];
      for (final Uint8List v in Relight.variants(Uint8List.fromList(warped.data))) {
        final cv.Mat vm = cv.Mat.fromList(112, 112, cv.MatType.CV_8UC3, v);
        try {
          relit.add(await getFaceEmbeddingFromMat(vm));
        } finally {
          vm.release(); vm.dispose();
        }
      }
      return (embedding: base, relit: relit);
    } finally {
      mat.release(); mat.dispose();
      m.release(); m.dispose();
      warped.release(); warped.dispose();
    }
  }

  /// The aligned 112x112 crop itself (RGB), for diagnostics and thumbnails.
  static Image.Image alignedCrop(Image.Image image, List<List<double>> landmarks) {
    final List<double> t = similarityToRef(landmarks);
    // inverse of [c -s tx; s c ty]
    final double c = t[0], s = t[3], det = c * c + s * s;
    final Image.Image out = Image.Image(112, 112);
    for (int v = 0; v < 112; v++) {
      for (int u = 0; u < 112; u++) {
        final double x0 = u - t[2], y0 = v - t[5];
        final double x = (c * x0 + s * y0) / det, y = (-s * x0 + c * y0) / det;
        final int xi = x.round(), yi = y.round();
        if (xi >= 0 && yi >= 0 && xi < image.width && yi < image.height) {
          out.setPixel(u, v, image.getPixel(xi, yi));
        }
      }
    }
    return out;
  }

  /// Embedding of a BGR crop, resized the way the model expects and L2
  /// normalised, so cosine similarity in the database is the dot product of
  /// what both sides actually store.
  Future<List<double>> getFaceEmbeddingFromMat(cv.Mat image) async {
    if (!_isInitialized) throw Exception("Models not loaded");
    final Float32List inputBuffer = await preprocessEmbeddingInput(image);
    final List<dynamic> inputTensor = inputBuffer.reshape([1, 112, 112, 3]);
    final List<dynamic> outputTensor =
        List<double>.filled(512, 0).reshape([1, 512]);
    await _guarded(() => isolateInterpreter.run(inputTensor, outputTensor));
    final List<double> values = (outputTensor[0] as List<dynamic>)
        .map((dynamic v) => (v as num).toDouble())
        .toList(growable: false);
    return EmbeddingCodec.normalize(values);
  }

  /// 160x160 RGB tensor in [-1, 1]: the preprocessing `face_net_512.tflite`
  /// was trained with and the one the identity thresholds were measured on.
  ///
  /// Kept separate from [preprocessImage]: the anti-spoof pair consumes 0-255
  /// values, so changing one must not silently rescale the other. Bilinear is
  /// the filter the calibration used, hence the match.
  Future<Float32List> preprocessEmbeddingInput(cv.Mat image) async {
    final cv.Mat resized = cv.Mat.empty();
    await cv.resizeAsync(
      image,
      (112, 112),
      dst: resized,
      interpolation: cv.INTER_LINEAR,
    );
    final cv.Mat rgb = cv.Mat.empty();
    await cv.cvtColorAsync(resized, dst: rgb, cv.COLOR_BGR2RGB);
    resized.release();
    final Uint8List rgbBytes = rgb.data;
    final Float32List out = Float32List(rgbBytes.length);
    for (var i = 0; i < rgbBytes.length; i++) {
      out[i] = rgbBytes[i] / 127.5 - 1.0;
    }
    rgb.release();
    return out;
  }

  Future<Float32List> preprocessImage(
      cv.Mat image, int targetWidth, int targetHeight) async {
    // Resize the image to target dimensions
    final resizedImage = cv.Mat.empty();
    await cv.resizeAsync(
      image,
      (targetWidth, targetHeight),
      dst: resizedImage,
      interpolation: cv.INTER_LINEAR,
    );

    // Convert BGR to RGB
    final rgbImage = cv.Mat.empty();
    await cv.cvtColorAsync(resizedImage, dst: rgbImage, cv.COLOR_BGR2RGB);
    resizedImage.release();

    // Mat.data is a view over native memory, not a copy: the bytes have to be
    // read before the Mat is released. Releasing first handed the models freed
    // memory, which is why on-device scores drifted away from the same crop
    // scored offline.
    final rgbBytes = rgbImage.data;
    final floatArray = Float32List(rgbBytes.length);
    for (var i = 0; i < rgbBytes.length; i++) {
      floatArray[i] = rgbBytes[i].toDouble();
    }
    rgbImage.release();

    return floatArray;
  }

  Future<List<dynamic>> getDataFromModel1(
      /*Uint8List image,*/ cv.Mat matImage) async {
    if (!_isInitialized) throw Exception("Models not loaded");
    // Preprocess the frame
    // final inputBuffer = Float32List(80 * 80 * 3); // 80x80 RGB image
    // for (int i = 0; i < image.length; i++) {
    //   inputBuffer[i] = image[i] / 1.0; // Normalize to [0, 1]
    // }
    Float32List? inputBuffer =
        await preprocessImage(matImage, kAntiSpoofSize, kAntiSpoofSize);
    matImage.release();
    // matImage.dispose();

    // Prepare output tensor with the correct shape [1, 512]
    var outputTensor = List<double>.filled(3, 0).reshape([1, 3]);

    // Reshape to match the model's input shape [1, 80, 80, 3]

    // Prepare input tensor

    outputTensor = await computeModel1(
        Model1DataInput(inputBuffer: inputBuffer, outputTensor: outputTensor));

    // Return the face embedding
    inputBuffer = null;
    return await outputTensor[0];
  }

  Future<List<dynamic>> computeModel1(Model1DataInput data) async {
    List<dynamic>? inputTensor =
        data.inputBuffer.reshape([1, kAntiSpoofSize, kAntiSpoofSize, 3]);

    checkOutputShape(interpreter1);

    // Run inference
    await _guarded(() => isolateInterpreter1.run(inputTensor!, data.outputTensor!));
    inputTensor = null;
    return data.outputTensor;
  }

  Future<List<dynamic>> getDataFromModel2(
      /*Uint8List image,*/ cv.Mat matImage) async {
    if (!_isInitialized) throw Exception("Models not loaded");
    // Preprocess the frame
    /*final inputBuffer = Float32List(80 * 80 * 3); // 80x80 RGB image
    for (int i = 0; i < image.length; i++) {
      inputBuffer[i] = image[i] / 255.0; // Normalize to [0, 1]
    }*/

    Float32List? inputBuffer =
        await preprocessImage(matImage, kAntiSpoofSize, kAntiSpoofSize);
    matImage.release();
    // matImage.dispose();
    // Reshape to match the model's input shape [1, 80, 80, 3]

    // Prepare output tensor with the correct shape [1, 512]
    var outputTensor = List<double>.filled(3, 0).reshape([1, 3]);

    outputTensor = await computeModel2(
        Model1DataInput(inputBuffer: inputBuffer, outputTensor: outputTensor));

    // Return the face embedding
    inputBuffer = null;
    return await outputTensor[0];
  }

  Future<List<dynamic>> computeModel2(Model1DataInput data) async {
    List<dynamic>? inputTensor =
        data.inputBuffer.reshape([1, kAntiSpoofSize, kAntiSpoofSize, 3]);

    checkOutputShape(interpreter2);

    // Run inference
    await _guarded(() => isolateInterpreter2.run(inputTensor!, data.outputTensor!));
    inputTensor = null;
    return data.outputTensor;
  }

  void checkOutputShape(Interpreter interpreter) {
    // Get output tensor details
    // final outputTensors = interpreter.getOutputTensors();

    // Print output tensor details
    // for (var tensor in outputTensors) {
    //   print('Output Tensor Name: ${tensor.name}');
    //   print('Output Tensor Shape: ${tensor.shape}');
    //   print('Output Tensor Type: ${tensor.type}');
    // }
  }

  void disposeModels() {
    interpreter.close();
    interpreter1.close();
    interpreter2.close();
  }
}

List<double> preprocessFrame(Image.Image image) {
  // Resize the image to 160x160 (FaceNet input size)
  image = Image.copyResize(image, width: 160, height: 160);

  // Convert image to RGB and normalize pixel values to [-1, 1]
  List<double> input = [];
  int x = 0;
  int y = 0;
  int pixel;
  double r;
  double g;
  double b;
  for (y = 0; y < image.height; y++) {
    for (x = 0; x < image.width; x++) {
      pixel = image.getPixel(x, y);
      r = (Image.getRed(pixel) / 127.5) - 1.0;
      g = (Image.getGreen(pixel) / 127.5) - 1.0;
      b = (Image.getBlue(pixel) / 127.5) - 1.0;
      input.addAll([r, g, b]);
    }
  }

  // Add batch dimension
  return input;
}

class Model1DataInput {
  final Float32List inputBuffer;
  final List<dynamic> outputTensor;

  Model1DataInput({
    required this.inputBuffer,
    required this.outputTensor,
  });
}
