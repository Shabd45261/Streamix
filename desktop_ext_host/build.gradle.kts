import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    kotlin("jvm") version "2.4.0"
    application
}

group = "com.streamix"
version = "1.2.0"

kotlin {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_17)
        freeCompilerArgs.addAll("-Xskip-metadata-version-check")
    }
}

java {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
}

dependencies {
    // CloudStream provider API for the standard JVM. Gradle resolves the
    // `library-jvm` variant of the same 4.9.1 coordinates the Android build
    // uses, so plugin bytecode sees the exact classes it was compiled against.
    implementation("com.github.recloudstream.cloudstream:library:4.9.1") {
        exclude(group = "com.fleeksoft.ksoup", module = "ksoup-android")
    }
    implementation("com.github.recloudstream.cloudstream:library-jvm:4.9.1")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-core:1.11.0")
    // The library publishes these as runtime-scoped transitives; the host uses
    // Jackson for its JSON-RPC frames and org.json for manifest.json, so they
    // are declared directly to land on the compile classpath too.
    implementation("com.fasterxml.jackson.module:jackson-module-kotlin:2.13.1")
    implementation("org.json:json:20240303")
    implementation("com.squareup.okhttp3:okhttp:5.3.2")
    implementation("com.github.teamnewpipe:NewPipeExtractor:v0.26.3")
    // DEX -> JVM class file conversion for .cs3 packages at load time.
    implementation("de.femtopedia.dex2jar:dex-translator:2.4.28")
    implementation("de.femtopedia.dex2jar:dex-reader:2.4.28")
    implementation("de.femtopedia.dex2jar:d2j-external:2.4.28")
}

application {
    mainClass.set("com.streamix.exthost.MainKt")
}

tasks.register<Jar>("fatJar") {
    group = "build"
    description = "Builds the self-contained host jar shipped next to the Windows app."
    archiveFileName.set("streamix-exthost.jar")
    destinationDirectory.set(layout.buildDirectory.dir("dist"))
    duplicatesStrategy = DuplicatesStrategy.EXCLUDE
    manifest {
        attributes["Main-Class"] = "com.streamix.exthost.MainKt"
        attributes["Implementation-Version"] = project.version
    }
    from(sourceSets.main.get().output)
    dependsOn(configurations.runtimeClasspath)
    from({
        configurations.runtimeClasspath.get()
            .filter { it.name.endsWith(".jar") }
            .map { zipTree(it) }
    })
    exclude(
        "META-INF/*.SF",
        "META-INF/*.DSA",
        "META-INF/*.RSA",
        "META-INF/versions/**/module-info.class",
        "module-info.class",
        "META-INF/MANIFEST.MF",
    )
}
