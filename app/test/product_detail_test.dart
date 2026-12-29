import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:usama_book_depot/core/theme/app_theme.dart';
import 'package:usama_book_depot/data/models/product.dart';
import 'package:usama_book_depot/features/cart_checkout/shop_cart_provider.dart';
import 'package:usama_book_depot/features/catalog/catalog_screen.dart';
import 'package:usama_book_depot/features/catalog/product_detail_screen.dart';

void main() {
  const register = Product(
    id: 'a', name: 'Register', sku: 'STN-1', category: 'stationery', unit: 'pcs', price: 250, costPrice: 0,
    currentStock: 3, reorderThreshold: 0, isMadeToOrder: false, isAvailableOnline: true, isActive: true,
  );

  for (final size in const [Size(390, 1000), Size(700, 1000), Size(1366, 900)]) {
    testWidgets('the subtotal follows the quantity, and stock is never exceeded (${size.width.toInt()} px)', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final container = ProviderContainer(overrides: [
        productDetailProvider.overrideWith((ref, id) async => register),
        activePromotionsProvider.overrideWith((ref) async => []),
      ]);
      addTearDown(container.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: AppTheme.light, home: const Scaffold(body: ProductDetailScreen(productId: 'a'))),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('One more'));
      await tester.pump();
      expect(find.text('Rs. 500'), findsOneWidget);
      await tester.tap(find.text('Add to cart'));
      await tester.pumpAndSettle();
      expect(find.text('2 × Register added to cart'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.textContaining('added to cart'), findsNothing); // goes away by itself
      await tester.tap(find.text('Add to cart'));
      await tester.pumpAndSettle();

      expect(container.read(shopCartProvider).single.quantity, 3); // all the stock, no more
      expect(find.text('All available stock is already in your cart'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
