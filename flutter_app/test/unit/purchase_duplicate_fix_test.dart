import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepyoe/core/network/api_client.dart';
import 'package:sitepyoe/core/services/auth_service.dart';
import 'package:sitepyoe/core/theme/app_theme.dart';
import 'package:sitepyoe/data/mock/mock_products.dart';
import 'package:sitepyoe/data/models/app_user.dart';
import 'package:sitepyoe/data/repositories/branch_repository.dart';
import 'package:sitepyoe/data/repositories/purchase_repository.dart';
import 'package:sitepyoe/data/repositories/user_repository.dart';
import 'package:sitepyoe/domain/models/product.dart' show Branch;
import 'package:sitepyoe/ui/features/auth/view_models/auth_notifier.dart';
import 'package:sitepyoe/ui/features/inventory/view_models/inventory_notifier.dart';
import 'package:sitepyoe/ui/features/pos/view_models/pos_filter_notifier.dart';
import 'package:sitepyoe/ui/features/pos/widgets/category_filter_bar.dart';
import 'package:sitepyoe/ui/features/purchases/view_models/purchase_notifier.dart';
import 'package:sitepyoe/ui/features/purchases/view_models/vendor_notifier.dart';
import 'package:sitepyoe/ui/features/purchases/views/purchase_screen.dart';
import 'package:sitepyoe/ui/features/reports/view_models/purchases_report_notifier.dart';
import 'package:sitepyoe/ui/features/settings/view_models/category_notifier.dart';
import 'package:sitepyoe/ui/features/settings/view_models/plant_origin_notifier.dart';
import 'package:sitepyoe/domain/models/plant_origin.dart';

class _SpyPurchaseRepository extends PurchaseRepository {
  _SpyPurchaseRepository({
    this.initialList = const [],
    this.delayCreate = Duration.zero,
  }) : super(apiClient: ApiClient(authService: AuthService()));

  final List<Purchase> initialList;
  final Duration delayCreate;

  int createCalls = 0;
  int deleteCalls = 0;
  String? lastClientRequestId;
  double? lastPaidAmount;
  final List<Purchase> _serverRows = [];

  @override
  Future<List<Purchase>> getPurchases({
    String? branchId,
    String? vendorId,
    String? paymentStatus,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    return [...initialList, ..._serverRows];
  }

  @override
  Future<Purchase> createPurchase({
    required String branchId,
    String? vendorId,
    DateTime? purchaseDate,
    required List<PurchaseItem> items,
    double discount = 0.0,
    double paidAmount = 0.0,
    String? notes,
    bool autoApplyToInventory = false,
    String? clientRequestId,
  }) async {
    createCalls++;
    lastClientRequestId = clientRequestId;
    lastPaidAmount = paidAmount;

    if (delayCreate > Duration.zero) {
      await Future<void>.delayed(delayCreate);
    }

    // Simulate backend idempotency on clientRequestId
    final existing = _serverRows.where((p) => p.notes == 'req:$clientRequestId').firstOrNull;
    if (clientRequestId != null && existing != null) {
      return existing;
    }

    final total = items.fold(0.0, (s, i) => s + i.totalCost) - discount;
    final status = paidAmount >= total && total > 0
        ? PurchasePaymentStatus.paid
        : (paidAmount > 0
            ? PurchasePaymentStatus.partial
            : PurchasePaymentStatus.unpaid);

    final created = Purchase(
      id: 'srv-${_serverRows.length + 1}',
      purchaseNo: 'PO-20261129-000${_serverRows.length + 1}',
      branchId: branchId,
      vendorId: vendorId,
      vendorName: 'ကိုသက်ဦး',
      purchaseDate: purchaseDate ?? DateTime(2026, 11, 29),
      items: items,
      discount: discount,
      paidAmount: paidAmount,
      paymentStatus: status,
      notes: clientRequestId != null ? 'req:$clientRequestId' : notes,
      createdAt: DateTime(2026, 11, 29),
    );
    _serverRows.add(created);
    return created;
  }

  @override
  Future<void> deletePurchase(String id) async {
    deleteCalls++;
    _serverRows.removeWhere((p) => p.id == id);
  }
}

class _StubCatalogNotifier extends CatalogNotifier {
  _StubCatalogNotifier(this._items);
  final List<MockProduct> _items;

