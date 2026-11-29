import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sitepyoe/core/services/bluetooth_printer_channel.dart';
import 'package:sitepyoe/core/services/receipt_printer_service.dart';
import 'package:sitepyoe/domain/models/sale_transaction.dart';
import 'package:sitepyoe/ui/features/hr_payroll/models/payroll.dart';
import 'package:sitepyoe/ui/features/hr_payroll/widgets/payslip_dialog.dart';
import 'package:sitepyoe/ui/features/pos/view_models/transaction_notifier.dart';
import 'package:sitepyoe/ui/features/pos/widgets/receipt_dialog.dart';
import 'package:sitepyoe/ui/features/settings/views/settings_screen.dart';

class _SpyBluetoothChannel extends BluetoothPrinterChannel {
  _SpyBluetoothChannel({
    required this.queryResult,
  }) : super(isAndroidOverride: true);

  BluetoothDeviceQueryResult queryResult;

  bool permissionRequested = false;
  int printCalls = 0;
  String? lastPrintAddress;
  List<int>? lastPrintBytes;

  @override
  Future<bool> checkPermission() async => queryResult.permissionGranted;

  @override
  Future<bool> requestPermission() async {
    permissionRequested = true;
    queryResult = BluetoothDeviceQueryResult(
      bluetoothSupported: queryResult.bluetoothSupported,
      bluetoothEnabled: queryResult.bluetoothEnabled,
      permissionGranted: true,
      devices: queryResult.devices,
    );
    return true;
  }

  @override
  Future<BluetoothDeviceQueryResult> getPairedDevices() async => queryResult;

