plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// AGP pin caveat (research / .claude/rules/android-native.md): avoid AGP 8.6/8.7
// with just_audio, and watch the `alarm` package's AGP 9 support. The AGP version
// is pinned in android/settings.gradle.kts (currently 9.0.1) — re-verify the
// alarm + just_audio plugins build green against it at each bump before the
// device reliability gate.

android {
    namespace = "dev.glennpray.wake"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "dev.glennpray.wake"
        // minSdk 23 is the `alarm` package floor (INSTALL-ANDROID Step 1); set
        // explicitly rather than inheriting flutter.minSdkVersion so a Flutter
        // SDK bump can never drop us below the plugin's requirement.
        // target/compile stay at the Flutter default.
        minSdk = 23
        // minSdk >= 21 enables native multidex; kept explicit per the plugin's
        // install doc.
        multiDexEnabled = true
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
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
