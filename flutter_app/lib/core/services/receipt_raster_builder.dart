import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:intl/intl.dart';

import '../../data/mock/mock_products.dart';
import '../../domain/models/sale_transaction.dart';
import '../../ui/features/hr_payroll/models/payroll.dart';

/// Renders thermal receipts and payslips via Flutter's Canvas/TextPainter
/// so Burmese Unicode text prints crisply on ESC/POS thermal printers
/// (e.g. Xprinter XP-80T 80mm / 58mm) using banded `GS v 0` raster bitmaps.
class ReceiptRasterBuilder {
  const ReceiptRasterBuilder();

  static const int widthMm80 = 576; // 72 bytes/row @ 203 dpi
  static const int widthMm58 = 384; // 48 bytes/row @ 203 dpi
  static const int defaultMaxBandHeight = 200;

  static final NumberFormat _numFmt = NumberFormat('#,##0', 'en_US');

  /// Pure byte encoder: converts straight RGBA pixels ([width] x [height])
  /// into banded ESC/POS `GS v 0` monochrome raster commands.
  ///
  /// Uses a generous luminance threshold against white paper so thin
  /// anti-aliased Burmese glyph strokes print darkly and crisply.
  static List<int> encodeRgbaToEscPosRaster({
    required Uint8List rgba,
    required int width,
    required int height,
    int maxBandHeight = defaultMaxBandHeight,
    int luminanceThreshold = 185,
    bool autoCut = true,
    bool openCashDrawer = false,
  }) {
    if (width <= 0 || height <= 0 || rgba.length < width * height * 4) {
      return const [];
    }

    final safeBandHeight = maxBandHeight < 1 ? defaultMaxBandHeight : maxBandHeight;
    final bytesPerRow = (width + 7) ~/ 8;
    final xL = bytesPerRow & 0xFF;
    final xH = (bytesPerRow >> 8) & 0xFF;

    final buffer = BytesBuilder(copy: false);

    // ESC @ (Initialize printer & clear line buffer)
    buffer.add(const [0x1B, 0x40]);

    for (var startY = 0; startY < height; startY += safeBandHeight) {
      final bandHeight = (startY + safeBandHeight <= height)
          ? safeBandHeight
          : (height - startY);
      final yL = bandHeight & 0xFF;
      final yH = (bandHeight >> 8) & 0xFF;

      // GS v 0 m xL xH yL yH  (m = 0 normal mode)
      buffer.add([0x1D, 0x76, 0x30, 0x00, xL, xH, yL, yH]);

      final bandBytes = Uint8List(bytesPerRow * bandHeight);
      for (var row = 0; row < bandHeight; row++) {
        final y = startY + row;
        final rowByteOffset = row * bytesPerRow;
        final pixelRowOffset = y * width * 4;

        for (var x = 0; x < width; x++) {
          final pIdx = pixelRowOffset + (x * 4);
          final r = rgba[pIdx];
          final g = rgba[pIdx + 1];
          final b = rgba[pIdx + 2];
          final a = rgba[pIdx + 3];

          // Composite pixel over opaque white thermal paper
          final lum = (0.299 * r) + (0.587 * g) + (0.114 * b);
          final lumOnWhite =
              ((lum * a) + (255.0 * (255 - a))) / 255.0;

          if (lumOnWhite < luminanceThreshold) {
            bandBytes[rowByteOffset + (x >> 3)] |= 0x80 >> (x & 7);
          }
        }
      }
      buffer.add(bandBytes);
    }

    // ESC d 4 (Feed 4 lines past the cutter/tear bar)
    buffer.add(const [0x1B, 0x64, 0x04]);

    if (autoCut) {
      // GS V 66 0 (Feed and partial cut — supported on Xprinter XP-80T)
      buffer.add(const [0x1D, 0x56, 0x42, 0x00]);
    }

    if (openCashDrawer) {
      // ESC p 0 25 250 (Pulse 24V cash drawer kick on pin 2)
      buffer.add(const [0x1B, 0x70, 0x00, 0x19, 0xFA]);
    }

    return buffer.toBytes();
  }

