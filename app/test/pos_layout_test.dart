import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:usama_book_depot/core/providers.dart';
import 'package:usama_book_depot/core/theme/app_theme.dart';
import 'package:usama_book_depot/data/models/product.dart';
import 'package:usama_book_depot/data/remote/api_client.dart';
import 'package:usama_book_depot/data/remote/token_storage.dart';
import 'package:usama_book_depot/features/pos/pos_products_provider.dart';
import 'package:usama_book_depot/features/pos/pos_screen.dart';

void main() {
  Product product(String id, String name, String sku, {bool made = false}) => Product(
        id: id, name: name, sku: sku, category: 'printing', unit: 'pcs', price: 700, costPrice: 0, currentStock: 3,
        reorderThreshold: 5, isMadeToOrder: made, isAvailableOnline: true, isActive: true,
      );

  for (final size in const [Size(360, 760), Size(390, 640), Size(600, 760), Size(800, 600), Size(1000, 700), Size(1366, 760), Size(1920, 1080)]) {
    for (final scale in const [1.0, 1.3]) {
      testWidgets('long names and codes fit the till at ${size.width.toInt()}×${size.height.toInt()}, text x$scale', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        final client = ApiClient(TokenStorage());
        client.dio.interceptors
          ..clear()
          ..add(InterceptorsWrapper(
            onRequest: (o, h) => h.resolve(Response(requestOptions: o, statusCode: 200, data: <String, dynamic>{'sales': []})),
          ));
        await tester.pumpWidget(ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(null),
            apiClientProvider.overrideWithValue(client),
            authRepositoryProvider.overrideWith((ref) => throw UnimplementedError()),
            currentShiftProvider.overrideWith((ref) => null),
            posPromotionsProvider.overrideWith((ref) => Stream.value([])),
            posProductsStreamProvider.overrideWith((ref) => Stream.value([
                  product('a', 'Custom photo frame with a long name', '3254879764938679', made: true),
                  product('b', 'Banner Printing (per sq. ft)', 'PRT-BANNER-001-EXTRA-LONG'),
                ])),
          ],
          child: MaterialApp(theme: AppTheme.light, home: const Scaffold(body: PosScreen())),
        ));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add sale')); // from the corner of today's box
        await tester.pumpAndSettle();
        expect(find.text('Search products'), findsOneWidget);
        expect(find.text('Made to order'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Rs. 700').first);
        await tester.pumpAndSettle();
        expect(find.textContaining('Complete sale'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
