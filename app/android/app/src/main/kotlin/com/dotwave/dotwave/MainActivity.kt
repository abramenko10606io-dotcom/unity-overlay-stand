package com.dotwave.dotwave

import android.Manifest
import android.app.Activity
import android.content.ContentUris
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * Small platform bridge: local audio library (MediaStore), runtime permissions,
 * JSON documents through the system picker and the display refresh rate.
 */
class MainActivity : AudioServiceActivity() {
    private val io = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    private var permissionResult: MethodChannel.Result? = null
    private var documentResult: MethodChannel.Result? = null
    private var documentContent: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dotwave/device")
            .setMethodCallHandler(::onCall)
    }

    private fun onCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "requestAudioPermission" -> request(
                if (Build.VERSION.SDK_INT >= 33) Manifest.permission.READ_MEDIA_AUDIO
                else Manifest.permission.READ_EXTERNAL_STORAGE,
                result,
            )
            "requestNotificationPermission" ->
                if (Build.VERSION.SDK_INT >= 33) {
                    request(Manifest.permission.POST_NOTIFICATIONS, result)
                } else {
                    result.success(true)
                }
            "queryAudio" -> io.execute {
                try {
                    val tracks = queryAudio()
                    main.post { result.success(tracks) }
                } catch (e: Exception) {
                    main.post { result.error("query_failed", e.message, null) }
                }
            }
            "setHighRefreshRate" -> result.success(setRefreshRate(call.arguments as? Boolean ?: true))
            "exportDocument" -> openDocument(
                Intent(Intent.ACTION_CREATE_DOCUMENT)
                    .addCategory(Intent.CATEGORY_OPENABLE)
                    .setType("application/json")
                    .putExtra(Intent.EXTRA_TITLE, call.argument<String>("name")),
                REQUEST_EXPORT, call.argument<String>("content"), result,
            )
            "importDocument" -> openDocument(
                Intent(Intent.ACTION_OPEN_DOCUMENT)
                    .addCategory(Intent.CATEGORY_OPENABLE)
                    .setType("*/*"),
                REQUEST_IMPORT, null, result,
            )
            else -> result.notImplemented()
        }
    }

    private fun request(permission: String, result: MethodChannel.Result) {
        if (checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED) {
            result.success(true)
            return
        }
        if (permissionResult != null) {
            result.success(false)
            return
        }
        permissionResult = result
        requestPermissions(arrayOf(permission), REQUEST_PERMISSION)
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, grants: IntArray) {
        super.onRequestPermissionsResult(code, permissions, grants)
        if (code != REQUEST_PERMISSION) return
        permissionResult?.success(grants.isNotEmpty() && grants[0] == PackageManager.PERMISSION_GRANTED)
        permissionResult = null
    }

    private fun queryAudio(): List<Map<String, Any?>> {
        val base = MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
        val columns = arrayOf(
            MediaStore.Audio.Media._ID,
            MediaStore.Audio.Media.TITLE,
            MediaStore.Audio.Media.ARTIST,
            MediaStore.Audio.Media.ALBUM,
            MediaStore.Audio.Media.DURATION,
        )
        val selection = "${MediaStore.Audio.Media.IS_MUSIC} != 0 OR " +
            "${MediaStore.Audio.Media.MIME_TYPE} IN ('audio/flac', 'audio/x-flac')"
        val out = mutableListOf<Map<String, Any?>>()
        contentResolver.query(base, columns, selection, null, "${MediaStore.Audio.Media.TITLE} ASC")?.use {
            while (it.moveToNext()) {
                val id = it.getLong(0)
                out.add(
                    mapOf(
                        "id" to id.toString(),
                        "title" to it.getString(1),
                        "artist" to it.getString(2),
                        "album" to it.getString(3),
                        "duration_ms" to it.getLong(4),
                        "uri" to ContentUris.withAppendedId(base, id).toString(),
                    )
                )
            }
        }
        return out
    }

    /** Picks the fastest display mode with the current resolution (90/120/144 Hz). */
    private fun setRefreshRate(high: Boolean): Double {
        @Suppress("DEPRECATION")
        val screen = (if (Build.VERSION.SDK_INT >= 30) display else windowManager.defaultDisplay)
            ?: return 60.0
        val current = screen.mode
        val best = screen.supportedModes
            .filter { it.physicalWidth == current.physicalWidth && it.physicalHeight == current.physicalHeight }
            .maxByOrNull { it.refreshRate } ?: current
        val params = window.attributes
        params.preferredDisplayModeId = if (high) best.modeId else 0
        window.attributes = params
        return (if (high) best.refreshRate else current.refreshRate).toDouble()
    }

    private fun openDocument(intent: Intent, code: Int, content: String?, result: MethodChannel.Result) {
        if (documentResult != null) {
            result.error("busy", "Диалог уже открыт", null)
            return
        }
        documentResult = result
        documentContent = content
        try {
            startActivityForResult(intent, code)
        } catch (e: Exception) {
            documentResult = null
            result.error("unavailable", e.message, null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQUEST_EXPORT && requestCode != REQUEST_IMPORT) return
        val result = documentResult ?: return
        val content = documentContent
        documentResult = null
        documentContent = null
        val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
        if (uri == null) {
            result.success(null)
            return
        }
        io.execute {
            try {
                val value: Any = if (requestCode == REQUEST_EXPORT) {
                    contentResolver.openOutputStream(uri, "wt")!!.use {
                        it.write(content.orEmpty().toByteArray())
                    }
                    true
                } else {
                    contentResolver.openInputStream(uri)!!.use { it.readBytes().decodeToString() }
                }
                main.post { result.success(value) }
            } catch (e: Exception) {
                main.post { result.error("io_failed", e.message, null) }
            }
        }
    }

    private companion object {
        const val REQUEST_PERMISSION = 7001
        const val REQUEST_EXPORT = 7002
        const val REQUEST_IMPORT = 7003
    }
}
