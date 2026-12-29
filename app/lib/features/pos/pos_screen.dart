import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/format.dart';
import '../../core/theme/app_colors.dart';
import '../../core/roles.dart';
import '../../core/theme/status_style.dart';
import '../../data/models/cart_item.dart';
import '../../data/models/product.dart';
import '../../data/models/promotion.dart';
import '../../data/models/sale.dart';
import '../../data/remote/api_client.dart';
import '../../data/repositories/pos_repository.dart';
import '../../data/repositories/sync_service.dart';
import '../../core/providers.dart';
import '../../widgets/day_summary.dart';
import '../../widgets/ledger.dart';
import '../../widgets/product_image.dart';
import 'pos_products_provider.dart';
import 'pos_cart_provider.dart';

/// Sales section: "Daily sale" (today's sold-out products, read-only —
/// staff see only their own, Admin/Super Admin see everyone's) and
/// "New sale" (the POS quick-sell flow — recording a sale here deducts
/// inventory stock immediately, spec §4.1).
class PosScreen extends StatelessWidget {
  /// Opens on "New sale" instead of "Daily sale".
  final bool startNewSale;
  const PosScreen({super.key, this.startNewSale = false});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      initialIndex: startNewSale ? 1 : 0,
      child: Column(
        children: [
          const _SalesTabs(),
          const Divider(),
          const Expanded(
            child: TabBarView(children: [_DailySaleTab(), _NewSaleTab()]),
          ),
        ],
      ),
    );
  }
}

/// The two sales screens as one switch; the open one is raised in white.
class _SalesTabs extends StatelessWidget {
  const _SalesTabs();

  @override
  Widget build(BuildContext context) {
    Widget tab(IconData icon, String label) => Tab(
          height: 40,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [Icon(icon, size: 18), const SizedBox(width: 8), Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis))],
          ),
        );
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 400),
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
          ),
          child: TabBar(
            dividerHeight: 0,
            indicatorSize: TabBarIndicatorSize.tab,
            splashBorderRadius: BorderRadius.circular(8),
            indicator: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.border),
            ),
            tabs: [tab(Icons.today_outlined, 'Daily sale'), tab(Icons.add_shopping_cart_outlined, 'New sale')],
          ),
        ),
      ),
    );
  }
}

/// Today's sales — tries the live API first; falls back to the local
/// [LocalSalesCache] when the device is offline so the tab never goes blank.
final _todaySalesProvider = FutureProvider.autoDispose<List<Sale>>((ref) async {
  final now = DateTime.now();
  final startOfDay = DateTime(now.year, now.month, now.day);
  final db = ref.read(appDatabaseProvider);
  final user = ref.read(authStateProvider).valueOrNull;

  // The device holds everyone's sales; staff still only see their own (spec §3.3).
  Future<List<Sale>> local() async {
    if (db == null) return const [];
    final sales = await db.localSalesInRange(startOfDay, now);
    return user?.role == UserRole.staff ? sales.where((s) => s.cashierId == user?.id).toList() : sales;
  }

  if (ref.read(syncServiceProvider)?.isOffline ?? false) return local();
  try {
    final sales = await ref.watch(saleApiProvider).listSales(from: startOfDay, to: now);
    // Sales still in the queue are on this device only.
    final known = {for (final s in sales) s.clientTxnId};
    return [...sales, ...(await local()).where((s) => s.pendingSync && !known.contains(s.clientTxnId))];
  } on ApiException catch (e) {
    if (!e.isServerDown || db == null) rethrow;
    return local();
  }
});

/// Flattened per-product view of today's sales — "which products sold out
/// today", not just invoice totals — so staff/admin can see it at a glance.
class _DailySaleTab extends ConsumerWidget {
  const _DailySaleTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final salesAsync = ref.watch(_todaySalesProvider);
    final role =
        ref.watch(authStateProvider).valueOrNull?.role ?? UserRole.staff;
    final showCashier = role != UserRole.staff;

