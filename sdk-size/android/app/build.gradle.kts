plugins {
    id("com.android.application")
}

android {
    namespace = "io.getstream.bench.sdksize"
    compileSdk = 37

    defaultConfig {
        applicationId = "io.getstream.bench.sdksize"
        minSdk = 24
        targetSdk = 37
        versionCode = 1
        versionName = "1.0"
    }

    flavorDimensions += "sdk"
    productFlavors {
        create("baseline") { dimension = "sdk" }
        create("streamAgents") { dimension = "sdk" }
        create("streamAgentsPiccolo") { dimension = "sdk" }
        create("streamVideo") { dimension = "sdk" }
        create("livekit") { dimension = "sdk" }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }

    splits {
        abi {
            isEnable = true
            reset()
            include("arm64-v8a")
            isUniversalApk = true
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    packaging {
        resources {
            excludes += setOf(
                "META-INF/LICENSE*",
                "META-INF/NOTICE*",
                "META-INF/AL2.0",
                "META-INF/LGPL2.1",
            )
        }
    }
}

dependencies {
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2")
    "streamAgentsImplementation"("io.getstream:stream-agents-android-core:0.9.7")
    "streamAgentsImplementation"("io.getstream:stream-agents-android-voice:0.9.7")
    "streamAgentsImplementation"("io.getstream:stream-agents-android-voice-webrtc:0.9.7")
    "streamAgentsPiccoloImplementation"("io.getstream:stream-agents-android-core:0.9.7")
    "streamAgentsPiccoloImplementation"("io.getstream:stream-agents-android-voice:0.9.7")
    "streamAgentsPiccoloImplementation"("io.getstream:stream-agents-android-voice-piccolo:0.9.7")
    "streamVideoImplementation"("io.getstream:stream-video-android-core:1.35.0")
    "livekitImplementation"("io.livekit:livekit-android:2.32.0")
}
