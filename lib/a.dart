import 'dart:math' as math;
import 'package:face_detection_app/recognition/fusion_rules.dart';
import 'package:face_detection_app/recognition/depth_cue.dart';
import 'package:face_detection_app/recognition/planar_check.dart';
import 'package:face_detection_app/recognition/color_probe.dart';
import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:camera/camera.dart';
import 'package:face_detection_app/FaceEmbedding.dart';
import 'package:face_detection_app/anti_spoof_variant.dart';
import 'package:face_detection_app/models/FaceData.dart';
import 'package:face_detection_app/recognition/camera_state.dart';
import 'package:face_detection_app/recognition/face_session.dart';
import 'package:face_detection_app/recognition/face_tracker.dart';
import 'package:face_detection_app/recognition/gallery_store.dart';
import 'package:face_detection_app/recognition/gallery_learning.dart';
import 'package:face_detection_app/recognition/face_align.dart';
import 'package:face_detection_app/recognition/identity_decider.dart';
import 'package:face_detection_app/recognition/session_counters.dart';
import 'package:face_detection_app/recognition/verification_flow.dart';
import 'package:face_detection_app/sample_saver.dart';
import 'package:face_detection_app/utils/app_dialogs.dart';
import 'package:face_detection_app/utils/camera_decode.dart';
import 'package:face_detection_app/utils/frame_quality.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image/image.dart' as Image;
import 'package:opencv_dart/opencv.dart' as cv;
import 'package:timer_count_down/timer_controller.dart';
import 'package:timer_count_down/timer_count_down.dart';

import '../../providers/api_face_detector_notifier.dart';
import 'package:face_detection_app/ui/app_state.dart';
import 'package:face_detection_app/ui/theme.dart';
import 'package:face_detection_app/ui/widgets.dart';

class CameraScreen7a extends ConsumerStatefulWidget {
  final List<CameraDescription> cameras;
  final String name;

  CameraScreen7a({required this.cameras, required this.name});

  @override
  _CameraScreen7aState createState() => _CameraScreen7aState();
}

