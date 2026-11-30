import 'package:flutter_test/flutter_test.dart';
import 'package:sitepyoe/core/db/drift/app_database.dart';
import 'package:sitepyoe/core/network/api_client.dart';
import 'package:sitepyoe/core/services/auth_service.dart';
import 'package:sitepyoe/data/repositories/report_repository.dart';
import 'package:sitepyoe/data/repositories/sale_repository.dart';
import 'package:sitepyoe/data/repositories/wastage_repository.dart';
import 'package:sitepyoe/domain/models/sale_transaction.dart';
import 'package:sitepyoe/ui/features/wastage/view_models/wastage_notifier.dart';

class _SpyApiClient extends ApiClient {
  _SpyApiClient() : super(authService: AuthService());

  String? lastEndpoint;
  Map<String, dynamic>? lastBody;
  Map<String, dynamic>? lastQueryParams;
  dynamic nextPostResponse;
  dynamic nextGetResponse;

  @override
  Future<dynamic> post(
    String endpoint, {
    dynamic body,
    Map<String, dynamic>? queryParams,
    Map<String, String>? headers,
    bool suppressErrorToast = false,
  }) async {
    lastEndpoint = endpoint;
    lastBody = body is Map<String, dynamic> ? Map<String, dynamic>.from(body) : null;
    lastQueryParams = queryParams != null ? Map<String, dynamic>.from(queryParams) : null;
    if (nextPostResponse != null) return nextPostResponse;
    // Simulate backend behavior: parse clientCreatedAt via DateTime.parse (UTC when 'Z')
    // and return TIMESTAMPTZ as ISO-8601 UTC string in sold_at.
    final createdStr = lastBody?['clientCreatedAt']?.toString() ?? '';
    final parsed = DateTime.parse(createdStr).toUtc();
    return {
      'receipt_no': 'SP-20261130-0001',
      'branch_id': lastBody?['branchId'],
      'cashier_name': lastBody?['cashierName'],
      'subtotal': lastBody?['subtotal'],
      'discount_amount': lastBody?['discountAmount'],
      'total_amount': lastBody?['totalAmount'],
      'payment_method': lastBody?['paymentMethod'],
      'tendered_amount': lastBody?['tenderedAmount'],
      'change_amount': lastBody?['changeAmount'],
      'sold_at': parsed.toIso8601String(),
      'items': lastBody?['items'] ?? [],
    };
  }

  @override
  Future<dynamic> get(
    String endpoint, {
    Map<String, dynamic>? queryParams,
    Map<String, String>? headers,
    bool suppressErrorToast = false,
  }) async {
    lastEndpoint = endpoint;
    lastQueryParams = queryParams != null ? Map<String, dynamic>.from(queryParams) : null;
    return nextGetResponse ?? [];
  }
}

class _FakeDatabase extends Fake implements AppDatabase {
  @override
  Future<List<PendingSale>> getUnsyncedSales() async => [];
}

