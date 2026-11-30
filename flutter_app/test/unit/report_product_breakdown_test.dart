import 'package:excel/excel.dart' as xls;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepyoe/core/theme/app_theme.dart';
import 'package:sitepyoe/data/mock/mock_products.dart';
import 'package:sitepyoe/data/repositories/branch_repository.dart';
import 'package:sitepyoe/domain/models/plant_origin.dart';
import 'package:sitepyoe/domain/models/sale_transaction.dart';
import 'package:sitepyoe/ui/features/inventory/view_models/inventory_notifier.dart';
import 'package:sitepyoe/ui/features/orders/view_models/order_history_notifier.dart';
import 'package:sitepyoe/ui/features/pos/widgets/category_filter_bar.dart';
import 'package:sitepyoe/ui/features/purchases/view_models/purchase_notifier.dart';
import 'package:sitepyoe/ui/features/purchases/view_models/vendor_notifier.dart';
import 'package:sitepyoe/ui/features/reports/services/report_excel_exporter.dart';
import 'package:sitepyoe/ui/features/reports/view_models/report_product_breakdown.dart';
import 'package:sitepyoe/ui/features/reports/view_models/sales_transactions_report_notifier.dart';
import 'package:sitepyoe/ui/features/reports/widgets/purchases_tab_view.dart';
import 'package:sitepyoe/ui/features/reports/widgets/sales_transactions_tab_view.dart';
import 'package:sitepyoe/ui/features/settings/view_models/category_notifier.dart';
import 'package:sitepyoe/ui/features/settings/view_models/plant_origin_notifier.dart';

class _StubCatalogNotifier extends CatalogNotifier {
  _StubCatalogNotifier(this._items);
  final List<MockProduct> _items;
  @override
  List<MockProduct> build() => _items;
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
          subcategories: ['သစ်ခွ', 'Indoor ပင်'],
        ),
        CategoryItem(
          id: 'cat-pots',
          name: 'ပန်းအိုးများ',
          englishName: 'Pots',
          emoji: '🏺',
          standardCategory: ProductCategory.pots,
          subcategories: ['ကြွေအိုး'],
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
  Map<String, String> build() => const {'branch_a': 'NorthDagon'};
}

class _StubPurchaseNotifier extends PurchaseNotifier {
  _StubPurchaseNotifier(this._list);
  final List<Purchase> _list;
  @override
  PurchaseState build() => PurchaseState(purchases: _list, isLoading: false);
}

