import 'package:excel/excel.dart' as xls;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepyoe/core/theme/app_theme.dart';
import 'package:sitepyoe/data/mock/mock_products.dart';
import 'package:sitepyoe/data/repositories/branch_repository.dart';
import 'package:sitepyoe/domain/models/plant_origin.dart';
import 'package:sitepyoe/ui/features/inventory/view_models/inventory_notifier.dart';
import 'package:sitepyoe/ui/features/pos/widgets/category_filter_bar.dart';
import 'package:sitepyoe/ui/features/purchases/view_models/vendor_notifier.dart';
import 'package:sitepyoe/ui/features/reports/services/report_excel_exporter.dart';
import 'package:sitepyoe/ui/features/reports/view_models/report_product_breakdown.dart';
import 'package:sitepyoe/ui/features/reports/view_models/stock_balance_report_notifier.dart';
import 'package:sitepyoe/ui/features/reports/widgets/stock_balance_tab_view.dart';
import 'package:sitepyoe/ui/features/settings/view_models/category_notifier.dart';
import 'package:sitepyoe/ui/features/settings/view_models/plant_origin_notifier.dart';

class _StubCatalogNotifier extends CatalogNotifier {
  _StubCatalogNotifier(this._items);
  final List<MockProduct> _items;
  @override
  List<MockProduct> build() => _items;
}

class _StubInventoryNotifier extends InventoryNotifier {
  _StubInventoryNotifier(this._state);
  final InventoryState _state;
  @override
  InventoryState build() => _state;
}

class _StubCategoryNotifier extends CategoryNotifier {
  @override
  List<CategoryItem> build() => const [
        CategoryItem(
          id: 'cat-plants',
          name: 'အပင်များ',
          englishName: 'Plants',
          emoji: '🌱',
          standardCategory: ProductCategory.plants,
          subcategories: ['သစ်ခွ'],
        ),
        CategoryItem(
          id: 'cat-kg',
          name: 'Kg Sell',
          englishName: 'Kg Sell',
          emoji: '📦',
          subcategories: ['ဘွန်ဇိုင်း ဝါယာ'],
        ),
      ];
}

class _StubPlantOriginNotifier extends PlantOriginNotifier {
  @override
  List<PlantOrigin> build() => const [
        PlantOrigin(id: 'org-local', name: 'ပြည်တွင်း'),
        PlantOrigin(id: 'org-thai', name: 'ယိုးဒယား Import'),
      ];
}

class _StubVendorNotifier extends VendorNotifier {
  @override
  List<Vendor> build() => const [];
}

class _StubBranchesNotifier extends BranchesNotifier {
  @override
  Map<String, String> build() => const {
        'branch_a': 'NorthDagon',
        'branch_b': 'PyinOoLwin',
      };
}

void main() {
  const sampleCatalog = [
    MockProduct(
      id: 'p-orchid',
      name: 'လိပ်ပြာသစ်ခွ',
      sku: 'PLT-001',
      category: ProductCategory.plants,
      categoryId: 'cat-plants',
      categoryName: 'အပင်များ',
      subcategory: 'သစ်ခွ',
      originType: OriginType.thaiImport,
      originName: 'ယိုးဒယား Import',
      salePrice: 25000,
      costPrice: 15000,
      stock: 0,
      minStock: 5,
    ),
    MockProduct(
      id: 'p-wire',
      name: 'G20 ဘွန်ဇိုင်းဝါယာ',
      sku: 'KG-001',
      category: ProductCategory.others,
      categoryId: 'cat-kg',
      categoryName: 'Kg Sell',
      subcategory: 'ဘွန်ဇိုင်း ဝါယာ',
      originType: OriginType.local,
      originName: 'ပြည်တွင်း',
      unitOfMeasure: 'kg',
      salePrice: 38000,
      costPrice: 25000,
      stock: 0,
      minStock: 2,
    ),
  ];

  const invState = InventoryState(
    stocks: {
      'branch_a:p-orchid': 3,
      'branch_b:p-orchid': 0,
      'branch_a:p-wire': 12,
      'branch_b:p-wire': 0,
    },
    exactStocks: {
      'branch_a:p-orchid': 3.0,
      'branch_b:p-orchid': 0.0,
      'branch_a:p-wire': 11.73,
      'branch_b:p-wire': 0.0,
    },
    approxStocks: {
      'branch_a:p-wire': 6,
    },
  );

  List<Override> buildOverrides() => [
        catalogProvider.overrideWith(() => _StubCatalogNotifier(sampleCatalog)),
        inventoryProvider.overrideWith(() => _StubInventoryNotifier(invState)),
        categoryNotifierProvider.overrideWith(_StubCategoryNotifier.new),
        plantOriginProvider.overrideWith(_StubPlantOriginNotifier.new),
        vendorProvider.overrideWith(_StubVendorNotifier.new),
        branchesProvider.overrideWith(_StubBranchesNotifier.new),
      ];

  group('StockBalanceReportNotifier & Excel Export', () {
    test('computes per-branch & total balances, low/in-stock counts, and filters by branch/status/category', () {
      final container = ProviderContainer(overrides: buildOverrides());
      addTearDown(container.dispose);

      final summary = container.read(stockBalanceReportProvider);
      expect(summary.totalSkus, 2);
      expect(summary.lowStockCount, 1); // p-orchid = 3 <= minStock 5
      expect(summary.inStockCount, 1); // p-wire = 11.73 > 2
      expect(summary.totalPieceUnits, 3.0);
      expect(summary.totalKgWeight, closeTo(11.73, 0.001));

      // Filter by branch_b -> both items are 0 stock -> outOfStockCount == 2
      container.read(stockBalanceFilterProvider.notifier).setBranch('branch_b');
      final branchBSummary = container.read(stockBalanceReportProvider);
      expect(branchBSummary.outOfStockCount, 2);

      // Filter by origin 'ပြည်တွင်း' -> only G20 wire remains
      container
          .read(stockBalanceProductFilterProvider.notifier)
          .selectOriginFilter('ပြည်တွင်း');
      final localOnly = container.read(stockBalanceReportProvider);
      expect(localOnly.totalSkus, 1);
      expect(localOnly.items.single.product.id, 'p-wire');
    });

    test('buildStockBalanceExcelBytes produces valid Stock Balance sheet', () {
      final container = ProviderContainer(overrides: buildOverrides());
      addTearDown(container.dispose);

      final summary = container.read(stockBalanceReportProvider);
      final bytes = ReportExcelExporter.buildStockBalanceExcelBytes(
        summary: summary,
        exportedAt: DateTime(2026, 11, 30, 17, 20),
      );
      expect(bytes, isNotEmpty);

      final decoded = xls.Excel.decodeBytes(bytes);
      expect(decoded.sheets.keys, contains('Stock Balance'));
      expect(decoded.sheets['Stock Balance']!.rows.length, greaterThanOrEqualTo(7));
    });
  });

  group('StockBalanceTabView Widget Tests', () {
    testWidgets('renders per-branch balances, POS filter bar, and Export Excel without overflow',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: buildOverrides(),
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const Scaffold(body: StockBalanceTabView()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CategoryFilterBar), findsOneWidget);
      expect(find.text('Export Excel'), findsOneWidget);
      expect(find.text('လိပ်ပြာသစ်ခွ'), findsOneWidget);
      expect(find.text('G20 ဘွန်ဇိုင်းဝါယာ'), findsOneWidget);
      expect(find.text('11.73 Kg'), findsAtLeastNWidgets(2));
      expect(find.text('စုစုပေါင်း ပစ္စည်း 2 မျိုး'), findsOneWidget);
    });
  });
}
