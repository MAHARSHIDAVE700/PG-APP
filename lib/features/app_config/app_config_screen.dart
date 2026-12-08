import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/config/app_config.dart';
import '../../core/network/supabase_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/bilingual_labels.dart';
import '../../core/utils/export_service.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common_widgets.dart';

final appConfigOverviewProvider =
    FutureProvider<Map<String, dynamic>>((ref) async {
  ref.watch(realtimeSyncTickProvider);
  final client = ref.watch(supabaseClientProvider);

  final ownersFuture = client.from('owners').select().order('created_at');
  final settingsFuture = client.from('app_settings').select().eq('id', 1).single();
  final kpisFuture = client.from('v_dashboard_kpis').select().single();
  final branchesFuture = client.from('v_branch_dashboard_summary').select();
  final monthKey = AppFormatters.monthKey(DateTime.now());
  final duesFuture =
      client.rpc('get_resident_monthly_dues', params: {'p_fee_month': monthKey});
  final overdueComplaintsFuture = client
      .from('complaints')
      .select('*, branches(name)')
      .inFilter('status', ['Open', 'In Progress'])
      .order('due_date');

  final res = await Future.wait<dynamic>(<Future<dynamic>>[
    ownersFuture,
    settingsFuture,
    kpisFuture,
    branchesFuture,
    duesFuture,
    overdueComplaintsFuture,
  ]);

  return {
    'owners': List<Map<String, dynamic>>.from(res[0] as List),
    'settings': Map<String, dynamic>.from(res[1] as Map),
    'kpis': Map<String, dynamic>.from(res[2] as Map),
    'branches': List<Map<String, dynamic>>.from(res[3] as List),
    'dues': List<Map<String, dynamic>>.from(res[4] as List),
    'open_complaints': List<Map<String, dynamic>>.from(res[5] as List),
  };
});

class AppConfigScreen extends ConsumerStatefulWidget {
  const AppConfigScreen({super.key});

  @override
  ConsumerState<AppConfigScreen> createState() => _AppConfigScreenState();
}

class _AppConfigScreenState extends ConsumerState<AppConfigScreen> {
  bool _busy = false;

