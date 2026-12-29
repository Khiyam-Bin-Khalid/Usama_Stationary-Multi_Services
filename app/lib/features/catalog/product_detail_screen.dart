import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/format.dart';
import '../../core/providers.dart';
import '../../core/responsive.dart';
import '../../core/roles.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/status_style.dart';
import '../../data/models/product.dart';
import '../../widgets/ledger.dart';
import '../../widgets/cart_message.dart';
import '../../widgets/product_image.dart';
import '../cart_checkout/shop_cart_provider.dart';
import 'catalog_screen.dart';

final productDetailProvider = FutureProvider.autoDispose.family<Product, String>((ref, id) => ref.watch(productApiProvider).get(id));

/// Product page: one card with a large image beside the name, SKU, category,
/// price, stock status and description, and a box to choose a quantity and buy.
class ProductDetailScreen extends ConsumerStatefulWidget {
  final String productId;
  const ProductDetailScreen({super.key, required this.productId});

  @override
  ConsumerState<ProductDetailScreen> createState() => _ProductDetailScreenState();
}

class _ProductDetailScreenState extends ConsumerState<ProductDetailScreen> {
  int _quantity = 1;

  @override
  Widget build(BuildContext context) {
    final productAsync = ref.watch(productDetailProvider(widget.productId));
    final promos = ref.watch(activePromotionsProvider).valueOrNull ?? const [];

    return productAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Could not load product: $e')),
      data: (product) {
        final inCart = ref.watch(shopCartProvider).where((i) => i.product.id == product.id).fold<num>(0, (s, i) => s + i.quantity);
        final maxQty = product.isMadeToOrder ? 999 : product.currentStock - inCart.toInt();
        final canBuy = product.isSellable && product.isAvailableOnline && maxQty > 0;
        final onDeal = productOnDeal(product, promos);

        final image = AspectRatio(
          aspectRatio: 1,
          child: ProductImage(imageUrl: product.imageUrl, width: double.infinity, height: double.infinity),
        );
        final info = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                StatusBadge(label: ProductCategory.label(product.category), tone: StatusTone.info),
                if (onDeal) const StatusBadge(label: 'Deal', tone: StatusTone.danger, solid: true),
                if (product.isMadeToOrder)
                  const StatusBadge(label: 'Made to order', tone: StatusTone.info)
                else if (product.isOutOfStock)
                  const StatusBadge(label: 'Out of stock', tone: StatusTone.danger)
                else if (product.isLowStock)
                  StatusBadge(label: 'Only ${product.currentStock} left', tone: StatusTone.danger)
                else
                  const StatusBadge(label: 'In stock', tone: StatusTone.success),
              ],
            ),
            const SizedBox(height: 16),
            Text(product.name, style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontSize: context.isPhone ? 24 : 32, height: 1.2, fontWeight: FontWeight.w500)),
            const SizedBox(height: 4),
            Text('SKU ${product.sku}${product.barcode != null ? ' · Barcode ${product.barcode}' : ''}', style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 16),
            Text(formatCurrency(product.price), style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: AppColors.primaryDark)),
            Text('per ${product.unit}', style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 24),
            if (product.description != null && product.description!.isNotEmpty) ...[
              Text('Description', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              Text(product.description!),
              const SizedBox(height: 24),
            ],
            if (canBuy)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Expanded(child: Text('Quantity')),
                        _QuantityStepper(quantity: _quantity, max: maxQty, onChanged: (q) => setState(() => _quantity = q)),
                      ],
                    ),
                    const SizedBox(height: 16),
                    RuledTotal(label: 'Subtotal', value: formatCurrency(product.price * _quantity)),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: () {
                        final added = _quantity;
                        final notifier = ref.read(shopCartProvider.notifier);
                        notifier.add(product);
                        if (added > 1) notifier.setQuantity(product.id, inCart + added);
                        // Start over at 1: less stock is left to add now.
                        setState(() => _quantity = 1);
                        showAddedToCart(context, '$added × ${product.name}');
                      },
                      icon: const Icon(Icons.add_shopping_cart_outlined, size: 18),
                      label: const Text('Add to cart'),
                    ),
                  ],
                ),
              )
            else if (inCart > 0 && product.isSellable)
              const Text('All available stock is already in your cart', style: TextStyle(color: AppColors.textSecondary))
            else
              const Text('This product is currently unavailable for online ordering', style: TextStyle(color: AppColors.accentRed)),
          ],
        );

        return SingleChildScrollView(
          child: ResponsiveContainer(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextButton.icon(onPressed: () => context.go('/shop/products'), icon: const Icon(Icons.arrow_back, size: 18), label: const Text('All products')),
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: EdgeInsets.all(context.isPhone ? 16 : 24),
                  decoration: BoxDecoration(
                    color: AppColors.surface, // same as the product cards
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: context.isPhone
                      ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [image, const SizedBox(height: 20), info])
                      : Row(
                          children: [
                            Expanded(child: image),
                            SizedBox(width: context.isDesktop ? 40 : 24),
                            Expanded(child: info),
                          ],
                        ),
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _QuantityStepper extends StatelessWidget {
  final int quantity;
  final int max;
  final ValueChanged<int> onChanged;
  const _QuantityStepper({required this.quantity, required this.max, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.border)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'One fewer',
            icon: const Icon(Icons.remove, size: 18),
            onPressed: quantity > 1 ? () => onChanged(quantity - 1) : null,
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 32),
            child: Text('$quantity', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
          ),
          IconButton(
            tooltip: 'One more',
            icon: const Icon(Icons.add, size: 18),
            onPressed: quantity < max ? () => onChanged(quantity + 1) : null,
          ),
        ],
      ),
    );
  }
}
