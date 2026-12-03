plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

import java.util.Properties

// Release signing: android/key.properties (git-ignored) names the upload
// keystore. CI writes it from GitHub secrets; locally it is copied from
// ~/.wake-release. Without it, release builds fall back to the debug key so
// `flutter run --release` still works — the release workflow verifies the
// signer, so a debug-signed APK can never be published.
val keyProperties = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}

// AGP pin (research / .claude/rules/android-native.md): pinned to AGP 8.9.1 +
// Gradle 8.11.1 + Kotlin 2.2.20 (android/settings.gradle.kts + the wrapper).
// Flutter 3.44's defaults (AGP 9 / Gradle 9 / Kotlin 2.3) break the plugin set —
// Gradle 9 removed jcenter(), which an older plugin still references. Stay on
// 8.x; avoid AGP 8.6/8.7 (just_audio release-mode ExoPlayer bug). compileSdk 36
// because androidx.core 1.18 (pulled by the plugin set) requires it; targetSdk
// stays 35 so runtime behavior does not change.

android {
    namespace = "dev.glennpray.wake"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // flutter_local_notifications (+ others) use Java 8+ time APIs that need
        // core-library desugaring on minSdk 24.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // The id must contain "alarm" or "clock". Transsion's freezer ("Hiber",
        // on Infinix / Tecno / itel) holds every alarm of a backgrounded app
        // until the app is opened again, except for packages whose name
        // contains "alarm", "clock" or "calendar"
        // (/product/tranusf/config/hiber/hiber.json, proxies.alarm.whitePackages).
        // Do not rename without re-running the closed-app alarm test on a
        // Transsion device.
        applicationId = "dev.glennpray.wake.alarmclock"
        // minSdk 23 is the `alarm` package floor (INSTALL-ANDROID Step 1); set
        // explicitly rather than inheriting flutter.minSdkVersion so a Flutter
        // SDK bump can never drop us below the plugin's requirement.
        // target/compile stay at the Flutter default.
        minSdk = flutter.minSdkVersion
        // minSdk >= 21 enables native multidex; kept explicit per the plugin's
        // install doc.
        multiDexEnabled = true
        targetSdk = 35
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (keyProperties.isNotEmpty()) {
            create("release") {
                keyAlias = keyProperties.getProperty("keyAlias")
                keyPassword = keyProperties.getProperty("keyPassword")
                storeFile = file(keyProperties.getProperty("storeFile"))
                storePassword = keyProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release")
                ?: signingConfigs.getByName("debug")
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

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
