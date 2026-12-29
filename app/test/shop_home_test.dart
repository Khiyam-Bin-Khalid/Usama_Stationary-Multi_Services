import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:usama_book_depot/core/theme/app_theme.dart';
import 'package:usama_book_depot/data/models/product.dart';
import 'package:usama_book_depot/data/models/promotion.dart';
import 'package:usama_book_depot/features/catalog/catalog_screen.dart';

Product product(String id) => Product(
      id: id, name: 'Register $id', sku: id, category: 'stationery', unit: 'pcs', price: 250, costPrice: 0,
      currentStock: 50, reorderThreshold: 5, isMadeToOrder: false, isAvailableOnline: true, isActive: true,
    );

void main() {
  final deal = Promotion(
    id: 'd', name: 'Register deal', discountType: 'percent', discountValue: 10, categories: const [], productIds: const ['a'],
    startDate: DateTime(2020), endDate: DateTime(2100),
  );

  for (final size in const [Size(390, 1600), Size(1366, 1600)]) {
    testWidgets('product names and buttons fit, and only the product on deal is marked (${size.width.toInt()} px)', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          catalogProductsProvider.overrideWith((ref) async => [product('a'), product('b')]),
          activePromotionsProvider.overrideWith((ref) async => [deal]),
        ],
        child: MaterialApp(theme: AppTheme.light, home: const Scaffold(body: CatalogScreen())),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull); // no overflow
      expect(tester.getSize(find.text('Register a')).height, greaterThan(0));
      expect(find.text('Add to cart'), findsNWidgets(2));
      expect(find.text('Deal'), findsOneWidget);
      expect(find.text('10% off · selected products'), findsOneWidget);

      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text('Add to cart').first);
        await tester.pumpAndSettle();
      }
      expect(find.text('Register a added to cart'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('Register a added to cart'), findsNothing); // three taps, one message, gone by itself
    });
  }
}
