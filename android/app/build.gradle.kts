plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val benchmarkTarget = providers.gradleProperty("target").orNull
    ?.replace('\\', '/')
    ?.let { it == "tool/master_excel_spike.dart" || it.endsWith("/tool/master_excel_spike.dart") }
    ?: false

androidComponents {
    beforeVariants(selector().all()) { variant ->
        if (benchmarkTarget && variant.buildType != "debug") variant.enable = false
    }
}

android {
    namespace = "com.sunvine.scanner"
    compileSdk = flutter.compileSdkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.sunvine.scanner"
        manifestPlaceholders["scannerAppLabel"] =
            if (benchmarkTarget) "Sunvine Excel Benchmark" else "Sunvine Scanner"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
    }

    buildTypes {
        debug {
            applicationIdSuffix = if (benchmarkTarget) ".benchmark" else ".dev"
        }
    }

    packaging {
        jniLibs {
            // Keep every ABI while reducing the private APK download size.
            // Android extracts these unchanged libraries during installation.
            useLegacyPackaging = true
        }
    }
}

dependencies {
    implementation("androidx.camera:camera-camera2:1.4.2")
    implementation("androidx.camera:camera-core:1.4.2")
    implementation("androidx.camera:camera-lifecycle:1.4.2")
    implementation("androidx.camera:camera-view:1.4.2")
    implementation("com.google.mlkit:barcode-scanning:17.3.0")
    constraints {
        // mobile_scanner 5.x requests older native libraries with 4 KB ELF alignment.
        implementation("androidx.camera:camera-camera2:1.4.2")
        implementation("androidx.camera:camera-core:1.4.2")
        implementation("androidx.camera:camera-lifecycle:1.4.2")
        implementation("com.google.mlkit:barcode-scanning:17.3.0")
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
