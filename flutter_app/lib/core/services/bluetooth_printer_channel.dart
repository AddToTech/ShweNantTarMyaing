import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Represents a paired Android Bluetooth device returned by the native bridge.
class BluetoothPrinterDevice {
  const BluetoothPrinterDevice({
    required this.name,
    required this.address,
    this.bonded = true,
    this.isLikelyPrinter = false,
  });

  final String name;
  final String address;
  final bool bonded;
  final bool isLikelyPrinter;

  factory BluetoothPrinterDevice.fromMap(Map<Object?, Object?> map) {
    final rawName = map['name']?.toString().trim();
    return BluetoothPrinterDevice(
      name: (rawName == null || rawName.isEmpty) ? 'Bluetooth Printer' : rawName,
      address: map['address']?.toString().trim() ?? '',
      bonded: map['bonded'] == true,
      isLikelyPrinter: map['isLikelyPrinter'] == true,
    );
  }

  Map<String, dynamic> toMap() => {
        'name': name,
        'address': address,
        'bonded': bonded,
        'isLikelyPrinter': isLikelyPrinter,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BluetoothPrinterDevice &&
          runtimeType == other.runtimeType &&
          address == other.address;

  @override
  int get hashCode => address.hashCode;
}

/// Snapshot of Bluetooth adapter status and paired devices.
class BluetoothDeviceQueryResult {
  const BluetoothDeviceQueryResult({
    required this.bluetoothSupported,
    required this.bluetoothEnabled,
    required this.permissionGranted,
    required this.devices,
    this.errorMessage,
  });

  final bool bluetoothSupported;
  final bool bluetoothEnabled;
  final bool permissionGranted;
  final List<BluetoothPrinterDevice> devices;
  final String? errorMessage;
}

/// Result of a native Bluetooth connect or write operation.
class BluetoothOperationResult {
  const BluetoothOperationResult({
    required this.success,
    required this.message,
    this.errorCode,
  });

  final bool success;
  final String message;
  final String? errorCode;
}

/// Pure Android MethodChannel wrapper for Classic Bluetooth SPP thermal printers
/// such as Xprinter XP-80T (zero third-party pub.dev plugin dependencies).
class BluetoothPrinterChannel {
  const BluetoothPrinterChannel({
    MethodChannel? channel,
    bool? isAndroidOverride,
  })  : _channel = channel ?? _defaultChannel,
        _isAndroidOverride = isAndroidOverride;

  static const String channelName = 'com.sitepyoe.sitepyoe/bluetooth_printer';
  static const MethodChannel _defaultChannel = MethodChannel(channelName);

  final MethodChannel _channel;
  final bool? _isAndroidOverride;

  bool get isSupportedPlatform =>
      _isAndroidOverride ?? (!kIsWeb && Platform.isAndroid);

