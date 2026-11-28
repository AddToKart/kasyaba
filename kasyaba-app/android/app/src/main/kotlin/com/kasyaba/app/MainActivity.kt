package com.kasyaba.app

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

/**
 * Saves and opens backup files through Android's own file screens (Storage
 * Access Framework), so the person chooses where a file goes and no storage
 * permission is needed.
 */
class MainActivity : FlutterActivity() {
    private var pendingResult: MethodChannel.Result? = null
    private var pendingContent: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "saveTextFile" -> startSave(call, result)
                    "pickTextFile" -> startPick(result)
                    else -> result.notImplemented()
                }
            }
    }

    private fun startSave(call: MethodCall, result: MethodChannel.Result) {
        val name = call.argument<String>("name")
        val mimeType = call.argument<String>("mimeType")
        val content = call.argument<String>("content")
        if (name == null || mimeType == null || content == null) {
            result.error("bad_arguments", "A name, type and content are required.", null)
            return
        }
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType(mimeType)
            .putExtra(Intent.EXTRA_TITLE, name)
        if (launch(intent, REQUEST_SAVE, result)) pendingContent = content
    }

    private fun startPick(result: MethodChannel.Result) {
        // Downloaded backups are not always labelled as JSON, so accept any file
        // and let the app check what is inside.
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("*/*")
        launch(intent, REQUEST_PICK, result)
    }

    private fun launch(intent: Intent, code: Int, result: MethodChannel.Result): Boolean {
        if (pendingResult != null) {
            result.error("busy", "A file screen is already open.", null)
            return false
        }
        pendingResult = result
        return try {
            startActivityForResult(intent, code)
            true
        } catch (error: ActivityNotFoundException) {
            pendingResult = null
            result.error("no_file_app", "No app on this phone can open files.", null)
            false
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != REQUEST_SAVE && requestCode != REQUEST_PICK) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val result = pendingResult ?: return
        val content = pendingContent
        pendingResult = null
        pendingContent = null

        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null) // The person closed the file screen.
            return
        }
        // File access stays off the UI thread: cloud folders can be slow.
        Thread {
            try {
                val value = if (requestCode == REQUEST_SAVE) {
                    write(uri, content ?: throw IllegalStateException("Nothing to save."))
                    displayName(uri)
                } else {
                    read(uri)
                }
                runOnUiThread { result.success(value) }
            } catch (error: Exception) {
                runOnUiThread { result.error("file_error", error.message, null) }
            }
        }.start()
    }

    private fun write(uri: Uri, content: String) {
        val stream = contentResolver.openOutputStream(uri, "wt")
            ?: throw IllegalStateException("The file could not be opened.")
        stream.use { it.write(content.toByteArray(Charsets.UTF_8)) }
    }

    private fun read(uri: Uri): String {
        val stream = contentResolver.openInputStream(uri)
            ?: throw IllegalStateException("The file could not be opened.")
        val bytes = ByteArrayOutputStream()
        stream.use { input ->
            val buffer = ByteArray(8192)
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                bytes.write(buffer, 0, count)
                if (bytes.size() > MAX_PICK_BYTES) {
                    throw IllegalStateException("That file is too large to be a Kasyaba backup.")
                }
            }
        }
        return bytes.toString("UTF-8")
    }

    private fun displayName(uri: Uri): String {
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { cursor ->
                if (cursor.moveToFirst()) {
                    cursor.getString(0)?.let { return it }
                }
            }
        return uri.lastPathSegment ?: "file"
    }

    companion object {
        private const val CHANNEL = "com.kasyaba.app/files"
        private const val REQUEST_SAVE = 4101
        private const val REQUEST_PICK = 4102
        private const val MAX_PICK_BYTES = 10 * 1024 * 1024
    }
}
