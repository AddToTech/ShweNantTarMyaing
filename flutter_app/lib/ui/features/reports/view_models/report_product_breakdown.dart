import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../data/mock/mock_products.dart';
import '../../inventory/view_models/inventory_notifier.dart';
import '../../purchases/view_models/vendor_notifier.dart';
import '../../settings/view_models/category_notifier.dart';
import '../../settings/view_models/plant_origin_notifier.dart';
import 'purchases_report_notifier.dart';
import 'sales_transactions_report_notifier.dart';

/// Shared Category -> Subcategory -> Plant Origin filter state for Product views inside Sales & Purchases Reports.
class ReportProductFilterState {
  const ReportProductFilterState({
    this.selectedCategoryId = 'all',
    this.selectedCategory = ProductCategory.all,
    this.selectedSubFilter = 'All',
    this.selectedOriginFilter = 'All',
  });

  final String selectedCategoryId;
  final ProductCategory selectedCategory;
  final String selectedSubFilter;
  final String selectedOriginFilter;

  ReportProductFilterState copyWith({
    String? selectedCategoryId,
    ProductCategory? selectedCategory,
    String? selectedSubFilter,
    String? selectedOriginFilter,
  }) {
    return ReportProductFilterState(
      selectedCategoryId: selectedCategoryId ?? this.selectedCategoryId,
      selectedCategory: selectedCategory ?? this.selectedCategory,
      selectedSubFilter: selectedSubFilter ?? this.selectedSubFilter,
      selectedOriginFilter: selectedOriginFilter ?? this.selectedOriginFilter,
    );
  }
}

class ReportProductFilterNotifier extends Notifier<ReportProductFilterState> {
  @override
  ReportProductFilterState build() => const ReportProductFilterState();

  void selectCategoryItem(CategoryItem? catItem) {
    if (catItem == null) {
      state = state.copyWith(
        selectedCategoryId: 'all',
        selectedCategory: ProductCategory.all,
        selectedSubFilter: 'All',
      );
      return;
    }
    state = state.copyWith(
      selectedCategoryId: catItem.id,
      selectedCategory: catItem.standardCategory ?? ProductCategory.others,
      selectedSubFilter: 'All',
    );
  }

  void selectSubFilter(String sub) =>
      state = state.copyWith(selectedSubFilter: sub);

  void selectOriginFilter(String origin) =>
      state = state.copyWith(selectedOriginFilter: origin);
}

final salesProductFilterProvider =
    NotifierProvider<ReportProductFilterNotifier, ReportProductFilterState>(
  ReportProductFilterNotifier.new,
);

final purchasesProductFilterProvider =
    NotifierProvider<ReportProductFilterNotifier, ReportProductFilterState>(
  ReportProductFilterNotifier.new,
);

final stockBalanceProductFilterProvider =
    NotifierProvider<ReportProductFilterNotifier, ReportProductFilterState>(
  ReportProductFilterNotifier.new,
);

class SoldProductBreakdownItem {
  const SoldProductBreakdownItem({
    required this.productId,
    required this.productName,
    required this.sku,
    required this.categoryLabel,
    required this.subcategoryLabel,
    required this.originLabel,
    required this.isKgItem,
    required this.totalQuantity,
    required this.totalApproxQty,
    required this.voucherCount,
    required this.totalCost,
    required this.totalRevenue,
  });

  final String productId;
  final String productName;
  final String sku;
  final String categoryLabel;
  final String subcategoryLabel;
  final String originLabel;
  final bool isKgItem;
  final double totalQuantity;
  final int totalApproxQty;
  final int voucherCount;
  final double totalCost;
  final double totalRevenue;

  double get totalProfit => totalRevenue - totalCost;
  double get avgUnitPrice =>
      totalQuantity > 0 ? totalRevenue / totalQuantity : 0.0;
}

class PurchasedProductBreakdownItem {
  const PurchasedProductBreakdownItem({
    required this.productId,
    required this.productName,
    required this.sku,
    required this.categoryLabel,
    required this.subcategoryLabel,
    required this.originLabel,
    required this.isKgItem,
    required this.totalQuantity,
    required this.totalApproxQty,
    required this.voucherCount,
    required this.totalCost,
  });

  final String productId;
  final String productName;
  final String sku;
  final String categoryLabel;
  final String subcategoryLabel;
  final String originLabel;
  final bool isKgItem;
  final double totalQuantity;
  final int totalApproxQty;
  final int voucherCount;
  final double totalCost;

