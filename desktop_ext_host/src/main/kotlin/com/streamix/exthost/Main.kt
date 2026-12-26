@file:OptIn(ExperimentalCoroutinesApi::class)

package com.streamix.exthost

import android.content.Context
import com.fasterxml.jackson.databind.JsonNode
import com.fasterxml.jackson.databind.ObjectMapper
import com.googlecode.d2j.dex.Dex2jar
import com.lagradost.cloudstream3.APIHolder
import com.lagradost.cloudstream3.AnimeLoadResponse
import com.lagradost.cloudstream3.Episode
import com.lagradost.cloudstream3.LiveStreamLoadResponse
import com.lagradost.cloudstream3.LoadResponse
import com.lagradost.cloudstream3.MainAPI
import com.lagradost.cloudstream3.MainPageRequest
import com.lagradost.cloudstream3.MovieLoadResponse
import com.lagradost.cloudstream3.SearchResponse
import com.lagradost.cloudstream3.SubtitleFile
import com.lagradost.cloudstream3.TvSeriesLoadResponse
import com.lagradost.cloudstream3.plugins.BasePlugin
import com.lagradost.cloudstream3.plugins.Plugin
import com.lagradost.cloudstream3.utils.ExtractorLink
import com.lagradost.cloudstream3.utils.extractorApis
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import okhttp3.OkHttpClient
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONObject
import org.schabi.newpipe.extractor.NewPipe
import org.schabi.newpipe.extractor.downloader.Downloader
import org.schabi.newpipe.extractor.downloader.Request
import org.schabi.newpipe.extractor.downloader.Response
import org.schabi.newpipe.extractor.exceptions.ReCaptchaException
import java.io.File
import java.io.FileDescriptor
import java.io.FileOutputStream
import java.io.PrintStream
import java.net.URL
import java.net.URLClassLoader
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.zip.ZipFile

/**
 * Streamix desktop CloudStream extension host.
 *
 * Runs as a child process of the Windows app and speaks newline-delimited JSON
 * on stdin/stdout (logs go to stderr). A `.cs3` package is a ZIP with
 * `manifest.json` + `classes.dex`; the dex is translated to a jar with dex2jar
 * and loaded through a [URLClassLoader] whose parent is this host's class
 * loader, so the plugin binds to the same CloudStream API classes the host
 * exposes. The exposed methods mirror the Android ExtensionHost one-for-one.
 */

private val protoOut = PrintStream(FileOutputStream(FileDescriptor.out), true, "UTF-8")
private val mapper = ObjectMapper()
private val log: (String) -> Unit = { System.err.println("[exthost] $it") }

private class LoadedExtension(
    val path: String,
    val name: String,
    val version: Int,
    val plugin: BasePlugin,
    val loader: URLClassLoader,
    val dir: File,
)

private class NewPipeDownloader private constructor(builder: OkHttpClient.Builder) : Downloader() {
    private val client: OkHttpClient = builder.readTimeout(30, TimeUnit.SECONDS).build()

    override fun execute(request: Request): Response {
        val httpMethod = request.httpMethod()
        val url = request.url()
        val headers = request.headers()
        val dataToSend = request.dataToSend()
        val requestBody = dataToSend?.toRequestBody(null, 0, dataToSend.size)
        val builder = okhttp3.Request.Builder()
            .method(httpMethod, requestBody)
            .url(url)
            .addHeader("User-Agent", USER_AGENT)
        for ((name, values) in headers) {
            if (values.size > 1) {
                builder.removeHeader(name)
                values.forEach { builder.addHeader(name, it) }
            } else if (values.size == 1) {
                builder.header(name, values[0])
            }
        }
        val response = client.newCall(builder.build()).execute()
        if (response.code == 429) {
            response.close()
            throw ReCaptchaException("reCaptcha Challenge requested", url)
        }
        val body = response.body.string()
        return Response(
            response.code,
            response.message,
            response.headers.toMultimap(),
            body,
            response.request.url.toString(),
        )
    }

