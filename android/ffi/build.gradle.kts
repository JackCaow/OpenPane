plugins {
    id("com.android.library")
    id("org.jetbrains.kotlin.android")
}

val headers = rootProject.file(providers.gradleProperty("openpane.lokIncludeDir").getOrElse(if (rootProject.name == "OpenPane") "../ios/Runtime/Headers" else "../../ios/Runtime/Headers"))
require(headers.resolve("LibreOfficeKit/LibreOfficeKit.h").isFile) {
    "Set openpane.lokIncludeDir to the LibreOfficeKit include directory."
}

android {
    namespace = "org.openpane.runtime"
    compileSdk = 35
    ndkVersion = "28.2.13676358"
    defaultConfig {
        minSdk = 31
        ndk.abiFilters += "arm64-v8a"
        externalNativeBuild.cmake.arguments += "-DOPENPANE_LOK_INCLUDE_DIR=${headers.absolutePath}"
        consumerProguardFiles("consumer-rules.pro")
    }
    externalNativeBuild {
        cmake {
            path = file("src/main/cpp/CMakeLists.txt")
            version = "3.22.1"
        }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions.jvmTarget = "17"
}

dependencies {
    implementation(project(if (rootProject.name == "OpenPane") ":runtime" else ":openpane-sdk-runtime"))
}

if (rootProject.name == "OpenPane") apply(from = rootProject.file("publishing.gradle"))