  /// Build raster ESC/POS bytes for a POS Sale Transaction receipt.
  Future<List<int>> buildSaleReceiptBytes({
    required SaleTransaction transaction,
    int widthPx = widthMm80,
    bool autoCut = true,
    bool openCashDrawer = false,
  }) async {
    final doc = _RasterDocument(widthPx: widthPx);

    // Header
    doc.addCenteredText(
      'ရွှေနံ့သာမြိုင်',
      fontSize: doc.isWide ? 32 : 25,
      bold: true,
      spaceAfter: 4,
    );
    doc.addCenteredText(
      'ပျိုးဥယျာဉ်နှင့် စိုက်ပျိုးရေးစင်တာ',
      fontSize: doc.isWide ? 20 : 16,
      spaceAfter: 4,
    );
    doc.addCenteredText(
      'ဆိုင်ခွဲ - ${transaction.branchName}',
      fontSize: doc.isWide ? 19 : 15,
      spaceAfter: 10,
    );
    doc.addDivider();

    // Receipt metadata
    final dtStr = DateFormat('dd/MM/yyyy hh:mm a').format(transaction.createdAt);
    doc.addKeyValueRow(
      'ဘောက်ချာ: ${transaction.receiptNo}',
      dtStr,
      fontSize: doc.bodyFontSize,
    );
    doc.addKeyValueRow(
      'ငွေကိုင်: ${transaction.cashierName}',
      '',
      fontSize: doc.bodyFontSize,
    );
    if (transaction.customerName != null &&
        transaction.customerName!.trim().isNotEmpty) {
      final phone = (transaction.customerPhone != null &&
              transaction.customerPhone!.trim().isNotEmpty)
          ? ' (${transaction.customerPhone!.trim()})'
          : '';
      doc.addKeyValueRow(
        'ဝယ်ယူသူ: ${transaction.customerName!.trim()}$phone',
        '',
        fontSize: doc.bodyFontSize,
      );
    }
    doc.addDivider();

    // Items table header
    doc.addKeyValueRow(
      'ကုန်ပစ္စည်း (Item)',
      'သင့်ငွေ (Amount)',
      fontSize: doc.bodyFontSize,
      boldLeft: true,
      boldRight: true,
    );
    doc.addDashedDivider();

    for (final item in transaction.items) {
      final originTag =
          item.originType != null ? ' [${item.originType!.shortLabel}]' : '';
      doc.addWrappedText(
        '${item.productName}$originTag',
        fontSize: doc.bodyFontSize,
        bold: true,
        spaceAfter: 2,
      );

      final qtyLine = item.isKgItem
          ? '  ${MockProduct.formatQty(item.effectiveQuantity)} Kg × ${_numFmt.format(item.unitPrice)} Ks (~${item.approximateQty ?? item.quantity} ခုခန့်)'
          : '  ${item.quantity} × ${_numFmt.format(item.unitPrice)} Ks';
      doc.addKeyValueRow(
        qtyLine,
        '${_numFmt.format(item.lineTotal)} Ks',
        fontSize: doc.smallFontSize,
        boldRight: true,
        spaceAfter: item.discountPercent > 0 ? 1 : 6,
      );

      if (item.discountPercent > 0) {
        doc.addWrappedText(
          '  လျှော့ဈေး ${item.discountPercent.toStringAsFixed(0)}%',
          fontSize: doc.smallFontSize,
          spaceAfter: 6,
        );
      }
    }

    doc.addDivider();

    // Totals & payment
    doc.addKeyValueRow(
      'စုစုပေါင်း (Subtotal)',
      '${_numFmt.format(transaction.subtotal)} Ks',
      fontSize: doc.bodyFontSize,
    );
    if (transaction.discountAmount > 0) {
      doc.addKeyValueRow(
        'ဘောက်ချာ လျှော့ဈေး',
        '-${_numFmt.format(transaction.discountAmount)} Ks',
        fontSize: doc.bodyFontSize,
      );
    }
    doc.addSpace(4);
    doc.addKeyValueRow(
      'ကျသင့်ငွေ (TOTAL)',
      '${_numFmt.format(transaction.totalAmount)} Ks',
      fontSize: doc.isWide ? 26 : 21,
      boldLeft: true,
      boldRight: true,
      spaceAfter: 6,
    );
    doc.addDivider();

    doc.addKeyValueRow(
      'ငွေပေးချေမှု',
      transaction.paymentMethodLabel,
      fontSize: doc.bodyFontSize,
      boldRight: true,
    );
    if (transaction.isCash && transaction.tenderedAmount > 0) {
      doc.addKeyValueRow(
        'ပေးငွေ (Tendered)',
        '${_numFmt.format(transaction.tenderedAmount)} Ks',
        fontSize: doc.bodyFontSize,
      );
      doc.addKeyValueRow(
        'ပြန်အမ်းငွေ (Change)',
        '${_numFmt.format(transaction.changeAmount)} Ks',
        fontSize: doc.bodyFontSize,
        boldRight: true,
      );
    }
    if (transaction.referenceId != null &&
        transaction.referenceId!.trim().isNotEmpty) {
      doc.addKeyValueRow(
        'Ref ID',
        transaction.referenceId!.trim(),
        fontSize: doc.smallFontSize,
      );
    }
    if (transaction.notes != null && transaction.notes!.trim().isNotEmpty) {
      doc.addWrappedText(
        'မှတ်ချက်: ${transaction.notes!.trim()}',
        fontSize: doc.smallFontSize,
        spaceAfter: 4,
      );
    }

    doc.addDivider();
    doc.addCenteredText(
      'ဝယ်ယူအားပေးမှုအတွက် အထူးကျေးဇူးတင်ပါသည်',
      fontSize: doc.smallFontSize,
      bold: true,
      spaceAfter: 4,
    );
    doc.addCenteredText(
      'Thank you! Please come again.',
      fontSize: doc.smallFontSize,
      spaceAfter: 16,
    );

    return doc.renderToEscPos(
      autoCut: autoCut,
      openCashDrawer: openCashDrawer,
    );
  }

