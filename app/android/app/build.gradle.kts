import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.dotwave.dotwave"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.dotwave.dotwave"
        minSdk = 24
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // Phones are arm64; DOTWAVE_ALL_ABIS=1 is used only for the x86_64 emulator tests.
        if (System.getenv("DOTWAVE_ALL_ABIS") == null) {
            ndk { abiFilters += "arm64-v8a" }
        }
    }

    // Plugins ship native libraries for every ABI; keep the APK arm64 only.
    packaging {
        jniLibs {
            if (System.getenv("DOTWAVE_ALL_ABIS") == null) {
                excludes += listOf("lib/armeabi-v7a/**", "lib/x86/**", "lib/x86_64/**")
            }
        }
    }

    // Put android/key.properties next to this project to sign with your own key;
    // without it the release APK is signed with the debug key (fine for sideloading).
    val keyFile = rootProject.file("key.properties")
    val keys = Properties().apply { if (keyFile.exists()) keyFile.inputStream().use { load(it) } }

    signingConfigs {
        if (keyFile.exists()) {
            create("release") {
                storeFile = rootProject.file(keys.getProperty("storeFile"))
                storePassword = keys.getProperty("storePassword")
                keyAlias = keys.getProperty("keyAlias")
                keyPassword = keys.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(if (keyFile.exists()) "release" else "debug")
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