  double get avgUnitCost =>
      totalQuantity > 0 ? totalCost / totalQuantity : 0.0;
}

bool matchesReportProductFilter({
  required MockProduct? catalogProduct,
  required String fallbackName,
  required ProductCategory? fallbackCategory,
  required OriginType? fallbackOrigin,
  required ReportProductFilterState filter,
  required CategoryItem? matchedCatItem,
  required List<String> originNamesList,
  required String searchQuery,
  required Map<String, String> catNames,
  required Map<String, String> vendorNames,
  required Map<String, String> originNames,
}) {
  if (filter.selectedCategoryId != 'all') {
    if (catalogProduct != null) {
      final matched = catalogProduct.matchesCategory(
        selectedCategoryId: filter.selectedCategoryId,
        standardCategory: matchedCatItem != null
            ? matchedCatItem.standardCategory
            : (filter.selectedCategory != ProductCategory.all
                ? filter.selectedCategory
                : null),
        catName: matchedCatItem?.name,
        catEnglishName: matchedCatItem?.englishName,
      );
      if (!matched) return false;
    } else if (filter.selectedCategory != ProductCategory.all &&
        fallbackCategory != filter.selectedCategory) {
      return false;
    }
  }

  if (filter.selectedSubFilter != 'All' &&
      filter.selectedSubFilter != 'အားလုံး') {
    if (catalogProduct == null) return false;
    final isPlantsCategory =
        matchedCatItem?.standardCategory == ProductCategory.plants ||
            (matchedCatItem == null &&
                filter.selectedCategory == ProductCategory.plants);
    final matched = catalogProduct.matchesSubFilter(
      filter.selectedSubFilter,
      isPlantsCategory: isPlantsCategory,
      originNames: originNamesList,
    );
    if (!matched) return false;
  }

  if (filter.selectedOriginFilter != 'All' &&
      filter.selectedOriginFilter != 'အားလုံး') {
    if (catalogProduct != null) {
      if (!catalogProduct.matchesOrigin(filter.selectedOriginFilter)) {
        return false;
      }
    } else {
      final fLower = filter.selectedOriginFilter.trim().toLowerCase();
      final matchedFallbackOrigin = switch (fallbackOrigin) {
        OriginType.thaiImport =>
          fLower.contains('thai') || fLower.contains('ယိုးဒယား'),
        OriginType.chinaImport =>
          fLower.contains('china') || fLower.contains('တရုတ်'),
        OriginType.local =>
          fLower.contains('local') || fLower.contains('ပြည်တွင်း'),
        null => false,
      };
      if (!matchedFallbackOrigin) return false;
    }
  }

  if (searchQuery.isNotEmpty) {
    if (catalogProduct != null) {
      final matched = catalogProduct.matchesSearch(
        searchQuery,
        categoryNames: catNames,
        vendorNames: vendorNames,
        originNames: originNames,
      );
      if (!matched &&
          !fallbackName.toLowerCase().contains(searchQuery.toLowerCase())) {
        return false;
      }
    } else if (!fallbackName.toLowerCase().contains(searchQuery.toLowerCase())) {
      return false;
    }
  }

  return true;
}

CategoryItem? resolveMatchedReportCategory(
  List<CategoryItem> categories,
  ReportProductFilterState filter,
) {
  if (filter.selectedCategoryId == 'all') return null;
  return categories
          .where((c) => c.id == filter.selectedCategoryId)
          .firstOrNull ??
      categories
          .where((c) =>
              c.standardCategory != null &&
              c.standardCategory!.name == filter.selectedCategoryId)
          .firstOrNull;
}

String reportCategoryDisplayLabel(
    MockProduct? prod, ProductCategory fallbackCat) {
  final customName = prod?.categoryName?.trim();
  if (customName != null && customName.isNotEmpty) return customName;
  final effCat = prod?.category ?? fallbackCat;
  return switch (effCat) {
    ProductCategory.plants => 'အပင်များ',
    ProductCategory.pots => 'ပန်းအိုးများ',
    ProductCategory.chemicals => 'ဆေး/မြေသြဇာ',
    ProductCategory.tools => 'ကိရိယာများ',
    ProductCategory.others => 'အထွေထွေ',
    ProductCategory.all => 'အားလုံး',
  };
}