    companion object {
        private const val USER_AGENT =
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36"
        private var instance: NewPipeDownloader? = null
        fun getInstance(): NewPipeDownloader = instance ?: NewPipeDownloader(OkHttpClient.Builder()).also { instance = it }
    }
}

class ExtensionHost(private val workRoot: File) {
    private val plugins = LinkedHashMap<String, LoadedExtension>()
    private val context = Context(File(workRoot, "android").apply { mkdirs() })

    init {
        workRoot.mkdirs()
        try {
            NewPipe.init(NewPipeDownloader.getInstance())
        } catch (t: Throwable) {
            log("NewPipe downloader init failed: ${t.message}")
        }
    }

    @Synchronized
    fun loadExtension(path: String): Map<String, Any?> {
        plugins[path]?.let { existing ->
            return mapOf(
                "ok" to true,
                "alreadyLoaded" to true,
                "name" to existing.name,
                "version" to existing.version,
                "providers" to providersOf(path).size,
            )
        }
        val source = File(path)
        if (!source.exists()) {
            // Android stores the path as an absolute /data path; desktop keeps
            // its own extension directory, so a stale path can be re-rooted.
            return mapOf("ok" to false, "error" to "File not found: $path")
        }
        val dir = File(workRoot, "loaded/${source.nameWithoutExtension.hashCode()}")
        if (dir.exists()) dir.deleteRecursively()
        dir.mkdirs()
        val dex = File(dir, "classes.dex")
        var manifest = JSONObject()
        try {
            ZipFile(source).use { zip ->
                val dexEntry = zip.getEntry("classes.dex")
                    ?: return mapOf("ok" to false, "error" to "No classes.dex in ${source.name}")
                zip.getInputStream(dexEntry).use { input ->
                    dex.outputStream().use { output -> input.copyTo(output) }
                }
                zip.getEntry("manifest.json")?.let { entry ->
                    zip.getInputStream(entry).use { stream ->
                        manifest = JSONObject(stream.reader(Charsets.UTF_8).readText())
                    }
                }
            }
        } catch (t: Throwable) {
            log("Failed to unpack $path: ${t.message}")
            return mapOf("ok" to false, "error" to "Unpack failed: ${t.message}")
        }
        val pluginClassName = manifest.optString("pluginClassName")
        if (pluginClassName.isBlank()) return mapOf("ok" to false, "error" to "manifest.json has no pluginClassName")

        return try {
            val jar = File(dir, "classes.jar")
            // Keep original DEX names: Kotlin value-class methods such as
            // `kotlin.Result.constructor-impl` contain hyphens. Sanitizing them
            // to underscores breaks the call against the JVM stdlib.
            Dex2jar.from(dex).dontSanitizeNames(true).to(jar.toPath())
            val loader = URLClassLoader(arrayOf(jar.toURI().toURL()), javaClass.classLoader)
            val pluginClass = loader.loadClass(pluginClassName)
            val plugin = pluginClass.getDeclaredConstructor().newInstance() as BasePlugin
            plugin.filename = source.absolutePath
            val requiresResources = manifest.optBoolean("requiresResources", false)
            if (plugin is Plugin && requiresResources) {
                // Extract the package's resource files so AssetManager.open /
                // Resources.getString can serve them (same contract as the
                // Android host attaching the APK's asset path).
                val resDir = File(dir, "resources")
                try {
                    if (resDir.exists()) resDir.deleteRecursively()
                    resDir.mkdirs()
                    ZipFile(source).use { zip ->
                        for (entry in zip.entries()) {
                            val name = entry.name
                            if (entry.isDirectory || name == "classes.dex" || name == "manifest.json" || name == "classes.jar") continue
                            val clean = name.replace('\\', '/').trimStart('/')
                            if (clean.isEmpty() || clean.contains("..")) continue
                            val target = File(resDir, clean)
                            target.parentFile?.mkdirs()
                            zip.getInputStream(entry).use { input ->
                                target.outputStream().use { output -> input.copyTo(output) }
                            }
                        }
                    }
                    context.useResourceDir(resDir)
                    plugin.resources = context.resources
                } catch (t: Throwable) {
                    log("Could not attach resources for ${source.name}: ${t.message}")
                }
            }
            if (plugin is Plugin) {
                plugin.load(context)
            } else {
                plugin.load()
            }
            val name = manifest.optString("name", source.nameWithoutExtension)
            val version = manifest.optInt("version", 0)
            synchronized(plugins) {
                plugins[path] = LoadedExtension(source.absolutePath, name, version, plugin, loader, dir)
            }
            val providers = providersOf(source.absolutePath)
            log("Loaded extension $name v$version: ${providers.size} provider(s) ${providers.map { it.name }}")
            mapOf("ok" to true, "name" to name, "version" to version, "providers" to providers.size)
        } catch (t: Throwable) {
            log("Failed to load $path: ${t.javaClass.name}: ${t.message}")
            mapOf("ok" to false, "error" to (t.message ?: t.javaClass.name))
        }
    }

