import java.io.File
import java.io.FileInputStream
import java.util.Properties
import org.gradle.api.GradleException

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keyProperties = Properties()
val keyPropertiesFile = rootProject.file("key.properties")
if (keyPropertiesFile.isFile) {
    FileInputStream(keyPropertiesFile).use { keyProperties.load(it) }
}

fun signingValue(envKeys: List<String>, propKey: String): String {
    for (envKey in envKeys) {
        val v = System.getenv(envKey)?.trim()
        if (!v.isNullOrEmpty()) return v
    }
    return keyProperties.getProperty(propKey)?.trim().orEmpty()
}

val releaseStoreFilePath = signingValue(
    listOf("ROVIN_ANDROID_STORE_FILE", "YOURRADAR_ANDROID_STORE_FILE"),
    "storeFile",
)
val releaseStorePassword = signingValue(
    listOf("ROVIN_ANDROID_STORE_PASSWORD", "YOURRADAR_ANDROID_STORE_PASSWORD"),
    "storePassword",
)
val releaseKeyAlias = signingValue(
    listOf("ROVIN_ANDROID_KEY_ALIAS", "YOURRADAR_ANDROID_KEY_ALIAS"),
    "keyAlias",
)
val releaseKeyPassword = signingValue(
    listOf("ROVIN_ANDROID_KEY_PASSWORD", "YOURRADAR_ANDROID_KEY_PASSWORD"),
    "keyPassword",
)

val requireReleaseSigning =
    System.getenv("ROVIN_REQUIRE_RELEASE_SIGNING")?.trim()?.lowercase() in setOf("1", "true", "yes")
val hasAnyReleaseSigningInput =
    listOf(releaseStoreFilePath, releaseStorePassword, releaseKeyAlias, releaseKeyPassword)
        .any { it.isNotEmpty() }
val hasCompleteReleaseSigning =
    listOf(releaseStoreFilePath, releaseStorePassword, releaseKeyAlias, releaseKeyPassword)
        .all { it.isNotEmpty() }

if (hasAnyReleaseSigningInput && !hasCompleteReleaseSigning) {
    throw GradleException(
        "Incomplete Android release signing config. Provide storeFile, storePassword, keyAlias, and keyPassword via ROVIN_ANDROID_* (or YOURRADAR_ANDROID_*) env vars or android/key.properties.",
    )
}
if (requireReleaseSigning && !hasCompleteReleaseSigning) {
    throw GradleException(
        "ROVIN_REQUIRE_RELEASE_SIGNING is set, but Android release signing credentials are missing.",
    )
}

val resolvedReleaseStoreFile: File? = if (hasCompleteReleaseSigning) {
    val raw = File(releaseStoreFilePath)
    val resolved = if (raw.isAbsolute) raw else rootProject.file(releaseStoreFilePath)
    if (!resolved.isFile) {
        throw GradleException("Android release keystore file not found: ${resolved.path}")
    }
    resolved
} else {
    null
}

android {
    namespace = "dev.yourradar.yourradar"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "dev.yourradar.yourradar"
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

    signingConfigs {
        if (resolvedReleaseStoreFile != null) {
            create("release") {
                storeFile = resolvedReleaseStoreFile
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        release {
            // Uses official release signing when configured via env vars or android/key.properties;
            // preserves local personal debug signing when unconfigured.
            signingConfig = if (resolvedReleaseStoreFile != null) {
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

dependencies { implementation("com.google.zxing:core:3.5.3") }

flutter {
    source = "../.."
}
