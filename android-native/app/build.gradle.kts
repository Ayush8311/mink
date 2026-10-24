import groovy.json.JsonSlurper
import java.util.Properties

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.android)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.kotlin.serialization)
    alias(libs.plugins.ksp)
}

// ── Version ─────────────────────────────────────────────────────────────────
// package.json stays the single source of truth for both the web app and Android:
// versionName is its "version" and versionCode is MAJOR*10000 + MINOR*100 + PATCH,
// the same formula the Capacitor app used (1.0.1 → 10001), so 2.0.0 (20000)
// installs as an update over every earlier release.
@Suppress("UNCHECKED_CAST")
val appVersion = (JsonSlurper().parse(rootProject.file("../package.json")) as Map<String, Any>)["version"] as String
val versionMatch = Regex("""^(\d+)\.(\d+)\.(\d+)(?:-[0-9A-Za-z.-]+)?$""").matchEntire(appVersion)
    ?: throw GradleException("package.json version '$appVersion' is not MAJOR.MINOR.PATCH")
val (major, minor, patch) = versionMatch.destructured.toList().map { it.toInt() }
if (minor > 99 || patch > 99) throw GradleException("MINOR and PATCH must be below 100 for versionCode (got $appVersion)")
val appVersionCode = major * 10000 + minor * 100 + patch

// ── Supabase (public values only) ───────────────────────────────────────────
// The same VITE_ variables as the web app: from the environment (CI) or the
// repository's git-ignored .env. Only the project URL and the publishable key
// are ever read; a service-role key must never be placed in either.
val dotEnv = Properties().apply {
    val file = rootProject.file("../.env")
    if (file.exists()) file.readLines()
        .map { it.trim() }
        .filter { it.isNotEmpty() && !it.startsWith("#") && it.contains("=") }
        .forEach { line -> setProperty(line.substringBefore("=").trim(), line.substringAfter("=").trim().trim('"', '\'')) }
}
fun envValue(name: String): String = System.getenv(name)?.takeIf { it.isNotBlank() } ?: dotEnv.getProperty(name, "")
val supabaseUrl = envValue("VITE_SUPABASE_URL")
val supabaseKey = envValue("VITE_SUPABASE_PUBLISHABLE_KEY")
if (supabaseKey.startsWith("sb_secret_") || supabaseKey.contains("service_role")) {
    throw GradleException("VITE_SUPABASE_PUBLISHABLE_KEY must be the publishable (anon) key, never a secret key")
}

// ── Release signing ─────────────────────────────────────────────────────────
// The existing MINK release key (habit-release.jks), so this build installs over
// the Capacitor app as an update. Read from HABIT_* environment variables (CI), or
// from keystore.properties here or in ../android (the file the Capacitor build
// already uses). Nothing secret is ever stored in the repository.
val keystoreProps = Properties()
val keystorePropsFile = listOf(rootProject.file("keystore.properties"), rootProject.file("../android/keystore.properties"))
    .firstOrNull { it.exists() }
keystorePropsFile?.inputStream()?.use { keystoreProps.load(it) }
fun signingValue(env: String, prop: String): String? = System.getenv(env)?.takeIf { it.isNotBlank() } ?: keystoreProps.getProperty(prop)
val storeFilePath = signingValue("HABIT_KEYSTORE_FILE", "storeFile")
val releaseSigning = mapOf(
    "storeFile" to storeFilePath,
    "storePassword" to signingValue("HABIT_KEYSTORE_PASSWORD", "storePassword"),
    "keyAlias" to signingValue("HABIT_KEY_ALIAS", "keyAlias"),
    "keyPassword" to signingValue("HABIT_KEY_PASSWORD", "keyPassword"),
)
val hasReleaseSigning = releaseSigning.values.all { !it.isNullOrBlank() }
fun resolveStoreFile(path: String): File {
    val file = File(path)
    if (file.isAbsolute) return file
    return File(keystorePropsFile?.parentFile ?: rootProject.projectDir, path)
}

