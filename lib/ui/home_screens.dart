import 'package:face_detection_app/anti_spoof_variant.dart';
import 'package:face_detection_app/providers/api_face_detector_notifier.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'app_state.dart';
import 'flows.dart';
import 'theme.dart';
import 'widgets.dart';

/// Brand splash, then Home.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))
        ..forward();

  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 1600), () {
      if (!mounted) return;
      Navigator.of(context).pushReplacement(PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 450),
        pageBuilder: (_, __, ___) => const HomeScreen(),
        transitionsBuilder: (_, a, __, child) =>
            FadeTransition(opacity: a, child: child),
      ));
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Widget _ring(double size, double opacity) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white.withOpacity(opacity)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        body: Container(
          width: double.infinity,
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0, -0.55),
              radius: 1.2,
              colors: [Color(0xFF1E3FD9), Color(0xFF0E1A5C), AppColors.camera],
              stops: [0, 0.55, 1],
            ),
          ),
          child: SafeArea(
            child: Column(
              children: [
                const Spacer(flex: 5),
                Stack(alignment: Alignment.center, children: [
                  _ring(300, 0.08),
                  _ring(220, 0.12),
                  _ring(140, 0.18),
                  ScaleTransition(
                    scale: CurvedAnimation(parent: _c, curve: Curves.easeOutBack),
                    child: Container(
                      width: 76,
                      height: 76,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(24),
                        boxShadow: [BoxShadow(color: AppColors.brand.withOpacity(0.8), blurRadius: 50, spreadRadius: -10, offset: const Offset(0, 20))],
                      ),
                      child: const Icon(Icons.verified_user_rounded, color: AppColors.brand, size: 40),
                    ),
                  ),
                ]),
                const SizedBox(height: 8),
                FadeTransition(
                  opacity: CurvedAnimation(parent: _c, curve: const Interval(0.3, 1)),
                  child: Column(children: [
                    Text("FaceGuard",
                        style: AppText.h1.copyWith(color: Colors.white, fontSize: 34, letterSpacing: -0.8)),
                    const SizedBox(height: 8),
                    Text("Secure face check-in",
                        style: AppText.body.copyWith(color: Colors.white.withOpacity(0.72))),
                  ]),
                ),
                const Spacer(flex: 4),
                SizedBox(
                  width: 160,
                  child: AnimatedBuilder(
                    animation: _c,
                    builder: (_, __) => ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: _c.value,
                        minHeight: 4,
                        backgroundColor: Colors.white.withOpacity(0.15),
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text("Preparing secure camera…",
                    style: AppText.small.copyWith(color: Colors.white.withOpacity(0.6))),
                const SizedBox(height: 48),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _greeting() {
  final h = DateTime.now().hour;
  if (h < 12) return "Good morning";
  if (h < 17) return "Good afternoon";
  return "Good evening";
}

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  late Future<int> _registered = _countRegistered();

  Future<int> _countRegistered() async {
    try {
      final rows = await ref.read(databaseProvider).faceEmbeddingsDao.getAllFaces();
      return rows.length;
    } catch (_) {
      return 0;
    }
  }

  Future<void> _run(Future<void> Function() flow) async {
    await flow();
    if (mounted) setState(() => _registered = _countRegistered());
  }

  Widget _stat(String value, String label, {Color? color}) => Expanded(
        child: AppCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(value,
                  style: AppText.h2.copyWith(fontSize: 22, color: color ?? AppColors.ink)),
              const SizedBox(height: 2),
              Text(label, style: AppText.small.copyWith(fontSize: 12)),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final stats = ref.watch(sessionStatsProvider);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
            children: [
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                        color: AppColors.brand, borderRadius: BorderRadius.circular(11)),
                    child: const Icon(Icons.verified_user_rounded, color: Colors.white, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Text("FaceGuard", style: AppText.title.copyWith(fontSize: 18, fontWeight: FontWeight.w800)),
                  const Spacer(),
                  Material(
                    color: Colors.white,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: const BorderSide(color: AppColors.line)),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => Navigator.push(context,
                          MaterialPageRoute(builder: (_) => const SettingsScreen())),
                      child: const SizedBox(
                          width: 42, height: 42,
                          child: Icon(Icons.settings_outlined, color: AppColors.body, size: 21)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 28),
              Text(_greeting(), style: AppText.small.copyWith(fontSize: 14)),
              const SizedBox(height: 4),
              Text("Ready to check in?", style: AppText.h1),
              const SizedBox(height: 16),
              const Align(
                alignment: Alignment.centerLeft,
                child: StatusPill("Liveness protection on · models ready",
                    dot: true,
                    foreground: AppColors.successDark,
                    background: AppColors.successTint,
                    border: AppColors.successBorder),
              ),
              const SizedBox(height: 20),
              _CheckInCard(onTap: () => _run(() => startCheckIn(context, ref))),
              const SizedBox(height: 14),
              AppCard(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
                onTap: () => _run(() => startRegistration(context, ref)),
                child: Row(children: [
                  const IconTile(Icons.person_add_alt_1_rounded),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text("Register a new face", style: AppText.title),
                        const SizedBox(height: 2),
                        Text("5 quick poses · about 30 seconds", style: AppText.small),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
                ]),
              ),
              const SizedBox(height: 24),
              Row(children: [
                Text("This session", style: AppText.title),
                const Spacer(),
                Text("This device", style: AppText.small.copyWith(color: AppColors.muted)),
              ]),
              const SizedBox(height: 12),
              FutureBuilder<int>(
                future: _registered,
                builder: (_, snap) => Row(children: [
                  _stat("${stats.checkIns}", "Check-ins"),
                  const SizedBox(width: 10),
                  _stat("${stats.blocked}", "Blocked",
                      color: stats.blocked > 0 ? AppColors.danger : null),
                  const SizedBox(width: 10),
                  _stat(snap.hasData ? "${snap.data}" : "–", "Registered"),
                ]),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CheckInCard extends StatelessWidget {
  const _CheckInCard({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.brand, AppColors.brandDeep],
        ),
        boxShadow: [
          BoxShadow(color: AppColors.brand.withOpacity(0.55), blurRadius: 40, spreadRadius: -16, offset: const Offset(0, 18)),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: Stack(
            children: [
              Positioned(
                right: -40, top: -40,
                child: Container(width: 180, height: 180,
                    decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white.withOpacity(0.18)))),
              ),
              Positioned(
                right: -10, top: -10,
                child: Container(width: 120, height: 120,
                    decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white.withOpacity(0.22)))),
              ),
              Padding(
                padding: const EdgeInsets.all(22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    IconTile(Icons.face_retouching_natural_rounded,
                        size: 52, radius: 16,
                        color: Colors.white, background: Colors.white.withOpacity(0.16)),
                    const SizedBox(height: 18),
                    Text("Check in with your face",
                        style: AppText.h2.copyWith(color: Colors.white)),
                    const SizedBox(height: 6),
                    Text("Look at the camera for about 3 seconds. We confirm it's really you, live.",
                        style: AppText.small.copyWith(fontSize: 14, height: 20 / 14, color: Colors.white.withOpacity(0.8))),
                    const SizedBox(height: 18),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                      decoration: BoxDecoration(
                          color: Colors.white, borderRadius: BorderRadius.circular(AppRadius.button)),
                      child: Row(children: [
                        Text("Start check-in",
                            style: AppText.button.copyWith(fontSize: 15, color: AppColors.brand)),
                        const Spacer(),
                        const Icon(Icons.arrow_forward_rounded, color: AppColors.brand, size: 20),
                      ]),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Widget _sectionLabel(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(8, 22, 8, 8),
      child: Text(t, style: AppText.caption),
    );

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final n = ref.read(settingsProvider.notifier);

    Widget seg(String label, bool selected, VoidCallback onTap) => Expanded(
          child: GestureDetector(
            onTap: onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                color: selected ? Colors.white : Colors.transparent,
                borderRadius: BorderRadius.circular(9),
                boxShadow: selected ? const [BoxShadow(color: Color(0x1F101828), blurRadius: 3, offset: Offset(0, 1))] : null,
              ),
              alignment: Alignment.center,
              child: Text(label,
                  style: AppText.small.copyWith(
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                      color: selected ? AppColors.ink : AppColors.body)),
            ),
          ),
        );

    return Scaffold(
      appBar: AppBar(title: const Text("Settings")),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          _sectionLabel("VERIFICATION"),
          AppCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("Liveness strictness", style: AppText.title.copyWith(fontSize: 15, fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text("How hard it is for a photo or screen to pass", style: AppText.small),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(color: AppColors.fill, borderRadius: BorderRadius.circular(12)),
                  child: Row(children: [
                    seg("Balanced", !s.strict, () => n.setStrict(false)),
                    const SizedBox(width: 6),
                    seg("Strict", s.strict, () => n.setStrict(true)),
                  ]),
                ),
                const SizedBox(height: 12),
                Text(
                    s.strict
                        ? "Strict blocks more attacks, but real people may need to retry more often."
                        : "Balanced lets almost every real person through first time, while still blocking photos and screens.",
                    style: AppText.small.copyWith(fontSize: 12, color: AppColors.muted)),
              ],
            ),
          ),
          _sectionLabel("ATTEMPTS"),
          Builder(builder: (context) {
            final c = ref.watch(attemptCountsProvider);
            return AppCard(
              padding: const EdgeInsets.all(16),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text("Live ${c.live}  ·  Fake ${c.fake}",
                        style: AppText.title.copyWith(fontSize: 15, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text("Shown on the check-in screen", style: AppText.small),
                  ]),
                ),
                TextButton(
                  onPressed: c.total == 0
                      ? null
                      : () => ref.read(attemptCountsProvider.notifier).reset(),
                  child: const Text("Reset"),
                ),
              ]),
            );
          }),
          _sectionLabel("PEOPLE"),
          AppCard(
            padding: const EdgeInsets.all(16),
            onTap: () => startRegistration(context, ref),
            child: Row(children: [
              const IconTile(Icons.add_rounded, size: 36, radius: 10),
              const SizedBox(width: 12),
              Text("Register someone new",
                  style: AppText.title.copyWith(fontSize: 15, color: AppColors.brand)),
            ]),
          ),
          _sectionLabel("ABOUT"),
          AppCard(
            child: Column(children: [
              FutureBuilder<PackageInfo>(
                future: PackageInfo.fromPlatform(),
                builder: (_, snap) => ListTile(
                  title: Text("App version", style: AppText.title.copyWith(fontSize: 15, fontWeight: FontWeight.w600)),
                  trailing: Text(snap.hasData ? "${snap.data!.version} (${snap.data!.buildNumber})" : "…",
                      style: AppText.small.copyWith(fontSize: 14)),
                ),
              ),
              const Divider(height: 1, color: AppColors.lineSoft),
              ListTile(
                title: Text("Liveness models", style: AppText.title.copyWith(fontSize: 15, fontWeight: FontWeight.w600)),
                trailing: const StatusPill("Ready",
                    dot: true, foreground: AppColors.successDark, background: AppColors.successTint),
              ),
              const Divider(height: 1, color: AppColors.lineSoft),
              ListTile(
                onTap: () => Navigator.push(context,
                    MaterialPageRoute(builder: (_) => const DevToolsScreen())),
                title: Text("Developer tools", style: AppText.title.copyWith(fontSize: 15, fontWeight: FontWeight.w600)),
                subtitle: Text("Scores, sample collection, logs", style: AppText.small),
                trailing: const Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.lock_outline_rounded, size: 16, color: AppColors.muted),
                  Icon(Icons.chevron_right_rounded, color: AppColors.muted),
                ]),
              ),
            ]),
          ),
        ],
      ),
    );
  }
}

