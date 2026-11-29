import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sitepyoe/core/services/bluetooth_printer_channel.dart';
import 'package:sitepyoe/core/services/receipt_printer_service.dart';
import 'package:sitepyoe/core/services/receipt_raster_builder.dart';
import 'package:sitepyoe/domain/models/sale_transaction.dart';
import 'package:sitepyoe/ui/features/hr_payroll/models/payroll.dart';
import 'package:sitepyoe/ui/features/pos/view_models/transaction_notifier.dart';

class _FakeBluetoothPrinterChannel extends BluetoothPrinterChannel {
  _FakeBluetoothPrinterChannel() : super(isAndroidOverride: true);

  final BluetoothDeviceQueryResult pairedResult =
      const BluetoothDeviceQueryResult(
    bluetoothSupported: true,
    bluetoothEnabled: true,
    permissionGranted: true,
    devices: [
      BluetoothPrinterDevice(
        name: 'XP-80T',
        address: 'AA:BB:CC:DD:EE:01',
        isLikelyPrinter: true,
      ),
    ],
  );
  final BluetoothOperationResult printResult = const BluetoothOperationResult(
    success: true,
    message: 'Printed to XP-80T',
  );

  String? lastAddress;
  List<int>? lastBytes;

  @override
  Future<BluetoothDeviceQueryResult> getPairedDevices() async => pairedResult;

  @override
  Future<BluetoothOperationResult> printBytes({
    required String address,
    required List<int> bytes,
  }) async {
    lastAddress = address;
    lastBytes = bytes;
    return printResult;
  }
}