  Future<void> _generateDailyReport() async {
    setState(() => _busy = true);
    try {
      final client = ref.read(supabaseClientProvider);
      final today = DateTime.now();
      final isoToday = AppFormatters.isoDate(today);

      final fees = List<Map<String, dynamic>>.from(await client
          .from('fee_payments')
          .select('amount_received')
          .eq('payment_date', isoToday));
      final exps = List<Map<String, dynamic>>.from(await client
          .from('expenses')
          .select('amount')
          .eq('expense_date', isoToday));
      final meals = List<Map<String, dynamic>>.from(await client
          .from('food_meals')
          .select('id')
          .eq('meal_date', isoToday));
      final atts = List<Map<String, dynamic>>.from(await client
          .from('staff_attendance')
          .select('id')
          .eq('attendance_date', isoToday));
      final branches = List<Map<String, dynamic>>.from(
          await client.from('v_branch_dashboard_summary').select());
      final kpis = Map<String, dynamic>.from(
          await client.from('v_dashboard_kpis').select().single());

      final feesToday = fees.fold<num>(
          0, (s, e) => s + ((e['amount_received'] as num?) ?? 0));
      final expToday =
          exps.fold<num>(0, (s, e) => s + ((e['amount'] as num?) ?? 0));

      await ExportService.shareDailyReportPdf(
        reportDate: today,
        feesToday: feesToday,
        expensesToday: expToday,
        mealsLoggedToday: meals.length,
        attendanceMarkedToday: atts.length,
        openComplaintsCount: (kpis['open_complaints'] as num?)?.toInt() ?? 0,
        branchSummaries: branches,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyErrorMessage(e))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportBackup() async {
    setState(() => _busy = true);
    try {
      final client = ref.read(supabaseClientProvider);
      final snapshot = await client.rpc('rpc_export_full_backup');
      final path = await ExportService.exportJsonBackup(
        backupJson: Map<String, dynamic>.from(snapshot as Map),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Backup saved & ready to share: $path')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyErrorMessage(e))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restoreBackup() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (result == null || result.files.single.path == null) return;

      setState(() => _busy = true);
      final raw = await File(result.files.single.path!).readAsString();
      final decoded = jsonDecode(raw) as Map<String, dynamic>;

      final summary = await ref
          .read(supabaseClientProvider)
          .rpc('rpc_restore_backup_merge', params: {'p_backup': decoded});

      ref.read(realtimeSyncTickProvider.notifier).state++;
      ref.invalidate(appConfigOverviewProvider);
      ref.invalidate(branchesListProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Backup restored safely: $summary')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(friendlyErrorMessage(e)),
            backgroundColor: AppTheme.dangerColor,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final overviewAsync = ref.watch(appConfigOverviewProvider);
    final showGu = ref.watch(gujaratiLabelsProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(BilingualLabels.titleWithGu(
            'App Configuration', 'app_config', showGu)),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.invalidate(appConfigOverviewProvider),
          ),
        ],
      ),
      body: overviewAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorStateView(
          error: e,
          onRetry: () => ref.invalidate(appConfigOverviewProvider),
        ),
        data: (data) {
          final owners = data['owners'] as List<Map<String, dynamic>>;
          final kpis = data['kpis'] as Map<String, dynamic>;
          final dues = data['dues'] as List<Map<String, dynamic>>;
          final openComplaints =
              data['open_complaints'] as List<Map<String, dynamic>>;

          final pendingDues = dues
              .where((d) => ((d['pending_amount'] as num?) ?? 0) > 0)
              .toList();

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // Backup & Daily Report Actions
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Operations & Disaster Recovery',
                        style: TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 15),
                      ),
                      const SizedBox(height: 10),
                      FilledButton.icon(
                        onPressed: _busy ? null : _generateDailyReport,
                        icon: const Icon(Icons.summarize_outlined),
                        label: const Text('Generate Daily Summary Report (PDF)'),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _busy ? null : _exportBackup,
                              icon: const Icon(Icons.backup_outlined),
                              label: const Text('Export JSON Backup'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _busy ? null : _restoreBackup,
                              icon: const Icon(Icons.restore_rounded),
                              label: const Text('Restore Backup'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Authorized 3 Owners Roster
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Authorized PG Owners',
                            style: TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 15),
                          ),
                          StatusBadge(
                            label: 'Management Code Protected',
                            customColor: AppTheme.successColor,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ...owners.map((o) => ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.verified_user_outlined),
                            title: Text(
                              (o['full_name'] as String?) ?? '',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            subtitle: Text((o['email'] as String?) ?? ''),
                            trailing: StatusBadge(
                              label:
                                  o['is_active'] == true ? 'Active' : 'Inactive',
                            ),
                          )),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // System Health & Setup Rules Checklist (from Sheet 12)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Database & Setup Verification (એપ સેટઅપ)',
                        style: TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 15),
                      ),
                      const SizedBox(height: 8),
                      _CheckItem(
                        'PG Branches Configured',
                        '${kpis['total_branches']} branches · ${kpis['total_bed_capacity']} total capacity',
                        ok: (kpis['total_branches'] as num? ?? 0) >= 3,
                      ),
                      _CheckItem(
                        'Physical Bed Records',
                        '${(kpis['occupied_beds'] as num? ?? 0) + (kpis['available_beds'] as num? ?? 0) + (kpis['maintenance_beds'] as num? ?? 0)} physical beds in DB',
                        ok: ((kpis['occupied_beds'] as num? ?? 0) +
                                (kpis['available_beds'] as num? ?? 0) +
                                (kpis['maintenance_beds'] as num? ?? 0)) >
                            0,
                      ),
                      _CheckItem(
                        'Supabase Environment Configuration',
                        AppEnv.isConfigured
                            ? 'SUPABASE_URL & SUPABASE_ANON_KEY configured'
                            : 'Missing --dart-define SUPABASE_URL / SUPABASE_ANON_KEY',
                        ok: AppEnv.isConfigured,
                      ),
                      _CheckItem(
                        'Authorized 3-Owner Accounts',
                        '${owners.where((o) => o['is_active'] == true).length} / 3 active owner accounts registered',
                        ok: owners.where((o) => o['is_active'] == true).length ==
                            3,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Fee Reminders & Overdue Complaints (App Setup #6 & #8)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Fee Reminders (${pendingDues.length} Pending This Month)',
                        style: const TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 15),
                      ),
                      const SizedBox(height: 6),
                      if (pendingDues.isEmpty)
                        const Text('All active residents are paid for this month.')
                      else
                        ...pendingDues.take(10).map((d) => ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                '${d['resident_code']} · ${d['full_name']}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700),
                              ),
                              subtitle: Text(
                                  '${d['branch_name']} · Due Day ${d['fee_due_day']}'),
                              trailing: Text(
                                AppFormatters.currency(
                                    d['pending_amount'] as num?),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.dangerColor,
                                ),
                              ),
                            )),
                      const Divider(height: 20),
                      Text(
                        'Active Complaint Alerts (${openComplaints.length})',
                        style: const TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 15),
                      ),
                      const SizedBox(height: 6),
                      if (openComplaints.isEmpty)
                        const Text('No open or in-progress complaints.')
                      else
                        ...openComplaints.take(10).map((c) => ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                '${c['complaint_code']} · ${c['complaint_type']}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700),
                              ),
                              subtitle: Text(
                                '${(c['branches'] as Map?)?['name'] ?? ''} · Due: ${AppFormatters.date(AppFormatters.parseDate(c['due_date']))}',
                              ),
                              trailing: StatusBadge(
                                  label: (c['status'] as String?) ?? 'Open'),
                            )),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _CheckItem extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool ok;

  const _CheckItem(this.title, this.subtitle, {required this.ok});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        ok ? Icons.check_circle_rounded : Icons.warning_amber_rounded,
        color: ok ? AppTheme.successColor : AppTheme.warningColor,
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(subtitle),
    );
  }
}
