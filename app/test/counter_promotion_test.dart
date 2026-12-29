import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart' hide Column;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:usama_book_depot/core/providers.dart';
import 'package:usama_book_depot/core/roles.dart';
import 'package:usama_book_depot/data/local/app_database.dart';
import 'package:usama_book_depot/data/models/cart_item.dart';
import 'package:usama_book_depot/data/models/product.dart';
import 'package:usama_book_depot/data/models/promotion.dart';
import 'package:usama_book_depot/data/remote/api_client.dart';
import 'package:usama_book_depot/data/remote/sale_api.dart';
import 'package:usama_book_depot/data/remote/token_storage.dart';
import 'package:usama_book_depot/data/repositories/pos_repository.dart';
import 'package:usama_book_depot/features/pos/pos_products_provider.dart';
import 'package:usama_book_depot/features/pos/pos_screen.dart';
import 'package:usama_book_depot/features/reports/records_providers.dart';

import 'support/sqlite.dart';

final now = DateTime(2026, 12, 28, 12);

Product product(String id, double price, {String category = 'stationery'}) => Product(
      id: id, name: id, sku: id, category: category, unit: 'pcs', price: price, costPrice: 0,
      currentStock: 50, reorderThreshold: 5, isMadeToOrder: false, isAvailableOnline: true, isActive: true,
    );

Promotion deal(String id, String type, double value, {List<String> categories = const [], List<String> products = const [], DateTime? end}) => Promotion(
      id: id, name: id, discountType: type, discountValue: value, categories: categories, productIds: products,
      startDate: now.subtract(const Duration(days: 1)), endDate: end ?? now.add(const Duration(days: 1)),
    );

void main() {
  useSystemSqlite();

  final cart = [CartItem(product: product('pen', 33.33), quantity: 3), CartItem(product: product('ball', 500, category: 'sports'), quantity: 1)];

  test('the deal that saves most is applied, only to the lines it covers', () {
    final applied = bestPromotion(cart, [
      deal('a', 'percent', 10, categories: ['stationery']),
      deal('b', 'flat', 40, products: ['ball']),
      deal('expired', 'percent', 90, categories: ['sports'], end: now.subtract(const Duration(hours: 1))),
    ], at: now);
    expect(applied.promotion!.id, 'b');
    expect(applied.lineDiscounts, [0, 40]);
  });

  test('discounts are rounded per line and never exceed the price', () {
    expect(bestPromotion(cart, [deal('a', 'percent', 10, categories: ['stationery'])], at: now).total, 10.0);
    expect(bestPromotion(cart, [deal('a', 'flat', 9999, products: ['ball'])], at: now).total, 500);
    expect(bestPromotion(cart, [], at: now).promotion, isNull);
  });

  test('an offline sale keeps the discount in the queue, the records and the total', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.replaceProducts([
      for (final item in cart)
        productCompanionFromJson({
          '_id': item.product.id, 'name': item.product.name, 'sku': item.product.sku, 'category': item.product.category,
          'price': item.product.price, 'currentStock': 50,
        }),
    ]);
    final applied = bestPromotion(cart, [deal('b', 'flat', 40, products: ['ball'])], at: now);
    final repo = PosRepository(db: db, saleApi: SaleApi(ApiClient(TokenStorage())), isOffline: () => true);
    await repo.recordSale(items: cart, paymentMethod: 'cash', promotion: applied);

    final queued = (await db.unsyncedSales()).single;
    expect(queued.promotionId, 'b');
    expect(queued.total, closeTo(559.99, 0.001));
    final local = (await db.localSalesInRange(DateTime(2020), DateTime(2100))).single;
    expect(local.total, closeTo(559.99, 0.001));
    expect(local.discountTotal, 40);
    final record = buildStockRecord([local], []).firstWhere((r) => r.name == 'ball');
    expect(record.soldValue, 460);
  });

  test('online, the total shown to the customer is sent for the server to check', () async {
    final client = ApiClient(TokenStorage());
    Map<String, dynamic>? sent;
    client.dio.interceptors
      ..clear()
      ..add(InterceptorsWrapper(onRequest: (o, h) {
        sent = jsonDecode(jsonEncode(o.data)) as Map<String, dynamic>;
        h.resolve(Response(requestOptions: o, statusCode: 201, data: <String, dynamic>{}));
      }));
    final applied = bestPromotion(cart, [deal('b', 'flat', 40, products: ['ball'])], at: now);
    await PosRepository(db: null, saleApi: SaleApi(client)).recordSale(items: cart, paymentMethod: 'cash', promotion: applied);
    expect(sent!['expectedTotal'], closeTo(559.99, 0.001));
  });

  test('switched-off deals in the cache are not offered', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    PromotionsCacheCompanion row(String id, bool active) => PromotionsCacheCompanion.insert(
          id: id, name: id, discountType: 'percent', discountValue: 10, categoriesJson: 'stationery,sports',
          productsJson: const Value('p1,p2'), isActive: Value(active), startDate: now, endDate: now,
        );
    await db.replacePromotions([row('on', true), row('off', false)]);
    final deals = await db.watchPromotions().first;
    expect(deals.map((d) => d.id), ['on']);
    expect(deals.single.categories, ['stationery', 'sports']);
    expect(deals.single.productIds, ['p1', 'p2']);
  });

  for (final size in const [Size(390, 740), Size(1280, 800)]) {
    testWidgets('the cart shows the deal, discount and total to pay at ${size.width.toInt()} px', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final today = DateTime.now();
      final running = Promotion(
        id: 'd', name: 'Winter deal', discountType: 'percent', discountValue: 10, categories: const ['stationery'],
        startDate: today.subtract(const Duration(days: 1)), endDate: today.add(const Duration(days: 1)),
      );
      await tester.pumpWidget(ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(null),
          authRepositoryProvider.overrideWith((ref) => throw UnimplementedError()),
          currentShiftProvider.overrideWith((ref) => null),
          posProductsStreamProvider.overrideWith((ref) => Stream.value([product('Register', 200)])),
          posPromotionsProvider.overrideWith((ref) => Stream.value([running])),
        ],
        child: const MaterialApp(home: Scaffold(body: PosScreen())),
      ));
      await tester.tap(find.text('New sale'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rs. 200').first);
      await tester.pumpAndSettle();
      expect(find.text('Winter deal'), findsOneWidget);
      expect(find.text('−Rs. 20'), findsOneWidget);
      expect(find.text('Complete sale · Rs. 180'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  test('admins can open staff accounts but not manage them; staff can do neither', () {
    expect(Permissions.canAccessPath(UserRole.admin, '/admin/staff'), isTrue);
    expect(Permissions.manageAccounts(UserRole.admin), isFalse);
    expect(Permissions.canAccessPath(UserRole.staff, '/admin/staff'), isFalse);
  });
}