    return RefreshIndicator(
      onRefresh: () async => ref.invalidate(_todaySalesProvider),
      child: salesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) =>
            Center(child: Text('Could not load today\'s sales: $e')),
        data: (sales) {
          final rows = <(Sale, SaleLineItem)>[
            for (final sale in sales)
              for (final item in sale.items) (sale, item),
          ]..sort((a, b) => b.$1.createdAt.compareTo(a.$1.createdAt));

          final totalRevenue = sales.fold<double>(0, (sum, s) => sum + s.total);
          final totalItems = rows.fold<double>(
            0,
            (sum, r) => sum + r.$2.quantity,
          );

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              DayBox(
                title: 'Today',
                subtitle: formatFullDay(DateTime.now()),
                onAddSale: () => DefaultTabController.of(context).animateTo(1),
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: Row(
                      children: [
                        Expanded(
                          child: StatBox(icon: Icons.payments_outlined, label: 'Revenue today', value: formatCurrency(totalRevenue)),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: StatBox(icon: Icons.shopping_bag_outlined, label: 'Items sold today', value: formatQuantity(totalItems)),
                        ),
                      ],
                    ),
                  ),
                  if (rows.isEmpty) ...[
                    const SizedBox(height: 16),
                    Text('No sales yet today', style: Theme.of(context).textTheme.bodySmall),
                  ],
                ],
              ),
              const SizedBox(height: 16),
              if (rows.isNotEmpty)
                Card(
                  color: AppColors.background,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text('Products sold', style: Theme.of(context).textTheme.titleMedium),
                      ),
                      for (final (sale, item) in rows) ...[
                        const Divider(),
                        ListTile(
                          leading: ProductImage(imageUrl: item.imageUrl, size: 40),
                          title: Text(
                            item.name,
                            style: const TextStyle(fontWeight: FontWeight.w500),
                          ),
                          subtitle: Text(
                            '${ProductCategory.label(item.category)} · ${item.quantity.toStringAsFixed(item.quantity == item.quantity.roundToDouble() ? 0 : 2)} × ${formatCurrency(item.unitPrice)}'
                            '${showCashier && sale.cashierName != null ? '\nSold by ${sale.cashierName}' : ''}',
                          ),
                          isThreeLine: showCashier && sale.cashierName != null,
                          trailing: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                formatCurrency(item.netTotal),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                formatTime(sale.createdAt),
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _NewSaleTab extends ConsumerStatefulWidget {
  const _NewSaleTab();

  @override
  ConsumerState<_NewSaleTab> createState() => _NewSaleTabState();
}

class _NewSaleTabState extends ConsumerState<_NewSaleTab> {
  String? _category;
  String _search = '';
  bool _checkingOut = false;

  Future<void> _checkout(String paymentMethod, AppliedPromotion promotion) async {
    final cart = ref.read(posCartProvider);
    if (cart.isEmpty) return;
    setState(() => _checkingOut = true);
    try {
      final cashier = ref.read(authStateProvider).valueOrNull;
      final result = await ref
          .read(posRepositoryProvider)
          .recordSale(
            items: cart,
            paymentMethod: paymentMethod,
            promotion: promotion,
            cashierId: cashier?.id,
            cashierName: cashier?.name,
          );
      ref.read(posCartProvider.notifier).clear();
      if (!mounted) return;
      ref.invalidate(currentShiftProvider);
      ref.invalidate(_todaySalesProvider);
      final online = result.outcome == SaleRecordOutcome.syncedOnline;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            online
                ? 'Sale recorded'
                : 'Offline — sale saved locally and will sync automatically',
          ),
          backgroundColor: online ? AppColors.success : AppColors.primaryOrange,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      // Prices or deals changed on the server: fetch them so the cart is right.
      if (e is ApiException && e.statusCode == 409) _refreshPrices();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not record sale: $e'),
          backgroundColor: AppColors.accentRed,
        ),
      );
    } finally {
      if (mounted) setState(() => _checkingOut = false);
    }
  }

  Future<void> _refreshPrices() async {
    final sync = ref.read(syncServiceProvider);
    if (sync == null) {
      ref.invalidate(posPromotionsProvider);
      ref.invalidate(posProductsStreamProvider);
    } else {
      await sync.syncNow();
    }
    final products = await ref.read(posProductsStreamProvider.future);
    if (mounted) ref.read(posCartProvider.notifier).refreshProducts(products);
  }

  @override
  Widget build(BuildContext context) {
    final productsAsync = ref.watch(posProductsStreamProvider);
    final cart = ref.watch(posCartProvider);
    final isWide = MediaQuery.of(context).size.width >= 900;
    // Shifts live on the server, so offline there's nothing to warn about.
    final isOffline = ref.watch(syncStatusProvider).valueOrNull == SyncStatus.offline;
    final shiftOpen = isOffline || ref.watch(currentShiftProvider).valueOrNull != null;

    final productPane = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!shiftOpen)
          Container(
            color: AppColors.tint(AppColors.primaryOrange),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                const Icon(
                  Icons.schedule_outlined,
                  size: 16,
                  color: AppColors.primaryDark,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'No shift open — open one so sales are tied to your cash drawer',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.primaryDark,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => context.go('/shift'),
                  child: const Text('Open shift'),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              TextField(
                decoration: const InputDecoration(
                  hintText: 'Search products',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (v) => setState(() => _search = v.toLowerCase()),
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    ChoiceChip(
                      label: const Text('All'),
                      selected: _category == null,
                      onSelected: (_) => setState(() => _category = null),
                    ),
                    const SizedBox(width: 8),
                    for (final c in ProductCategory.all) ...[
                      ChoiceChip(
                        label: Text(ProductCategory.label(c)),
                        selected: _category == c,
                        onSelected: (_) => setState(() => _category = c),
                      ),
                      const SizedBox(width: 8),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: productsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('Could not load products: $e')),
            data: (products) {
              final filtered = products.where((p) {
                if (!p.isSellable)
                  return false; // spec §4.1: out-of-stock hidden from quick-sell
                if (_category != null && p.category != _category) return false;
                if (_search.isNotEmpty &&
                    !p.name.toLowerCase().contains(_search))
                  return false;
                return true;
              }).toList();

              if (filtered.isEmpty)
                return const Center(child: Text('No products found'));

              return GridView.builder(
                padding: const EdgeInsets.all(12),
                gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 220,
                  // Grows with the device's text size, so tiles never overflow.
                  mainAxisExtent: 40 + MediaQuery.textScalerOf(context).scale(116),
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                ),
                itemCount: filtered.length,
                itemBuilder: (context, i) => _ProductTile(
                  product: filtered[i],
                  onTap: () =>
                      ref.read(posCartProvider.notifier).add(filtered[i]),
                ),
              );
            },
          ),
        ),
      ],
    );

    final cartPane = _CartPanel(
      cart: cart,
      promotions: ref.watch(posPromotionsProvider).valueOrNull ?? const [],
      checkingOut: _checkingOut,
      onCheckout: _checkout,
      compact: !isWide,
    );

    if (isWide) {
      return Row(
        children: [
          Expanded(flex: 3, child: productPane),
          const VerticalDivider(width: 1),
          SizedBox(width: 360, child: cartPane),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) => Column(
        children: [
          Expanded(child: productPane),
          // An empty bill would only hide the products on a phone; a filled one
          // takes at most half of a short screen.
          if (cart.isNotEmpty) SizedBox(height: (constraints.maxHeight / 2).clamp(260, 360).toDouble(), child: cartPane),
        ],
      ),
    );
  }
}