  /// Build raster ESC/POS bytes for an HR Salary Payslip.
  Future<List<int>> buildPayslipBytes({
    required Payroll payroll,
    required String branchName,
    int widthPx = widthMm80,
    bool autoCut = true,
  }) async {
    final doc = _RasterDocument(widthPx: widthPx);

    doc.addCenteredText(
      'ရွှေနံ့သာမြိုင်',
      fontSize: doc.isWide ? 32 : 25,
      bold: true,
      spaceAfter: 4,
    );
    doc.addCenteredText(
      'လစာပေးချေမှု ဘောက်ချာ (PAYSLIP)',
      fontSize: doc.bodyFontSize,
      bold: true,
      spaceAfter: 4,
    );
    doc.addCenteredText(
      'ဆိုင်ခွဲ - $branchName',
      fontSize: doc.smallFontSize,
      spaceAfter: 10,
    );
    doc.addDivider();

    final dateStr = DateFormat('dd/MM/yyyy').format(payroll.paymentDate);
    doc.addKeyValueRow('ဘောက်ချာ', payroll.id, fontSize: doc.bodyFontSize);
    doc.addKeyValueRow('ရက်စွဲ', dateStr, fontSize: doc.bodyFontSize);
    doc.addKeyValueRow('လစာလ', payroll.payrollPeriod, fontSize: doc.bodyFontSize);
    doc.addKeyValueRow(
      'ဝန်ထမ်း',
      '${payroll.employeeName} (${payroll.employeeRole})',
      fontSize: doc.bodyFontSize,
      boldRight: true,
    );
    doc.addDivider();

    doc.addKeyValueRow(
      'အခြေခံလစာ',
      '${_numFmt.format(payroll.basicSalary)} Ks',
      fontSize: doc.bodyFontSize,
    );
    if (payroll.bonusAmount > 0) {
      doc.addKeyValueRow(
        'ဆုကြေး (+)',
        '+${_numFmt.format(payroll.bonusAmount)} Ks',
        fontSize: doc.bodyFontSize,
      );
      if (payroll.bonusDescription != null &&
          payroll.bonusDescription!.trim().isNotEmpty) {
        doc.addWrappedText(
          '  (${payroll.bonusDescription!.trim()})',
          fontSize: doc.smallFontSize,
          spaceAfter: 4,
        );
      }
    }
    if (payroll.deductionAmount > 0) {
      doc.addKeyValueRow(
        'ဖြတ်တောက်ငွေ (-)',
        '-${_numFmt.format(payroll.deductionAmount)} Ks',
        fontSize: doc.bodyFontSize,
      );
      if (payroll.deductionDescription != null &&
          payroll.deductionDescription!.trim().isNotEmpty) {
        doc.addWrappedText(
          '  (${payroll.deductionDescription!.trim()})',
          fontSize: doc.smallFontSize,
          spaceAfter: 4,
        );
      }
    }

    doc.addDivider();
    doc.addKeyValueRow(
      'အသားတင်လစာ (NET)',
      '${_numFmt.format(payroll.netSalary)} Ks',
      fontSize: doc.isWide ? 25 : 20,
      boldLeft: true,
      boldRight: true,
      spaceAfter: 6,
    );
    doc.addDivider();

    doc.addKeyValueRow(
      'ပေးချေမှုနည်းလမ်း',
      payroll.paymentMethod.label,
      fontSize: doc.bodyFontSize,
    );
    if (payroll.paidByName != null && payroll.paidByName!.trim().isNotEmpty) {
      doc.addKeyValueRow(
        'ပေးချေသူ',
        payroll.paidByName!.trim(),
        fontSize: doc.bodyFontSize,
      );
    }
    if (payroll.notes != null && payroll.notes!.trim().isNotEmpty) {
      doc.addWrappedText(
        'မှတ်ချက်: ${payroll.notes!.trim()}',
        fontSize: doc.smallFontSize,
        spaceAfter: 6,
      );
    }

    doc.addDivider();
    doc.addSpace(22);
    doc.addCenteredText(
      '_______________________',
      fontSize: doc.smallFontSize,
      spaceAfter: 4,
    );
    doc.addCenteredText(
      'လက်ခံရရှိသူ လက်မှတ်',
      fontSize: doc.smallFontSize,
      spaceAfter: 16,
    );

    return doc.renderToEscPos(autoCut: autoCut, openCashDrawer: false);
  }

