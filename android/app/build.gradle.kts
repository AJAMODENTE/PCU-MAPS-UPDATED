plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    // END: FlutterFire Configuration
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    // Namespace must match your Kotlin package and MainActivity location
    namespace = "com.example.testthree"
    // maplibre_gl requires compileSdk 36+
    compileSdk = 36
    ndkVersion = "28.1.13356709"

    compileOptions {
        // Align with AGP 8.x requirements and Flutter's JDK (17)
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        // Keep app at JVM 17; transitive plugins (e.g., maplibre_gl) may use JVM 21 independently
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // Keep existing applicationId to preserve Firebase config; package/namespace remains "com.example.allinone"
        applicationId = "com.example.testthree"
        // ARCore requires minSdk 24+
        val baseMin = flutter.minSdkVersion
        minSdk = if (baseMin < 24) 24 else baseMin
        targetSdk = 36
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

flutter {
    source = "../.."
}

configurations.all {
    resolutionStrategy {
        force("com.google.ar:core:1.51.0")
    }
}

dependencies {
    // AR/SceneView and rendering
    implementation("io.github.sceneview:arsceneview:2.3.1")
    implementation("io.github.sceneview:sceneview:2.3.1")
    implementation("com.google.ar:core:1.51.0")
    // ML Kit for QR assist
    implementation("com.google.mlkit:barcode-scanning:17.2.0")
    // UI/support libs
    implementation("androidx.appcompat:appcompat:1.7.0")
    implementation("com.google.android.material:material:1.12.0")
    // WebView asset loader support for Street View module
    implementation("androidx.webkit:webkit:1.11.0")
}