  Future<bool> checkPermission() async {
    if (!isSupportedPlatform) return false;
    try {
      return await _channel.invokeMethod<bool>('checkPermission') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> requestPermission() async {
    if (!isSupportedPlatform) return false;
    try {
      return await _channel.invokeMethod<bool>('requestPermission') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<BluetoothDeviceQueryResult> getPairedDevices() async {
    if (!isSupportedPlatform) {
      return const BluetoothDeviceQueryResult(
        bluetoothSupported: false,
        bluetoothEnabled: false,
        permissionGranted: false,
        devices: [],
        errorMessage: 'Bluetooth thermal printing is supported on Android devices.',
      );
    }

    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'getPairedDevices',
      );
      if (raw == null) {
        return const BluetoothDeviceQueryResult(
          bluetoothSupported: true,
          bluetoothEnabled: false,
          permissionGranted: false,
          devices: [],
          errorMessage: 'Empty response from Bluetooth service.',
        );
      }

      final rawDevices = raw['devices'] as List<Object?>? ?? const [];
      final devices = rawDevices
          .whereType<Map<Object?, Object?>>()
          .map(BluetoothPrinterDevice.fromMap)
          .where((d) => d.address.isNotEmpty)
          .toList();

      return BluetoothDeviceQueryResult(
        bluetoothSupported: raw['bluetoothSupported'] == true,
        bluetoothEnabled: raw['bluetoothEnabled'] == true,
        permissionGranted: raw['permissionGranted'] == true,
        devices: devices,
      );
    } on MissingPluginException {
      return const BluetoothDeviceQueryResult(
        bluetoothSupported: false,
        bluetoothEnabled: false,
        permissionGranted: false,
        devices: [],
        errorMessage: 'Bluetooth printer bridge is unavailable in this environment.',
      );
    } on PlatformException catch (e) {
      return BluetoothDeviceQueryResult(
        bluetoothSupported: true,
        bluetoothEnabled: false,
        permissionGranted: e.code != 'PERMISSION_DENIED',
        devices: const [],
        errorMessage: e.message ?? 'Could not query paired Bluetooth devices.',
      );
    }
  }

  Future<bool> isConnected({String? address}) async {
    if (!isSupportedPlatform) return false;
    try {
      return await _channel.invokeMethod<bool>('isConnected', {
            if (address != null && address.trim().isNotEmpty)
              'address': address.trim(),
          }) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<BluetoothOperationResult> connect(String address) async {
    final trimmed = address.trim();
    if (trimmed.isEmpty) {
      return const BluetoothOperationResult(
        success: false,
        errorCode: 'NO_PRINTER_SELECTED',
        message: 'Bluetooth printer address is empty.',
      );
    }
    if (!isSupportedPlatform) {
      return const BluetoothOperationResult(
        success: false,
        errorCode: 'UNSUPPORTED_PLATFORM',
        message: 'Bluetooth printing is only available on Android devices.',
      );
    }

    try {
      final result = await _channel.invokeMethod<Map<Object?, Object?>>(
        'connect',
        {'address': trimmed},
      );
      final name = result?['name']?.toString().trim();
      return BluetoothOperationResult(
        success: true,
        message: (name != null && name.isNotEmpty)
            ? 'Connected to $name ($trimmed)'
            : 'Connected to Bluetooth printer ($trimmed)',
      );
    } on MissingPluginException {
      return const BluetoothOperationResult(
        success: false,
        errorCode: 'PLUGIN_UNAVAILABLE',
        message: 'Bluetooth printer bridge is unavailable.',
      );
    } on PlatformException catch (e) {
      return BluetoothOperationResult(
        success: false,
        errorCode: e.code,
        message: e.message ?? 'Failed to connect to Bluetooth printer.',
      );
    } catch (e) {
      return BluetoothOperationResult(
        success: false,
        errorCode: 'CONNECT_FAILED',
        message: 'Failed to connect to Bluetooth printer: $e',
      );
    }
  }

  Future<bool> disconnect() async {
    if (!isSupportedPlatform) return true;
    try {
      return await _channel.invokeMethod<bool>('disconnect') ?? true;
    } on MissingPluginException {
      return true;
    } on PlatformException {
      return false;
    }
  }

  Future<BluetoothOperationResult> printBytes({
    required String address,
    required List<int> bytes,
  }) async {
    final trimmed = address.trim();
    if (trimmed.isEmpty) {
      return const BluetoothOperationResult(
        success: false,
        errorCode: 'NO_PRINTER_SELECTED',
        message: 'Please select a paired Bluetooth printer first.',
      );
    }
    if (bytes.isEmpty) {
      return const BluetoothOperationResult(
        success: false,
        errorCode: 'INVALID_ARGS',
        message: 'Receipt print payload is empty.',
      );
    }
    if (!isSupportedPlatform) {
      return const BluetoothOperationResult(
        success: false,
        errorCode: 'UNSUPPORTED_PLATFORM',
        message: 'Bluetooth printing is only available on Android devices.',
      );
    }

    try {
      final payload =
          bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
      await _channel.invokeMethod<bool>('printBytes', {
        'address': trimmed,
        'bytes': payload,
      });
      return BluetoothOperationResult(
        success: true,
        message: 'Receipt sent to Bluetooth printer ($trimmed).',
      );
    } on MissingPluginException {
      return const BluetoothOperationResult(
        success: false,
        errorCode: 'PLUGIN_UNAVAILABLE',
        message: 'Bluetooth printer bridge is unavailable.',
      );
    } on PlatformException catch (e) {
      return BluetoothOperationResult(
        success: false,
        errorCode: e.code,
        message: e.message ?? 'Failed while sending bytes to Bluetooth printer.',
      );
    } catch (e) {
      return BluetoothOperationResult(
        success: false,
        errorCode: 'WRITE_FAILED',
        message: 'Bluetooth print failed: $e',
      );
    }
  }
}
