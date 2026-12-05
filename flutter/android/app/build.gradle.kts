plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val officeRuntime = rootProject.file(
    providers.gradleProperty("openpane.officeRuntime").getOrElse("../../runtime/android-pdf-tiled"),
)
val lokIncludeDir = rootProject.file(
    providers.gradleProperty("openpane.lokIncludeDir").getOrElse("../../ios/Runtime/Headers"),
)
require(officeRuntime.resolve("assets/unpack").isDirectory &&
    officeRuntime.resolve("assets/libreofficekit/NOTICE.txt").isFile &&
    officeRuntime.resolve("jniLibs/arm64-v8a/liblo-native-code.so").isFile) {
    "Set openpane.officeRuntime to a prepared Android LibreOfficeKit runtime."
}
require(lokIncludeDir.resolve("LibreOfficeKit/LibreOfficeKit.h").isFile) {
    "Set openpane.lokIncludeDir to the LibreOfficeKit include directory."
}

android {
    namespace = "org.openpane.ffi.openpane_flutter_demo"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = "org.openpane.ffi.openpane_flutter_demo"
        minSdk = 31
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        externalNativeBuild.cmake.arguments +=
            "-DOPENPANE_LOK_INCLUDE_DIR=${lokIncludeDir.absolutePath}"
    }

    sourceSets["main"].assets.srcDir(officeRuntime.resolve("assets"))
    sourceSets["main"].jniLibs.srcDir(officeRuntime.resolve("jniLibs"))
    packaging.jniLibs.useLegacyPackaging = true

    externalNativeBuild {
        cmake {
            path = file("src/main/cpp/CMakeLists.txt")
            version = "3.22.1"
        }
    }

    buildTypes.configureEach {
        // Flutter adds its own defaults per build type.
        ndk.abiFilters.clear()
        ndk.abiFilters += "arm64-v8a"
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
