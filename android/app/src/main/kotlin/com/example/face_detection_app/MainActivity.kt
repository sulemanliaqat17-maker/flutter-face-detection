package com.example.face_detection_app

import android.content.ContentValues
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val channelName = "face_samples/save"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                // Phone model for the result screens' diagnostics line.
                if (call.method == "deviceModel") {
                    result.success(Build.MODEL)
                    return@setMethodCallHandler
                }
                if (call.method == "samplesDir") {
                    result.success(samplesDir())
                    return@setMethodCallHandler
                }
                if (call.method == "countSamples") {
                    try {
                        result.success(countSamples())
                    } catch (error: Exception) {
                        result.error("count_failed", error.message, null)
                    }
                    return@setMethodCallHandler
                }
                val name = call.argument<String>("name")
                val bytes = call.argument<ByteArray>("bytes")
                if (name == null || bytes == null) {
                    result.error("bad_args", "name and bytes are required", null)
                    return@setMethodCallHandler
                }
                try {
                    when (call.method) {
                        // image/jpeg keeps the crops in the gallery-visible
                        // Downloads tree; text/csv lands the frame log next
                        // to them.
                        "saveJpeg" -> result.success(
                            save(name, bytes, "image/jpeg", false)
                        )
                        "saveText" -> result.success(
                            save(name, bytes, "text/csv", true)
                        )
                        else -> result.notImplemented()
                    }
                } catch (error: Exception) {
                    result.error("save_failed", error.message, null)
                }
            }
    }

    private fun deviceFolder(): String =
        "Download/FaceSamples/" + Build.MODEL.replace(Regex("[^A-Za-z0-9._-]"), "_")

    /** Human-readable location of this phone's sample folder. */
    private fun samplesDir(): String =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            deviceFolder()
        } else {
            File(
                getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS),
                "FaceSamples/" + deviceFolder().substringAfterLast('/')
            ).absolutePath
        }

    /** Counts of already-saved crops per label, keyed by the name prefix. */
    private fun countSamples(): Map<String, Int> {
        val names: List<String> = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val projection = arrayOf(MediaStore.MediaColumns.DISPLAY_NAME)
            contentResolver.query(
                MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                projection,
                "${MediaStore.MediaColumns.RELATIVE_PATH} = ?",
                arrayOf("${deviceFolder()}/"),
                null
            )?.use { cursor ->
                val col = cursor.getColumnIndexOrThrow(
                    MediaStore.MediaColumns.DISPLAY_NAME
                )
                buildList { while (cursor.moveToNext()) add(cursor.getString(col)) }
            } ?: emptyList()
        } else {
            File(
                getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS),
                "FaceSamples/" + deviceFolder().substringAfterLast('/')
            ).listFiles()?.mapNotNull { it.name } ?: emptyList()
        }
        val labels = setOf("real", "far", "screen", "print")
        val counts = HashMap<String, Int>()
        for (n in names) {
            // One tap writes a frame and a crop; counting the crop keeps the
            // number equal to the taps the user made.
            if (!n.endsWith("_crop128.png")) continue
            val label = n.substringBefore('_')
            if (label in labels) counts[label] = (counts[label] ?: 0) + 1
        }
        return counts
    }

    /** Writes into public Downloads/FaceSamples/<device>, no permission needed on Q+. */
    private fun save(
        name: String,
        bytes: ByteArray,
        mime: String,
        overwrite: Boolean
    ): String {
        // One folder per phone so the training split can hold whole devices out.
        val relative = deviceFolder()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            if (overwrite) {
                contentResolver.delete(
                    MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                    "${MediaStore.MediaColumns.DISPLAY_NAME} = ? AND " +
                        "${MediaStore.MediaColumns.RELATIVE_PATH} = ?",
                    arrayOf(name, "$relative/")
                )
            }
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                put(MediaStore.MediaColumns.MIME_TYPE, mime)
                put(MediaStore.MediaColumns.RELATIVE_PATH, relative)
            }
            val uri = contentResolver.insert(
                MediaStore.Downloads.EXTERNAL_CONTENT_URI, values
            ) ?: throw IllegalStateException("MediaStore insert failed")
            contentResolver.openOutputStream(uri)?.use { it.write(bytes) }
                ?: throw IllegalStateException("could not open $uri")
            // Returned to the UI so the user can see where the file landed.
            return "$relative/$name"
        }
        // Pre-Q has no scoped storage, and the app holds no storage permission,
        // so fall back to the app's own external files directory.
        val dir = File(
            getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS),
            "FaceSamples/" + relative.substringAfterLast('/')
        )
        dir.mkdirs()
        val file = File(dir, name)
        file.writeBytes(bytes)
        return file.absolutePath
    }
}