/// Aggregated products sold within active Sales Report filters + Category/Subcategory/Origin filters.
final salesReportProductsProvider =
    Provider<List<SoldProductBreakdownItem>>((ref) {
  final reportData = ref.watch(salesTransactionsReportProvider);
  final salesFilter = ref.watch(salesReportFilterProvider);
  final productFilter = ref.watch(salesProductFilterProvider);
  final catalog = ref.watch(catalogProvider);
  final categories = ref.watch(categoryNotifierProvider);
  final origins = ref.watch(activePlantOriginsProvider);
  final vendors = ref.watch(vendorProvider);

  final productById = {for (final p in catalog) p.id: p};
  final originNamesList = origins.map((o) => o.name).toList();
  final catNames = {
    for (final c in categories) c.id: '${c.name} ${c.englishName}',
  };
  final vendorNames = {for (final v in vendors) v.id: v.name};
  final originNames = {for (final o in origins) o.id: o.name};
  final matchedCatItem = resolveMatchedReportCategory(categories, productFilter);

  final topSearch = salesFilter.searchQuery.trim();
  final topSearchLower = topSearch.toLowerCase();

  final Map<
      String,
      ({
        String productId,
        String productName,
        MockProduct? prod,
        ProductCategory fallbackCat,
        OriginType? fallbackOrigin,
        bool isKg,
        double qty,
        int approxQty,
        Set<String> vouchers,
        double cost,
        double revenue,
      })> agg = {};

  for (final sale in reportData.transactions) {
    final voucherMatchedByHeader = topSearch.isNotEmpty &&
        (sale.receiptNo.toLowerCase().contains(topSearchLower) ||
            sale.cashierName.toLowerCase().contains(topSearchLower));

    for (final item in sale.items) {
      final prod = productById[item.productId];
      // If user typed a product-specific search string (not a voucher no/cashier match),
      // keep only matching line items rather than unrelated items sharing the same voucher.
      final itemSearch =
          (topSearch.isNotEmpty && !voucherMatchedByHeader) ? topSearch : '';

      final matches = matchesReportProductFilter(
        catalogProduct: prod,
        fallbackName: item.productName,
        fallbackCategory: item.category,
        fallbackOrigin: item.originType,
        filter: productFilter,
        matchedCatItem: matchedCatItem,
        originNamesList: originNamesList,
        searchQuery: itemSearch,
        catNames: catNames,
        vendorNames: vendorNames,
        originNames: originNames,
      );
      if (!matches) continue;

      final key = item.productId.isNotEmpty ? item.productId : item.productName;
      final isKg = item.isKgItem || (prod?.isKgProduct ?? false);
      final qty = item.effectiveQuantity;
      final unitCost = item.unitCost > 0
          ? item.unitCost
          : (prod?.costPrice ?? item.unitPrice * 0.6);
      final lineCost = unitCost * qty;

      final prev = agg[key];
      if (prev == null) {
        agg[key] = (
          productId: key,
          productName:
              item.productName.isNotEmpty ? item.productName : (prod?.name ?? ''),
          prod: prod,
          fallbackCat: item.category,
          fallbackOrigin: item.originType,
          isKg: isKg,
          qty: qty,
          approxQty: item.approximateQty ?? 0,
          vouchers: {sale.receiptNo},
          cost: lineCost,
          revenue: item.lineTotal,
        );
      } else {
        agg[key] = (
          productId: prev.productId,
          productName: prev.productName,
          prod: prev.prod ?? prod,
          fallbackCat: prev.fallbackCat,
          fallbackOrigin: prev.fallbackOrigin ?? item.originType,
          isKg: prev.isKg || isKg,
          qty: prev.qty + qty,
          approxQty: prev.approxQty + (item.approximateQty ?? 0),
          vouchers: {...prev.vouchers, sale.receiptNo},
          cost: prev.cost + lineCost,
          revenue: prev.revenue + item.lineTotal,
        );
      }
    }
  }

  final items = agg.values.map((entry) {
    final p = entry.prod;
    return SoldProductBreakdownItem(
      productId: entry.productId,
      productName: entry.productName,
      sku: p?.sku ?? '',
      categoryLabel: reportCategoryDisplayLabel(p, entry.fallbackCat),
      subcategoryLabel: p?.subcategory ?? '',
      originLabel: p?.displayOrigin ?? entry.fallbackOrigin?.burmeseLabel ?? '',
      isKgItem: entry.isKg,
      totalQuantity: entry.qty,
      totalApproxQty: entry.approxQty,
      voucherCount: entry.vouchers.length,
      totalCost: entry.cost,
      totalRevenue: entry.revenue,
    );
  }).toList();

  items.sort((a, b) => b.totalRevenue.compareTo(a.totalRevenue));
  return items;
});

