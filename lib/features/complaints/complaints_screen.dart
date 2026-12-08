import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/config/app_config.dart';
import '../../core/network/supabase_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/bilingual_labels.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common_widgets.dart';

final complaintsListProvider =
    FutureProvider<List<Map<String, dynamic>>>((ref) async {
  ref.watch(realtimeSyncTickProvider);
  final client = ref.watch(supabaseClientProvider);
  final data = await client
      .from('complaints')
      .select('*, branches(name), residents(resident_code, full_name)')
      .order('reported_date', ascending: false)
      .order('created_at', ascending: false);
  return List<Map<String, dynamic>>.from(data);
});

class ComplaintsScreen extends ConsumerStatefulWidget {
  const ComplaintsScreen({super.key});

  @override
  ConsumerState<ComplaintsScreen> createState() => _ComplaintsScreenState();
}

class _ComplaintsScreenState extends ConsumerState<ComplaintsScreen> {
  final _searchCtrl = TextEditingController();
  String _statusFilter = 'All';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final complaintsAsync = ref.watch(complaintsListProvider);
    final branchesAsync = ref.watch(branchesListProvider);
    final selectedBranchId = ref.watch(selectedBranchIdProvider);
    final showGu = ref.watch(gujaratiLabelsProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(BilingualLabels.titleWithGu(
            'Complaints & Maintenance', 'complaints', showGu)),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.invalidate(complaintsListProvider),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openComplaintForm(context, null),
        icon: const Icon(Icons.add_alert_rounded),
        label: const Text('Log Complaint'),
      ),
      body: Column(
        children: [
          SearchFilterHeader(
            controller: _searchCtrl,
            hintText: 'Search Complaint ID, type, description, assignee...',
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
              children: ['All', ...ExcelConstants.complaintStatuses].map((st) {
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
            child: complaintsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => ErrorStateView(
                error: e,
                onRetry: () => ref.invalidate(complaintsListProvider),
              ),
              data: (rows) {
                final q = _searchCtrl.text.trim().toLowerCase();
                final filtered = rows.where((c) {
                  if (selectedBranchId != null &&
                      c['branch_id'] != selectedBranchId) {
                    return false;
                  }
                  if (_statusFilter != 'All' &&
                      c['status'] != _statusFilter) {
                    return false;
                  }
                  if (q.isNotEmpty) {
                    final res = c['residents'] as Map?;
                    final hay = [
                      c['complaint_code'],
                      c['complaint_type'],
                      c['description'],
                      c['assigned_to'],
                      res?['full_name'],
                      res?['resident_code'],
                    ].whereType<String>().join(' ').toLowerCase();
                    if (!hay.contains(q)) return false;
                  }
                  return true;
                }).toList();

                if (filtered.isEmpty) {
                  return EmptyStateView(
                    icon: Icons.build_circle_outlined,
                    title: 'No complaints matching filter',
                    subtitle:
                        'Log maintenance or resident issues with target completion dates.',
                    action: FilledButton.icon(
                      onPressed: () => _openComplaintForm(context, null),
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('Log Complaint'),
                    ),
                  );
                }

                final today = DateTime.now();
                final todayDate = DateTime(today.year, today.month, today.day);

                return RefreshIndicator(
                  onRefresh: () async =>
                      ref.invalidate(complaintsListProvider),
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (ctx, i) {
                      final c = filtered[i];
                      final status = (c['status'] as String?) ?? 'Open';
                      final repDt =
                          AppFormatters.parseDate(c['reported_date']);
                      final dueDt = AppFormatters.parseDate(c['due_date']);
                      final isOverdue = dueDt != null &&
                          dueDt.isBefore(todayDate) &&
                          status != 'Resolved' &&
                          status != 'Closed';
                      final res = c['residents'] as Map?;

                      return Card(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: BorderSide(
                            color: status == 'Open' || isOverdue
                                ? AppTheme.dangerColor.withValues(alpha: 0.5)
                                : Theme.of(ctx).dividerColor,
                            width: status == 'Open' || isOverdue ? 1.4 : 1,
                          ),
                        ),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () => _openComplaintForm(context, c),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      (c['complaint_code'] as String?) ?? '',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w800),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        (c['complaint_type'] as String?) ?? '',
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                    if (isOverdue)
                                      const Padding(
                                        padding: EdgeInsets.only(right: 6),
                                        child: StatusBadge(
                                          label: 'Overdue',
                                          customColor: AppTheme.dangerColor,
                                        ),
                                      ),
                                    StatusBadge(label: status),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  (c['description'] as String?) ?? '',
                                  style: Theme.of(ctx).textTheme.bodyMedium,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  '${(c['branches'] as Map?)?['name'] ?? ''} · Reported: ${AppFormatters.date(repDt)}${dueDt != null ? ' · Due: ${AppFormatters.date(dueDt)}' : ''}',
                                  style: Theme.of(ctx).textTheme.bodySmall,
                                ),
                                if (res != null)
                                  Text(
                                    'Resident: ${res['resident_code']} · ${res['full_name']}',
                                    style: Theme.of(ctx).textTheme.bodySmall,
                                  ),
                                if ((c['assigned_to'] as String?)?.isNotEmpty ==
                                    true)
                                  Text(
                                    'Assigned To: ${c['assigned_to']}',
                                    style: Theme.of(ctx).textTheme.bodySmall,
                                  ),
                                if ((c['resolution_notes'] as String?)
                                        ?.isNotEmpty ==
                                    true)
                                  Text(
                                    'Resolution: ${c['resolution_notes']}',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: AppTheme.successColor,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                const SizedBox(height: 6),
                                AuditFooter(
                                  createdByName:
                                      c['created_by_name'] as String?,
                                  createdAt: c['created_at'],
                                  updatedByName:
                                      c['updated_by_name'] as String?,
                                  updatedAt: c['updated_at'],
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

  Future<void> _openComplaintForm(
    BuildContext context,
    Map<String, dynamic>? existing,
  ) async {
    final client = ref.read(supabaseClientProvider);
    final branches = await ref.read(branchesListProvider.future);
    final resRaw = await client
        .from('residents')
        .select('id, resident_code, full_name, branch_id')
        .neq('status', 'Vacated')
        .order('resident_code');
    final residents = List<Map<String, dynamic>>.from(resRaw);
    final staffRaw = await client
        .from('staff')
        .select('id, staff_code, full_name, role')
        .eq('status', 'Active')
        .order('staff_code');
    final staffList = List<Map<String, dynamic>>.from(staffRaw);
    if (!context.mounted) return;

    final formKey = GlobalKey<FormState>();
    String branchId = (existing?['branch_id'] as String?) ??
        ref.read(selectedBranchIdProvider) ??
        (branches.first['id'] as String);
    String? residentId = existing?['resident_id'] as String?;
    String? assignedStaffId = existing?['assigned_staff_id'] as String?;
    String complaintType = (existing?['complaint_type'] as String?) ??
        ExcelConstants.complaintTypes.first;
    String status = (existing?['status'] as String?) ?? 'Open';
    DateTime reportedDate =
        AppFormatters.parseDate(existing?['reported_date']) ?? DateTime.now();
    DateTime? dueDate = AppFormatters.parseDate(existing?['due_date']);
    DateTime? resolvedDate =
        AppFormatters.parseDate(existing?['resolved_date']);

    final descCtrl = TextEditingController(
        text: (existing?['description'] as String?) ?? '');
    final assignedCtrl = TextEditingController(
        text: (existing?['assigned_to'] as String?) ?? '');
    final resolutionCtrl = TextEditingController(
        text: (existing?['resolution_notes'] as String?) ?? '');
    bool saving = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final branchResidents =
              residents.where((r) => r['branch_id'] == branchId).toList();
          if (residentId != null &&
              !branchResidents.any((r) => r['id'] == residentId)) {
            residentId = null;
          }

          return Padding(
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
                      existing == null
                          ? 'Log Complaint / Maintenance'
                          : 'Update ${existing['complaint_code']}',
                      style: Theme.of(ctx)
                          .textTheme
                          .titleLarge
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: branchId,
                      decoration:
                          const InputDecoration(labelText: 'PG Branch'),
                      items: branches
                          .map((b) => DropdownMenuItem(
                                value: b['id'] as String,
                                child: Text(b['name'] as String),
                              ))
                          .toList(),
                      onChanged: (v) => setModalState(() {
                        branchId = v ?? branchId;
                        residentId = null;
                      }),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String?>(
                      value: residentId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                          labelText: 'Resident (Optional)'),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('General PG / Building Issue'),
                        ),
                        ...branchResidents.map((r) => DropdownMenuItem<String?>(
                              value: r['id'] as String,
                              child: Text(
                                '${r['resident_code']} · ${r['full_name']}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            )),
                      ],
                      onChanged: (v) => setModalState(() => residentId = v),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: ExcelConstants.complaintTypes
                                    .contains(complaintType)
                                ? complaintType
                                : 'Other',
                            decoration: const InputDecoration(
                                labelText: 'Complaint Type'),
                            items: ExcelConstants.complaintTypes
                                .map((t) =>
                                    DropdownMenuItem(value: t, child: Text(t)))
                                .toList(),
                            onChanged: (v) => setModalState(
                                () => complaintType = v ?? 'Other'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: status,
                            decoration:
                                const InputDecoration(labelText: 'Status'),
                            items: ExcelConstants.complaintStatuses
                                .map((s) =>
                                    DropdownMenuItem(value: s, child: Text(s)))
                                .toList(),
                            onChanged: (v) {
                              setModalState(() {
                                status = v ?? 'Open';
                                if ((status == 'Resolved' ||
                                        status == 'Closed') &&
                                    resolvedDate == null) {
                                  resolvedDate = DateTime.now();
                                }
                              });
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: descCtrl,
                      maxLines: 3,
                      decoration:
                          const InputDecoration(labelText: 'Description (વિગત)'),
                      validator: (v) =>
                          AppValidators.requiredField(v, 'Description'),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String?>(
                      value: staffList.any((s) => s['id'] == assignedStaffId)
                          ? assignedStaffId
                          : null,
                      isExpanded: true,
                      decoration: const InputDecoration(
                          labelText: 'Assign Staff Member (Optional)'),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('Custom / External Technician'),
                        ),
                        ...staffList.map((s) => DropdownMenuItem<String?>(
                              value: s['id'] as String,
                              child: Text(
                                '${s['staff_code']} · ${s['full_name']} (${s['role']})',
                                overflow: TextOverflow.ellipsis,
                              ),
                            )),
                      ],
                      onChanged: (v) => setModalState(() {
                        assignedStaffId = v;
                        if (v != null) {
                          final st = staffList.firstWhere((x) => x['id'] == v);
                          assignedCtrl.text =
                              '${st['full_name']} (${st['role']})';
                        }
                      }),
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: assignedCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Assigned To (જવાબદારી સોંપેલ)'),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final picked = await showDatePicker(
                                context: ctx,
                                initialDate: reportedDate,
                                firstDate: DateTime(2022),
                                lastDate: DateTime(2035),
                              );
                              if (picked != null) {
                                setModalState(() => reportedDate = picked);
                              }
                            },
                            icon: const Icon(Icons.event_outlined, size: 16),
                            label: Text(
                                'Rep: ${AppFormatters.date(reportedDate)}'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final picked = await showDatePicker(
                                context: ctx,
                                initialDate: dueDate ??
                                    DateTime.now().add(const Duration(days: 2)),
                                firstDate: DateTime(2022),
                                lastDate: DateTime(2035),
                              );
                              if (picked != null) {
                                setModalState(() => dueDate = picked);
                              }
                            },
                            icon: const Icon(Icons.schedule_outlined, size: 16),
                            label: Text(dueDate == null
                                ? 'Set Due Date'
                                : 'Due: ${AppFormatters.date(dueDate)}'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: resolutionCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                          labelText: 'Resolution Notes (ઉકેલ)'),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: saving
                          ? null
                          : () async {
                              if (!formKey.currentState!.validate()) return;
                              setModalState(() => saving = true);
                              try {
                                final code = existing != null
                                    ? existing['complaint_code']
                                    : await client.rpc('next_business_code',
                                        params: {
                                            'p_prefix': 'CMP',
                                            'p_separator': '-'
                                          });
                                final payload = {
                                  'complaint_code': code,
                                  'reported_date':
                                      AppFormatters.isoDate(reportedDate),
                                  'branch_id': branchId,
                                  'resident_id': residentId,
                                  'complaint_type': complaintType,
                                  'description': descCtrl.text.trim(),
                                  'status': status,
                                  'assigned_staff_id': assignedStaffId,
                                  'assigned_to': assignedCtrl.text.trim().isEmpty
                                      ? null
                                      : assignedCtrl.text.trim(),
                                  'due_date': dueDate != null
                                      ? AppFormatters.isoDate(dueDate!)
                                      : null,
                                  'resolved_date': resolvedDate != null
                                      ? AppFormatters.isoDate(resolvedDate!)
                                      : null,
                                  'resolution_notes':
                                      resolutionCtrl.text.trim().isEmpty
                                          ? null
                                          : resolutionCtrl.text.trim(),
                                };
                                if (existing == null) {
                                  await client
                                      .from('complaints')
                                      .insert(payload);
                                } else {
                                  await client
                                      .from('complaints')
                                      .update(payload)
                                      .eq('id', existing['id']);
                                }
                                ref.invalidate(complaintsListProvider);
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
                      child: Text(saving ? 'Saving...' : 'Save Complaint'),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
