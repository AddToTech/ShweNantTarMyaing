import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_colors.dart';
import '../../pos/widgets/category_filter_bar.dart';
import '../view_models/report_product_breakdown.dart';

/// Shared 2-way view switcher ("By Voucher" vs "By Product") used in Sales & Purchases Reports.
class ReportViewModeBar extends StatelessWidget {
  const ReportViewModeBar({
    super.key,
    required this.isByProduct,
    required this.voucherCount,
    required this.productCount,
    required this.onSelectByProduct,
    this.onExportExcel,
    this.isExporting = false,
    this.padding = const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
  });

  final bool isByProduct;
  final int voucherCount;
  final int productCount;
  final ValueChanged<bool> onSelectByProduct;
  final VoidCallback? onExportExcel;
  final bool isExporting;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          _pill(
            icon: Icons.receipt_long_rounded,
            label: 'ဘောက်ချာအလိုက် (By Voucher) ($voucherCount)',
            selected: !isByProduct,
            onTap: () => onSelectByProduct(false),
          ),
          const SizedBox(width: 8),
          _pill(
            icon: Icons.inventory_2_rounded,
            label: 'ပစ္စည်းအလိုက် (By Product) ($productCount)',
            selected: isByProduct,
            onTap: () => onSelectByProduct(true),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              isByProduct
                  ? 'ပစ္စည်း $productCount မျိုး တွေ့ရှိပါသည်'
                  : 'ဘောက်ချာ $voucherCount စောင် တွေ့ရှိပါသည်',
              textAlign: TextAlign.right,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: AppColors.textMuted, fontSize: 12),
            ),
          ),
          if (onExportExcel != null) ...[
            const SizedBox(width: 12),
            OutlinedButton.icon(
              onPressed: isExporting ? null : onExportExcel,
              icon: isExporting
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
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                minimumSize: const Size(0, 34),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _pill({
    required IconData icon,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.primary.withValues(alpha: 0.15)
              : AppColors.surfaceVariant,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 15,
              color: selected ? AppColors.primary : AppColors.textSecondary,
            ),
            const SizedBox(width: 7),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.bold : FontWeight.w600,
                color: selected ? AppColors.primary : AppColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shared POS-style Category -> Subcategory -> Plant Origin filter strip wired to a report product filter provider.
class ReportProductCategoryFilterBar extends ConsumerWidget {
  const ReportProductCategoryFilterBar({
    super.key,
    required this.filterProvider,
  });

  final NotifierProvider<ReportProductFilterNotifier, ReportProductFilterState>
      filterProvider;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(filterProvider);
    final notifier = ref.read(filterProvider.notifier);

    return CategoryFilterBar(
      selectedCategoryIdOverride: filter.selectedCategoryId,
      selectedCategoryOverride: filter.selectedCategory,
      selectedSubFilterOverride: filter.selectedSubFilter,
      selectedOriginFilterOverride: filter.selectedOriginFilter,
      onSelectCategoryItem: notifier.selectCategoryItem,
      onSelectSubFilter: notifier.selectSubFilter,
      onSelectOriginFilter: notifier.selectOriginFilter,
    );
  }
}
