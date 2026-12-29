import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/format.dart';
import '../../core/providers.dart';
import '../../core/roles.dart';
import '../../core/theme/app_colors.dart';
import '../../data/remote/api_client.dart';
import '../../widgets/day_summary.dart';
import '../reports/records_providers.dart';

final dashboardProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) => ref.watch(reportApiProvider).dashboard());

/// Spec §1: each role lands on a *different* dashboard, not one screen with
/// hidden buttons. The server returns only the sections the role may see.
class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authStateProvider).valueOrNull;
    final role = user?.role ?? UserRole.staff;
    final dataAsync = ref.watch(dashboardProvider);

    return RefreshIndicator(
      onRefresh: () async => ref.invalidate(dashboardProvider),
      child: dataAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => e is ApiException && e.isServerDown && ref.watch(localDbAvailableProvider)
            ? const _OfflineDashboard()
            : ListView(children: [Padding(padding: const EdgeInsets.all(24), child: Text('Could not load dashboard: $e'))]),
        data: (data) {
          final body = switch (role) {
            UserRole.superadmin => _SuperAdminDashboard(data: data),
            UserRole.admin => _AdminDashboard(data: data),
            _ => _StaffDashboard(data: data),
          };
          return ListView(
            padding: const EdgeInsets.all(24),
            children: [
              _Header(name: user?.name ?? '', status: UserRole.label(role)),
              const SizedBox(height: 24),
              body,
            ],
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------- Offline

/// What the device can answer by itself: today's takings and stock health
/// from the local records, for any role, so the landing screen works offline.
class _OfflineDashboard extends ConsumerWidget {
  const _OfflineDashboard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authStateProvider).valueOrNull;
    final role = user?.role ?? UserRole.staff;
    final isStaff = role == UserRole.staff;
    final sales = ref.watch(recordSalesProvider).valueOrNull ?? const [];
    final products = ref.watch(recordProductsProvider).valueOrNull ?? const [];
    final mine = isStaff ? sales.where((s) => s.cashierId == user?.id) : sales;
    final today = summariseByDay(mine.where((s) => isToday(s.createdAt))).firstOrNull;
    final low = products.where((p) => p.isLowStock).length;
    final out = products.where((p) => p.isActive && p.isOutOfStock).length;

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        _Header(name: user?.name ?? '', status: '${UserRole.label(role)} · working offline'),
        const SizedBox(height: 24),
        _Overview(
          takings: _Takings(
            title: isStaff ? 'My takings today' : "Today's takings",
            revenue: today?.revenue ?? 0,
            sales: today?.invoices ?? 0,
            items: today?.itemsSold ?? 0,
          ),
          attention: [
            _Attention('Not synced today', today?.notSynced ?? 0, route: '/sync'),
            _Attention('Low stock', low, route: '/inventory/low-stock', urgent: true),
            _Attention('Sold out', out, route: '/inventory/low-stock', urgent: true),
          ],
        ),
        const SizedBox(height: 24),
        const _SectionTitle('Available offline'),
        const SizedBox(height: 8),
        _QuickActions(actions: [
          const _Action('New sale', Icons.point_of_sale, '/pos?tab=new'),
          _Action(isStaff ? 'Check stock' : 'Products & stock', Icons.inventory_2_outlined, '/inventory'),
          if (Permissions.consolidatedReports(role)) const _Action('Daily records', Icons.table_chart_outlined, '/records'),
          const _Action('Sync queue', Icons.cloud_upload_outlined, '/sync'),
        ]),
        const SizedBox(height: 16),
        Text(
          'Orders, payments, promotions, staff accounts and shifts need a connection to the server.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- Staff

class _StaffDashboard extends StatelessWidget {
  final Map<String, dynamic> data;
  const _StaffDashboard({required this.data});

  @override
  Widget build(BuildContext context) {
    final mine = Map<String, dynamic>.from(data['mySalesToday'] as Map? ?? {});
    final shift = data['shift'] as Map<String, dynamic>?;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ShiftCard(shift: shift),
        const SizedBox(height: 16),
        _Overview(
          takings: _Takings(
            title: 'My takings today',
            revenue: (mine['totalRevenue'] ?? 0) as num,
            sales: (mine['salesCount'] ?? 0) as num,
            items: (mine['totalItemsSold'] ?? 0) as num,
          ),
          attention: [_Attention('My open stock reports', (data['openDiscrepancies'] ?? 0) as num, route: '/inventory/discrepancies')],
        ),
        const SizedBox(height: 24),
        const _SectionTitle('Quick actions'),
        const SizedBox(height: 8),
        const _QuickActions(actions: [
          _Action('New sale', Icons.point_of_sale, '/pos?tab=new'),
          _Action('Check stock', Icons.inventory_2_outlined, '/inventory'),
          _Action('My stock reports', Icons.flag_outlined, '/inventory/discrepancies'),
          _Action('My sales', Icons.bar_chart_outlined, '/reports'),
        ]),
        const SizedBox(height: 16),
        Text(
          'Staff can view stock and report discrepancies; corrections are applied by an Admin.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- Admin

class _AdminDashboard extends StatelessWidget {
  final Map<String, dynamic> data;
  const _AdminDashboard({required this.data});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StoreStats(data: data),
        const SizedBox(height: 24),
        const _SectionTitle('Quick actions'),
        const SizedBox(height: 8),
        const _QuickActions(actions: [
          _Action('New sale', Icons.point_of_sale, '/pos?tab=new'),
          _Action('Add product', Icons.add_box_outlined, '/inventory'),
          _Action('Orders', Icons.local_shipping_outlined, '/admin/orders'),
          _Action('Payments', Icons.receipt_long_outlined, '/admin/payments'),
          _Action('Promotions', Icons.local_offer_outlined, '/admin/promotions'),
          _Action('Reports', Icons.bar_chart_outlined, '/reports'),
          _Action('Daily records', Icons.table_chart_outlined, '/records'),
        ]),
      ],
    );
  }
}

// ---------------------------------------------------------------- Super Admin

class _SuperAdminDashboard extends StatelessWidget {
  final Map<String, dynamic> data;
  const _SuperAdminDashboard({required this.data});

  @override
  Widget build(BuildContext context) {
    final accounts = Map<String, dynamic>.from(data['accounts'] as Map? ?? {});
    final audit = (data['recentAudit'] as List? ?? []).cast<Map<String, dynamic>>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StoreStats(data: data),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            child: Wrap(
              spacing: 32,
              runSpacing: 8,
              children: [
                for (final (label, key) in const [('Admins', 'admins'), ('Staff', 'staff'), ('Customers', 'customers')])
                  Text.rich(TextSpan(children: [
                    TextSpan(text: '${accounts[key] ?? 0}', style: const TextStyle(fontWeight: FontWeight.w500)),
                    TextSpan(text: '  $label', style: const TextStyle(color: AppColors.textSecondary)),
                  ])),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        const _SectionTitle('Quick actions'),
        const SizedBox(height: 8),
        const _QuickActions(actions: [
          _Action('New sale', Icons.point_of_sale, '/pos?tab=new'),
          _Action('Accounts & roles', Icons.manage_accounts_outlined, '/admin/staff'),
          _Action('Audit log', Icons.history_outlined, '/admin/audit-log'),
          _Action('Inventory', Icons.inventory_2_outlined, '/inventory'),
          _Action('Orders', Icons.local_shipping_outlined, '/admin/orders'),
          _Action('Reports', Icons.bar_chart_outlined, '/reports'),
          _Action('Daily records', Icons.table_chart_outlined, '/records'),
        ]),
        const SizedBox(height: 24),
        const _SectionTitle('Recent activity (audit log)'),
        const SizedBox(height: 8),
        Card(
          child: audit.isEmpty
              ? const Padding(padding: EdgeInsets.all(16), child: Text('No activity yet'))
              : Column(
                  children: [
                    for (var i = 0; i < audit.length; i++) ...[
                      if (i > 0) const Divider(),
                      ListTile(
                        dense: true,
                        leading: const Icon(Icons.history_outlined),
                        title: Text(audit[i]['action'] as String? ?? ''),
                        subtitle: Text(
                          '${(audit[i]['actor'] as Map?)?['name'] ?? 'system'} · ${audit[i]['entityType']} · ${formatDateTime(DateTime.parse(audit[i]['createdAt'] as String))}',
                        ),
                      ),
                    ],
                    TextButton(onPressed: () => context.go('/admin/audit-log'), child: const Text('View full audit log')),
                  ],
                ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- shared pieces

class _StoreStats extends StatelessWidget {
  final Map<String, dynamic> data;
  const _StoreStats({required this.data});

  @override
  Widget build(BuildContext context) {
    final today = Map<String, dynamic>.from(data['today'] as Map? ?? {});
    final low = (data['lowStockCount'] ?? 0) as num;
    final out = (data['outOfStockCount'] ?? 0) as num;
    final pending = (data['pendingOrders'] ?? 0) as num;
    final disc = (data['openDiscrepancies'] ?? 0) as num;
    return _Overview(
      takings: _Takings(
        title: "Today's takings",
        revenue: (today['totalRevenue'] ?? 0) as num,
        sales: (today['posSalesCount'] ?? 0) as num,
        items: (today['totalItemsSold'] ?? 0) as num,
        categories: (data['categoriesToday'] as List? ?? []).cast<Map<String, dynamic>>(),
      ),
      attention: [
        _Attention('Open orders', pending, route: '/admin/orders'),
        _Attention('Receipts to verify', (data['paymentsToReview'] ?? 0) as num, route: '/admin/payments', urgent: true),
        _Attention('Low stock', low, route: '/inventory/low-stock', urgent: true),
        _Attention('Out of stock', out, route: '/inventory/low-stock', urgent: true),
        _Attention('Open stock reports', disc, route: '/inventory/discrepancies'),
        _Attention('Unread alerts', (data['unreadNotifications'] ?? 0) as num, route: '/notifications'),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  final String name;
  final String status;
  const _Header({required this.name, required this.status});

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(formatFullDay(DateTime.now()), style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 4),
          Text('$name · $status', style: Theme.of(context).textTheme.bodySmall),
        ],
      );
}

/// The day's takings beside the things waiting for someone.
class _Overview extends StatelessWidget {
  final _Takings takings;
  final List<_Attention> attention;
  const _Overview({required this.takings, required this.attention});

  @override
  Widget build(BuildContext context) {
    final list = Card(
      color: AppColors.background,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 24, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 8), child: _SectionTitle('Needs attention')),
            for (final item in attention) ...[const Divider(indent: 16, endIndent: 16), item],
          ],
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth < 760
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [takings, const SizedBox(height: 16), list])
          : IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [Expanded(flex: 2, child: takings), const SizedBox(width: 16), Expanded(child: list)],
              ),
            ),
    );
  }
}

/// Money in today and, for the whole shop, which counters it came from. The
/// leading category carries the accent.
class _Takings extends StatelessWidget {
  final String title;
  final num revenue;
  final num sales;
  final num items;
  final List<Map<String, dynamic>>? categories;
  const _Takings({required this.title, required this.revenue, required this.sales, required this.items, this.categories});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final cats = categories;
    final max = cats == null || cats.isEmpty ? 1.0 : (cats.first['revenue'] as num).toDouble().clamp(1, double.infinity);
    return DayBox(
      title: title,
      onAddSale: () => context.go('/pos?tab=new'),
      children: [
        Text(formatCurrency(revenue), style: text.displaySmall?.copyWith(fontSize: 40, height: 1.1, fontWeight: FontWeight.w500)),
        const SizedBox(height: 16),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Row(
            children: [
              Expanded(
                child: StatBox(icon: Icons.point_of_sale, label: 'Counter sales', value: formatQuantity(sales)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: StatBox(icon: Icons.shopping_bag_outlined, label: 'Items sold', value: formatQuantity(items)),
              ),
            ],
          ),
        ),
        if (revenue == 0 && sales == 0) ...[
          const SizedBox(height: 16),
          Text('No sales yet today', style: text.bodySmall),
        ] else if (cats != null) ...[
          const SizedBox(height: 24),
          for (final (i, c) in cats.indexed)
            SizedBox(
              height: 36,
              child: Row(
                children: [
                  SizedBox(
                    width: 120,
                    child: Text(ProductCategory.label(c['category'] as String), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: LinearProgressIndicator(
                      value: (c['revenue'] as num) / max,
                      minHeight: 8,
                      borderRadius: BorderRadius.circular(4),
                      color: i == 0 ? AppColors.primaryOrange : const Color(0xFFA8A8A8),
                      backgroundColor: AppColors.background,
                    ),
                  ),
                  SizedBox(width: 96, child: Text(formatCurrency(c['revenue'] as num), textAlign: TextAlign.right)),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

class _Attention extends StatelessWidget {
  final String label;
  final num count;
  final String route;
  final bool urgent;
  const _Attention(this.label, this.count, {required this.route, this.urgent = false});

  @override
  Widget build(BuildContext context) {
    final waiting = count > 0;
    return InkWell(
      onTap: () => context.go(route),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            Expanded(child: Text(label, style: TextStyle(color: waiting ? AppColors.textPrimary : AppColors.textSecondary))),
            Text(
              '$count',
              style: TextStyle(
                fontWeight: waiting ? FontWeight.w600 : FontWeight.w400,
                color: !waiting ? AppColors.textSecondary : (urgent ? AppColors.accentRed : AppColors.textPrimary),
              ),
            ),
            const SizedBox(width: 8),
            const Icon(Icons.chevron_right, size: 18, color: AppColors.textSecondary),
          ],
        ),
      ),
    );
  }
}

class _ShiftCard extends StatelessWidget {
  final Map<String, dynamic>? shift;
  const _ShiftCard({required this.shift});

  @override
  Widget build(BuildContext context) {
    final open = shift != null;
    final s = open ? Map<String, dynamic>.from(shift!['shift'] as Map) : null;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(Icons.schedule_outlined, color: open ? AppColors.success : AppColors.textSecondary, size: 24),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(open ? 'Shift open' : 'No shift open', style: Theme.of(context).textTheme.titleMedium),
                  Text(
                    open
                        ? 'Since ${formatDateTime(DateTime.parse(s!['openedAt'] as String))} · ${shift!['salesCount']} sale(s) · cash expected ${formatCurrency(shift!['closingCashExpected'] ?? 0)}'
                        : 'Open a shift with your starting cash so today\'s sales are tied to your drawer',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            open
                ? OutlinedButton(onPressed: () => context.go('/shift'), child: const Text('Close shift'))
                : ElevatedButton(onPressed: () => context.go('/shift'), child: const Text('Open shift')),
          ],
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;
  const _SectionTitle(this.text);
  @override
  Widget build(BuildContext context) => Text(text, style: Theme.of(context).textTheme.titleMedium);
}

class _Action {
  final String label;
  final IconData icon;
  final String route;
  const _Action(this.label, this.icon, this.route);
}

class _QuickActions extends StatelessWidget {
  final List<_Action> actions;
  const _QuickActions({required this.actions});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final a in actions)
          OutlinedButton.icon(onPressed: () => context.go(a.route), icon: Icon(a.icon, size: 18), label: Text(a.label)),
      ],
    );
  }
}