class _ProductTile extends StatelessWidget {
  final Product product;
  final VoidCallback onTap;
  const _ProductTile({required this.product, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final outOfStock = product.isOutOfStock;
    return Card(
      child: InkWell(
        onTap: outOfStock ? null : onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ProductImage(imageUrl: product.imageUrl, size: 44),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          product.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        Text(product.sku, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelSmall),
                      ],
                    ),
                  ),
                ],
              ),
              const Spacer(),
              Text(
                formatCurrency(product.price),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              // One line always: shrinks a little rather than wrapping.
              FittedBox(
                fit: BoxFit.scaleDown,
                child: product.isMadeToOrder
                    ? const StatusBadge(label: 'Made to order', tone: StatusTone.info)
                    : outOfStock
                        ? const StatusBadge(label: 'Out of stock', tone: StatusTone.danger)
                        : product.isLowStock
                            ? StatusBadge(label: 'Only ${product.currentStock} left', tone: StatusTone.danger)
                            : Text('${product.currentStock} in stock', style: Theme.of(context).textTheme.bodySmall),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CartPanel extends ConsumerStatefulWidget {
  final List<CartItem> cart;
  final bool checkingOut;
  final List<Promotion> promotions;
  final bool compact;
  final void Function(String paymentMethod, AppliedPromotion promotion) onCheckout;
  const _CartPanel({
    required this.cart,
    required this.promotions,
    required this.checkingOut,
    required this.onCheckout,
    this.compact = false,
  });

  @override
  ConsumerState<_CartPanel> createState() => _CartPanelState();
}

class _CartPanelState extends ConsumerState<_CartPanel> {
  String _paymentMethod = 'cash';

  @override
  Widget build(BuildContext context) {
    final cart = widget.cart;
    final checkingOut = widget.checkingOut;
    final notifier = ref.read(posCartProvider.notifier);
    final subtotal = cart.fold<double>(0, (sum, i) => sum + i.lineTotal);
    final applied = bestPromotion(cart, widget.promotions);
    final total = subtotal - applied.total;

    final text = Theme.of(context).textTheme;
    final gap = widget.compact ? 8.0 : 12.0;

    return Container(
      color: AppColors.surface,
      padding: EdgeInsets.all(gap),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: DecoratedBox(
              decoration: const ShapeDecoration(color: AppColors.background, shape: BillPaperBorder()),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!widget.compact)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                      child: Row(
                        children: [
                          Expanded(child: Text('Usama Book Depot', style: text.titleMedium)),
                          Text(formatFullDay(DateTime.now()), style: text.bodySmall),
                        ],
                      ),
                    ),
                  SizedBox(
                    height: 40,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 16, right: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              cart.isEmpty ? 'New bill' : 'Bill · ${cart.length} ${cart.length == 1 ? 'item' : 'items'}',
                              style: text.bodyMedium,
                            ),
                          ),
                          if (cart.isNotEmpty)
                            TextButton(
                              onPressed: notifier.clear,
                              style: TextButton.styleFrom(foregroundColor: AppColors.textSecondary),
                              child: const Text('Clear'),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const Divider(),
                  Expanded(
                    child: cart.isEmpty
                        ? Center(child: Text('Tap a product to add it', style: text.bodySmall))
                        : ListView.separated(
                            padding: EdgeInsets.zero,
                            itemCount: cart.length,
                            separatorBuilder: (_, __) => const Divider(),
                            itemBuilder: (context, i) => _BillLine(
                              item: cart[i],
                              onQuantity: (q) => notifier.setQuantity(cart[i].product.id, q),
                              onRemove: () => notifier.remove(cart[i].product.id),
                            ),
                          ),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(16, gap, 16, gap + BillPaperBorder.depth),
                    child: Column(
                      children: [
                        if (applied.promotion != null) ...[
                          Row(
                            children: [
                              const Expanded(child: Text('Subtotal')),
                              Text(formatCurrency(subtotal)),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  applied.promotion!.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: AppColors.success),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text('−${formatCurrency(applied.total)}', style: const TextStyle(color: AppColors.success)),
                            ],
                          ),
                          const SizedBox(height: 8),
                        ],
                        RuledTotal(label: 'Total', value: formatCurrency(total)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: gap),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(
              value: 'cash',
              label: Text('Cash'),
              icon: Icon(Icons.payments_outlined),
            ),
            ButtonSegment(
              value: 'card',
              label: Text('Card'),
              icon: Icon(Icons.credit_card_outlined),
            ),
          ],
          selected: {_paymentMethod},
          onSelectionChanged: (s) =>
              setState(() => _paymentMethod = s.first),
        ),
        SizedBox(height: gap),
        ElevatedButton.icon(
          onPressed: cart.isEmpty || checkingOut
              ? null
              : () => widget.onCheckout(_paymentMethod, applied),
          icon: checkingOut
              ? const SizedBox(
                  height: 16,
                  width: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.check),
          label: Text(
            checkingOut
                ? 'Recording…'
                : 'Complete sale · ${formatCurrency(total)}',
          ),
        ),
        ],
      ),
    );
  }
}

