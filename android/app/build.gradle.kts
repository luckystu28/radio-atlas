import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keyPropertiesOverride =
    System.getenv("KEY_PROPERTIES_PATH")?.takeIf { it.isNotBlank() }
        ?: (findProperty("radioAtlasKeyProperties") as String?)?.takeIf { it.isNotBlank() }
val keyPropertiesFile = keyPropertiesOverride?.let { rootProject.file(it) }
    ?: rootProject.file("key.properties")
val keyProperties = Properties()
var keyPropertiesError: String? = null

fun releaseSigningProperty(name: String): String {
    val value = keyProperties.getProperty(name)
    if (value.isNullOrBlank()) {
        throw GradleException("Release signing failed: missing property '$name' in ${keyPropertiesFile.path}.")
    }
    return value
}

fun releaseKeyStoreFile(): File {
    val configuredStore = File(releaseSigningProperty("storeFile"))
    return when {
        configuredStore.isAbsolute -> configuredStore
        File(keyPropertiesFile.parentFile, configuredStore.path).isFile ->
            File(keyPropertiesFile.parentFile, configuredStore.path)
        else -> file(configuredStore)
    }
}

if (keyPropertiesFile.isFile) {
    try {
        FileInputStream(keyPropertiesFile).use { keyProperties.load(it) }
        for (name in listOf("storeFile", "storePassword", "keyAlias", "keyPassword")) {
            releaseSigningProperty(name)
        }
        val store = releaseKeyStoreFile()
        if (!store.isFile) {
            throw GradleException("Release signing failed: keystore ${store.path} does not exist.")
        }
        if (store.name == "debug.keystore" ||
            releaseSigningProperty("keyAlias").equals("androiddebugkey", ignoreCase = true)) {
            throw GradleException("Release signing failed: the configured key is a debug key. Use the upload key.")
        }
    } catch (e: GradleException) {
        keyPropertiesError = e.message
    } catch (e: java.io.IOException) {
        keyPropertiesError = "Release signing failed: cannot read ${keyPropertiesFile.path}."
    } catch (e: IllegalArgumentException) {
        keyPropertiesError = "Release signing failed: cannot parse ${keyPropertiesFile.path}."
    }
} else {
    keyPropertiesError =
        "Release signing failed: key.properties was not found at ${keyPropertiesFile.path}. " +
        "Create the gitignored android/key.properties file, or set KEY_PROPERTIES_PATH " +
        "(or -PradioAtlasKeyProperties) to the upload key properties file. " +
        "Release builds are never signed with the debug key."
}
val canSignRelease = keyPropertiesError == null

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
        // AABs and all APKs, including split APKs, use the version code from pubspec.yaml.
        // force-version-code-ignoring-abi is set in android/gradle.properties.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    packaging {
        // Keep native libraries uncompressed and aligned for direct loading.
        jniLibs.useLegacyPackaging = false
    }

    signingConfigs {
        if (canSignRelease) {
            create("release") {
                storeFile = releaseKeyStoreFile()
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
            // Only the upload key may sign release builds. There is no debug fallback.
            signingConfig = if (canSignRelease) {
                signingConfigs.getByName("release")
            } else {
                null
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

// Fail before any release task runs, while allowing debug and profile builds
// on machines without the upload key.
gradle.taskGraph.whenReady {
    val buildingRelease = allTasks.any {
        it.project == project && it.name.contains("Release")
    }
    if (buildingRelease && !canSignRelease) {
        throw GradleException(keyPropertiesError ?: "Release signing is not configured.")
    }
}