    @Synchronized
    fun unloadExtension(path: String): Map<String, Any?> {
        val loaded = plugins.remove(path) ?: return mapOf("ok" to false, "error" to "Not loaded: $path")
        try {
            loaded.plugin.beforeUnload()
        } catch (t: Throwable) {
            log("beforeUnload failed for ${loaded.name}: ${t.message}")
        }
        removeRegistrations(loaded.plugin.filename ?: path)
        try {
            loaded.loader.close()
        } catch (_: Throwable) {
        }
        try {
            loaded.dir.deleteRecursively()
        } catch (_: Throwable) {
        }
        log("Unloaded extension ${loaded.name}")
        return mapOf("ok" to true)
    }

    private fun removeRegistrations(filename: String) {
        try {
            APIHolder.apis.withLock {
                APIHolder.apis.filter { it.sourcePlugin == filename }.forEach {
                    APIHolder.removePluginMapping(it)
                }
            }
            APIHolder.allProviders.withLock {
                APIHolder.allProviders.removeAll { it.sourcePlugin == filename }
            }
            extractorApis.withLock {
                extractorApis.removeAll { it.sourcePlugin == filename }
            }
        } catch (t: Throwable) {
            log("Cleanup failed for $filename: ${t.message}")
        }
    }

    private fun allApis(): List<MainAPI> = try {
        APIHolder.apis.withLock { APIHolder.apis.toList() }
    } catch (t: Throwable) {
        log("Could not read providers: ${t.message}")
        emptyList()
    }

    private fun providersOf(pluginPath: String?): List<MainAPI> =
        allApis().filter { pluginPath == null || it.sourcePlugin == pluginPath }

    fun listProviders(): List<Map<String, Any?>> = providersOf(null).map { api ->
        mapOf(
            "name" to api.name,
            "mainUrl" to api.mainUrl,
            "lang" to api.lang,
            "hasMainPage" to api.hasMainPage,
            "hasQuickSearch" to api.hasQuickSearch,
            "supportedTypes" to api.supportedTypes.map { it.name },
            "plugin" to api.sourcePlugin,
            "mainPage" to api.mainPage.map {
                mapOf("name" to it.name, "data" to it.data, "horizontalImages" to it.horizontalImages)
            },
        )
    }

    fun loadedExtensions(): List<Map<String, Any?>> = synchronized(plugins) {
        plugins.values.map {
            mapOf(
                "path" to it.path,
                "name" to it.name,
                "version" to it.version,
                "providers" to providersOf(it.path).map { api -> api.name },
            )
        }
    }

    private fun api(name: String): MainAPI =
        APIHolder.getApiFromNameNull(name) ?: throw IllegalStateException("Provider not loaded: $name")

