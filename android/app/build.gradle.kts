import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keyPropertiesOverride = System.getenv("KEY_PROPERTIES_PATH")?.takeIf { it.isNotBlank() }
val keyPropertiesFile = keyPropertiesOverride?.let { rootProject.file(it) }
    ?: rootProject.file("key.properties")
if (keyPropertiesOverride != null && !keyPropertiesFile.isFile) {
    throw GradleException("KEY_PROPERTIES_PATH is set, but the signing properties file does not exist.")
}
val hasReleaseSigning = keyPropertiesFile.isFile
val keyProperties = Properties()
if (hasReleaseSigning) {
    FileInputStream(keyPropertiesFile).use { keyProperties.load(it) }
}

fun releaseSigningProperty(name: String): String {
    val value = keyProperties.getProperty(name)
    if (value.isNullOrBlank()) {
        throw GradleException("Missing signing property: $name")
    }
    return value
}

android {
    namespace = "com.radioatlas.radio_atlas"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.radioatlas.radio_atlas"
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

    packaging {
        // Compressed native code keeps the download small enough to send.
        jniLibs.useLegacyPackaging = true
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                val configuredStore = File(releaseSigningProperty("storeFile"))
                storeFile = when {
                    configuredStore.isAbsolute -> configuredStore
                    File(keyPropertiesFile.parentFile, configuredStore.path).isFile ->
                        File(keyPropertiesFile.parentFile, configuredStore.path)
                    else -> file(configuredStore)
                }
                storePassword = releaseSigningProperty("storePassword")
                keyAlias = releaseSigningProperty("keyAlias")
                keyPassword = releaseSigningProperty("keyPassword")
                keyProperties.getProperty("storeType")?.takeIf { it.isNotBlank() }?.let {
                    storeType = it
                }
            }
        }
    }

    buildTypes {
        release {
            // Use the upload key when configured; otherwise allow contributors and CI
            // to build without signing setup. Debug-signed bundles are not for Google Play.
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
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
