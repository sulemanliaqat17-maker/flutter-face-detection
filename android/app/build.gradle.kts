plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.example.face_detection_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    // Research build: same app, fine-tuned anti-spoof pair, separate package
    // id so it installs beside the production APK. Enabled with
    // `flutter build apk -PresearchBuild=true` alongside the dart-define
    // ANTISPOOF_VARIANT=finetuned. Defaults to false, so the production build
    // keeps its id, label and models.
    val researchBuild = project.findProperty("researchBuild") == "true"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = if (researchBuild) {
            "com.example.face_detection_app.research"
        } else {
            "com.example.face_detection_app"
        }
        manifestPlaceholders["appLabel"] =
            if (researchBuild) "FaceGuard Research" else "FaceGuard"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = "${flutter.versionName}${if (researchBuild) "-research" else ""}"
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
            isMinifyEnabled = true

            // Removes unused resource files
            isShrinkResources = true

            // Registers the standard Android rules along with your custom file
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
