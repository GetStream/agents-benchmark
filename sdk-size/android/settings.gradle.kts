pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
        maven("https://stream-io-repo.com") {
            content { includeGroup("io.getstream") }
        }
        maven("https://jitpack.io")
        // stream-agents-android PR #57 @ 66af586 (core + voice) and its audio-only WebRTC,
        // published to the local Maven repository from that commit.
        mavenLocal {
            content {
                includeVersion("io.getstream", "stream-agents-android-core", "0.9.4-pr57-66af586")
                includeVersion("io.getstream", "stream-agents-android-voice", "0.9.4-pr57-66af586")
                includeModule("io.getstream", "stream-video-webrtc-android-audioonly")
            }
        }
    }
}

rootProject.name = "sdk-size-android"
include(":app")
