import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepyoe/core/theme/app_theme.dart';
import 'package:sitepyoe/data/mock/mock_products.dart';
import 'package:sitepyoe/data/repositories/branch_repository.dart';
import 'package:sitepyoe/ui/features/inventory/view_models/inventory_notifier.dart';
import 'package:sitepyoe/ui/features/inventory/views/inventory_screen.dart';

class _StubBranchesNotifier extends BranchesNotifier {
  @override
  Map<String, String> build() => const {'branch_a': 'NorthDagon'};
}

class _StubDefaultBranchNotifier extends DefaultBranchNotifier {
  @override
  String build() => 'branch_a';
}

void main() {
  testWidgets(
      'InventoryScreen displays clear in-stock, out-of-stock, units and valuation in bottom bar',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    const p1 = MockProduct(
      id: 'p1',
      sku: 'SKU-1',
      name: 'နှင်းဆီပင်',
      category: ProductCategory.plants,
      salePrice: 12000,
      costPrice: 8000,
      stock: 1,
      minStock: 5,
    );
    const p2 = MockProduct(
      id: 'p2',
      sku: 'SKU-2',
      name: 'ပန်းအိုးကြီး',
      category: ProductCategory.pots,
      salePrice: 50000,
      costPrice: 30000,
      stock: 0,
      minStock: 2,
    );
    const p3 = MockProduct(
      id: 'p3',
      sku: 'SKU-3',
      name: 'မြေသြဇာ Kg',
      category: ProductCategory.chemicals,
      salePrice: 4000,
      costPrice: 2500,
      stock: 2,
      minStock: 1,
      unitOfMeasure: 'kg',
    );

    const items = [
      ProductWithStock(product: p1, stock: 1, exactStock: 1.0, branchId: 'branch_a'),
      ProductWithStock(product: p2, stock: 0, exactStock: 0.0, branchId: 'branch_a'),
      ProductWithStock(product: p3, stock: 2, exactStock: 2.5, branchId: 'branch_a'),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          branchesProvider.overrideWith(() => _StubBranchesNotifier()),
          defaultBranchProvider.overrideWith(() => _StubDefaultBranchNotifier()),
          catalogLoadingProvider.overrideWith((ref) => false),
          branchInventoryProvider.overrideWith((ref, branchId) => items),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(body: InventoryScreen()),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('စုစုပေါင်း စာရင်း: 3 မျိုး'), findsOneWidget);
    expect(find.text('လက်ကျန်ရှိ (In Stock)'), findsOneWidget);
    expect(find.text('2 မျိုး'), findsOneWidget);
    expect(find.text('ပစ္စည်းပြတ် (Out)'), findsOneWidget);
    expect(find.text('1 မျိုး'), findsOneWidget);
    expect(find.text('စုစုပေါင်း လက်ကျန်'), findsOneWidget);
    expect(find.text('1 ခု · 2.5 Kg'), findsOneWidget);
    expect(find.text('စုစုပေါင်း တန်ဖိုး (အရင်း)'), findsOneWidget);
    // 1*8000 + 0*30000 + 2.5*2500 = 8000 + 6250 = 14,250
    expect(find.text('14,250 ကျပ်'), findsOneWidget);
  });
}
