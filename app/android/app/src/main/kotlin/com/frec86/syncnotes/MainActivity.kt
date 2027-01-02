package com.frec86.syncnotes

import android.app.Activity
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.provider.Settings
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.util.UUID
import java.util.concurrent.atomic.AtomicBoolean

/// 接收系统“分享”：文字 → 消息；文件 → 复制到缓存目录后交给 Flutter 上传。
/// 同时提供原生流式文件选择器（syncnotes/picker），彻底规避 file_selector_android
/// 的主线程整文件 OOM、2GB int 溢出与双回调 IllegalStateException 闪退。
class MainActivity : FlutterActivity() {
    companion object {
        private const val REQUEST_PICK_FILES = 9101
        private const val MAX_PICK_FILE_BYTES = 4L * 1024L * 1024L * 1024L
    }

    private var channel: MethodChannel? = null
    private var pending: Map<String, Any?>? = null
    private var shareChannelReady = false
    private var pendingPickReply: ((Any?, String?, String?) -> Unit)? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        cleanupStalePickedCache()
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "syncnotes/share").also {
            it.setMethodCallHandler { call, result ->
                if (call.method == "getInitialShare") {
                    shareChannelReady = true
                    result.success(pending)
                    pending = null
                } else {
                    result.notImplemented()
                }
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "syncnotes/picker").setMethodCallHandler { call, result ->
            if (call.method == "pickFiles") {
                val multiple = call.argument<Boolean>("multiple") ?: true
                val mimeTypes = call.argument<List<String>>("mimeTypes") ?: emptyList()
                val extensions = call.argument<List<String>>("extensions") ?: emptyList()
                startNativeFilePicker(multiple, mimeTypes, extensions, result)
            } else {
                result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "syncnotes/widget").setMethodCallHandler { call, result ->
            if (call.method == "update") {
                val text = call.argument<String>("text") ?: ""
                NotesWidget.publish(this, text)
                result.success(true)
            } else {
                result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "syncnotes/open").setMethodCallHandler { call, result ->
            when (call.method) {
                "open" -> {
                    val path = call.argument<String>("path")
                    val mime = call.argument<String>("mime")
                    if (path.isNullOrEmpty()) {
                        result.success(false)
                    } else {
                        result.success(openWithSystem(path, mime))
                    }
                }
                "installApk" -> {
                    val path = call.argument<String>("path")
                    if (path.isNullOrEmpty()) {
                        result.success("missing_path")
                    } else {
                        result.success(installApkPackage(path))
                    }
                }
                "saveToDownloads" -> {
                    val path = call.argument<String>("path")
                    val name = call.argument<String>("name")
                    val mime = call.argument<String>("mime")
                    if (path.isNullOrEmpty() || name.isNullOrEmpty()) {
                        result.success(null)
                    } else {
                        Thread {
                            val saved = saveFileToDownloads(path, name, mime)
                            runOnUiThread { result.success(saved) }
                        }.start()
                    }
                }
                else -> result.notImplemented()
            }
        }
        dispatchShareIntent(intent)
    }

    private fun openWithSystem(path: String, mime: String?): Boolean {
        return try {
            val file = File(path)
            if (!file.exists()) return false
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
            val type = mime?.takeIf { it.isNotBlank() }
                ?: MimeTypeMap.getSingleton().getMimeTypeFromExtension(file.extension.lowercase())
                ?: "*/*"
            val view = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, type)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(Intent.createChooser(view, "打开"))
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun saveFileToDownloads(sourcePath: String, fileName: String, mime: String?): String? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return null
        val src = File(sourcePath)
        if (!src.exists()) return null
        val resolver = contentResolver
        val safeMime = mime?.takeIf { it.isNotBlank() }
            ?: MimeTypeMap.getSingleton().getMimeTypeFromExtension(src.extension.lowercase())
            ?: "application/octet-stream"
        val relPath = "${Environment.DIRECTORY_DOWNLOADS}/SyncNotes"
        val values = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, fileName)
            put(MediaStore.Downloads.MIME_TYPE, safeMime)
            put(MediaStore.Downloads.RELATIVE_PATH, relPath)
            put(MediaStore.Downloads.IS_PENDING, 1)
        }
        val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values) ?: return null
        return try {
            resolver.openOutputStream(uri)?.use { out ->
                FileInputStream(src).use { input ->
                    input.copyTo(out, bufferSize = 64 * 1024)
                }
            } ?: run {
                resolver.delete(uri, null, null)
                return null
            }
            val done = ContentValues().apply { put(MediaStore.Downloads.IS_PENDING, 0) }
            resolver.update(uri, done, null, null)
            var actualName = fileName
            resolver.query(uri, arrayOf(MediaStore.Downloads.DISPLAY_NAME), null, null, null)?.use { c ->
                if (c.moveToFirst()) {
                    val n = c.getString(0)
                    if (!n.isNullOrBlank()) actualName = n
                }
            }
            "Download/SyncNotes/$actualName"
        } catch (_: Exception) {
            try {
                resolver.delete(uri, null, null)
            } catch (_: Exception) {
            }
            null
        }
    }

    private fun installApkPackage(path: String): String {
        return try {
            val file = File(path)
            if (!file.exists()) return "missing_file"
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
                val permIntent = Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:$packageName")
                ).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                startActivity(permIntent)
                return "permission_needed"
            }
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
            val install = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(install)
            "started"
        } catch (_: Exception) {
            "error"
        }
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        preferHighRefreshRate()
    }

    override fun onResume() {
        super.onResume()
        preferHighRefreshRate()
    }

    /// 选择显示器在当前分辨率下支持的最高刷新率（90/120/144Hz），让 Flutter 按 vsync 跑满，
    /// 而不是被系统锁在 60。只在同分辨率的模式里挑，避免切分辨率造成黑屏闪烁；
    /// 同时设置 preferredRefreshRate，部分厂商系统只认这个字段。
    private fun preferHighRefreshRate() {
        val display = if (Build.VERSION.SDK_INT >= 30) display else @Suppress("DEPRECATION") windowManager.defaultDisplay
        display ?: return
        val current = display.mode
        val best = display.supportedModes
            .filter { it.physicalWidth == current.physicalWidth && it.physicalHeight == current.physicalHeight }
            .maxByOrNull { it.refreshRate } ?: return
        val params = window.attributes
        if (params.preferredDisplayModeId == best.modeId && params.preferredRefreshRate == best.refreshRate) return
        params.preferredDisplayModeId = best.modeId
        params.preferredRefreshRate = best.refreshRate
        window.attributes = params
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        dispatchShareIntent(intent)
    }

    private fun dispatchShareIntent(intent: Intent?) {
        if (intent == null) return
        val action = intent.action
        if (action != Intent.ACTION_SEND && action != Intent.ACTION_SEND_MULTIPLE) return
        val text = intent.getStringExtra(Intent.EXTRA_TEXT)
        val subject = intent.getStringExtra(Intent.EXTRA_SUBJECT)
        val uris = mutableListOf<Uri>()
        if (action == Intent.ACTION_SEND) {
            streamExtra(intent)?.let { uris.add(it) }
        } else {
            streamListExtra(intent)?.let { uris.addAll(it) }
        }
        // 用过的 intent 清掉，避免旋转/重建时重复导入
        intent.action = null
        if (text == null && uris.isEmpty()) return

        fun deliver(share: Map<String, Any?>) {
            runOnUiThread {
                val ch = channel
                if (ch != null && shareChannelReady) {
                    ch.invokeMethod("shared", share)
                } else {
                    pending = share
                }
            }
        }

        if (uris.isEmpty()) {
            deliver(mapOf("text" to text, "subject" to subject, "files" to emptyList<Map<String, Any?>>()))
            return
        }
        Thread {
            val files = uris.mapNotNull { copyShareToCache(it) }
            if (text == null && files.isEmpty()) return@Thread
            deliver(mapOf("text" to text, "subject" to subject, "files" to files))
        }.start()
    }

    @Suppress("DEPRECATION")
    private fun streamExtra(intent: Intent): Uri? =
        if (Build.VERSION.SDK_INT >= 33) intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        else intent.getParcelableExtra(Intent.EXTRA_STREAM)

    @Suppress("DEPRECATION")
    private fun streamListExtra(intent: Intent): List<Uri>? =
        if (Build.VERSION.SDK_INT >= 33) intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
        else intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM)

    private fun copyShareToCache(uri: Uri): Map<String, Any?>? {
        var displayName: String? = null
        var knownSize: Long = -1L
        try {
            contentResolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE),
                null,
                null,
                null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val nameIdx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (nameIdx >= 0 && !cursor.isNull(nameIdx)) {
                        displayName = cursor.getString(nameIdx)
                    }
                    val sizeIdx = cursor.getColumnIndex(OpenableColumns.SIZE)
                    if (sizeIdx >= 0 && !cursor.isNull(sizeIdx)) {
                        knownSize = cursor.getLong(sizeIdx)
                    }
                }
            }
        } catch (_: Throwable) {
        }
        if (knownSize > MAX_PICK_FILE_BYTES) return null
        val mime = try {
            contentResolver.getType(uri)
        } catch (_: Throwable) {
            null
        }
        val safeName = sanitizePickedName(displayName, uri, mime)
        val bucket = File(File(cacheDir, "shared"), UUID.randomUUID().toString()).apply { mkdirs() }
        val target = File(bucket, safeName)
        var written = 0L
        return try {
            val input = contentResolver.openInputStream(uri) ?: return null
            input.use { stream ->
                target.outputStream().use { out ->
                    val buf = ByteArray(64 * 1024)
                    while (true) {
                        val n = stream.read(buf)
                        if (n <= 0) break
                        written += n
                        if (written > MAX_PICK_FILE_BYTES) {
                            throw IllegalStateException("File exceeds 4 GB limit")
                        }
                        out.write(buf, 0, n)
                    }
                    out.flush()
                }
            }
            mapOf("name" to safeName, "path" to target.absolutePath, "size" to written, "mime" to mime)
        } catch (_: Throwable) {
            try {
                target.delete()
                bucket.delete()
            } catch (_: Throwable) {
            }
            null
        }
    }

    private fun startNativeFilePicker(
        multiple: Boolean,
        mimeTypes: List<String>,
        extensions: List<String>,
        result: MethodChannel.Result,
    ) {
        // Cancel any lingering picker callback so Flutter never hangs or double-replies.
        pendingPickReply?.invoke(emptyList<Map<String, Any?>>(), null, null)
        pendingPickReply = null

        val replied = AtomicBoolean(false)
        val safeReply: (Any?, String?, String?) -> Unit = { value, errCode, errMsg ->
            if (replied.compareAndSet(false, true)) {
                runOnUiThread {
                    try {
                        if (errCode != null) {
                            result.error(errCode, errMsg, null)
                        } else {
                            result.success(value)
                        }
                    } catch (_: Throwable) {
                    }
                }
            }
        }

        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                if (multiple) putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
            }
            val resolvedMimes = LinkedHashSet<String>()
            for (m in mimeTypes) {
                val trimmed = m.trim()
                if (trimmed.isNotEmpty()) resolvedMimes.add(trimmed)
            }
            val mimeMap = MimeTypeMap.getSingleton()
            for (ext in extensions) {
                val clean = ext.trim().trimStart('.').lowercase()
                if (clean.isNotEmpty()) {
                    mimeMap.getMimeTypeFromExtension(clean)?.let { resolvedMimes.add(it) }
                }
            }
            when {
                resolvedMimes.isEmpty() -> intent.type = "*/*"
                resolvedMimes.size == 1 -> intent.type = resolvedMimes.first()
                else -> {
                    intent.type = "*/*"
                    intent.putExtra(Intent.EXTRA_MIME_TYPES, resolvedMimes.toTypedArray())
                }
            }
            pendingPickReply = safeReply
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQUEST_PICK_FILES)
        } catch (t: Throwable) {
            pendingPickReply = null
            safeReply(null, "PICK_START_FAILED", t.message ?: "无法打开系统文件选择器")
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == REQUEST_PICK_FILES) {
            val reply = pendingPickReply
            pendingPickReply = null
            if (reply == null) return
            if (resultCode != Activity.RESULT_OK || data == null) {
                reply(emptyList<Map<String, Any?>>(), null, null)
                return
            }
            // Extract URIs mutually exclusively: many OEM Android document pickers
            // populate BOTH data.data and data.clipData for a single selection.
            val uris = LinkedHashSet<Uri>()
            try {
                val clip = data.clipData
                if (clip != null && clip.itemCount > 0) {
                    for (i in 0 until clip.itemCount) {
                        clip.getItemAt(i)?.uri?.let { uris.add(it) }
                    }
                } else {
                    data.data?.let { uris.add(it) }
                }
            } catch (t: Throwable) {
                reply(null, "PICK_URI_ERROR", t.message ?: "读取所选文件失败")
                return
            }
            if (uris.isEmpty()) {
                reply(emptyList<Map<String, Any?>>(), null, null)
                return
            }
            // Stream every selected URI on a background thread using a 64 KB buffer
            // so Main UI never freezes and heap never allocates the whole file.
            Thread {
                val picked = ArrayList<Map<String, Any?>>()
                var firstError: String? = null
                for (uri in uris) {
                    try {
                        val item = copyPickedUriToCache(uri)
                        if (item != null) picked.add(item)
                    } catch (t: Throwable) {
                        if (firstError == null) firstError = t.message ?: t.javaClass.simpleName
                    }
                }
                if (picked.isEmpty() && firstError != null) {
                    reply(null, "PICK_READ_FAILED", firstError)
                } else {
                    reply(picked, null, null)
                }
            }.start()
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun copyPickedUriToCache(uri: Uri): Map<String, Any?>? {
        var displayName: String? = null
        var knownSize: Long = -1L
        try {
            contentResolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE),
                null,
                null,
                null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val nameIdx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (nameIdx >= 0 && !cursor.isNull(nameIdx)) {
                        displayName = cursor.getString(nameIdx)
                    }
                    val sizeIdx = cursor.getColumnIndex(OpenableColumns.SIZE)
                    if (sizeIdx >= 0 && !cursor.isNull(sizeIdx)) {
                        knownSize = cursor.getLong(sizeIdx)
                    }
                }
            }
        } catch (_: Throwable) {
        }
        if (knownSize > MAX_PICK_FILE_BYTES) {
            throw IllegalStateException("文件超过 4 GB 上限")
        }
        val mime = try {
            contentResolver.getType(uri)
        } catch (_: Throwable) {
            null
        }
        val safeName = sanitizePickedName(displayName, uri, mime)
        val bucket = File(File(cacheDir, "picked"), UUID.randomUUID().toString()).apply { mkdirs() }
        val target = File(bucket, safeName)
        var written = 0L
        try {
            val input = contentResolver.openInputStream(uri)
                ?: throw IllegalStateException("无法打开所选文件流")
            input.use { stream ->
                target.outputStream().use { out ->
                    val buf = ByteArray(64 * 1024)
                    while (true) {
                        val n = stream.read(buf)
                        if (n <= 0) break
                        written += n
                        if (written > MAX_PICK_FILE_BYTES) {
                            throw IllegalStateException("文件超过 4 GB 上限")
                        }
                        out.write(buf, 0, n)
                    }
                    out.flush()
                }
            }
        } catch (t: Throwable) {
            try {
                target.delete()
                bucket.delete()
            } catch (_: Throwable) {
            }
            throw t
        }
        return mapOf(
            "path" to target.absolutePath,
            "name" to safeName,
            "size" to written,
            "mime" to mime,
        )
    }

    private fun sanitizePickedName(raw: String?, uri: Uri, mime: String?): String {
        val candidate = (raw?.takeIf { it.isNotBlank() }
            ?: uri.lastPathSegment?.substringAfterLast('/')?.substringAfterLast(':'))
            ?.replace(Regex("[/\\\\:*?\"<>|\\x00-\\x1F]"), "_")
            ?.trim()
            ?.trimStart('.')
        if (!candidate.isNullOrEmpty()) return candidate
        val ext = mime?.let { MimeTypeMap.getSingleton().getExtensionFromMimeType(it) }
        return if (!ext.isNullOrBlank()) "file_${System.currentTimeMillis()}.$ext" else "file_${System.currentTimeMillis()}"
    }

    private fun cleanupStalePickedCache() {
        Thread {
            val cutoff = System.currentTimeMillis() - 24L * 60L * 60L * 1000L
            for (folder in arrayOf("picked", "shared")) {
                try {
                    val root = File(cacheDir, folder)
                    if (!root.exists()) continue
                    root.listFiles()?.forEach { child ->
                        if (child.lastModified() < cutoff) {
                            child.deleteRecursively()
                        }
                    }
                } catch (_: Throwable) {
                }
            }
        }.start()
    }
}
