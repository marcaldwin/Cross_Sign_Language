plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.example.cross_sign_translator"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
        freeCompilerArgs += listOf("-Xjvm-default=all")
    }

    defaultConfig {
        applicationId = "com.example.cross_sign_translator"
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        ndk {
            abiFilters += listOf("armeabi-v7a", "arm64-v8a")
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            isShrinkResources = false
            signingConfig = signingConfigs.getByName("debug")
        }
    }

    androidResources {
        noCompress += listOf("tflite", "task")
    }

    packaging {
        jniLibs.useLegacyPackaging = false
    }
}

dependencies {
    // Java TFLite API — used directly by SignRecognizerHelper (no tflite_flutter).
    implementation("org.tensorflow:tensorflow-lite:2.13.0")
    // Flex delegate for Bidirectional LSTM (SELECT_TF_OPS) models.
    implementation("org.tensorflow:tensorflow-lite-select-tf-ops:2.13.0")
    // MediaPipe Tasks Vision for hand landmark detection.
    implementation("com.google.mediapipe:tasks-vision:0.10.9")
}

flutter {
    source = "../.."
}
