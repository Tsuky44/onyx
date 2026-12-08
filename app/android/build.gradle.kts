allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
// Some plugins (e.g. media_kit_video) pin an old compileSdk (31) that is lower
// than what their transitive AndroidX dependencies require (>= 33). Force every
// Android library module to compile against the app's compileSdk.
//
// 37, pas le 36 par défaut de Flutter 3.50 : permission_handler_android 14
// (tiré par flutter_chrome_cast) lit `Manifest.permission.ACCESS_LOCAL_NETWORK`
// et `VERSION_CODES.CINNAMON_BUN`, qui n'existent que dans l'API 37. Forcé à
// 36, il ne compilait plus (release du 2026-12-08). Même valeur que
// `compileSdk` dans app/build.gradle.kts.
subprojects {
    afterEvaluate {
        val androidExtension = extensions.findByName("android")
        if (androidExtension is com.android.build.gradle.BaseExtension) {
            androidExtension.compileSdkVersion(37)
        }
    }
}

subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
