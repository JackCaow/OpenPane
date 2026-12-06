plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "com.openpane.demo"
    compileSdk = 35
    ndkVersion = "28.2.13676358"

    defaultConfig {
        applicationId = "com.openpane.demo"
        minSdk = 29
        targetSdk = 35
        versionCode = 1
        versionName = "0.1.0"
        ndk.abiFilters += "arm64-v8a"
    }

    sourceSets["main"].assets.srcDir(rootProject.file("../samples"))
    // The LibreOffice Viewer runtime loads the extracted native libraries.
    packaging.jniLibs.useLegacyPackaging = true
    packaging.dex.useLegacyPackaging = true

    buildFeatures.compose = true
    composeOptions.kotlinCompilerExtensionVersion = "1.5.8"
    kotlinOptions.jvmTarget = "17"
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

dependencies {
    implementation(project(":preview"))
    implementation(platform("androidx.compose:compose-bom:2024.06.00"))
    implementation("androidx.activity:activity-compose:1.8.2")
    implementation("androidx.compose.material:material-icons-core")
    implementation("androidx.compose.material3:material3")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.7.3")
}