void main() {
  group('API UTC timestamp serialization & local round-trip', () {
    test('SaleRepository.createSale sends clientCreatedAt in UTC (Z) and avoids double timezone shift', () async {
      final spyClient = _SpyApiClient();
      final repo = SaleRepository(apiClient: spyClient, db: _FakeDatabase());

      final before = DateTime.now();
      final tx = await repo.createSale(
        branchId: 'branch_a',
        branchName: 'North Dagon',
        cashierName: 'POL (Admin)',
        items: const [
          SaleTransactionItem(
            productId: 'p1',
            productName: 'Test',
            quantity: 1,
            unitPrice: 5000,
            lineTotal: 5000,
          ),
        ],
        subtotal: 5000,
        paymentMethod: PaymentMethodType.cash,
        tenderedAmount: 5000,
      );
      final after = DateTime.now();

      final sentTimestamp = spyClient.lastBody?['clientCreatedAt'] as String?;
      expect(sentTimestamp, isNotNull);
      expect(sentTimestamp!.endsWith('Z'), isTrue,
          reason: 'clientCreatedAt must include Z so UTC Node.js backend does not misinterpret local time as UTC');

      final parsedSent = DateTime.parse(sentTimestamp);
      expect(parsedSent.isUtc, isTrue);

      // Local transaction createdAt must stay within [before, after] (no +06:30 offset drift)
      expect(tx.createdAt.isUtc, isFalse);
      expect(
        tx.createdAt.millisecondsSinceEpoch,
        inInclusiveRange(
          before.millisecondsSinceEpoch - 1000,
          after.millisecondsSinceEpoch + 1000,
        ),
      );
    });

    test('SaleRepository.saleFromMap converts UTC sold_at directly to local DateTime', () {
      // Simulate server storing 09:21 UTC (which is 15:51 in +06:30 Myanmar time)
      const utcSoldAt = '2026-11-30T09:21:00.000Z';
      final expectedLocal = DateTime.utc(2026, 11, 30, 9, 21).toLocal();

      final tx = SaleRepository.saleFromMap({
        'receipt_no': 'SP-20261130-0001',
        'branch_id': 'branch_a',
        'sold_at': utcSoldAt,
        'total_amount': 5000,
        'items': const [],
      });

      expect(tx.createdAt, equals(expectedLocal));
      expect(tx.createdAt.isUtc, isFalse);
    });

    test('SaleRepository.getSales sends startDate and endDate queryParams in UTC', () async {
      final spyClient = _SpyApiClient();
      final repo = SaleRepository(apiClient: spyClient, db: _FakeDatabase());

      final start = DateTime(2026, 11, 30, 0, 0);
      final end = DateTime(2026, 11, 30, 23, 59, 59);
      await repo.getSales(branchId: 'branch_a', startDate: start, endDate: end);

      expect(spyClient.lastEndpoint, '/sales');
      final sentStart = spyClient.lastQueryParams?['startDate'] as String?;
      final sentEnd = spyClient.lastQueryParams?['endDate'] as String?;
      expect(sentStart, equals(start.toUtc().toIso8601String()));
      expect(sentEnd, equals(end.toUtc().toIso8601String()));
      expect(sentStart!.endsWith('Z'), isTrue);
      expect(sentEnd!.endsWith('Z'), isTrue);
    });

    test('WastageRepository.recordWastage sends createdAt in UTC (Z)', () async {
      final spyClient = _SpyApiClient();
      spyClient.nextPostResponse = <String, dynamic>{
        'log_uuid': 'w-1',
        'branch_id': 'branch_a',
        'product_id': 'p1',
        'product_name': 'Plant',
        'quantity': 1,
        'unit_cost': 1000,
        'total_loss': 1000,
        'reason': 'mortality',
        'created_at': DateTime.now().toUtc().toIso8601String(),
      };
      final repo = WastageRepository(apiClient: spyClient, db: _FakeDatabase());

      await repo.recordWastage(
        branchId: 'branch_a',
        branchName: 'North Dagon',
        productId: 'p1',
        productName: 'Plant',
        quantity: 1,
        unitCost: 1000,
        reason: WastageReasonOption.deadWithered,
      );

      final sentCreatedAt = spyClient.lastBody?['createdAt'] as String?;
      expect(sentCreatedAt, isNotNull);
      expect(sentCreatedAt!.endsWith('Z'), isTrue);
    });

    test('ReportRepository sends sales-summary and expenses date filters in UTC', () async {
      final spyClient = _SpyApiClient();
      spyClient.nextGetResponse = <String, dynamic>{};
      final repo = ReportRepository(apiClient: spyClient);

      final start = DateTime(2026, 11, 30, 0, 0);
      final end = DateTime(2026, 11, 30, 23, 59, 59);

      await repo.getSalesSummary(branchId: 'branch_a', startDate: start, endDate: end);
      expect(spyClient.lastQueryParams?['startDate'], equals(start.toUtc().toIso8601String()));
      expect(spyClient.lastQueryParams?['endDate'], equals(end.toUtc().toIso8601String()));

      await repo.getExpensesReport(branchId: 'branch_a', startDate: start, endDate: end);
      expect(spyClient.lastQueryParams?['startDate'], equals(start.toUtc().toIso8601String()));
      expect(spyClient.lastQueryParams?['endDate'], equals(end.toUtc().toIso8601String()));
    });
  });
}
