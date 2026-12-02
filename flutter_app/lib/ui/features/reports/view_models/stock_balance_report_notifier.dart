import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../../data/mock/mock_products.dart';
import '../../../../data/repositories/branch_repository.dart';
import '../../../../data/repositories/report_repository.dart';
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
    this.asOfDate,
  });

  final String branchId;
  final StockBalanceStatusFilter statusFilter;
  final String searchQuery;
  /// `null` means live/today; non-null means historical balance as of end-of-day (23:59) of that date.
  final DateTime? asOfDate;

  bool get isHistorical {
    if (asOfDate == null) return false;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final selected = DateTime(asOfDate!.year, asOfDate!.month, asOfDate!.day);
    return selected.isBefore(today);
  }

  String? get asOfDateKey =>
      isHistorical ? DateFormat('yyyy-MM-dd').format(asOfDate!) : null;

  StockBalanceFilterState copyWith({
    String? branchId,
    StockBalanceStatusFilter? statusFilter,
    String? searchQuery,
    DateTime? asOfDate,
    bool clearAsOfDate = false,
  }) {
    return StockBalanceFilterState(
      branchId: branchId ?? this.branchId,
      statusFilter: statusFilter ?? this.statusFilter,
      searchQuery: searchQuery ?? this.searchQuery,
      asOfDate: clearAsOfDate ? null : (asOfDate ?? this.asOfDate),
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

  void setAsOfDate(DateTime? date) {
    if (date == null) {
      state = state.copyWith(clearAsOfDate: true);
      return;
    }
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final normalized = DateTime(date.year, date.month, date.day);
    if (!normalized.isBefore(today)) {
      state = state.copyWith(clearAsOfDate: true);
    } else {
      state = state.copyWith(asOfDate: normalized);
    }
  }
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
    this.asOfDate,
    this.isLoadingHistorical = false,
  });

  final Map<String, String> branches;
  final String selectedBranchId;
  final List<StockBalanceItem> items;
  final int inStockCount;
  final int lowStockCount;
  final int outOfStockCount;
  final double totalPieceUnits;
  final double totalKgWeight;
  final DateTime? asOfDate;
  final bool isLoadingHistorical;

  int get totalSkus => items.length;
}

class HistoricalStockSnapshot {
  const HistoricalStockSnapshot({
    required this.asOfDate,
    required this.exactStocks,
    required this.approxStocks,
  });

  final String asOfDate;
  final Map<String, double> exactStocks;
  final Map<String, int> approxStocks;
}

final stockBalanceAsOfProvider =
    FutureProvider.family<HistoricalStockSnapshot?, String>((ref, dateKey) async {
  final repo = ref.watch(reportRepositoryProvider);
  final res = await repo.getStockBalanceAsOf(asOfDate: dateKey);
  final rawItems = res['items'];
  if (rawItems is! List) return null;

  final exact = <String, double>{};
  final approx = <String, int>{};
  for (final row in rawItems) {
    if (row is! Map) continue;
    final rawBranchId = row['branch_id']?.toString() ?? '';
    final productId = row['product_id']?.toString() ?? '';
    if (rawBranchId.isEmpty || productId.isEmpty) continue;
    final bKey = normalizeBranchId(rawBranchId);
    final qty = (row['stock_quantity'] is num)
        ? (row['stock_quantity'] as num).toDouble()
        : double.tryParse(row['stock_quantity']?.toString() ?? '') ?? 0.0;
    final approxQty = (row['approximate_quantity'] is num)
        ? (row['approximate_quantity'] as num).round()
        : int.tryParse(row['approximate_quantity']?.toString() ?? '') ?? 0;

    exact['$bKey:$productId'] = qty;
    exact['$rawBranchId:$productId'] = qty;
    approx['$bKey:$productId'] = approxQty;
    approx['$rawBranchId:$productId'] = approxQty;
  }

  return HistoricalStockSnapshot(
    asOfDate: dateKey,
    exactStocks: exact,
    approxStocks: approx,
  );
});

final stockBalanceReportProvider = Provider<StockBalanceSummary>((ref) {
  final branches = ref.watch(branchesProvider);
  final catalog = ref.watch(catalogProvider);
  final inventory = ref.watch(inventoryProvider);
  final filter = ref.watch(stockBalanceFilterProvider);
  final dateKey = filter.asOfDateKey;
  final historicalAsync = dateKey != null
      ? ref.watch(stockBalanceAsOfProvider(dateKey))
      : null;
  final historicalSnapshot = historicalAsync?.valueOrNull;
  final isLoadingHistorical = historicalAsync?.isLoading ?? false;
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
      final key = '$bKey:${product.id}';
      final qty = historicalSnapshot != null
          ? (historicalSnapshot.exactStocks[key] ?? 0.0)
          : inventory.getExactStock(bKey, product.id);
      final approx = historicalSnapshot != null
          ? (historicalSnapshot.approxStocks[key] ?? 0)
          : inventory.getApproxStock(bKey, product.id);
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
    asOfDate: filter.isHistorical ? filter.asOfDate : null,
    isLoadingHistorical: isLoadingHistorical,
  );
});
