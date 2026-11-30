// ============================================================
// PurchasesTabView — အဝယ်စာရင်း အစီရင်ခံစာ (Purchases Report)
// ============================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../data/mock/mock_products.dart';
import '../../../../data/repositories/branch_repository.dart';
import '../../purchases/view_models/purchase_notifier.dart';
import '../../purchases/view_models/vendor_notifier.dart';
import '../../purchases/views/purchase_screen.dart';
import '../services/report_excel_exporter.dart';
import '../view_models/purchases_report_notifier.dart';
import '../view_models/report_product_breakdown.dart';
import 'report_view_mode_bar.dart';

enum _PurchasesViewSection {
  vouchers,
  byProduct,
}

class PurchasesTabView extends ConsumerStatefulWidget {
  const PurchasesTabView({super.key});

  @override
  ConsumerState<PurchasesTabView> createState() => _PurchasesTabViewState();
}

class _PurchasesTabViewState extends ConsumerState<PurchasesTabView> {
  final TextEditingController _searchCtrl = TextEditingController();
  _PurchasesViewSection _section = _PurchasesViewSection.vouchers;
  bool _isExporting = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2025),
      lastDate: DateTime(2028),
      initialDateRange: DateTimeRange(
        start: now.subtract(const Duration(days: 7)),
        end: now,
      ),
      builder: (context, child) {
        return Theme(
          data: ThemeData.dark().copyWith(
            colorScheme: ColorScheme.dark(
              primary: AppColors.primary,
              onPrimary: AppColors.textOnPrimary,
              surface: AppColors.surface,
              onSurface: AppColors.textPrimary,
            ),
            dialogTheme: DialogThemeData(backgroundColor: AppColors.surface),
          ),
          child: child!,
        );
      },
    );

    if (picked != null) {
      ref
          .read(purchasesReportFilterProvider.notifier)
          .setCustomRange(picked.start, picked.end);
    }
  }

  @override
  Widget build(BuildContext context) {
    final currencyFmt = NumberFormat('#,###');
    final dateFmt = DateFormat('yyyy-MM-dd');
    final filter = ref.watch(purchasesReportFilterProvider);
    final reportData = ref.watch(purchasesReportDataProvider);
    final productRows = ref.watch(purchasesReportProductsProvider);
    final vendors = ref.watch(activeVendorsProvider);

    return Column(
      children: [
        // ── Filter Toolbar ──────────────────────────────────────────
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
                // Date Filter Pills
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceVariant,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _dateChip(
                        label: 'All Time (အားလုံး)',
                        selected: filter.dateFilter ==
                            PurchasesReportDateFilter.allTime,
                        onTap: () => ref
                            .read(purchasesReportFilterProvider.notifier)
                            .setDateFilter(PurchasesReportDateFilter.allTime),
                      ),
                      _dateChip(
                        label: 'Today (ယနေ့)',
                        selected:
                            filter.dateFilter == PurchasesReportDateFilter.today,
                        onTap: () => ref
                            .read(purchasesReportFilterProvider.notifier)
                            .setDateFilter(PurchasesReportDateFilter.today),
                      ),
                      _dateChip(
                        label: 'This Month (ဒီလ)',
                        selected: filter.dateFilter ==
                            PurchasesReportDateFilter.thisMonth,
                        onTap: () => ref
                            .read(purchasesReportFilterProvider.notifier)
                            .setDateFilter(PurchasesReportDateFilter.thisMonth),
                      ),
                      _dateChip(
                        label: filter.dateFilter ==
                                    PurchasesReportDateFilter.custom &&
                                filter.customStartDate != null &&
                                filter.customEndDate != null
                            ? '${dateFmt.format(filter.customStartDate!)} - ${dateFmt.format(filter.customEndDate!)}'
                            : 'Custom...',
                        selected: filter.dateFilter ==
                            PurchasesReportDateFilter.custom,
                        onTap: _pickCustomRange,
                      ),
                    ],
                  ),
                ),

                const SizedBox(width: 10),

                // Branch Filter Dropdown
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
                      value: ['all', ...kBranches.keys].contains(filter.branchId)
                          ? filter.branchId
                          : 'all',
                      dropdownColor: AppColors.surfaceVariant,
                      icon: const Icon(Icons.arrow_drop_down_rounded,
                          color: AppColors.primary),
                      items: [
                        const DropdownMenuItem(
                          value: 'all',
                          child: Text('ဆိုင်ခွဲအားလုံး (All Branches)',
                              style: TextStyle(fontSize: 12)),
                        ),
                        ...kBranches.entries.map((e) => DropdownMenuItem(
                              value: e.key,
                              child:
                                  Text(e.value, style: const TextStyle(fontSize: 12)),
                            )),
                      ],
                      onChanged: (val) {
                        if (val != null) {
                          ref
                              .read(purchasesReportFilterProvider.notifier)
                              .setBranch(val);
                        }
                      },
                    ),
                  ),
                ),

                const SizedBox(width: 10),

                // Vendor Filter Dropdown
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
                      value: filter.vendorId,
                      dropdownColor: AppColors.surfaceVariant,
                      icon: const Icon(Icons.arrow_drop_down_rounded,
                          color: AppColors.primary),
                      items: [
                        const DropdownMenuItem(
                          value: 'all',
                          child: Text('ကုန်သည် အားလုံး (All Vendors)',
                              style: TextStyle(fontSize: 12)),
                        ),
                        ...vendors.map((v) => DropdownMenuItem(
                              value: v.id,
                              child: Text(v.name,
                                  style: const TextStyle(fontSize: 12)),
                            )),
                      ],
                      onChanged: (val) {
                        if (val != null) {
                          ref
                              .read(purchasesReportFilterProvider.notifier)
                              .setVendor(val);
                        }
                      },
                    ),
                  ),
                ),

                const SizedBox(width: 10),

                // Search Box
                SizedBox(
                  width: 200,
                  height: 38,
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (val) => ref
                        .read(purchasesReportFilterProvider.notifier)
                        .setSearchQuery(val),
                    style: TextStyle(
                        fontSize: 12, color: AppColors.textPrimary),
                    decoration: InputDecoration(
                      hintText: 'ဘောင်ချာ / ကုန်သည် ရှာရန်...',
                      hintStyle: TextStyle(
                          fontSize: 11.5, color: AppColors.textMuted),
                      prefixIcon: const Icon(Icons.search_rounded,
                          size: 16, color: AppColors.primary),
                      suffixIcon: _searchCtrl.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear, size: 14),
                              onPressed: () {
                                _searchCtrl.clear();
                                ref
                                    .read(purchasesReportFilterProvider.notifier)
                                    .setSearchQuery('');
                              },
                            )
                          : null,
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 10),
                      filled: true,
                      fillColor: AppColors.surfaceVariant,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: BorderSide(color: AppColors.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: BorderSide(color: AppColors.border),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: const BorderSide(
                            color: AppColors.primary, width: 1.5),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),

        // ── Main Body with KPI Cards & Content ──────────────────────
        Expanded(
          child: RefreshIndicator(
            color: AppColors.primary,
            backgroundColor: AppColors.surface,
            onRefresh: () async {
              await Future.wait([
                ref.read(branchesProvider.notifier).loadBranches(),
                ref.read(purchaseProvider.notifier).loadPurchases(),
                ref.read(vendorProvider.notifier).loadVendors(),
              ]);
            },
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ── KPI Summary Cards ──────────────────────────────
                  Row(
                  children: [
                    // Card 1: Total Purchases
                    Expanded(
                      child: _kpiCard(
                        title: 'GROSS PURCHASES (စုစုပေါင်း ဝယ်ယူမှု)',
                        value: '${currencyFmt.format(reportData.totalPurchases)} Ks',
                        subtext:
                            '${reportData.totalInvoices} ဘောင်ချာ • ${reportData.totalItemsCount.toInt()} ခု',
                        icon: Icons.shopping_bag_rounded,
                        accentColor: AppColors.primary,
                      ),
                    ),
                    const SizedBox(width: 14),

                    // Card 2: Total Paid
                    Expanded(
                      child: _kpiCard(
                        title: 'PAID AMOUNT (ရှင်းပြီး ငွေပမာဏ)',
                        value: '${currencyFmt.format(reportData.totalPaid)} Ks',
                        subtext:
                            '${reportData.paidPercentage.toStringAsFixed(1)}% ရှင်းပြီး',
                        icon: Icons.check_circle_rounded,
                        accentColor: AppColors.success,
                      ),
                    ),
                    const SizedBox(width: 14),

                    // Card 3: Suppliers Count
                    Expanded(
                      child: _kpiCard(
                        title: 'SUPPLIERS (ကုန်သည် အရေအတွက်)',
                        value: '${reportData.vendorSummaries.length} ဦး',
                        subtext: 'ပစ္စည်းသွင်းကုန်သည် အရေအတွက်',
                        icon: Icons.storefront_rounded,
                        accentColor: const Color(0xFF64B5F6),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 20),

                // ── Section Selector Pills (By Voucher / By Product) ─
                Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(11),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ReportViewModeBar(
                          isByProduct:
                              _section == _PurchasesViewSection.byProduct,
                          voucherCount: reportData.purchases.length,
                          productCount: productRows.length,
                          isExporting: _isExporting,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 8),
                          onSelectByProduct: (isProd) => setState(() {
                            _section = isProd
                                ? _PurchasesViewSection.byProduct
                                : _PurchasesViewSection.vouchers;
                          }),
                          onExportExcel: () async {
                            setState(() => _isExporting = true);
                            try {
                              await ReportExcelExporter.exportPurchasesReport(
                                purchases: reportData.purchases,
                                productRows: productRows,
                                byProductFirst:
                                    _section == _PurchasesViewSection.byProduct,
                              );
                            } finally {
                              if (mounted) setState(() => _isExporting = false);
                            }
                          },
                        ),
                        if (_section == _PurchasesViewSection.byProduct)
                          ReportProductCategoryFilterBar(
                            filterProvider: purchasesProductFilterProvider,
                          ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 14),

                // ── Section Body ────────────────────────────────────
                switch (_section) {
                  _PurchasesViewSection.vouchers =>
                    _buildVouchersTable(reportData, currencyFmt, dateFmt),
                  _PurchasesViewSection.byProduct =>
                    _buildProductsView(productRows, currencyFmt),
                },
              ],
            ),
          ),
          ),
        ),
      ],
    );
  }

  // ── Date chip helper ──────────────────────────────────────────────
  Widget _dateChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.bold : FontWeight.w500,
            color: selected ? AppColors.textOnPrimary : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }

  // ── KPI Card helper ───────────────────────────────────────────────
  Widget _kpiCard({
    required String title,
    required String value,
    required String subtext,
    required IconData icon,
    required Color accentColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                    color: AppColors.textMuted,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 16, color: accentColor),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtext,
            style: TextStyle(
              fontSize: 11,
              color: accentColor == AppColors.error
                  ? AppColors.error
                  : AppColors.textSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  // ── 1. Vouchers Table View ────────────────────────────────────────
  Widget _buildVouchersTable(
    PurchasesReportData data,
    NumberFormat currencyFmt,
    DateFormat dateFmt,
  ) {
    if (data.purchases.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 60),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          children: [
            Icon(Icons.search_off_rounded,
                size: 48, color: AppColors.textMuted.withValues(alpha: 0.4)),
            const SizedBox(height: 12),
            Text(
              'ရွေးချယ်ထားသော အချက်အလက်များနှင့် ကိုက်ညီသော အဝယ်စာရင်း မရှိပါ',
              style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 14,
                  fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              'ရက်စွဲ သို့မဟုတ် Filter များကို ပြောင်းလဲရှာဖွေကြည့်ပါ',
              style: TextStyle(color: AppColors.textMuted, fontSize: 12),
            ),
          ],
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          // Table Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.surfaceVariant,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(13)),
              border: Border(bottom: BorderSide(color: AppColors.border)),
            ),
            child: const Row(
              children: [
                SizedBox(
                  width: 140,
                  child: Text('ဘောင်ချာနံပါတ်',
                      style: TextStyle(
                          fontSize: 12, fontWeight: FontWeight.bold)),
                ),
                SizedBox(
                  width: 100,
                  child: Text('ရက်စွဲ',
                      style: TextStyle(
                          fontSize: 12, fontWeight: FontWeight.bold)),
                ),
                Expanded(
                  flex: 3,
                  child: Text('ကုန်သည် / မှတ်ချက်',
                      style: TextStyle(
                          fontSize: 12, fontWeight: FontWeight.bold)),
                ),
                Expanded(
                  flex: 2,
                  child: Text('ဆိုင်ခွဲ',
                      style: TextStyle(
                          fontSize: 12, fontWeight: FontWeight.bold)),
                ),
                SizedBox(
                  width: 80,
                  child: Text('ပစ္စည်းအရေ',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 12, fontWeight: FontWeight.bold)),
                ),
                SizedBox(
                  width: 120,
                  child: Text('ကျသင့်ငွေ (Ks)',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                          fontSize: 12, fontWeight: FontWeight.bold)),
                ),
                SizedBox(
                  width: 110,
                  child: Text('ရှင်းပြီး (Ks)',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                          fontSize: 12, fontWeight: FontWeight.bold)),
                ),
                SizedBox(
                  width: 120,
                  child: Text('အခြေအနေ',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 12, fontWeight: FontWeight.bold)),
                ),
                SizedBox(
                  width: 60,
                  child: Text('', textAlign: TextAlign.center),
                ),
              ],
            ),
          ),

          // Table Rows
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: data.purchases.length,
            separatorBuilder: (_, __) =>
                Divider(height: 1, color: AppColors.border),
            itemBuilder: (ctx, index) {
              final p = data.purchases[index];
              final statusColor = switch (p.paymentStatus) {
                PurchasePaymentStatus.paid => AppColors.success,
                PurchasePaymentStatus.partial => AppColors.warning,
                PurchasePaymentStatus.unpaid => AppColors.error,
              };

              return InkWell(
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (_) => PurchaseDetailDialog(
                    purchaseId: p.id,
                    initialPurchase: p,
                  ),
                ),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    children: [
                      // Voucher No
                      SizedBox(
                        width: 140,
                        child: Row(
                          children: [
                            const Icon(Icons.receipt_rounded,
                                size: 15, color: AppColors.primary),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                p.purchaseNo,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700, fontSize: 12.5),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Date
                      SizedBox(
                        width: 100,
                        child: Text(
                          dateFmt.format(p.purchaseDate),
                          style: TextStyle(
                              fontSize: 12, color: AppColors.textSecondary),
                        ),
                      ),

                      // Vendor & Notes
                      Expanded(
                        flex: 3,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p.vendorName ?? '— မသတ်မှတ်ထားပါ',
                              style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textPrimary),
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (p.notes != null && p.notes!.isNotEmpty)
                              Text(
                                p.notes!,
                                style: TextStyle(
                                    fontSize: 11, color: AppColors.textMuted),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                          ],
                        ),
                      ),

                      // Branch
                      Expanded(
                        flex: 2,
                        child: Text(
                          p.branchLabel,
                          style: TextStyle(
                              fontSize: 12, color: AppColors.textSecondary),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),

                      // Items quantity count
                      SizedBox(
                        width: 80,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceVariant,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '${p.items.fold<double>(0, (s, i) => s + i.quantity).toInt()} ခု',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                fontSize: 11.5, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),

                      // Total Amount
                      SizedBox(
                        width: 120,
                        child: Text(
                          '${currencyFmt.format(p.totalAmount)} Ks',
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),

                      // Paid Amount
                      SizedBox(
                        width: 110,
                        child: Text(
                          '${currencyFmt.format(p.paidAmount)} Ks',
                          textAlign: TextAlign.right,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.success,
                          ),
                        ),
                      ),

                      // Payment Status Badge
                      SizedBox(
                        width: 120,
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: statusColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Text(
                              p.paymentStatus.burmeseLabel,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: statusColor,
                              ),
                            ),
                          ),
                        ),
                      ),

                      // View Detail Button
                      SizedBox(
                        width: 60,
                        child: IconButton(
                          icon: const Icon(Icons.arrow_forward_ios_rounded,
                              size: 14, color: AppColors.primary),
                          onPressed: () => showDialog<void>(
                            context: context,
                            builder: (_) => PurchaseDetailDialog(
                              purchaseId: p.id,
                              initialPurchase: p,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  // ── 2. Purchased Products Table View ──────────────────────────────
  Widget _buildProductsView(
    List<PurchasedProductBreakdownItem> rows,
    NumberFormat currencyFmt,
  ) {
    if (rows.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 60),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          children: [
            Icon(Icons.inventory_2_outlined,
                size: 48, color: AppColors.textMuted.withValues(alpha: 0.4)),
            const SizedBox(height: 12),
            Text(
              'စစ်ထုတ်ချက်နှင့် ကိုက်ညီသော ဝယ်ယူထားသည့် ပစ္စည်း မရှိပါ',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'ရက်စွဲ၊ ဆိုင်ခွဲ သို့မဟုတ် Category/Origin filter ကို ပြောင်းကြည့်ပါ',
              style: TextStyle(color: AppColors.textMuted, fontSize: 12),
            ),
          ],
        ),
      );
    }

    final totalCost = rows.fold(0.0, (s, r) => s + r.totalCost);

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.surfaceVariant,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(13)),
              border: Border(bottom: BorderSide(color: AppColors.border)),
            ),
            child: const Row(
              children: [
                Expanded(
                  flex: 3,
                  child: Text('ပစ္စည်းအမည် (PRODUCT)',
                      style:
                          TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                ),
                Expanded(
                  flex: 2,
                  child: Text('ကဏ္ဍ / မူရင်း (CATEGORY)',
                      style:
                          TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                ),
                SizedBox(
                  width: 120,
                  child: Text('ဝယ်ယူအရေ (QTY)',
                      textAlign: TextAlign.center,
                      style:
                          TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                ),
                SizedBox(
                  width: 95,
                  child: Text('ဘောက်ချာ',
                      textAlign: TextAlign.center,
                      style:
                          TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                ),
                SizedBox(
                  width: 120,
                  child: Text('ပျမ်းမျှ ဝယ်ဈေး',
                      textAlign: TextAlign.right,
                      style:
                          TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                ),
                SizedBox(
                  width: 135,
                  child: Text('စုစုပေါင်း ဝယ်ငွေ (Ks)',
                      textAlign: TextAlign.right,
                      style:
                          TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                ),
                SizedBox(
                  width: 85,
                  child: Text('ဝေစု %',
                      textAlign: TextAlign.right,
                      style:
                          TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: rows.length,
            separatorBuilder: (_, __) =>
                Divider(height: 1, thickness: 1, color: AppColors.border),
            itemBuilder: (context, index) {
              final p = rows[index];
              final qtyStr = p.isKgItem
                  ? '${MockProduct.formatQty(p.totalQuantity)} Kg'
                  : '${MockProduct.formatQty(p.totalQuantity)} ခု';
              final sharePct =
                  totalCost > 0 ? (p.totalCost / totalCost) * 100 : 0.0;

              return Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            p.productName,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textPrimary,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (p.sku.isNotEmpty)
                            Text(
                              'SKU: ${p.sku}',
                              style: TextStyle(
                                  fontSize: 10.5, color: AppColors.textMuted),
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
                          if (p.categoryLabel.isNotEmpty)
                            Text(
                              p.subcategoryLabel.isNotEmpty
                                  ? '${p.categoryLabel} · ${p.subcategoryLabel}'
                                  : p.categoryLabel,
                              style: TextStyle(
                                  fontSize: 11.5,
                                  color: AppColors.textSecondary),
                            ),
                          if (p.originLabel.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppColors.surfaceVariant,
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(color: AppColors.border),
                              ),
                              child: Text(
                                p.originLabel,
                                style: TextStyle(
                                    fontSize: 10,
                                    color: AppColors.textSecondary),
                              ),
                            ),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: 120,
                      child: Column(
                        children: [
                          Text(
                            qtyStr,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          if (p.totalApproxQty > 0)
                            Text(
                              '(~${p.totalApproxQty} ခု)',
                              style: TextStyle(
                                  fontSize: 10, color: AppColors.textMuted),
                            ),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: 95,
                      child: Text(
                        '${p.voucherCount} စောင်',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 12, color: AppColors.textSecondary),
                      ),
                    ),
                    SizedBox(
                      width: 120,
                      child: Text(
                        '${currencyFmt.format(p.avgUnitCost.round())} Ks',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                            fontSize: 12, color: AppColors.textSecondary),
                      ),
                    ),
                    SizedBox(
                      width: 135,
                      child: Text(
                        '${currencyFmt.format(p.totalCost)} Ks',
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 85,
                      child: Text(
                        '${sharePct.toStringAsFixed(1)}%',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                            fontSize: 12, color: AppColors.textSecondary),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.navRailBg,
              borderRadius:
                  const BorderRadius.vertical(bottom: Radius.circular(13)),
              border: Border(top: BorderSide(color: AppColors.border)),
            ),
            child: Row(
              children: [
                Text(
                  'စုစုပေါင်း ပစ္စည်း ${rows.length} မျိုး',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textMuted,
                  ),
                ),
                const Spacer(),
                Text(
                  'စုစုပေါင်း ဝယ်ယူငွေ: ${currencyFmt.format(totalCost)} Ks',
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w900,
                    color: AppColors.primary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
