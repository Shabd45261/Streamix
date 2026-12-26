package com.streamix.streamix_app

import android.content.Context
import android.content.res.AssetManager
import android.content.res.Resources
import android.os.Handler
import android.os.Looper
import android.util.Log
import com.lagradost.cloudstream3.APIHolder
import com.lagradost.cloudstream3.AnimeLoadResponse
import com.lagradost.cloudstream3.Episode
import com.lagradost.cloudstream3.HomePageResponse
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
import dalvik.system.PathClassLoader
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeout
import org.json.JSONObject
import java.io.File
import java.util.zip.ZipFile

/**
 * Hosts CloudStream extensions (.cs3) inside Streamix on Android.
 *
 * A .cs3 is a ZIP with `manifest.json` + `classes.dex`. The dex is extracted to
 * a private directory, loaded with a [PathClassLoader] whose parent is the app
 * class loader, and the plugin class named in the manifest is instantiated.
 * The plugin registers its providers in CloudStream's global [APIHolder], which
 * is then queried for home/search/detail/links.
 */
class ExtensionHost(private val context: Context) {
    companion object {
        const val TAG = "ExtensionHost"
    }

    private class LoadedExtension(
        val path: String,
        val name: String,
        val version: Int,
        val plugin: BasePlugin,
        val loader: PathClassLoader,
        val dexDir: File,
    )

    private val plugins = LinkedHashMap<String, LoadedExtension>()
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val mainHandler = Handler(Looper.getMainLooper())

    init {
        // Extensions using NewPipeExtractor fail every request without this,
        // exactly like in CloudStream's own app startup.
        try {
            org.schabi.newpipe.extractor.NewPipe.init(NewPipeDownloader.getInstance())
        } catch (t: Throwable) {
            Log.w(TAG, "NewPipe downloader init failed", t)
        }
    }

    fun postResult(result: MethodChannelResult, value: Any?) {
        mainHandler.post { result.success(value) }
    }

    fun postError(result: MethodChannelResult, code: String, message: String, error: Throwable? = null) {
        mainHandler.post { result.error(code, message, error?.stackTraceToString()) }
    }

    /** Flutter's MethodChannel.Result, narrowed so this file stays Flutter-free. */
    interface MethodChannelResult {
        fun success(value: Any?)
        fun error(code: String, message: String?, details: Any?)
    }

    // ---------------------------------------------------------------- loading

    fun loadExtension(path: String): Map<String, Any?> {
        synchronized(plugins) { plugins[path]?.let { existing ->
            return mapOf(
                "ok" to true,
                "alreadyLoaded" to true,
                "name" to existing.name,
                "version" to existing.version,
                "providers" to providersOf(path).size,
            )
        } }

        val source = File(path)
        if (!source.exists()) return mapOf("ok" to false, "error" to "File not found: $path")

        // A previous run may have left a read-only classes.dex here; start
        // from a clean directory so extraction can never hit EACCES.
        val dir = File(context.filesDir, "extensions/${source.nameWithoutExtension.hashCode()}")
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
            Log.e(TAG, "Failed to unpack $path", t)
            return mapOf("ok" to false, "error" to "Unpack failed: ${t.message}")
        }
        dex.setReadOnly()

        val pluginClassName = manifest.optString("pluginClassName")
        if (pluginClassName.isBlank()) return mapOf("ok" to false, "error" to "manifest.json has no pluginClassName")

