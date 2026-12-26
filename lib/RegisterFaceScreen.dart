import 'dart:math' as math;

import 'package:face_detection_app/recognition/liveness_check.dart';
import 'package:face_detection_app/recognition/face_align.dart';
import 'package:camera/camera.dart';
import 'package:face_detection_app/FaceEmbedding.dart';
import 'package:face_detection_app/models/FaceData.dart';
import 'package:face_detection_app/providers/api_face_detector_notifier.dart';
import 'package:face_detection_app/recognition/enrolment.dart';
import 'package:face_detection_app/recognition/gallery_store.dart';
import 'package:face_detection_app/recognition/identity_decider.dart';
import 'package:face_detection_app/utils/app_dialogs.dart';
import 'package:face_detection_app/utils/camera_decode.dart';
import 'package:face_detection_app/utils/frame_quality.dart';
import 'package:face_detection_app/ui/app_state.dart';
import 'package:face_detection_app/ui/theme.dart';
import 'package:face_detection_app/ui/widgets.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image/image.dart' as Img;
import 'package:opencv_dart/opencv.dart' as cv;
import 'package:timer_count_down/timer_controller.dart';
import 'package:timer_count_down/timer_count_down.dart';

class RegisterFaceScreen extends ConsumerStatefulWidget {
  final String name;
  RegisterFaceScreen({required this.name});
  @override
  _RegisterFaceScreenState createState() => _RegisterFaceScreenState();
}

