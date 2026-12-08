import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/network/supabase_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/bilingual_labels.dart';

class MoreHubScreen extends ConsumerWidget {
  const MoreHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showGu = ref.watch(gujaratiLabelsProvider);
    final owner = ref.watch(currentOwnerProvider).valueOrNull;

    const items = <_ModuleTileData>[
      _ModuleTileData(
        title: 'Expenses',
        guKey: 'expenses',
        subtitle: 'Track bills, groceries, utilities & salaries',
        icon: Icons.receipt_long_rounded,
        color: AppTheme.warningColor,
        route: '/expenses',
      ),
      _ModuleTileData(
        title: 'Food & Meals',
        guKey: 'food_meals',
        subtitle: 'Daily menus, plates required vs served, cost',
        icon: Icons.restaurant_menu_rounded,
        color: AppTheme.accentColor,
        route: '/food-meals',
      ),
      _ModuleTileData(
        title: 'Staff',
        guKey: 'staff',
        subtitle: 'Common Manager, cooks, cleaners & salaries',
        icon: Icons.badge_rounded,
        color: AppTheme.primarySeed,
        route: '/staff',
      ),
      _ModuleTileData(
        title: 'Staff Attendance',
        guKey: 'staff_attendance',
        subtitle: 'Daily shifts, in/out times & leave status',
        icon: Icons.fact_check_rounded,
        color: AppTheme.infoColor,
        route: '/staff-attendance',
      ),
      _ModuleTileData(
        title: 'Complaints & Maintenance',
        guKey: 'complaints',
        subtitle: 'Open issues, due dates & resolutions',
        icon: Icons.build_circle_rounded,
        color: AppTheme.dangerColor,
        route: '/complaints',
      ),
      _ModuleTileData(
        title: 'PG Branches',
        guKey: 'branches',
        subtitle: 'Manage Shri Ram (23), Giradhar (7), Girls Neat (16)',
        icon: Icons.domain_rounded,
        color: AppTheme.successColor,
        route: '/branches',
      ),
      _ModuleTileData(
        title: 'Settings',
        guKey: 'settings',
        subtitle: 'Theme, Gujarati labels, ID rules & audit logs',
        icon: Icons.settings_rounded,
        color: Colors.blueGrey,
        route: '/settings',
      ),
      _ModuleTileData(
        title: 'App Configuration',
        guKey: 'app_config',
        subtitle: 'Daily report, reminders, JSON backup & restore',
        icon: Icons.admin_panel_settings_rounded,
        color: Colors.deepPurple,
        route: '/app-config',
      ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('All PG Modules'),
        actions: [
          if (owner != null)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(
                child: Text(
                  owner.fullName,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
            ),
        ],
      ),
      body: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (ctx, i) {
          final item = items[i];
          final gu = BilingualLabels.subtitle(item.guKey, showGu);
          return Card(
            child: ListTile(
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              leading: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: item.color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(item.icon, color: item.color),
              ),
              title: Text(
                gu.isEmpty ? item.title : '${item.title} ($gu)',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              subtitle: Text(item.subtitle),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => context.push(item.route),
            ),
          );
        },
      ),
    );
  }
}

class _ModuleTileData {
  final String title;
  final String guKey;
  final String subtitle;
  final IconData icon;
  final Color color;
  final String route;

  const _ModuleTileData({
    required this.title,
    required this.guKey,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.route,
  });
}
