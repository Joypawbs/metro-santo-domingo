plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
}

val root = rootProject.projectDir.parentFile
val generatedAssets = layout.buildDirectory.dir("generated/routes")
val generateRoutes = tasks.register<Exec>("generateRoutes") {
    workingDir = root
    inputs.files(fileTree(root.resolve("tools/referencia")), root.resolve("android/routes.ts"), root.resolve("ios/MetroSD/Resources/red.json"))
    outputs.dir(generatedAssets)
    commandLine("node", "--import", "tsx", "android/routes.ts", generatedAssets.get().asFile.absolutePath)
}
android {
    namespace = "com.joypawbs.metrosd"
    compileSdk { version = release(37) { minorApiLevel = 1 } }
    defaultConfig {
        applicationId = "com.joypawbs.metrosd"
        minSdk = 26
        targetSdk = 37
        versionCode = 10400
        versionName = "1.4.0"
    }
    buildTypes {
        debug { applicationIdSuffix = ".preview" }
        // Mismo paquete de pruebas, sin el coste del depurador de Compose.
        create("preview") {
            initWith(getByName("release"))
            matchingFallbacks += "release"
            applicationIdSuffix = ".preview"
            signingConfig = signingConfigs.getByName("debug")
        }
    }
    buildFeatures { compose = true }
    sourceSets["main"].assets.srcDirs(root.resolve("ios/MetroSD/Resources"), generatedAssets.get().asFile)
}
tasks.named("preBuild") { dependsOn(generateRoutes) }

dependencies {
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.11.0")
    constraints {
        implementation("org.jetbrains.kotlinx:kotlinx-serialization-core:1.13.0")
    }
    implementation(platform("androidx.compose:compose-bom:2026.11.01"))
    implementation("androidx.activity:activity-compose:1.13.0")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-extended:1.7.8")
    implementation("dev.chrisbanes.haze:haze-blur:2.2.0")
    implementation("org.osmdroid:osmdroid-android:6.1.20")
    testImplementation("junit:junit:4.13.2")
}