  /// Build a short test-print slip verifying connection, paper width, and Burmese rendering.
  Future<List<int>> buildTestPrintBytes({
    required String connectionSummary,
    required String paperLabel,
    int widthPx = widthMm80,
    bool autoCut = true,
  }) async {
    final doc = _RasterDocument(widthPx: widthPx);

    doc.addCenteredText(
      'ရွှေနံ့သာမြိုင် POS',
      fontSize: doc.isWide ? 30 : 24,
      bold: true,
      spaceAfter: 4,
    );
    doc.addCenteredText(
      'ပရင်တာ စမ်းသပ်ဘောက်ချာ (TEST PRINT)',
      fontSize: doc.bodyFontSize,
      bold: true,
      spaceAfter: 8,
    );
    doc.addDivider();

    final nowStr = DateFormat('dd/MM/yyyy hh:mm:ss a').format(DateTime.now());
    doc.addKeyValueRow('Paper Width', paperLabel, fontSize: doc.bodyFontSize);
    doc.addWrappedText(
      'Connection: $connectionSummary',
      fontSize: doc.smallFontSize,
      spaceAfter: 4,
    );
    doc.addKeyValueRow('Time', nowStr, fontSize: doc.smallFontSize);
    doc.addDivider();

    doc.addCenteredText(
      'မြန်မာစာ စမ်းသပ်ချက် — ကခဂဃင ၁၂၃၄၅',
      fontSize: doc.bodyFontSize,
      bold: true,
      spaceAfter: 4,
    );
    doc.addCenteredText(
      'Printer Connection OK — 100,000 Ks',
      fontSize: doc.smallFontSize,
      spaceAfter: 16,
    );

    return doc.renderToEscPos(autoCut: autoCut, openCashDrawer: false);
  }
}

class _RasterDocument {
  _RasterDocument({required this.widthPx})
      : isWide = widthPx >= 500,
        horizontalPadding = widthPx >= 500 ? 12.0 : 8.0;

  final int widthPx;
  final bool isWide;
  final double horizontalPadding;

  double get bodyFontSize => isWide ? 20.0 : 16.0;
  double get smallFontSize => isWide ? 18.0 : 14.0;
  double get _usableWidth => widthPx - (horizontalPadding * 2);

  final List<_DrawOp> _ops = [];
  final List<TextPainter> _painters = [];
  double _cursorY = 10.0;

  void addSpace(double height) {
    _cursorY += height;
  }

  void addCenteredText(
    String text, {
    required double fontSize,
    bool bold = false,
    double spaceAfter = 4,
  }) {
    final tp = _makePainter(
      text,
      fontSize: fontSize,
      bold: bold,
      align: TextAlign.center,
      maxWidth: _usableWidth,
    );
    final y = _cursorY;
    _ops.add((canvas) => tp.paint(canvas, Offset(horizontalPadding, y)));
    _cursorY += tp.height + spaceAfter;
  }