android {
    namespace = "com.ayush8311.habit"
    compileSdk = 36

    defaultConfig {
        // Unchanged from the Capacitor app: the native build is an in-place update.
        applicationId = "com.ayush8311.habit"
        minSdk = 24
        targetSdk = 36
        versionCode = appVersionCode
        versionName = appVersion
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        buildConfigField("String", "SUPABASE_URL", "\"$supabaseUrl\"")
        buildConfigField("String", "SUPABASE_PUBLISHABLE_KEY", "\"$supabaseKey\"")
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                storeFile = resolveStoreFile(releaseSigning.getValue("storeFile")!!)
                storePassword = releaseSigning["storePassword"]
                keyAlias = releaseSigning["keyAlias"]
                keyPassword = releaseSigning["keyPassword"]
            }
        }
    }

    buildTypes {
        debug {
            // Installs next to the release app, so testing never touches real data.
            applicationIdSuffix = ".debug"
            versionNameSuffix = "-debug"
        }
        release {
            if (hasReleaseSigning) signingConfig = signingConfigs.getByName("release")
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
        // Release-like test build: minified, shrunk and non-debuggable exactly like
        // release, but signed with the local debug key and installed under its own
        // id, so it can never be mistaken for (or installed over) the real app.
        // Used for performance measurements and R8 checks without the release key.
        create("staging") {
            initWith(getByName("release"))
            signingConfig = signingConfigs.getByName("debug")
            applicationIdSuffix = ".staging"
            versionNameSuffix = "-staging"
            matchingFallbacks += listOf("release")
        }
    }

    compileOptions {
        // java.time on Android 7 (minSdk 24).
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    buildFeatures {
        compose = true
        buildConfig = true
    }
    testOptions {
        unitTests.isIncludeAndroidResources = true
    }
    packaging {
        resources.excludes += setOf("/META-INF/{AL2.0,LGPL2.1}", "/META-INF/versions/9/previous-compilation-data.bin")
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
    }
}

ksp {
    arg("room.schemaLocation", "$projectDir/schemas")
    arg("room.generateKotlin", "true")
}

// A release build must carry the MINK release signature; never an unsigned "release".
gradle.taskGraph.whenReady {
    val wantsRelease = allTasks.any { it.project == project && it.name.matches(Regex("(assemble|bundle|package)Release")) }
    if (wantsRelease && !hasReleaseSigning) {
        throw GradleException(
            "Release signing is not configured. Set HABIT_KEYSTORE_FILE, HABIT_KEYSTORE_PASSWORD, HABIT_KEY_ALIAS " +
                "and HABIT_KEY_PASSWORD, or provide keystore.properties (see docs/ANDROID.md). " +
                "For a test build, run assembleDebug instead."
        )
    }
}

dependencies {
    coreLibraryDesugaring(libs.desugar.jdk.libs)
    implementation(libs.androidx.core.ktx)
    implementation(libs.androidx.core.splashscreen)
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.lifecycle.runtime.compose)
    implementation(libs.androidx.lifecycle.viewmodel.compose)
    implementation(libs.androidx.lifecycle.process)
    implementation(platform(libs.compose.bom))
    implementation(libs.compose.ui)
    implementation(libs.compose.ui.graphics)
    implementation(libs.compose.foundation)
    implementation(libs.compose.animation)
    implementation(libs.compose.material3)
    implementation(libs.compose.ui.tooling.preview)
    debugImplementation(libs.compose.ui.tooling)
    implementation(libs.room.runtime)
    implementation(libs.room.ktx)
    ksp(libs.room.compiler)
    implementation(libs.work.runtime.ktx)
    implementation(libs.glance.appwidget)
    implementation(libs.glance.material3)
    implementation(libs.kotlinx.coroutines.android)
    implementation(libs.kotlinx.serialization.json)
    implementation(libs.okhttp)
    implementation(libs.profileinstaller)

    testImplementation(libs.junit)
    testImplementation(libs.robolectric)
    testImplementation(libs.androidx.test.core)
    testImplementation(libs.androidx.test.junit)
    testImplementation(libs.kotlinx.coroutines.test)
    testImplementation(libs.room.testing)
    testImplementation(libs.okhttp.mockwebserver)
    androidTestImplementation(platform(libs.compose.bom))
    androidTestImplementation(libs.compose.ui.test.junit4)
    androidTestImplementation(libs.androidx.test.junit)
    debugImplementation(libs.compose.ui.test.manifest)
}
