import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.kasyaba.app"
    // Explicit Play release pins (Phase E-6). Google Play requires new app
    // submissions and updates to target API 35+; Flutter 3.44 resolves these
    // constants to API 36, which is installed in this build environment.
    // Keep minSdk on Flutter's supported floor (24) so the plugin set and
    // generated registrants stay in sync with the SDK.
    compileSdk = 36
    ndkVersion = flutter.ndkVersion // 28.2.13676358 with Flutter 3.44.2.

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.kasyaba.app"
        minSdk = flutter.minSdkVersion // 24 with Flutter 3.44.2.
        targetSdk = 36 // Play target-API requirement (>= 35).
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists()) {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            // Keeps scheduled reminders working after code shrinking.
            proguardFiles("proguard-rules.pro")
            ndk {
                debugSymbolLevel = "none"
            }
            if (keystorePropertiesFile.exists()) {
                signingConfig = signingConfigs.getByName("release")
            } else {
                signingConfig = signingConfigs.getByName("debug")
            }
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
