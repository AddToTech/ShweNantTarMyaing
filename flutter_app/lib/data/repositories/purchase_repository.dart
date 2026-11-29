// lib/data/repositories/purchase_repository.dart

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/network/api_client.dart';
import '../../ui/features/purchases/view_models/purchase_notifier.dart';
import '../mock/mock_products.dart';

final purchaseRepositoryProvider = Provider<PurchaseRepository>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return PurchaseRepository(apiClient: apiClient);
});

class PurchaseRepository {
  final ApiClient _apiClient;

  PurchaseRepository({required ApiClient apiClient}) : _apiClient = apiClient;

  static double _parseDouble(dynamic val, {double fallback = 0.0}) {
    if (val is num) return val.toDouble();
    return double.tryParse(val?.toString() ?? '') ?? fallback;
  }

  static PurchasePaymentStatus _parsePaymentStatus(dynamic val) {
    final str = val?.toString().toLowerCase() ?? 'unpaid';
    if (str.contains('paid') && !str.contains('un')) return PurchasePaymentStatus.paid;
    if (str.contains('partial')) return PurchasePaymentStatus.partial;
    return PurchasePaymentStatus.unpaid;
  }

  static Purchase purchaseFromMap(Map<String, dynamic> map) {
    final itemsList = (map['items'] as List? ?? []).map((it) {
      final itemMap = it as Map<String, dynamic>;
      final qty = _parseDouble(itemMap['quantity'], fallback: 1.0);
      final cost = _parseDouble(itemMap['unit_cost'] ?? itemMap['unitCost']);
      final rawApprox = itemMap['approximate_qty'] ?? itemMap['approximateQty'];
      final approxQty = rawApprox is num
          ? rawApprox.toInt()
          : int.tryParse(rawApprox?.toString() ?? '');
      final unitMeasure = itemMap['unit_of_measure']?.toString();

      return PurchaseItem(
        productId: itemMap['product_id']?.toString() ?? '',
        productName: itemMap['product_name_snapshot']?.toString() ?? itemMap['product_name']?.toString() ?? '',
        quantity: qty,
        unitCost: cost,
        approximateQty: approxQty,
        unitOfMeasure: unitMeasure,
      );
    }).toList();

    return Purchase(
      id: map['id']?.toString() ?? '',
      purchaseNo: map['purchase_no']?.toString() ?? '',
      branchId: normalizeBranchId(
        map['branch_id']?.toString(),
        branchName: map['branch_name']?.toString(),
      ),
      vendorId: map['vendor_id']?.toString(),
      vendorName: map['vendor_name']?.toString(),
      purchaseDate: map['purchase_date'] != null ? DateTime.tryParse(map['purchase_date'].toString()) ?? DateTime.now() : DateTime.now(),
      items: itemsList,
      discount: _parseDouble(map['discount']),
      paidAmount: _parseDouble(map['paid_amount'] ?? map['paidAmount']),
      paymentStatus: _parsePaymentStatus(map['payment_status'] ?? map['paymentStatus']),
      notes: map['notes']?.toString(),
      createdBy: map['created_by_name']?.toString() ?? map['created_by']?.toString(),
      createdAt: map['created_at'] != null ? DateTime.tryParse(map['created_at'].toString()) ?? DateTime.now() : DateTime.now(),
    );
  }

  /// List purchases
  Future<List<Purchase>> getPurchases({
    String? branchId,
    String? vendorId,
    String? paymentStatus,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    try {
      final queryParams = <String, dynamic>{
        if (branchId != null && branchId.isNotEmpty) 'branchId': branchId,
        if (vendorId != null && vendorId.isNotEmpty) 'vendorId': vendorId,
        if (paymentStatus != null && paymentStatus.isNotEmpty) 'paymentStatus': paymentStatus,
        if (startDate != null) 'startDate': startDate.toIso8601String().split('T').first,
        if (endDate != null) 'endDate': endDate.toIso8601String().split('T').first,
      };

      final data = await _apiClient.get('/purchases', queryParams: queryParams);
      if (data is List) {
        return data.map((json) => purchaseFromMap(json as Map<String, dynamic>)).toList();
      }
    } catch (_) {}
    return const [];
  }

  /// Create purchase order (idempotent when [clientRequestId] is provided)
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
    final payload = {
      'branchId': resolveBranchUuid(branchId),
      'vendorId': vendorId,
      'purchaseDate': (purchaseDate ?? DateTime.now()).toIso8601String().split('T').first,
      'discount': discount,
      'paidAmount': paidAmount,
      'notes': notes,
      'autoApplyToInventory': autoApplyToInventory,
      if (clientRequestId != null && clientRequestId.trim().isNotEmpty)
        'clientRequestId': clientRequestId.trim(),
      'items': items.map((i) => {
        'productId': i.productId,
        'productName': i.productName,
        'quantity': i.quantity,
        if (i.approximateQty != null) 'approximateQty': i.approximateQty,
        'unitCost': i.unitCost,
      }).toList(),
    };

    final res = await _apiClient.post('/purchases', body: payload);
    return purchaseFromMap(res as Map<String, dynamic>);
  }

  /// Apply purchase items to inventory
  Future<void> confirmPurchase(String id) async {
    await _apiClient.post('/purchases/$id/confirm');
  }

  /// Record payment against purchase balance
  Future<void> recordPayment(String id, double paymentAmount) async {
    await _apiClient.patch('/purchases/$id/pay', body: {'paymentAmount': paymentAmount});
  }

  /// Delete/void a purchase order and revert stock in backend
  Future<void> deletePurchase(String id) async {
    await _apiClient.delete('/purchases/$id');
  }
}