int _countSubsequence(List<int> haystack, List<int> needle) {
  var count = 0;
  for (var i = 0; i <= haystack.length - needle.length; i++) {
    var match = true;
    for (var j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) {
        match = false;
        break;
      }
    }
    if (match) count++;
  }
  return count;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final sampleTransaction = SaleTransaction(
    receiptNo: 'SP-BT-001',
    branchId: 'branch_a',
    branchName: 'PyinOoLwin Branch',
    cashierName: 'Aung Aung',
    customerName: 'ဦးမောင်မောင်',
    customerPhone: '09777888999',
    items: const [
      SaleTransactionItem(
        productId: 'p1',
        productName: 'ဂျပန်ကြွေအိုး (အကြီး)',
        quantity: 2,
        unitPrice: 12000,
        lineTotal: 24000,
      ),
      SaleTransactionItem(
        productId: 'p2',
        productName: 'စပါးခွံ (Kg)',
        quantity: 3,
        exactQuantity: 2.5,
        approximateQty: 3,
        unitOfMeasure: 'Kg',
        unitPrice: 2000,
        lineTotal: 5000,
      ),
    ],
    subtotal: 29000,
    discountAmount: 1000,
    totalAmount: 28000,
    paymentMethod: PaymentMethodType.cash,
    tenderedAmount: 30000,
    changeAmount: 2000,
    createdAt: DateTime(2026, 11, 25, 14, 30),
  );

  final samplePayroll = Payroll(
    id: 'PAY-001',
    employeeId: 'emp_1',
    employeeName: 'မောင်လှ',
    employeeRole: 'Sale Staff',
    branchId: 'branch_a',
    payrollPeriod: '2026-11',
    basicSalary: 350000,
    bonusAmount: 25000,
    bonusDescription: 'အရောင်းဆုကြေး',
    deductionAmount: 5000,
    deductionDescription: 'နောက်ကျကြေး',
    netSalary: 370000,
    paymentMethod: PayrollPaymentMethod.kpay,
    paymentDate: DateTime(2026, 11, 25),
    paidByName: 'မန်နေဂျာ',
    notes: 'နိုဝင်ဘာလ လစာ',
    createdAt: DateTime(2026, 11, 25),
  );

  group('PrinterSettings JSON & defaults', () {
    test('defaults favor Xprinter XP-80T Bluetooth + 80mm Burmese raster', () {
      const defaults = PrinterSettings();
      expect(defaults.connectionType, PrinterConnectionType.bluetooth);
      expect(defaults.paperSize, ReceiptPaperSize.mm80);
      expect(defaults.useBurmeseRasterPrint, isTrue);
      expect(defaults.rasterWidthPx, ReceiptRasterBuilder.widthMm80);
      expect(defaults.autoCut, isTrue);
      expect(defaults.openCashDrawer, isTrue);
    });

    test('round-trips through toJson and fromJson cleanly', () {
      const original = PrinterSettings(
        connectionType: PrinterConnectionType.network,
        paperSize: ReceiptPaperSize.mm58,
        networkIp: '192.168.10.50',
        networkPort: 9101,
        bluetoothName: 'XP-80T',
        bluetoothAddress: '66:11:22:33:44:55',
        useBurmeseRasterPrint: false,
        autoCut: false,
        openCashDrawer: false,
      );

      final decoded = PrinterSettings.fromJson(original.toJson());
      expect(decoded.connectionType, PrinterConnectionType.network);
      expect(decoded.paperSize, ReceiptPaperSize.mm58);
      expect(decoded.rasterWidthPx, ReceiptRasterBuilder.widthMm58);
      expect(decoded.networkIp, '192.168.10.50');
      expect(decoded.networkPort, 9101);
      expect(decoded.bluetoothName, 'XP-80T');
      expect(decoded.bluetoothAddress, '66:11:22:33:44:55');
      expect(decoded.useBurmeseRasterPrint, isFalse);
      expect(decoded.autoCut, isFalse);
      expect(decoded.openCashDrawer, isFalse);
    });
  });

  group('BluetoothPrinterChannel bridge', () {
    const testChannel = MethodChannel('test/bluetooth_printer');

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(testChannel, null);
    });

    test('non-Android platform safely reports unsupported without throwing',
        () async {
      const channel = BluetoothPrinterChannel(
        channel: testChannel,
        isAndroidOverride: false,
      );

      expect(await channel.checkPermission(), isFalse);
      final devices = await channel.getPairedDevices();
      expect(devices.bluetoothSupported, isFalse);
      expect(devices.devices, isEmpty);

      final op = await channel.printBytes(
        address: 'AA:BB:CC:DD:EE:FF',
        bytes: [0x1B, 0x40],
      );
      expect(op.success, isFalse);
      expect(op.errorCode, 'UNSUPPORTED_PLATFORM');
    });

    test('Android bridge lists XP-80T, sends Uint8List bytes, and handles errors',
        () async {
      MethodCall? lastCall;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(testChannel, (call) async {
        lastCall = call;
        switch (call.method) {
          case 'checkPermission':
            return true;
          case 'getPairedDevices':
            return {
              'bluetoothSupported': true,
              'bluetoothEnabled': true,
              'permissionGranted': true,
              'devices': [
                {
                  'name': 'XP-80T',
                  'address': 'AA:BB:CC:DD:EE:01',
                  'bonded': true,
                  'isLikelyPrinter': true,
                },
                {
                  'name': 'Shop Phone',
                  'address': '11:22:33:44:55:66',
                  'bonded': true,
                  'isLikelyPrinter': false,
                },
              ],
            };
          case 'printBytes':
            return true;
          case 'connect':
            throw PlatformException(
              code: 'BLUETOOTH_DISABLED',
              message: 'Bluetooth is turned off.',
            );
          default:
            return null;
        }
      });

      const channel = BluetoothPrinterChannel(
        channel: testChannel,
        isAndroidOverride: true,
      );

      expect(await channel.checkPermission(), isTrue);

      final query = await channel.getPairedDevices();
      expect(query.bluetoothSupported, isTrue);
      expect(query.bluetoothEnabled, isTrue);
      expect(query.permissionGranted, isTrue);
      expect(query.devices.length, 2);
      expect(query.devices.first.name, 'XP-80T');
      expect(query.devices.first.isLikelyPrinter, isTrue);

      final writeOp = await channel.printBytes(
        address: 'AA:BB:CC:DD:EE:01',
        bytes: [0x1B, 0x40, 0x0A],
      );
      expect(writeOp.success, isTrue);
      expect(lastCall?.method, 'printBytes');
      expect((lastCall?.arguments as Map)['bytes'], isA<Uint8List>());

      final connectFail = await channel.connect('AA:BB:CC:DD:EE:01');
      expect(connectFail.success, isFalse);
      expect(connectFail.errorCode, 'BLUETOOTH_DISABLED');

      final emptyAddr = await channel.printBytes(
        address: '   ',
        bytes: [0x1B, 0x40],
      );
      expect(emptyAddr.success, isFalse);
      expect(emptyAddr.errorCode, 'NO_PRINTER_SELECTED');
    });
  });

  group('ReceiptRasterBuilder ESC/POS raster generation', () {
    test('encodes monochrome RGBA rows into GS v 0 bitmap + cut + drawer', () {
      // 8x4 pixels: row 0 = solid black, rows 1..3 = solid white
      final rgba = Uint8List(8 * 4 * 4);
      for (var y = 0; y < 4; y++) {
        for (var x = 0; x < 8; x++) {
          final idx = (y * 8 + x) * 4;
          final c = y == 0 ? 0 : 255;
          rgba[idx] = c;
          rgba[idx + 1] = c;
          rgba[idx + 2] = c;
          rgba[idx + 3] = 255;
        }
      }

      final bytes = ReceiptRasterBuilder.encodeRgbaToEscPosRaster(
        rgba: rgba,
        width: 8,
        height: 4,
        autoCut: true,
        openCashDrawer: true,
      );

      expect(
        bytes,
        [
          0x1B, 0x40, // ESC @
          0x1D, 0x76, 0x30, 0x00, 0x01, 0x00, 0x04, 0x00, // GS v 0
          0xFF, 0x00, 0x00, 0x00, // 1 black row + 3 white rows
          0x1B, 0x64, 0x04, // ESC d 4
          0x1D, 0x56, 0x42, 0x00, // GS V 66 0
          0x1B, 0x70, 0x00, 0x19, 0xFA, // ESC p drawer pulse
        ],
      );
    });

    test('splits tall receipts into <= maxBandHeight GS v 0 bands', () {
      final rgba = Uint8List(16 * 450 * 4)..fillRange(0, 16 * 450 * 4, 255);
      final bytes = ReceiptRasterBuilder.encodeRgbaToEscPosRaster(
        rgba: rgba,
        width: 16,
        height: 450,
        maxBandHeight: 200,
        autoCut: false,
      );

      // Expect 3 GS v 0 raster chunks: 200 + 200 + 50 rows
      expect(_countSubsequence(bytes, const [0x1D, 0x76, 0x30, 0x00]), 3);
    });

    test('renders Burmese sale receipt, payslip, and test slip bytes (80mm & 58mm)',
        () async {
      const builder = ReceiptRasterBuilder();

      final sale80 = await builder.buildSaleReceiptBytes(
        transaction: sampleTransaction,
        widthPx: ReceiptRasterBuilder.widthMm80,
      );
      expect(sale80.take(2), [0x1B, 0x40]);
      // xL for 576px = 72 bytes (0x48)
      expect(
        _countSubsequence(sale80, const [0x1D, 0x76, 0x30, 0x00, 0x48, 0x00]),
        greaterThan(0),
      );

      final sale58 = await builder.buildSaleReceiptBytes(
        transaction: sampleTransaction,
        widthPx: ReceiptRasterBuilder.widthMm58,
      );
      // xL for 384px = 48 bytes (0x30)
      expect(
        _countSubsequence(sale58, const [0x1D, 0x76, 0x30, 0x00, 0x30, 0x00]),
        greaterThan(0),
      );

      final payslipBytes = await builder.buildPayslipBytes(
        payroll: samplePayroll,
        branchName: 'Mingaladon Branch',
        widthPx: ReceiptRasterBuilder.widthMm80,
      );
      expect(payslipBytes, isNotEmpty);
      expect(payslipBytes.take(2), [0x1B, 0x40]);

      final testSlipBytes = await builder.buildTestPrintBytes(
        connectionSummary: 'XP-80T (AA:BB:CC:DD:EE:01)',
        paperLabel: '80mm (XP-80T)',
      );
      expect(testSlipBytes, isNotEmpty);
      expect(
        _countSubsequence(testSlipBytes, const [0x1D, 0x76, 0x30, 0x00]),
        greaterThan(0),
      );
    });
  });

  group('ReceiptPrinterService routing & TransactionNotifier persistence', () {
    test('routes smart receipt through injected Bluetooth channel', () async {
      final fakeBt = _FakeBluetoothPrinterChannel();
      final service = ReceiptPrinterService(bluetoothChannel: fakeBt);

      const settings = PrinterSettings(
        connectionType: PrinterConnectionType.bluetooth,
        paperSize: ReceiptPaperSize.mm80,
        bluetoothName: 'XP-80T',
        bluetoothAddress: 'AA:BB:CC:DD:EE:01',
        useBurmeseRasterPrint: true,
      );

      final bytes = await service.generateSmartReceiptBytes(
        transaction: sampleTransaction,
        settings: settings,
      );
      final res = await service.printBytes(bytes: bytes, settings: settings);

      expect(res.success, isTrue);
      expect(fakeBt.lastAddress, 'AA:BB:CC:DD:EE:01');
      expect(fakeBt.lastBytes, equals(bytes));
      expect(
        _countSubsequence(bytes, const [0x1D, 0x76, 0x30, 0x00]),
        greaterThan(0),
      );
    });

    test('TransactionNotifier persists and reloads PrinterSettings in SharedPreferences',
        () async {
      SharedPreferences.setMockInitialValues({});
      final fakeBt = _FakeBluetoothPrinterChannel();
      final service = ReceiptPrinterService(bluetoothChannel: fakeBt);

      final c1 = ProviderContainer(
        overrides: [
          receiptPrinterServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(c1.dispose);

      // Allow initial async load attempt to settle cleanly
      await Future<void>.delayed(const Duration(milliseconds: 20));

      const savedSettings = PrinterSettings(
        connectionType: PrinterConnectionType.bluetooth,
        paperSize: ReceiptPaperSize.mm80,
        bluetoothName: 'XP-80T',
        bluetoothAddress: 'AA:BB:CC:DD:EE:01',
        useBurmeseRasterPrint: true,
        autoCut: true,
        openCashDrawer: false,
      );
      c1.read(transactionProvider.notifier).updatePrinterSettings(savedSettings);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final testResult =
          await c1.read(transactionProvider.notifier).printTestSlip();
      expect(testResult.success, isTrue);
      expect(fakeBt.lastAddress, 'AA:BB:CC:DD:EE:01');
      expect(fakeBt.lastBytes, isNotEmpty);

      // Fresh container should automatically load saved XP-80T settings
      final c2 = ProviderContainer();
      addTearDown(c2.dispose);
      c2.read(transactionProvider);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      final loaded = c2.read(transactionProvider).printerSettings;
      expect(loaded.bluetoothName, 'XP-80T');
      expect(loaded.bluetoothAddress, 'AA:BB:CC:DD:EE:01');
      expect(loaded.openCashDrawer, isFalse);
    });
  });
}
