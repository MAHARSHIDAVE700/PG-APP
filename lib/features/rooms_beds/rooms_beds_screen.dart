import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/config/app_config.dart';
import '../../core/network/supabase_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/bilingual_labels.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common_widgets.dart';

final roomsBedsListProvider =
    FutureProvider<List<Map<String, dynamic>>>((ref) async {
  ref.watch(realtimeSyncTickProvider);
  final client = ref.watch(supabaseClientProvider);
  final data = await client
      .from('rooms_beds')
      .select(
          '*, branches(name, branch_code), residents!rooms_beds_current_resident_id_fkey(resident_code, full_name)')
      .order('bed_code', ascending: true);
  return List<Map<String, dynamic>>.from(data);
});

class RoomsBedsScreen extends ConsumerStatefulWidget {
  const RoomsBedsScreen({super.key});

  @override
  ConsumerState<RoomsBedsScreen> createState() => _RoomsBedsScreenState();
}

class _RoomsBedsScreenState extends ConsumerState<RoomsBedsScreen> {
  final _searchCtrl = TextEditingController();
  String _statusFilter = 'All';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bedsAsync = ref.watch(roomsBedsListProvider);
    final branchesAsync = ref.watch(branchesListProvider);
    final selectedBranchId = ref.watch(selectedBranchIdProvider);
    final showGu = ref.watch(gujaratiLabelsProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(BilingualLabels.titleWithGu(
            'Rooms & Beds', 'rooms_beds', showGu)),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.invalidate(roomsBedsListProvider),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openBedForm(context, null),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add Bed'),
      ),
      body: Column(
        children: [
          SearchFilterHeader(
            controller: _searchCtrl,
            hintText: 'Search Bed ID (PG1-R01-B01), room, resident...',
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
              children: ['All', ...ExcelConstants.bedStatuses].map((st) {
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
            child: bedsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => ErrorStateView(
                error: e,
                onRetry: () => ref.invalidate(roomsBedsListProvider),
              ),
              data: (beds) {
                final q = _searchCtrl.text.trim().toLowerCase();
                final filtered = beds.where((b) {
                  if (selectedBranchId != null &&
                      b['branch_id'] != selectedBranchId) {
                    return false;
                  }
                  if (_statusFilter != 'All' && b['status'] != _statusFilter) {
                    return false;
                  }
                  if (q.isNotEmpty) {
                    final res = b['residents'] as Map?;
                    final hay = [
                      b['bed_code'],
                      b['room_number'],
                      res?['resident_code'],
                      res?['full_name'],
                    ].whereType<String>().join(' ').toLowerCase();
                    if (!hay.contains(q)) return false;
                  }
                  return true;
                }).toList();

                final occCount =
                    filtered.where((b) => b['status'] == 'Occupied').length;
                final availCount =
                    filtered.where((b) => b['status'] == 'Available').length;
                final maintCount =
                    filtered.where((b) => b['status'] == 'Maintenance').length;

                if (filtered.isEmpty) {
                  return EmptyStateView(
                    icon: Icons.bed_outlined,
                    title: 'No beds match your filter',
                    subtitle:
                        'Add a physical bed with a unique Bed ID or clear your filters.',
                    action: FilledButton.icon(
                      onPressed: () => _openBedForm(context, null),
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('Add Physical Bed'),
                    ),
                  );
                }

                return RefreshIndicator(
                  onRefresh: () async =>
                      ref.invalidate(roomsBedsListProvider),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
                    children: [
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceAround,
                            children: [
                              _CountChip('Showing', '${filtered.length}',
                                  Theme.of(context).colorScheme.primary),
                              _CountChip('Available', '$availCount',
                                  AppTheme.successColor),
                              _CountChip(
                                  'Occupied', '$occCount', AppTheme.infoColor),
                              _CountChip('Maint.', '$maintCount',
                                  AppTheme.warningColor),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      ...filtered.map((b) {
                        final status = (b['status'] as String?) ?? 'Available';
                        final branchName =
                            (b['branches'] as Map?)?['name'] as String? ?? '';
                        final res = b['residents'] as Map?;
                        final color = AppTheme.statusColor(status);

                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Card(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                              side: BorderSide(
                                color: color.withValues(alpha: 0.45),
                                width: 1.2,
                              ),
                            ),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: () => _openBedForm(context, b),
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(Icons.bed_rounded,
                                            color: color, size: 22),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            '${b['bed_code']} · Room ${b['room_number']}',
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleSmall
                                                ?.copyWith(
                                                    fontWeight: FontWeight.w800),
                                          ),
                                        ),
                                        StatusBadge(label: status),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Expanded(
                                          child: Text(
                                            branchName,
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall,
                                          ),
                                        ),
                                        Text(
                                          '${AppFormatters.currency(b['monthly_rent'] as num?)}/mo',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w700),
                                        ),
                                      ],
                                    ),
                                    if (res != null) ...[
                                      const SizedBox(height: 6),
                                      Text(
                                        'Resident: ${res['resident_code']} · ${res['full_name']}',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .primary,
                                        ),
                                      ),
                                    ],
                                    if ((b['notes'] as String?)?.isNotEmpty ==
                                        true) ...[
                                      const SizedBox(height: 4),
                                      Text(
                                        'Notes: ${b['notes']}',
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall,
                                      ),
                                    ],
                                    const SizedBox(height: 6),
                                    AuditFooter(
                                      createdByName:
                                          b['created_by_name'] as String?,
                                      createdAt: b['created_at'],
                                      updatedByName:
                                          b['updated_by_name'] as String?,
                                      updatedAt: b['updated_at'],
                                    ),
                                  ],
                                ),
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
          ),
        ],
      ),
    );
  }

  Future<void> _openBedForm(
    BuildContext context,
    Map<String, dynamic>? existing,
  ) async {
    final branches = await ref.read(branchesListProvider.future);
    if (!context.mounted) return;

    final formKey = GlobalKey<FormState>();
    String branchId = (existing?['branch_id'] as String?) ??
        ref.read(selectedBranchIdProvider) ??
        (branches.first['id'] as String);
    final roomCtrl = TextEditingController(
        text: (existing?['room_number'] as String?) ?? '');
    final bedCodeCtrl =
        TextEditingController(text: (existing?['bed_code'] as String?) ?? '');
    final rentCtrl = TextEditingController(
        text: existing != null ? '${existing['monthly_rent'] ?? 0}' : '0');
    final notesCtrl =
        TextEditingController(text: (existing?['notes'] as String?) ?? '');
    final isOccupied = existing?['status'] == 'Occupied';
    String status = (existing?['status'] as String?) ?? 'Available';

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
                        ? 'Add Physical Bed'
                        : 'Edit ${existing['bed_code']}',
                    style: Theme.of(ctx)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: branchId,
                    decoration: const InputDecoration(labelText: 'PG Branch'),
                    items: branches
                        .map((b) => DropdownMenuItem(
                              value: b['id'] as String,
                              child: Text(b['name'] as String),
                            ))
                        .toList(),
                    onChanged: existing == null
                        ? (v) => setModalState(() => branchId = v ?? branchId)
                        : null,
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: roomCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Room Number (e.g. R01)'),
                    validator: (v) =>
                        AppValidators.requiredField(v, 'Room Number'),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: bedCodeCtrl,
                    enabled: existing == null,
                    decoration: const InputDecoration(
                        labelText: 'Unique Bed ID (e.g. PG1-R01-B01)'),
                    validator: (v) => AppValidators.requiredField(v, 'Bed ID'),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: rentCtrl,
                    keyboardType: TextInputType.number,
                    decoration:
                        const InputDecoration(labelText: 'Monthly Rent ₹'),
                    validator: (v) =>
                        AppValidators.nonNegativeNumber(v, 'Monthly Rent'),
                  ),
                  const SizedBox(height: 10),
                  if (isOccupied)
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppTheme.infoColor.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Text(
                        'Bed is currently Occupied. To release it, vacate or transfer the resident from the Residents screen.',
                        style: TextStyle(fontSize: 12.5),
                      ),
                    )
                  else
                    DropdownButtonFormField<String>(
                      value: status,
                      decoration: const InputDecoration(labelText: 'Status'),
                      items: const ['Available', 'Maintenance']
                          .map((s) =>
                              DropdownMenuItem(value: s, child: Text(s)))
                          .toList(),
                      onChanged: (v) =>
                          setModalState(() => status = v ?? 'Available'),
                    ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: notesCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: 'Notes'),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () async {
                      if (!formKey.currentState!.validate()) return;
                      try {
                        final client = ref.read(supabaseClientProvider);
                        final payload = {
                          'branch_id': branchId,
                          'room_number': roomCtrl.text.trim(),
                          'bed_code': bedCodeCtrl.text.trim().toUpperCase(),
                          'monthly_rent': double.parse(rentCtrl.text.trim()),
                          'notes': notesCtrl.text.trim().isEmpty
                              ? null
                              : notesCtrl.text.trim(),
                          if (!isOccupied) 'status': status,
                        };
                        if (existing == null) {
                          await client.from('rooms_beds').insert(payload);
                        } else {
                          await client
                              .from('rooms_beds')
                              .update(payload)
                              .eq('id', existing['id']);
                          final residentId =
                              existing['current_resident_id'] as String?;
                          if (residentId != null &&
                              roomCtrl.text.trim() != existing['room_number']) {
                            await client
                                .from('residents')
                                .update({'room_number': roomCtrl.text.trim()})
                                .eq('id', residentId);
                          }
                        }
                        ref.invalidate(roomsBedsListProvider);
                        if (ctx.mounted) Navigator.pop(ctx);
                      } catch (e) {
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
                    child: Text(existing == null ? 'Create Bed' : 'Save Bed'),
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

class _CountChip extends StatelessWidget {
  final String label;
  final String count;
  final Color color;
  const _CountChip(this.label, this.count, this.color);

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          count,
          style: TextStyle(
              fontWeight: FontWeight.w800, fontSize: 16, color: color),
        ),
        Text(label, style: Theme.of(context).textTheme.labelSmall),
      ],
    );
  }
}
