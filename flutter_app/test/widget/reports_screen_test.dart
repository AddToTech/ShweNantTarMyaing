import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepyoe/core/theme/app_theme.dart';
import 'package:sitepyoe/data/repositories/branch_repository.dart';
import 'package:sitepyoe/ui/features/inventory/view_models/inventory_notifier.dart';
import 'package:sitepyoe/ui/features/reports/view_models/reports_notifier.dart';
import 'package:sitepyoe/ui/features/reports/views/reports_screen.dart';

class _StubBranchesNotifier extends BranchesNotifier {
  @override
  Map<String, String> build() => const {'branch_a': 'NorthDagon'};
}

void main() {
  testWidgets('ReportsScreen renders only the 4 active tabs and hides Valuation & Credit Ledger',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    const emptyData = ReportsDashboardData(
      filter: ReportsFilterState(),
      salesSummary: SalesSummary(
        grossRevenue: 0,
        totalCost: 0,
        grossProfit: 0,
        grossMargin: 0,
        orderCount: 0,
        unitsCount: 0,
        averageOrderValue: 0,
      ),
      categorySummaries: [],
      wastageSummary: WastageReportSummary(
        totalLoss: 0,
        totalQuantity: 0,
        lossByReason: {},
      ),
      operatingExpense: 0,
      payrollDisbursedCount: 0,
      netProfit: 0,
      netMargin: 0,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          branchesProvider.overrideWith(() => _StubBranchesNotifier()),
          reportsDataProvider.overrideWithValue(emptyData),
          lowStockAlertProvider.overrideWith((ref, branchId) => const []),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const ReportsScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Overview (ခြုံငုံသုံးသပ်ချက်)'), findsOneWidget);
    expect(find.text('Sales (အရောင်းမှတ်တမ်း)'), findsOneWidget);
    expect(find.text('Purchases (အဝယ်စာရင်း)'), findsOneWidget);
    expect(find.text('Stock Balance (ပစ္စည်းလက်ကျန်စာရင်း)'), findsOneWidget);

    expect(find.text('Product-wise (ပစ္စည်းအလိုက်)'), findsNothing);
    expect(find.text('Valuation (ကုန်ပစ္စည်းတန်ဖိုး)'), findsNothing);
    expect(find.text('Credit Ledger (အကြွေးစာရင်း)'), findsNothing);

    final tabBar = tester.widget<TabBar>(find.byType(TabBar));
    expect(tabBar.tabs.length, 4);
  });
}
