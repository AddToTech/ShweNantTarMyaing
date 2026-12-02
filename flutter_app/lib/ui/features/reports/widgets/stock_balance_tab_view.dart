import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../data/mock/mock_products.dart';
import '../../../../data/repositories/branch_repository.dart';
import '../../inventory/view_models/inventory_notifier.dart';
import '../services/report_excel_exporter.dart';
import '../view_models/report_product_breakdown.dart';
import '../view_models/stock_balance_report_notifier.dart';
import 'report_view_mode_bar.dart';

class StockBalanceTabView extends ConsumerStatefulWidget {
  const StockBalanceTabView({super.key});

  @override
  ConsumerState<StockBalanceTabView> createState() =>
      _StockBalanceTabViewState();
}

class _StockBalanceTabViewState extends ConsumerState<StockBalanceTabView> {
  final TextEditingController _searchCtrl = TextEditingController();
  bool _isExporting = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String _formatQtyText(MockProduct p, double qty) {
    final formatted = MockProduct.formatQty(qty);
    return p.isKgProduct ? '$formatted Kg' : '$formatted ခု';
  }

  Future<void> _pickBalanceDate(
      BuildContext context, StockBalanceFilterState filter) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: filter.asOfDate ?? now,
      firstDate: DateTime(2024, 1, 1),
      lastDate: now,
      helpText: 'Balance Date ရွေးချယ်ပါ (ထိုနေ့ကုန် 23:59 အထိ လက်ကျန်)',
    );
    if (picked != null && mounted) {
      ref.read(stockBalanceFilterProvider.notifier).setAsOfDate(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final currencyFmt = NumberFormat('#,###');
    final filter = ref.watch(stockBalanceFilterProvider);
    final summary = ref.watch(stockBalanceReportProvider);
    final branchEntries = summary.selectedBranchId == 'all'
        ? summary.branches.entries.toList()
        : summary.branches.entries
            .where((e) => e.key == summary.selectedBranchId)
            .toList();

    return Column(
      children: [
        // ── Filter & Export Toolbar ─────────────────────────────
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.surface,
            border: Border(bottom: BorderSide(color: AppColors.border)),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                // Search Box
                Container(
                  width: 260,
                  height: 38,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceVariant,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.search_rounded,
                          size: 16, color: AppColors.textMuted),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _searchCtrl,
                          onChanged: (val) => ref
                              .read(stockBalanceFilterProvider.notifier)
                              .setSearchQuery(val),
                          style: TextStyle(
                              color: AppColors.textPrimary, fontSize: 12.5),
                          decoration: InputDecoration(
                            hintText:
                                'ပစ္စည်းအမည်၊ SKU၊ ဘားကုဒ် ရှာဖွေပါ...',
                            hintStyle: TextStyle(
                                color: AppColors.textMuted, fontSize: 11.5),
                            border: InputBorder.none,
                            isDense: true,
                            suffixIcon: _searchCtrl.text.isNotEmpty
                                ? GestureDetector(
                                    onTap: () {
                                      _searchCtrl.clear();
                                      ref
                                          .read(stockBalanceFilterProvider
                                              .notifier)
                                          .setSearchQuery('');
                                    },
                                    child: Icon(Icons.close_rounded,
                                        size: 14, color: AppColors.textMuted),
                                  )
                                : null,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(width: 12),

                // Branch Selector
                Container(
                  height: 38,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceVariant,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: summary.selectedBranchId,
                      dropdownColor: AppColors.surfaceVariant,
                      icon: const Icon(Icons.arrow_drop_down_rounded,
                          color: AppColors.primary),
                      items: [
                        DropdownMenuItem(
                          value: 'all',
                          child: Text(
                            'ဆိုင်ခွဲအားလုံး (All Branches)',
                            style: TextStyle(
                                color: AppColors.textPrimary, fontSize: 12),
                          ),
                        ),
                        ...summary.branches.entries.map(
                          (e) => DropdownMenuItem(
                            value: e.key,
                            child: Text(
                              e.value,
                              style: TextStyle(
                                  color: AppColors.textPrimary, fontSize: 12),
                            ),
                          ),
                        ),
                      ],
                      onChanged: (val) {
                        if (val != null) {
                          ref
                              .read(stockBalanceFilterProvider.notifier)
                              .setBranch(val);
                        }
                      },
                    ),
                  ),
                ),

                const SizedBox(width: 12),

                // Stock Status Filter
                Container(
                  height: 38,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceVariant,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<StockBalanceStatusFilter>(
                      value: filter.statusFilter,
                      dropdownColor: AppColors.surfaceVariant,
                      icon: const Icon(Icons.arrow_drop_down_rounded,
                          color: AppColors.primary),
                      items: StockBalanceStatusFilter.values
                          .map(
                            (st) => DropdownMenuItem(
                              value: st,
                              child: Text(
                                st.label,
                                style: TextStyle(
                                    color: AppColors.textPrimary, fontSize: 12),
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          ref
                              .read(stockBalanceFilterProvider.notifier)
                              .setStatusFilter(val);
                        }
                      },
                    ),
                  ),
                ),

                const SizedBox(width: 12),

                // Balance Date (As-of Date) Picker
                Container(
                  height: 38,
                  decoration: BoxDecoration(
                    color: filter.isHistorical
                        ? AppColors.primary.withValues(alpha: 0.14)
                        : AppColors.surfaceVariant,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: filter.isHistorical
                          ? AppColors.primary.withValues(alpha: 0.6)
                          : AppColors.border,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => _pickBalanceDate(context, filter),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.event_note_rounded,
                                size: 15,
                                color: filter.isHistorical
                                    ? AppColors.primaryLight
                                    : AppColors.textMuted,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                filter.isHistorical
                                    ? 'Balance: ${DateFormat('yyyy-MM-dd').format(filter.asOfDate!)}'
                                    : 'Balance: ယနေ့ (Today)',
                                style: TextStyle(
                                  color: filter.isHistorical
                                      ? AppColors.primaryLight
                                      : AppColors.textPrimary,
                                  fontSize: 12,
                                  fontWeight: filter.isHistorical
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (filter.isHistorical)
                        InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => ref
                              .read(stockBalanceFilterProvider.notifier)
                              .setAsOfDate(null),
                          child: const Padding(
                            padding: EdgeInsets.only(right: 8, left: 2),
                            child: Icon(
                              Icons.close_rounded,
                              size: 14,
                              color: AppColors.primaryLight,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),

                const SizedBox(width: 12),

                // Export Excel Button
                OutlinedButton.icon(
                  onPressed: (_isExporting || summary.isLoadingHistorical)
                      ? null
                      : () async {
                          setState(() => _isExporting = true);
                          try {
                            await ReportExcelExporter.exportStockBalanceReport(
                              summary: summary,
                            );
                          } finally {
                            if (mounted) setState(() => _isExporting = false);
                          }
                        },
                  icon: _isExporting
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.table_view_rounded, size: 15),
                  label: const Text(
                    'Export Excel',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.success,
                    side: BorderSide(
                      color: AppColors.success.withValues(alpha: 0.55),
                    ),
                    backgroundColor: AppColors.success.withValues(alpha: 0.1),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                    minimumSize: const Size(0, 38),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),

        // ── POS-Style Category -> Subcategory -> Plant Origin Filter Bar ─
        ReportProductCategoryFilterBar(
          filterProvider: stockBalanceProductFilterProvider,
        ),

        if (summary.isLoadingHistorical)
          const LinearProgressIndicator(
            minHeight: 2,
            color: AppColors.primary,
          ),

        // ── Data Table Header ───────────────────────────────────
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.navRailBg,
            border: Border(bottom: BorderSide(color: AppColors.border)),
          ),
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: Text(
                  'ပစ္စည်းအမည် (PRODUCT)',
                  style: TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.bold),
                ),
              ),
              Expanded(
                flex: 2,
                child: Text(
                  'ကဏ္ဍ / မူရင်း (CATEGORY)',
                  style: TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.bold),
                ),
              ),
              for (final b in branchEntries)
                SizedBox(
                  width: 100,
                  child: Text(
                    b.value.split(' ').first,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 11,
                        fontWeight: FontWeight.bold),
                  ),
                ),
              if (summary.selectedBranchId == 'all')
                SizedBox(
                  width: 115,
                  child: Text(
                    'စုစုပေါင်း (TOTAL)',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 11,
                        fontWeight: FontWeight.bold),
                  ),
                ),
              SizedBox(
                width: 105,
                child: Text(
                  'အခြေအနေ (STATUS)',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.bold),
                ),
              ),
              SizedBox(
                width: 120,
                child: Text(
                  'ဝယ် / ရောင်း (Ks)',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ),

        // ── Data Table Body ─────────────────────────────────────
        Expanded(
          child: RefreshIndicator(
            color: AppColors.primary,
            backgroundColor: AppColors.surface,
            onRefresh: () async {
              await ref.read(branchesProvider.notifier).loadBranches();
              await ref.read(catalogProvider.notifier).loadProducts();
              await ref.read(inventoryProvider.notifier).loadAllBranchStocks();
            },
            child: summary.items.isEmpty
                ? CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.inventory_2_outlined,
                                  size: 48, color: AppColors.textMuted),
                              const SizedBox(height: 12),
                              Text(
                                'စစ်ထုတ်ချက်နှင့် ကိုက်ညီသော ပစ္စည်းလက်ကျန် မရှိပါ',
                                style: TextStyle(
                                  color: AppColors.textPrimary,
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'ဆိုင်ခွဲ၊ အခြေအနေ သို့မဟုတ် Category/Origin filter ကို ပြောင်းကြည့်ပါ',
                                style: TextStyle(
                                    color: AppColors.textSecondary,
                                    fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  )
                : ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    itemCount: summary.items.length,
                    separatorBuilder: (_, __) => Divider(
                        height: 1, thickness: 1, color: AppColors.border),
                    itemBuilder: (context, index) {
                      final item = summary.items[index];
                      final p = item.product;

                      return Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 11),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    p.name,
                                    style: TextStyle(
                                      color: AppColors.textPrimary,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  if (p.sku.isNotEmpty)
                                    Text(
                                      'SKU: ${p.sku}',
                                      style: TextStyle(
                                          color: AppColors.textMuted,
                                          fontSize: 10.5),
                                    ),
                                ],
                              ),
                            ),
                            Expanded(
                              flex: 2,
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  if (item.categoryLabel.isNotEmpty)
                                    Text(
                                      p.subcategory.isNotEmpty
                                          ? '${item.categoryLabel} · ${p.subcategory}'
                                          : item.categoryLabel,
                                      style: TextStyle(
                                          color: AppColors.textSecondary,
                                          fontSize: 11.5),
                                    ),
                                  if (item.originLabel.isNotEmpty)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: AppColors.surfaceVariant,
                                        borderRadius: BorderRadius.circular(5),
                                        border:
                                            Border.all(color: AppColors.border),
                                      ),
                                      child: Text(
                                        item.originLabel,
                                        style: TextStyle(
                                            color: AppColors.textSecondary,
                                            fontSize: 10),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            for (final b in branchEntries)
                              SizedBox(
                                width: 100,
                                child: Builder(builder: (_) {
                                  final qty = item.branchStocks[b.key] ?? 0.0;
                                  final approx =
                                      item.branchApproxStocks[b.key] ?? 0;
                                  return Column(
                                    children: [
                                      Text(
                                        _formatQtyText(p, qty),
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: qty <= 0
                                              ? AppColors.error
                                              : AppColors.textPrimary,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      if (p.isKgProduct && approx > 0)
                                        Text(
                                          '(~$approx ခု)',
                                          style: TextStyle(
                                              color: AppColors.textMuted,
                                              fontSize: 10),
                                        ),
                                    ],
                                  );
                                }),
                              ),
                            if (summary.selectedBranchId == 'all')
                              SizedBox(
                                width: 115,
                                child: Column(
                                  children: [
                                    Text(
                                      _formatQtyText(p, item.displayStock),
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        color: AppColors.primary,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    if (p.isKgProduct &&
                                        item.displayApproxQty > 0)
                                      Text(
                                        '(~${item.displayApproxQty} ခု)',
                                        style: TextStyle(
                                            color: AppColors.textMuted,
                                            fontSize: 10),
                                      ),
                                  ],
                                ),
                              ),
                            SizedBox(
                              width: 105,
                              child: Center(child: _healthBadge(item.health)),
                            ),
                            SizedBox(
                              width: 120,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    '${currencyFmt.format(p.salePrice)} Ks',
                                    style: const TextStyle(
                                      color: AppColors.accent,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  Text(
                                    'Cost: ${currencyFmt.format(p.costPrice)} Ks',
                                    style: TextStyle(
                                        color: AppColors.textMuted,
                                        fontSize: 10.5),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ),

        // ── Bottom Summary Footer ───────────────────────────────
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          decoration: BoxDecoration(
            color: AppColors.navRailBg,
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: Row(
            children: [
              Text(
                'စုစုပေါင်း ပစ္စည်း ${summary.totalSkus} မျိုး',
                style: TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _footerMetric(
                          label: 'ပုံမှန် (In Stock)',
                          value: '${summary.inStockCount} မျိုး',
                          color: AppColors.success,
                        ),
                        const SizedBox(width: 24),
                        _footerMetric(
                          label: 'လက်ကျန်နည်း (Low)',
                          value: '${summary.lowStockCount} မျိုး',
                          color: AppColors.warning,
                        ),
                        const SizedBox(width: 24),
                        _footerMetric(
                          label: 'ပစ္စည်းပြတ် (Out)',
                          value: '${summary.outOfStockCount} မျိုး',
                          color: AppColors.error,
                        ),
                        const SizedBox(width: 24),
                        _footerMetric(
                          label: 'စုစုပေါင်း လက်ကျန်',
                          value: summary.totalKgWeight > 0
                              ? '${currencyFmt.format(summary.totalPieceUnits.round())} ခု · ${MockProduct.formatQty(summary.totalKgWeight)} Kg'
                              : '${currencyFmt.format(summary.totalPieceUnits.round())} ခု',
                          color: AppColors.accent,
                          isLarge: true,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _healthBadge(StockItemHealth health) {
    final (label, color) = switch (health) {
      StockItemHealth.inStock => ('ပုံမှန်', AppColors.success),
      StockItemHealth.lowStock => ('လက်ကျန်နည်း', AppColors.warning),
      StockItemHealth.outOfStock => ('ပစ္စည်းပြတ်', AppColors.error),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 10.5,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _footerMetric({
    required String label,
    required String value,
    required Color color,
    bool isLarge = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(color: AppColors.textMuted, fontSize: 10.5),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            color: color,
            fontSize: isLarge ? 14 : 13,
            fontWeight: FontWeight.w900,
          ),
        ),
      ],
    );
  }
}
