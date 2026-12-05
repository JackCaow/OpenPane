plugins {
    id("com.android.library")
}

val runtime = rootProject.file(providers.gradleProperty("openpane.officeRuntime").getOrElse(if (rootProject.name == "OpenPane") "../runtime/android-pdf-tiled" else "../../runtime/android-pdf-tiled"))
require(
    runtime.resolve("assets/unpack").isDirectory &&
        runtime.resolve("assets/libreofficekit/NOTICE.txt").isFile &&
        runtime.resolve("jniLibs/arm64-v8a/liblo-native-code.so").isFile,
) {
    "Prepare the Android runtime or set openpane.officeRuntime to its directory."
}

android {
    namespace = "org.openpane.runtime.assets"
    compileSdk = 35
    defaultConfig {
        minSdk = 31
    }
    sourceSets["main"].assets.srcDir(runtime.resolve("assets"))
    sourceSets["main"].jniLibs.srcDir(runtime.resolve("jniLibs"))
}

if (rootProject.name == "OpenPane") apply(from = rootProject.file("publishing.gradle"))