void main() {
  final now = DateTime.now();
  const sampleProducts = [
    MockProduct(
      id: 'prod-orchid',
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
      stock: 10,
    ),
    MockProduct(
      id: 'prod-pot',
      name: 'ကြွေအိုးကြီး',
      sku: 'POT-001',
      category: ProductCategory.pots,
      categoryId: 'cat-pots',
      categoryName: 'ပန်းအိုးများ',
      subcategory: 'ကြွေအိုး',
      originType: OriginType.local,
      originName: 'ပြည်တွင်း',
      salePrice: 10000,
      costPrice: 6000,
      stock: 20,
    ),
  ];

  final sampleSales = [
    SaleTransaction(
      receiptNo: 'SP-001',
      branchId: 'branch_a',
      branchName: 'NorthDagon',
      cashierName: 'POL',
      items: const [
        SaleTransactionItem(
          productId: 'prod-orchid',
          productName: 'လိပ်ပြာသစ်ခွ',
          quantity: 2,
          unitPrice: 25000,
          unitCost: 15000,
          lineTotal: 50000,
          category: ProductCategory.plants,
          originType: OriginType.thaiImport,
        ),
        SaleTransactionItem(
          productId: 'prod-pot',
          productName: 'ကြွေအိုးကြီး',
          quantity: 1,
          unitPrice: 10000,
          unitCost: 6000,
          lineTotal: 10000,
          category: ProductCategory.pots,
          originType: OriginType.local,
        ),
      ],
      subtotal: 60000,
      totalAmount: 60000,
      paymentMethod: PaymentMethodType.cash,
      createdAt: now,
    ),
  ];

  final samplePurchases = [
    Purchase(
      id: 'pur-1',
      purchaseNo: 'PO-001',
      branchId: 'branch_a',
      vendorName: 'Ko Aung',
      purchaseDate: now,
      items: const [
        PurchaseItem(
          productId: 'prod-orchid',
          productName: 'လိပ်ပြာသစ်ခွ',
          quantity: 5,
          unitCost: 15000,
        ),
        PurchaseItem(
          productId: 'prod-pot',
          productName: 'ကြွေအိုးကြီး',
          quantity: 4,
          unitCost: 6000,
        ),
      ],
      paidAmount: 99000,
      paymentStatus: PurchasePaymentStatus.paid,
      createdAt: now,
    ),
  ];

  List<Override> buildOverrides() => [
        catalogProvider.overrideWith(() => _StubCatalogNotifier(sampleProducts)),
        categoryNotifierProvider.overrideWith(_StubCategoryNotifier.new),
        plantOriginProvider.overrideWith(_StubPlantOriginNotifier.new),
        vendorProvider.overrideWith(_StubVendorNotifier.new),
        branchesProvider.overrideWith(_StubBranchesNotifier.new),
        allTransactionsProvider.overrideWithValue(sampleSales),
        purchaseProvider.overrideWith(() => _StubPurchaseNotifier(samplePurchases)),
      ];

  group('Sales & Purchases By-Product breakdown providers', () {
    test('salesReportProductsProvider aggregates sold products & filters by Category / Subcategory / Origin', () {
      final container = ProviderContainer(overrides: buildOverrides());
      addTearDown(container.dispose);

      // Unfiltered: both orchid and pot appear, sorted by revenue desc
      final allSold = container.read(salesReportProductsProvider);
      expect(allSold.length, 2);
      expect(allSold.first.productId, 'prod-orchid');
      expect(allSold.first.totalRevenue, 50000);
      expect(allSold.first.totalCost, 30000);
      expect(allSold.first.totalProfit, 20000);

      // Filter by Plants -> သစ်ခွ -> ယိုးဒယား Import
      final filterNotifier = container.read(salesProductFilterProvider.notifier);
      final plantsCat = container.read(categoryNotifierProvider).first;
      filterNotifier.selectCategoryItem(plantsCat);
      filterNotifier.selectSubFilter('သစ်ခွ');
      filterNotifier.selectOriginFilter('ယိုးဒယား Import');

      final filtered = container.read(salesReportProductsProvider);
      expect(filtered.length, 1);
      expect(filtered.single.productName, 'လိပ်ပြာသစ်ခွ');
    });

    test('purchasesReportProductsProvider aggregates purchased products & filters by Origin and Category', () {
      final container = ProviderContainer(overrides: buildOverrides());
      addTearDown(container.dispose);

      final allPurchased = container.read(purchasesReportProductsProvider);
      expect(allPurchased.length, 2);
      expect(allPurchased.first.productId, 'prod-orchid');
      expect(allPurchased.first.totalCost, 75000);
      expect(allPurchased.last.productId, 'prod-pot');
      expect(allPurchased.last.totalCost, 24000);

      // Filter by Local origin across All Categories -> only ကြွေအိုးကြီး remains
      container
          .read(purchasesProductFilterProvider.notifier)
          .selectOriginFilter('ပြည်တွင်း');
      final localOnly = container.read(purchasesReportProductsProvider);
      expect(localOnly.length, 1);
      expect(localOnly.single.productName, 'ကြွေအိုးကြီး');
    });
  });

  group('SalesTransactionsTabView & PurchasesTabView 2-mode toggle widget tests', () {
    testWidgets('SalesTransactionsTabView switches between By Voucher and By Product with CategoryFilterBar',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: buildOverrides(),
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const Scaffold(body: SalesTransactionsTabView()),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('ဘောက်ချာအလိုက် (By Voucher) (1)'), findsOneWidget);
      expect(find.text('ပစ္စည်းအလိုက် (By Product) (2)'), findsOneWidget);
      expect(find.text('Export Excel'), findsOneWidget);
      expect(find.text('အကြွေး (Credit)'), findsNothing);
      expect(find.text('Yesterday (မနေ့က)'), findsNothing);
      expect(find.text('This Week (ဒီအပတ်)'), findsNothing);
      expect(find.text('SP-001'), findsOneWidget);
      expect(find.byType(CategoryFilterBar), findsNothing);

      // Switch to By Product
      await tester.tap(find.text('ပစ္စည်းအလိုက် (By Product) (2)'));
      await tester.pumpAndSettle();

      expect(find.byType(CategoryFilterBar), findsOneWidget);
      expect(find.text('လိပ်ပြာသစ်ခွ'), findsOneWidget);
      expect(find.text('ကြွေအိုးကြီး'), findsOneWidget);
    });

    testWidgets('PurchasesTabView switches between By Voucher and By Product with CategoryFilterBar',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: buildOverrides(),
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const Scaffold(body: PurchasesTabView()),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('ဘောက်ချာအလိုက် (By Voucher) (1)'), findsOneWidget);
      expect(find.text('ပစ္စည်းအလိုက် (By Product) (2)'), findsOneWidget);
      expect(find.text('Export Excel'), findsOneWidget);
      expect(find.text('OUTSTANDING DUE (ပေးရန်ကျန် အကြွေး)'), findsNothing);
      expect(find.text('ကျန်ငွေ (Ks)'), findsNothing);
      expect(find.text('Yesterday (မနေ့က)'), findsNothing);
      expect(find.text('This Week (ဒီအပတ်)'), findsNothing);
      expect(find.text('PO-001'), findsOneWidget);
      expect(find.byType(CategoryFilterBar), findsNothing);

      // Switch to By Product
      await tester.tap(find.text('ပစ္စည်းအလိုက် (By Product) (2)'));
      await tester.pumpAndSettle();

      expect(find.byType(CategoryFilterBar), findsOneWidget);
      expect(find.text('လိပ်ပြာသစ်ခွ'), findsOneWidget);
      expect(find.text('ကြွေအိုးကြီး'), findsOneWidget);
    });
  });

  group('ReportExcelExporter', () {
    test('buildSalesExcelBytes creates valid xlsx with Sales By Voucher and Sales By Product sheets', () {
      final container = ProviderContainer(overrides: buildOverrides());
      addTearDown(container.dispose);

      final reportData = container.read(salesTransactionsReportProvider);
      final productRows = container.read(salesReportProductsProvider);

      final bytes = ReportExcelExporter.buildSalesExcelBytes(
        reportData: reportData,
        productRows: productRows,
        byProductFirst: true,
        exportedAt: DateTime(2026, 11, 30, 16, 45),
      );
      expect(bytes, isNotEmpty);

      final decoded = xls.Excel.decodeBytes(bytes);
      expect(decoded.sheets.keys.toList(), containsAll(['Sales By Product', 'Sales By Voucher']));
      expect(decoded.sheets.keys.first, 'Sales By Product');
      expect(decoded.sheets['Sales By Voucher']!.rows.length, greaterThanOrEqualTo(6));
      expect(decoded.sheets['Sales By Product']!.rows.length, greaterThanOrEqualTo(7));
    });

    test('buildPurchasesExcelBytes creates valid xlsx with Purchases By Voucher and Purchases By Product sheets', () {
      final container = ProviderContainer(overrides: buildOverrides());
      addTearDown(container.dispose);

      final productRows = container.read(purchasesReportProductsProvider);
      final bytes = ReportExcelExporter.buildPurchasesExcelBytes(
        purchases: samplePurchases,
        productRows: productRows,
        byProductFirst: false,
        exportedAt: DateTime(2026, 11, 30, 16, 45),
      );
      expect(bytes, isNotEmpty);

      final decoded = xls.Excel.decodeBytes(bytes);
      expect(decoded.sheets.keys.toList(), containsAll(['Purchases By Voucher', 'Purchases By Product']));
      expect(decoded.sheets.keys.first, 'Purchases By Voucher');
      expect(decoded.sheets['Purchases By Voucher']!.rows.length, greaterThanOrEqualTo(6));
      expect(decoded.sheets['Purchases By Product']!.rows.length, greaterThanOrEqualTo(7));
    });
  });
}
