import 'cart_item.dart';
import 'product.dart';

class Promotion {
  final String id;
  final String name;
  final String? description;
  final String discountType; // 'percent' | 'flat'
  final double discountValue;
  final List<String> categories;
  final List<String> productIds;
  final DateTime startDate;
  final DateTime endDate;

  const Promotion({
    required this.id,
    required this.name,
    this.description,
    required this.discountType,
    required this.discountValue,
    required this.categories,
    this.productIds = const [],
    required this.startDate,
    required this.endDate,
  });

  factory Promotion.fromJson(Map<String, dynamic> json) => Promotion(
        id: json['_id'] as String,
        name: json['name'] as String,
        description: json['description'] as String?,
        discountType: json['discountType'] as String,
        discountValue: (json['discountValue'] as num).toDouble(),
        categories: (json['categories'] as List? ?? []).map((e) => e as String).toList(),
        productIds: (json['products'] as List? ?? []).map((e) => e as String).toList(),
        startDate: DateTime.parse(json['startDate'] as String),
        endDate: DateTime.parse(json['endDate'] as String),
      );

  bool isRunningAt(DateTime at) => !at.isBefore(startDate) && !at.isAfter(endDate);

  bool covers(Product product) => productIds.contains(product.id) || categories.contains(product.category);

  /// Discount per unit; never more than the price itself.
  double discountFor(double price) {
    final discount = discountType == 'percent' ? price * discountValue / 100 : discountValue;
    return discount < price ? discount : price;
  }

  String get discountLabel => discountType == 'percent' ? '${discountValue.toStringAsFixed(0)}% off' : 'Rs. $discountValue off';
}

/// The deal applied to a counter sale and what it takes off each cart line.
class AppliedPromotion {
  final Promotion? promotion;
  final List<double> lineDiscounts;

  const AppliedPromotion(this.promotion, this.lineDiscounts);

  double get total => _round2(lineDiscounts.fold(0, (sum, d) => sum + d));
}

/// The running deal that saves the customer most; deals don't stack. Mirrors
/// backend/src/services/promotionService.js so the till can show the discount,
/// and give it while offline. The server checks the total on every online sale.
AppliedPromotion bestPromotion(List<CartItem> cart, List<Promotion> promotions, {DateTime? at}) {
  final now = at ?? DateTime.now();
  var best = AppliedPromotion(null, List.filled(cart.length, 0));
  final running = promotions.where((p) => p.isRunningAt(now)).toList()..sort((a, b) => a.id.compareTo(b.id));
  for (final promotion in running) {
    final applied = AppliedPromotion(promotion, [
      for (final item in cart)
        promotion.covers(item.product) ? _round2(promotion.discountFor(item.product.price) * item.quantity) : 0,
    ]);
    if (applied.total > best.total) best = applied;
  }
  return best;
}

double _round2(num value) => double.parse(value.toStringAsFixed(2));
