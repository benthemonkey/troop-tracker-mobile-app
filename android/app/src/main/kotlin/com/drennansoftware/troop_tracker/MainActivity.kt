package com.drennansoftware.troop_tracker

import android.app.DownloadManager
import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.util.Log
import android.webkit.CookieManager
import android.widget.Toast
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.webviewflutter.WebViewFlutterAndroidExternalApi

/**
 * Downloads for the tracker's WebView (lib/services/download_service.dart decides what to do):
 * "attach" sends the WebView's downloads to Dart, "enqueue" hands a tracker URL to the download
 * manager with the WebView's cookies, and "save" writes a file a page made into Downloads.
 */
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "attach" -> result.success(
                        attach(flutterEngine, channel, call.argument<Number>("webViewId")?.toLong()),
                    )
                    "enqueue" -> result.success(
                        enqueue(
                            call.argument<String>("url")!!,
                            call.argument<String>("filename")!!,
                            call.argument<String>("mimeType") ?: "",
                            call.argument<String>("userAgent") ?: "",
                        ),
                    )
                    "save" -> result.success(
                        save(
                            call.argument<ByteArray>("bytes")!!,
                            call.argument<String>("filename")!!,
                            call.argument<String>("mimeType") ?: "application/octet-stream",
                        ),
                    )
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                Log.w(TAG, "${call.method} failed", e)
                result.success(false)
            }
        }
    }

    /** Replaces webview_flutter's download listener, which only turns a download into a navigation. */
    private fun attach(engine: FlutterEngine, channel: MethodChannel, webViewId: Long?): Boolean {
        val webView = webViewId?.let { WebViewFlutterAndroidExternalApi.getWebView(engine, it) }
            ?: return false
        webView.setDownloadListener { url, userAgent, contentDisposition, mimeType, _ ->
            channel.invokeMethod(
                "onDownloadStart",
                mapOf(
                    "url" to url,
                    "userAgent" to userAgent,
                    "contentDisposition" to contentDisposition,
                    "mimeType" to mimeType,
                ),
            )
        }
        return true
    }

    private fun enqueue(url: String, filename: String, mimeType: String, userAgent: String): Boolean {
        val request = DownloadManager.Request(Uri.parse(url))
            .setTitle(filename)
            .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
        // The tracker's downloads need the signed-in session the WebView holds.
        CookieManager.getInstance().getCookie(url)?.let { request.addRequestHeader("Cookie", it) }
        if (userAgent.isNotEmpty()) request.addRequestHeader("User-Agent", userAgent)
        if (mimeType.isNotEmpty()) request.setMimeType(mimeType)
        // Before Android 10 the public Downloads folder needs a storage permission; without it the
        // download manager keeps the file itself, and its notification still opens it.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            request.setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, filename)
        }
        (getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager).enqueue(request)
        Toast.makeText(this, getString(R.string.download_started, filename), Toast.LENGTH_SHORT).show()
        return true
    }

    /** Writes [bytes] into Downloads; false before Android 10, where Dart offers the share sheet. */
    private fun save(bytes: ByteArray, filename: String, mimeType: String): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return false
        val resolver = contentResolver
        val values = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, filename)
            put(MediaStore.Downloads.MIME_TYPE, mimeType)
            put(MediaStore.Downloads.IS_PENDING, 1)
        }
        val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values) ?: return false
        try {
            val stream = resolver.openOutputStream(uri) ?: throw IllegalStateException("no stream")
            stream.use { it.write(bytes) }
        } catch (e: Exception) {
            resolver.delete(uri, null, null)
            throw e
        }
        values.clear()
        values.put(MediaStore.Downloads.IS_PENDING, 0)
        resolver.update(uri, values, null, null)
        Toast.makeText(this, getString(R.string.download_saved, filename), Toast.LENGTH_SHORT).show()
        return true
    }

    companion object {
        private const val CHANNEL = "troop_tracker/downloads"
        private const val TAG = "TroopTrackerDownloads"
    }
}
