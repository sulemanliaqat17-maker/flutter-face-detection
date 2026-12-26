# Face Recognition with Anti-Spoofing

<img src=".github/assets/banner.svg" alt="Face Recognition with Anti-Spoofing" width="100%">

A Flutter app that recognises people on the phone itself, and checks that a real person is there before it accepts a name. No photo leaves the device.

Hold up a printed photo or a phone screen, and a basic face recognition app will greet the photo. This one is built to refuse.

## How it works

```mermaid
flowchart LR
  A[Camera frame] --> B[Find the face<br/>ML Kit] --> C[Right distance?] --> D[Real or fake?<br/>two TFLite models]
  D -- fake --> X[Rejected]
  D -- real --> E[Face fingerprint<br/>FaceNet-512] --> F[Compare with enrolled faces] --> G[Name]
```

1. **Detect.** ML Kit finds the face, and the app asks the person to move closer or further away.
2. **Check it is real.** Two small models look for signs of a print or a screen.
3. **Recognise.** FaceNet turns the face into 512 numbers, which are compared with people saved on the phone.

## Run it

You need the [Flutter SDK](https://docs.flutter.dev/get-started/install) and an Android phone. The camera is needed, so an emulator is not enough.

```bash
flutter pub get
flutter run
```

**Built with:** Flutter, Dart, TensorFlow Lite, ML Kit, OpenCV, Riverpod, and Drift on SQLite.

## Research: testing on strangers

I retrained the anti-spoofing models on the ROSE-Youtu research dataset. The data was split by person, so no model was scored on anyone it had trained on.

Results on 99,420 face images:

| | Before | After |
|---|---|---|
| Real faces wrongly rejected | 41.3% | **1.8%** |
| Fake faces wrongly accepted | 20.6% | **8.0%** |
| Average error | 31.0% | **4.9%** |

**What this does not show:** these are offline results on a research dataset. Photos on paper are still the hardest attack, with about 17% accepted. The retrained models are not in this repository, because the dataset licence does not allow commercial use and they still need testing on real phones.

## Code map

| Path | Contents |
|---|---|
| [`lib/a.dart`](lib/a.dart) | Live camera screen: detection, real-or-fake check and recognition |
| [`lib/RegisterFaceScreen.dart`](lib/RegisterFaceScreen.dart) | Enrolling a new person |
| [`lib/database`](lib/database) | On-device storage |
| [`assets/models`](assets/models) | TensorFlow Lite models |
| [`tflite_flutter`](tflite_flutter) | A local copy of the open-source TensorFlow Lite plugin. Not my work |

## Credits

This version of the app was built mainly by Abdul Manan, with Saad Sohail and Muhammad Suleman. The anti-spoofing research above is by Muhammad Suleman.

---

Maintained by [Muhammad Suleman](https://github.com/sulemanliaqat17-maker). [Read the case study](https://muhammad-suleman-ai.vercel.app/projects/face-recognition-anti-spoofing).
