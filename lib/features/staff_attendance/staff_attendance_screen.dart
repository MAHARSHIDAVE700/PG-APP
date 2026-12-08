import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/config/app_config.dart';
import '../../core/network/supabase_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/bilingual_labels.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common_widgets.dart';
import '../staff/staff_screen.dart';

final staffAttendanceListProvider =
    FutureProvider<List<Map<String, dynamic>>>((ref) async {
  ref.watch(realtimeSyncTickProvider);
  final client = ref.watch(supabaseClientProvider);
  final data = await client
      .from('staff_attendance')
      .select('*, branches(name), staff(staff_code, role)')
      .order('attendance_date', ascending: false)
      .order('created_at', ascending: false);
  return List<Map<String, dynamic>>.from(data);
});

class StaffAttendanceScreen extends ConsumerStatefulWidget {
  const StaffAttendanceScreen({super.key});

  @override
  ConsumerState<StaffAttendanceScreen> createState() =>
      _StaffAttendanceScreenState();
}

class _StaffAttendanceScreenState
    extends ConsumerState<StaffAttendanceScreen> {
  final _searchCtrl = TextEditingController();
  String _statusFilter = 'All';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final attAsync = ref.watch(staffAttendanceListProvider);
    final branchesAsync = ref.watch(branchesListProvider);
    final selectedBranchId = ref.watch(selectedBranchIdProvider);
    final showGu = ref.watch(gujaratiLabelsProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(BilingualLabels.titleWithGu(
            'Staff Attendance', 'staff_attendance', showGu)),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.invalidate(staffAttendanceListProvider),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openAttendanceForm(context, null),
        icon: const Icon(Icons.fact_check_outlined),
        label: const Text('Mark Attendance'),
      ),
      body: Column(
        children: [
          SearchFilterHeader(
            controller: _searchCtrl,
            hintText: 'Search staff name, ID, Attendance ID...',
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
              children: ['All', ...ExcelConstants.attendanceStatuses].map((st) {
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
            child: attAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => ErrorStateView(
                error: e,
                onRetry: () => ref.invalidate(staffAttendanceListProvider),
              ),
              data: (rows) {
                final q = _searchCtrl.text.trim().toLowerCase();
                final filtered = rows.where((a) {
                  if (selectedBranchId != null &&
                      a['branch_id'] != selectedBranchId) {
                    return false;
                  }
                  if (_statusFilter != 'All' &&
                      a['status'] != _statusFilter) {
                    return false;
                  }
                  if (q.isNotEmpty) {
                    final staffCode =
                        ((a['staff'] as Map?)?['staff_code'] as String?) ?? '';
                    final hay = [
                      a['attendance_code'],
                      a['staff_name_snapshot'],
                      staffCode,
                      a['shift'],
                    ].whereType<String>().join(' ').toLowerCase();
                    if (!hay.contains(q)) return false;
                  }
                  return true;
                }).toList();

                if (filtered.isEmpty) {
                  return EmptyStateView(
                    icon: Icons.event_available_outlined,
                    title: 'No attendance records found',
                    subtitle:
                        'Tap "Mark Attendance" to record daily staff shifts, in/out times, and leaves.',
                    action: FilledButton.icon(
                      onPressed: () => _openAttendanceForm(context, null),
                      icon: const Icon(Icons.fact_check_outlined),
                      label: const Text('Mark Attendance'),
                    ),
                  );
                }

                return RefreshIndicator(
                  onRefresh: () async =>
                      ref.invalidate(staffAttendanceListProvider),
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (ctx, i) {
                      final a = filtered[i];
                      final dt = AppFormatters.parseDate(a['attendance_date']);
                      final staffMap = a['staff'] as Map?;
                      final branchName =
                          (a['branches'] as Map?)?['name'] as String? ??
                              'All Branches';

                      return Card(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () => _openAttendanceForm(context, a),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${a['staff_name_snapshot']} (${staffMap?['staff_code'] ?? ''})',
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 15),
                                      ),
                                    ),
                                    StatusBadge(
                                        label: (a['status'] as String?) ??
                                            'Present'),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${a['attendance_code']} · ${AppFormatters.date(dt)} · ${a['shift']} · $branchName',
                                  style: Theme.of(ctx).textTheme.bodySmall,
                                ),
                                if (a['in_time'] != null ||
                                    a['out_time'] != null)
                                  Text(
                                    'In: ${a['in_time'] ?? '-'}  |  Out: ${a['out_time'] ?? '-'}',
                                    style: Theme.of(ctx).textTheme.bodySmall,
                                  ),
                                const SizedBox(height: 6),
                                AuditFooter(
                                  createdByName:
                                      a['created_by_name'] as String?,
                                  createdAt: a['created_at'],
                                  updatedByName:
                                      a['updated_by_name'] as String?,
                                  updatedAt: a['updated_at'],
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

  Future<void> _openAttendanceForm(
    BuildContext context,
    Map<String, dynamic>? existing,
  ) async {
    final staffList = await ref.read(staffListProvider.future);
    final activeStaff = staffList
        .where((s) => s['status'] == 'Active' || s['id'] == existing?['staff_id'])
        .toList();
    final branches = await ref.read(branchesListProvider.future);
    if (!context.mounted) return;

    if (activeStaff.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add active staff members first.')),
      );
      return;
    }

    final formKey = GlobalKey<FormState>();
    String staffId =
        (existing?['staff_id'] as String?) ?? (activeStaff.first['id'] as String);
    String? branchId = existing?['branch_id'] as String? ??
        (activeStaff.first['branch_id'] as String?);
    DateTime attDate =
        AppFormatters.parseDate(existing?['attendance_date']) ?? DateTime.now();
    String shift =
        (existing?['shift'] as String?) ?? ExcelConstants.staffShifts.first;
    String status = (existing?['status'] as String?) ??
        ExcelConstants.attendanceStatuses.first;
    final inTimeCtrl =
        TextEditingController(text: (existing?['in_time'] as String?) ?? '09:00');
    final outTimeCtrl =
        TextEditingController(text: (existing?['out_time'] as String?) ?? '18:00');
    final notesCtrl =
        TextEditingController(text: (existing?['notes'] as String?) ?? '');
    bool saving = false;

    String formatTime24(TimeOfDay t) =>
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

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
                  existing == null
                      ? 'Mark Staff Attendance'
                      : 'Edit ${existing['attendance_code']}',
                  style: Theme.of(ctx)
                      .textTheme
                      .titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: staffId,
                  decoration: const InputDecoration(labelText: 'Staff Member'),
                  items: activeStaff
                      .map((s) => DropdownMenuItem(
                            value: s['id'] as String,
                            child: Text('${s['staff_code']} · ${s['full_name']}'),
                          ))
                      .toList(),
                  onChanged: existing == null
                      ? (v) {
                          if (v == null) return;
                          final s = activeStaff.firstWhere((x) => x['id'] == v);
                          setModalState(() {
                            staffId = v;
                            branchId = s['branch_id'] as String?;
                          });
                        }
                      : null,
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String?>(
                  value: branchId,
                  decoration: const InputDecoration(labelText: 'Branch'),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('All Branches (Common)'),
                    ),
                    ...branches.map((b) => DropdownMenuItem<String?>(
                          value: b['id'] as String,
                          child: Text(b['name'] as String),
                        )),
                  ],
                  onChanged: (v) => setModalState(() => branchId = v),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: existing == null
                            ? () async {
                                final picked = await showDatePicker(
                                  context: ctx,
                                  initialDate: attDate,
                                  firstDate: DateTime(2022),
                                  lastDate: DateTime(2035),
                                );
                                if (picked != null) {
                                  setModalState(() => attDate = picked);
                                }
                              }
                            : null,
                        icon: const Icon(Icons.event_outlined, size: 18),
                        label: Text(AppFormatters.date(attDate)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: shift,
                        decoration: const InputDecoration(labelText: 'Shift'),
                        items: ExcelConstants.staffShifts
                            .map((s) =>
                                DropdownMenuItem(value: s, child: Text(s)))
                            .toList(),
                        onChanged: (v) =>
                            setModalState(() => shift = v ?? shift),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: status,
                  decoration:
                      const InputDecoration(labelText: 'Attendance Status'),
                  items: ExcelConstants.attendanceStatuses
                      .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                      .toList(),
                  onChanged: (v) =>
                      setModalState(() => status = v ?? 'Present'),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: inTimeCtrl,
                        decoration: InputDecoration(
                          labelText: 'In Time (HH:MM)',
                          suffixIcon: IconButton(
                            icon: const Icon(Icons.access_time_rounded, size: 18),
                            onPressed: () async {
                              final picked = await showTimePicker(
                                context: ctx,
                                initialTime: const TimeOfDay(hour: 9, minute: 0),
                              );
                              if (picked != null) {
                                setModalState(
                                    () => inTimeCtrl.text = formatTime24(picked));
                              }
                            },
                          ),
                        ),
                        validator: (v) => AppValidators.time24h(v, 'In Time'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: outTimeCtrl,
                        decoration: InputDecoration(
                          labelText: 'Out Time (HH:MM)',
                          suffixIcon: IconButton(
                            icon: const Icon(Icons.access_time_rounded, size: 18),
                            onPressed: () async {
                              final picked = await showTimePicker(
                                context: ctx,
                                initialTime:
                                    const TimeOfDay(hour: 18, minute: 0),
                              );
                              if (picked != null) {
                                setModalState(
                                    () => outTimeCtrl.text = formatTime24(picked));
                              }
                            },
                          ),
                        ),
                        validator: (v) => AppValidators.time24h(v, 'Out Time'),
                      ),
                    ),
                  ],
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
                            final staff = activeStaff
                                .firstWhere((s) => s['id'] == staffId);
                            final code = existing != null
                                ? existing['attendance_code']
                                : await client.rpc('next_business_code',
                                    params: {
                                        'p_prefix': 'ATT',
                                        'p_separator': '-'
                                      });
                            final payload = {
                              'attendance_code': code,
                              'attendance_date': AppFormatters.isoDate(attDate),
                              'staff_id': staffId,
                              'staff_name_snapshot': staff['full_name'],
                              'branch_id': branchId,
                              'shift': shift,
                              'in_time': inTimeCtrl.text.trim().isEmpty
                                  ? null
                                  : inTimeCtrl.text.trim(),
                              'out_time': outTimeCtrl.text.trim().isEmpty
                                  ? null
                                  : outTimeCtrl.text.trim(),
                              'status': status,
                              'notes': notesCtrl.text.trim().isEmpty
                                  ? null
                                  : notesCtrl.text.trim(),
                            };
                            if (existing == null) {
                              await client
                                  .from('staff_attendance')
                                  .insert(payload);
                            } else {
                              await client
                                  .from('staff_attendance')
                                  .update(payload)
                                  .eq('id', existing['id']);
                            }
                            ref.invalidate(staffAttendanceListProvider);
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
                  child: Text(saving ? 'Saving...' : 'Save Attendance'),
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
