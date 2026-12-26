import 'package:camera/camera.dart';
import 'package:face_detection_app/FaceEmbedding.dart';
import 'package:face_detection_app/RegisterFaceScreen.dart';
import 'package:face_detection_app/a.dart';
import 'package:face_detection_app/anti_spoof_variant.dart';
import 'package:face_detection_app/providers/api_face_detector_notifier.dart';
import 'package:face_detection_app/widgets/customizable_textfield.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:face_detection_app/database/my_database.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/svg.dart';

import 'utils/logger.dart';
import 'ui/app_state.dart';
import 'ui/home_screens.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final AttemptCounts savedAttempts = await AttemptCountsNotifier.loadSaved();
  await _migrateIdentityModel();
  // Portrait only (as on iOS): the camera screens, the oval and the face
  // gates are laid out and calibrated for an upright phone.
  await SystemChrome.setPreferredOrientations(
      <DeviceOrientation>[DeviceOrientation.portraitUp]);
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    systemNavigationBarColor: Colors.transparent,
  ));
  runApp(ProviderScope(
    observers: [Logger()],
    overrides: [
      attemptCountsProvider.overrideWith((ref) => AttemptCountsNotifier(savedAttempts)),
    ],
    child: const MyApp(),
  ));
}

/// Registrations are embeddings of one recognition model; another model's
/// vectors are not comparable (v2.17.2 moved face_net_512 -> ArcFace). When
/// the model changes, the old registrations are cleared once so nobody is
/// matched against meaningless vectors; people register again.
Future<void> _migrateIdentityModel() async {
  try {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    if (prefs.getString('identity_model') == kIdentityModelTag) return;
    final MyDatabase db = MyDatabase();
    try {
      await db.faceEmbeddingsDao.deleteAll();
    } finally {
      await db.close();
    }
    await prefs.setString('identity_model', kIdentityModelTag);
    print('IDENTITY model changed to $kIdentityModelTag: old registrations cleared');
  } catch (e) {
    print('Identity model migration failed: $e');
  }
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  // This widget is the root of your application.
  @override
  Widget build(BuildContext context) {
    return ScreenUtilInit(
      designSize: const Size(375, 812),
      minTextAdapt: false,
      splitScreenMode: false,
      builder: (BuildContext context, Widget? child) {
        return child!;
      },
      child: MaterialApp(
        title: 'FaceGuard',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        home: const SplashScreen(),
        // Respect the phone's font size, but cap it so layouts stay intact.
        builder: (context, child) {
          final mq = MediaQuery.of(context);
          return MediaQuery(
            data: mq.copyWith(
                textScaler: mq.textScaler
                    .clamp(minScaleFactor: 0.9, maxScaleFactor: 1.15)),
            child: child!,
          );
        },
      ),
    );
  }
}

class HomeView extends ConsumerStatefulWidget {
  const HomeView({super.key});

  @override
  ConsumerState<HomeView> createState() => _HomeViewState();
}

class _HomeViewState extends ConsumerState<HomeView> {
  final nameController = TextEditingController();
  final nameFocusNode = FocusNode();
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  Uint8List? image = null;
  bool _busy = false;