    suspend fun getHome(apiName: String, page: Int): Map<String, Any?> {
        val api = api(apiName)
        val lists = mutableListOf<Map<String, Any?>>()
        var hasNext = false
        if (!api.hasMainPage) return mapOf("items" to lists, "hasNext" to false)
        withTimeout(60_000) {
            coroutineScope {
                val calls = api.mainPage.map { data ->
                    async {
                        data to runCatching {
                            api.getMainPage(page, MainPageRequest(data.name, data.data, data.horizontalImages))
                        }
                    }
                }
                for (call in calls) {
                    val (data, outcome) = call.await()
                    val response = outcome.getOrNull()
                    if (response == null) {
                        outcome.exceptionOrNull()?.let { log("Home '${data.name}' failed: ${it.message}") }
                        continue
                    }
                    hasNext = hasNext || response.hasNext
                    for (list in response.items) {
                        lists.add(
                            mapOf(
                                "name" to list.name,
                                "isHorizontalImages" to list.isHorizontalImages,
                                "items" to list.list.map { searchToMap(it) },
                            )
                        )
                    }
                }
            }
        }
        return mapOf("items" to lists, "hasNext" to hasNext)
    }

    suspend fun search(apiName: String, query: String, page: Int): Map<String, Any?> {
        val api = api(apiName)
        val response = withTimeout(60_000) { api.search(query, page) }
        return mapOf(
            "items" to (response?.items ?: emptyList<SearchResponse>()).map { searchToMap(it) },
            "hasNext" to (response?.hasNext ?: false),
        )
    }

    suspend fun load(apiName: String, url: String): Map<String, Any?> {
        val api = api(apiName)
        val response = withTimeout(60_000) { api.load(url) }
        return loadToMap(response)
    }

    suspend fun loadLinks(apiName: String, url: String, data: String): Map<String, Any?> {
        val api = api(apiName)
        val links = mutableListOf<Map<String, Any?>>()
        val subtitles = mutableListOf<Map<String, Any?>>()
        val ok = withTimeout(120_000) {
            api.loadLinks(
                data.ifBlank { url },
                false,
                { subtitle: SubtitleFile ->
                    synchronized(subtitles) {
                        subtitles.add(mapOf("lang" to subtitle.lang, "url" to subtitle.url, "headers" to subtitle.headers))
                    }
                },
            ) { link: ExtractorLink ->
                synchronized(links) { links.add(linkToMap(link)) }
            }
        }
        return mapOf("success" to ok, "links" to links, "subtitles" to subtitles)
    }

    private fun searchToMap(item: SearchResponse): Map<String, Any?> = mapOf(
        "name" to item.name,
        "url" to item.url,
        "apiName" to item.apiName,
        "type" to item.type?.name,
        "posterUrl" to (item.posterUrl ?: item.posterHeaders?.get("posterUrl")),
        "posterHeaders" to item.posterHeaders,
        "id" to item.id,
        "quality" to item.quality?.name,
        "score" to item.score?.toString(),
    )

    private fun episodeToMap(episode: Episode): Map<String, Any?> = mapOf(
        "data" to episode.data,
        "name" to episode.name,
        "season" to episode.season,
        "episode" to episode.episode,
        "posterUrl" to episode.posterUrl,
        "description" to episode.description,
        "date" to episode.date,
        "runTime" to episode.runTime,
    )

    private fun loadToMap(response: LoadResponse?): Map<String, Any?> {
        if (response == null) return mapOf("name" to null)
        val episodes = mutableListOf<Map<String, Any?>>()
        when (response) {
            is TvSeriesLoadResponse -> episodes.addAll(response.episodes.map { episodeToMap(it) })
            is AnimeLoadResponse -> response.episodes.values.forEach { list -> episodes.addAll(list.map { episodeToMap(it) }) }
            is MovieLoadResponse -> episodes.add(mapOf("data" to response.dataUrl, "name" to response.name))
            is LiveStreamLoadResponse -> episodes.add(mapOf("data" to response.dataUrl, "name" to response.name))
        }
        val trailer = response.trailers?.firstOrNull()
        return mapOf(
            "name" to response.name,
            "url" to response.url,
            "apiName" to response.apiName,
            "type" to response.type.name,
            "posterUrl" to response.posterUrl,
            "year" to response.year?.toString(),
            "plot" to response.plot,
            "score" to response.score?.toString(),
            "tags" to response.tags,
            "duration" to response.duration?.toString(),
            "backgroundPosterUrl" to response.backgroundPosterUrl,
            "logoUrl" to response.logoUrl,
            "contentRating" to response.contentRating,
            "uniqueUrl" to response.uniqueUrl,
            "trailerId" to trailer?.extractorUrl,
            "actors" to (response.actors ?: emptyList()).map { data ->
                mapOf("name" to data.actor?.name, "image" to data.actor?.image)
            },
            "episodes" to episodes,
        )
    }

