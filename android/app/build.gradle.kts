import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties().apply {
    val keystorePropertiesFile = rootProject.file("key.properties")
    if (keystorePropertiesFile.isFile) {
        keystorePropertiesFile.inputStream().use(::load)
    }
}

android {
    namespace = "com.huaxin.wallet.android"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.huaxin.wallet.android"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    if (keystoreProperties.isNotEmpty()) {
        signingConfigs.create("release") {
            keyAlias = keystoreProperties.getProperty("keyAlias")
            keyPassword = keystoreProperties.getProperty("keyPassword")
            storeFile = rootProject.file(keystoreProperties.getProperty("storeFile"))
            storePassword = keystoreProperties.getProperty("storePassword")
        }
    }

    buildTypes {
        release {
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
            signingConfig = signingConfigs.findByName("release")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

// Client config files are optional until provider projects have been provisioned.
// Copy only these two public client configs; never package server private keys.
val pushConfigAssets = layout.buildDirectory.dir("generated/pushAssets")
val copyPushConfigs by tasks.registering(Sync::class) {
    from(projectDir) { include("google-services.json", "agconnect-services.json") }
    into(pushConfigAssets)
}
android.sourceSets.getByName("main").assets.srcDir(pushConfigAssets.get().asFile)
tasks.named("preBuild") { dependsOn(copyPushConfigs) }

dependencies {
    implementation("com.google.firebase:firebase-messaging:25.1.3")
    implementation("com.google.android.gms:play-services-base:18.9.0")
    implementation("com.huawei.hms:push:6.13.0.301")
}

// Share Flutter's canonical branding image with Android's native launch screen.
// 900px at xxhdpi is 300dp, matching LaunchScreen and the iOS storyboard.
val launchBrandingRes = layout.buildDirectory.dir("generated/launchBrandingRes")
val syncLaunchBranding by tasks.registering(Sync::class) {
    from(rootProject.file("../assets/images/launch_branding.png")) {
        into("drawable-xxhdpi")
    }
    into(launchBrandingRes)
}
android.sourceSets.getByName("main").res.srcDir(launchBrandingRes.get().asFile)
tasks.named("preBuild") { dependsOn(syncLaunchBranding) }