/// Aggregated products purchased within active Purchases Report filters + Category/Subcategory/Origin filters.
final purchasesReportProductsProvider =
    Provider<List<PurchasedProductBreakdownItem>>((ref) {
  final reportData = ref.watch(purchasesReportDataProvider);
  final purchasesFilter = ref.watch(purchasesReportFilterProvider);
  final productFilter = ref.watch(purchasesProductFilterProvider);
  final catalog = ref.watch(catalogProvider);
  final categories = ref.watch(categoryNotifierProvider);
  final origins = ref.watch(activePlantOriginsProvider);
  final vendors = ref.watch(vendorProvider);

  final productById = {for (final p in catalog) p.id: p};
  final originNamesList = origins.map((o) => o.name).toList();
  final catNames = {
    for (final c in categories) c.id: '${c.name} ${c.englishName}',
  };
  final vendorNames = {for (final v in vendors) v.id: v.name};
  final originNames = {for (final o in origins) o.id: o.name};
  final matchedCatItem = resolveMatchedReportCategory(categories, productFilter);

  final topSearch = purchasesFilter.searchQuery.trim();
  final topSearchLower = topSearch.toLowerCase();

  final Map<
      String,
      ({
        String productId,
        String productName,
        MockProduct? prod,
        bool isKg,
        double qty,
        int approxQty,
        Set<String> vouchers,
        double cost,
      })> agg = {};

  for (final purchase in reportData.purchases) {
    final voucherMatchedByHeader = topSearch.isNotEmpty &&
        (purchase.purchaseNo.toLowerCase().contains(topSearchLower) ||
            (purchase.vendorName?.toLowerCase().contains(topSearchLower) ??
                false) ||
            (purchase.notes?.toLowerCase().contains(topSearchLower) ?? false));

    for (final item in purchase.items) {
      final prod = productById[item.productId];
      final itemSearch =
          (topSearch.isNotEmpty && !voucherMatchedByHeader) ? topSearch : '';

      final matches = matchesReportProductFilter(
        catalogProduct: prod,
        fallbackName: item.productName,
        fallbackCategory: prod?.category,
        fallbackOrigin: prod?.originType,
        filter: productFilter,
        matchedCatItem: matchedCatItem,
        originNamesList: originNamesList,
        searchQuery: itemSearch,
        catNames: catNames,
        vendorNames: vendorNames,
        originNames: originNames,
      );
      if (!matches) continue;

      final key = item.productId.isNotEmpty ? item.productId : item.productName;
      final isKg = item.isKgItem || (prod?.isKgProduct ?? false);

      final prev = agg[key];
      if (prev == null) {
        agg[key] = (
          productId: key,
          productName:
              item.productName.isNotEmpty ? item.productName : (prod?.name ?? ''),
          prod: prod,
          isKg: isKg,
          qty: item.quantity,
          approxQty: item.approximateQty ?? 0,
          vouchers: {purchase.id},
          cost: item.totalCost,
        );
      } else {
        agg[key] = (
          productId: prev.productId,
          productName: prev.productName,
          prod: prev.prod ?? prod,
          isKg: prev.isKg || isKg,
          qty: prev.qty + item.quantity,
          approxQty: prev.approxQty + (item.approximateQty ?? 0),
          vouchers: {...prev.vouchers, purchase.id},
          cost: prev.cost + item.totalCost,
        );
      }
    }
  }

  final items = agg.values.map((entry) {
    final p = entry.prod;
    return PurchasedProductBreakdownItem(
      productId: entry.productId,
      productName: entry.productName,
      sku: p?.sku ?? '',
      categoryLabel: reportCategoryDisplayLabel(p, ProductCategory.others),
      subcategoryLabel: p?.subcategory ?? '',
      originLabel: p?.displayOrigin ?? '',
      isKgItem: entry.isKg,
      totalQuantity: entry.qty,
      totalApproxQty: entry.approxQty,
      voucherCount: entry.vouchers.length,
      totalCost: entry.cost,
    );
  }).toList();

  items.sort((a, b) => b.totalCost.compareTo(a.totalCost));
  return items;
});