  void addWrappedText(
    String text, {
    required double fontSize,
    bool bold = false,
    double spaceAfter = 4,
  }) {
    final tp = _makePainter(
      text,
      fontSize: fontSize,
      bold: bold,
      align: TextAlign.left,
      maxWidth: _usableWidth,
    );
    final y = _cursorY;
    _ops.add((canvas) => tp.paint(canvas, Offset(horizontalPadding, y)));
    _cursorY += tp.height + spaceAfter;
  }

  void addKeyValueRow(
    String left,
    String right, {
    required double fontSize,
    bool boldLeft = false,
    bool boldRight = false,
    double spaceAfter = 4,
  }) {
    if (right.isEmpty) {
      addWrappedText(
        left,
        fontSize: fontSize,
        bold: boldLeft,
        spaceAfter: spaceAfter,
      );
      return;
    }

    final rightTp = _makePainter(
      right,
      fontSize: fontSize,
      bold: boldRight,
      align: TextAlign.right,
      maxWidth: _usableWidth * 0.48,
    );
    const gap = 10.0;
    final leftMaxWidth = (_usableWidth - rightTp.width - gap).clamp(60.0, _usableWidth);
    final leftTp = _makePainter(
      left,
      fontSize: fontSize,
      bold: boldLeft,
      align: TextAlign.left,
      maxWidth: leftMaxWidth,
    );

    final y = _cursorY;
    _ops.add((canvas) {
      leftTp.paint(canvas, Offset(horizontalPadding, y));
      rightTp.paint(
        canvas,
        Offset(widthPx - horizontalPadding - rightTp.width, y),
      );
    });
    final rowHeight =
        leftTp.height > rightTp.height ? leftTp.height : rightTp.height;
    _cursorY += rowHeight + spaceAfter;
  }

  void addDivider({double spaceAfter = 6}) {
    final y = _cursorY + 3;
    _ops.add((canvas) {
      final paint = Paint()
        ..color = const Color(0xFF000000)
        ..strokeWidth = 2.0;
      canvas.drawLine(
        Offset(horizontalPadding, y),
        Offset(widthPx - horizontalPadding, y),
        paint,
      );
    });
    _cursorY += 6 + spaceAfter;
  }

  void addDashedDivider({double spaceAfter = 6}) {
    final y = _cursorY + 3;
    _ops.add((canvas) {
      final paint = Paint()
        ..color = const Color(0xFF000000)
        ..strokeWidth = 1.5;
      var x = horizontalPadding;
      final endX = widthPx - horizontalPadding;
      while (x < endX) {
        final next = (x + 8).clamp(horizontalPadding, endX);
        canvas.drawLine(Offset(x, y), Offset(next, y), paint);
        x += 14;
      }
    });
    _cursorY += 6 + spaceAfter;
  }

  TextPainter _makePainter(
    String text, {
    required double fontSize,
    required bool bold,
    required TextAlign align,
    required double maxWidth,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: const Color(0xFF000000),
          fontSize: fontSize,
          height: 1.25,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
      textAlign: align,
      textDirection: ui.TextDirection.ltr,
    );
    tp.layout(minWidth: align == TextAlign.center ? maxWidth : 0, maxWidth: maxWidth);
    _painters.add(tp);
    return tp;
  }

  Future<List<int>> renderToEscPos({
    required bool autoCut,
    required bool openCashDrawer,
  }) async {
    final totalHeight = (_cursorY + 12).ceil();
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(
      recorder,
      ui.Rect.fromLTWH(0, 0, widthPx.toDouble(), totalHeight.toDouble()),
    );

    // Paint solid white background
    canvas.drawRect(
      ui.Rect.fromLTWH(0, 0, widthPx.toDouble(), totalHeight.toDouble()),
      Paint()..color = const Color(0xFFFFFFFF),
    );

    for (final op in _ops) {
      op(canvas);
    }

    final picture = recorder.endRecording();
    ui.Image? image;
    try {
      image = await picture.toImage(widthPx, totalHeight);
      final byteData = await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      if (byteData == null) return const [];

      return ReceiptRasterBuilder.encodeRgbaToEscPosRaster(
        rgba: byteData.buffer.asUint8List(),
        width: widthPx,
        height: totalHeight,
        autoCut: autoCut,
        openCashDrawer: openCashDrawer,
      );
    } finally {
      image?.dispose();
      picture.dispose();
      for (final p in _painters) {
        p.dispose();
      }
      _painters.clear();
    }
  }
}

typedef _DrawOp = void Function(ui.Canvas canvas);