  @override
  Future<BluetoothOperationResult> printBytes({
    required String address,
    required List<int> bytes,
  }) async {
    printCalls++;
    lastPrintAddress = address;
    lastPrintBytes = bytes;
    return BluetoothOperationResult(
      success: true,
      message: 'Sent ${bytes.length} bytes to $address',
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final sampleTransaction = SaleTransaction(
    receiptNo: 'SP-UI-001',
    branchId: 'branch_a',
    branchName: 'PyinOoLwin Branch',
    cashierName: 'Cashier #1',
    items: const [
      SaleTransactionItem(
        productId: 'prod-1',
        productName: 'ဂျပန်ကြွေအိုး (အကြီး)',
        quantity: 1,
        unitPrice: 15000,
        lineTotal: 15000,
      ),
    ],
    subtotal: 15000,
    totalAmount: 15000,
    paymentMethod: PaymentMethodType.cash,
    tenderedAmount: 20000,
    changeAmount: 5000,
    createdAt: DateTime(2026, 11, 25, 16, 0),
  );

  final samplePayroll = Payroll(
    id: 'PAY-UI-01',
    employeeId: 'e1',
    employeeName: 'မောင်မောင်',
    employeeRole: 'Sale Staff',
    branchId: 'branch_a',
    payrollPeriod: '2026-11',
    basicSalary: 300000,
    netSalary: 300000,
    paymentDate: DateTime(2026, 11, 25),
    createdAt: DateTime(2026, 11, 25),
  );

  void configureTabletViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  testWidgets('SettingsScreen lists XP-80T Bluetooth printer, prints test slip, and switches to LAN',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    configureTabletViewport(tester);

    final spyBt = _SpyBluetoothChannel(
      queryResult: const BluetoothDeviceQueryResult(
        bluetoothSupported: true,
        bluetoothEnabled: true,
        permissionGranted: true,
        devices: [
          BluetoothPrinterDevice(
            name: 'XP-80T',
            address: '00:11:22:33:44:55',
            isLikelyPrinter: true,
          ),
          BluetoothPrinterDevice(
            name: 'Staff Headset',
            address: 'AA:AA:AA:AA:AA:AA',
            isLikelyPrinter: false,
          ),
        ],
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          receiptPrinterServiceProvider.overrideWithValue(
            ReceiptPrinterService(bluetoothChannel: spyBt),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: SettingsScreen(initialTab: SettingsTab.printer),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('XP-80T'), findsOneWidget);
    expect(find.text('00:11:22:33:44:55'), findsOneWidget);
    expect(find.text('Thermal Printer'), findsOneWidget);

    await tester.tap(find.text('Test Print (စမ်းသပ်ထုတ်မည်)'));
    await tester.pump();
    await tester.runAsync(() async {
      final deadline = DateTime.now().add(const Duration(seconds: 3));
      while (spyBt.printCalls == 0 && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pumpAndSettle();

    expect(spyBt.printCalls, 1);
    expect(spyBt.lastPrintAddress, '00:11:22:33:44:55');
    expect(spyBt.lastPrintBytes, isNotEmpty);

    // Switch to Network (LAN) mode and verify IP/Port fields show up
    await tester.tap(find.text('Network (LAN)'));
    await tester.pumpAndSettle();
    expect(find.text('Network IP Address (LAN)'), findsOneWidget);
    expect(find.text('Save LAN Settings'), findsOneWidget);
  });

  testWidgets('SettingsScreen requests Bluetooth permission when not yet granted',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    configureTabletViewport(tester);

    final spyBt = _SpyBluetoothChannel(
      queryResult: const BluetoothDeviceQueryResult(
        bluetoothSupported: true,
        bluetoothEnabled: true,
        permissionGranted: false,
        devices: [
          BluetoothPrinterDevice(
            name: 'XP-80T',
            address: '00:11:22:33:44:55',
            isLikelyPrinter: true,
          ),
        ],
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          receiptPrinterServiceProvider.overrideWithValue(
            ReceiptPrinterService(bluetoothChannel: spyBt),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: SettingsScreen(initialTab: SettingsTab.printer),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Bluetooth ခွင့်ပြုချက်ပေးပြီး စက်ရှာမည်'),
      findsOneWidget,
    );

    await tester.tap(find.text('Bluetooth ခွင့်ပြုချက်ပေးပြီး စက်ရှာမည်'));
    await tester.pumpAndSettle();

    expect(spyBt.permissionRequested, isTrue);
    expect(find.text('XP-80T'), findsOneWidget);
  });

  testWidgets('ReceiptDialog supports Bluetooth printing and switching to LAN IP',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    configureTabletViewport(tester);

    final spyBt = _SpyBluetoothChannel(
      queryResult: const BluetoothDeviceQueryResult(
        bluetoothSupported: true,
        bluetoothEnabled: true,
        permissionGranted: true,
        devices: [
          BluetoothPrinterDevice(
            name: 'XP-80T',
            address: '00:11:22:33:44:55',
            isLikelyPrinter: true,
          ),
        ],
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          receiptPrinterServiceProvider.overrideWithValue(
            ReceiptPrinterService(bluetoothChannel: spyBt),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ReceiptDialog(transaction: sampleTransaction),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('XP-80T'), findsWidgets);

    await tester.tap(find.text('Print Thermal Receipt'));
    await tester.pump();
    await tester.runAsync(() async {
      final deadline = DateTime.now().add(const Duration(seconds: 3));
      while (spyBt.printCalls == 0 && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pumpAndSettle();

    expect(spyBt.printCalls, 1);
    expect(spyBt.lastPrintAddress, '00:11:22:33:44:55');
    expect(find.textContaining('Sent'), findsOneWidget);

    await tester.tap(find.text('LAN IP'));
    await tester.pumpAndSettle();
    expect(find.text('Printer IP Address (Port 9100)'), findsOneWidget);
  });

  testWidgets('PayslipDialog uses shared Bluetooth printer service cleanly',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    configureTabletViewport(tester);

    final spyBt = _SpyBluetoothChannel(
      queryResult: const BluetoothDeviceQueryResult(
        bluetoothSupported: true,
        bluetoothEnabled: true,
        permissionGranted: true,
        devices: [
          BluetoothPrinterDevice(
            name: 'XP-80T',
            address: '00:11:22:33:44:55',
            isLikelyPrinter: true,
          ),
        ],
      ),
    );

    final container = ProviderContainer(
      overrides: [
        receiptPrinterServiceProvider.overrideWithValue(
          ReceiptPrinterService(bluetoothChannel: spyBt),
        ),
      ],
    );
    addTearDown(container.dispose);

    container.read(transactionProvider.notifier).updatePrinterSettings(
          const PrinterSettings(
            connectionType: PrinterConnectionType.bluetooth,
            bluetoothName: 'XP-80T',
            bluetoothAddress: '00:11:22:33:44:55',
          ),
        );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: PayslipDialog(payroll: samplePayroll),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Bluetooth: XP-80T'), findsOneWidget);

    await tester.tap(find.text('စလစ် ပရင့်ထုတ်မည် (Print)'));
    await tester.pump();
    await tester.runAsync(() async {
      final deadline = DateTime.now().add(const Duration(seconds: 3));
      while (spyBt.printCalls == 0 && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pumpAndSettle();

    expect(spyBt.printCalls, 1);
    expect(spyBt.lastPrintAddress, '00:11:22:33:44:55');
    expect(
      find.text('ပရင်တာသို့ လစာစလစ် အောင်မြင်စွာ ပေးပို့ပြီးပါပြီ'),
      findsOneWidget,
    );
  });
}
