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
    }
}

rootProject.name = "OpenPane"
include(":mini")
if (!providers.gradleProperty("miniOnly").isPresent) {
    include(":runtime", ":ffi", ":preview", ":demo")
}
