plugins {
    id("com.android.library")
}

val runtime = rootProject.file(providers.gradleProperty("openpane.officeRuntime").getOrElse(if (rootProject.name == "OpenPane") "../runtime/android-api29" else "../../runtime/android-api29"))
val runtimeNotice = runtime.resolve("assets/libreofficekit/NOTICE.txt")
val minimumApi = 29
require(
    runtime.resolve("assets/unpack").isDirectory &&
        runtimeNotice.isFile &&
        runtime.resolve("jniLibs/arm64-v8a/liblo-native-code.so").isFile,
) {
    "Prepare the Android runtime or set openpane.officeRuntime to its directory."
}
val runtimeApi = runtimeNotice.useLines { lines ->
    lines.firstOrNull { it.startsWith("Android API level: ") }
        ?.substringAfter("Android API level: ")?.toIntOrNull()
}
require(runtimeApi != null && runtimeApi in 1..minimumApi) {
    "Stage a LibreOfficeKit runtime for Android API $minimumApi or earlier with prepare-android-office-preview.py."
}

android {
    namespace = "org.openpane.runtime.assets"
    compileSdk = 35
    defaultConfig {
        minSdk = minimumApi
    }
    sourceSets["main"].assets.srcDir(runtime.resolve("assets"))
    sourceSets["main"].jniLibs.srcDir(runtime.resolve("jniLibs"))
}

if (rootProject.name == "OpenPane") apply(from = rootProject.file("publishing.gradle"))
