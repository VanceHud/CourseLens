plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android Gradle plugin.
    // Kotlin is handled by AGP 9's built-in Kotlin support; the legacy
    // org.jetbrains.kotlin.android plugin is intentionally not applied.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "dev.courselens.courselens"
    // Override Flutter 3.50.4's default compileSdk (36) to 37.
    // flutter_local_notifications 23.x pulls in androidx.core:core:1.19.0
    // whose AAR metadata declares minCompileSdk=37.
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "dev.courselens.courselens"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
    }

    buildTypes {
        release {
            // Signing with the debug keys for now, so `flutter run --release` and CI APK builds work out of the box.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    implementation("androidx.window:window:1.5.1")
    implementation("androidx.window:window-java:1.5.1")
}

flutter {
    source = "../.."
}
