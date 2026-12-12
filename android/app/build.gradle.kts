plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val uploadKeystore = providers.environmentVariable("PRAKASH_UPLOAD_KEYSTORE").orNull
val unsignedBundle = providers.environmentVariable("PRAKASH_UNSIGNED_BUNDLE").orNull == "1"

android {
    namespace = "com.prakashelectronics.shop"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.prakashelectronics.shop"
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
        if (uploadKeystore != null) {
            create("upload") {
                storeFile = file(uploadKeystore)
                storePassword = providers.environmentVariable("PRAKASH_UPLOAD_STORE_PASSWORD").get()
                keyAlias = providers.environmentVariable("PRAKASH_UPLOAD_KEY_ALIAS").get()
                keyPassword = providers.environmentVariable("PRAKASH_UPLOAD_KEY_PASSWORD").get()
            }
        }
    }

    buildTypes {
        release {
            signingConfig = when {
                uploadKeystore != null -> signingConfigs.getByName("upload")
                unsignedBundle -> null
                else -> signingConfigs.getByName("debug")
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

dependencies {
    implementation("com.razorpay:checkout:1.6.41")
    constraints {
        implementation("com.razorpay:standard-core:1.7.23") {
            version { strictly("1.7.23") }
        }
    }
}
