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
            content {
                includeGroup("io.getstream")
                includeGroup("io.getstream.piccolo")
            }
        }
        maven("https://jitpack.io")
    }
}

rootProject.name = "sdk-size-android"
include(":app")
