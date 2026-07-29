plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}

android {
    namespace = "dev.hfps.magpie"
    compileSdk = 36

    defaultConfig {
        applicationId = "dev.hfps.magpie"
        minSdk = 29
        targetSdk = 36
        versionCode = 1
        versionName = "0.1"
    }

    buildTypes {
        release {
            isMinifyEnabled = false
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }

    buildFeatures {
        compose = true
    }
}

dependencies {
    implementation(platform("androidx.compose:compose-bom:2024.09.00"))
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.ui:ui-graphics")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.activity:activity-compose:1.9.2")
    implementation("androidx.core:core-ktx:1.13.1")
    implementation("androidx.lifecycle:lifecycle-runtime-ktx:2.8.6")

    // WebSocket client only — no HTTP routing/server needed, so OkHttp
    // (not a full framework) is the lightest well-tested option here.
    implementation("com.squareup.okhttp3:okhttp:4.12.0")

    // QR scanning for pairing. Ready-made camera + scan Activity — much
    // less code than wiring CameraX + ML Kit ourselves for one QR read.
    implementation("com.journeyapps:zxing-android-embedded:4.3.0")
}