    private fun linkToMap(link: ExtractorLink): Map<String, Any?> = mapOf(
        "source" to link.source,
        "name" to link.name,
        "url" to link.url,
        "referer" to link.referer,
        "quality" to link.quality,
        "headers" to link.headers,
        "type" to link.type.name,
        "extractorData" to link.extractorData,
    )
}

private fun handle(host: ExtensionHost, method: String, args: JsonNode): Any? {
    fun str(key: String): String = args.path(key).asText("")
    fun page(): Int = args.path("page").asInt(1)
    return when (method) {
        "loadExtension" -> host.loadExtension(str("path"))
        "unloadExtension" -> host.unloadExtension(str("path"))
        "listProviders" -> host.listProviders()
        "loadedExtensions" -> host.loadedExtensions()
        "getHome" -> runBlocking { host.getHome(str("apiName"), page()) }
        "search" -> runBlocking { host.search(str("apiName"), str("query"), page()) }
        "load" -> runBlocking { host.load(str("apiName"), str("url")) }
        "loadLinks" -> runBlocking { host.loadLinks(str("apiName"), str("url"), str("data")) }
        "ping" -> mapOf("ok" to true, "version" to "1.2.0")
        else -> throw IllegalArgumentException("Unknown method: $method")
    }
}

fun main(args: Array<String>) {
    // Plugins (and some libraries) print to stdout; keep stdout exclusively
    // for protocol frames and send everything else to stderr.
    System.setOut(System.err)
    val workRoot = File(
        args.getOrNull(0)
            ?: System.getProperty("streamix.workdir")
            ?: (System.getProperty("java.io.tmpdir") + File.separator + "streamix-ext-host")
    )
    val host = ExtensionHost(workRoot)
    log("ready (work=$workRoot, java=${System.getProperty("java.version")})")
    synchronized(protoOut) { protoOut.println("""{"ready":true,"version":"1.2.0"}""") }

    val stdin = System.`in`.bufferedReader(Charsets.UTF_8)
    val executor = Executors.newFixedThreadPool(8) { r ->
        Thread(r).apply { isDaemon = true; name = "req-${UUID.randomUUID().toString().take(6)}" }
    }
    while (true) {
        val line = stdin.readLine() ?: break
        if (line.isBlank()) continue
        if (line.length > 2 * 1024 * 1024) {
            log("Dropped oversized request frame (${line.length} chars)")
            continue
        }
        val node = try {
            mapper.readTree(line)
        } catch (t: Throwable) {
            log("Bad request: ${t.message}")
            continue
        }
        val id = node.path("id").asText("")
        val method = node.path("method").asText("")
        if (method == "shutdown") {
            synchronized(protoOut) {
                protoOut.println(mapper.writeValueAsString(mapOf("id" to id, "ok" to true, "result" to mapOf("bye" to true))))
            }
            break
        }
        executor.execute {
            val reply: Map<String, Any?> = try {
                mapOf("id" to id, "ok" to true, "result" to handle(host, method, node.path("params")))
            } catch (t: Throwable) {
                log("$method failed: ${t.javaClass.name}: ${t.message}")
                mapOf("id" to id, "ok" to false, "error" to (t.message ?: t.javaClass.name))
            }
            val frame = try {
                mapper.writeValueAsString(reply)
            } catch (t: Throwable) {
                mapper.writeValueAsString(mapOf("id" to id, "ok" to false, "error" to "Serialization failed: ${t.message}"))
            }
            synchronized(protoOut) { protoOut.println(frame) }
        }
    }
    executor.shutdown()
    try { executor.awaitTermination(2, TimeUnit.SECONDS) } catch (_: Throwable) {}
    log("stdin closed, exiting")
}
