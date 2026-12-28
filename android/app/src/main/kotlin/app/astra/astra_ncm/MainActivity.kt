package app.astra.astra_ncm

import android.app.Activity
import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import android.content.Context
import android.Manifest
import android.content.pm.PackageManager
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    override fun provideFlutterEngine(context: Context): FlutterEngine? = FlutterEngineCache.getInstance().get("astra_queue")
    override fun shouldDestroyEngineWithHost(): Boolean = false
    private var folderResult: MethodChannel.Result? = null
    private val worker = Executors.newSingleThreadExecutor()
    @Volatile private var cancelSave = false

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val method = when (intent.action) { ConversionService.RESUME -> "resumeFromNotification"; ConversionService.STOP -> "stopFromNotification"; else -> null }
        if (method != null) { ConversionService.channel?.invokeMethod(method, null); intent.action = null }
    }
    private fun showPaused(remaining: Int) {
        val manager = getSystemService(NotificationManager::class.java)
        fun action(name: String, code: Int) = PendingIntent.getActivity(this, code,
            Intent(this, MainActivity::class.java).setAction(name).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val resume = action(ConversionService.RESUME, 4)
        val stop = action(ConversionService.STOP, 5)
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, ConversionService.CHANNEL) else Notification.Builder(this)
        manager.notify(ConversionService.ID, builder.setSmallIcon(android.R.drawable.stat_sys_upload_done)
            .setContentTitle("AstraNCM · 已暂停，还剩 $remaining 首")
            .setContentText("继续后，暂停时的那一首会重新开始")
            .setContentIntent(resume).setOnlyAlertOnce(true).setAutoCancel(true)
            .addAction(Notification.Action.Builder(null, "继续", resume).build())
            .addAction(Notification.Action.Builder(null, "停止", stop).build()).build())
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        FlutterEngineCache.getInstance().put("astra_queue", flutterEngine)
        val storageChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.astra.ncm/storage")
        ConversionService.channel = storageChannel
        storageChannel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "installUpdate" -> {
                        try {
                            val path = call.argument<String>("path") ?: error("缺少安装包")
                            val file = File(path).canonicalFile
                            require(file.parentFile == File(filesDir, "updates").canonicalFile && file.extension == "apk") { "安装包位置不正确" }
                            val flags = if (Build.VERSION.SDK_INT >= 28) PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES
                            val incoming = packageManager.getPackageArchiveInfo(file.path, flags) ?: error("安装包无法读取")
                            val installed = packageManager.getPackageInfo(packageName, flags)
                            require(incoming.packageName == packageName) { "不是 AstraNCM 更新包" }
                            @Suppress("DEPRECATION")
                            val incomingSignatures = if (Build.VERSION.SDK_INT >= 28) incoming.signingInfo?.apkContentsSigners else incoming.signatures
                            @Suppress("DEPRECATION")
                            val installedSignatures = if (Build.VERSION.SDK_INT >= 28) installed.signingInfo?.apkContentsSigners else installed.signatures
                            require(incomingSignatures != null && installedSignatures != null && incomingSignatures.toSet() == installedSignatures.toSet()) { "更新包签名与当前版本不一致" }
                            if (Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()) {
                                startActivity(Intent(android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
                                result.error("permission", "请允许 AstraNCM 安装更新，然后再次点击安装", null)
                            } else {
                                val uri = androidx.core.content.FileProvider.getUriForFile(this, "$packageName.updates", file)
                                startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(uri, "application/vnd.android.package-archive").addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
                                result.success(null)
                            }
                        } catch (e: Exception) { result.error("install", "安装器无法打开：${e.message}", null) }
                    }
                    "startBackground" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 7042)
                            }
                            val intent = Intent(this, ConversionService::class.java).putExtra("text", "正在准备音乐处理")
                            if (Build.VERSION.SDK_INT >= 26) startForegroundService(intent) else startService(intent)
                            result.success(null)
                        } catch (e: Exception) { result.error("background", "无法启动后台处理：${e.message}", null) }
                    }
                    "updateBackground" -> {
                        startService(Intent(this, ConversionService::class.java)
                            .putExtra("text", call.argument<String>("text"))
                            .putExtra("progress", call.argument<Int>("progress") ?: 0))
                        result.success(null)
                    }
                    "showPaused" -> { showPaused(call.argument<Int>("remaining") ?: 0); result.success(null) }
                    "getLaunchAction" -> {
                        val action = when(intent.action) { ConversionService.RESUME -> "resume"; ConversionService.STOP -> "stop"; else -> null }
                        intent.action = null; result.success(action)
                    }
                    "stopBackground" -> { stopService(Intent(this, ConversionService::class.java)); getSystemService(NotificationManager::class.java).cancel(ConversionService.ID); result.success(null) }
                    "cancelPublish" -> { cancelSave = true; result.success(null) }
                    "sdk" -> result.success(Build.VERSION.SDK_INT)
                    "keepAwake" -> {
                        if (call.argument<Boolean>("enabled") == true) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else { window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON) }
                        result.success(null)
                    }
                    "chooseDirectory" -> {
                        if (folderResult != null) { result.error("busy", "文件夹选择器已打开", null) }
                        else {
                            folderResult = result
                            startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
                            }, 7041)
                        }
                    }
                    "publish" -> {
                        cancelSave = false
                        val source = call.argument<String>("source")
                        val name = call.argument<String>("name")
                        val tree = call.argument<String>("treeUri")
                        val companion = call.argument<String>("companionExtension")
                        if (source == null || name == null) result.error("arguments", "缺少文件信息", null)
                        else worker.execute {
                            try {
                                val info = publish(File(source), name, tree, companion)
                                runOnUiThread { result.success(info) }
                            } catch (e: Exception) {
                                runOnUiThread { result.error("save", "保存失败，请检查空间或重新选择文件夹：${e.message}", null) }
                            }
                        }
                    }
                    "open" -> {
                        try {
                            val uri = Uri.parse(call.argument<String>("uri"))
                            val type = contentResolver.getType(uri) ?: "audio/*"
                            val share = call.argument<Boolean>("share") == true
                            val intent = if (share) Intent(Intent.ACTION_SEND).apply {
                                this.type = type
                                putExtra(Intent.EXTRA_STREAM, uri)
                            } else Intent(Intent.ACTION_VIEW).setDataAndType(uri, type)
                            intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            startActivity(Intent.createChooser(intent, if (share) "分享音乐" else "打开音乐"))
                            result.success(null)
                        } catch (e: Exception) { result.error("open", "没有可用的打开方式：${e.message}", null) }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    @Deprecated("Activity result API is used to interoperate with Flutter plugins")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != 7041) return
        val callback = folderResult ?: return
        folderResult = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) { callback.success(null); return }
        try {
            contentResolver.takePersistableUriPermission(uri,
                (data.flags and (Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)))
            callback.success(mapOf("uri" to uri.toString(), "label" to DocumentsContract.getTreeDocumentId(uri)))
        } catch (e: Exception) { callback.error("permission", "无法保留文件夹访问权限：${e.message}", null) }
    }

    private fun mime(name: String): String = when (name.substringAfterLast('.').lowercase()) {
        "mp3" -> "audio/mpeg"
        "flac" -> "audio/flac"
        "m4a" -> "audio/mp4"
        "wav" -> "audio/wav"
        "lrc" -> "application/octet-stream"
        else -> "application/octet-stream"
    }

    private fun publish(source: File, requested: String, treeString: String?, companion: String?): Map<String, String> {
        require(source.isFile && source.length() > 0) { "输出文件为空" }
        require(!requested.contains('/') && !requested.contains('\\')) { "无效文件名" }
        var created: Uri? = null
        try {
            if (treeString != null) {
                val tree = Uri.parse(treeString)
                val parent = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
                val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
                val existing = mutableSetOf<String>()
                contentResolver.query(children, arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME), null, null, null)?.use { cursor ->
                    while (cursor.moveToNext()) existing.add(cursor.getString(0))
                }
                var name = requested
                var index = 2
                while (existing.contains(name) || companion != null && existing.contains(name.substringBeforeLast('.') + companion)) {
                    name = "${requested.substringBeforeLast('.')} (${index++}).${requested.substringAfterLast('.')}"
                }
                created = DocumentsContract.createDocument(contentResolver, parent, mime(name), name)
                    ?: error("文件夹不允许创建文件")
            } else {
                if (Build.VERSION.SDK_INT < 29) error("请先选择输出文件夹")
                val existing = mutableSetOf<String>()
                contentResolver.query(MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                    arrayOf(MediaStore.MediaColumns.DISPLAY_NAME),
                    "${MediaStore.MediaColumns.RELATIVE_PATH}=?", arrayOf("Download/AstraNCM/"), null)?.use { cursor ->
                    while (cursor.moveToNext()) existing.add(cursor.getString(0))
                }
                val outputDir = File(android.os.Environment.getExternalStoragePublicDirectory(android.os.Environment.DIRECTORY_DOWNLOADS), "AstraNCM")
                fun occupied(name: String) = existing.contains(name) || File(outputDir, name).exists()
                var name = requested
                var index = 2
                while (occupied(name) || companion != null && occupied(name.substringBeforeLast('.') + companion)) {
                    name = "${requested.substringBeforeLast('.')} (${index++}).${requested.substringAfterLast('.')}"
                }
                val values = ContentValues().apply {
                    put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                    put(MediaStore.MediaColumns.MIME_TYPE, mime(requested))
                    put(MediaStore.MediaColumns.RELATIVE_PATH, "Download/AstraNCM/")
                    put(MediaStore.MediaColumns.IS_PENDING, 1)
                }
                created = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                    ?: error("无法创建下载文件")
            }
            val uri = created
            contentResolver.openOutputStream(uri, "w")?.use { output ->
                source.inputStream().use { input ->
                    val buffer = ByteArray(262144)
                    while (true) {
                        check(!cancelSave) { "已取消保存" }
                        val count = input.read(buffer)
                        if (count < 0) break
                        output.write(buffer, 0, count)
                    }
                }
                output.flush()
            } ?: error("无法打开输出流")
            var actualName = requested
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE), null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    actualName = cursor.getString(0)
                    if (!cursor.isNull(1)) check(cursor.getLong(1) == source.length()) { "写入长度不完整" }
                }
            }
            check(!cancelSave) { "已取消保存" }
            if (treeString == null && Build.VERSION.SDK_INT >= 29) {
                contentResolver.update(uri, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null)
            }
            return mapOf("location" to uri.toString(), "name" to actualName)
        } catch (e: Exception) {
            created?.let { uri ->
                try {
                    if (treeString != null) DocumentsContract.deleteDocument(contentResolver, uri)
                    else contentResolver.delete(uri, null, null)
                } catch (_: Exception) { }
            }
            throw e
        }
    }
}
