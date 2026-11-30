import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../data/mock/mock_products.dart';
import '../../../../data/repositories/branch_repository.dart';
import '../../inventory/view_models/inventory_notifier.dart';
import '../../purchases/view_models/vendor_notifier.dart';
import '../../settings/view_models/category_notifier.dart';
import '../../settings/view_models/plant_origin_notifier.dart';
import 'report_product_breakdown.dart';

enum StockBalanceStatusFilter {
  all,
  inStock,
  lowStock,
  outOfStock,
}

extension StockBalanceStatusFilterX on StockBalanceStatusFilter {
  String get label => switch (this) {
        StockBalanceStatusFilter.all => 'အခြေအနေအားလုံး (All)',
        StockBalanceStatusFilter.inStock => 'လက်ကျန်ရှိ (In Stock)',
        StockBalanceStatusFilter.lowStock => 'လက်ကျန်နည်း (Low)',
        StockBalanceStatusFilter.outOfStock => 'ပစ္စည်းပြတ် (Out)',
      };
}

enum StockItemHealth { inStock, lowStock, outOfStock }

class StockBalanceFilterState {
  const StockBalanceFilterState({
    this.branchId = 'all',
    this.statusFilter = StockBalanceStatusFilter.all,
    this.searchQuery = '',
  });

  final String branchId;
  final StockBalanceStatusFilter statusFilter;
  final String searchQuery;

  StockBalanceFilterState copyWith({
    String? branchId,
    StockBalanceStatusFilter? statusFilter,
    String? searchQuery,
  }) {
    return StockBalanceFilterState(
      branchId: branchId ?? this.branchId,
      statusFilter: statusFilter ?? this.statusFilter,
      searchQuery: searchQuery ?? this.searchQuery,
    );
  }
}

class StockBalanceFilterNotifier extends Notifier<StockBalanceFilterState> {
  @override
  StockBalanceFilterState build() => const StockBalanceFilterState();

  void setBranch(String branchId) =>
      state = state.copyWith(branchId: branchId);

  void setStatusFilter(StockBalanceStatusFilter status) =>
      state = state.copyWith(statusFilter: status);

  void setSearchQuery(String query) =>
      state = state.copyWith(searchQuery: query);
}

final stockBalanceFilterProvider =
    NotifierProvider<StockBalanceFilterNotifier, StockBalanceFilterState>(
  StockBalanceFilterNotifier.new,
);

class StockBalanceItem {
  const StockBalanceItem({
    required this.product,
    required this.categoryLabel,
    required this.originLabel,
    required this.branchStocks,
    required this.branchApproxStocks,
    required this.displayStock,
    required this.displayApproxQty,
    required this.health,
  });

  final MockProduct product;
  final String categoryLabel;
  final String originLabel;
  final Map<String, double> branchStocks;
  final Map<String, int> branchApproxStocks;
  final double displayStock;
  final int displayApproxQty;
  final StockItemHealth health;
}

class StockBalanceSummary {
  const StockBalanceSummary({
    required this.branches,
    required this.selectedBranchId,
    required this.items,
    required this.inStockCount,
    required this.lowStockCount,
    required this.outOfStockCount,
    required this.totalPieceUnits,
    required this.totalKgWeight,
  });

  final Map<String, String> branches;
  final String selectedBranchId;
  final List<StockBalanceItem> items;
  final int inStockCount;
  final int lowStockCount;
  final int outOfStockCount;
  final double totalPieceUnits;
  final double totalKgWeight;

  int get totalSkus => items.length;
}

