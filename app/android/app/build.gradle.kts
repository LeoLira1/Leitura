plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "br.leolira.leitura"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "br.leolira.leitura"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Assinatura fixa: o GitHub Actions grava leitura.jks e a senha a partir do secret APK_CHAVE.
    // Com ela, cada versão nova instala por cima da anterior, sem apagar os livros.
    val chave = file("leitura.jks")
    val senha = System.getenv("APK_SENHA")
    signingConfigs {
        if (chave.exists() && !senha.isNullOrEmpty()) {
            create("leitura") {
                storeFile = chave
                storePassword = senha
                keyAlias = "leitura"
                keyPassword = senha
            }
        }
    }

    buildTypes {
        release {
            // Sem a chave (ex.: teste local), usa a de debug.
            signingConfig = signingConfigs.findByName("leitura") ?: signingConfigs.getByName("debug")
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
