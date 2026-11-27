import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

android {
    namespace = "com.tuan.diary_app"
    compileSdk = flutter.compileSdkVersion
    // 纯 Dart 应用，不含 native 代码，无需 NDK
    // ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.tuan.diary_app"
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // 自签名：debug 与 release 共用同一个本地 keystore，
    // 避免依赖 C:\Users\xxx\.android\debug.keystore
    signingConfigs {
        create("personal") {
            storeFile = file("diary-release.jks")
            storePassword = keystoreProperties.getProperty("storePassword", "diary2026")
            keyAlias = keystoreProperties.getProperty("keyAlias", "diary")
            keyPassword = keystoreProperties.getProperty("keyPassword", "diary2026")
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("personal")
            isMinifyEnabled = false
            isShrinkResources = false
        }
        debug {
            signingConfig = signingConfigs.getByName("personal")
        }
    }

    // 依赖里的 lint 检测器在 Java 21 API 上会崩（image_picker_android 的 ExifDataCopier），
    // 个人自用包直接关掉 release 的 lint vital 检查。
    lint {
        checkReleaseBuilds = false
        abortOnError = false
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
