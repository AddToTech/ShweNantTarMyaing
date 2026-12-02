import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepyoe/core/theme/app_theme.dart';
import 'package:sitepyoe/ui/features/purchases/view_models/purchase_notifier.dart';
import 'package:sitepyoe/ui/features/purchases/view_models/vendor_notifier.dart';
import 'package:sitepyoe/ui/features/purchases/views/vendor_management_screen.dart';

class _StubVendorNotifier extends VendorNotifier {
  @override
  List<Vendor> build() => [
        Vendor(
          id: 'v1',
          name: '2020 Flower Pot',
          address: 'မန္တလေး',
          createdAt: DateTime(2026, 11, 1),
        ),
      ];
}

class _StubPurchaseNotifier extends PurchaseNotifier {
  @override
  PurchaseState build() => const PurchaseState();
}

void main() {
  testWidgets('VendorManagementScreen renders edit, toggle, and delete buttons without overflow',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          vendorProvider.overrideWith(() => _StubVendorNotifier()),
          vendorLoadingProvider.overrideWith((ref) => false),
          purchaseProvider.overrideWith(() => _StubPurchaseNotifier()),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(body: VendorManagementScreen()),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(tester.takeException(), isNull);
    expect(find.text('2020 Flower Pot'), findsOneWidget);
    expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
    expect(find.byIcon(Icons.toggle_on_rounded), findsOneWidget);
    expect(find.byIcon(Icons.delete_outline_rounded), findsOneWidget);
  });
}