        return try {
            val loader = PathClassLoader(dex.absolutePath, context.classLoader)
            val pluginClass = loader.loadClass(pluginClassName)
            val plugin = pluginClass.getDeclaredConstructor().newInstance() as BasePlugin
            plugin.filename = source.absolutePath

            if (manifest.optBoolean("requiresResources", false)) {
                try {
                    val assets = AssetManager::class.java.getDeclaredConstructor().newInstance()
                    AssetManager::class.java.getMethod("addAssetPath", String::class.java)
                        .invoke(assets, source.absolutePath)
                    @Suppress("DEPRECATION")
                    (plugin as? Plugin)?.resources = Resources(
                        assets,
                        context.resources.displayMetrics,
                        context.resources.configuration,
                    )
                } catch (t: Throwable) {
                    Log.w(TAG, "Could not attach resources for ${source.name}", t)
                }
            }

            // CloudStream calls the context-aware load for Plugin subclasses and
            // the plain load() for BasePlugin subclasses.
            if (plugin is Plugin) plugin.load(context) else plugin.load()

            val name = manifest.optString("name", source.nameWithoutExtension)
            val version = manifest.optInt("version", 0)
            synchronized(plugins) {
                plugins[path] = LoadedExtension(source.absolutePath, name, version, plugin, loader, dir)
            }
            val providers = providersOf(source.absolutePath)
            Log.i(TAG, "Loaded extension $name v$version: ${providers.size} provider(s) ${providers.map { it.name }}")
            mapOf(
                "ok" to true,
                "name" to name,
                "version" to version,
                "providers" to providers.size,
            )
        } catch (t: Throwable) {
            Log.e(TAG, "Failed to load $path", t)
            mapOf("ok" to false, "error" to (t.message ?: t.javaClass.name))
        }
    }

    fun unloadExtension(path: String): Map<String, Any?> {
        val loaded = synchronized(plugins) { plugins.remove(path) }
            ?: return mapOf("ok" to false, "error" to "Not loaded: $path")
        try {
            loaded.plugin.beforeUnload()
        } catch (t: Throwable) {
            Log.w(TAG, "beforeUnload failed for ${loaded.name}", t)
        }
        removeRegistrations(loaded.plugin.filename ?: path)
        try {
            loaded.dexDir.deleteRecursively()
        } catch (_: Throwable) {
        }
        Log.i(TAG, "Unloaded extension ${loaded.name}")
        return mapOf("ok" to true)
    }

    /** CloudStream PluginManager-style cleanup of everything a plugin registered. */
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
            Log.w(TAG, "Cleanup failed for $filename", t)
        }
    }

    // -------------------------------------------------------------- providers

    private fun allApis(): List<MainAPI> = try {
        APIHolder.apis.withLock { APIHolder.apis.toList() }
    } catch (t: Throwable) {
        Log.w(TAG, "Could not read providers", t)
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
                mapOf(
                    "name" to it.name,
                    "data" to it.data,
                    "horizontalImages" to it.horizontalImages,
                )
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

    // ------------------------------------------------------------- operations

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
                    val response: HomePageResponse? = outcome.getOrNull()
                    if (response == null) {
                        val error = outcome.exceptionOrNull()
                        if (error != null) Log.w(TAG, "Home '${data.name}' failed: ${error.message}")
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
                        subtitles.add(
                            mapOf(
                                "lang" to subtitle.lang,
                                "url" to subtitle.url,
                                "headers" to subtitle.headers,
                            )
                        )
                    }
                },
            ) { link: ExtractorLink ->
                synchronized(links) { links.add(linkToMap(link)) }
            }
        }
        return mapOf("success" to ok, "links" to links, "subtitles" to subtitles)
    }

    // ------------------------------------------------------------ serializing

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
            is AnimeLoadResponse -> response.episodes.values.forEach { list ->
                episodes.addAll(list.map { episodeToMap(it) })
            }
            is MovieLoadResponse -> episodes.add(
                mapOf("data" to response.dataUrl, "name" to response.name)
            )
            is LiveStreamLoadResponse -> episodes.add(
                mapOf("data" to response.dataUrl, "name" to response.name)
            )
        }
        return mapOf(
            "name" to response.name,
            "url" to response.url,
            "apiName" to response.apiName,
            "type" to response.type.name,
            "posterUrl" to response.posterUrl,
            "year" to response.year,
            "plot" to response.plot,
            "score" to response.score?.toString(),
            "tags" to response.tags,
            "duration" to response.duration,
            "backgroundPosterUrl" to response.backgroundPosterUrl,
            "logoUrl" to response.logoUrl,
            "contentRating" to response.contentRating,
            "uniqueUrl" to response.uniqueUrl,
            "trailerId" to response.trailers?.firstOrNull()?.extractorUrl,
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
