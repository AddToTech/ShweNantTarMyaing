import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepyoe/core/theme/app_theme.dart';
import 'package:sitepyoe/data/mock/mock_products.dart';
import 'package:sitepyoe/ui/features/pos/view_models/cart_notifier.dart';
import 'package:sitepyoe/ui/features/pos/widgets/payment_dialog.dart';

void main() {
  const sampleProduct = MockProduct(
    id: 'p-1',
    name: 'လိပ်ပြာသစ်ခွ',
    category: ProductCategory.plants,
    salePrice: 25000,
    costPrice: 15000,
    stock: 10,
  );

  testWidgets('PaymentDialog displays Cash and KPay / Wave only (no Credit) and calculates Quick Cash change',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(cartProvider.notifier).addItem(sampleProduct);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(body: PaymentDialog()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(PaymentDialog), findsOneWidget);
    expect(find.text('ငွေရှင်းလွှာ (Payment Checkout)'), findsOneWidget);
    expect(find.textContaining('TOTAL DUE'), findsOneWidget);
    expect(find.text('Cash (ငွေသား)'), findsOneWidget);
    expect(find.text('KPay / Wave'), findsOneWidget);
    expect(find.text('Credit (အကြွေး)'), findsNothing);

    // Quick Cash 100,000 Ks -> Change Due 75,000 Ks
    expect(find.textContaining('အတိအကျ'), findsOneWidget);
    await tester.tap(find.text('100,000 Ks'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Change Due (ပြန်အမ်းငွေ)'), findsOneWidget);
    expect(find.text('75,000 Ks'), findsOneWidget);
  });

  testWidgets('PaymentDialog switches cleanly to KPay / Wave without any Credit form',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(cartProvider.notifier).addItem(sampleProduct);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(body: PaymentDialog()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Credit (အကြွေး)'), findsNothing);
    expect(find.text('Customer Name (ဝယ်ယူသူအမည်) *'), findsNothing);

    // Switch to KPay / Wave tab
    await tester.tap(find.text('KPay / Wave'));
    await tester.pumpAndSettle();

    expect(find.text('KPay'), findsOneWidget);
    expect(find.text('WavePay'), findsOneWidget);
    expect(find.text('Mobile Banking'), findsOneWidget);
    expect(find.text('Transaction / Reference ID'), findsOneWidget);
  });
}
