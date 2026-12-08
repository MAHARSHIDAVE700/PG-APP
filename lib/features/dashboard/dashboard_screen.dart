import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/network/supabase_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/bilingual_labels.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common_widgets.dart';

class DashboardData {
  final Map<String, dynamic> kpis;
  final List<Map<String, dynamic>> branchSummaries;

  const DashboardData({
    required this.kpis,
    required this.branchSummaries,
  });
}

final dashboardDataProvider = FutureProvider<DashboardData>((ref) async {
  ref.watch(realtimeSyncTickProvider);
  final client = ref.watch(supabaseClientProvider);

  final kpisFuture = client.from('v_dashboard_kpis').select().single();
  final branchesFuture = client.from('v_branch_dashboard_summary').select();

  final results = await Future.wait<dynamic>(
    <Future<dynamic>>[kpisFuture, branchesFuture],
  );
  return DashboardData(
    kpis: Map<String, dynamic>.from(results[0] as Map),
    branchSummaries: List<Map<String, dynamic>>.from(results[1] as List),
  );
});

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dashAsync = ref.watch(dashboardDataProvider);
    final ownerAsync = ref.watch(currentOwnerProvider);
    final showGu = ref.watch(gujaratiLabelsProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Main Dashboard'),
            if (showGu)
              Text(
                BilingualLabels.subtitle('dashboard', true),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.outline,
                ),
              ),
          ],
        ),
        actions: [
          Container(
            margin: const EdgeInsets.only(right: 6),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: AppTheme.successColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(999),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.circle, size: 8, color: AppTheme.successColor),
                SizedBox(width: 5),
                Text(
                  'Live Sync',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.successColor,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Refresh Dashboard',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () {
              ref.invalidate(dashboardDataProvider);
              ref.invalidate(branchesListProvider);
            },
          ),
        ],
      ),
      body: dashAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => ErrorStateView(
          error: err,
          onRetry: () => ref.invalidate(dashboardDataProvider),
        ),
        data: (data) {
          final k = data.kpis;
          final branches = data.branchSummaries;
          final totalBranches = (k['total_branches'] as num?)?.toInt() ?? 0;
          final totalCapacity =
              (k['total_bed_capacity'] as num?)?.toInt() ?? 0;
          final occupied = (k['occupied_beds'] as num?)?.toInt() ?? 0;
          final available = (k['available_beds'] as num?)?.toInt() ?? 0;
          final maintenance = (k['maintenance_beds'] as num?)?.toInt() ?? 0;
          final activeResidents =
              (k['active_residents'] as num?)?.toInt() ?? 0;
          final monthFees =
              (k['current_month_collected_fees'] as num?) ?? 0;
          final monthExpenses =
              (k['current_month_expenses'] as num?) ?? 0;
          final openComplaints =
              (k['open_complaints'] as num?)?.toInt() ?? 0;

          final ownerName = ownerAsync.valueOrNull?.fullName ?? 'Owner';

          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(dashboardDataProvider),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                // Greeting & Month Banner
                Card(
                  color: theme.colorScheme.primaryContainer
                      .withValues(alpha: 0.45),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        CircleAvatar(
                          backgroundColor: theme.colorScheme.primary,
                          foregroundColor: theme.colorScheme.onPrimary,
                          child: Text(
                            ownerName.isNotEmpty
                                ? ownerName[0].toUpperCase()
                                : 'O',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Welcome, $ownerName',
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                'Overall summary for ${AppFormatters.monthDisplay(AppFormatters.monthKey(DateTime.now()))} · Calculated live from DB',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                // 8 Core Excel Dashboard KPIs Grid
                GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 1.25,
                  children: [
                    SummaryKpiCard(
                      title: 'Total PG Branches',
                      gujaratiSubtitle:
                          BilingualLabels.subtitle('total_branches', showGu),
                      value: '$totalBranches',
                      icon: Icons.domain_rounded,
                      color: AppTheme.accentColor,
                      onTap: () => context.push('/branches'),
                    ),
                    SummaryKpiCard(
                      title: 'Total Bed Capacity',
                      gujaratiSubtitle:
                          BilingualLabels.subtitle('total_bed_capacity', showGu),
                      value: '$totalCapacity',
                      icon: Icons.bed_rounded,
                      color: theme.colorScheme.primary,
                      onTap: () => context.go('/beds'),
                    ),
                    SummaryKpiCard(
                      title: 'Occupied Beds',
                      gujaratiSubtitle:
                          BilingualLabels.subtitle('occupied_beds', showGu),
                      value: '$occupied',
                      icon: Icons.person_pin_rounded,
                      color: AppTheme.infoColor,
                      onTap: () => context.go('/beds'),
                    ),
                    SummaryKpiCard(
                      title: 'Available Beds',
                      gujaratiSubtitle:
                          BilingualLabels.subtitle('available_beds', showGu),
                      value: '$available',
                      icon: Icons.event_available_rounded,
                      color: AppTheme.successColor,
                      onTap: () => context.go('/beds'),
                    ),
                    SummaryKpiCard(
                      title: 'Active Residents',
                      gujaratiSubtitle:
                          BilingualLabels.subtitle('active_residents', showGu),
                      value: '$activeResidents',
                      icon: Icons.groups_rounded,
                      color: AppTheme.primarySeed,
                      onTap: () => context.go('/residents'),
                    ),
                    SummaryKpiCard(
                      title: 'Month Collected Fees',
                      gujaratiSubtitle:
                          BilingualLabels.subtitle('month_collected_fees', showGu),
                      value: AppFormatters.currency(monthFees),
                      icon: Icons.payments_rounded,
                      color: AppTheme.successColor,
                      onTap: () => context.go('/payments'),
                    ),
                    SummaryKpiCard(
                      title: 'Month Expenses',
                      gujaratiSubtitle:
                          BilingualLabels.subtitle('month_expenses', showGu),
                      value: AppFormatters.currency(monthExpenses),
                      icon: Icons.receipt_long_rounded,
                      color: AppTheme.warningColor,
                      onTap: () => context.go('/expenses'),
                    ),
                    SummaryKpiCard(
                      title: 'Open Complaints',
                      gujaratiSubtitle:
                          BilingualLabels.subtitle('open_complaints', showGu),
                      value: '$openComplaints',
                      icon: Icons.report_problem_rounded,
                      color: openComplaints > 0
                          ? AppTheme.dangerColor
                          : AppTheme.successColor,
                      onTap: () => context.push('/complaints'),
                    ),
                  ],
                ),

                const SizedBox(height: 14),
                // Net Surplus + Maintenance Strip
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Monthly Net Balance',
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: theme.colorScheme.outline,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                AppFormatters.currency(monthFees - monthExpenses),
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: (monthFees - monthExpenses) >= 0
                                      ? AppTheme.successColor
                                      : AppTheme.dangerColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          width: 1,
                          height: 34,
                          color: theme.dividerColor,
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(left: 14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Maintenance Beds',
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    color: theme.colorScheme.outline,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '$maintenance beds',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: AppTheme.warningColor,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 18),
                Text(
                  'Branch-wise Occupancy & Summary',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),

                // Occupancy Bar Chart across 3 Branches
                if (branches.isNotEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 16, 14, 10),
                      child: SizedBox(
                        height: 180,
                        child: BarChart(
                          BarChartData(
                            alignment: BarChartAlignment.spaceAround,
                            gridData: const FlGridData(show: true),
                            borderData: FlBorderData(show: false),
                            titlesData: FlTitlesData(
                              topTitles: const AxisTitles(
                                sideTitles: SideTitles(showTitles: false),
                              ),
                              rightTitles: const AxisTitles(
                                sideTitles: SideTitles(showTitles: false),
                              ),
                              bottomTitles: AxisTitles(
                                sideTitles: SideTitles(
                                  showTitles: true,
                                  getTitlesWidget: (val, _) {
                                    final idx = val.toInt();
                                    if (idx < 0 || idx >= branches.length) {
                                      return const SizedBox.shrink();
                                    }
                                    final code =
                                        (branches[idx]['branch_code'] as String?) ??
                                            'PG';
                                    return Padding(
                                      padding: const EdgeInsets.only(top: 6),
                                      child: Text(
                                        code,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 12,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),
                            barGroups: List.generate(branches.length, (i) {
                              final b = branches[i];
                              final occ =
                                  (b['occupied_beds'] as num?)?.toDouble() ?? 0;
                              final avail =
                                  (b['available_beds'] as num?)?.toDouble() ?? 0;
                              return BarChartGroupData(
                                x: i,
                                barRods: [
                                  BarChartRodData(
                                    toY: occ,
                                    color: AppTheme.infoColor,
                                    width: 14,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  BarChartRodData(
                                    toY: avail,
                                    color: AppTheme.successColor,
                                    width: 14,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ],
                              );
                            }),
                          ),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 10),

                // Branch Summary Table Card (Reproduces Excel Columns D..G)
                Card(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      columnSpacing: 18,
                      columns: const [
                        DataColumn(label: Text('PG Branch')),
                        DataColumn(label: Text('Total'), numeric: true),
                        DataColumn(label: Text('Occupied'), numeric: true),
                        DataColumn(label: Text('Available'), numeric: true),
                        DataColumn(label: Text('Fees'), numeric: true),
                        DataColumn(label: Text('Expenses'), numeric: true),
                      ],
                      rows: branches.map((b) {
                        return DataRow(cells: [
                          DataCell(Text(
                            (b['branch_name'] as String?) ?? '',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          )),
                          DataCell(Text('${b['total_beds'] ?? 0}')),
                          DataCell(Text('${b['occupied_beds'] ?? 0}')),
                          DataCell(Text('${b['available_beds'] ?? 0}')),
                          DataCell(Text(AppFormatters.currency(
                              b['current_month_fees'] as num?))),
                          DataCell(Text(AppFormatters.currency(
                              b['current_month_expenses'] as num?))),
                        ]);
                      }).toList(),
                    ),
                  ),
                ),

                const SizedBox(height: 12),
                // Detailed Individual Branch Cards
                ...branches.map((b) {
                  final cap = (b['total_beds'] as num?)?.toInt() ?? 0;
                  final occ = (b['occupied_beds'] as num?)?.toInt() ?? 0;
                  final avail = (b['available_beds'] as num?)?.toInt() ?? 0;
                  final ratio = cap > 0 ? (occ / cap).clamp(0.0, 1.0) : 0.0;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    (b['branch_name'] as String?) ?? '',
                                    style:
                                        theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                StatusBadge(
                                  label: '$occ / $cap Occupied',
                                  customColor: AppTheme.infoColor,
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            LinearProgressIndicator(
                              value: ratio,
                              minHeight: 7,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 16,
                              runSpacing: 6,
                              children: [
                                _MiniStat('Available', '$avail'),
                                _MiniStat('Active Residents',
                                    '${b['active_residents'] ?? 0}'),
                                _MiniStat(
                                    'Month Fees',
                                    AppFormatters.currency(
                                        b['current_month_fees'] as num?)),
                                _MiniStat(
                                    'Month Exp.',
                                    AppFormatters.currency(
                                        b['current_month_expenses'] as num?)),
                                _MiniStat('Open Complaints',
                                    '${b['open_complaints'] ?? 0}'),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  final String label;
  final String value;

  const _MiniStat(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelSmall
              ?.copyWith(color: theme.colorScheme.outline),
        ),
        Text(
          value,
          style: theme.textTheme.bodyMedium
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}
