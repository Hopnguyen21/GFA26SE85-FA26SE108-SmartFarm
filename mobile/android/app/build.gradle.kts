import java.util.Properties
import java.io.FileInputStream
import java.util.Base64

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

val demoHttpApiDefine = Base64.getEncoder().encodeToString("ALLOW_DEMO_HTTP_API=true".toByteArray())
val allowDemoHttpApi = providers.gradleProperty("dart-defines")
    .map { it.split(',').contains(demoHttpApiDefine) }
    .getOrElse(false)

android {
    namespace = "com.smartfarm.smartfarm_mobile"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.smartfarm.smartfarm_mobile"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["smartfarmNetworkSecurityConfig"] = "@null"
    }

    signingConfigs {
        create("release") {
            // Nạp thông tin ký từ biến môi trường (CI/CD Secrets) hoặc key.properties cục bộ
            val keyAliasProp = System.getenv("SMARTFARM_KEY_ALIAS") ?: keystoreProperties.getProperty("keyAlias")
            val keyPasswordProp = System.getenv("SMARTFARM_KEY_PASSWORD") ?: keystoreProperties.getProperty("keyPassword")
            val storeFileProp = System.getenv("SMARTFARM_STORE_FILE") ?: keystoreProperties.getProperty("storeFile")
            val storePasswordProp = System.getenv("SMARTFARM_STORE_PASSWORD") ?: keystoreProperties.getProperty("storePassword")

            if (!keyAliasProp.isNullOrBlank() &&
                !keyPasswordProp.isNullOrBlank() &&
                !storeFileProp.isNullOrBlank() &&
                !storePasswordProp.isNullOrBlank()
            ) {
                keyAlias = keyAliasProp
                keyPassword = keyPasswordProp
                storeFile = rootProject.file(storeFileProp)
                storePassword = storePasswordProp
            }
        }
    }

    buildTypes {
        debug {
            applicationIdSuffix = ".debug"
        }
        release {
            if (allowDemoHttpApi) {
                manifestPlaceholders["smartfarmNetworkSecurityConfig"] = "@xml/demo_http_network_security"
            }
            val releaseSigning = signingConfigs.getByName("release")
            if (releaseSigning.storeFile != null && releaseSigning.storeFile!!.exists()) {
                signingConfig = releaseSigning
            } else {
                // TUYỆT ĐỐI không dùng debug key cho bản release.
                // Nếu chưa cấu hình chứng chỉ release thực tế, để null để ngăn xuất bản nhầm.
                signingConfig = null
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
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

// Chỉ áp dụng Google Services plugin khi đã đặt file google-services.json vào mobile/android/app/.
if (file("google-services.json").exists()) {
    apply(plugin = "com.google.gms.google-services")
}