  /// Camera and model failures used to surface only as an unhandled async
  /// exception (or not at all, since loadModel swallows its error), so the
  /// button looked dead. Every entry point now reports the reason.
  Future<void> _guard(Future<void> Function() body) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await body();
    } catch (e) {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text("Cannot start"),
          content: Text("$e"),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("OK"),
            ),
          ],
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<List<CameraDescription>> _camerasAndModels() async {
    final List<CameraDescription> cameras = await availableCameras();
    if (cameras.isEmpty) {
      throw "No camera found on this device";
    }
    await FaceEmbedding1.instance.loadModel();
    // loadModel records failure instead of throwing; without this check the
    // camera screen opens and every frame fails on a closed interpreter.
    if (!FaceEmbedding1.instance.isReady) {
      throw "Face models failed to load";
    }
    return cameras;
  }

  @override
  Widget build(BuildContext context) {
    image = ref.watch(imageMemoryProvider);
    return Scaffold(
        body: Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF667eea),
            Color(0xFF764ba2),
          ],
        ),
      ),
      child: SafeArea(
        child: SingleChildScrollView(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 24.w),
            child: Form(
              key: _formKey,
              child: Column(
                children: [
                  SizedBox(height: 40.h),
                  // App Title
                  Text(
                    "Face Recognition",
                    style: TextStyle(
                      fontSize: 32.sp,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                      letterSpacing: 1.2,
                    ),
                  ),
                  SizedBox(height: 8.h),
                  Text(
                    "Secure & Fast Authentication",
                    style: TextStyle(
                      fontSize: 14.sp,
                      color: Colors.white70,
                      letterSpacing: 0.5,
                    ),
                  ),
                  SizedBox(height: 50.h),
                  
                  // Profile Image Container
                  Container(
                    padding: EdgeInsets.all(8.w),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black26,
                          blurRadius: 20,
                          offset: Offset(0, 10),
                        ),
                      ],
                    ),
                    child: ClipOval(
                      child: image != null
                          ? Image.memory(
                              image!,
                              height: 160.h,
                              width: 160.w,
                              fit: BoxFit.cover,
                            )
                          : Container(
                              height: 160.h,
                              width: 160.w,
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [Color(0xFF667eea), Color(0xFF764ba2)],
                                ),
                              ),
                              child: Icon(
                                Icons.person,
                                size: 80.sp,
                                color: Colors.white,
                              ),
                            ),
                    ),
                  ),
                  
                  SizedBox(height: 50.h),
                  
                  // Name Input Card
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16.r),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black12,
                          blurRadius: 15,
                          offset: Offset(0, 8),
                        ),
                      ],
                    ),
                    child: CustomizableTextField(
                      title: null,
                      controller: nameController,
                      textfieldDecorationType: TextfieldDecorationType.Outline,
                      hintText: "Enter Your Name",
                      focusNode: nameFocusNode,
                      validator: (value) {
                        if (value!.length < 3) {
                          return "Name must be at least 3 characters";
                        }
                        return null;
                      },
                      onChanged: (value) {},
                      prefixIcon: null,
                      suffixIcon: null,
                      prefixWidget: Icon(Icons.person_outline, color: Color(0xFF667eea), size: 24.sp),
                      prefixPadding: EdgeInsets.only(
                          left: 20.w, right: 12.w, top: 18.h, bottom: 18.h),
                      suffixPadding:
                          EdgeInsets.symmetric(horizontal: 10.w, vertical: 18.h),
                      focusedIconColor: Color(0xFF667eea),
                      unfocusedIconColor: Colors.grey,
                      hideText: false,
                      textInputType: TextInputType.name,
                      textInputAction: TextInputAction.done,
                    ),
                  ),
                  
                  SizedBox(height: 40.h),
                  
                  // Action Buttons
                  _ModernButton(
                    text: "Start Face Detection",
                    icon: Icons.face_retouching_natural,
                    onPressed: _busy ? null : () => _guard(() async {
                      ref.refresh(fakeCountProvider);
                      ref.refresh(realCountProvider);
                      final cameras = await _camerasAndModels();
                      if (!mounted) return;
                      await Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (context) => CameraScreen7a(
                                    cameras: cameras,
                                    name: nameController.text,
                                  )));
                      await FaceEmbedding1.instance.dispose();
                    }),
                    busy: _busy,
                  ),
                  
                  SizedBox(height: 16.h),
                  
                  _ModernButton(
                    text: "Register New Face",
                    icon: Icons.person_add_alt_1,
                    onPressed: _busy ? null : () => _guard(() async {
                      if (!(_formKey.currentState?.validate() ?? false)) return;
                      await _camerasAndModels();
                      if (!mounted) return;
                      await Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (context) => RegisterFaceScreen(
                                    name: nameController.text,
                                  )));
                      await FaceEmbedding1.instance.dispose();
                    }),
                    busy: _busy,
                    isSecondary: true,
                  ),
                  
                  SizedBox(height: 40.h),
                  
                  if (kResearchBuild)
                    Container(
                      padding: EdgeInsets.all(12.w),
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(12.r),
                      ),
                      child: Text(
                        "$kResearchTitle\nModels: $kFirstModelName + $kSecondModelName",
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11.sp,
                          color: Colors.white,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    ));
  }
}

class _ModernButton extends StatelessWidget {
  final String text;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool busy;
  final bool isSecondary;

  const _ModernButton({
    required this.text,
    required this.icon,
    this.onPressed,
    this.busy = false,
    this.isSecondary = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      height: 56.h,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16.r),
        gradient: isSecondary
            ? null
            : LinearGradient(
                colors: [Colors.white, Colors.white.withOpacity(0.9)],
              ),
        color: isSecondary ? Colors.white.withOpacity(0.2) : null,
        boxShadow: isSecondary ? [] : [
          BoxShadow(
            color: Colors.black12,
            blurRadius: 15,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: MaterialButton(
        onPressed: onPressed,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16.r),
        ),
        child: busy
            ? SizedBox(
                height: 24.h,
                width: 24.w,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    isSecondary ? Colors.white : Color(0xFF667eea),
                  ),
                ),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    icon,
                    color: isSecondary ? Colors.white : Color(0xFF667eea),
                    size: 24.sp,
                  ),
                  SizedBox(width: 12.w),
                  Text(
                    text,
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w600,
                      color: isSecondary ? Colors.white : Color(0xFF667eea),
                      letterSpacing: 0.5,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
