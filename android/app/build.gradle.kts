import org.jetbrains.kotlin.gradle.dsl.JvmTarget
import java.util.Properties

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

val localProperties = Properties().apply {
    val localPropertiesFile = rootProject.file("local.properties")
    if (localPropertiesFile.exists()) {
        localPropertiesFile.inputStream().use { load(it) }
    }
}

val releaseStoreFile = file("keystore.jks")
val releaseStorePassword = System.getenv("STORE_PASSWORD")?.takeIf { it.isNotBlank() } ?: localProperties.getProperty("storePassword")
val releaseKeyAlias = System.getenv("KEY_ALIAS")?.takeIf { it.isNotBlank() } ?: localProperties.getProperty("keyAlias")
val releaseKeyPassword = System.getenv("KEY_PASSWORD")?.takeIf { it.isNotBlank() } ?: localProperties.getProperty("keyPassword")
val hasReleaseSigning = releaseStoreFile.exists() &&
    releaseStorePassword != null &&
    releaseKeyAlias != null &&
    releaseKeyPassword != null

check(System.getenv("GITHUB_REF_TYPE") != "tag" || hasReleaseSigning) {
    "Tag builds require Android release signing"
}

fun panelVersionCode(version: String): Int {
    val parts = version.split('.')
    require(parts.size == 3 && parts.all { it.matches(Regex("0|[1-9][0-9]{0,2}")) }) {
        "Expected a miCloud version like 1.0.0 (each part 0..999)"
    }
    return parts.fold(0) { code, part -> code * 1000 + part.toInt() } + 1
}

val baseCode = panelVersionCode(flutter.versionName)

android {
    namespace = "com.follow.clash"
    compileSdk = libs.versions.compileSdk.get().toInt()
    ndkVersion = libs.versions.ndkVersion.get()

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "io.github.looing.micloud"
        minSdk = flutter.minSdkVersion
        targetSdk = libs.versions.targetSdk.get().toInt()
        versionCode = baseCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                storeFile = releaseStoreFile
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    packaging {
        jniLibs {
            useLegacyPackaging = true
        }
    }

    buildTypes {
        debug {
            isMinifyEnabled = false
            applicationIdSuffix = ".dev"
        }

        release {
            isMinifyEnabled = true
            isShrinkResources = true
            if (hasReleaseSigning) {
                signingConfig = signingConfigs.getByName("release")
            } else {
                signingConfig = signingConfigs.getByName("debug")
                applicationIdSuffix = ".dev"
            }

            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }

    sourceSets {
        // Unit tests live under android/tests/ instead of each module's src/test.
        getByName("test").java.setSrcDirs(listOf("../tests/app"))
    }
}

// Panel selects the ABI, so split and universal APKs must stay on the same upgrade path.
androidComponents.onVariants { variant ->
    if (variant.buildType == "profile") {
        variant.applicationId.set("io.github.looing.micloud.dev")
    }
    // Keep 0.0.1 installable over the previous 0.9.5 dev APK (2027009006).
    val code = variant.applicationId.map { id ->
        val offset = if (id.endsWith(".dev")) 2_027_010_000L else 0L
        val result = offset + baseCode
        require(result <= 2_100_000_000L) { "Android versionCode exceeds the supported range for $id" }
        result.toInt()
    }
    variant.outputs.forEach { it.versionCode.set(code) }
}

kotlin {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_17)
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation(project(":service"))
    implementation(project(":common"))
    implementation(project(":core"))
    implementation(libs.core.splashscreen)
    implementation(libs.gson)
    implementation(libs.smali.dexlib2) {
        exclude(group = "com.google.guava", module = "guava")
    }
    testImplementation(libs.junit)
    testImplementation(libs.kotlinx.coroutines.test)
}