class _CameraScreen7aState extends ConsumerState<CameraScreen7a>
    with WidgetsBindingObserver {
  CameraController? _controller;
  late Future<void> _initializeControllerFuture;
  bool isProcessing = false;
  int iteration = 0;
  bool isStartedStreaming = false;
  final CountdownController _countdownController =
      CountdownController(autoStart: true);
  bool countdownHide = true;

  /// The face oval, set by [OvalCameraLayout] during layout.
  final ValueNotifier<Rect> _oval = ValueNotifier<Rect>(Rect.zero);

  Size? size;
  double aspectRatio = 0.0;
  List<Face>? faces = [];
  List<double>? faceEmbedding = [];
  List<dynamic>? outputModel1 = [];
  List<dynamic>? resultModel1 = [];
  List<dynamic>? outputModel2 = [];
  List<dynamic>? resultModel2 = [];
  List<double>? prediction = [];
  Image.Image? croppedImage;
  Image.Image? embeddingCrop;
  InputImage? inputImage;
  Face? face;
  Uint8List? image = null;

  // Distance guidance state
  String distanceMessage = "";
  Color distanceColor = Colors.red;

  // Face-size (distance) thresholds as a fraction of the full frame area.
  // Tune these using the debug print in _processImage.
  static const double _minFaceAreaRatio = 0.045; // below => face too far (small faces read as fake and don't match)
  static const double _maxFaceAreaRatio = 0.24; // v2.2.6: 0.33 -> 0.24. Held-out bank: live with face >65% of frame width rejected 40%, 25-45% only 1%. Also forces a close-held phone back so its edges show.
  // Head angle the models are trained for. Outside it (phone held far below
  // the chin, lying back, face turned away) the frame is not scored: the user
  // is asked to hold the phone at eye level instead of being judged on it.
  static const double _maxPitchDeg = 30.0;
  static const double _maxYawDeg = 40.0;
  // A capture problem must last this many frames in a row before a frame is
  // refused; one wobble or glance must not restart the scan.
  static const int _gateFramesNeeded = 3;
  int _gateStreak = 0;
  // Phone tilt: up to this the face is straightened before scoring (eyes
  // levelled in the decoder); beyond it the user is asked to hold it upright.
  static const double _maxRollDeg = 50.0;
  static const double _minLevelDeg = 4.0;
  // Eyes covered (hands) or shut: ML Kit's open-eye probability on both eyes.
  static const double _minEyeOpen = 0.12;
  // Frames collected before a verdict is made, and how many of them must be
  // real. A single blurry frame must not block a genuine employee, while an
  // attack has to fool the majority of the window to get through.
  static const int _decisionFrames = 10;
  // Per-frame live threshold, applied to the mean of the two models' p(real).
  // Picked on the held-out validation split of the A/B fine-tune, not on the
  // phone: that split gives APCER 0.114 / BPCER 0.072, against 0.188 / 0.145
  // for the previous pair at its own best threshold. The two models are still
  // the only decision makers.
  // b272 pair (MobileNetV3-Large x2: ROSE-Youtu + 6 phones' live captures,
  // hand-labelled OPPO F17 history, high-res screen replays, phone-styled
  // faces). 0.40 on held-out data, per 10-frame attempt: BPCER 10.9%,
  // ACER 9.65%; high-res screen 0%, masks 0%, print 0.35%, phone/monitor
  // screens 1.7%, laptop LCD 3.1%, worst-case (CelebA-Spoof mix) 8.4%.
  // Balanced 0.40 / Strict 0.60, chosen in Settings (lib/ui/app_state.dart).
  double get _liveThreshold => ref.read(settingsProvider).liveThreshold;
  // Shown above the per-model scores and stamped into saved sample names, so a
  // screenshot says which build and which packaged models produced it.
  static const String _buildId = kResearchBuild ? "b2161r" : "b2161";
  static const String _buildTag =
      kResearchBuild ? "$_buildId research" : "$_buildId mnv3-oppo-multiperson";
  // Anti-spoof crop padding, as a fraction of the detector box. Training crops
  // (training/tools/build_corpus.py, extract_frames.py) use 0.20 / 0.30, so the
  // app has to use the same view. Per-frame rates measured on the held-out
  // captures (training/app_path_check.py), old -> new: CASIA attacks rejected
  // 6% -> 68%, uni-display 93% -> 98%, axon-display 86% -> 99%, live CelebA
  // shard accepted 100% -> 96%, Pixel7 replay rejected 85% -> 84%. The tighter
  // crop was handing the model an off-distribution view of the same face.
  static const double _antiSpoofPadX = 0.20;
  static const double _antiSpoofPadY = 0.30;
  // Slot 2 (v2.10) sees a square 4x the face box: the wide view that exposes
  // screen borders, app windows and hands holding a phone or print.
  static const double _wideScale = 4.0;
  // Live probability is shown as a short moving average, so the number on
  // screen matches the frame in front of the camera instead of latching at
  // whatever the last accepted frame scored. The quality gate that used to sit
  // here lives in FrameQuality, shared with enrolment.
  static const int _scoreWindow = 5;
  final List<double> _recentScores = [];
  // One CSV row per scored frame, flushed next to the sample crops so the
  // on-device numbers can be compared with the Python reference offline.
  final List<String> _frameLog = [];
  final String _sessionTag = DateTime.now().millisecondsSinceEpoch.toString();
  double lastSharpness = 0.0;
  double lastLuma = 0.0;
  // Faces furthest from the camera are dropped rather than tracked: a crowd
  // behind the subject would otherwise each cost a model pass per frame.
  static const int _maxFaces = 3;
  // How long a face may be out of view and still keep its liveness window.
  // Bounded in time as well as in frames (see FacePresence): a low frame rate
  // must not stretch a "brief" disappearance into a second.
  static const Duration _faceGrace = Duration(milliseconds: 400);
  // Multi-face state. The flow owns the tracker, the per-id sessions, the
  // camera state, the presence registry and the counters; this screen only
  // feeds it detections and model results and paints what it reports.
  final VerificationFlow _flow = VerificationFlow(
    frames: _decisionFrames,
    maxFaces: _maxFaces,
    grace: _faceGrace,
  );
  final FrameGuard _frameGuard = FrameGuard();
  List<GalleryEntry> _gallery = const [];
  Map<int, FaceData> _galleryRows = const {};
  List<FaceStatusLine> _faceStatuses = const [];
  int _facesDetected = 0;
  // The tracker id of the face whose evaluation the screen is showing. A
  // different id is a different person and restarts the visible counters.
  int? _activeTrackId;
  // True while more than one face is in view: liveness scoring is paused
  // because no frame can be attributed to one person.
  bool _multipleFaces = false;
  String _diagnostics = "";
  bool? lastFrameReal;
  double spoofConfidence = 0.0;
  String debugInfo = "";
  // Research diagnostics. The frame log already has every row; these fields
  // let the one-line verdict summary state which pair, threshold and window
  // produced it without re-parsing the CSV.
  double _lastModel1Real = 0.0;
  double _lastModel2Real = 0.0;
  double _lastFusedScore = 0.0;

  /// Display only (result-screen diagnostics line): model 1, model 2, fused
  /// p(real) and face luma of the primary face's last [_decisionFrames]
  /// scored frames, and its latest best / second identity similarity.
  final List<List<double>> _diagWindow = <List<double>>[];
  final List<List<double>> _geoWindow = <List<double>>[];
  List<List<double>>? _planarRef;
  // v2.1.5 colour probe: soft blue / amber overlay, similar brightness.
  static const Color _tintBlue = Color(0xFF78B4FF);
  static const Color _tintAmber = Color(0xFFE6AA3C);
  static const double _tintOpacity = 0.35;
  bool _tintIsBlue = true;
  int _tintSwitchedMs = 0;
  // v2.1.6 release: experimental probes disabled (decision = two anti-spoof models only)
  static const bool _kTintProbe = false;
  static const bool _kFlatVeto = false;
  static const bool _kDumpCrops = false; // v2.1.7: data capture build
  Timer? _tintTimer;
  final List<ChromaSample> _tintBlueSamples = <ChromaSample>[];
  final List<ChromaSample> _tintAmberSamples = <ChromaSample>[];
  int _tintSampleCount = 0;
  double _planarMaxMotion = 0, _planarMaxResid = 0;
  int _planarFrames = 0, _solidFrames = 0;
  static const List<FaceContourType> _planarTypes = <FaceContourType>[
    FaceContourType.face, FaceContourType.leftEyebrowTop, FaceContourType.rightEyebrowTop,
    FaceContourType.leftEye, FaceContourType.rightEye, FaceContourType.noseBridge,
    FaceContourType.noseBottom, FaceContourType.upperLipTop, FaceContourType.lowerLipBottom];

  /// v2.1.2 hidden 3D check: a photo or a still screen is flat, so across the
  /// window the nose keeps its place in the eye-mouth triangle and the head
  /// angle ML Kit reads does not change. Both must be flat to veto.
  bool _isFlatFace() {
    // v2.1.4: the head-angle rule (DepthCue.isFlat) rejected a live person
    // standing still, so it is log only now. The veto is the planar check,
    // which has no say when the face does not move.
    final bool angleFlat = DepthCue.isFlat(_geoWindow);
    final bool flat = PlanarCheck.isFlat(_planarFrames, _solidFrames);
    print('GEO3D verdict | frames ${_geoWindow.length} angleFlat $angleFlat plane $_planarFrames solid $_solidFrames flat $flat');
    return flat;
  }
  double? _diagIdBest, _diagIdSecond;

  ResultDiagnostics _resultDiag(String reason, {IdentityDecision? decision}) {
    double? mean(int i) => _diagWindow.isEmpty
        ? null
        : _diagWindow.map((f) => f[i]).reduce((a, b) => a + b) / _diagWindow.length;
    return ResultDiagnostics(
      reason: reason,
      model1: mean(0),
      model2: mean(1),
      fused: mean(2),
      luma: mean(3),
      idBest: decision?.best ?? _diagIdBest,
      idSecond: decision?.second ?? _diagIdSecond,
    );
  }
  bool _lastFrameLive = false;
  String _verdictSummary = "no verdict";
  int _lastWindowFrames = 0;
  int _lastWindowLive = 0;
  // Primary face, for the on-screen guidance and progress ring.
  int _primaryFrames = 0;
  CameraState? _primaryState;
  String _primarySkip = "";
  // Research-only per-frame record. The production CSV keeps its old header
  // because offline tools parse it; this one adds raw logits, crop geometry
  // and the vote window so a phone session can be traced end to end.
  final List<String> _researchLog = [];
  List<double> _frameLogits1 = const [];
  List<double> _frameLogits2 = const [];
  List<double> _frameProbs1 = const [];
  List<double> _frameProbs2 = const [];
  int _frameImageW = 0;
  int _frameImageH = 0;
  int _frameCropW = 0;
  int _frameCropH = 0;
  double _frameFused = 0.0;
  bool _frameLive = false;
  double lastSimilarity = -1.0;
  int registeredFaces = 0;
  // The last stream frame, kept as raw planes instead of a decoded image. The
  // full frame is only needed for saved samples and verdict diagnostics, so
  // decoding it on every processed frame was wasted work on the live path.
  CameraImage? _lastFrameImage;
  CameraDescription? _lastFrameCamera;
  Uint8List? _prevPixels;
  double motionScore = 0.0;
  bool _collectMode = false;
  // Free-text context for sample capture. Without these a crop cannot be
  // attributed to a person, so it can neither be held out by identity nor
  // checked for identity shortcuts later.
  String _personId = "";
  String _attackPhone = "";
  String _displayedId = "";
  // What the tester says is in front of the camera for this attempt. Without
  // it a verdict can only be read as "accepted" or "rejected"; with it the
  // frame log carries the ground truth, so APCER and BPCER can be counted off
  // the phone instead of reconstructed from memory. It never reaches the
  // model: the value is written to the CSV and the verdict filename only.
  String _shown = "unlabelled";
  static const List<(String, String)> _shownOptions = [
    ("live", "LIVE"),
    ("print", "PRINT"),
    ("screen", "SCREEN"),
  ];
  // Per-label crop counts and the last written path, so a tap is visibly
  // confirmed on the phone rather than only in a log.
  Map<String, int> _sampleCounts = const {};
  String _samplesDir = "Download/FaceSamples";
  String? _lastSavedPath;
  bool _savingSample = false;
  // Auto-capture: one crop every 0.5 s while the user holds the subject in
  // view. The crop saved is the exact model input, so no re-framing happens
  // between capture and training.
  Timer? _autoTimer;
  String? _autoLabel;
  int _autoCount = 0;
  int _autoSkipped = 0;
  int _autoLastCropSeq = -1;
  bool _autoWriting = false;
  // Bumped every time a new model-input crop is produced, so auto-capture
  // never writes the same crop twice while the stream is idle.
  int _cropSeq = 0;

  bool _detecting = false;
  int _selectedCameraIndex = 0; // set to the front camera in initState
  bool _isSwitchingCamera = false;

  // Tracking keeps face IDs stable between frames; the decision itself comes
  // only from the anti-spoof models.
  final FaceDetector _faceDetector = FaceDetector(
    options: FaceDetectorOptions(
      performanceMode: FaceDetectorMode.fast,
      enableClassification: true,
      enableLandmarks: true, // eye positions: level a tilted face (FaceLevel)
      enableContours: true, // v2.1.4: ~130 contour points for the planar check
      enableTracking: true,
    ),
  );

  /// Eye-line angle of [f] in upright frame coordinates (degrees, y down), or
  /// null when the eyes were not located. ML Kit's rightEye is the subject's
  /// right eye, which is on the image's left in the unmirrored frame.
  static double? _eyeLineDeg(Face? f) {
    final Point<int>? a = f?.landmarks[FaceLandmarkType.rightEye]?.position;
    final Point<int>? b = f?.landmarks[FaceLandmarkType.leftEye]?.position;
    if (a == null || b == null) return null;
    final int dx = b.x - a.x, dy = b.y - a.y;
    if (dx == 0 && dy == 0) return null;
    // Which eye ML Kit calls left/right depends on mirroring (front camera),
    // so only the line matters, not its direction: fold into (-90, 90].
    double deg = atan2(dy.toDouble(), dx.toDouble()) * 180.0 / pi;
    if (deg > 90.0) deg -= 180.0;
    if (deg <= -90.0) deg += 180.0;
    return deg;
  }

  /// Android takes the camera away when the app is backgrounded (a call, the
  /// lock button, switching apps). Resuming into that dead controller froze
  /// the preview, so the attempt is cancelled cleanly instead.
  bool _leftForBackground = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && mounted && !_leftForBackground) {
      _leftForBackground = true;
      Navigator.of(context).maybePop();
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tintIsBlue = math.Random().nextBool();
    _tintSwitchedMs = DateTime.now().millisecondsSinceEpoch;
    if (_kTintProbe) _tintTimer = Timer.periodic(const Duration(milliseconds: 1200), (_) {
      if (!mounted) return;
      setState(() {
        _tintIsBlue = !_tintIsBlue;
        _tintSwitchedMs = DateTime.now().millisecondsSinceEpoch;
      });
    });
    // Default to the front camera (preserves the original cameras[1] behaviour).
    _selectedCameraIndex = widget.cameras
        .indexWhere((c) => c.lensDirection == CameraLensDirection.front);
    if (_selectedCameraIndex == -1) _selectedCameraIndex = 0;
    _initializeCamera();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      setState(() {
        countdownHide = false;
      });
      // The Countdown widget starts itself (autoStart). Calling start() here
      // reached the previous, already disposed countdown and threw
      // "Null check operator used on a null value" from its timer.
      await _refreshSampleCounts();
    });
    // _loadORCModel();
  }

  Future<void> _initializeCamera() async {
    final CameraController controller = CameraController(
      widget.cameras[_selectedCameraIndex],
      // 720p: the 128 px model needs real pixels in the face crop;
      // the old 480p stream handed it an already-soft image.
      ResolutionPreset.high,
      enableAudio: false,
      imageFormatGroup: Platform.isAndroid
          ? ImageFormatGroup.nv21
          : ImageFormatGroup.bgra8888,
    );
    _controller = controller;
    _initializeControllerFuture = controller.initialize();
    await _initializeControllerFuture;
    if (!mounted) return;
    aspectRatio = controller.value.aspectRatio;
    try {
      final double? zoomLevelMin = await controller.getMinZoomLevel();
      if (zoomLevelMin != null) await controller.setZoomLevel(zoomLevelMin);
    } catch (ex) {
      // Some vendor cameras reject programmatic zoom. The preview and the
      // stream still work, so this is not worth failing the screen over.
      debugPrint("Could not reset zoom: $ex");
    }
  }

  // ---------------------------------------------------------------- exposure
  /// Rebuilds the controller after an initialization failure. The FutureBuilder
  /// shows the error, this gives the user a way out of it without restarting.
  Future<void> _retryCamera() async {
    setState(() {
      _isSwitchingCamera = true;
    });
    try {
      await _controller?.dispose();
      _controller = null;
      await _initializeCamera();
    } catch (ex) {
      debugPrint("Camera retry failed: $ex");
    } finally {
      if (mounted) {
        setState(() {
          _isSwitchingCamera = false;
        });
      }
    }
  }

  /// Starts the stream, but only once the controller is really initialized.
  /// The countdown used to call this blindly, so a slow camera start made
  /// `startImageStream` throw and no frames were ever scored.
  Future<void> _startStream() async {
    final CameraController? controller = _controller;
    if (controller == null) return;
    try {
      await _initializeControllerFuture;
      if (!mounted || !controller.value.isInitialized) return;
      if (controller.value.isStreamingImages) return;
      _resetTracking();
      await _loadGallery();
      await controller.startImageStream(startImageProcess);
    } catch (ex) {
      debugPrint("Could not start the image stream: $ex");
      if (mounted) {
        setState(() {
          distanceMessage = "Camera stream failed - tap Switch Camera to retry";
          distanceColor = Colors.red;
        });
      }
    }
  }

  bool _detectorClosed = false;

  Future<void> _closeDetector() async {
    if (_detectorClosed) return;
    _detectorClosed = true;
    await _faceDetector.close();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tintTimer?.cancel();
    _oval.dispose();
    _autoTimer?.cancel();
    _autoTimer = null;
    // Only stop a stream that is running: the verdict path already stopped it,
    // and stopping twice throws "No camera is streaming images".
    if (_controller?.value.isStreamingImages ?? false) {
      _controller?.stopImageStream().catchError((_) {});
    }
    _controller?.dispose();
    // Closed here rather than from PopScope: popUntil() from the verdict path
    // can remove this route without the system back gesture.
    _closeDetector();
    _controller = null;
    isProcessing = false;
    iteration = 0;
    isStartedStreaming = false;
    countdownHide = true;
    _flow.reset();
    _frameGuard.reset();
    _recentScores.clear();
    _faceStatuses = const [];
    _facesDetected = 0;
    _activeTrackId = null;
    _diagnostics = "";
    size = null;
    aspectRatio = 0.0;
    faces = [];
    faceEmbedding = [];
    outputModel1 = [];
    resultModel1 = [];
    outputModel2 = [];
    resultModel2 = [];
    prediction = [];
    croppedImage = null;
    inputImage = null;
    face = null;
    distanceMessage = "";
    _isSwitchingCamera = false;
    super.dispose();
  }

  // ---------------------------------------------------------------- new UI
  // The camera screen is full-bleed with a face oval. What the person reads is
  // derived from the same state the verdict loop already keeps: faces in view,
  // the distance hint, the quality gate's reason and how many of the 10
  // decision frames have been scored. The decision logic is untouched.

  ({String title, String subtitle, bool caution, double? progress, bool analysing})
      _guide(bool ready) {
    if (!ready || _flow.screen.state == CameraState.initializing) {
      return (title: "Starting camera", subtitle: "One moment…",
          caution: false, progress: null, analysing: false);
    }
    if (_facesDetected == 0) {
      return (title: "Position your face", subtitle: "Hands away from your face",
          caution: false, progress: null, analysing: false);
    }
    if (_multipleFaces) {
      return (title: "Only one face, please", subtitle: "Ask others to step out of view",
          caution: true, progress: null, analysing: false);
    }
    if (distanceMessage == "Hold the phone at eye level") {
      return (title: "Hold the phone at eye level",
          subtitle: "Raise it so the camera faces you straight on",
          caution: true, progress: null, analysing: false);
    }
    if (distanceMessage == "Hold your phone upright") {
      return (title: "Hold your phone upright",
          subtitle: "Turn the phone so your face is straight in the oval",
          caution: true, progress: null, analysing: false);
    }
    if (distanceMessage == "Keep your face uncovered") {
      return (title: "Keep your face uncovered",
          subtitle: "Move your hands away and keep your eyes open",
          caution: true, progress: null, analysing: false);
    }
    if (distanceMessage == "Look straight at the camera") {
      return (title: "Look straight at the camera",
          subtitle: "Turn your face towards the screen",
          caution: true, progress: null, analysing: false);
    }
    if (distanceMessage.startsWith("Move")) {
      final bool closer = distanceMessage.contains("closer");
      return (
        title: closer ? "Move a little closer" : "Move a little further away",
        subtitle: closer ? "Let your face fill the frame" : "Keep your whole face inside the frame",
        caution: true, progress: null, analysing: false);
    }
    if (_primarySkip.isNotEmpty) {
      final bool dark = _primarySkip.toLowerCase().contains("dark");
      return (
        title: dark ? "Find some light" : "Hold the phone steady",
        subtitle: dark ? "Face a window or lamp" : "Keep still for a moment",
        caution: true, progress: null, analysing: false);
    }
    final int frames = _flow.frames;
    final double p = frames == 0 ? 0 : (_primaryFrames / frames).clamp(0.0, 1.0);
    // v2.0.2: hint only, nothing is blocked and no screen or camera setting
    // changes. A dim face (light behind the user, dull overhead light) is
    // the commonest reason a real person is not passed.
    if (lastLuma > 0 && lastLuma < 45) {
      return (title: "Hold still", subtitle: "Face is dark · turn towards the light",
          caution: true, progress: p, analysing: true);
    }
    return (title: "Hold still", subtitle: "Checking it's really you · ${(p * 100).round()}%",
        caution: false, progress: p, analysing: true);
  }

  Widget _fullPreview() {
    final CameraController c = _controller!;
    final double ar = c.value.aspectRatio; // landscape w/h
    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(width: 1000, height: 1000 * ar, child: CameraPreview(c)),
      ),
    );
  }

  static const Color _okText = Color(0xFF6CE9A6);

  Widget _chip(String label, bool ok) => Expanded(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
          decoration: BoxDecoration(
            color: (ok ? AppColors.success : AppColors.caution).withOpacity(0.14),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
                color: ok ? const Color(0x5932D583) : const Color(0x66FEC84B)),
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(ok ? Icons.check_rounded : Icons.priority_high_rounded,
                size: 14, color: ok ? _okText : AppColors.cautionLight),
            const SizedBox(width: 6),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(label,
                    maxLines: 1,
                    style: AppText.small.copyWith(
                        fontSize: 12, fontWeight: FontWeight.w700,
                        color: ok ? _okText : AppColors.cautionLight)),
              ),
            ),
          ]),
        ),
      );

  Widget _positionCard() {
    final bool face = _facesDetected > 0;
    return GlassCard(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          _chip("Lighting", _primarySkip.isEmpty),
          const SizedBox(width: 8),
          _chip("One face", face && !_multipleFaces),
          const SizedBox(width: 8),
          _chip("Distance", face && !distanceMessage.startsWith("Move")),
        ]),
      ]),
    );
  }

  Widget _stepLabel(String label, int state) {
    // 0 pending, 1 active, 2 done
    final Widget mark = state == 2
        ? const Icon(Icons.check_rounded, size: 14, color: _okText)
        : Container(
            width: 8, height: 8,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: state == 1 ? const Color(0xFF7C9BFF) : null,
              border: state == 0
                  ? Border.all(color: Colors.white.withOpacity(0.45), width: 1.5)
                  : null,
              boxShadow: state == 1
                  ? [BoxShadow(color: const Color(0xFF7C9BFF).withOpacity(0.35), spreadRadius: 4)]
                  : null,
            ),
          );
    return Expanded(
      child: Row(children: [
        mark,
        const SizedBox(width: 6),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(label,
                maxLines: 1,
                style: AppText.small.copyWith(
                    fontSize: 12, fontWeight: FontWeight.w700,
                    color: state == 2
                        ? _okText
                        : state == 1 ? Colors.white : Colors.white.withOpacity(0.45))),
          ),
        ),
      ]),
    );
  }

  Widget _bar(double v, Color c) => Expanded(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: v, minHeight: 4,
            backgroundColor: Colors.white.withOpacity(0.16),
            color: c,
          ),
        ),
      );

  Widget _analysingCard(double p) {
    final bool matching = _primaryState == CameraState.faceRecognitionChecking ||
        _primaryState == CameraState.identityConfirmed;
    return GlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          _bar(1, const Color(0xFF32D583)),
          const SizedBox(width: 6),
          _bar(matching ? 1 : p, matching ? const Color(0xFF32D583) : const Color(0xFF7C9BFF)),
          const SizedBox(width: 6),
          _bar(matching ? 0.5 : 0, const Color(0xFF7C9BFF)),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          _stepLabel("Face found", 2),
          const SizedBox(width: 6),
          _stepLabel("Liveness", matching ? 2 : 1),
          const SizedBox(width: 6),
          _stepLabel("Identity", matching ? 1 : 0),
        ]),
      ]),
    );
  }

  Widget _devSheet(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.08,
      minChildSize: 0.06,
      maxChildSize: 0.85,
      builder: (context, scroll) => Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.3), blurRadius: 20)],
        ),
        child: ListView(
          controller: scroll,
          padding: EdgeInsets.fromLTRB(
              12, 10, 12, 32 + MediaQuery.of(context).padding.bottom),
          children: [
            const SheetHandle(),
            const SizedBox(height: 10),
            Row(children: [
              const StatusPill("DEVELOPER",
                  foreground: Color(0xFFB54708), background: AppColors.cautionTint),
              const SizedBox(width: 8),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                      "M1 ${_lastModel1Real.toStringAsFixed(2)} · M2 ${_lastModel2Real.toStringAsFixed(2)} · "
                      "fused ${_lastFusedScore.toStringAsFixed(2)} / ${_liveThreshold.toStringAsFixed(2)}",
                      maxLines: 1,
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 11)),
                ),
              ),
            ]),
            ..._devPanelChildren(context),
          ],
        ),
      ),
    );
  }

  /// 0 = none, 1 = live, 2 = fake: which counter just went up (highlighted).
  int _flashKind = 0;

  /// Live / fake frame votes of each model in the current scan.
  _ModelCounts _mc = _ModelCounts();
  /// This check-in's accepted probe embeddings per identity id, for learning.
  final Map<int, List<List<double>>> _idProbes = <int, List<List<double>>>{};

  /// Counts this attempt the moment the models decide, and keeps the screen
  /// up briefly so the counter visibly ticks before the result screen.
  Future<void> _countAttempt({required bool live}) async {
    await ref.read(attemptCountsProvider.notifier).record(live: live);
    if (!mounted) return;
    setState(() => _flashKind = live ? 1 : 2);
    await Future<void>.delayed(const Duration(milliseconds: 900));
  }

  /// Live / fake frame counts from the models for the current scan.
  Widget _attemptsRow(_ModelCounts c) {
    const Color liveC = Color(0xFF32D583);
    const Color fakeC = Color(0xFFF97066);
    final bool liveFlash = _flashKind == 1, fakeFlash = _flashKind == 2;

    Widget big(String label, int n, Color color, IconData icon, bool flash) => Expanded(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              color: flash ? color.withOpacity(0.22) : color.withOpacity(0.07),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: color.withOpacity(flash ? 0.6 : 0.22)),
            ),
            child: Row(children: [
              Icon(icon, size: 22, color: color),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.small.copyWith(
                          fontSize: 10, letterSpacing: 0.8, fontWeight: FontWeight.w700,
                          color: Colors.white.withOpacity(0.65))),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    transitionBuilder: (child, an) => SlideTransition(
                      position: Tween<Offset>(begin: const Offset(0, 0.5), end: Offset.zero)
                          .animate(CurvedAnimation(parent: an, curve: Curves.easeOut)),
                      child: FadeTransition(opacity: an, child: child),
                    ),
                    child: Text("$n",
                        key: ValueKey(n),
                        style: AppText.h2.copyWith(
                            fontSize: 26, height: 1.1, fontWeight: FontWeight.w800,
                            color: flash ? color : Colors.white)),
                  ),
                ]),
              ),
            ]),
          ),
        );

    Widget pill(String label, int n, Color color, bool flash) => AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: color.withOpacity(flash ? 0.30 : 0.12),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: color.withOpacity(flash ? 0.7 : 0.3)),
          ),
          child: Text("$label $n",
              style: AppText.small.copyWith(
                  fontSize: 11, fontWeight: FontWeight.w800, color: color)),
        );

    Widget modelRow(String name, String view, int live, int fake) {
      final int t = live + fake;
      return Row(children: [
        SizedBox(
          width: 92,
          child: Text.rich(TextSpan(children: [
            TextSpan(text: name,
                style: AppText.small.copyWith(
                    fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white)),
            TextSpan(text: "  $view",
                style: AppText.small.copyWith(
                    fontSize: 10, color: Colors.white.withOpacity(0.45))),
          ]), maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: SizedBox(
              height: 6,
              child: t == 0
                  ? ColoredBox(color: Colors.white.withOpacity(0.12))
                  : Row(children: [
                      if (live > 0) Expanded(flex: live, child: const ColoredBox(color: liveC)),
                      if (live > 0 && fake > 0) const SizedBox(width: 2),
                      if (fake > 0) Expanded(flex: fake, child: const ColoredBox(color: fakeC)),
                    ]),
            ),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 64,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text.rich(TextSpan(children: [
            TextSpan(text: "$live", style: const TextStyle(color: liveC)),
            TextSpan(text: " / ", style: TextStyle(color: Colors.white.withOpacity(0.35))),
            TextSpan(text: "$fake", style: const TextStyle(color: fakeC)),
          ]),
              textAlign: TextAlign.right,
              style: AppText.small.copyWith(fontSize: 13, fontWeight: FontWeight.w800)),
          ),
        ),
      ]);
    }

    return GlassCard(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Row(children: [
            Icon(Icons.memory_rounded, size: 13, color: Colors.white.withOpacity(0.55)),
            const SizedBox(width: 6),
            Expanded(
              child: Text("LIVENESS · PER FRAME",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.small.copyWith(
                      fontSize: 10, letterSpacing: 1, fontWeight: FontWeight.w700,
                      color: Colors.white.withOpacity(0.55))),
            ),
            const SizedBox(width: 6),
            pill("REAL", c.fusedLive, liveC, liveFlash),
            const SizedBox(width: 6),
            pill("SPOOF", c.fusedFake, fakeC, fakeFlash),
          ]),
        ),
        const SizedBox(height: 2),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(children: [
            modelRow("Model 1", "face", c.m1Live, c.m1Fake),
            const SizedBox(height: 8),
            modelRow("Model 2", "context", c.m2Live, c.m2Fake),
          ]),
        ),
      ]),
    );
  }

  Widget _roundGlass(IconData icon, VoidCallback? onTap) => Material(
        color: Colors.white.withOpacity(0.12),
        shape: CircleBorder(side: BorderSide(color: Colors.white.withOpacity(0.14))),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(width: 44, height: 44, child: Icon(icon, color: Colors.white, size: 21)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    image = ref.watch(imageMemoryProvider);
    size = MediaQuery.of(context).size;
    spoofConfidence = ref.watch(spoofConfidenceProvider);
    final bool devMode = ref.watch(settingsProvider).developerMode;
    return PopScope(
      canPop: true,
      onPopInvoked: (value) async {
        await _closeDetector();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: const Color(0xFF05070D),
          body: FutureBuilder<void>(
            future: _initializeControllerFuture,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return _cameraErrorView(context, snapshot.error);
              }
              final bool ready = !_isSwitchingCamera &&
                  _controller != null &&
                  (_controller?.value.isInitialized ?? false) &&
                  snapshot.connectionState == ConnectionState.done;
              final g = _guide(ready);
              final MediaQueryData mq = MediaQuery.of(context);
              final TextScaler ts = MediaQuery.textScalerOf(context);
              // v2.17.12: every piece is measured and the oval takes the space
              // left between them (OvalCameraLayout), so nothing overlaps on
              // small 720p phones, tall 20:9 screens, notches, either kind of
              // navigation bar or a 1.3x system font. The developer sheet
              // starts at 8% of the screen; the cards sit just above it.
              final double bottomInset = devMode
                  ? math.max(mq.padding.bottom + 24, mq.size.height * 0.08 + 8)
                  : mq.padding.bottom + 24;
              return Stack(children: [
                Positioned.fill(
                    child: ready ? _fullPreview() : const ColoredBox(color: Color(0xFF05070D))),
                if (_kTintProbe) Positioned.fill(
                    child: IgnorePointer(
                        child: AnimatedContainer(
                            duration: const Duration(milliseconds: 400),
                            color: (_tintIsBlue ? _tintBlue : _tintAmber)
                                .withOpacity(_tintOpacity)))),
                Positioned.fill(
                  child: IgnorePointer(
                    child: FaceScanOverlay(
                      oval: _oval,
                      progress: g.progress,
                      idleColor: g.caution ? AppColors.cautionLight : Colors.white,
                    ),
                  ),
                ),
                Positioned.fill(
                  child: OvalCameraLayout(
                    oval: _oval,
                    aspect: 1.25,
                    widthFraction: 0.86,
                    maxWidth: 400,
                    // the progress ticks reach 26 px outside the oval
                    gap: 30,
                    sideGap: 30,
                    ovalChild: Stack(fit: StackFit.expand, children: [
                      if (!ready)
                        const Center(
                            key: ValueKey('spinner'),
                            child: CircularProgressIndicator(color: Colors.white, strokeWidth: 3)),
                      // Kept from the original screen: this countdown is what
                      // starts the image stream (onFinished -> _startStream).
                      if (!countdownHide)
                        Center(
                          key: const ValueKey('countdown'),
                          child: Countdown(
                            controller: _countdownController,
                            seconds: 4,
                            interval: const Duration(milliseconds: 100),
                            build: (_, double time) => Text(
                                time.toInt() == 0 ? "" : time.toInt().toString(),
                                style: AppText.h1.copyWith(
                                    color: Colors.white.withOpacity(0.9), fontSize: 72, height: 1,
                                    shadows: const [Shadow(color: Colors.black45, blurRadius: 16)])),
                            onFinished: () async {
                              setState(() {
                                countdownHide = true;
                                isProcessing = false;
                              });
                              await _startStream();
                            },
                          ),
                        ),
                    ]),
                    // top bar
                    top: SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                        child: Row(children: [
                          _roundGlass(Icons.close_rounded, () => Navigator.maybePop(context)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(mainAxisSize: MainAxisSize.min, children: [
                              Text("Face check-in",
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppText.title.copyWith(color: Colors.white, fontSize: 15)),
                              const SizedBox(height: 2),
                              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                                const Icon(Icons.lock_outline_rounded, size: 11, color: Color(0xFF32D583)),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text("Secure · on-device",
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppText.small.copyWith(
                                          fontSize: 11, fontWeight: FontWeight.w600,
                                          color: Colors.white.withOpacity(0.6))),
                                ),
                              ]),
                            ]),
                          ),
                          const SizedBox(width: 8),
                          _roundGlass(Icons.flip_camera_ios_outlined,
                              _isSwitchingCamera ? null : _switchCamera),
                        ]),
                      ),
                    ),
                    // instruction above the oval: one line of title (shrunk to
                    // fit) and a two-line slot for the subtitle, so the block
                    // keeps its height and the oval doesn't jump between hints.
                    header: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        child: Column(
                          key: ValueKey(g.title),
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(g.title,
                                  maxLines: 1,
                                  textAlign: TextAlign.center,
                                  style: AppText.h1.copyWith(
                                      color: g.caution ? AppColors.cautionLight : Colors.white,
                                      fontSize: 26, height: 32 / 26, letterSpacing: -0.5)),
                            ),
                            const SizedBox(height: 6),
                            SizedBox(
                              height: ts.scale(14) * (22 / 15) * 2,
                              child: Text(g.subtitle,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: AppText.body.copyWith(
                                      fontSize: 14, color: Colors.white.withOpacity(0.72))),
                            ),
                          ],
                        ),
                      ),
                    ),
                    // bottom glass cards
                    bottom: Padding(
                      padding: EdgeInsets.fromLTRB(
                          16 + mq.padding.left, 0, 16 + mq.padding.right, bottomInset),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        _attemptsRow(_mc),
                        const SizedBox(height: 10),
                        // Both cards stay laid out (the hidden one invisible),
                        // so the slot is as tall as the taller one and the
                        // oval does not move when the scan starts.
                        Stack(alignment: Alignment.bottomCenter, children: [
                          IgnorePointer(
                            ignoring: g.analysing,
                            child: AnimatedOpacity(
                              opacity: g.analysing ? 0 : 1,
                              duration: const Duration(milliseconds: 250),
                              child: _positionCard(),
                            ),
                          ),
                          IgnorePointer(
                            ignoring: !g.analysing,
                            child: AnimatedOpacity(
                              opacity: g.analysing ? 1 : 0,
                              duration: const Duration(milliseconds: 250),
                              child: _analysingCard(g.progress ?? 0),
                            ),
                          ),
                        ]),
                      ]),
                    ),
                  ),
                ),
                if (devMode) _devSheet(context),
              ]);
            },
          ),
        ),
      ),
    );
  }

  /// The original diagnostics and sample-collection panel, unchanged, shown
  /// only in Developer mode.
  List<Widget> _devPanelChildren(BuildContext context) => [
                              SizedBox(height: 12.h),
                              ElevatedButton.icon(
                                onPressed:
                                    _isSwitchingCamera ? null : _switchCamera,
                                icon: Icon(Icons.cameraswitch),
                                label: Text("Switch Camera"),
                              ),
                              SizedBox(height: 12.h),
                              Text(
                                distanceMessage,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 16.sp,
                                  fontWeight: FontWeight.w600,
                                  color: distanceColor,
                                ),
                              ),
                              SizedBox(height: 12.h),
                              Text(
                                "Live Attempts: ${_flow.liveInferences}",
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 16.sp,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.black,
                                ),
                              ),
                              SizedBox(height: 12.h),
                              Text(
                                "Fake Attempts: ${_flow.spoofInferences}",
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 16.sp,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.black,
                                ),
                              ),
                              SizedBox(height: 12.h),
                              Text(
                                // This is the fused mean of both models'
                                // p(real), averaged over the last 5 frames.
                                // The research build says so on screen; the
                                // production label is left as it was.
                                "${kResearchBuild ? "Fused p(real), 5-frame avg" : "Live Confidence"}: "
                                "${kResearchBuild ? spoofConfidence.toStringAsFixed(3) : spoofConfidence}",
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 16.sp,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.black,
                                ),
                              ),
                              // How many faces are in front of the camera, then
                              // one row per face. Each face carries its own
                              // state, so two people in view are scored and
                              // decided independently instead of the largest box
                              // speaking for everyone. The tracker id is not a
                              // face number and stays in the diagnostics below.
                              Padding(
                                padding: EdgeInsets.only(
                                    top: 12.h, left: 12.w, right: 12.w),
                                child: Column(
                                  children: [
                                    if (_flow.screen.state ==
                                        CameraState.initializing)
                                      Text(
                                        "Camera starting...",
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 16.sp,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.blueGrey,
                                        ),
                                      )
                                    else ...[
                                      Text(
                                        "Faces Detected: $_facesDetected",
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 16.sp,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.black,
                                        ),
                                      ),
                                      if (_facesDetected == 0)
                                        Text(
                                          "No face detected",
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 15.sp,
                                            fontWeight: FontWeight.w600,
                                            color: Colors.orange,
                                          ),
                                        )
                                      else if (_multipleFaces)
                                        Text(
                                          "Please ensure only one face is in the camera",
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 15.sp,
                                            fontWeight: FontWeight.w600,
                                            color: Colors.orange,
                                          ),
                                        )
                                      else
                                        for (final FaceStatusLine status
                                            in _faceStatuses)
                                          Text(
                                            status.text,
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              fontSize: 15.sp,
                                              fontWeight: status.primary
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                              color: status.color,
                                            ),
                                          ),
                                    ],
                                  ],
                                ),
                              ),
                              SizedBox(
                                height: 12.h,
                              ),
                              // Live diagnostic: the exact model-input crop that was
                              // fed to the anti-spoof pair, plus per-model
                              // probabilities.
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  if (image != null)
                                    Container(
                                      width: 80,
                                      height: 80,
                                      decoration: BoxDecoration(
                                        border:
                                            Border.all(color: Colors.black26),
                                        image: DecorationImage(
                                          image: MemoryImage(image!),
                                          fit: BoxFit.cover,
                                        ),
                                      ),
                                    ),
                                  SizedBox(width: 8.w),
                                  Flexible(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          debugInfo,
                                          style: TextStyle(fontSize: 11.sp),
                                        ),
                                        Text(
                                          _diagnostics,
                                          style: TextStyle(
                                              fontSize: 10.sp,
                                              color: Colors.black54),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              SizedBox(
                                height: 30.h,
                              ),
                              // Ground truth for this attempt. A tap only labels
                              // the frame log and the verdict filename; it is
                              // read by no part of the decision, so recording it
                              // cannot flatter the numbers it is used to score.
                              Padding(
                                padding: EdgeInsets.symmetric(horizontal: 12.w),
                                child: Column(
                                  children: [
                                    Text(
                                      "In front of the camera: $_shown",
                                      style: TextStyle(fontSize: 12.sp),
                                    ),
                                    SizedBox(height: 4.h),
                                    Wrap(
                                      alignment: WrapAlignment.center,
                                      spacing: 6.w,
                                      children: [
                                        for (final (value, face)
                                            in _shownOptions)
                                          ChoiceChip(
                                            label: Text(
                                              face,
                                              style: TextStyle(fontSize: 12.sp),
                                            ),
                                            selected: _shown == value,
                                            onSelected: (on) => setState(() =>
                                                _shown =
                                                    on ? value : "unlabelled"),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              SizedBox(
                                height: 8.h,
                              ),
                              // Labelled sample capture. Frames land in
                              // Download/FaceSamples as
                              // "<label>_p<person>_a<attackphone>_d<displayed>_<ts>_<seq>_frame.jpg"
                              // and "_crop128.png"; see training/samples_inventory.py.
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    _collectMode
                                        ? "Sample mode ON"
                                        : "Sample mode OFF",
                                    style: TextStyle(fontSize: 12.sp),
                                  ),
                                  Switch(
                                    value: _collectMode,
                                    onChanged: _isSwitchingCamera
                                        ? null
                                        : _toggleCollectMode,
                                  ),
                                ],
                              ),
                              if (_collectMode)
                                Padding(
                                  padding:
                                      EdgeInsets.symmetric(horizontal: 12.w),
                                  child: Row(
                                    children: [
                                      for (final field in const [
                                        ("person", "person id"),
                                        ("phone", "attack phone"),
                                        ("shown", "displayed id"),
                                      ])
                                        Expanded(
                                          child: TextField(
                                            onChanged: (v) {
                                              if (field.$1 == "person") {
                                                _personId = v;
                                              } else if (field.$1 == "phone") {
                                                _attackPhone = v;
                                              } else {
                                                _displayedId = v;
                                              }
                                            },
                                            style: TextStyle(fontSize: 12.sp),
                                            decoration: InputDecoration(
                                              isDense: true,
                                              hintText: field.$2,
                                              hintStyle:
                                                  TextStyle(fontSize: 11.sp),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              if (_collectMode)
                                Padding(
                                  padding: EdgeInsets.only(
                                      top: 8.h, left: 12.w, right: 12.w),
                                  child: Text(
                                    "Tap a label to save the current frame.\n"
                                    "Folder: $_samplesDir",
                                    textAlign: TextAlign.center,
                                    style: TextStyle(fontSize: 11.sp),
                                  ),
                                ),
                              SizedBox(height: 8.h),
                              // Two per row so all four stay tappable on a
                              // 720px-wide screen without horizontal scrolling.
                              Padding(
                                padding: EdgeInsets.symmetric(horizontal: 12.w),
                                child: Row(
                                  children: [
                                    for (final label in const [
                                      "real",
                                      "screen"
                                    ])
                                      Expanded(
                                        child: Padding(
                                          padding: EdgeInsets.symmetric(
                                              horizontal: 4.w),
                                          child: ElevatedButton(
                                            onPressed: (_collectMode &&
                                                    !_savingSample &&
                                                    _lastFrameImage != null)
                                                ? () => _saveSample(label)
                                                : null,
                                            style: ElevatedButton.styleFrom(
                                                minimumSize: Size(0, 46.h)),
                                            child: Text(
                                              "${_sampleButtonText(label)} ${_sampleCounts[label] ?? 0}",
                                              style: TextStyle(fontSize: 14.sp),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              SizedBox(height: 8.h),
                              Padding(
                                padding: EdgeInsets.symmetric(horizontal: 12.w),
                                child: Row(
                                  children: [
                                    for (final label in const ["print", "far"])
                                      Expanded(
                                        child: Padding(
                                          padding: EdgeInsets.symmetric(
                                              horizontal: 4.w),
                                          child: ElevatedButton(
                                            onPressed: (_collectMode &&
                                                    !_savingSample &&
                                                    _lastFrameImage != null)
                                                ? () => _saveSample(label)
                                                : null,
                                            style: ElevatedButton.styleFrom(
                                                minimumSize: Size(0, 46.h)),
                                            child: Text(
                                              "${_sampleButtonText(label)} ${_sampleCounts[label] ?? 0}",
                                              style: TextStyle(fontSize: 14.sp),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              if (!_collectMode)
                                Padding(
                                  padding: EdgeInsets.only(top: 8.h),
                                  child: Text(
                                    "Sample mode is OFF - labels are disabled",
                                    style: TextStyle(fontSize: 11.sp),
                                  ),
                                ),
                              // One crop every 0.5 s, so a whole slideshow session
                              // can be captured without tapping. The label is the
                              // only thing that differs from a manual tap.
                              if (_collectMode)
                                Padding(
                                  padding: EdgeInsets.only(
                                      top: 10.h, left: 12.w, right: 12.w),
                                  child: Column(
                                    children: [
                                      Text(
                                        "Auto-capture (one crop every 0.5 s)",
                                        style: TextStyle(
                                            fontSize: 12.sp,
                                            fontWeight: FontWeight.w600),
                                      ),
                                      SizedBox(height: 6.h),
                                      Row(
                                        children: [
                                          for (final label in const [
                                            "screen",
                                            "real"
                                          ])
                                            Expanded(
                                              child: Padding(
                                                padding: EdgeInsets.symmetric(
                                                    horizontal: 4.w),
                                                child: OutlinedButton(
                                                  onPressed: _autoLabel == null
                                                      ? () => _startAuto(label)
                                                      : null,
                                                  style:
                                                      OutlinedButton.styleFrom(
                                                          minimumSize:
                                                              Size(0, 44.h)),
                                                  child: Text(
                                                    "Auto $label",
                                                    style: TextStyle(
                                                        fontSize: 13.sp),
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                      SizedBox(height: 6.h),
                                      if (_autoLabel != null)
                                        Container(
                                          padding: EdgeInsets.symmetric(
                                              horizontal: 10.w, vertical: 6.h),
                                          decoration: BoxDecoration(
                                            border: Border.all(
                                                color: Colors.red, width: 2),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                          child: Column(
                                            children: [
                                              Text(
                                                "RECORDING $_autoLabel: "
                                                "$_autoCount crops",
                                                style: TextStyle(
                                                    fontSize: 14.sp,
                                                    fontWeight: FontWeight.bold,
                                                    color: Colors.red),
                                              ),
                                              SizedBox(height: 4.h),
                                              SizedBox(
                                                width: double.infinity,
                                                child: ElevatedButton(
                                                  onPressed: _stopAuto,
                                                  style:
                                                      ElevatedButton.styleFrom(
                                                    backgroundColor: Colors.red,
                                                    foregroundColor:
                                                        Colors.white,
                                                    minimumSize: Size(0, 48.h),
                                                  ),
                                                  child: Text(
                                                    "STOP ($_autoCount)",
                                                    style: TextStyle(
                                                        fontSize: 15.sp,
                                                        fontWeight:
                                                            FontWeight.bold),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        )
                                      else if (_autoCount > 0)
                                        Text(
                                          "Last auto run: $_autoCount crops"
                                          "${_autoSkipped > 0 ? ", $_autoSkipped skipped" : ""}",
                                          style: TextStyle(fontSize: 11.sp),
                                        ),
                                    ],
                                  ),
                                ),
                              if (_lastSavedPath != null)
                                Padding(
                                  padding: EdgeInsets.only(
                                      top: 8.h, left: 12.w, right: 12.w),
                                  child: Text(
                                    "Saved: $_lastSavedPath",
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                        fontSize: 11.sp,
                                        fontWeight: FontWeight.w600),
                                  ),
                                ),
                              // image != null
                              //     ? Container(
                              //         height: 148.h,
                              //         width: 148.w,
                              //         decoration: BoxDecoration(
                              //           image: DecorationImage(
                              //             image: MemoryImage(image!),
                              //             fit: BoxFit.contain,
                              //           ),
                              //         ),
                              //       )
                              //     : FlutterLogo(
                              //         size: 100.sp,
                              //       ),
                              // image1 != null
                              //     ? Container(
                              //         height: 148.h,
                              //         width: 148.w,
                              //         decoration: BoxDecoration(
                              //           image: DecorationImage(
                              //             image: MemoryImage(image1!),
                              //             fit: BoxFit.contain,
                              //           ),
                              //         ),
                              //       )
                              //     : FlutterLogo(
                              //         size: 100.sp,
                              //       ),
                              // CameraPreview(_controller),
                              // LoadImageWidget(),
      ];

  /// Shown instead of a spinner that never ends when the camera cannot start.
  Widget _cameraErrorView(BuildContext context, Object? error) {
    return CameraErrorView(
        error: error, onRetry: _isSwitchingCamera ? null : _retryCamera);
  }

  /// v2.1.5: chroma of the face centre vs the frame border on every camera
  /// frame, binned by the overlay colour showing (frames within 450 ms of a
  /// switch are skipped: the overlay fades for 400 ms). Log only.
  void _sampleTint(CameraImage image) {
    try {
      if (!Platform.isAndroid || image.planes.isEmpty) return;
      final int now = DateTime.now().millisecondsSinceEpoch;
      if (now - _tintSwitchedMs < 450) return;
      final int stride = image.planes.first.bytesPerRow < image.width
          ? image.width
          : image.planes.first.bytesPerRow;
      final ChromaSample? cs = ColorProbe.sampleNv21(
          image.planes.first.bytes, image.width, image.height, stride);
      if (cs == null) return;
      final List<ChromaSample> bin = _tintIsBlue ? _tintBlueSamples : _tintAmberSamples;
      bin.add(cs);
      if (bin.length > 60) bin.removeAt(0);
      if (++_tintSampleCount % 15 == 0) {
        final double? sc = ColorProbe.score(_tintBlueSamples, _tintAmberSamples);
        print('TINT | blue ${_tintBlueSamples.length} amber ${_tintAmberSamples.length} '
            'du ${cs.du.toStringAsFixed(2)} dv ${cs.dv.toStringAsFixed(2)} '
            'score ${sc == null ? "na" : sc.toStringAsFixed(2)}');
      }
    } catch (_) {}
  }

  Future<void> startImageProcess(CameraImage image) async {
    if (!FaceEmbedding1.instance.isReady) {
      return;
    }
    if (_kTintProbe) _sampleTint(image);
    if (_detecting) return;
    _detecting = true;
    // The stamp this frame's results will carry. Anything that invalidates the
    // run (camera switch, stream restart, verdict) moves the epoch, so no
    // result computed from these pixels can land on the new run.
    final int epoch = _frameGuard.epoch;
    final int frame = _frameGuard.beginFrame();
    try {
      final CameraDescription camera = widget.cameras[_selectedCameraIndex];
      final InputImage? input = _inputImageFromCameraImage(image, camera);
      // An unreadable frame is not evidence of anything: not a face, and not
      // the absence of one either. Leave the last state untouched.
      if (input == null) return;
      if (_frameGuard.isCurrent(epoch, frame)) inputImage = input;
      final List<Face> detected = await _faceDetector.processImage(input);
      if (!_frameGuard.isCurrent(epoch, frame)) return;
      if (isProcessing) return;
      setState(() {
        isProcessing = true;
      });
      await _processImage(image, camera, detected, epoch: epoch, frame: frame);
    } catch (ex, stack) {
      debugPrintStack(stackTrace: stack, label: ex.toString());
      if (mounted) {
        setState(() {
          isProcessing = false;
        });
      }
    } finally {
      _detecting = false;
    }
  }

  Future<void> _switchCamera() async {
    // Need at least two cameras and no switch already in progress.
    if (widget.cameras.length < 2 || _isSwitchingCamera) return;

    // Work out the next camera: toggle between front and back.
    final currentLens = widget.cameras[_selectedCameraIndex].lensDirection;
    int nextIndex =
        widget.cameras.indexWhere((c) => c.lensDirection != currentLens);
    if (nextIndex == -1) {
      // Fallback: cycle to the next camera in the list.
      nextIndex = (_selectedCameraIndex + 1) % widget.cameras.length;
    }

    // 1. Stop prediction: stop the running image stream.
    try {
      if (_controller != null && _controller!.value.isStreamingImages) {
        await _controller!.stopImageStream();
      }
    } catch (_) {}

    // Show the spinner while tearing down/rebuilding, so we never paint a
    // preview on a disposed controller.
    setState(() {
      _isSwitchingCamera = true;
      countdownHide = true;
      isProcessing = false;
    });

    // 2. Reset all prediction state so the new camera starts from scratch.
    //    The tracker ids, the vote windows and the counters all described the
    //    old pixels; carrying them over is exactly how an identity leaks from
    //    one camera to the next.
    iteration = 0;
    _resetTracking();
    distanceMessage = "";
    distanceColor = Colors.red;
    _resetProviders();

    // 3. Dispose the old controller and switch to the new camera.
    await _controller?.dispose();
    _controller = null;
    _selectedCameraIndex = nextIndex;

    // 4. Re-initialize the new camera (reassigns _initializeControllerFuture).
    await _initializeCamera();
    if (!mounted) return;

    // 5. Reveal the preview again.
    setState(() {
      _isSwitchingCamera = false;
    });

    // 6. Restart the 4-3-2-1 countdown (same pattern as initState). When it
    //    finishes, onFinished starts the image stream on the new camera.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        countdownHide = false;
      });
      // The Countdown widget starts itself (autoStart). Calling start() here
      // reached the previous, already disposed countdown and threw
      // "Null check operator used on a null value" from its timer.
    });
  }

  InputImage? _inputImageFromCameraImage(
      CameraImage image, CameraDescription camera) {
    if (_controller == null) return null;

    // One definition of the upright rotation, shared with the decoder below
    // and with RegisterFaceScreen, so the detector's boxes always address the
    // pixels the decoder reads.
    final rotation = InputImageRotationValue.fromRawValue(
        cameraRotationDegrees(camera, _controller!.value.deviceOrientation));
    if (rotation == null) return null;
    // print('final rotation: $rotation');

    // get image format
    final format = InputImageFormatValue.fromRawValue(image.format.raw);
    // validate format depending on platform
    // only supported formats:
    // * nv21 for Android
    // * bgra8888 for iOS
    if (format == null ||
        (Platform.isAndroid && format != InputImageFormat.nv21) ||
        (Platform.isIOS && format != InputImageFormat.bgra8888)) return null;

    // since format is constraint to nv21 or bgra8888, both only have one plane
    if (image.planes.length != 1) return null;
    final plane = image.planes.first;
    // compose InputImage using bytes
    return InputImage.fromBytes(
      bytes: plane.bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation, // used only in Android
        format: format, // used only in iOS
        bytesPerRow: plane.bytesPerRow, // used only in iOS
      ),
    );
  }

  /// Rebuilds every per-face structure from scratch. Called whenever the
  /// stream is (re)started or the camera changes: ids, votes and counters from
  /// the previous run describe different pixels and must not seed a new one.
  ///
  /// The frame guard's epoch is bumped first, so a detection or an inference
  /// still in flight from the old run is discarded when it lands.
  void _resetTracking() {
    _frameGuard.reset();
    _flow.reset();
    _recentScores.clear();
    // A frame still in flight from the old run returns as stale without ever
    // clearing this flag; the next run would then refuse to score anything.
    isProcessing = false;
    _clearFaceDisplay();
    if (mounted) {
      setState(() {
        _faceStatuses = const [];
        _facesDetected = 0;
      });
    }
  }

  /// True when a result computed for [epoch]/[frame] may still touch the UI.
  bool _isCurrentFrame(int epoch, int frame) =>
      mounted && _frameGuard.isCurrent(epoch, frame);

  /// Removes everything the last face left on screen: its crop, its scores,
  /// its model outputs and any name or verdict built from them. Presence is a
  /// property of a frame, so nothing derived from an absent face may stay.
  void _clearFaceDisplay() {
    _activeTrackId = null;
    _multipleFaces = false;
    croppedImage = null;
    embeddingCrop = null;
    prediction = [];
    outputModel1 = [];
    resultModel1 = [];
    outputModel2 = [];
    resultModel2 = [];
    faces = [];
    face = null;
    lastFrameReal = null;
    lastSimilarity = -1.0;
    spoofConfidence = 0.0;
    debugInfo = "";
    _recentScores.clear();
    _frameLog.clear();
    lastSharpness = 0.0;
    lastLuma = 0.0;
    motionScore = 0.0;
    _prevPixels = null;
    _geoWindow.clear();
    _planarRef = null;
    _planarMaxMotion = 0;
    _planarMaxResid = 0;
    _planarFrames = 0;
    _solidFrames = 0;
    _tintBlueSamples.clear();
    _tintAmberSamples.clear();
    _lastWindowFrames = 0;
    _lastWindowLive = 0;
    _diagnostics = _diagnosticLine(const <TrackedFace>[]);
    ref.read(imageMemoryProvider.notifier).state = null;
    ref.read(realCountProvider.notifier).state = 0;
    ref.read(fakeCountProvider.notifier).state = 0;
    ref.read(spoofConfidenceProvider.notifier).state = 0.0;
    _mc = _ModelCounts();
    _idProbes.clear();
    _flashKind = 0;
  }

  /// The one place a liveness evaluation is thrown away on this screen.
  ///
  /// [VerificationFlow.resetLiveness] clears every model prediction the flow
  /// holds: the anti-spoof windows, the majority votes, the identity votes,
  /// the last liveness decision and the per-face Live/Spoof counters. This
  /// clears the screen's copy of the same evaluation: the two visible
  /// counters, the confidence average, the last label, the model outputs, the
  /// saved-frame log and the previous person's crop. Calling it when a face
  /// disappears or is replaced is what guarantees the next face starts at 0/0
  /// rather than inheriting the previous one's numbers.
  void resetLivenessState() {
    _flow.resetLiveness();
    _clearFaceDisplay();
  }

  /// Enters NO_FACE: the frame really had no face, so the screen must say so
  /// and must not keep showing the previous person, score or crop. This is
  /// deliberately not a spoof verdict - a wall is not an attack. The counters
  /// are zero from this frame on, because the person they described is gone.
  void _enterNoFace() {
    _facesDetected = 0;
    _faceStatuses = const [];
    resetLivenessState();
    // The camera statistics keep moving while a wall is in view; the picture
    // of the last face does not.
    _diagnostics = _diagnosticLine(const <TrackedFace>[]);
    if (!_collectMode) {
      distanceMessage = "Position your face inside the camera";
      distanceColor = Colors.orange;
    }
  }

  /// One row of the research CSV. Vectors use ';' so each comma-separated
  /// column stays a single value.
  void _recordResearchFrame(FaceAssessment a, {String skip = ""}) {
    String vec(List<double> v) =>
        v.map((double x) => x.toStringAsFixed(6)).join(";");
    _lastWindowFrames = a.antiSpoofFrames;
    _lastWindowLive = a.antiSpoofLiveVotes;
    if (a.primary) {
      _primaryFrames = a.antiSpoofFrames;
      _primaryState = a.state;
      _primarySkip = skip;
    }
    if (!kResearchBuild || !a.primary) return;
    _researchLog.add(<String>[
      DateTime.now().millisecondsSinceEpoch.toString(),
      "$_frameImageW",
      "$_frameImageH",
      "$_frameCropW",
      "$_frameCropH",
      skip.isEmpty ? vec(_frameLogits1) : "",
      skip.isEmpty ? vec(_frameProbs1) : "",
      skip.isEmpty ? vec(_frameLogits2) : "",
      skip.isEmpty ? vec(_frameProbs2) : "",
      skip.isEmpty ? _frameFused.toStringAsFixed(6) : "",
      _liveThreshold.toStringAsFixed(2),
      skip.isEmpty ? (_frameLive ? "live" : "spoof") : "skip",
      "${a.antiSpoofFrames}",
      "${a.antiSpoofLiveVotes}",
      a.verdict?.kind.name ?? "",
      skip,
      _shown,
    ].join(","));
  }

  /// The diagnostic strip: frame counts, model runs and closed decisions are
  /// three different things and are reported as such. Tracker ids stay here
  /// and in the CSV, never in the face rows.
  String _diagnosticLine(List<TrackedFace> visible) {
    final SessionCounters c = _flow.counters;
    final String ids = visible.map((TrackedFace t) => t.id).join(",");
    return "$kFirstModelName + $kSecondModelName\n"
        "thr ${_liveThreshold.toStringAsFixed(2)} · "
        "window $_decisionFrames frames · last frame "
        "m1 ${_lastModel1Real.toStringAsFixed(2)} "
        "m2 ${_lastModel2Real.toStringAsFixed(2)} "
        "fused ${_lastFusedScore.toStringAsFixed(2)} "
        "${_lastFrameLive ? "LIVE" : "SPOOF"}\n"
        "window ${_lastWindowFrames}/$_decisionFrames · "
        "${_lastWindowLive} live votes\n"
        "${c.frames} frames · ${c.emptyFrames} empty · "
        "${c.inferences} inferences (${c.liveInferences} live / "
        "${c.spoofInferences} spoof)\n"
        "windows ${c.acceptedWindows} ok / ${c.spoofWindows} spoof / "
        "${c.unknownWindows} unknown${ids.isEmpty ? "" : " · tracks $ids"}";
  }

  /// Reads the enrolled identities once per run. Recognition never writes to
  /// this list; registration is the only path that adds an identity, and the
  /// next stream picks it up.
  Future<void> _loadGallery() async {
    try {
      final List<FaceData> rows =
          await ref.read(databaseProvider).faceEmbeddingsDao.getAllFaces();
      _gallery = GalleryStore.fromRows(rows);
      _galleryRows = <int, FaceData>{
        for (final FaceData row in rows)
          if (row.id != null) row.id!: row,
      };
      registeredFaces = _gallery.length;
    } catch (ex) {
      debugPrint("Could not load enrolled faces: $ex");
      _gallery = const [];
      _galleryRows = const {};
      registeredFaces = 0;
    }
  }

  Future<void> _processImage(
      CameraImage? image, CameraDescription camera, List<Face> detected,
      {required int epoch, required int frame}) async {
    if (image == null) return;
    if (!_isCurrentFrame(epoch, frame)) return;
    _lastFrameImage = image;
    _lastFrameCamera = camera;
    try {
      // Association is by box overlap, with ML Kit's id as a hint only. Its
      // ids are reused when a face is re-acquired, so an id alone used to let
      // one person's votes continue under another person's face.
      final List<TrackedFace> visible = _flow.observe(
        <FaceDetection>[
          for (final Face f in detected)
            FaceDetection(
              box: FaceRect(
                f.boundingBox.left.toDouble(),
                f.boundingBox.top.toDouble(),
                f.boundingBox.width.toDouble(),
                f.boundingBox.height.toDouble(),
              ),
              mlKitId: f.trackingId,
              rollDegrees: f.headEulerAngleZ ?? 0,
            ),
        ],
        DateTime.now(),
        collectMode: _collectMode,
      );
      if (!_isCurrentFrame(epoch, frame)) return;

      if (visible.isEmpty) {
        // No face is a result in its own right: NO_FACE, no verdict, no
        // attempt, and nothing of the previous person left on screen.
        if (mounted) {
          setState(() {
            _enterNoFace();
            isProcessing = false;
          });
        } else {
          _enterNoFace();
        }
        return;
      }

      // A frame with more than one face cannot be attributed to one person,
      // so liveness scoring is paused until exactly one face is back. On the
      // way in and on the way out the evaluation is thrown away: the faces on
      // screen before and after the interruption are not the same evidence.
      if (_flow.visibleFaces > 1) {
        if (!_multipleFaces) {
          resetLivenessState();
          _multipleFaces = true;
        }
        if (mounted) {
          setState(() {
            _facesDetected = _flow.visibleFaces;
            _faceStatuses = const [];
            _diagnostics = _diagnosticLine(visible);
            distanceMessage = "";
            isProcessing = false;
            iteration = iteration + 1;
          });
        }
        return;
      }
      if (_multipleFaces) {
        resetLivenessState();
        _multipleFaces = false;
        faces = detected;
        face = null;
        _activeTrackId = visible.first.id;
      }

      final int primaryId = visible.first.id;
      if (primaryId != _activeTrackId) {
        // A different face owns the evaluation now. Its counters and every
        // buffer behind them restart together; the tracker keeps following
        // the pixels, so the same face is not mistaken for a new one.
        resetLivenessState();
        _activeTrackId = primaryId;
      }
      // This frame's results belong to the evaluation that is current now.
      // Anything that lands after another reset is dropped below.
      final int generation = _flow.generation;
      faces = detected;
      face = _largestFace(detected);

      final double frameArea = (image.width * image.height).toDouble();
      final List<FaceStatusLine> statuses = <FaceStatusLine>[];

      for (final TrackedFace track in visible) {
        if (!_isCurrentFrame(epoch, frame)) return;
        final bool primary = track.id == visible.first.id;

        final double areaRatio = track.box.area / frameArea;
        if (primary) print('FACESIZE | area ${areaRatio.toStringAsFixed(3)}');
        if (!_collectMode &&
            (areaRatio < _minFaceAreaRatio || areaRatio > _maxFaceAreaRatio)) {
          // A different framing is different evidence: nothing voted from
          // further away or nearer may count towards this face's verdict.
          final FaceAssessment refused = _flow.refuse(
            track: track,
            primary: primary,
            reason: areaRatio < _minFaceAreaRatio
                ? "move closer"
                : "move a little away",
            generation: generation,
          );
          statuses.add(_statusLine(refused));
          if (primary && mounted) {
            setState(() {
              distanceMessage = areaRatio < _minFaceAreaRatio
                  ? "Move closer to the camera"
                  : "Move a little away from the camera";
              distanceColor = Colors.orange;
            });
          }
          continue;
        }
        if (!_collectMode && primary) {
          final Face? lf = _largestFace(detected);
          final double pitch = lf?.headEulerAngleX ?? 0.0;
          final double yaw = lf?.headEulerAngleY ?? 0.0;
          final double? roll = _eyeLineDeg(lf);
          final double? eyeL = lf?.leftEyeOpenProbability;
          final double? eyeR = lf?.rightEyeOpenProbability;
          final bool badRoll = roll != null && roll.abs() > _maxRollDeg;
          final bool covered = eyeL != null && eyeR != null &&
              eyeL < _minEyeOpen && eyeR < _minEyeOpen;
          final bool badPitch = pitch.abs() > _maxPitchDeg;
          final bool outOfRange =
              badRoll || badPitch || yaw.abs() > _maxYawDeg || covered;
          _gateStreak = outOfRange ? _gateStreak + 1 : 0;
          if (outOfRange && _gateStreak >= _gateFramesNeeded) {
            final String msg = badRoll
                ? "Hold your phone upright"
                : covered
                    ? "Keep your face uncovered"
                    : badPitch
                        ? "Hold the phone at eye level"
                        : "Look straight at the camera";
            print('GATE b2179 | $msg | roll ${roll?.toStringAsFixed(1)} '
                'pitch ${pitch.toStringAsFixed(1)} yaw ${yaw.toStringAsFixed(1)} '
                'eyes ${eyeL?.toStringAsFixed(2)}/${eyeR?.toStringAsFixed(2)}');
            final FaceAssessment refused = _flow.refuse(
              track: track,
              primary: primary,
              reason: msg.toLowerCase(),
              generation: generation,
            );
            statuses.add(_statusLine(refused));
            if (mounted) {
              setState(() {
                distanceMessage = msg;
                distanceColor = Colors.orange;
              });
            }
            continue;
          }
        }
        if (primary &&
            !_collectMode &&
            distanceMessage != "Good distance, hold still" &&
            mounted) {
          setState(() {
            distanceMessage = "Good distance, hold still";
            distanceColor = Colors.green;
          });
        }

        _FaceFrameResult result;
        try {
          result = await _extractFaceData(track.box, image, camera,
              primary: primary, epoch: epoch, frame: frame,
              mlFace: _faceFor(track.box, detected),
              levelDeg: primary ? _eyeLineDeg(_largestFace(detected)) : null);
        } catch (ex) {
          // One unreadable face must not stop the other faces or leave the
          // stream paused.
          debugPrint("Face ${track.id} failed: $ex");
          statuses.add(FaceStatusLine(track.id, "frame error", Colors.red,
              primary: primary));
          continue;
        }
        if (!_isCurrentFrame(epoch, frame)) return;
        // The face was reset while its crop was being scored. This result
        // describes the person who is gone; it must not paint or count.
        if (!_flow.isCurrentGeneration(generation)) continue;

        if (result.skipped != null) {
          // A frame refused by the quality gate is not evidence either way: it
          // adds no vote and, unlike a lost face, does not wipe the window.
          final FaceAssessment assessment = _flow.record(
            track: track,
            primary: primary,
            live: false,
            skipped: result.skipped,
            generation: generation,
          );
          statuses.add(_statusLine(assessment));
          _recordResearchFrame(assessment, skip: result.skipped!);
          continue;
        }

        final bool frameReal = result.isReal!;
        MatchOutcome? outcome;
        if (_gallery.isNotEmpty) {
          // Identity is measured on every scored frame, not only on frames
          // the anti-spoof pair called live. Counting only live frames left a
          // live registered user with fewer than confirmVotes identity votes
          // whenever a few frames dipped below the liveness line, and the
          // attempt ended "not registered". Safety is unchanged: the verdict
          // still requires the 10-frame liveness window to pass (a spoofed
          // window is rejected whatever identity it points at, FaceSession).
          try {
            // No landmarks, no identity vote for this frame: an unaligned
            // crop is not what ArcFace was calibrated on.
            if (result.alignLm == null || result.alignSrc == null) {
              throw StateError("no landmarks for alignment");
            }
            final List<double> probe = await FaceEmbedding1.instance
                .getAlignedEmbedding(result.alignSrc!, result.alignLm!);
            if (!_isCurrentFrame(epoch, frame)) return;
            outcome = matchGallery(probe, _gallery, _flow.thresholds);
            if (primary) lastSimilarity = outcome.best;
            if (primary && outcome.accepted && outcome.entry != null) {
              (_idProbes[outcome.entry!.id] ??= <List<double>>[]).add(probe);
            }
            if (primary) {
              _diagIdBest = outcome.best;
              _diagIdSecond = outcome.second;
              print('IDENTITY b2179 | gallery ${_gallery.length} | best ${outcome.entry?.name} '
                  '${outcome.best.toStringAsFixed(3)} | second ${outcome.second.toStringAsFixed(3)} '
                  '| accepted ${outcome.accepted}');
            }
          } catch (ex) {
            debugPrint("Identity pass failed: $ex");
          }
        }
        if (!_isCurrentFrame(epoch, frame)) return;
        if (!_flow.isCurrentGeneration(generation)) continue;

        final FaceAssessment assessment = _flow.record(
          track: track,
          primary: primary,
          live: frameReal,
          identityOutcome: outcome,
          collectMode: _collectMode,
          generation: generation,
          score: result.score,
          threshold: _liveThreshold,
        );
        statuses.add(_statusLine(assessment));
        _recordResearchFrame(assessment);

        if (_collectMode) continue;

        if (primary) lastFrameReal = frameReal;

        final FaceVerdict? verdict = assessment.verdict;
        if (verdict == null) continue;

        switch (verdict.kind) {
          case FaceVerdictKind.spoof:
            // An anti-spoof verdict is final: no amount of matching, not even
            // a name confirmed earlier in the window, can override it.
            if (primary) {
              await _finishSpoof(verdict.liveVotes);
              return;
            }
            statuses[statuses.length - 1] = FaceStatusLine(
                track.id, "SPOOF — window verdict", Colors.red,
                primary: primary);
            break;
          case FaceVerdictKind.accepted:
            if (primary && _kFlatVeto && _isFlatFace()) {
              await _finishSpoof(verdict.liveVotes);
              return;
            }
            if (primary) {
              await _finishIdentity(verdict.identity!, verdict.liveVotes);
              return;
            }
            break;
          case FaceVerdictKind.unknown:
            if (primary && _kFlatVeto && _isFlatFace()) {
              await _finishSpoof(verdict.liveVotes);
              return;
            }
            if (primary) {
              await _finishUnknown(verdict.liveVotes);
              return;
            }
            break;
        }
      }

      if (!_isCurrentFrame(epoch, frame)) return;
      if (!_collectMode) {
        // The counters are the primary face's own, never a sum over people
        // who happen to be in frame together.
        ref.read(realCountProvider.notifier).state = _flow.liveInferences;
        ref.read(fakeCountProvider.notifier).state = _flow.spoofInferences;
      }
      if (mounted) {
        setState(() {
          _faceStatuses = List<FaceStatusLine>.unmodifiable(statuses);
          _facesDetected = _flow.visibleFaces;
          _diagnostics = _diagnosticLine(visible);
          isProcessing = false;
          iteration = iteration + 1;
        });
      }
    } catch (ex, stack) {
      debugPrintStack(stackTrace: stack, label: ex.toString());
      if (mounted) {
        setState(() {
          isProcessing = false;
        });
      }
    }
  }

  Face? _largestFace(List<Face> detected) {
    if (detected.isEmpty) return null;
    return detected.reduce((Face a, Face b) =>
        a.boundingBox.width * a.boundingBox.height >
                b.boundingBox.width * b.boundingBox.height
            ? a
            : b);
  }

  /// One row per face. The tracker id stays in the diagnostics; a person reads
  /// what the face is, not which number the tracker gave it.
  FaceStatusLine _statusLine(FaceAssessment assessment) {
    final int trackId = assessment.track.id;
    final bool primary = assessment.primary;
    if (_collectMode) {
      return FaceStatusLine(trackId, "sample mode", Colors.blue,
          primary: primary);
    }
    if (assessment.skipped != null) {
      return FaceStatusLine(trackId, assessment.skipped!, Colors.orange,
          primary: primary);
    }
    switch (assessment.state) {
      case CameraState.identityConfirmed:
        final IdentityDecision? decision = assessment.identity;
        final String name =
            decision?.name ?? "identity ${decision?.identityId}";
        return FaceStatusLine(trackId, "$name — LIVE", Colors.green,
            primary: primary);
      case CameraState.faceNotRegistered:
        return FaceStatusLine(
            trackId, "Unknown — NOT REGISTERED", Colors.deepOrange,
            primary: primary);
      case CameraState.faceRecognitionChecking:
        return FaceStatusLine(
            trackId,
            "Checking identity — ${assessment.identity?.votes ?? 0}/"
            "${_flow.thresholds.confirmVotes}",
            Colors.blueGrey,
            primary: primary);
      case CameraState.spoofDetected:
        return FaceStatusLine(trackId, "SPOOF — current frame", Colors.red,
            primary: primary);
      case CameraState.faceQualityInsufficient:
        return FaceStatusLine(trackId, "frame quality too low", Colors.orange,
            primary: primary);
      case CameraState.initializing:
      case CameraState.noFace:
      case CameraState.faceDetected:
      case CameraState.antiSpoofChecking:
        return FaceStatusLine(
            trackId,
            "Checking liveness — ${assessment.antiSpoofFrames}/"
            "${_flow.frames}",
            Colors.blueGrey,
            primary: primary);
    }
  }

  Future<void> _stopStream() async {
    try {
      if (_controller?.value.isStreamingImages ?? false) {
        await _controller!.stopImageStream();
      }
    } catch (ex) {
      debugPrint("Could not stop the stream: $ex");
    }
  }

  /// Writes the crop that was actually scored plus the full frame, so a wrong
  /// verdict on a phone can be traced back to what the model saw.
  Future<void> _saveVerdictSnapshot(bool verdictReal, int liveVotes) async {
    final Uint8List? crop128 = ref.read(imageMemoryProvider);
    if (crop128 == null) return;
    try {
      final int ts = DateTime.now().millisecondsSinceEpoch;
      final double s1 =
          resultModel1 == null ? 0.0 : (resultModel1![1] as num).toDouble();
      final double s2 =
          resultModel2 == null ? 0.0 : (resultModel2![1] as num).toDouble();
      final String tag = "${_shown}_${verdictReal ? "real" : "fake"}_$_buildId"
          "_${ts}_v$liveVotes"
          "_a${s1.toStringAsFixed(2)}_b${s2.toStringAsFixed(2)}";
      await SampleSaver.saveJpeg("verdict_$tag.png", crop128);
      final Image.Image? full = await _decodeLastFrame();
      if (full != null) {
        final Uint8List frameJpg =
            Uint8List.fromList(Image.encodeJpg(full, quality: 92));
        await SampleSaver.saveJpeg("verdict_${tag}_frame.jpg", frameJpg);
      }
    } catch (ex) {
      debugPrint("Could not save diagnostic crop: $ex");
    }
  }

  void _resetProviders() {
    // Invalidate, not refresh: every verdict starts the next attempt from the
    // providers' defaults, and the return values are deliberately unused.
    ref.invalidate(fakeCountProvider);
    ref.invalidate(realCountProvider);
    ref.invalidate(spoofConfidenceProvider);
  }

  /// The face shown on the result screen: the tight crop, PNG encoded.
  Uint8List? _resultFacePng() {
    try {
      final Image.Image? face = embeddingCrop ?? croppedImage;
      if (face != null) return Uint8List.fromList(Image.encodePng(face));
    } catch (_) {}
    return ref.read(imageMemoryProvider);
  }

  void _finishWith(VerifyOutcome outcome) {
    _resetProviders();
    _resetTracking();
    if (mounted) Navigator.pop(context, outcome);
  }

  Future<void> _finishSpoof(int liveVotes) async {
    await _stopStream();
    await _countAttempt(live: false);
    _verdictSummary =
        "REJECTED — anti-spoof window: $liveVotes/$_decisionFrames live frames";
    await _saveVerdictSnapshot(false, liveVotes);
    await _flushFrameLog();
    _finishWith(VerifyOutcome(VerifyResultKind.spoof,
        facePng: _resultFacePng(), at: DateTime.now(),
        diagnostics: _resultDiag(_diagWindow.isEmpty ? 'noface' : 'liveness')));
  }

  Future<void> _finishUnknown(int liveVotes) async {
    await _stopStream();
    await _countAttempt(live: true);
    _verdictSummary = "REJECTED — live window ($liveVotes/$_decisionFrames) "
        "but identity not confirmed";
    await _saveVerdictSnapshot(true, liveVotes);
    await _flushFrameLog();
    _finishWith(VerifyOutcome(VerifyResultKind.notRegistered,
        facePng: _resultFacePng(), at: DateTime.now(),
        diagnostics: _resultDiag(_diagWindow.isEmpty ? 'noface' : 'identity')));
  }

  /// The ML Kit face whose box centre is nearest the tracked box.
  static Face? _faceFor(FaceRect box, List<Face> detected) {
    Face? best;
    double bestD = double.infinity;
    final double cx = box.left + box.width / 2, cy = box.top + box.height / 2;
    for (final Face f in detected) {
      final double dx = f.boundingBox.center.dx - cx;
      final double dy = f.boundingBox.center.dy - cy;
      final double d = dx * dx + dy * dy;
      if (d < bestD) {
        bestD = d;
        best = f;
      }
    }
    return best;
  }

  /// Learn-over-time: a confirmed, live check-in adds its most novel frame to
  /// the person's samples (see GalleryLearning). Never blocks the result.
  Future<void> _learnFromCheckIn(IdentityDecision decision) async {
    try {
      final int? id = decision.identityId;
      if (id == null) return;
      final List<List<double>> frames = _idProbes[id] ?? const [];
      GalleryEntry? entry;
      for (final GalleryEntry e in _gallery) {
        if (e.id == id) entry = e;
      }
      if (entry == null) return;
      final List<List<double>>? updated =
          GalleryLearning.learn(entry.samples, frames);
      if (updated == null) {
        print('LEARN b2179 | ${entry.name} | nothing new (${entry.samples.length} samples)');
        return;
      }
      await ref.read(databaseProvider).faceEmbeddingsDao.updateSamples(id, updated, relit: entry.relit);
      print('LEARN b2179 | ${entry.name} | samples ${entry.samples.length} -> ${updated.length}');
    } catch (ex) {
      debugPrint("Could not learn from check-in: $ex");
    }
  }

  Future<void> _finishIdentity(IdentityDecision decision, int liveVotes) async {
    await _stopStream();
    await _countAttempt(live: true);
    _verdictSummary = "ACCEPTED — live window ($liveVotes/$_decisionFrames) "
        "and identity confirmed";
    await _learnFromCheckIn(decision);
    await _saveVerdictSnapshot(true, liveVotes);
    await _flushFrameLog();
    _finishWith(VerifyOutcome(VerifyResultKind.verified,
        name: decision.name,
        matchScore: decision.best,
        facePng: _resultFacePng(),
        at: DateTime.now(),
        diagnostics: _resultDiag('ok', decision: decision)));
  }

  /// Scores one face. Returns the padded crop the anti-spoof pair saw, the
  /// tight crop the identity model sees, and this frame's verdict.
  ///
  /// The globals that drive the on-screen diagnostic are updated only for the
  /// [primary] face, so the panel keeps describing the largest face instead of
  /// whichever face happened to be scored last.
  Future<_FaceFrameResult> _extractFaceData(
      FaceRect box, CameraImage image, CameraDescription camera,
      {required bool primary, required int epoch, required int frame,
      double? levelDeg, Face? mlFace}) async {
    final DeviceOrientation orientation =
        _controller?.value.deviceOrientation ?? DeviceOrientation.portraitUp;
    // The same rotation the detector was given, so its boxes address the
    // same pixels as the decoder.
    final int rotation = cameraRotationDegrees(camera, orientation);
    final ({int width, int height}) frameSize =
        uprightFrameSize(image.width, image.height, rotation);

    final FaceBox detectorBox = FaceBox(box.left.round(), box.top.round(),
        box.width.round(), box.height.round());
    // The framing the models were trained on: training crops grow the
    // detector box by 20% of its width and 30% of its height
    // (training/tools/build_corpus.py, extract_frames.py).
    final FaceBox padBox = paddedFaceBox(detectorBox, frameSize.width,
        frameSize.height, _antiSpoofPadX, _antiSpoofPadY);
    // Identity: the tight detector box, the framing RegisterFaceScreen stores
    // the enrolled embedding with.
    final FaceBox tightBox =
        paddedFaceBox(detectorBox, frameSize.width, frameSize.height, 0.0, 0.0);
    final FaceBox wideBox = wideFaceBox(
        detectorBox, frameSize.width, frameSize.height, _wideScale);

    // A tilted phone gives a tilted face; the models and the identity network
    // were trained on upright faces. The decoder samples every crop rotated
    // about the face centre so the eyes are level (camera_decode FaceLevel).
    final FaceLevel? level = (levelDeg != null && levelDeg.abs() >= _minLevelDeg)
        ? FaceLevel(levelDeg, detectorBox.left + detectorBox.width / 2.0,
            detectorBox.top + detectorBox.height / 2.0)
        : null;

    // Only the face rectangle is decoded, not the whole 720p frame. The tight
    // crop is cut out of the padded one, which always contains it.
    final Image.Image padded =
        decodeUprightRect(image, rotation, padBox, level: level);
    final Image.Image tight = Image.copyCrop(
      padded,
      tightBox.left - padBox.left,
      tightBox.top - padBox.top,
      tightBox.width,
      tightBox.height,
    );
    if (primary && _isCurrentFrame(epoch, frame)) {
      croppedImage = padded;
      embeddingCrop = tight;
    }
    // Identity (ArcFace) is aligned on the five landmarks, which already
    // undoes any tilt, so it uses the un-levelled crop.
    final Image.Image alignSrc = level == null
        ? padded
        : decodeUprightRect(image, rotation, padBox);
    final List<List<double>>? alignLm = mlFace == null
        ? null
        : arcLandmarks(mlFace,
            offX: padBox.left.toDouble(), offY: padBox.top.toDouble());

    cv.Mat? source;
    cv.Mat? input;
    cv.Mat? wideSource;
    cv.Mat? wideInput;
    try {
      source = imageToMat(padded);
      input = await _modelInput(source);

      if (primary && _isCurrentFrame(epoch, frame)) {
        // PNG, not JPEG: this buffer is both the thumbnail and the file saved
        // with each verdict, and a lossless copy is the only way to score on a
        // desk exactly what the phone scored in the room.
        final (bool success, Uint8List imageBytes) =
            await cv.imencodeAsync(".png", input);
        if (success && _isCurrentFrame(epoch, frame)) {
          ref.read(imageMemoryProvider.notifier).state = imageBytes;
          _cropSeq++;
        }

        // Micro-motion between consecutive processed frames. A live face
        // drifts and shifts slightly; a held-up photo or screen stays far more
        // static.
        final Uint8List pixels = input.data;
        if (_prevPixels != null && _prevPixels!.length == pixels.length) {
          int sum = 0;
          for (int i = 0; i < pixels.length; i++) {
            sum += (pixels[i] - _prevPixels![i]).abs();
          }
          motionScore = sum / pixels.length;
        }
        _prevPixels = Uint8List.fromList(pixels);
      }

      // Quality gate per face. A skipped frame is neither live nor fake: it
      // never reaches the counters or a vote window.
      final FrameQualityResult quality = await FrameQuality.ofMat(input);
      if (primary && _isCurrentFrame(epoch, frame)) {
        lastSharpness = quality.sharpness;
        lastLuma = quality.luma;
      }
      if (!quality.ok) {
        return _FaceFrameResult(
            paddedCrop: padded, tightCrop: tight, skipped: quality.reason,
            alignSrc: alignSrc, alignLm: alignLm);
      }

      // The crop is already upright (the decoder uses the same rotation the
      // detector was given), so score it once. Trying all four rotations and
      // keeping the best live score only gave spoofs extra chances to pass.
      final List<double> logits1 = await FaceEmbedding1.instance
          .getDataFromModel1(input.clone()) as List<double>;
      // Slot 2 scores the wide (4x) view of the same frame.
      wideSource =
          imageToMat(decodeUprightRect(image, rotation, wideBox, level: level));
      wideInput = await _modelInput(wideSource);
      final List<double> logits2 = await FaceEmbedding1.instance
          .getDataFromModel2(wideInput.clone()) as List<double>;
      final List<double> p1 = softmax(logits1);
      final List<double> p2 = softmax(logits2);

      // The models decide. Both slots score the same padded crop, and the two
      // are averaged rather than max-ed. Taking the larger of the two let
      // whichever model was over-confident on a given tone decide alone.
      // v2.1.0 research build: v3cd models + logistic fusion fitted on
      // validation only (research/dart/fusion_rules.dart).
      final double score = FusionRules.equalLogit(p1[1], p2[1]); // v2.2.9: v3k slot 1 + v2.10 slot 2, equal logit weights
      final bool isReal = score >= _liveThreshold;
      final int label = isReal ? 1 : 0;
      
      // DEBUG: Print scores to logcat
      if (_kDumpCrops && primary && _isCurrentFrame(epoch, frame)) {
        // v2.1.7 data build: save both exact model inputs + scores for every scored frame
        final int ts = DateTime.now().millisecondsSinceEpoch;
        final tag = "dump_${ts}_m1_${p1[1].toStringAsFixed(2)}_m2_${p2[1].toStringAsFixed(2)}";
        final (bool ok1, Uint8List b1) = await cv.imencodeAsync(".png", input);
        final (bool ok2, Uint8List b2) = await cv.imencodeAsync(".png", wideInput);
        if (ok1) SampleSaver.saveJpeg("${tag}_c1.png", b1);
        if (ok2) SampleSaver.saveJpeg("${tag}_c2.png", b2);
      }
      if (primary && _isCurrentFrame(epoch, frame)) {
        print('ANTISPOOF b2179 | Model1: ${p1[1].toStringAsFixed(4)} | Model2: ${p2[1].toStringAsFixed(4)} | Fusion: ${score.toStringAsFixed(4)} | Decision: ${isReal ? "LIVE" : "SPOOF"}');
      }

      if (primary && _isCurrentFrame(epoch, frame)) {
        outputModel1 = p1;
        outputModel2 = p2;
        prediction = List<double>.from(p1);
        resultModel1 = outputModel1;
        resultModel2 = outputModel2;
        // Shown confidence is the mean of the last few frames, so it tracks
        // the camera instead of latching at the last accepted frame.
        _recentScores.add(score);
        if (_recentScores.length > _scoreWindow) _recentScores.removeAt(0);
        _diagWindow.add(<double>[p1[1], p2[1], score, lastLuma]);
        // v2.1.1 hidden 3D cue, log only: nose parallax vs eye-mouth plane.
        if (mlFace != null) {
          final Point<int>? re = mlFace.landmarks[FaceLandmarkType.rightEye]?.position;
          final Point<int>? le = mlFace.landmarks[FaceLandmarkType.leftEye]?.position;
          final Point<int>? mb = mlFace.landmarks[FaceLandmarkType.bottomMouth]?.position;
          final Point<int>? nb = mlFace.landmarks[FaceLandmarkType.noseBase]?.position;
          if (re != null && le != null && mb != null && nb != null) {
            final List<double>? uv = DepthCue.noseCoords(
                <double>[re.x.toDouble(), re.y.toDouble()],
                <double>[le.x.toDouble(), le.y.toDouble()],
                <double>[mb.x.toDouble(), mb.y.toDouble()],
                <double>[nb.x.toDouble(), nb.y.toDouble()]);
            if (uv != null) {
              _geoWindow.add(<double>[uv[0], uv[1], mlFace.headEulerAngleY ?? 0, mlFace.headEulerAngleX ?? 0]);
              final List<List<double>> pts = <List<double>>[];
              for (final FaceContourType t in _planarTypes) {
                final FaceContour? fc = mlFace.contours[t];
                if (fc != null) {
                  for (final Point<int> q in fc.points) { pts.add(<double>[q.x.toDouble(), q.y.toDouble()]); }
                }
              }
              final double sc = mlFace.boundingBox.width.toDouble();
              if (pts.length >= 60 && sc > 1) {
                if (_planarRef == null || _planarRef!.length != pts.length) {
                  _planarRef = pts;
                } else {
                  final PlanarFit pf = PlanarCheck.fit(_planarRef!, pts, sc);
                  _planarMaxMotion = math.max(_planarMaxMotion, pf.motion);
                  _planarMaxResid = math.max(_planarMaxResid, pf.planarResidual);
                  final int cls = PlanarCheck.classify(pf);
                  if (cls == 1) _planarFrames++;
                  if (cls == -1) _solidFrames++;
                  print('PLANAR | n ${pts.length} motion ${pf.motion.toStringAsFixed(4)} resid ${pf.planarResidual.toStringAsFixed(4)} '
                      '| plane $_planarFrames solid $_solidFrames | fused ${score.toStringAsFixed(3)}');
                }
              }
              if (_geoWindow.length > _decisionFrames) _geoWindow.removeAt(0);
              final double ru = DepthCue.range(_geoWindow.map((g) => g[0]).toList());
              final double rv = DepthCue.range(_geoWindow.map((g) => g[1]).toList());
              final double ry = DepthCue.range(_geoWindow.map((g) => g[2]).toList());
              final double rp = DepthCue.range(_geoWindow.map((g) => g[3]).toList());
              print('GEO3D | u ${uv[0].toStringAsFixed(4)} v ${uv[1].toStringAsFixed(4)} '
                  'yaw ${(mlFace.headEulerAngleY ?? 0).toStringAsFixed(1)} pitch ${(mlFace.headEulerAngleX ?? 0).toStringAsFixed(1)} '
                  '| win ${_geoWindow.length} ru ${ru.toStringAsFixed(4)} rv ${rv.toStringAsFixed(4)} '
                  'ryaw ${ry.toStringAsFixed(1)} rpitch ${rp.toStringAsFixed(1)} | fused ${score.toStringAsFixed(3)}');
            }
          }
        }
        if (_diagWindow.length > _decisionFrames) _diagWindow.removeAt(0);
        final double smoothed =
            _recentScores.reduce((double a, double b) => a + b) /
                _recentScores.length;
        ref.read(spoofConfidenceProvider.notifier).state = smoothed;
        // Per-frame model votes shown on screen: each model on its own at the
        // same threshold, and the fused score the decision uses.
        if (mounted) {
          setState(() => _mc.add(
              m1: p1[1] >= 0.5,
              m2: p2[1] >= 0.5,
              fused: isReal));
        }
        _frameLog.add(<dynamic>[
          DateTime.now().millisecondsSinceEpoch,
          image.width,
          image.height,
          p1[0],
          p1[1],
          p1[2],
          p2[0],
          p2[1],
          p2[2],
          score,
          label,
          lastSharpness.toStringAsFixed(1),
          lastLuma.toStringAsFixed(1),
          motionScore.toStringAsFixed(1),
          _shown,
        ].join(","));

        if (mounted) {
          setState(() {
            _lastModel1Real = p1[1];
            _lastModel2Real = p2[1];
            _lastFusedScore = score;
            _lastFrameLive = isReal;
            // Research-only frame record: the exact tensor geometry and the
            // raw logits behind the softmax, so a phone session can be replayed
            // offline without guessing which crop the model saw.
            if (kResearchBuild) {
              _frameImageW = image.width;
              _frameImageH = image.height;
              _frameCropW = input?.cols ?? 0;
              _frameCropH = input?.rows ?? 0;
              _frameLogits1 = List<double>.from(logits1);
              _frameLogits2 = List<double>.from(logits2);
              _frameProbs1 = List<double>.from(p1);
              _frameProbs2 = List<double>.from(p2);
              _frameFused = score;
              _frameLive = isReal;
            }
            debugInfo = "$_buildTag\n"
                "models $kFirstModelName + $kSecondModelName\n"
                "shown $_shown\n"
                "m1 ${p1.map((double v) => v.toStringAsFixed(2)).join(" ")}\n"
                "m2 ${p2.map((double v) => v.toStringAsFixed(2)).join(" ")}\n"
                "p(real) ${p1[1].toStringAsFixed(3)} / "
                "${p2[1].toStringAsFixed(3)}\n"
                "fused ${score.toStringAsFixed(3)}  "
                "thr ${_liveThreshold.toStringAsFixed(2)}  "
                "frame ${isReal ? "LIVE" : "SPOOF"} ($label)\n"
                "sharp ${lastSharpness.toStringAsFixed(0)}  luma ${lastLuma.toStringAsFixed(0)}\n"
                "motion ${motionScore.toStringAsFixed(1)}";
          });
        }
      }

      return _FaceFrameResult(
          paddedCrop: padded, tightCrop: tight, isReal: isReal, score: score,
          alignSrc: alignSrc, alignLm: alignLm);
    } finally {
      // Every path frees both Mats, including the quality-gate skip that used
      // to leave them allocated.
      input?.release();
      input?.dispose();
      source?.release();
      source?.dispose();
      wideInput?.release();
      wideInput?.dispose();
      wideSource?.release();
      wideSource?.dispose();
    }
  }

  /// BGR Mat of the padded crop, resized to the 128 px model input.
  /// INTER_AREA when downscaling averages every source pixel, the way the
  /// camera stream's own resize does; INTER_LINEAR samples a few of them and
  /// aliases the screen texture the model is supposed to look at.
  Future<cv.Mat> _modelInput(cv.Mat source) async {
    const int size = 128;
    final cv.Mat out = cv.Mat.empty();
    await cv.resizeAsync(
      source,
      (size, size),
      dst: out,
      interpolation: source.rows > size ? cv.INTER_AREA : cv.INTER_LINEAR,
    );
    return out;
  }

  int _sampleSeq = 0;

  /// Starts writing one crop every 0.5 s under [label] until stopped.
  void _startAuto(String label) {
    _autoTimer?.cancel();
    _autoLastCropSeq = -1;
    setState(() {
      _autoLabel = label;
      _autoCount = 0;
      _autoSkipped = 0;
    });
    _autoTimer =
        Timer.periodic(const Duration(milliseconds: 500), (_) => _autoTick());
    Fluttertoast.showToast(msg: "Auto $label started - one crop every 0.5 s");
  }

  void _stopAuto({bool announce = true}) {
    if (_autoTimer == null) return;
    _autoTimer?.cancel();
    _autoTimer = null;
    if (!mounted) return;
    setState(() {
      _autoLabel = null;
    });
    if (announce) {
      Fluttertoast.showToast(msg: "Auto stopped - $_autoCount crops saved");
    }
  }

  Future<void> _autoTick() async {
    final String? label = _autoLabel;
    if (label == null || _autoWriting) return;
    final Uint8List? crop = ref.read(imageMemoryProvider);
    if (crop == null || _lastFrameImage == null) return;
    // Same crop as last tick means the stream has not produced a new face
    // frame yet; writing it again would only duplicate a training sample.
    if (_cropSeq == _autoLastCropSeq) {
      if (mounted) setState(() => _autoSkipped++);
      return;
    }
    _autoLastCropSeq = _cropSeq;
    _autoWriting = true;
    final Image.Image? frame = await _decodeLastFrame();
    if (frame == null) {
      _autoWriting = false;
      return;
    }
    final String name = _sampleName(label, "auto$_autoCount");
    try {
      final frameJpg = Uint8List.fromList(Image.encodeJpg(frame, quality: 92));
      await SampleSaver.saveJpeg("${name}_frame.jpg", frameJpg);
      final String path =
          await SampleSaver.saveJpeg("${name}_crop128.png", crop) ??
              "$_samplesDir/${name}_crop128.png";
      if (!mounted) return;
      setState(() {
        _autoCount++;
        _lastSavedPath = path;
        _sampleCounts = {
          ..._sampleCounts,
          label: (_sampleCounts[label] ?? 0) + 1,
        };
      });
    } catch (ex) {
      debugPrint("Auto-capture write failed: $ex");
      if (mounted) {
        setState(() {
          _autoSkipped++;
        });
      }
    } finally {
      _autoWriting = false;
    }
  }

  /// Reads back the folder path and the saved-crop counts from the native side.
  Future<void> _refreshSampleCounts() async {
    try {
      final dir = await SampleSaver.directory();
      final counts = await SampleSaver.counts();
      if (!mounted) return;
      setState(() {
        _samplesDir = dir;
        _sampleCounts = counts;
      });
    } catch (ex) {
      debugPrint("Could not read sample counts: $ex");
    }
  }

  /// Starts/stops continuous scoring without a verdict, so labelled samples
  /// can be captured from this device.
  Future<void> _toggleCollectMode(bool on) async {
    setState(() {
      _collectMode = on;
      distanceMessage =
          on ? "Sample mode: hold a sample, then tap its label" : "";
      distanceColor = on ? Colors.blue : Colors.red;
    });
    if (_controller == null) return;
    if (on) {
      countdownHide = true;
      await _refreshSampleCounts();
      if (!_controller!.value.isStreamingImages) {
        await _startStream();
      }
      return;
    }
    if (_controller!.value.isStreamingImages) {
      await _controller!.stopImageStream();
    }
    _stopAuto(announce: false);
    _prevPixels = null;
    _geoWindow.clear();
    _planarRef = null;
    _planarMaxMotion = 0;
    _planarMaxResid = 0;
    _planarFrames = 0;
    _solidFrames = 0;
    _tintBlueSamples.clear();
    _tintAmberSamples.clear();
    motionScore = 0.0;
    iteration = 0;
    _resetTracking();
    _resetProviders();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        countdownHide = false;
      });
      // The Countdown widget starts itself (autoStart). Calling start() here
      // reached the previous, already disposed countdown and threw
      // "Null check operator used on a null value" from its timer.
    });
  }

  /// Writes the per-frame log. Rewritten on every verdict, so a session leaves
  /// one CSV beside its crops rather than a file per flush.
  Future<void> _flushFrameLog() async {
    if (_frameLog.isEmpty) return;
    const String header =
        "ts,width,height,m1_print,m1_real,m1_replay,m2_print,m2_real,m2_replay,"
        "score,label,sharpness,luma,motion,shown\n";
    try {
      await SampleSaver.saveText("frames_${_buildId}_$_sessionTag.csv",
          "$header${_frameLog.join("\n")}\n");
      // Research builds also leave a one-screen summary of what decided the
      // attempt. No name, no identity id: only model filenames, threshold,
      // window votes and scores.
      if (kResearchBuild && _researchLog.isNotEmpty) {
        const String researchHeader =
            "ts,frame_w,frame_h,crop_w,crop_h,m1_logits,m1_probs,m2_logits,"
            "m2_probs,fused,threshold,frame_decision,window_frames,"
            "window_live,verdict,skip,shown\n";
        await SampleSaver.saveText(
            "research_frames_${_buildId}_$_sessionTag.csv",
            "$researchHeader${_researchLog.join("\n")}\n");
        String vec(List<double> v) =>
            v.map((double x) => x.toStringAsFixed(4)).join(";");
        await SampleSaver.saveText(
            "research_summary_${_buildId}_$_sessionTag.txt",
            "$kResearchTitle\n"
                "variant: $kAntiSpoofVariant\n"
                "slot 1: $kFirstModelName\n"
                "slot 2: $kSecondModelName\n"
                "threshold: ${_liveThreshold.toStringAsFixed(2)} (unchanged)\n"
                "window: $_decisionFrames frames, live majority\n"
                "frames scored: ${_frameLog.length}, research rows: ${_researchLog.length}\n"
                "last frame: crop ${_frameCropW}x$_frameCropH in "
                "${_frameImageW}x$_frameImageH\n"
                "last logits: m1 ${vec(_frameLogits1)}, "
                "m2 ${vec(_frameLogits2)}\n"
                "last probs: m1 ${vec(_frameProbs1)}, "
                "m2 ${vec(_frameProbs2)}\n"
                "last fused p(real) ${_lastFusedScore.toStringAsFixed(4)}, "
                "${_lastFrameLive ? "LIVE" : "SPOOF"}\n"
                "window at exit: $_lastWindowFrames/$_decisionFrames, "
                "$_lastWindowLive live votes\n"
                "verdict: $_verdictSummary\n");
      }
    } catch (ex) {
      debugPrint("Could not save frame log: $ex");
    }
  }

  /// Builds the file stem. The label prefix stays first so old tooling still
  /// reads these; each metadata field is reduced to [A-Za-z0-9-] and "x" when
  /// empty, so the name survives a file system and round-trips to a CSV column.
  /// The label saved in the filename stays "real"/"screen"/"print"; only the
  /// button face says what has to be in front of the camera. Three collectors
  /// tapped "screen" while filming their own face, so the plain words were not
  /// read the way the training pipeline needs them to be.
  static String _sampleButtonText(String label) =>
      const {
        "real": "REAL FACE (live)",
        "screen": "PHONE SCREEN (spoof)",
        "print": "PRINT (spoof)",
        "far": "FAR FACE (live)",
      }[label] ??
      label;

  String _sampleName(String label, String seqTag) {
    String field(String v) {
      final s = v.trim().replaceAll(RegExp(r"[^A-Za-z0-9-]"), "-");
      return s.isEmpty ? "x" : s;
    }

    return "${label}_p${field(_personId)}_a${field(_attackPhone)}"
        "_d${field(_displayedId)}_"
        "${DateTime.now().millisecondsSinceEpoch}_$seqTag";
  }

  /// Saves the current full frame plus the exact model-input crop the anti-spoof
  /// pair scored, so footage from this device can be labelled and used to
  /// fine-tune on real fleet hardware.
  Future<void> _saveSample(String label) async {
    final Uint8List? crop = ref.read(imageMemoryProvider);
    if (_lastFrameImage == null || crop == null) {
      Fluttertoast.showToast(msg: "No frame yet - point the camera at a face");
      return;
    }
    final name = _sampleName(label, "${_sampleSeq++}");
    if (_savingSample) return;
    setState(() {
      _savingSample = true;
    });
    try {
      final Image.Image? frame = await _decodeLastFrame();
      if (frame == null) {
        Fluttertoast.showToast(
            msg: "No frame yet - point the camera at a face");
        return;
      }
      final frameJpg = Uint8List.fromList(Image.encodeJpg(frame, quality: 92));
      await SampleSaver.saveJpeg("${name}_frame.jpg", frameJpg);
      final String savedPath =
          await SampleSaver.saveJpeg("${name}_crop128.png", crop) ??
              "$_samplesDir/${name}_crop128.png";
      final int count = (_sampleCounts[label] ?? 0) + 1;
      if (mounted) {
        setState(() {
          _lastSavedPath = savedPath;
          _sampleCounts = {..._sampleCounts, label: count};
        });
      }
      Fluttertoast.showToast(msg: "Saved $label #$count\n$savedPath");
      // Storage is the source of truth; a recount also catches a failed write.
      await _refreshSampleCounts();
    } catch (ex) {
      Fluttertoast.showToast(msg: "Save failed: $ex");
    } finally {
      if (mounted) {
        setState(() {
          _savingSample = false;
        });
      }
    }
  }

  /// Wraps an in-memory [Image.Image] as a BGR [cv.Mat] via a bulk buffer
  /// copy, avoiding a PNG encode + disk write/read round trip per frame.
  cv.Mat imageToMat(Image.Image image) {
    final bytes = image.getBytes(format: Image.Format.bgr);
    return cv.Mat.fromList(
        image.height, image.width, cv.MatType.CV_8UC3, bytes);
  }

  /// Decodes the last stream frame in full, on a worker isolate. Only saved
  /// samples and verdict diagnostics need the whole frame, so the live path
  /// never pays for it.
  Future<Image.Image?> _decodeLastFrame() async {
    final CameraImage? image = _lastFrameImage;
    final CameraDescription? camera = _lastFrameCamera;
    if (image == null || camera == null) return null;
    final DeviceOrientation orientation =
        _controller?.value.deviceOrientation ?? DeviceOrientation.portraitUp;
    final int rotation = cameraRotationDegrees(camera, orientation);
    final ({int width, int height}) size =
        uprightFrameSize(image.width, image.height, rotation);
    final FrameBuffer buffer = FrameBuffer.of(image, rotation);
    return compute(
      decodeFrameRect,
      (buffer: buffer, rect: FaceBox(0, 0, size.width, size.height)),
    );
  }

  /// Sharpness (variance of the Laplacian) and mean luminance of one crop are
  /// taken inside [_extractFaceData] through [FrameQuality]; the on-screen
  /// line and the CSV read [lastSharpness]/[lastLuma], which that call sets.
}

/// Result of scoring one face in one frame.
class _ModelCounts {
  int m1Live = 0, m1Fake = 0, m2Live = 0, m2Fake = 0, fusedLive = 0, fusedFake = 0;

  int get frames => fusedLive + fusedFake;

  void add({required bool m1, required bool m2, required bool fused}) {
    m1 ? m1Live++ : m1Fake++;
    m2 ? m2Live++ : m2Fake++;
    fused ? fusedLive++ : fusedFake++;
  }
}

class _FaceFrameResult {
  const _FaceFrameResult({
    required this.paddedCrop,
    required this.tightCrop,
    this.alignSrc,
    this.alignLm,
    this.isReal,
    this.score,
    this.skipped,
  });

  /// The crop the anti-spoof pair scored, padded the way training crops are.
  final Image.Image paddedCrop;

  /// The tight detector-box crop the identity model embeds.
  final Image.Image tightCrop;
  final Image.Image? alignSrc;
  final List<List<double>>? alignLm;

  /// Null when the quality gate refused the frame before scoring.
  final bool? isReal;

  /// Fused p(real) of the two models for this frame.
  final double? score;

  /// Why the frame was refused, if it was.
  final String? skipped;
}

/// One line of the live per-face panel.
class FaceStatusLine {
  const FaceStatusLine(this.trackId, this.text, this.color,
      {this.primary = false});

  /// The tracker's id for this face. Diagnostic only: it is not a face count
  /// and it is never shown in the face rows.
  final int trackId;

  final String text;
  final Color color;

  /// The largest face, whose verdict ends the attempt.
  final bool primary;
}

List<double> softmax(List<double> x) {
// Find the maximum value in the list (for numerical stability)
  final max = x.reduce((a, b) => a > b ? a : b);

// Compute the exponentials and their sum
  final expValues = x.map((value) => exp(value - max)).toList();
  final sumExpValues = expValues.reduce((a, b) => a + b);

// Compute the softmax by dividing each exponential value by the sum of exponentials
  return expValues.map((value) => value / sumExpValues).toList();
}