  @override
  List<MockProduct> build() => _items;

  @override
  Future<void> loadProducts() async {}
}

class _StubCategoryNotifier extends CategoryNotifier {
  @override
  List<CategoryItem> build() => const [
        CategoryItem(
          id: 'cat-1',
          name: 'ပန်းအိုးများ',
          englishName: 'Pots',
          emoji: '🪴',
          standardCategory: ProductCategory.pots,
          subcategories: ['ကြွေအိုး', 'စဥ့်အိုး'],
        ),
      ];
}

class _StubPlantOriginNotifier extends PlantOriginNotifier {
  @override
  List<PlantOrigin> build() => const [
        PlantOrigin(id: 'orig-th', name: 'ယိုးဒယား Import', code: 'TH', sortOrder: 1),
        PlantOrigin(id: 'orig-cn', name: 'တရုတ် Import', code: 'CN', sortOrder: 2),
      ];
}

class _StubVendorNotifier extends VendorNotifier {
  @override
  List<Vendor> build() => [
        Vendor(
          id: 'v-1',
          name: 'ကိုသက်ဦး',
          createdAt: DateTime(2026, 11, 1),
        ),
      ];
}

class _StubBranchListNotifier extends BranchListNotifier {
  @override
  List<Branch> build() => const [];
}

class _StubBranchesNotifier extends BranchesNotifier {
  @override
  Map<String, String> build() => const {'pyinoolwin': 'PyinOoLwin'};
}

class _StubDefaultBranchNotifier extends DefaultBranchNotifier {
  @override
  String build() => 'pyinoolwin';
}

class _StubAuthNotifier extends AuthNotifier {
  _StubAuthNotifier(Ref ref)
      : super(
          ref: ref,
          authService: AuthService(),
          userRepository: UserRepository(
            apiClient: ApiClient(authService: AuthService()),
          ),
        ) {
    state = AuthState(
      isAuthenticated: true,
      currentUser: AppUser(
        id: 'u-owner',
        name: 'Owner',
        email: 'owner@sitepyoe.com',
        password: '',
        role: UserRole.owner,
        createdAt: DateTime(2026, 11, 1),
      ),
    );
  }
}

class _StubInventoryNotifier extends InventoryNotifier {
  @override
  InventoryState build() => const InventoryState();

