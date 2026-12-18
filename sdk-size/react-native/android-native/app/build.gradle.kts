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

    // Exact native Android dependencies declared by @stream-io/video-react-native-sdk@1.48.1 + @stream-io/react-native-webrtc@156.0.0
    "streamVideoImplementation"("io.getstream:stream-video-webrtc-android:156.0.7")
    "streamVideoImplementation"("io.github.crow-misia.libyuv:libyuv-android:0.36.0")
    "streamVideoImplementation"("androidx.lifecycle:lifecycle-process:2.10.0")

    // @stream-io/stream-agents@0.7.2 is pure JS; native deps are identical to streamVideo
    "streamAgentsImplementation"("io.getstream:stream-video-webrtc-android:156.0.7")
    "streamAgentsImplementation"("io.github.crow-misia.libyuv:libyuv-android:0.36.0")
    "streamAgentsImplementation"("androidx.lifecycle:lifecycle-process:2.10.0")

    // Voice without Stream Video: @stream-io/stream-agents (core `./voice`) + @stream-io/stream-agents-react-native
    // + @stream-io/react-native-webrtc-audio-only@156.0.2. The audio-only package's android/build.gradle
    // declares only this artifact (no libyuv, no lifecycle-process).
    "streamAgentsVoiceImplementation"("io.getstream:stream-video-webrtc-android-audioonly:156.0.10")
    // @stream-io/stream-agents-react-native's android/build.gradle: androidx.browser 1.9.0 with compileSdk >= 36 and
    // AGP >= 8.9.1 (1.8.0 below). Its other androidx imports come with react-android, as for the host app.
    "streamAgentsVoiceImplementation"("androidx.browser:browser:1.9.0")
}
