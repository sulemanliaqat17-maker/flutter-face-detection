import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Live thresholds behind the two strictness choices in Settings. Measured on
/// held-out data per 10-frame attempt (see lib/a.dart):
/// v2.14: slot 1 = v2.13 (all data + synthetic glasses/beard/skin/lighting,
/// 12 Android camera types); slot 2 = v2.10 wide model fine-tuned on real
/// camera lives only (no portrait photos) under overhead / dim / bright /
/// camera variations, plus synthetic laptop/monitor/tablet/phone screens.
///   ROSE held-out people @0.50: worst-case APCER 2.8%, BPCER 2.0%, ACER 2.4%
///   Real phone frames, 7 lighting conditions: live 91-100%, attacks 0-3.4%
///   Tonight's 12 real screen attacks (3 passed v2.13): 12/12 blocked.
// v2.1.0 research build: thresholds for the logistic fusion score, matched on
// validation to the old mean rule's genuine rejection at 0.50 / 0.55.
const double kBalancedThreshold = 0.35; // v2.2.4: v3n slot 1 (dull face / bright wall); spoof pass matched to v2.2.2 at 0.4
const double kStrictThreshold = 0.45; // v2.2.4

class AppSettings {
  const AppSettings({this.strict = false, this.developerMode = false});

  final bool strict;
  final bool developerMode;

  double get liveThreshold => strict ? kStrictThreshold : kBalancedThreshold;

  AppSettings copyWith({bool? strict, bool? developerMode}) => AppSettings(
        strict: strict ?? this.strict,
        developerMode: developerMode ?? this.developerMode,
      );
}

class SettingsNotifier extends StateNotifier<AppSettings> {
  SettingsNotifier() : super(const AppSettings()) {
    _load();
  }

  static const _kStrict = 'settings.strict';
  static const _kDev = 'settings.developerMode';

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      state = AppSettings(
        strict: p.getBool(_kStrict) ?? false,
        developerMode: p.getBool(_kDev) ?? false,
      );
    } catch (_) {
      // Preferences unavailable: keep the safe defaults.
    }
  }

  Future<void> setStrict(bool value) async {
    state = state.copyWith(strict: value);
    try {
      (await SharedPreferences.getInstance()).setBool(_kStrict, value);
    } catch (_) {}
  }

  Future<void> setDeveloperMode(bool value) async {
    state = state.copyWith(developerMode: value);
    try {
      (await SharedPreferences.getInstance()).setBool(_kDev, value);
    } catch (_) {}
  }
}

final settingsProvider =
    StateNotifierProvider<SettingsNotifier, AppSettings>((ref) => SettingsNotifier());

/// Check-ins and blocked attempts since the app was opened, shown on Home.
class SessionStats {
  const SessionStats({this.checkIns = 0, this.blocked = 0});
  final int checkIns;
  final int blocked;
}

final sessionStatsProvider = StateProvider<SessionStats>((ref) => const SessionStats());

/// Live and fake check-in attempts, kept across app restarts and shown on the
/// Verify screen. Live = the models judged the face real (verified or not
/// registered); fake = blocked as a photo, screen or mask.
class AttemptCounts {
  const AttemptCounts({this.live = 0, this.fake = 0});
  final int live;
  final int fake;
  int get total => live + fake;
}

class AttemptCountsNotifier extends StateNotifier<AttemptCounts> {
  AttemptCountsNotifier([AttemptCounts initial = const AttemptCounts()]) : super(initial);

  static const _kLive = 'attempts.live';
  static const _kFake = 'attempts.fake';

  /// Read once in main() before runApp, so the first frame already shows the
  /// saved totals (no async load racing the first count).
  static Future<AttemptCounts> loadSaved() async {
    try {
      final p = await SharedPreferences.getInstance();
      return AttemptCounts(live: p.getInt(_kLive) ?? 0, fake: p.getInt(_kFake) ?? 0);
    } catch (_) {
      return const AttemptCounts();
    }
  }

  Future<void> _save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setInt(_kLive, state.live);
      await p.setInt(_kFake, state.fake);
    } catch (_) {}
  }

  Future<void> record({required bool live}) async {
    state = AttemptCounts(
        live: state.live + (live ? 1 : 0), fake: state.fake + (live ? 0 : 1));
    await _save();
  }

  Future<void> reset() async {
    state = const AttemptCounts();
    await _save();
  }
}

final attemptCountsProvider =
    StateNotifierProvider<AttemptCountsNotifier, AttemptCounts>((ref) => AttemptCountsNotifier());

/// What a verification attempt ended with. Returned by the camera screen so
/// the result is shown on its own screen instead of a toast.
enum VerifyResultKind { verified, spoof, notRegistered }

/// The numbers behind a result, shown as one small grey line at the bottom of
/// the result screen so a screen recording of a failed check-in carries them.
/// Display only: nothing here feeds a decision.
class ResultDiagnostics {
  const ResultDiagnostics({required this.reason, this.model1, this.model2,
      this.fused, this.idBest, this.idSecond, this.luma});

  /// ok / liveness / identity / noface / duplicate
  final String reason;

  /// Mean p(real) of model 1, model 2 and the fused score over the last
  /// decision window of the face that was decided on.
  final double? model1, model2, fused;

  /// Best and second-best identity similarity.
  final double? idBest, idSecond;

  /// Mean face luma over the same window.
  final double? luma;
}

class VerifyOutcome {
  const VerifyOutcome(this.kind,
      {this.name, this.matchScore, this.facePng, this.at, this.diagnostics});

  final ResultDiagnostics? diagnostics;

  final VerifyResultKind kind;
  final String? name;

  /// Cosine similarity of the identity match, 0..1 (verified only).
  final double? matchScore;

  /// The crop the models scored, PNG encoded.
  final Uint8List? facePng;
  final DateTime? at;
}

/// What registration ended with.
enum RegisterResultKind { registered, duplicate }

class RegisterOutcome {
  const RegisterOutcome(this.kind,
      {required this.name, this.facePng, this.matchName, this.matchFacePng,
      this.matchScore});

  final RegisterResultKind kind;
  final String name;
  final Uint8List? facePng;
  final String? matchName;
  final Uint8List? matchFacePng;
  final double? matchScore;
}

/// What the person chose on a result screen.
enum ResultAction { home, retry, register }