  @override
  Future<void> loadAllBranchStocks() async {}
}

void main() {
  group('PurchaseRepository PostgreSQL NUMERIC string parsing', () {
    test('parses string discount and paid_amount cleanly so Paid shows 0 Balance',
        () {
      final parsed = PurchaseRepository.purchaseFromMap({
        'id': 'p-uuid-1',
        'purchase_no': 'PO-20261129-0002',
        'branch_id': 'pyinoolwin',
        'branch_name': 'PyinOoLwin',
        'vendor_id': 'v-1',
        'vendor_name': 'ကိုသက်ဦး',
        'purchase_date': '2026-11-29',
        'discount': '1000.00',
        'paid_amount': '509000.00',
        'payment_status': 'paid',
        'items': [
          {
            'product_id': 'prod-1',
            'product_name_snapshot': 'Pot A',
            'quantity': '10.00',
            'unit_cost': '51000.00',
            'unit_of_measure': 'piece',
          },
        ],
        'created_at': '2026-11-29T10:00:00.000Z',
      });

      expect(parsed.subtotal, 510000);
      expect(parsed.discount, 1000);
      expect(parsed.totalAmount, 509000);
      expect(parsed.paidAmount, 509000);
      expect(parsed.balanceDue, 0);
      expect(parsed.paymentStatus, PurchasePaymentStatus.paid);
    });
  });

  group('PurchaseNotifier double-submit guard, deduplication & report totals', () {
    test('blocks concurrent duplicate submitPurchase calls and deduplicates by id',
        () async {
      final spyRepo = _SpyPurchaseRepository(
        delayCreate: const Duration(milliseconds: 60),
      );

      final container = ProviderContainer(
        overrides: [
          purchaseRepositoryProvider.overrideWithValue(spyRepo),
          catalogProvider.overrideWith(() => _StubCatalogNotifier(const [])),
          categoryNotifierProvider.overrideWith(() => _StubCategoryNotifier()),
          vendorProvider.overrideWith(() => _StubVendorNotifier()),
          inventoryProvider.overrideWith(() => _StubInventoryNotifier()),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(purchaseProvider.notifier);
      const item = PurchaseItem(
        productId: 'prod-1',
        productName: 'Pot A',
        quantity: 10,
        unitCost: 50900,
      );

      // Simulate rapid double-tap calling submitPurchase twice concurrently
      final results = await Future.wait([
        notifier.submitPurchase(
          branchId: 'pyinoolwin',
          vendorId: 'v-1',
          vendorName: 'ကိုသက်ဦး',
          purchaseDate: DateTime(2026, 11, 29),
          items: const [item],
          discount: 0,
          paidAmount: 509000,
          paymentStatus: PurchasePaymentStatus.paid,
          clientRequestId: 'req-abc-123',
        ),
        notifier.submitPurchase(
          branchId: 'pyinoolwin',
          vendorId: 'v-1',
          vendorName: 'ကိုသက်ဦး',
          purchaseDate: DateTime(2026, 11, 29),
          items: const [item],
          discount: 0,
          paidAmount: 509000,
          paymentStatus: PurchasePaymentStatus.paid,
          clientRequestId: 'req-abc-123',
        ),
      ]);

      expect(results, [true, false]);
      expect(spyRepo.createCalls, 1);

      final report = container.read(purchasesReportDataProvider);
      expect(report.totalInvoices, 1);
      expect(report.totalPurchases, 509000);
      expect(report.totalPaid, 509000);
      expect(report.totalOutstanding, 0);
    });

    test('deletePurchase removes accidental duplicate from state and report',
        () async {
      final dup = Purchase(
        id: 'dup-1',
        purchaseNo: 'PO-20261129-0001',
        branchId: 'pyinoolwin',
        vendorId: 'v-1',
        vendorName: 'ကိုသက်ဦး',
        purchaseDate: DateTime(2026, 11, 29),
        items: const [
          PurchaseItem(
            productId: 'prod-1',
            productName: 'Pot A',
            quantity: 10,
            unitCost: 50900,
          ),
        ],
        paidAmount: 0,
        paymentStatus: PurchasePaymentStatus.unpaid,
        createdAt: DateTime(2026, 11, 29),
      );
      final valid = Purchase(
        id: 'ok-2',
        purchaseNo: 'PO-20261129-0002',
        branchId: 'pyinoolwin',
        vendorId: 'v-1',
        vendorName: 'ကိုသက်ဦး',
        purchaseDate: DateTime(2026, 11, 29),
        items: const [
          PurchaseItem(
            productId: 'prod-1',
            productName: 'Pot A',
            quantity: 10,
            unitCost: 50900,
          ),
        ],
        paidAmount: 509000,
        paymentStatus: PurchasePaymentStatus.paid,
        createdAt: DateTime(2026, 11, 29),
      );

      final spyRepo = _SpyPurchaseRepository(initialList: [valid, dup]);
      final container = ProviderContainer(
        overrides: [
          purchaseRepositoryProvider.overrideWithValue(spyRepo),
          catalogProvider.overrideWith(() => _StubCatalogNotifier(const [])),
          categoryNotifierProvider.overrideWith(() => _StubCategoryNotifier()),
          vendorProvider.overrideWith(() => _StubVendorNotifier()),
          inventoryProvider.overrideWith(() => _StubInventoryNotifier()),
        ],
      );
      addTearDown(container.dispose);

      await container.read(purchaseProvider.notifier).loadPurchases();
      expect(container.read(purchasesReportDataProvider).totalInvoices, 2);

      final deleted =
          await container.read(purchaseProvider.notifier).deletePurchase('dup-1');
      expect(deleted, isTrue);
      expect(spyRepo.deleteCalls, 1);

      final report = container.read(purchasesReportDataProvider);
      expect(report.totalInvoices, 1);
      expect(report.totalPurchases, 509000);
      expect(report.totalPaid, 509000);
      expect(report.totalOutstanding, 0);
    });
  });

  testWidgets('PurchaseScreen blocks rapid double-tap submission and sends single clientRequestId',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final spyRepo = _SpyPurchaseRepository(
      delayCreate: const Duration(milliseconds: 120),
    );
    const prod = MockProduct(
      id: 'prod-pot',
      name: 'စဉ့်အိုးကြီး',
      category: ProductCategory.pots,
      categoryId: 'cat-1',
      categoryName: 'ပန်းအိုးများ',
      salePrice: 60000,
      costPrice: 50900,
      stock: 5,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          purchaseRepositoryProvider.overrideWithValue(spyRepo),
          catalogProvider.overrideWith(() => _StubCatalogNotifier(const [prod])),
          categoryNotifierProvider.overrideWith(() => _StubCategoryNotifier()),
          plantOriginProvider.overrideWith(() => _StubPlantOriginNotifier()),
          vendorProvider.overrideWith(() => _StubVendorNotifier()),
          branchListNotifierProvider.overrideWith(() => _StubBranchListNotifier()),
          branchesProvider.overrideWith(() => _StubBranchesNotifier()),
          inventoryProvider.overrideWith(() => _StubInventoryNotifier()),
          authProvider.overrideWith((ref) => _StubAuthNotifier(ref)),
          defaultBranchProvider.overrideWith(() => _StubDefaultBranchNotifier()),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(body: PurchaseScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Add product (paid in full automatically without Credit/Partial choices)
    await tester.tap(find.text('စဉ့်အိုးကြီး'));
    await tester.pumpAndSettle();

    expect(find.text('အကြွေး'), findsNothing);
    expect(find.text('တစ်စိတ်'), findsNothing);
    expect(find.text('ငွေကြေ (Paid)'), findsOneWidget);

    // Double-tap submit rapidly while API call is in flight
    final submitBtn = find.text('ဝယ်ယူမှု မှတ်တမ်းတင်မည်');
    await tester.tap(submitBtn);
    await tester.pump();
    // Button should now show spinner & 'သိမ်းဆည်းနေသည်...'
    expect(find.text('သိမ်းဆည်းနေသည်...'), findsOneWidget);
    await tester.tap(find.text('သိမ်းဆည်းနေသည်...'), warnIfMissed: false);
    await tester.pumpAndSettle();

    expect(spyRepo.createCalls, 1);
    expect(spyRepo.lastPaidAmount, 50900);
    expect(spyRepo.lastClientRequestId, isNotNull);
  });

  testWidgets('PurchaseDetailDialog allows Owner with delete permission to void duplicate PO',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final dup = Purchase(
      id: 'dup-1',
      purchaseNo: 'PO-20261129-0001',
      branchId: 'pyinoolwin',
      vendorId: 'v-1',
      vendorName: 'ကိုသက်ဦး',
      purchaseDate: DateTime(2026, 11, 29),
      items: const [
        PurchaseItem(
          productId: 'prod-1',
          productName: 'Pot A',
          quantity: 10,
          unitCost: 50900,
        ),
      ],
      paidAmount: 0,
      paymentStatus: PurchasePaymentStatus.unpaid,
      createdAt: DateTime(2026, 11, 29),
    );
    final spyRepo = _SpyPurchaseRepository(initialList: [dup]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          purchaseRepositoryProvider.overrideWithValue(spyRepo),
          catalogProvider.overrideWith(() => _StubCatalogNotifier(const [])),
          categoryNotifierProvider.overrideWith(() => _StubCategoryNotifier()),
          vendorProvider.overrideWith(() => _StubVendorNotifier()),
          branchListNotifierProvider.overrideWith(() => _StubBranchListNotifier()),
          branchesProvider.overrideWith(() => _StubBranchesNotifier()),
          inventoryProvider.overrideWith(() => _StubInventoryNotifier()),
          authProvider.overrideWith((ref) => _StubAuthNotifier(ref)),
          defaultBranchProvider.overrideWith(() => _StubDefaultBranchNotifier()),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: PurchaseDetailDialog(purchaseId: dup.id, initialPurchase: dup),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byTooltip('အဝယ်စာရင်း ဖျက်မည် (Delete)'), findsOneWidget);
    await tester.tap(find.byTooltip('အဝယ်စာရင်း ဖျက်မည် (Delete)'));
    await tester.pumpAndSettle();

    expect(find.text('အဝယ်ဘောင်ချာ ဖျက်မည်လား?'), findsOneWidget);
    await tester.tap(find.text('ဖျက်မည် (Delete)'));
    await tester.pumpAndSettle();

    expect(spyRepo.deleteCalls, 1);
  });

  testWidgets('PurchaseScreen filters products by Category -> Subcategory like POS screen',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    const potCeramic = MockProduct(
      id: 'prod-ceramic',
      name: 'ကြွေအိုးဖြူ',
      category: ProductCategory.pots,
      categoryId: 'cat-1',
      categoryName: 'ပန်းအိုးများ',
      subcategory: 'ကြွေအိုး',
      originType: OriginType.thaiImport,
      originName: 'ယိုးဒယား Import',
      salePrice: 25000,
      costPrice: 18000,
      stock: 5,
    );
    const potGlazed = MockProduct(
      id: 'prod-glazed',
      name: 'စဥ့်အိုးကြီး',
      category: ProductCategory.pots,
      categoryId: 'cat-1',
      categoryName: 'ပန်းအိုးများ',
      subcategory: 'စဥ့်အိုး',
      originType: OriginType.chinaImport,
      originName: 'တရုတ် Import',
      salePrice: 60000,
      costPrice: 50900,
      stock: 5,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          purchaseRepositoryProvider
              .overrideWithValue(_SpyPurchaseRepository()),
          catalogProvider.overrideWith(
              () => _StubCatalogNotifier(const [potCeramic, potGlazed])),
          categoryNotifierProvider.overrideWith(() => _StubCategoryNotifier()),
          plantOriginProvider.overrideWith(() => _StubPlantOriginNotifier()),
          vendorProvider.overrideWith(() => _StubVendorNotifier()),
          branchListNotifierProvider.overrideWith(() => _StubBranchListNotifier()),
          branchesProvider.overrideWith(() => _StubBranchesNotifier()),
          inventoryProvider.overrideWith(() => _StubInventoryNotifier()),
          authProvider.overrideWith((ref) => _StubAuthNotifier(ref)),
          defaultBranchProvider.overrideWith(() => _StubDefaultBranchNotifier()),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(body: PurchaseScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Both pots initially visible
    expect(find.text('ကြွေအိုးဖြူ'), findsOneWidget);
    expect(find.text('စဥ့်အိုးကြီး'), findsOneWidget);

    // Tap Category 'ပန်းအိုးများ (Pots)' -> reveals Subcategories
    await tester.tap(find.text('ပန်းအိုးများ (Pots)'));
    await tester.pumpAndSettle();

    expect(find.textContaining('ကြွေအိုး'), findsWidgets);
    expect(find.textContaining('စဥ့်အိုး'), findsWidgets);

    // Select subcategory '🏺 ကြွေအိုး'
    await tester.tap(find.text('🏺 ကြွေအိုး'));
    await tester.pumpAndSettle();

    expect(find.text('ကြွေအိုးဖြူ'), findsOneWidget);
    expect(find.text('စဥ့်အိုးကြီး'), findsNothing);

    // Reset subcategory to All and filter by Plant Origin '🇹🇭 ယိုးဒယား Import'
    await tester.tap(find.text('အားလုံး (All)').last);
    await tester.pumpAndSettle();
    expect(find.text('ကြွေအိုးဖြူ'), findsOneWidget);
    expect(find.text('စဥ့်အိုးကြီး'), findsOneWidget);

    await tester.tap(find.text('🇹🇭 ယိုးဒယား Import'));
    await tester.pumpAndSettle();
    expect(find.text('ကြွေအိုးဖြူ'), findsOneWidget);
    expect(find.text('စဥ့်အိုးကြီး'), findsNothing);

    // Drag origin bar to reveal '🇨🇳 တရုတ် Import' and select it
    await tester.drag(find.text('🌏 မူရင်းအားလုံး'), const Offset(-180, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('🇨🇳 တရုတ် Import'));
    await tester.pumpAndSettle();
    expect(find.text('ကြွေအိုးဖြူ'), findsNothing);
    expect(find.text('စဥ့်အိုးကြီး'), findsOneWidget);
  });

  testWidgets('POS CategoryFilterBar filters Chemicals by Plant Origin across categories',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    const chemChina = MockProduct(
      id: 'chem-cn',
      name: 'ရွှေလာ အစေ့ထုပ်',
      category: ProductCategory.chemicals,
      categoryId: 'cat-chem',
      categoryName: 'ဆေး/မြေသြဇာ',
      subcategory: '၁၅ ပတ်လည်',
      originType: OriginType.chinaImport,
      originName: 'တရုတ် Import',
      salePrice: 8000,
      costPrice: 5000,
      stock: 12,
    );
    const chemThai = MockProduct(
      id: 'chem-th',
      name: 'Golden Flower',
      category: ProductCategory.chemicals,
      categoryId: 'cat-chem',
      categoryName: 'ဆေး/မြေသြဇာ',
      subcategory: '၁၅ ပတ်လည်',
      originType: OriginType.thaiImport,
      originName: 'ယိုးဒယား Import',
      salePrice: 15000,
      costPrice: 10000,
      stock: 13,
    );

    final container = ProviderContainer(
      overrides: [
        catalogProvider.overrideWith(
          () => _StubCatalogNotifier(const [chemChina, chemThai]),
        ),
        categoryNotifierProvider.overrideWith(() => _StubCategoryNotifier()),
        plantOriginProvider.overrideWith(() => _StubPlantOriginNotifier()),
        vendorProvider.overrideWith(() => _StubVendorNotifier()),
        inventoryProvider.overrideWith(() => _StubInventoryNotifier()),
        defaultBranchProvider.overrideWith(() => _StubDefaultBranchNotifier()),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(body: CategoryFilterBar()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Plant Origin bar is visible even before choosing Plants
    expect(find.text('🌏 မူရင်းအားလုံး'), findsOneWidget);
    expect(find.text('🇹🇭 ယိုးဒယား Import'), findsOneWidget);
    expect(find.text('🇨🇳 တရုတ် Import'), findsOneWidget);
    expect(container.read(filteredProductsProvider).length, 2);

    await tester.tap(find.text('🇨🇳 တရုတ် Import'));
    await tester.pumpAndSettle();

    expect(
      container.read(posFilterProvider).selectedOriginFilter,
      'တရုတ် Import',
    );
    final filtered = container.read(filteredProductsProvider);
    expect(filtered.length, 1);
    expect(filtered.first.id, 'chem-cn');
  });
}