class DevToolsScreen extends ConsumerWidget {
  const DevToolsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    TextStyle mono(double size, {Color? color}) =>
        TextStyle(fontFamily: 'monospace', fontSize: size, color: color ?? Colors.white);
    return Scaffold(
      appBar: AppBar(
        title: const Text("Developer tools"),
        actions: const [
          Padding(
            padding: EdgeInsets.only(right: 16),
            child: Center(
              child: StatusPill("ADMIN",
                  foreground: Color(0xFFB54708), background: AppColors.cautionTint, border: Color(0xFFFEDF89)),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(18)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("ACTIVE CONFIGURATION",
                    style: AppText.caption.copyWith(color: Colors.white70)),
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text("Threshold", style: mono(11, color: Colors.white54)),
                    Text(s.liveThreshold.toStringAsFixed(2), style: mono(20, color: const Color(0xFF32D583))),
                  ])),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text("Decision", style: mono(11, color: Colors.white54)),
                    Text("trim-mean", style: mono(17)),
                  ])),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text("Views", style: mono(11, color: Colors.white54)),
                    Text("1x + 4x", style: mono(17)),
                  ])),
                ]),
                const SizedBox(height: 12),
                Text("$kFirstModelName + $kSecondModelName", style: mono(12, color: Colors.white70)),
              ],
            ),
          ),
          _sectionLabel("CAMERA SCREEN"),
          AppCard(
            child: SwitchListTile(
              value: s.developerMode,
              onChanged: (v) => ref.read(settingsProvider.notifier).setDeveloperMode(v),
              title: Text("Developer mode", style: AppText.title.copyWith(fontSize: 15, fontWeight: FontWeight.w600)),
              subtitle: Text(
                  "Shows live model scores, per-face status and sample collection (Auto real / Auto screen) on the check-in camera.",
                  style: AppText.small),
            ),
          ),
          _sectionLabel("DATA"),
          AppCard(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text("Saved samples & verdict images", style: AppText.title.copyWith(fontSize: 15, fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text("Every check-in saves the scored crop and frame for review. Labelled samples from Developer mode land in the same folder.",
                  style: AppText.small),
              const SizedBox(height: 10),
              Text("Download/FaceSamples/<phone model>",
                  style: mono(12, color: AppColors.body)),
            ]),
          ),
        ],
      ),
    );
  }
}
