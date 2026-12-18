plugins {
    id("com.android.application")
}

android {
    namespace = "io.getstream.bench.rnsize"
    compileSdk = 37

    defaultConfig {
        applicationId = "io.getstream.bench.rnsize"
        minSdk = 24
        targetSdk = 37
        versionCode = 1
        versionName = "1.0"
    }

    flavorDimensions += "sdk"
    productFlavors {
        create("baseline") { dimension = "sdk" }
        create("livekit") { dimension = "sdk" }
        create("streamVideo") { dimension = "sdk" }
        create("streamAgents") { dimension = "sdk" }
        create("streamAgentsVoice") { dimension = "sdk" }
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
}

dependencies {
    // Exact native Android dependencies declared by @livekit/react-native@3.2.0 + @livekit/react-native-webrtc@150.2.0
    "livekitImplementation"("io.github.webrtc-sdk:android-prefixed:150.7871.04")
    "livekitImplementation"("io.livekit:noise:2.0.0")
    "livekitImplementation"("com.github.davidliu:audioswitch:89582c47c9a04c62f90aa5e57251af4800a62c9a")

    // Exact native Android dependencies declared by @stream-io/video-react-native-sdk@1.49.2 + @stream-io/react-native-webrtc@156.0.2
    "streamVideoImplementation"("io.getstream:stream-video-webrtc-android:156.0.7")
    "streamVideoImplementation"("io.github.crow-misia.libyuv:libyuv-android:0.36.0")
    "streamVideoImplementation"("androidx.lifecycle:lifecycle-process:2.10.0")

    // @stream-io/stream-agents@0.9.7 (`/video`) is pure JS; native deps are identical to streamVideo
    "streamAgentsImplementation"("io.getstream:stream-video-webrtc-android:156.0.7")
    "streamAgentsImplementation"("io.github.crow-misia.libyuv:libyuv-android:0.36.0")
    "streamAgentsImplementation"("androidx.lifecycle:lifecycle-process:2.10.0")

    // Exact native Android dependencies declared by @stream-io/stream-agents-react-native@0.9.7 (`/voice`)
    // + @stream-io/react-native-webrtc-audio-only@156.0.2. No Stream Video SDK. androidx.browser is 1.9.0
    // (Auth Tab) because compileSdk >= 36 and AGP >= 8.9.1.
    "streamAgentsVoiceImplementation"("io.getstream:stream-video-webrtc-android-audioonly:156.0.10")
    "streamAgentsVoiceImplementation"("androidx.browser:browser:1.9.0")
}