final stockBalanceReportProvider = Provider<StockBalanceSummary>((ref) {
  final branches = ref.watch(branchesProvider);
  final catalog = ref.watch(catalogProvider);
  final inventory = ref.watch(inventoryProvider);
  final filter = ref.watch(stockBalanceFilterProvider);
  final productFilter = ref.watch(stockBalanceProductFilterProvider);
  final categories = ref.watch(categoryNotifierProvider);
  final origins = ref.watch(activePlantOriginsProvider);
  final vendors = ref.watch(vendorProvider);

  final activeBranches =
      branches.isNotEmpty ? branches : Map<String, String>.from(kBranches);
  final effectiveBranchId =
      (filter.branchId == 'all' || activeBranches.containsKey(filter.branchId))
          ? filter.branchId
          : 'all';

  final originNamesList = origins.map((o) => o.name).toList();
  final catNames = {
    for (final c in categories) c.id: '${c.name} ${c.englishName}',
  };
  final vendorNames = {for (final v in vendors) v.id: v.name};
  final originNames = {for (final o in origins) o.id: o.name};
  final matchedCatItem = resolveMatchedReportCategory(categories, productFilter);
  final query = filter.searchQuery.trim();

  final items = <StockBalanceItem>[];
  var inStockCount = 0;
  var lowStockCount = 0;
  var outOfStockCount = 0;
  var totalPieces = 0.0;
  var totalKg = 0.0;

  for (final product in catalog) {
    final matchesCatOriginSearch = matchesReportProductFilter(
      catalogProduct: product,
      fallbackName: product.name,
      fallbackCategory: product.category,
      fallbackOrigin: product.originType,
      filter: productFilter,
      matchedCatItem: matchedCatItem,
      originNamesList: originNamesList,
      searchQuery: query,
      catNames: catNames,
      vendorNames: vendorNames,
      originNames: originNames,
    );
    if (!matchesCatOriginSearch) continue;

    final branchStocks = <String, double>{};
    final branchApproxStocks = <String, int>{};
    var allBranchesTotal = 0.0;
    var allBranchesApprox = 0;

    for (final bKey in activeBranches.keys) {
      final qty = inventory.getExactStock(bKey, product.id);
      final approx = inventory.getApproxStock(bKey, product.id);
      branchStocks[bKey] = qty;
      branchApproxStocks[bKey] = approx;
      allBranchesTotal += qty;
      allBranchesApprox += approx;
    }

    final displayStock = effectiveBranchId == 'all'
        ? allBranchesTotal
        : (branchStocks[effectiveBranchId] ?? 0.0);
    final displayApprox = effectiveBranchId == 'all'
        ? allBranchesApprox
        : (branchApproxStocks[effectiveBranchId] ?? 0);

    final StockItemHealth health;
    if (displayStock <= 0) {
      health = StockItemHealth.outOfStock;
    } else if (displayStock <= product.minStock) {
      health = StockItemHealth.lowStock;
    } else {
      health = StockItemHealth.inStock;
    }

    final matchesStatus = switch (filter.statusFilter) {
      StockBalanceStatusFilter.all => true,
      StockBalanceStatusFilter.inStock => displayStock > 0,
      StockBalanceStatusFilter.lowStock => health == StockItemHealth.lowStock,
      StockBalanceStatusFilter.outOfStock =>
        health == StockItemHealth.outOfStock,
    };
    if (!matchesStatus) continue;

    switch (health) {
      case StockItemHealth.inStock:
        inStockCount++;
        break;
      case StockItemHealth.lowStock:
        lowStockCount++;
        break;
      case StockItemHealth.outOfStock:
        outOfStockCount++;
        break;
    }

    if (product.isKgProduct) {
      totalKg += displayStock;
    } else {
      totalPieces += displayStock;
    }

    items.add(
      StockBalanceItem(
        product: product,
        categoryLabel: reportCategoryDisplayLabel(product, product.category),
        originLabel: product.displayOrigin ?? '',
        branchStocks: branchStocks,
        branchApproxStocks: branchApproxStocks,
        displayStock: displayStock,
        displayApproxQty: displayApprox,
        health: health,
      ),
    );
  }

  return StockBalanceSummary(
    branches: activeBranches,
    selectedBranchId: effectiveBranchId,
    items: items,
    inStockCount: inStockCount,
    lowStockCount: lowStockCount,
    outOfStockCount: outOfStockCount,
    totalPieceUnits: totalPieces,
    totalKgWeight: totalKg,
  );
});