/// One ruled line of the bill: what it is, how many, and what it comes to.
class _BillLine extends StatelessWidget {
  final CartItem item;
  final void Function(num) onQuantity;
  final VoidCallback onRemove;
  const _BillLine({required this.item, required this.onQuantity, required this.onRemove});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget button(IconData icon, String tooltip, VoidCallback onPressed) => IconButton(
          icon: Icon(icon, size: 18, color: AppColors.textSecondary),
          tooltip: tooltip,
          padding: EdgeInsets.zero,
          style: IconButton.styleFrom(minimumSize: const Size.square(36), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
          onPressed: onPressed,
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
      child: Row(
        children: [
          ProductImage(imageUrl: item.product.imageUrl, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(child: Text(item.product.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
                    const SizedBox(width: 8),
                    Text(formatCurrency(item.lineTotal), style: text.titleSmall),
                    const SizedBox(width: 8),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${formatCurrency(item.product.price)} · ${item.product.sku}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall,
                      ),
                    ),
                    button(Icons.remove, 'One fewer', () => onQuantity(item.quantity - 1)),
                    ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 24),
                      child: Text(formatQuantity(item.quantity), textAlign: TextAlign.center),
                    ),
                    button(Icons.add, 'One more', () => onQuantity(item.quantity + 1)),
                    button(Icons.close, 'Remove', onRemove),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
