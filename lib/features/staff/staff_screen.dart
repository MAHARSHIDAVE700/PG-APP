import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/config/app_config.dart';
import '../../core/network/supabase_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/bilingual_labels.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common_widgets.dart';

final staffListProvider =
    FutureProvider<List<Map<String, dynamic>>>((ref) async {
  ref.watch(realtimeSyncTickProvider);
  final client = ref.watch(supabaseClientProvider);
  final data = await client
      .from('staff')
      .select('*, branches(name)')
      .order('staff_code', ascending: true);
  return List<Map<String, dynamic>>.from(data);
});

class StaffScreen extends ConsumerStatefulWidget {
  const StaffScreen({super.key});

  @override
  ConsumerState<StaffScreen> createState() => _StaffScreenState();
}

class _StaffScreenState extends ConsumerState<StaffScreen> {
  final _searchCtrl = TextEditingController();
  String _statusFilter = 'All';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final staffAsync = ref.watch(staffListProvider);
    final branchesAsync = ref.watch(branchesListProvider);
    final selectedBranchId = ref.watch(selectedBranchIdProvider);
    final showGu = ref.watch(gujaratiLabelsProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(BilingualLabels.titleWithGu('Staff', 'staff', showGu)),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.invalidate(staffListProvider),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openStaffForm(context, null),
        icon: const Icon(Icons.person_add_rounded),
        label: const Text('Add Staff'),
      ),
      body: Column(
        children: [
          SearchFilterHeader(
            controller: _searchCtrl,
            hintText: 'Search Staff ID (S001), name, role...',
            onChanged: (_) => setState(() {}),
          ),
          branchesAsync.when(
            data: (branches) => BranchFilterChips(
              branches: branches,
              selectedBranchId: selectedBranchId,
              onChanged: (id) =>
                  ref.read(selectedBranchIdProvider.notifier).state = id,
            ),
            loading: () => const SizedBox.shrink(),
            error: (_, __) => const SizedBox.shrink(),
          ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: ['All', ...ExcelConstants.staffStatuses].map((st) {
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text(st),
                    selected: _statusFilter == st,
                    onSelected: (_) => setState(() => _statusFilter = st),
                  ),
                );
              }).toList(),
            ),
          ),
          Expanded(
            child: staffAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => ErrorStateView(
                error: e,
                onRetry: () => ref.invalidate(staffListProvider),
              ),
              data: (rows) {
                final q = _searchCtrl.text.trim().toLowerCase();
                final filtered = rows.where((s) {
                  if (selectedBranchId != null &&
                      s['is_all_branches'] != true &&
                      s['branch_id'] != selectedBranchId) {
                    return false;
                  }
                  if (_statusFilter != 'All' &&
                      s['status'] != _statusFilter) {
                    return false;
                  }
                  if (q.isNotEmpty) {
                    final hay = [
                      s['staff_code'],
                      s['full_name'],
                      s['role'],
                      s['mobile_number'],
                    ].whereType<String>().join(' ').toLowerCase();
                    if (!hay.contains(q)) return false;
                  }
                  return true;
                }).toList();

                if (filtered.isEmpty) {
                  return EmptyStateView(
                    icon: Icons.badge_outlined,
                    title: 'No staff records yet',
                    subtitle:
                        'Add the Common Manager, cooks, cleaners, or security guards.',
                    action: FilledButton.icon(
                      onPressed: () => _openStaffForm(context, null),
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('Add Staff Member'),
                    ),
                  );
                }

                return RefreshIndicator(
                  onRefresh: () async => ref.invalidate(staffListProvider),
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (ctx, i) {
                      final s = filtered[i];
                      final isAll = s['is_all_branches'] == true;
                      final branchLabel = isAll
                          ? 'All 3 Branches (Common)'
                          : ((s['branches'] as Map?)?['name'] as String? ??
                              '-');
                      final joinDt = AppFormatters.parseDate(s['join_date']);

                      return Card(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () => _openStaffForm(context, s),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: Theme.of(ctx)
                                            .colorScheme
                                            .primaryContainer,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        (s['staff_code'] as String?) ?? '',
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 12),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        '${s['full_name']} · ${s['role']}',
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 15),
                                      ),
                                    ),
                                    StatusBadge(
                                        label:
                                            (s['status'] as String?) ?? 'Active'),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Assigned: $branchLabel · Joined: ${AppFormatters.date(joinDt)}',
                                  style: Theme.of(ctx).textTheme.bodySmall,
                                ),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      'Salary: ${AppFormatters.currency(s['monthly_salary'] as num?)}/mo · ${s['mobile_number']}',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.call_outlined,
                                          size: 18),
                                      onPressed: () => launchUrl(Uri.parse(
                                          'tel:${s['mobile_number']}')),
                                    ),
                                  ],
                                ),
                                AuditFooter(
                                  createdByName:
                                      s['created_by_name'] as String?,
                                  createdAt: s['created_at'],
                                  updatedByName:
                                      s['updated_by_name'] as String?,
                                  updatedAt: s['updated_at'],
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openStaffForm(
    BuildContext context,
    Map<String, dynamic>? existing,
  ) async {
    final branches = await ref.read(branchesListProvider.future);
    if (!context.mounted) return;

    final formKey = GlobalKey<FormState>();
    final codeCtrl =
        TextEditingController(text: (existing?['staff_code'] as String?) ?? '');
    final nameCtrl =
        TextEditingController(text: (existing?['full_name'] as String?) ?? '');
    final roleCtrl =
        TextEditingController(text: (existing?['role'] as String?) ?? '');
    final mobileCtrl = TextEditingController(
        text: (existing?['mobile_number'] as String?) ?? '');
    final salaryCtrl = TextEditingController(
        text: existing != null ? '${existing['monthly_salary']}' : '0');
    final notesCtrl =
        TextEditingController(text: (existing?['notes'] as String?) ?? '');

    bool isAllBranches = (existing?['is_all_branches'] as bool?) ?? false;
    String? branchId = (existing?['branch_id'] as String?) ??
        (branches.isNotEmpty ? branches.first['id'] as String : null);
    String status = (existing?['status'] as String?) ?? 'Active';
    DateTime joinDate =
        AppFormatters.parseDate(existing?['join_date']) ?? DateTime.now();
    bool saving = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            MediaQuery.of(ctx).viewInsets.bottom + 16,
          ),
          child: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    existing == null ? 'Add Staff Member' : 'Edit Staff',
                    style: Theme.of(ctx)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: codeCtrl,
                    enabled: existing == null,
                    decoration: const InputDecoration(
                      labelText: 'Staff ID (leave blank for auto S001...)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: nameCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Full Name (નામ)'),
                    validator: (v) =>
                        AppValidators.requiredField(v, 'Full Name'),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: roleCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Role / Responsibility (e.g. Common Manager, Cook)',
                    ),
                    validator: (v) => AppValidators.requiredField(v, 'Role'),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: mobileCtrl,
                    keyboardType: TextInputType.phone,
                    decoration:
                        const InputDecoration(labelText: 'Mobile Number'),
                    validator: AppValidators.mobileNumber,
                  ),
                  const SizedBox(height: 10),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Assigned to All 3 Branches (Common)'),
                    value: isAllBranches,
                    onChanged: (v) => setModalState(() => isAllBranches = v),
                  ),
                  if (!isAllBranches) ...[
                    DropdownButtonFormField<String>(
                      value: branchId,
                      decoration:
                          const InputDecoration(labelText: 'Assigned PG Branch'),
                      items: branches
                          .map((b) => DropdownMenuItem(
                                value: b['id'] as String,
                                child: Text(b['name'] as String),
                              ))
                          .toList(),
                      onChanged: (v) => setModalState(() => branchId = v),
                    ),
                    const SizedBox(height: 10),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: salaryCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                              labelText: 'Monthly Salary ₹'),
                          validator: (v) => AppValidators.nonNegativeNumber(
                              v, 'Monthly Salary'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: status,
                          decoration: const InputDecoration(labelText: 'Status'),
                          items: ExcelConstants.staffStatuses
                              .map((s) =>
                                  DropdownMenuItem(value: s, child: Text(s)))
                              .toList(),
                          onChanged: (v) =>
                              setModalState(() => status = v ?? 'Active'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: ctx,
                        initialDate: joinDate,
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2035),
                      );
                      if (picked != null) {
                        setModalState(() => joinDate = picked);
                      }
                    },
                    icon: const Icon(Icons.event_outlined, size: 18),
                    label: Text('Join Date: ${AppFormatters.date(joinDate)}'),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: notesCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: 'Notes'),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: saving
                        ? null
                        : () async {
                            if (!formKey.currentState!.validate()) return;
                            setModalState(() => saving = true);
                            try {
                              final client = ref.read(supabaseClientProvider);
                              final code = existing != null
                                  ? existing['staff_code']
                                  : (codeCtrl.text.trim().isNotEmpty
                                      ? codeCtrl.text.trim().toUpperCase()
                                      : await client.rpc('next_business_code',
                                          params: {
                                              'p_prefix': 'S',
                                              'p_separator': ''
                                            }));
                              final payload = {
                                'staff_code': code,
                                'full_name': nameCtrl.text.trim(),
                                'role': roleCtrl.text.trim(),
                                'mobile_number': mobileCtrl.text.trim(),
                                'is_all_branches': isAllBranches,
                                'branch_id': isAllBranches ? null : branchId,
                                'join_date': AppFormatters.isoDate(joinDate),
                                'monthly_salary':
                                    double.parse(salaryCtrl.text.trim()),
                                'status': status,
                                'notes': notesCtrl.text.trim().isEmpty
                                    ? null
                                    : notesCtrl.text.trim(),
                              };
                              if (existing == null) {
                                await client.from('staff').insert(payload);
                              } else {
                                await client
                                    .from('staff')
                                    .update(payload)
                                    .eq('id', existing['id']);
                              }
                              ref.invalidate(staffListProvider);
                              if (ctx.mounted) Navigator.pop(ctx);
                            } catch (e) {
                              setModalState(() => saving = false);
                              if (ctx.mounted) {
                                ScaffoldMessenger.of(ctx).showSnackBar(
                                  SnackBar(
                                    content: Text(friendlyErrorMessage(e)),
                                    backgroundColor: AppTheme.dangerColor,
                                  ),
                                );
                              }
                            }
                          },
                    child: Text(saving ? 'Saving...' : 'Save Staff'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