class _RegisterFaceScreenState extends ConsumerState<RegisterFaceScreen>
    with WidgetsBindingObserver {
  static const String _buildId = "b264";

  /// Enrolment diagnostics stay on in release builds. The sideloaded APK is a
  /// release build, and the pose angles can only be measured on the phone, so
  /// the run that has to explain a failure is the one where kDebugMode is
  /// false. The lines carry angles, counts and scores only, never image data.
  static const bool _trace = true;

  CameraController? _controller;
  late FaceDetector _faceDetector;
  bool _isBusy = false;
  String? _initError;
  String _angleInfo = "Position your face in the frame";
  /// The plain instruction shown to the person (no angle readout).
  String _message = "Position your face in the frame";
  double _yaw = 0;
  double _roll = 0;
  double _pitch = 0;
  bool _haveAngles = false;
  List<Uint8List?> capturedImages =
      List<Uint8List?>.generate(_poseCount, (value) => null);
  final CountdownController _countdownController =
      CountdownController(autoStart: true);
  bool countdownHide = true;

  /// The face oval, set by [OvalCameraLayout] during layout.
  final ValueNotifier<Rect> _oval = ValueNotifier<Rect>(Rect.zero);

  // The temporary gallery for this enrolment. It holds one sample per pose and
  // is only ever written to the database as a whole, after every pose has been
  // accepted and the final consistency check has passed.
  final EnrolmentSet _enrol = EnrolmentSet();
  final Map<EnrolPose, Img.Image> _captures = <EnrolPose, Img.Image>{};

  /// Relit copies' embeddings per accepted pose (see Relight).
  final Map<EnrolPose, List<List<double>>> _relit = <EnrolPose, List<List<double>>>{};
  List<List<double>> _pendingRelit = const <List<double>>[];
  final PoseBands _bands = const PoseBands();
  final StabilityWindow _stable = StabilityWindow();
  static const int _poseCount = 5;

  /// Pose the next capture belongs to, null once all five have been accepted.
  EnrolPose? _target = EnrolPose.straight;

  /// Consecutive frames with more than one face. A single frame with a false
  /// second detection must not stop the sequence.
  int _multiFaceFrames = 0;
  static const int _multiFaceHold = 5;

  /// Pose whose first capture landed in the ambiguous band and is waiting for
  /// one confirmation capture.
  EnrolPose? _confirmPose;

  /// Consecutive failed attempts for the current target, used to escalate the
  /// message from "try again" to "someone else may be in view".
  int _attempts = 0;

  /// Last diagnostic line key, so a per-frame log is written when the state
  /// changes or once a second, not 30 times a second.
  String _diagKey = '';
  DateTime _diagAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// Detector yaw before the landmark sign is applied, the side the landmarks
  /// gave (or `none` when they were not available), and the last rejection
  /// reason. Shown on screen and logged, because the yaw sign is the one part
  /// of the pipeline that cannot be verified without the phone.
  double _rawYaw = 0;
  HeadSide _side = HeadSide.center;
  bool _landmarksSeen = false;

  String _diagInfo = '';

  /// Detector box span, as a fraction of the upright frame, outside which the
  /// crop is too small to embed or so large it touches the frame edge.
  static const double _minFaceSpan = 0.20;
  static const double _maxFaceSpan = 0.85;

  final IdentityThresholds _identityThresholds = const IdentityThresholds();
  List<GalleryEntry> _gallery = const [];
  List<FaceData> _galleryRows = const [];
  late final Future<void> _galleryReady;

  String displayImage = "assets/images/head_straight.png";
  List<String> facePoses = [
    'assets/images/head_straight.png',
    'assets/images/head_left.png',
    'assets/images/head_right.png',
    'assets/images/head_up.png',
    'assets/images/head_down.png',
  ];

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
    // The countdown is started once the camera preview exists (see
    // _initCamera): a controller that finishes before its Countdown widget is
    // built never calls onFinished, so the image stream would never start.
    _initCamera();
    // Duplicate protection is only as good as the gallery it compares against,
    // so the straight capture waits for this load rather than matching an
    // empty list.
    _galleryReady = _loadGallery();
    // Accurate mode is required for the head Euler angles: the plugin only
    // guarantees Euler Y in accurate mode, and the five poses are gated on it.
    // Landmarks give the yaw sign a second, geometry-based source, and tracking
    // catches a different face taking over the window mid-sequence.
    _faceDetector = FaceDetector(
      options: FaceDetectorOptions(
        minFaceSize: 0.15,
        performanceMode: FaceDetectorMode.accurate,
        enableLandmarks: true,
        enableTracking: true,
      ),
    );
  }

  Future<void> _initCamera() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        setState(() => _initError = "No camera available on this device");
        return;
      }
      // The enrolled embedding is compared against the front camera in
      // CameraScreen7a, so enrolment has to use the same physical lens.
      final CameraDescription camera = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );
      final CameraController controller = CameraController(
        camera,
        // Same preset as the verification screen: a 320-wide enrolment crop
        // is upscaled to FaceNet's 160 input and no longer scores like the
        // 1280-wide frame the same face is later verified with.
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.nv21,
      );
      _controller = controller;
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      // No digital zoom: verification does not zoom, and a zoomed enrolment
      // crop no longer lines up with the frame the same face is matched on.
      setState(() {});
      // The countdown has to start only once its Countdown widget is mounted:
      // CountdownController.restart() before that is a no-op, and a controller
      // that finishes with no widget never calls onFinished, so the image
      // stream would never start. Two frames: the first rebuilds with the
      // preview, the second rebuilds with countdownHide false so the Countdown
      // child is in the tree.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          countdownHide = false;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _countdownController.restart();
          _showTarget(EnrolPose.straight);
          _traceLine('sequence-start poses=0/$_poseCount target=straight');
        });
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _initError = "Camera failed to start: $e");
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_initError != null) {
      return Scaffold(
        backgroundColor: AppColors.camera,
        body: CameraErrorView(
          error: _initError,
          onRetry: () {
            setState(() => _initError = null);
            _initCamera();
          },
        ),
      );
    }
    final bool ready = _controller != null && _controller!.value.isInitialized;
    final bool devMode = ref.watch(settingsProvider).developerMode;
    final int done = capturedImages.where((e) => e != null).length;
    final EnrolPose? target = _target;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.camera,
        body: Stack(children: [
            Positioned.fill(
              child: ready
                  ? ClipRect(
                      child: FittedBox(
                        fit: BoxFit.cover,
                        child: SizedBox(
                            width: 1000,
                            height: 1000 * _controller!.value.aspectRatio,
                            child: CameraPreview(_controller!)),
                      ),
                    )
                  : const ColoredBox(color: AppColors.camera),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: FaceOvalPainter(
                      oval: _oval,
                      progress: done / _poseCount,
                      progressColor: AppColors.success),
                ),
              ),
            ),
            // v2.17.12: the oval takes the space left between the top bar and
            // the measured bottom sheet (OvalCameraLayout), with room for the
            // pose arrow on its edge, so nothing overlaps on any phone size,
            // notch, navigation bar or 1.3x system font.
            Positioned.fill(
              child: OvalCameraLayout(
                oval: _oval,
                aspect: 1.32,
                widthFraction: 0.84,
                maxWidth: 400,
                // the pose arrow (48 + 8 glow) is centred 4 px outside the edge
                gap: 38,
                sideGap: 38,
                ovalChild: Stack(clipBehavior: Clip.none, fit: StackFit.expand, children: [
                  if (!ready)
                    const Center(
                        key: ValueKey('spinner'),
                        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 3)),
                  // Kept from the original screen: this countdown starts the stream.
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
                              color: Colors.white, fontSize: 72,
                              shadows: const [Shadow(color: Colors.black45, blurRadius: 16)]),
                        ),
                        onFinished: () async {
                          await _startStream();
                          if (!mounted) return;
                          setState(() => countdownHide = true);
                        },
                      ),
                    ),
                  if (target != null && target != EnrolPose.straight && countdownHide)
                    _poseArrow(target),
                ]),
                top: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Row(children: [
                      GlassIconButton(Icons.close_rounded,
                          onTap: () => Navigator.maybePop(context)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(widget.name,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.title.copyWith(color: Colors.white, fontSize: 15)),
                      ),
                      const SizedBox(width: 8),
                      GlassIconButton(Icons.refresh_rounded, onTap: _onRetakePressed),
                    ]),
                  ),
                ),
                bottom: _bottomSheet(target, devMode),
              ),
            ),
          ]),
      ),
    );
  }

  /// The white sheet under the camera. The title and the message each keep a
  /// two-line slot, so the sheet (and with it the oval) keeps one height from
  /// pose to pose.
  Widget _bottomSheet(EnrolPose? target, bool devMode) {
    final TextScaler ts = MediaQuery.textScalerOf(context);
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SheetHandle(),
              const SizedBox(height: 14),
              Text(
                  target == null
                      ? "ALL POSES CAPTURED"
                      : "POSE ${_slotOf(target) + 1} OF $_poseCount",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.caption.copyWith(color: AppColors.brand, fontSize: 13)),
              const SizedBox(height: 6),
              SizedBox(
                height: ts.scale(24) * (28 / 22) * 2,
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: Text(target?.instruction ?? "Saving…",
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.h2.copyWith(fontSize: 24)),
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                height: ts.scale(14) * (18 / 13) * 2,
                child: Text(_message,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.small.copyWith(fontSize: 14)),
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (int i = 0; i < _poseCount; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(child: _poseStep(i, target)),
                  ],
                ],
              ),
              if (devMode && _diagInfo.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                      color: AppColors.ink, borderRadius: BorderRadius.circular(10)),
                  child: Text("$_angleInfo\n$_diagInfo",
                      maxLines: 6,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Colors.white70, fontSize: 9.5,
                          fontFamily: 'monospace', height: 1.25)),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  static const List<String> _poseLabels = ["Straight", "Left", "Right", "Up", "Down"];

  Widget _poseStep(int i, EnrolPose? target) {
    final Uint8List? shot = capturedImages[i];
    final bool active = target != null && _slotOf(target) == i;
    final Widget circle = shot != null
        ? Stack(clipBehavior: Clip.none, children: [
            ClipOval(
                child: Image.memory(shot, width: 40, height: 40, fit: BoxFit.cover)),
            Positioned(
              right: -2, bottom: -2,
              child: Container(
                width: 18, height: 18,
                decoration: BoxDecoration(
                    color: AppColors.success, shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2)),
                child: const Icon(Icons.check_rounded, size: 10, color: Colors.white),
              ),
            ),
          ])
        : Container(
            width: 40, height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: active ? AppColors.brandTint : AppColors.fill,
              border: active ? Border.all(color: AppColors.brand, width: 2) : null,
            ),
            alignment: Alignment.center,
            child: Text("${i + 1}",
                style: AppText.title.copyWith(
                    fontSize: 14,
                    color: active ? AppColors.brand : AppColors.muted)),
          );
    return Column(children: [
      circle,
      const SizedBox(height: 6),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(_poseLabels[i],
            maxLines: 1,
            style: AppText.small.copyWith(
                fontSize: 11,
                fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                color: shot != null
                    ? AppColors.successDark
                    : active ? AppColors.brand : AppColors.muted)),
      ),
    ]);
  }

  /// Arrow beside the oval pointing the way the head should turn. The front
  /// preview is a mirror, so "your left" is on the screen's left. It lives in
  /// the oval's own box (see [OvalCameraLayout]), which keeps clear space
  /// around the oval for it, so it never covers the top bar or the sheet.
  Widget _poseArrow(EnrolPose pose) {
    const double s = 48;
    // centre 4 px outside the oval's edge, as before
    const double out = s / 2 + 4;
    late final Alignment at;
    late final Offset shift;
    late final IconData icon;
    switch (pose) {
      case EnrolPose.left:
        at = Alignment.centerLeft;
        shift = const Offset(-out, 0);
        icon = Icons.arrow_back_rounded;
        break;
      case EnrolPose.right:
        at = Alignment.centerRight;
        shift = const Offset(out, 0);
        icon = Icons.arrow_forward_rounded;
        break;
      case EnrolPose.up:
        at = Alignment.topCenter;
        shift = const Offset(0, -out);
        icon = Icons.arrow_upward_rounded;
        break;
      case EnrolPose.down:
      case EnrolPose.straight:
        at = Alignment.bottomCenter;
        shift = const Offset(0, out);
        icon = Icons.arrow_downward_rounded;
        break;
    }
    return Align(
      key: const ValueKey('pose-arrow'),
      alignment: at,
      child: Transform.translate(
        offset: shift,
        child: Container(
          width: s, height: s,
          decoration: BoxDecoration(
            color: AppColors.brand,
            shape: BoxShape.circle,
            boxShadow: [BoxShadow(color: AppColors.brand.withOpacity(0.35), spreadRadius: 8)],
          ),
          child: Icon(icon, color: Colors.white, size: 24),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0),
      child: Row(
        children: [
          Icon(Icons.arrow_back, color: Colors.deepPurple),
          const SizedBox(width: 10),
          Text(
            "Facial Attendance",
            style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Colors.deepPurple),
          ),
        ],
      ),
    );
  }

  Widget _buildReferencePose() {
    return Column(
      children: [
        Text(
            "Look at your face in the camera and move it the same way as shown in the reference"),
        Container(
          margin: const EdgeInsets.only(top: 10),
          padding: const EdgeInsets.all(16),
          width: MediaQuery.of(context).size.width,
          color: Colors.deepPurple,
          child: Column(
            children: [
              Text(
                _target?.label ?? 'Done',
                style: TextStyle(color: Colors.white),
              ),
              const SizedBox(height: 10),
              Image.asset(displayImage,
                  height: 80), // use your reference image here
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCameraPreview() {
    final aspectRatio = _controller!.value.aspectRatio;
    return Container(
      width: 250.w,
      height: 250.h,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: Colors.purple, width: 5),
      ),
      child: ClipOval(
        child: FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(
            // width: aspectRatio >= 1 ? 200.w * aspectRatio : 200.w,
            // height: aspectRatio >= 1 ? 340.h : 340.h / aspectRatio,
            width: 250.w,
            height: 250.w * aspectRatio,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CameraPreview(_controller!),
                Positioned(
                  child: Visibility(
                    visible: !countdownHide,
                    child: Countdown(
                      controller: _countdownController,
                      seconds: 4,
                      build: (_, double time) => Text(
                        time.toInt().toString(),
                        style: TextStyle(
                          fontSize: 40,
                          color: Colors.blue,
                        ),
                      ),
                      interval: Duration(milliseconds: 100),
                      onFinished: () async {
                        // Retake or capture logic
                        await _startStream();
                        if (!mounted) return;
                        setState(() {
                          countdownHide = true;
                        });
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRetakeButton() {
    return IconButton(
      icon: Icon(Icons.refresh, color: Colors.deepPurple),
      iconSize: 40,
      onPressed: _onRetakePressed,
    );
  }

  Widget _buildPoseOptions() {
    List<String> poses = [
      'assets/images/head_straight.png',
      'assets/images/head_left.png',
      'assets/images/head_right.png',
      'assets/images/head_up.png',
      'assets/images/head_down.png',
    ];

    return SizedBox(
      height: 70,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: 10.w),
        itemBuilder: (context, index) {
          return Container(
            height: 100.h,
            width: 63.w,
            margin: EdgeInsets.symmetric(horizontal: 4.w),
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: Colors.deepPurple,
              borderRadius: BorderRadius.circular(12),
            ),
            child: capturedImages[index] != null
                ? Image.memory(capturedImages[index] as Uint8List, height: 50)
                : Image.asset(poses[index], height: 50),
          );
        },
        itemCount: 5,
      ),
    );
  }

  Future<void> _startStream() async {
    final CameraController? controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    // startImageStream throws if the stream is already running; the countdown
    // can finish while the retake stream is live.
    if (controller.value.isStreamingImages) return;
    try {
      await controller.startImageStream(_processCameraImage);
    } catch (e) {
      debugPrint("Camera stream failed: $e");
      if (!mounted) return;
      Fluttertoast.showToast(msg: 'Camera stream failed');
    }
  }

  /// The refresh button retakes the current pose and keeps every sample already
  /// accepted. A complete set means the last action was a failed database
  /// write, so the button retries the write instead.
  Future<void> _onRetakePressed() async {
    if (_enrol.isComplete) {
      await _finishEnrolment();
      return;
    }
    final EnrolPose? target = _target;
    if (target == null) return;
    _stable.reset();
    _publish('${target.instruction} - hold it for a moment');
    await _startStream();
  }

  Future<void> _processCameraImage(CameraImage image) async {
    if (_isBusy) return;
    _isBusy = true;

    try {
      final InputImage? inputImage = _inputImageFromCameraImage(image);
      if (inputImage == null) return;

      final List<Face> faces = await _faceDetector.processImage(inputImage);
      if (!mounted) return;

      if (faces.length > 1) {
        // Enrolment must know whose face is being stored. A single false
        // second detection is common, so the sequence pauses only after the
        // condition holds for several frames.
        _multiFaceFrames++;
        if (_multiFaceFrames >= _multiFaceHold) {
          _stable.reset();
          _diagInfo = 'multiple faces in view\nresult waiting for one face';
          _publish('Only one face at a time - ask others to step out of view');
        }
        return;
      }
      _multiFaceFrames = 0;

      if (faces.isEmpty) {
        _stable.reset();
        _diagInfo = 'no face in view\nresult pending  '
            'target ${_target?.name ?? '-'}';
        _publish(
            'No face in view - move closer and keep your face in the circle');
        return;
      }
      await _handleFace(face: faces.first, image: image);
    } catch (e) {
      debugPrint("Error processing image: $e");
    } finally {
      _isBusy = false;
    }
  }

  InputImage? _inputImageFromCameraImage(CameraImage image) {
    try {
      final CameraController? controller = _controller;
      if (controller == null || !controller.value.isInitialized) return null;
      // Detector and decoder must be told the same upright rotation, otherwise
      // the boxes address different pixels than the decoder reads.
      final rotation = InputImageRotationValue.fromRawValue(cameraRotationDegrees(
          controller.description, controller.value.deviceOrientation));
      if (rotation == null) return null;

      final inputImageFormat =
          InputImageFormatValue.fromRawValue(image.format.raw);
      if (inputImageFormat == null) return null;

      return InputImage.fromBytes(
        bytes: image.planes.first.bytes,
        metadata: InputImageMetadata(
          size: Size(image.width.toDouble(), image.height.toDouble()),
          rotation: rotation, // used only in Android
          format: inputImageFormat, // used only in iOS
          bytesPerRow: image.planes.first.bytesPerRow, // used only in iOS
        ),
      );
    } catch (e) {
      print("Error creating InputImage: $e");
      return null;
    }
  }

  /// Tight detector-box crop of an upright frame, cut with the same decoder
  /// and rotation the verification screen uses. Registration stores this crop
  /// as the enrolled embedding, so it has to be produced the same way the
  /// later match crops the same face.
  Future<Img.Image> _cropFace(Face face, CameraImage image) async {
    final CameraController controller = _controller!;
    final int rotation = cameraRotationDegrees(
        controller.description, controller.value.deviceOrientation);
    final ({int width, int height}) frameSize =
        uprightFrameSize(image.width, image.height, rotation);
    final Rect detector = face.boundingBox;
    final FaceBox box = paddedFaceBox(
        FaceBox(detector.left.toInt(), detector.top.toInt(),
            detector.width.toInt(), detector.height.toInt()),
        frameSize.width,
        frameSize.height,
        0.0,
        0.0);
    return decodeUprightRect(image, rotation, box);
  }

  /// ArcFace embedding of the face aligned on its five landmarks, produced
  /// exactly as the check-in screen does (padded upright crop, ML Kit
  /// landmarks, similarity transform to the ArcFace template).
  Future<List<double>?> _alignedEmbedding(Face face, CameraImage image) async {
    final CameraController controller = _controller!;
    final int rotation = cameraRotationDegrees(
        controller.description, controller.value.deviceOrientation);
    final ({int width, int height}) frameSize =
        uprightFrameSize(image.width, image.height, rotation);
    final Rect d = face.boundingBox;
    final FaceBox padBox = paddedFaceBox(
        FaceBox(d.left.round(), d.top.round(), d.width.round(), d.height.round()),
        frameSize.width, frameSize.height, 0.20, 0.30);
    final List<List<double>>? lm = arcLandmarks(face,
        offX: padBox.left.toDouble(), offY: padBox.top.toDouble());
    if (lm == null) return null;
    final Img.Image src = decodeUprightRect(image, rotation, padBox);
    final r = await FaceEmbedding1.instance.getAlignedEmbeddingWithRelit(src, lm);
    _pendingRelit = r.relit;
    return r.embedding;
  }

  /// Head rotation with the yaw side taken from the eye/nose geometry.
  ///
  /// [PoseBands.alignYaw] keeps the detector's magnitude and only replaces the
  /// sign, so the five bands mean the same thing on a device whose Euler Y runs
  /// the other way. The raw value and the derived side are returned as well, so
  /// a rejected side frame can say which of the two the classification used.
  ({HeadAngles angles, double rawYaw, HeadSide side, bool landmarks})
      _anglesOf(Face face) {
    final double yaw = face.headEulerAngleY ?? 0;
    final double pitch = face.headEulerAngleX ?? 0;
    final double roll = face.headEulerAngleZ ?? 0;
    final FaceLandmark? leftEye = face.landmarks[FaceLandmarkType.leftEye];
    final FaceLandmark? rightEye = face.landmarks[FaceLandmarkType.rightEye];
    final FaceLandmark? nose = face.landmarks[FaceLandmarkType.noseBase];
    double aligned = yaw;
    HeadSide side = HeadSide.center;
    bool landmarks = false;
    if (leftEye != null && rightEye != null && nose != null) {
      landmarks = true;
      side = sideFromLandmarks(
        leftEye: (
          x: leftEye.position.x.toDouble(),
          y: leftEye.position.y.toDouble()
        ),
        rightEye: (
          x: rightEye.position.x.toDouble(),
          y: rightEye.position.y.toDouble()
        ),
        nose: (x: nose.position.x.toDouble(), y: nose.position.y.toDouble()),
      );
      aligned = _bands.alignYaw(yaw, side);
    }
    return (
      angles: HeadAngles(yaw: aligned, pitch: pitch, roll: roll),
      rawYaw: yaw,
      side: side,
      landmarks: landmarks,
    );
  }

  /// Where the face sits in the upright frame, for the size and drift checks.
  FaceGeometry _geometryOf(Face face, HeadAngles angles, CameraImage image) {
    final CameraController controller = _controller!;
    final int rotation = cameraRotationDegrees(
        controller.description, controller.value.deviceOrientation);
    final ({int width, int height}) frameSize =
        uprightFrameSize(image.width, image.height, rotation);
    final Rect box = face.boundingBox;
    return FaceGeometry(
      angles: angles,
      centerX: (box.center.dx / frameSize.width).clamp(0.0, 1.0),
      centerY: (box.center.dy / frameSize.height).clamp(0.0, 1.0),
      span: math.max(
          box.width / frameSize.width, box.height / frameSize.height),
      trackingId: face.trackingId,
    );
  }

  /// One detected face: check size, pose and stability, then capture.
  ///
  /// Every branch publishes a specific instruction. The identity comparison is
  /// never used as the user-facing rejection: at this point the only question
  /// is whether the head is in the requested pose and held still.
  Future<void> _handleFace({
    required Face face,
    required CameraImage image,
  }) async {
    final ({HeadAngles angles, double rawYaw, HeadSide side, bool landmarks})
        read = _anglesOf(face);
    final HeadAngles angles = read.angles;
    final FaceGeometry geometry = _geometryOf(face, angles, image);
    _yaw = angles.yaw;
    _rawYaw = read.rawYaw;
    _side = read.side;
    _landmarksSeen = read.landmarks;
    _pitch = angles.pitch;
    _roll = angles.roll;
    _haveAngles = true;

    final EnrolPose? target = _target;
    if (target == null) return;
    final EnrolPose? actual = _bands.classify(angles);

    if (geometry.span < _minFaceSpan) {
      _stable.reset();
      _report('Move closer - your face should fill the circle', 'move-closer',
          actual: actual);
      return;
    }
    if (geometry.span > _maxFaceSpan) {
      _stable.reset();
      _report('Move back a little - keep your whole face in view', 'move-back',
          actual: actual);
      return;
    }

    if (actual != target) {
      _stable.reset();
      _report(_bands.guidance(target, angles), 'pose-mismatch', actual: actual);
      return;
    }

    if (!_stable.add(target, geometry)) {
      _report('Hold still - ${_stable.count}/${_stable.requiredFrames}',
          'holding',
          actual: actual, stable: _stable.count);
      return;
    }
    await _capture(face: face, image: image);
  }

  /// Crops the face and applies the same quality gate the verification screen
  /// uses. A blurred or unlit frame is retried instead of being stored as a
  /// pose that can never be matched against.
  Future<({Img.Image crop, FrameQualityResult quality})> _readPose(
      Face face, CameraImage image) async {
    final Img.Image crop = await _cropFace(face, image);
    final cv.Mat mat = cv.Mat.fromList(crop.height, crop.width,
        cv.MatType.CV_8UC3, crop.getBytes(format: Img.Format.bgr));
    FrameQualityResult quality;
    try {
      quality = await FrameQuality.ofMat(mat);
    } finally {
      mat.release();
      mat.dispose();
    }
    return (crop: crop, quality: quality);
  }

  /// Captures the current target pose and decides whether its sample belongs
  /// to the same person as the samples already accepted.
  Future<void> _capture(
      {required Face face, required CameraImage image}) async {
    final EnrolPose pose = _target!;
    _stable.reset();

    final ({Img.Image crop, FrameQualityResult quality}) read =
        await _readPose(face, image);
    if (!mounted) return;
    if (!read.quality.ok) {
      _logSkip(pose, face, read.quality);
      _report(read.quality.reason ?? 'That frame cannot be used - try again',
          'quality-rejected');
      return;
    }

    final Img.Image crop = read.crop;
    // v2.17.11: registration no longer blocks on liveness. Real people were
    // stopped while turning their head in dim rooms (the models are trained
    // on the check-in view, not on turned heads). Every check-in is still
    // liveness-checked by both models, so a registered photo can never check
    // in. The score is logged for diagnostics only.
    final CameraController lc = _controller!;
    final double live = await fusedLiveness(
        image,
        cameraRotationDegrees(lc.description, lc.value.deviceOrientation),
        face.boundingBox);
    if (!mounted) return;
    print('[enrol liveness] pose=${pose.name} fused=${live.toStringAsFixed(3)} (log only)');

    final List<double>? embedding = await _alignedEmbedding(face, image);
    if (embedding == null) {
      _report('Keep your whole face in view - eyes, nose and mouth',
          'no-landmarks');
      return;
    }
    if (!mounted) return;

    if (pose == EnrolPose.straight) {
      await _galleryReady;
      if (!mounted) return;
      final ({FaceData row, double score})? duplicate =
          await _duplicateOf(embedding);
      if (!mounted) return;
      if (duplicate != null) {
        // One person, one identity. A second row would split their samples
        // across two ids and turn every later match into a coin toss between
        // them.
        Uint8List? matchPng;
        try {
          matchPng = Uint8List.fromList(Img.encodePng(Img.Image.fromBytes(
              duplicate.row.faceWidth!, duplicate.row.faceHeight!,
              duplicate.row.faceBytes!)));
        } catch (_) {}
        Navigator.pop(
            context,
            RegisterOutcome(RegisterResultKind.duplicate,
                name: widget.name,
                facePng: Uint8List.fromList(Img.encodePng(crop)),
                matchName: duplicate.row.name,
                matchFacePng: matchPng,
                matchScore: duplicate.score));
        return;
      }
    }

    final Map<EnrolPose, double> pairs = _enrol.similarityTo(embedding);
    final double bestPair =
        pairs.isEmpty ? 1.0 : pairs.values.reduce(math.max);

    // A later pose that is better explained by an identity already in the
    // database is evidence that someone else stepped into the frame. The
    // sample is not stored; the poses already accepted are kept, so only the
    // person who started can finish. The rule reuses the verification margin,
    // so a genuine user with one coincidental gallery resemblance is not
    // accused of swapping.
    if (pose != EnrolPose.straight) {
      final MatchOutcome galleryMatch =
          matchGallery(embedding, _gallery, _identityThresholds);
      final GalleryEntry? other = galleryMatch.entry;
      if (other != null &&
          galleryOverridesEnrolment(
            galleryAccepted: galleryMatch.accepted,
            galleryScore: galleryMatch.best,
            enrolScore: bestPair,
            margin: _identityThresholds.margin,
          )) {
        _attempts++;
        _traceLine('pose=${pose.name} swap-suspected '
            'gallery=${other.name} '
            'galleryScore=${galleryMatch.best.toStringAsFixed(3)} '
            'enrolScore=${bestPair.toStringAsFixed(3)} result=retake');
        Fluttertoast.showToast(
            msg: 'That does not look like the person who started');
        _publish('This looks like ${other.name}, not the person who started - '
            'only the person who began registration should continue');
        return;
      }
    }

    final SampleDecision decision = _enrol.add(
      pose,
      embedding,
      acceptAmbiguous: _confirmPose == pose,
    );
    _logCapture(pose, face, read.quality, decision, embedding, pairs);
    if (!mounted) return;
    final String verdict = _decisionText(decision);

    switch (decision.outcome) {
      case SampleOutcome.accepted:
        _captures[pose] = crop;
        _relit[pose] = _pendingRelit;
        _confirmPose = null;
        _attempts = 0;
        setState(() {
          capturedImages[_slotOf(pose)] = Img.encodePng(crop) as Uint8List;
        });
        _diagInfo = _diagStrip(pose, pose, -1, verdict, captured: true);
        final EnrolPose? next = _enrol.nextPose;
        _traceLine('q=${_slotOf(pose) + 1}/$_poseCount pose=${pose.name} '
            'captured=${_enrol.length}/$_poseCount '
            'next=${next?.name ?? 'submit'}');
        if (next == null) {
          _target = null;
          await _finishEnrolment();
        } else {
          _target = next;
          _showTarget(next);
        }
        break;
      case SampleOutcome.confirm:
        // Borderline against the accepted samples: ask for the same pose once
        // more instead of storing or rejecting it on one frame.
        _confirmPose = pose;
        _attempts++;
        _report('Hold the ${pose.label.toLowerCase()} pose once more - '
            'checking it matches', verdict, actual: pose);
        break;
      case SampleOutcome.retake:
        // A hard refusal spends the confirmation attempt too: the next
        // borderline sample must earn its own second capture.
        _confirmPose = null;
        _attempts++;
        _report(_retakeAdvice(pose, decision), verdict, actual: pose);
        break;
    }
  }

  /// The direction to give after a refused sample. When the failure is the
  /// distance to the straight sample, the view was too far turned for the
  /// embedding to match, so the useful instruction is to turn less - not to
  /// repeat the same wide angle. An identity failure is reported as such.
  String _retakeAdvice(EnrolPose pose, SampleDecision decision) {
    if (_attempts >= 3) {
      return 'This does not look like the same face that started - only one '
          'person should be registering';
    }
    final EnrolThresholds t = _enrol.thresholds;
    final bool tooDifferent =
        decision.front < t.front || decision.link < t.link;
    final bool sidePose =
        pose == EnrolPose.left || pose == EnrolPose.right;
    if (tooDifferent && sidePose) {
      return 'That ${pose.label.toLowerCase()} view is too different from your '
          'straight face - turn a little less and hold it';
    }
    return 'That ${pose.label.toLowerCase()} sample did not match the others - '
        '${pose.instruction.toLowerCase()} again';
  }

  /// Final rule over the complete set, then one atomic insert.
  ///
  /// A failed check names the weakest pose and drops only that sample; the
  /// four accepted poses are kept and the screen asks for that pose again.
  /// Nothing reaches the database until all five agree.
  Future<void> _finishEnrolment() async {
    final EnrolmentReport report = _enrol.check();
    _logReport(report);
    if (!report.ok) {
      final EnrolPose? pose = report.weakestPose;
      if (pose != null) {
        _enrol.drop(pose);
        _captures.remove(pose);
        _relit.remove(pose);
        _confirmPose = null;
        _stable.reset();
        _target = pose;
        if (mounted) {
          setState(() {
            capturedImages[_slotOf(pose)] = null;
          });
        }
        _showTarget(pose);
        _publish('The ${pose.label.toLowerCase()} sample did not match the '
            'rest - ${pose.instruction.toLowerCase()} again');
      }
      return;
    }

    final Img.Image front = _captures[EnrolPose.straight]!;
    _traceLine('submit poses=${_enrol.length}/$_poseCount');
    try {
      final int id =
          await ref.read(databaseProvider).faceEmbeddingsDao.insertIdentity(
              widget.name, _enrol.inOrder, front.height, front.width,
              front.getBytes(),
              relit: <List<double>>[
                for (final EnrolPose p in EnrolPose.values) ...?_relit[p],
              ]);
      _traceLine('submit result=ok id=$id');
    } catch (e) {
      // The set stays in memory, so the refresh button can retry the write
      // without asking for five more captures.
      _traceLine('submit result=error $e');
      Fluttertoast.showToast(msg: "Could not save the enrolment: $e");
      _publish('Could not save - tap refresh to try again');
      return;
    }
    if (!mounted) return;
    Navigator.pop(
        context,
        RegisterOutcome(RegisterResultKind.registered,
            name: widget.name,
            facePng: capturedImages[0] ?? Uint8List.fromList(Img.encodePng(front))));
  }

  int _slotOf(EnrolPose pose) => EnrolPose.values.indexOf(pose);

  void _showTarget(EnrolPose pose) {
    if (!mounted) return;
    setState(() {
      displayImage = facePoses[_slotOf(pose)];
    });
    _publish(pose.instruction);
  }

  /// Updates the orientation box. The two angle lines are kept in the shape the
  /// screen always used, and the instruction below them says what to do next.
  void _publish(String message) {
    if (!mounted) return;
    final String angles = _haveAngles
        ? 'Horizontal: ${_getYawStatus(_yaw)} (${_yaw.toStringAsFixed(1)}°)\n'
            'Vertical: ${_getPitchStatus(_pitch)} (${_pitch.toStringAsFixed(1)}°)\n'
        : '';
    setState(() {
      _angleInfo = '$angles$message';
      _message = message;
    });
  }

  /// Reads the identities already in the database. Loaded once per visit;
  /// registration is the only writer.
  Future<void> _loadGallery() async {
    try {
      _galleryRows =
          await ref.read(databaseProvider).faceEmbeddingsDao.getAllFaces();
      _gallery = GalleryStore.fromRows(_galleryRows);
    } catch (e) {
      debugPrint("Could not load enrolled faces: $e");
      _gallery = const [];
      _galleryRows = const [];
    }
  }

  /// The registered identity [probe] already belongs to, if any, using the
  /// same calibrated thresholds and separation rule verification applies.
  Future<({FaceData row, double score})?> _duplicateOf(
      List<double> probe) async {
    final MatchOutcome outcome =
        matchGallery(probe, _gallery, _identityThresholds);
    final GalleryEntry? entry = outcome.entry;
    if (!outcome.accepted || entry == null) return null;
    for (final FaceData row in _galleryRows) {
      if (row.id == entry.id) return (row: row, score: outcome.best);
    }
    return null;
  }

  String _getYawStatus(double angle) {
    if (angle > _bands.straightYaw) return "Left";
    if (angle < -_bands.straightYaw) return "Right";
    return "Center";
  }

  String _getPitchStatus(double angle) {
    if (angle > _bands.straightPitch) return "Up";
    if (angle < -_bands.straightPitch) return "Down";
    return "Level";
  }

  /// One diagnostic line. Enabled in release too; [_trace] explains why.
  void _traceLine(String message) {
    if (!_trace) return;
    debugPrint('[enrol $_buildId] $message');
  }

  /// Publishes the instruction and updates the diagnostics strip and log.
  ///
  /// Every branch of the frame loop goes through here, so a frame that does not
  /// advance the challenge always carries the reason it was refused. The log
  /// line is throttled to state changes and one line a second; the on-screen
  /// strip follows every frame because it is what a screenshot can show.
  void _report(String message, String result,
      {EnrolPose? actual, int stable = -1}) {
    final EnrolPose? target = _target;
    if (_trace && target != null) {
      _diagInfo = _diagStrip(target, actual, stable, result, captured: true);
      _logState(target, actual, stable, result);
    }
    _publish(message);
  }

  /// Per-frame log line: what the challenge asked for, what the detector
  /// reported, the raw and aligned yaw, the landmark-derived side and which
  /// band bound the reading met.
  void _logState(EnrolPose target, EnrolPose? actual, int stable,
      String result) {
    final String key = '$result|${actual?.name}|$stable';
    final DateTime now = DateTime.now();
    if (key == _diagKey && now.difference(_diagAt).inMilliseconds < 1000) {
      return;
    }
    _diagKey = key;
    _diagAt = now;
    _traceLine('q=${_slotOf(target) + 1}/$_poseCount target=${target.name} '
        'actual=${actual?.name ?? 'between'} '
        'raw=${_rawYaw.toStringAsFixed(1)} yaw=${_yaw.toStringAsFixed(1)} '
        'pitch=${_pitch.toStringAsFixed(1)} roll=${_roll.toStringAsFixed(1)} '
        'side=${_landmarksSeen ? _side.name : 'none'} '
        'band={${_bandText(target, HeadAngles(yaw: _yaw, pitch: _pitch, roll: _roll))}} '
        'stable=${stable < 0 ? '-' : '$stable/${_stable.requiredFrames}'} '
        'captured=${_enrol.length}/$_poseCount result=$result');
  }

  /// The two diagnostic lines shown under the instruction.
  String _diagStrip(EnrolPose target, EnrolPose? actual, int stable,
      String result,
      {bool captured = false}) {
    final String side = _landmarksSeen ? _side.name : 'none';
    final String hold = stable < 0 ? '' : ' hold $stable/${_stable.requiredFrames}';
    final String count = captured
        ? ' captured ${_enrol.length}/$_poseCount'
        : '';
    return 'raw ${_num(_rawYaw)} aligned ${_num(_yaw)} side $side\n'
        'target ${target.name} class ${actual?.name ?? 'between'}$hold$count\n'
        '${_bandText(target, HeadAngles(yaw: _yaw, pitch: _pitch, roll: _roll))}\n'
        'result $result';
  }

  /// Which bound each axis met for the requested pose. `IN`/`OUT` is the answer
  /// to "is this angle inside the accepted band", per axis, so a side frame is
  /// never reported as a generic mismatch when the band is what refused it.
  String _bandText(EnrolPose target, HeadAngles a) {
    String mark(bool ok) => ok ? 'IN' : 'OUT';
    final String roll = 'r ${_num(a.roll)}/±${_num(_bands.maxRoll)} '
        '${mark(a.roll.abs() <= _bands.maxRoll)}';
    switch (target) {
      case EnrolPose.straight:
        return 'y ${_num(a.yaw)}/±${_num(_bands.straightYaw)} '
            '${mark(a.yaw.abs() <= _bands.straightYaw)}  '
            'p ${_num(a.pitch)}/±${_num(_bands.straightPitch)} '
            '${mark(a.pitch.abs() <= _bands.straightPitch)}  $roll';
      case EnrolPose.left:
      case EnrolPose.right:
        final bool yawOk = a.yaw.abs() >= _bands.sideMin &&
            a.yaw.abs() <= _bands.sideMax;
        return 'y ${_num(a.yaw)}/${_num(_bands.sideMin)}-${_num(_bands.sideMax)} '
            '${mark(yawOk)}  '
            'p ${_num(a.pitch)}/±${_num(_bands.sidePitch)} '
            '${mark(a.pitch.abs() <= _bands.sidePitch)}  $roll';
      case EnrolPose.up:
      case EnrolPose.down:
        final bool pitchOk = a.pitch.abs() >= _bands.verticalMin &&
            a.pitch.abs() <= _bands.verticalMax;
        return 'p ${_num(a.pitch)}/${_num(_bands.verticalMin)}-${_num(_bands.verticalMax)} '
            '${mark(pitchOk)}  '
            'y ${_num(a.yaw)}/±${_num(_bands.verticalYaw)} '
            '${mark(a.yaw.abs() <= _bands.verticalYaw)}  $roll';
    }
  }

  /// Outcome plus every floor it met or missed, so a side sample that was
  /// captured and then refused says which number refused it.
  String _decisionText(SampleDecision d) {
    final EnrolThresholds t = _enrol.thresholds;
    final String scores = '${d.outcome.name} link ${_num(d.link, 2)} '
        'sup ${_num(d.support, 2)} front ${_num(d.front, 2)} '
        'cen ${_num(d.centroid, 2)}';
    if (d.outcome == SampleOutcome.accepted) return scores;
    final List<String> fails = <String>[];
    if (d.link < t.link) fails.add('link<${_num(t.link, 2)}');
    if (d.support < t.support) fails.add('support<${_num(t.support, 2)}');
    if (d.front < t.front) fails.add('front<${_num(t.front, 2)}');
    if (d.outcome == SampleOutcome.confirm) {
      if (d.link < t.confirm) fails.add('confirm link<${_num(t.confirm, 2)}');
      if (d.front < t.front + 0.05) fails.add('front<near');
    }
    return fails.isEmpty ? scores : '$scores  fail ${fails.join(',')}';
  }

  static String _num(double value, [int digits = 1]) =>
      value.toStringAsFixed(digits);

  /// Per-capture log line. Scores and quality only, never image data.
  void _logCapture(
    EnrolPose pose,
    Face face,
    FrameQualityResult quality,
    SampleDecision decision,
    List<double> embedding,
    Map<EnrolPose, double> pairs,
  ) {
    if (!_trace) return;
    final Rect box = face.boundingBox;
    final double norm =
        math.sqrt(embedding.fold<double>(0, (s, v) => s + v * v));
    final String pairText = pairs.entries
        .map((e) => '${e.key.name}:${e.value.toStringAsFixed(3)}')
        .join(',');
    debugPrint('[enrol $_buildId] pose=${pose.name} faces=1 '
        'bbox=${box.width.toStringAsFixed(0)}x${box.height.toStringAsFixed(0)} '
        'at=${box.left.toStringAsFixed(0)},${box.top.toStringAsFixed(0)} '
        'sharpness=${quality.sharpness.toStringAsFixed(1)} '
        'luma=${quality.luma.toStringAsFixed(1)} '
        'raw=${_rawYaw.toStringAsFixed(1)} yaw=${_yaw.toStringAsFixed(1)} '
        'pitch=${_pitch.toStringAsFixed(1)} '
        'roll=${_roll.toStringAsFixed(1)} '
        'side=${_landmarksSeen ? _side.name : 'none'} '
        'norm=${norm.toStringAsFixed(3)} '
        'pairs={$pairText} link=${decision.link.toStringAsFixed(3)} '
        'support=${decision.support.toStringAsFixed(3)} '
        'front=${decision.front.toStringAsFixed(3)} '
        'centroid=${decision.centroid.toStringAsFixed(3)} '
        'verdict="${_decisionText(decision)}" '
        'result=${decision.outcome.name}');
  }

  void _logSkip(EnrolPose pose, Face face, FrameQualityResult quality) {
    if (!_trace) return;
    final Rect box = face.boundingBox;
    debugPrint('[enrol $_buildId] pose=${pose.name} faces=1 '
        'bbox=${box.width.toStringAsFixed(0)}x${box.height.toStringAsFixed(0)} '
        'sharpness=${quality.sharpness.toStringAsFixed(1)} '
        'luma=${quality.luma.toStringAsFixed(1)} '
        'yaw=${_yaw.toStringAsFixed(1)} pitch=${_pitch.toStringAsFixed(1)} '
        'roll=${_roll.toStringAsFixed(1)} '
        'result=quality-rejected reason=${quality.reason}');
  }

  void _logReport(EnrolmentReport report) {
    if (!_trace) return;
    debugPrint('[enrol $_buildId] final ok=${report.ok} '
        'weakest=${report.weakestPose?.name ?? 'none'} '
        '${report.describe()}');
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _oval.dispose();
    // Records an abandoned sequence: a run that stops before "submit" and is
    // followed by this line ended on the user leaving, not on a hidden failure.
    _traceLine('dispose poses=${_enrol.length}/$_poseCount');
    // Temp enrolment data is only ever held in memory; leaving the screen
    // discards it.
    _enrol.clear();
    _captures.clear();
    _relit.clear();
    final CameraController? controller = _controller;
    _controller = null;
    controller?.stopImageStream();
    controller?.dispose();
    _faceDetector.close();
    super.dispose();
  }
}
