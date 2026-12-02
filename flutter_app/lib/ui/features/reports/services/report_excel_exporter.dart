import 'dart:io';
import 'package:excel/excel.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../../../core/utils/app_toast.dart';
import '../../../../data/mock/mock_products.dart' show kBranches;
import '../../../../domain/models/sale_transaction.dart';
import '../../purchases/view_models/purchase_notifier.dart';
import '../view_models/report_product_breakdown.dart';
import '../view_models/sales_transactions_report_notifier.dart';
import '../view_models/stock_balance_report_notifier.dart';

typedef ExcelFileSharer = Future<void> Function(
  String fileName,
  Uint8List bytes,
  String title,
);

/// Builds and exports real `.xlsx` Excel workbooks for Sales & Purchases reports.
class ReportExcelExporter {
  ReportExcelExporter._();

  static final CellStyle _titleStyle = CellStyle(
    bold: true,
    fontSize: 13,
    fontColorHex: ExcelColor.fromHexString('#1B5E20'),
  );

  static final CellStyle _headerStyle = CellStyle(
    bold: true,
    fontColorHex: ExcelColor.white,
    backgroundColorHex: ExcelColor.fromHexString('#1E6B43'),
    horizontalAlign: HorizontalAlign.Center,
  );

  static final CellStyle _totalStyle = CellStyle(
    bold: true,
    backgroundColorHex: ExcelColor.fromHexString('#E8F5E9'),
  );

  static String _paymentLabel(PaymentMethodType method) => switch (method) {
        PaymentMethodType.cash => 'Cash (ငွေသား)',
        PaymentMethodType.kpay => 'KPay',
        PaymentMethodType.wavePay => 'WavePay',
        PaymentMethodType.mobileBanking => 'Mobile Banking',
        PaymentMethodType.credit => 'Other',
      };

