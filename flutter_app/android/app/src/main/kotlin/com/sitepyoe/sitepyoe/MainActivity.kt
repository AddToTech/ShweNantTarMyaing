package com.sitepyoe.sitepyoe

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var bluetoothPrinterManager: BluetoothPrinterManager? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val manager = BluetoothPrinterManager(this)
        bluetoothPrinterManager = manager
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            BluetoothPrinterManager.CHANNEL_NAME,
        ).setMethodCallHandler(manager)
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
