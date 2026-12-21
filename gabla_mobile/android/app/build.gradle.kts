import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Applied only once google-services.json exists (dropped in from the Firebase console - see the
// push-notifications setup steps) so a build without it yet still succeeds instead of failing
// with "File google-services.json is missing".
if (file("google-services.json").exists()) {
    apply(plugin = "com.google.gms.google-services")
}

val mapsLocalProperties = Properties().apply {
    val file = rootProject.file("local.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}

val sampleAdMobId = "ca-app-pub-3940256099942544~3347511713"
val adMobAppId = System.getenv("GABLA_ADMOB_ANDROID_APP_ID")?.trim().orEmpty()
val rewardAdMode = System.getenv("GABLA_ADMOB_MODE")?.trim().orEmpty()
require(rewardAdMode in listOf("", "test", "live")) { "Invalid GABLA_ADMOB_MODE." }
if (rewardAdMode == "live") {
    require(Regex("ca-app-pub-[0-9]{16}~[0-9]{10}").matches(adMobAppId) &&
        !adMobAppId.startsWith("ca-app-pub-3940256099942544~")) {
        "A real Android AdMob app ID is required in live mode."
    }
}

android {
    namespace = "com.devcraft.gabla.gabla_mobile"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // flutter_local_notifications (push notifications) needs Java 8+ APIs desugared for
        // older Android versions.
        isCoreLibraryDesugaringEnabled = true
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.devcraft.gabla.gabla_mobile"
        manifestPlaceholders["GOOGLE_MAPS_API_KEY"] =
            System.getenv("GOOGLE_MAPS_ANDROID_API_KEY")
                ?: mapsLocalProperties.getProperty("maps.api.key", "")
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = maxOf(flutter.minSdkVersion, 24)
        manifestPlaceholders["ADMOB_APP_ID"] = if (rewardAdMode == "live") adMobAppId else sampleAdMobId
        manifestPlaceholders["ADMOB_MODE"] = rewardAdMode
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // Allow a release-mode presentation APK on low-memory build machines.
            // Store builds keep normal shrinking unless explicitly overridden.
            val shrinkRelease = providers.gradleProperty("gablaMinifyRelease").orNull != "false"
            isMinifyEnabled = shrinkRelease
            isShrinkResources = shrinkRelease
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation("com.google.android.gms:play-services-ads:25.6.0")
    implementation("com.google.android.ump:user-messaging-platform:4.0.0")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}
