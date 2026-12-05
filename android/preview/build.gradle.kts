plugins {
    id("com.android.library")
    id("org.jetbrains.kotlin.android")
}

val runtime = providers.gradleProperty("openpane.officeRuntime").orNull?.let(rootProject::file)
runtime?.let {
    require(it.resolve("assets/libreofficekit/NOTICE.txt").isFile &&
        it.resolve("assets/unpack").isDirectory &&
        it.resolve("jniLibs/arm64-v8a/liblo-native-code.so").isFile) {
        "openpane.officeRuntime must name a prepared LibreOfficeKit Android runtime."
    }
}

android {
    namespace = "com.openpane.preview"
    compileSdk = 35
    ndkVersion = "28.2.13676358"

    defaultConfig {
        minSdk = 31
        consumerProguardFiles("consumer-rules.pro")
    }

    runtime?.let {
        sourceSets["main"].assets.srcDir(it.resolve("assets"))
        sourceSets["main"].jniLibs.srcDir(it.resolve("jniLibs"))
    }

    buildFeatures.compose = true
    composeOptions.kotlinCompilerExtensionVersion = "1.5.8"
    kotlinOptions.jvmTarget = "17"
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

dependencies {
    api(platform("androidx.compose:compose-bom:2024.06.00"))
    api("androidx.compose.runtime:runtime")
    api("androidx.compose.ui:ui")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material:material-icons-core")
    implementation("androidx.compose.material3:material3")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.7.3")
}
