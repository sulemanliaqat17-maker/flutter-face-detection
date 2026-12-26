/// Which anti-spoof pair this build loads.
///
/// Selected at compile time with
/// `--dart-define=ANTISPOOF_VARIANT=finetuned`. The default keeps the
/// production pair, so a plain `flutter build apk` still packages and loads
/// `first_model.tflite` / `second_model.tflite` exactly as before.
const String kAntiSpoofVariant =
    String.fromEnvironment('ANTISPOOF_VARIANT', defaultValue: 'production');

/// True for the research build that ships the ROSE-Youtu fine-tuned pair.
const bool kResearchBuild = kAntiSpoofVariant == 'finetuned';

/// True for the V24 temporal build (3-frame, high-res replay detection).
const bool kV24Build = kAntiSpoofVariant == 'v24_temporal';

/// Identity model: shared by all builds, never swapped by the variant.
/// v2.17.2: ArcFace MobileFaceNet (InsightFace buffalo_sc w600k_mbf, 112x112,
/// 5-point aligned). On ROSE (19 people, glasses, several phones) it
/// recognised 100% of check-ins against 93% for face_net_512, with 0 wrong
/// person accepts. Licence: InsightFace models are non-commercial research
/// only; a commercial deployment needs a licence or another model.
const String kIdentityModelAsset = 'assets/models/arcface_mbf.tflite';
const String kIdentityModelTag = 'arcface_mbf_v1';

/// The two anti-spoof slots. The research files live in their own directory
/// so an export can never overwrite the production assets.
const String kFirstModelAsset = kV24Build
    ? 'assets/models/research/first_model_v24_temporal.tflite'
    : (kResearchBuild
        ? 'assets/models/research/first_model_finetuned.tflite'
        : 'assets/models/first_model.tflite');

const String kSecondModelAsset = kV24Build
    ? 'assets/models/research/second_model_v24_temporal.tflite'
    : (kResearchBuild
        ? 'assets/models/research/second_model_finetuned.tflite'
        : 'assets/models/second_model.tflite');

/// File names only, for the on-screen diagnostics. The app shows these so a
/// screenshot proves which pair the running install actually loaded.
const String kFirstModelName = kV24Build
    ? 'first_model_v24_temporal.tflite'
    : (kResearchBuild ? 'first_model_finetuned.tflite' : 'first_model.tflite');

const String kSecondModelName = kV24Build
    ? 'second_model_v24_temporal.tflite'
    : (kResearchBuild
        ? 'second_model_finetuned.tflite'
        : 'second_model.tflite');

/// Shown in the app bar, the home screen and the per-verdict summary.
const String kResearchTitle = kV24Build
    ? 'V24 Temporal — High-Res Replay Protection'
    : 'Research Build — Fine-Tuned Anti-Spoofing Models';

/// Anti-spoof input size (V24 uses 224x224, V23 uses 128x128)
const int kAntiSpoofSize = kV24Build ? 224 : 128;

/// Temporal depth (V24 uses 3 frames, V23 uses 1)
const int kTemporalDepth = kV24Build ? 3 : 1;
