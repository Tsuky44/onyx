group = "com.projectplayer.onyx_push"
version = "1.0-SNAPSHOT"

buildscript {
    val kotlinVersion = "2.4.20"
    repositories {
        google()
        mavenCentral()
    }

    dependencies {
        classpath("com.android.tools.build:gradle:9.3.1")
        classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:$kotlinVersion")
    }
}

allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

plugins {
    id("com.android.library")
}

android {
    namespace = "com.projectplayer.onyx_push"

    compileSdk = 36

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    sourceSets {
        getByName("main") {
            java.srcDirs("src/main/kotlin")
        }
        getByName("test") {
            java.srcDirs("src/test/kotlin")
        }
    }

    defaultConfig {
        // Aligné sur l'app, qui est à 23 depuis le scanner de QR codes.
        minSdk = 23
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    // Reçoit les messages et les déchiffre (Web Push, RFC 8291).
    //
    // Sans son `tink` : flutter_secure_storage apporte `tink-android`, qui a les
    // mêmes classes, et le build refuse les doublons. À garder à la version de
    // flutter_secure_storage.
    implementation("org.unifiedpush.android:connector:3.3.6") {
        exclude(group = "com.google.crypto.tink", module = "tink")
    }
    implementation("com.google.crypto.tink:tink-android:1.23.0")
    // S'abonne auprès des services Google avec la seule clé publique du
    // serveur : ni projet Firebase, ni google-services.json.
    implementation("org.unifiedpush.android:embedded-fcm-distributor:3.1.0")

    testImplementation("junit:junit:4.13.2")
}
