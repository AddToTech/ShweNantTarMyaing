package com.sitepyoe.sitepyoe

import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    companion object {
        private const val FILE_EXPORT_CHANNEL = "com.sitepyoe/file_export"
        private const val XLSX_MIME =
            "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
    }

    private var bluetoothPrinterManager: BluetoothPrinterManager? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val manager = BluetoothPrinterManager(this)
        bluetoothPrinterManager = manager
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            BluetoothPrinterManager.CHANNEL_NAME,
        ).setMethodCallHandler(manager)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            FILE_EXPORT_CHANNEL,
        ).setMethodCallHandler { call, result ->
            if (call.method == "exportAndShareExcel") {
                val fileName = call.argument<String>("fileName") ?: "report.xlsx"
                val bytes = call.argument<ByteArray>("bytes")
                val title = call.argument<String>("title") ?: fileName
                if (bytes == null) {
                    result.error("INVALID_ARGS", "Excel bytes missing", null)
                    return@setMethodCallHandler
                }
                try {
                    val savedPath = saveAndShareExcel(fileName, bytes, title)
                    result.success(savedPath)
                } catch (e: Exception) {
                    result.error("EXPORT_FAILED", e.message ?: "Export error", null)
                }
            } else {
                result.notImplemented()
            }
        }
    }

    private fun saveAndShareExcel(fileName: String, bytes: ByteArray, title: String): String {
        var shareUri: Uri? = null
        var displayPath = fileName

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                put(MediaStore.Downloads.MIME_TYPE, XLSX_MIME)
                put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val resolver = applicationContext.contentResolver
            val insertedUri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
            if (insertedUri != null) {
                resolver.openOutputStream(insertedUri)?.use { out ->
                    out.write(bytes)
                    out.flush()
                }
                values.clear()
                values.put(MediaStore.Downloads.IS_PENDING, 0)
                resolver.update(insertedUri, values, null, null)
                shareUri = insertedUri
                displayPath = "Downloads/$fileName"
            }
        }

        if (shareUri == null) {
            val outDir = File(cacheDir, "exports").apply { mkdirs() }
            val outFile = File(outDir, fileName)
            outFile.writeBytes(bytes)
            shareUri = FileProvider.getUriForFile(
                this,
                "${applicationContext.packageName}.exportprovider",
                outFile,
            )
            displayPath = outFile.absolutePath
        }

        val shareIntent = Intent(Intent.ACTION_SEND).apply {
            type = XLSX_MIME
            putExtra(Intent.EXTRA_STREAM, shareUri)
            putExtra(Intent.EXTRA_SUBJECT, title)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        startActivity(Intent.createChooser(shareIntent, title))
        return displayPath
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        val handled = bluetoothPrinterManager?.onRequestPermissionsResult(
            requestCode,
            permissions,
            grantResults,
        ) ?: false
        if (!handled) {
            super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        }
    }

    override fun onDestroy() {
        bluetoothPrinterManager?.dispose()
        bluetoothPrinterManager = null
        super.onDestroy()
    }
}
