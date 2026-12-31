plugins {
    id("com.android.application") version "8.9.1"
    id("org.jetbrains.kotlin.android") version "2.1.20"
    id("org.jetbrains.kotlin.plugin.compose") version "2.1.20"
}
android {
    namespace = "app.qemulator"
    compileSdk = 36
    defaultConfig {
        applicationId = "app.qemulator"
        minSdk = 26
        targetSdk = 35
        versionCode = 1
        versionName = "0.1"
    }
    defaultConfig { ndk { abiFilters += "arm64-v8a" } }
    externalNativeBuild { cmake { path = file("cpp/CMakeLists.txt") } }
    buildFeatures { compose = true }
    signingConfigs { getByName("debug") { storeFile = file("debug.keystore") } }
    compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
    kotlinOptions { jvmTarget = "17" }
    packaging { jniLibs { useLegacyPackaging = true } }
}
dependencies {
    implementation(platform("androidx.compose:compose-bom:2025.05.00"))
    implementation("androidx.activity:activity-compose:1.10.1")
    implementation("androidx.compose.material3:material3:1.4.0-alpha14")
    implementation("androidx.compose.material:material-icons-core:1.7.8")
}
android {
    lint { checkReleaseBuilds = false }
    buildTypes { getByName("release") {
        isMinifyEnabled = true
        signingConfig = signingConfigs.getByName("debug")
        proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard.pro")
    } }
}
