package com.sitepyoe.sitepyoe

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.io.OutputStream
import java.util.UUID
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * Native Android Bluetooth Classic (SPP / RFCOMM) manager for ESC/POS thermal printers
 * such as Xprinter XP-80T (80mm USB + Bluetooth).
 *
 * Avoids third-party pub.dev plugins so AGP 8.9 / Kotlin 2.1 builds remain dependency-free.
 */
class BluetoothPrinterManager(
    private val activity: Activity,
) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL_NAME = "com.sitepyoe.sitepyoe/bluetooth_printer"
        private const val REQUEST_CODE_BLUETOOTH = 49102
        private val SPP_UUID: UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")
        private const val CHUNK_SIZE_BYTES = 1024
        private const val CHUNK_DELAY_MS = 15L
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val executor: ExecutorService = Executors.newSingleThreadExecutor()
    private val socketLock = Any()

    private var activeSocket: BluetoothSocket? = null
    private var activeOutputStream: OutputStream? = null
    private var connectedAddress: String? = null
    private var pendingPermissionResult: MethodChannel.Result? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "checkPermission" -> result.success(hasBluetoothPermission())
            "requestPermission" -> handleRequestPermission(result)
            "getPairedDevices" -> handleGetPairedDevices(result)
            "isConnected" -> {
                val targetAddress = call.argument<String>("address")
                result.success(isSocketConnected(targetAddress))
            }
            "connect" -> {
                val address = call.argument<String>("address")?.trim()
                if (address.isNullOrEmpty()) {
                    result.error("INVALID_ARGS", "Printer Bluetooth MAC address is required.", null)
                    return
                }
                handleConnect(address, result)
            }
            "disconnect" -> handleDisconnect(result)
            "printBytes" -> {
                val address = call.argument<String>("address")?.trim()
                val rawBytes = extractBytes(call)
                if (address.isNullOrEmpty()) {
                    result.error("INVALID_ARGS", "Printer Bluetooth MAC address is required.", null)
                    return
                }
                if (rawBytes == null || rawBytes.isEmpty()) {
                    result.error("INVALID_ARGS", "Receipt byte payload is empty.", null)
                    return
                }
                handlePrintBytes(address, rawBytes, result)
            }
            else -> result.notImplemented()
        }
    }

    fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != REQUEST_CODE_BLUETOOTH) return false
        val pending = pendingPermissionResult
        pendingPermissionResult = null
        if (pending != null) {
            val granted = hasBluetoothPermission()
            mainHandler.post { pending.success(granted) }
        }
        return true
    }

    fun dispose() {
        pendingPermissionResult = null
        closeActiveConnection()
        executor.shutdownNow()
    }

    private fun extractBytes(call: MethodCall): ByteArray? {
        val asByteArray = call.argument<ByteArray>("bytes")
        if (asByteArray != null) return asByteArray
        val asList = call.argument<List<*>>("bytes") ?: return null
        val out = ByteArray(asList.size)
        for (i in asList.indices) {
            val v = (asList[i] as? Number)?.toInt() ?: 0
            out[i] = v.toByte()
        }
        return out
    }

    private fun getBluetoothAdapter(): BluetoothAdapter? {
        val manager = activity.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        @Suppress("DEPRECATION")
        return manager?.adapter ?: BluetoothAdapter.getDefaultAdapter()
    }

    private fun hasBluetoothPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            return true
        }
        return ContextCompat.checkSelfPermission(
            activity,
            Manifest.permission.BLUETOOTH_CONNECT,
        ) == PackageManager.PERMISSION_GRANTED
    }

    private fun handleRequestPermission(result: MethodChannel.Result) {
        if (hasBluetoothPermission()) {
            result.success(true)
            return
        }
        // Cancel any lingering permission callback so Dart never stalls
        pendingPermissionResult?.success(false)
        pendingPermissionResult = result

        val permissions = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            arrayOf(
                Manifest.permission.BLUETOOTH_CONNECT,
                Manifest.permission.BLUETOOTH_SCAN,
            )
        } else {
            emptyArray()
        }

        if (permissions.isEmpty()) {
            pendingPermissionResult = null
            result.success(true)
            return
        }

        ActivityCompat.requestPermissions(activity, permissions, REQUEST_CODE_BLUETOOTH)
    }

    @SuppressLint("MissingPermission")
    private fun handleGetPairedDevices(result: MethodChannel.Result) {
        val adapter = getBluetoothAdapter()
        if (adapter == null) {
            result.success(
                mapOf(
                    "bluetoothSupported" to false,
                    "bluetoothEnabled" to false,
                    "permissionGranted" to hasBluetoothPermission(),
                    "devices" to emptyList<Map<String, Any>>(),
                ),
            )
            return
        }

        val permissionGranted = hasBluetoothPermission()
        val enabled = try {
            adapter.isEnabled
        } catch (_: SecurityException) {
            false
        }

        if (!permissionGranted) {
            result.success(
                mapOf(
                    "bluetoothSupported" to true,
                    "bluetoothEnabled" to enabled,
                    "permissionGranted" to false,
                    "devices" to emptyList<Map<String, Any>>(),
                ),
            )
            return
        }

        val devicesList = try {
            val bonded: Set<BluetoothDevice> = adapter.bondedDevices ?: emptySet()
            bonded.map { device ->
                val rawName = try {
                    device.name
                } catch (_: SecurityException) {
                    null
                }
                val displayName = if (rawName.isNullOrBlank()) "Bluetooth Device" else rawName.trim()
                val isLikely = isLikelyThermalPrinter(displayName)
                mapOf(
                    "name" to displayName,
                    "address" to device.address,
                    "bonded" to (device.bondState == BluetoothDevice.BOND_BONDED),
                    "isLikelyPrinter" to isLikely,
                )
            }.sortedWith(
                compareByDescending<Map<String, Any>> { it["isLikelyPrinter"] as Boolean }
                    .thenBy { (it["name"] as String).lowercase() },
            )
        } catch (_: SecurityException) {
            emptyList()
        }

        result.success(
            mapOf(
                "bluetoothSupported" to true,
                "bluetoothEnabled" to enabled,
                "permissionGranted" to true,
                "devices" to devicesList,
            ),
        )
    }

    private fun isLikelyThermalPrinter(name: String): Boolean {
        val lower = name.lowercase()
        val hints = listOf(
            "xp-",
            "xprinter",
            "printer",
            "pos",
            "mpt",
            "rp",
            "mtp",
            "gp-",
            "gprinter",
            "epson",
            "star",
            "bixolon",
            "sunmi",
            "thermal",
            "receipt",
            "80mm",
            "58mm",
            "bt-spp",
            "spp",
        )
        return hints.any { lower.contains(it) }
    }

    private fun isSocketConnected(targetAddress: String?): Boolean {
        synchronized(socketLock) {
            val socket = activeSocket ?: return false
            if (!socket.isConnected) return false
            if (targetAddress.isNullOrBlank()) return true
            return connectedAddress.equals(targetAddress.trim(), ignoreCase = true)
        }
    }

    private fun handleConnect(address: String, result: MethodChannel.Result) {
        executor.execute {
            try {
                val deviceName = ensureConnected(address)
                mainHandler.post {
                    result.success(
                        mapOf(
                            "connected" to true,
                            "address" to address,
                            "name" to deviceName,
                        ),
                    )
                }
            } catch (e: PrinterException) {
                mainHandler.post { result.error(e.code, e.message, null) }
            } catch (e: Exception) {
                mainHandler.post {
                    result.error("CONNECT_FAILED", e.message ?: "Failed to connect to printer.", null)
                }
            }
        }
    }

    private fun handleDisconnect(result: MethodChannel.Result) {
        executor.execute {
            closeActiveConnection()
            mainHandler.post { result.success(true) }
        }
    }

    private fun handlePrintBytes(address: String, bytes: ByteArray, result: MethodChannel.Result) {
        executor.execute {
            try {
                val wasAlreadyConnected = isSocketConnected(address)
                ensureConnected(address)
                try {
                    writeChunkedBytes(bytes)
                } catch (ioe: IOException) {
                    if (wasAlreadyConnected) {
                        // Cached RFCOMM socket may have gone stale if the printer slept/restarted; reconnect once.
                        closeActiveConnection()
                        ensureConnected(address)
                        writeChunkedBytes(bytes)
                    } else {
                        throw ioe
                    }
                }
                mainHandler.post { result.success(true) }
            } catch (e: PrinterException) {
                closeActiveConnection()
                mainHandler.post { result.error(e.code, e.message, null) }
            } catch (e: SecurityException) {
                closeActiveConnection()
                mainHandler.post {
                    result.error("PERMISSION_DENIED", "Bluetooth permission denied.", null)
                }
            } catch (e: Exception) {
                closeActiveConnection()
                mainHandler.post {
                    result.error("WRITE_FAILED", e.message ?: "Failed while writing receipt bytes.", null)
                }
            }
        }
    }

    @SuppressLint("MissingPermission")
    private fun ensureConnected(address: String): String {
        if (!hasBluetoothPermission()) {
            throw PrinterException(
                "PERMISSION_DENIED",
                "Bluetooth permission is required. Please allow Nearby Devices permission.",
            )
        }

        val adapter = getBluetoothAdapter()
            ?: throw PrinterException(
                "BLUETOOTH_UNSUPPORTED",
                "This device does not have Bluetooth hardware.",
            )

        if (!adapter.isEnabled) {
            throw PrinterException(
                "BLUETOOTH_DISABLED",
                "Bluetooth is turned off. Please turn on Bluetooth and try again.",
            )
        }

        synchronized(socketLock) {
            val currentSocket = activeSocket
            if (currentSocket != null &&
                currentSocket.isConnected &&
                connectedAddress.equals(address, ignoreCase = true)
            ) {
                val currentName = try {
                    currentSocket.remoteDevice.name ?: "Bluetooth Printer"
                } catch (_: SecurityException) {
                    "Bluetooth Printer"
                }
                return currentName
            }

            closeActiveConnectionLocked()

            val device = try {
                adapter.getRemoteDevice(address)
            } catch (e: IllegalArgumentException) {
                throw PrinterException(
                    "INVALID_ADDRESS",
                    "Invalid Bluetooth printer address ($address).",
                )
            }

            try {
                if (adapter.isDiscovering) {
                    adapter.cancelDiscovery()
                }
            } catch (_: SecurityException) {
                // Non-fatal; proceed to connect
            }

            val socket = connectWithFallbackStrategies(device)
            activeSocket = socket
            activeOutputStream = socket.outputStream
            connectedAddress = device.address

            return try {
                device.name ?: "Bluetooth Printer"
            } catch (_: SecurityException) {
                "Bluetooth Printer"
            }
        }
    }

    @SuppressLint("MissingPermission")
    private fun connectWithFallbackStrategies(device: BluetoothDevice): BluetoothSocket {
        var lastError: Exception? = null

        // Strategy 1: Standard secure SPP RFCOMM socket
        try {
            val socket = device.createRfcommSocketToServiceRecord(SPP_UUID)
            socket.connect()
            return socket
        } catch (e: Exception) {
            lastError = e
        }

        // Strategy 2: Insecure SPP RFCOMM socket (helps some Chinese OEM thermal chips)
        try {
            val socket = device.createInsecureRfcommSocketToServiceRecord(SPP_UUID)
            socket.connect()
            return socket
        } catch (e: Exception) {
            lastError = e
        }

        // Strategy 3: Reflection RFCOMM channel 1 fallback for legacy Android / OEM firmware
        try {
            val method = device.javaClass.getMethod("createRfcommSocket", Int::class.javaPrimitiveType)
            val socket = method.invoke(device, 1) as BluetoothSocket
            socket.connect()
            return socket
        } catch (e: Exception) {
            lastError = e
        }

        throw PrinterException(
            "CONNECT_FAILED",
            "Could not connect to printer (${device.address}). Make sure it is powered on, within range, and paired. (${lastError?.message ?: "Connection failed"})",
        )
    }

    private fun writeChunkedBytes(bytes: ByteArray) {
        val stream = synchronized(socketLock) {
            activeOutputStream
        } ?: throw PrinterException("NOT_CONNECTED", "Printer output stream is not open.")

        var offset = 0
        while (offset < bytes.size) {
            val length = minOf(CHUNK_SIZE_BYTES, bytes.size - offset)
            stream.write(bytes, offset, length)
            offset += length
            if (offset < bytes.size) {
                try {
                    Thread.sleep(CHUNK_DELAY_MS)
                } catch (_: InterruptedException) {
                    Thread.currentThread().interrupt()
                    throw IOException("Bluetooth write interrupted.")
                }
            }
        }
        stream.flush()
    }

    private fun closeActiveConnection() {
        synchronized(socketLock) {
            closeActiveConnectionLocked()
        }
    }

    private fun closeActiveConnectionLocked() {
        try {
            activeOutputStream?.close()
        } catch (_: IOException) {
        }
        try {
            activeSocket?.close()
        } catch (_: IOException) {
        }
        activeOutputStream = null
        activeSocket = null
        connectedAddress = null
    }

    private class PrinterException(
        val code: String,
        override val message: String,
    ) : Exception(message)
}