  static void _styleRow(Sheet sheet, int rowIndex, int colCount, CellStyle style) {
    for (var col = 0; col < colCount; col++) {
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: col, rowIndex: rowIndex))
          .cellStyle = style;
    }
  }

  /// Builds `.xlsx` bytes for Sales Report (includes both By Voucher & By Product sheets).
  static Uint8List buildSalesExcelBytes({
    required SalesTransactionsReportData reportData,
    required List<SoldProductBreakdownItem> productRows,
    required bool byProductFirst,
    DateTime? exportedAt,
  }) {
    final excel = Excel.createExcel();
    final now = exportedAt ?? DateTime.now();
    final dateTimeFmt = DateFormat('yyyy-MM-dd HH:mm');

    const voucherSheetName = 'Sales By Voucher';
    const productSheetName = 'Sales By Product';
    final defaultSheet = excel.getDefaultSheet() ?? 'Sheet1';
    final firstName = byProductFirst ? productSheetName : voucherSheetName;
    excel.rename(defaultSheet, firstName);

    void populateVouchersSheet(Sheet sheet) {
      sheet.appendRow([TextCellValue('ရွှေနံ့သာမြိုင် (SitePyoe) — အရောင်းအစီရင်ခံစာ (By Voucher)')]);
      sheet.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0)).cellStyle = _titleStyle;
      sheet.appendRow([TextCellValue('Exported At: ${dateTimeFmt.format(now)}')]);
      sheet.appendRow([TextCellValue('')]);

      final headers = [
        TextCellValue('ဘောက်ချာအမှတ် (Voucher)'),
        TextCellValue('ရက်စွဲ/အချိန် (Date)'),
        TextCellValue('ဆိုင်ခွဲ (Branch)'),
        TextCellValue('ငွေကိုင် (Cashier)'),
        TextCellValue('ပစ္စည်းအရေ (Items)'),
        TextCellValue('ငွေချေမှု (Payment)'),
        TextCellValue('ကျသင့်ငွေခွဲ (Subtotal Ks)'),
        TextCellValue('လျှော့ငွေ (Discount Ks)'),
        TextCellValue('စုစုပေါင်း (Total Ks)'),
      ];
      sheet.appendRow(headers);
      _styleRow(sheet, 3, headers.length, _headerStyle);

      double totalSubtotal = 0;
      double totalDiscount = 0;
      double totalGrand = 0;
      var totalItemCount = 0;

      for (final t in reportData.transactions) {
        final itemCount = t.items.fold<int>(0, (s, i) => s + i.quantity);
        totalItemCount += itemCount;
        totalSubtotal += t.subtotal;
        totalDiscount += t.discountAmount;
        totalGrand += t.totalAmount;

        sheet.appendRow([
          TextCellValue(t.receiptNo),
          TextCellValue(dateTimeFmt.format(t.createdAt)),
          TextCellValue(t.branchName),
          TextCellValue(t.cashierName),
          IntCellValue(itemCount),
          TextCellValue(_paymentLabel(t.paymentMethod)),
          DoubleCellValue(t.subtotal),
          DoubleCellValue(t.discountAmount),
          DoubleCellValue(t.totalAmount),
        ]);
      }

      final totalRowIdx = 4 + reportData.transactions.length;
      sheet.appendRow([
        TextCellValue('စုစုပေါင်း (${reportData.transactions.length} စောင်)'),
        TextCellValue(''),
        TextCellValue(''),
        TextCellValue(''),
        IntCellValue(totalItemCount),
        TextCellValue(''),
        DoubleCellValue(totalSubtotal),
        DoubleCellValue(totalDiscount),
        DoubleCellValue(totalGrand),
      ]);
      _styleRow(sheet, totalRowIdx, headers.length, _totalStyle);
    }

    void populateProductsSheet(Sheet sheet) {
      sheet.appendRow([TextCellValue('ရွှေနံ့သာမြိုင် (SitePyoe) — အရောင်းအစီရင်ခံစာ (By Product)')]);
      sheet.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0)).cellStyle = _titleStyle;
      sheet.appendRow([TextCellValue('Exported At: ${dateTimeFmt.format(now)}')]);
      sheet.appendRow([TextCellValue('')]);

      final headers = [
        TextCellValue('ပစ္စည်းအမည် (Product)'),
        TextCellValue('SKU'),
        TextCellValue('ကဏ္ဍ (Category)'),
        TextCellValue('Subcategory'),
        TextCellValue('မူရင်း (Origin)'),
        TextCellValue('ရောင်းရအရေ (Qty)'),
        TextCellValue('Unit'),
        TextCellValue('ခန့်မှန်း (Approx Pcs)'),
        TextCellValue('ဘောက်ချာ (Vouchers)'),
        TextCellValue('ပျမ်းမျှဈေး (Avg Price Ks)'),
        TextCellValue('အရင်း (Cost Ks)'),
        TextCellValue('ရငွေ (Revenue Ks)'),
        TextCellValue('အမြတ် (Profit Ks)'),
      ];
      sheet.appendRow(headers);
      _styleRow(sheet, 3, headers.length, _headerStyle);

      double sumCost = 0;
      double sumRevenue = 0;

      for (final item in productRows) {
        sumCost += item.totalCost;
        sumRevenue += item.totalRevenue;

        sheet.appendRow([
          TextCellValue(item.productName),
          TextCellValue(item.sku),
          TextCellValue(item.categoryLabel),
          TextCellValue(item.subcategoryLabel),
          TextCellValue(item.originLabel),
          DoubleCellValue(item.totalQuantity),
          TextCellValue(item.isKgItem ? 'Kg' : 'Pcs'),
          IntCellValue(item.totalApproxQty),
          IntCellValue(item.voucherCount),
          DoubleCellValue(double.parse(item.avgUnitPrice.toStringAsFixed(2))),
          DoubleCellValue(item.totalCost),
          DoubleCellValue(item.totalRevenue),
          DoubleCellValue(item.totalProfit),
        ]);
      }

      final totalRowIdx = 4 + productRows.length;
      sheet.appendRow([
        TextCellValue('စုစုပေါင်း (${productRows.length} မျိုး)'),
        TextCellValue(''),
        TextCellValue(''),
        TextCellValue(''),
        TextCellValue(''),
        TextCellValue(''),
        TextCellValue(''),
        TextCellValue(''),
        TextCellValue(''),
        TextCellValue(''),
        DoubleCellValue(sumCost),
        DoubleCellValue(sumRevenue),
        DoubleCellValue(sumRevenue - sumCost),
      ]);
      _styleRow(sheet, totalRowIdx, headers.length, _totalStyle);
    }

    if (byProductFirst) {
      populateProductsSheet(excel[productSheetName]);
      populateVouchersSheet(excel[voucherSheetName]);
    } else {
      populateVouchersSheet(excel[voucherSheetName]);
      populateProductsSheet(excel[productSheetName]);
    }

    final encoded = excel.encode();
    return Uint8List.fromList(encoded ?? const []);
  }

  /// Builds `.xlsx` bytes for Purchases Report (includes both By Voucher & By Product sheets).
  static Uint8List buildPurchasesExcelBytes({
    required List<Purchase> purchases,
    required List<PurchasedProductBreakdownItem> productRows,
    required bool byProductFirst,
    DateTime? exportedAt,
  }) {
    final excel = Excel.createExcel();
    final now = exportedAt ?? DateTime.now();
    final dateFmt = DateFormat('yyyy-MM-dd');
    final dateTimeFmt = DateFormat('yyyy-MM-dd HH:mm');

    const voucherSheetName = 'Purchases By Voucher';
    const productSheetName = 'Purchases By Product';
    final defaultSheet = excel.getDefaultSheet() ?? 'Sheet1';
    final firstName = byProductFirst ? productSheetName : voucherSheetName;
    excel.rename(defaultSheet, firstName);

    void populateVouchersSheet(Sheet sheet) {
      sheet.appendRow([TextCellValue('ရွှေနံ့သာမြိုင် (SitePyoe) — အဝယ်စာရင်း အစီရင်ခံစာ (By Voucher)')]);
      sheet.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0)).cellStyle = _titleStyle;
      sheet.appendRow([TextCellValue('Exported At: ${dateTimeFmt.format(now)}')]);
      sheet.appendRow([TextCellValue('')]);

      final headers = [
        TextCellValue('ဘောင်ချာနံပါတ် (Voucher)'),
        TextCellValue('ရက်စွဲ (Date)'),
        TextCellValue('ကုန်သည် (Vendor)'),
        TextCellValue('ဆိုင်ခွဲ (Branch)'),
        TextCellValue('ပစ္စည်းအမျိုးအစား (Items)'),
        TextCellValue('လျှော့ငွေ (Discount Ks)'),
        TextCellValue('စုစုပေါင်း ဝယ်ငွေ (Total Ks)'),
        TextCellValue('မှတ်ချက် (Notes)'),
      ];
      sheet.appendRow(headers);
      _styleRow(sheet, 3, headers.length, _headerStyle);

      double sumDiscount = 0;
      double sumTotal = 0;

      for (final pur in purchases) {
        sumDiscount += pur.discount;
        sumTotal += pur.totalAmount;
        final branchName = kBranches[pur.branchId] ?? pur.branchId;

        sheet.appendRow([
          TextCellValue(pur.purchaseNo),
          TextCellValue(dateFmt.format(pur.purchaseDate)),
          TextCellValue(pur.vendorName ?? '—'),
          TextCellValue(branchName),
          IntCellValue(pur.items.length),
          DoubleCellValue(pur.discount),
          DoubleCellValue(pur.totalAmount),
          TextCellValue(pur.notes ?? ''),
        ]);
      }

      final totalRowIdx = 4 + purchases.length;
      sheet.appendRow([
        TextCellValue('စုစုပေါင်း (${purchases.length} ဘောင်ချာ)'),
        TextCellValue(''),
        TextCellValue(''),
        TextCellValue(''),
        TextCellValue(''),
        DoubleCellValue(sumDiscount),
        DoubleCellValue(sumTotal),
        TextCellValue(''),
      ]);
      _styleRow(sheet, totalRowIdx, headers.length, _totalStyle);
    }

    void populateProductsSheet(Sheet sheet) {
      sheet.appendRow([TextCellValue('ရွှေနံ့သာမြိုင် (SitePyoe) — အဝယ်စာရင်း အစီရင်ခံစာ (By Product)')]);
      sheet.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0)).cellStyle = _titleStyle;
      sheet.appendRow([TextCellValue('Exported At: ${dateTimeFmt.format(now)}')]);
      sheet.appendRow([TextCellValue('')]);

      final headers = [
        TextCellValue('ပစ္စည်းအမည် (Product)'),
        TextCellValue('SKU'),
        TextCellValue('ကဏ္ဍ (Category)'),
        TextCellValue('Subcategory'),
        TextCellValue('မူရင်း (Origin)'),
        TextCellValue('ဝယ်ယူအရေ (Qty)'),
        TextCellValue('Unit'),
        TextCellValue('ခန့်မှန်း (Approx Pcs)'),
        TextCellValue('ဘောက်ချာ (Vouchers)'),
        TextCellValue('ပျမ်းမျှ ဝယ်ဈေး (Avg Cost Ks)'),
        TextCellValue('စုစုပေါင်း ဝယ်ငွေ (Total Cost Ks)'),
        TextCellValue('ဝေစု (Share %)'),
      ];
      sheet.appendRow(headers);
      _styleRow(sheet, 3, headers.length, _headerStyle);

      final sumCost = productRows.fold(0.0, (s, e) => s + e.totalCost);

      for (final item in productRows) {
        final share = sumCost > 0 ? (item.totalCost / sumCost) * 100 : 0.0;
        sheet.appendRow([
          TextCellValue(item.productName),
          TextCellValue(item.sku),
          TextCellValue(item.categoryLabel),
          TextCellValue(item.subcategoryLabel),
          TextCellValue(item.originLabel),
          DoubleCellValue(item.totalQuantity),
          TextCellValue(item.isKgItem ? 'Kg' : 'Pcs'),
          IntCellValue(item.totalApproxQty),
          IntCellValue(item.voucherCount),
          DoubleCellValue(double.parse(item.avgUnitCost.toStringAsFixed(2))),
          DoubleCellValue(item.totalCost),
          DoubleCellValue(double.parse(share.toStringAsFixed(1))),
        ]);
      }

      final totalRowIdx = 4 + productRows.length;
      sheet.appendRow([
        TextCellValue('စုစုပေါင်း (${productRows.length} မျိုး)'),
        TextCellValue(''),
        TextCellValue(''),
        TextCellValue(''),
        TextCellValue(''),
        TextCellValue(''),
        TextCellValue(''),
        TextCellValue(''),
        TextCellValue(''),
        TextCellValue(''),
        DoubleCellValue(sumCost),
        DoubleCellValue(sumCost > 0 ? 100.0 : 0.0),
      ]);
      _styleRow(sheet, totalRowIdx, headers.length, _totalStyle);
    }

    if (byProductFirst) {
      populateProductsSheet(excel[productSheetName]);
      populateVouchersSheet(excel[voucherSheetName]);
    } else {
      populateVouchersSheet(excel[voucherSheetName]);
      populateProductsSheet(excel[productSheetName]);
    }

    final encoded = excel.encode();
    return Uint8List.fromList(encoded ?? const []);
  }

  /// Builds `.xlsx` bytes for Stock Balance Report (per-branch + total quantities).
  static Uint8List buildStockBalanceExcelBytes({
    required StockBalanceSummary summary,
    DateTime? exportedAt,
  }) {
    final excel = Excel.createExcel();
    final now = exportedAt ?? DateTime.now();
    final dateTimeFmt = DateFormat('yyyy-MM-dd HH:mm');

    const sheetName = 'Stock Balance';
    final defaultSheet = excel.getDefaultSheet() ?? 'Sheet1';
    excel.rename(defaultSheet, sheetName);
    final sheet = excel[sheetName];

    final branchEntries = summary.selectedBranchId == 'all'
        ? summary.branches.entries.toList()
        : summary.branches.entries
            .where((e) => e.key == summary.selectedBranchId)
            .toList();

    final balanceDateLabel = summary.asOfDate != null
        ? '${DateFormat('yyyy-MM-dd').format(summary.asOfDate!)} (နေ့ကုန် 23:59 အထိ)'
        : 'ယနေ့ (Live Stock)';

    sheet.appendRow([TextCellValue('ရွှေနံ့သာမြိုင် (SitePyoe) — ပစ္စည်းလက်ကျန်စာရင်း (Stock Balance)')]);
    sheet.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0)).cellStyle = _titleStyle;
    sheet.appendRow([
      TextCellValue('Balance Date: $balanceDateLabel  |  Exported At: ${dateTimeFmt.format(now)}'),
    ]);
    sheet.appendRow([TextCellValue('')]);

    final headers = <CellValue>[
      TextCellValue('ပစ္စည်းအမည် (Product)'),
      TextCellValue('SKU'),
      TextCellValue('ကဏ္ဍ (Category)'),
      TextCellValue('Subcategory'),
      TextCellValue('မူရင်း (Origin)'),
      for (final b in branchEntries) TextCellValue(b.value),
      TextCellValue('စုစုပေါင်း လက်ကျန် (Total)'),
      TextCellValue('Unit'),
      TextCellValue('ခန့်မှန်း (Approx Pcs)'),
      TextCellValue('Min Alert'),
      TextCellValue('အခြေအနေ (Status)'),
      TextCellValue('ဝယ်ဈေး (Cost Ks)'),
      TextCellValue('ရောင်းဈေး (Sale Ks)'),
    ];
    sheet.appendRow(headers);
    _styleRow(sheet, 3, headers.length, _headerStyle);

    for (final item in summary.items) {
      final p = item.product;
      final statusStr = switch (item.health) {
        StockItemHealth.inStock => 'ပုံမှန် (In Stock)',
        StockItemHealth.lowStock => 'လက်ကျန်နည်း (Low)',
        StockItemHealth.outOfStock => 'ပစ္စည်းပြတ် (Out)',
      };
      sheet.appendRow([
        TextCellValue(p.name),
        TextCellValue(p.sku),
        TextCellValue(item.categoryLabel),
        TextCellValue(p.subcategory),
        TextCellValue(item.originLabel),
        for (final b in branchEntries) DoubleCellValue(item.branchStocks[b.key] ?? 0.0),
        DoubleCellValue(item.displayStock),
        TextCellValue(p.isKgProduct ? 'Kg' : 'Pcs'),
        IntCellValue(item.displayApproxQty),
        IntCellValue(p.minStock),
        TextCellValue(statusStr),
        DoubleCellValue(p.costPrice),
        DoubleCellValue(p.salePrice),
      ]);
    }

    final totalRowIdx = 4 + summary.items.length;
    sheet.appendRow([
      TextCellValue('စုစုပေါင်း (${summary.totalSkus} မျိုး)'),
      TextCellValue(''),
      TextCellValue(''),
      TextCellValue(''),
      TextCellValue(''),
      for (var i = 0; i < branchEntries.length; i++) TextCellValue(''),
      TextCellValue(
        '${summary.totalPieceUnits.round()} Pcs / ${summary.totalKgWeight.toStringAsFixed(2)} Kg',
      ),
      TextCellValue(''),
      TextCellValue(''),
      TextCellValue(''),
      TextCellValue(''),
      TextCellValue(''),
      TextCellValue(''),
    ]);
    _styleRow(sheet, totalRowIdx, headers.length, _totalStyle);

    final encoded = excel.encode();
    return Uint8List.fromList(encoded ?? const []);
  }

  static Future<void> exportStockBalanceReport({
    required StockBalanceSummary summary,
    ExcelFileSharer? sharer,
  }) async {
    if (summary.items.isEmpty) {
      AppToast.showInfo('Export လုပ်ရန် ပစ္စည်းလက်ကျန်စာရင်း မရှိသေးပါ');
      return;
    }
    try {
      final stamp = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
      final asOfPart = summary.asOfDate != null
          ? 'AsOf_${DateFormat('yyyy-MM-dd').format(summary.asOfDate!)}_'
          : '';
      final fileName = 'SitePyoe_Stock_Balance_${asOfPart}report_$stamp.xlsx';
      final bytes = buildStockBalanceExcelBytes(summary: summary);
      await (sharer ?? _defaultShareBytes)(
        fileName,
        bytes,
        'SitePyoe Stock Balance Report (${summary.asOfDate != null ? DateFormat('yyyy-MM-dd').format(summary.asOfDate!) : stamp})',
      );
      AppToast.showSuccess('Excel ဖိုင်ထုတ်ပြီးပါပြီ ($fileName)');
    } catch (e) {
      AppToast.showError('Excel Export မအောင်မြင်ပါ: $e');
    }
  }

  static const MethodChannel _exportChannel =
      MethodChannel('com.sitepyoe/file_export');

  static Future<void> _defaultShareBytes(
    String fileName,
    Uint8List bytes,
    String title,
  ) async {
    if (!kIsWeb && Platform.isAndroid) {
      await _exportChannel.invokeMethod<String>('exportAndShareExcel', {
        'fileName': fileName,
        'bytes': bytes,
        'title': title,
      });
      return;
    }

    if (kIsWeb) {
      throw UnsupportedError('Excel export is only supported on Android/Desktop builds');
    }

    final dir = await getDownloadsDirectory() ?? await getTemporaryDirectory();
    final filePath = p.join(dir.path, fileName);
    final file = File(filePath);
    await file.writeAsBytes(bytes, flush: true);
  }

  static Future<void> exportSalesReport({
    required SalesTransactionsReportData reportData,
    required List<SoldProductBreakdownItem> productRows,
    required bool byProductFirst,
    ExcelFileSharer? sharer,
  }) async {
    if (reportData.transactions.isEmpty && productRows.isEmpty) {
      AppToast.showInfo('Export လုပ်ရန် အရောင်းစာရင်း မရှိသေးပါ');
      return;
    }
    try {
      final stamp = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
      final fileName = 'SitePyoe_Sales_Report_$stamp.xlsx';
      final bytes = buildSalesExcelBytes(
        reportData: reportData,
        productRows: productRows,
        byProductFirst: byProductFirst,
      );
      await (sharer ?? _defaultShareBytes)(
        fileName,
        bytes,
        'SitePyoe Sales Report ($stamp)',
      );
      AppToast.showSuccess('Excel ဖိုင်ထုတ်ပြီးပါပြီ ($fileName)');
    } catch (e) {
      AppToast.showError('Excel Export မအောင်မြင်ပါ: $e');
    }
  }

  static Future<void> exportPurchasesReport({
    required List<Purchase> purchases,
    required List<PurchasedProductBreakdownItem> productRows,
    required bool byProductFirst,
    ExcelFileSharer? sharer,
  }) async {
    if (purchases.isEmpty && productRows.isEmpty) {
      AppToast.showInfo('Export လုပ်ရန် အဝယ်စာရင်း မရှိသေးပါ');
      return;
    }
    try {
      final stamp = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
      final fileName = 'SitePyoe_Purchases_Report_$stamp.xlsx';
      final bytes = buildPurchasesExcelBytes(
        purchases: purchases,
        productRows: productRows,
        byProductFirst: byProductFirst,
      );
      await (sharer ?? _defaultShareBytes)(
        fileName,
        bytes,
        'SitePyoe Purchases Report ($stamp)',
      );
      AppToast.showSuccess('Excel ဖိုင်ထုတ်ပြီးပါပြီ ($fileName)');
    } catch (e) {
      AppToast.showError('Excel Export မအောင်မြင်ပါ: $e');
    }
  }
}
