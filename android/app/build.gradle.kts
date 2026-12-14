import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing. The release build reads the upload key from a
// key.properties file: the path in ANDROID_KEY_PROPERTIES when it is set
// (the CI release build writes one into a temporary directory), otherwise
// key.properties at the repository root (git-ignored, local builds).
// There is no fallback to debug signing: a release build without the key
// fails instead of producing a bundle Play would refuse.
val keystoreProperties = Properties()
val keystorePropertiesFile =
    System.getenv("ANDROID_KEY_PROPERTIES")?.let { file(it) }
        ?: rootProject.file("../key.properties")
if (keystorePropertiesFile.exists()) {
    keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }
}

android {
    namespace = "ch.oetiker.temp_aar_ature"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "ch.oetiker.temp_aar_ature"
        minSdk = flutter.minSdkVersion
        // Google Play refuses updates below API 36 since 2026-08-31.
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties.getProperty("keyAlias")
            keyPassword = keystoreProperties.getProperty("keyPassword")
            storeFile = keystoreProperties.getProperty("storeFile")?.let { file(it) }
            storePassword = keystoreProperties.getProperty("storePassword")
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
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
