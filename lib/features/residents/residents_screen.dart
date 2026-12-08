import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/config/app_config.dart';
import '../../core/network/supabase_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/bilingual_labels.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common_widgets.dart';

final residentsListProvider =
    FutureProvider<List<Map<String, dynamic>>>((ref) async {
  ref.watch(realtimeSyncTickProvider);
  final client = ref.watch(supabaseClientProvider);
  final data = await client
      .from('residents')
      .select('*, branches(name, branch_code)')
      .order('resident_code', ascending: true);
  return List<Map<String, dynamic>>.from(data);
});

class ResidentsScreen extends ConsumerStatefulWidget {
  const ResidentsScreen({super.key});

  @override
  ConsumerState<ResidentsScreen> createState() => _ResidentsScreenState();
}

class _ResidentsScreenState extends ConsumerState<ResidentsScreen> {
  final _searchCtrl = TextEditingController();
  String _statusFilter = 'All';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final residentsAsync = ref.watch(residentsListProvider);
    final branchesAsync = ref.watch(branchesListProvider);
    final selectedBranchId = ref.watch(selectedBranchIdProvider);
    final showGu = ref.watch(gujaratiLabelsProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(BilingualLabels.titleWithGu(
            'Residents', 'residents', showGu)),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.invalidate(residentsListProvider),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openAdmitResidentSheet(context),
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: const Text('Add Resident'),
      ),
      body: Column(
        children: [
          SearchFilterHeader(
            controller: _searchCtrl,
            hintText: 'Search by Resident ID, name, mobile, room...',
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
              children: ['All', ...ExcelConstants.residentStatuses].map((st) {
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
            child: residentsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => ErrorStateView(
                error: e,
                onRetry: () => ref.invalidate(residentsListProvider),
              ),
              data: (rows) {
                final q = _searchCtrl.text.trim().toLowerCase();
                final filtered = rows.where((r) {
                  if (selectedBranchId != null &&
                      r['branch_id'] != selectedBranchId) {
                    return false;
                  }
                  if (_statusFilter != 'All' &&
                      r['status'] != _statusFilter) {
                    return false;
                  }
                  if (q.isNotEmpty) {
                    final hay = [
                      r['resident_code'],
                      r['full_name'],
                      r['mobile_number'],
                      r['room_number'],
                      r['bed_code_snapshot'],
                    ].whereType<String>().join(' ').toLowerCase();
                    if (!hay.contains(q)) return false;
                  }
                  return true;
                }).toList();

                if (filtered.isEmpty) {
                  return EmptyStateView(
                    icon: Icons.people_outline_rounded,
                    title: 'No residents found',
                    subtitle:
                        'Tap "Add Resident" to admit a resident and assign an available bed.',
                    action: FilledButton.icon(
                      onPressed: () => _openAdmitResidentSheet(context),
                      icon: const Icon(Icons.person_add_alt_1_rounded),
                      label: const Text('Admit Resident'),
                    ),
                  );
                }

                return RefreshIndicator(
                  onRefresh: () async =>
                      ref.invalidate(residentsListProvider),
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (ctx, i) {
                      final r = filtered[i];
                      final branch =
                          (r['branches'] as Map?)?['name'] as String? ?? '';
                      final status = (r['status'] as String?) ?? 'Active';
                      final joinDt = AppFormatters.parseDate(r['join_date']);
                      return Card(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () => _openResidentDetail(context, r),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 9, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primaryContainer,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        (r['resident_code'] as String?) ?? '',
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 12),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        (r['full_name'] as String?) ?? '',
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium
                                            ?.copyWith(
                                                fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                    StatusBadge(label: status),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 14,
                                  runSpacing: 4,
                                  children: [
                                    Text('Branch: $branch',
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall),
                                    Text(
                                      'Bed: ${r['bed_code_snapshot'] ?? 'None'} (Room ${r['room_number'] ?? '-'})',
                                      style:
                                          Theme.of(context).textTheme.bodySmall,
                                    ),
                                    Text(
                                      'Fee: ${AppFormatters.currency(r['monthly_fee'] as num?)}/mo',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                              fontWeight: FontWeight.w700),
                                    ),
                                    Text(
                                      'Joined: ${AppFormatters.date(joinDt)}',
                                      style:
                                          Theme.of(context).textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      'Mobile: ${r['mobile_number'] ?? '-'}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            color: Theme.of(context)
                                                .colorScheme
                                                .primary,
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.call_outlined,
                                          size: 18),
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () {
                                        final mob =
                                            r['mobile_number'] as String?;
                                        if (mob != null && mob.isNotEmpty) {
                                          launchUrl(Uri.parse('tel:$mob'));
                                        }
                                      },
                                    ),
                                  ],
                                ),
                                AuditFooter(
                                  createdByName:
                                      r['created_by_name'] as String?,
                                  createdAt: r['created_at'],
                                  updatedByName:
                                      r['updated_by_name'] as String?,
                                  updatedAt: r['updated_at'],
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

  Future<void> _openAdmitResidentSheet(BuildContext context) async {
    final client = ref.read(supabaseClientProvider);
    final branches = await ref.read(branchesListProvider.future);
    final bedsRaw = await client
        .from('rooms_beds')
        .select('*, branches(name)')
        .eq('status', 'Available')
        .order('bed_code');
    final availableBeds = List<Map<String, dynamic>>.from(bedsRaw);

    if (!context.mounted) return;

    if (availableBeds.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No Available beds right now. Free a bed or add a bed in Rooms & Beds first.',
          ),
        ),
      );
      return;
    }

    final formKey = GlobalKey<FormState>();
    final codeCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final mobileCtrl = TextEditingController();
    final emergencyCtrl = TextEditingController();
    final feeCtrl = TextEditingController();
    final dueDayCtrl = TextEditingController(text: '5');
    final notesCtrl = TextEditingController();

    String selectedBranchId =
        ref.read(selectedBranchIdProvider) ?? (branches.first['id'] as String);
    String? selectedBedId;
    String status = 'Active';
    DateTime joinDate = DateTime.now();
    String? uploadedKycPath;
    bool uploadingKyc = false;
    bool saving = false;

    List<Map<String, dynamic>> bedsForBranch(String bId) =>
        availableBeds.where((b) => b['branch_id'] == bId).toList();

    final initialBranchBeds = bedsForBranch(selectedBranchId);
    if (initialBranchBeds.isNotEmpty) {
      selectedBedId = initialBranchBeds.first['id'] as String;
      final rent = (initialBranchBeds.first['monthly_rent'] as num?) ?? 0;
      if (rent > 0) feeCtrl.text = rent.toStringAsFixed(0);
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final branchBeds = bedsForBranch(selectedBranchId);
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
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Admit Resident (રહેવાસી ઉમેરો)',
                      style: Theme.of(ctx)
                          .textTheme
                          .titleLarge
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: codeCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Resident ID (leave blank for auto R001...)',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: nameCtrl,
                      decoration:
                          const InputDecoration(labelText: 'Full Name (પૂરું નામ)'),
                      validator: (v) =>
                          AppValidators.requiredField(v, 'Full Name'),
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: mobileCtrl,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                          labelText: 'Mobile Number (મોબાઇલ નંબર)'),
                      validator: AppValidators.mobileNumber,
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: emergencyCtrl,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                          labelText: 'Emergency Contact (ઇમરજન્સી સંપર્ક)'),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      value: selectedBranchId,
                      decoration:
                          const InputDecoration(labelText: 'PG Branch (PGનું નામ)'),
                      items: branches
                          .map((b) => DropdownMenuItem(
                                value: b['id'] as String,
                                child: Text(b['name'] as String),
                              ))
                          .toList(),
                      onChanged: (val) {
                        if (val == null) return;
                        setModalState(() {
                          selectedBranchId = val;
                          final nextBeds = bedsForBranch(val);
                          selectedBedId = nextBeds.isNotEmpty
                              ? nextBeds.first['id'] as String
                              : null;
                          if (nextBeds.isNotEmpty) {
                            final rent =
                                (nextBeds.first['monthly_rent'] as num?) ?? 0;
                            if (rent > 0) feeCtrl.text = rent.toStringAsFixed(0);
                          }
                        });
                      },
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      value: selectedBedId,
                      decoration: InputDecoration(
                        labelText: branchBeds.isEmpty
                            ? 'No Available Beds in this PG'
                            : 'Select Available Bed (બેડ નંબર)',
                      ),
                      items: branchBeds
                          .map((b) => DropdownMenuItem(
                                value: b['id'] as String,
                                child: Text(
                                  '${b['bed_code']} (Room ${b['room_number']} · ₹${b['monthly_rent']})',
                                ),
                              ))
                          .toList(),
                      onChanged: (val) {
                        setModalState(() {
                          selectedBedId = val;
                          final bed = branchBeds.firstWhere(
                            (b) => b['id'] == val,
                            orElse: () => {},
                          );
                          final rent = (bed['monthly_rent'] as num?) ?? 0;
                          if (rent > 0 && feeCtrl.text.isEmpty) {
                            feeCtrl.text = rent.toStringAsFixed(0);
                          }
                        });
                      },
                      validator: (v) =>
                          v == null ? 'Please select an available bed' : null,
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: feeCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                                labelText: 'Monthly Fee ₹ (માસિક ફી)'),
                            validator: (v) => AppValidators.nonNegativeNumber(
                                v, 'Monthly Fee'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            controller: dueDayCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                                labelText: 'Due Day (1-28)'),
                            validator: (v) {
                              final d = int.tryParse(v ?? '');
                              if (d == null || d < 1 || d > 28) {
                                return 'Enter 1-28';
                              }
                              return null;
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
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
                            icon: const Icon(Icons.calendar_today_outlined,
                                size: 18),
                            label: Text('Join: ${AppFormatters.date(joinDate)}'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: status,
                            decoration:
                                const InputDecoration(labelText: 'Status'),
                            items: const ['Active', 'Notice Given']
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
                      onPressed: uploadingKyc
                          ? null
                          : () async {
                              final picker = ImagePicker();
                              final file = await picker.pickImage(
                                source: ImageSource.gallery,
                                imageQuality: 75,
                              );
                              if (file == null) return;
                              setModalState(() => uploadingKyc = true);
                              try {
                                final fileName =
                                    'kyc/${DateTime.now().millisecondsSinceEpoch}_${file.name}';
                                await client.storage
                                    .from(ExcelConstants.storageBucket)
                                    .upload(fileName, File(file.path));
                                setModalState(() => uploadedKycPath = fileName);
                              } catch (e) {
                                if (ctx.mounted) {
                                  ScaffoldMessenger.of(ctx).showSnackBar(
                                    SnackBar(
                                        content: Text(friendlyErrorMessage(e))),
                                  );
                                }
                              } finally {
                                setModalState(() => uploadingKyc = false);
                              }
                            },
                      icon: const Icon(Icons.badge_outlined),
                      label: Text(
                        uploadedKycPath != null
                            ? 'KYC ID Uploaded ✓'
                            : uploadingKyc
                                ? 'Uploading KYC...'
                                : 'Upload ID Proof (Optional)',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: notesCtrl,
                      maxLines: 2,
                      decoration:
                          const InputDecoration(labelText: 'Notes (નોંધ)'),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: saving
                          ? null
                          : () async {
                              if (!formKey.currentState!.validate()) return;
                              setModalState(() => saving = true);
                              try {
                                await client.rpc(
                                  'rpc_admit_resident_with_bed',
                                  params: {
                                    'p_resident_code': codeCtrl.text.trim(),
                                    'p_full_name': nameCtrl.text.trim(),
                                    'p_mobile_number': mobileCtrl.text.trim(),
                                    'p_emergency_contact':
                                        emergencyCtrl.text.trim(),
                                    'p_bed_id': selectedBedId,
                                    'p_join_date':
                                        AppFormatters.isoDate(joinDate),
                                    'p_monthly_fee':
                                        double.parse(feeCtrl.text.trim()),
                                    'p_fee_due_day':
                                        int.parse(dueDayCtrl.text.trim()),
                                    'p_status': status,
                                    'p_id_proof_path': uploadedKycPath,
                                    'p_notes': notesCtrl.text.trim().isEmpty
                                        ? null
                                        : notesCtrl.text.trim(),
                                  },
                                );
                                ref.invalidate(residentsListProvider);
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
                      child: Text(saving ? 'Saving...' : 'Admit Resident'),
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

  Future<void> _openResidentDetail(
    BuildContext context,
    Map<String, dynamic> resident,
  ) async {
    final client = ref.read(supabaseClientProvider);
    final paymentsRaw = await client
        .from('fee_payments')
        .select()
        .eq('resident_id', resident['id'])
        .order('payment_date', ascending: false);
    final payments = List<Map<String, dynamic>>.from(paymentsRaw);

    if (!context.mounted) return;
    final status = (resident['status'] as String?) ?? 'Active';
    final isVacated = status == 'Vacated';

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.78,
        maxChildSize: 0.95,
        builder: (ctx, scrollCtrl) => ListView(
          controller: scrollCtrl,
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${resident['resident_code']} · ${resident['full_name']}',
                        style: Theme.of(ctx)
                            .textTheme
                            .titleLarge
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        '${(resident['branches'] as Map?)?['name'] ?? ''} · Bed ${resident['bed_code_snapshot'] ?? 'None'}',
                        style: Theme.of(ctx).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                StatusBadge(label: status),
              ],
            ),
            const Divider(height: 22),
            _DetailKV('Mobile', '${resident['mobile_number'] ?? '-'}'),
            _DetailKV(
                'Emergency', '${resident['emergency_contact'] ?? '-'}'),
            _DetailKV('Monthly Fee',
                AppFormatters.currency(resident['monthly_fee'] as num?)),
            _DetailKV('Fee Due Day', 'Day ${resident['fee_due_day'] ?? 5}'),
            _DetailKV(
              'Join Date',
              AppFormatters.date(
                  AppFormatters.parseDate(resident['join_date'])),
            ),
            if (resident['vacated_date'] != null)
              _DetailKV(
                'Vacated Date',
                AppFormatters.date(
                    AppFormatters.parseDate(resident['vacated_date'])),
              ),
            if ((resident['notes'] as String?)?.isNotEmpty == true)
              _DetailKV('Notes', resident['notes'] as String),
            const SizedBox(height: 10),
            if (resident['id_proof_storage_path'] != null)
              OutlinedButton.icon(
                onPressed: () async {
                  final url = await client.storage
                      .from(ExcelConstants.storageBucket)
                      .createSignedUrl(
                          resident['id_proof_storage_path'] as String, 300);
                  await launchUrl(Uri.parse(url),
                      mode: LaunchMode.externalApplication);
                },
                icon: const Icon(Icons.verified_user_outlined),
                label: const Text('View Uploaded KYC Document'),
              ),
            const SizedBox(height: 10),
            if (!isVacated)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _openEditResidentSheet(context, resident);
                    },
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Edit Info'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _openTransferBedDialog(context, resident);
                    },
                    icon: const Icon(Icons.swap_horiz_rounded),
                    label: const Text('Transfer Bed'),
                  ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.dangerColor,
                    ),
                    onPressed: () {
                      Navigator.pop(ctx);
                      _confirmVacate(context, resident);
                    },
                    icon: const Icon(Icons.logout_rounded),
                    label: const Text('Vacate Resident'),
                  ),
                ],
              ),
            const Divider(height: 24),
            Text(
              'Payment History (${payments.length})',
              style: Theme.of(ctx)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            if (payments.isEmpty)
              const Text('No fee payments recorded yet.')
            else
              ...payments.map((p) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.receipt_outlined),
                    title: Text(
                      '${AppFormatters.currency(p['amount_received'] as num?)} · ${AppFormatters.monthDisplay((p['fee_month'] as String?) ?? '')}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      '${p['payment_code']} · ${p['payment_mode']} · ${AppFormatters.date(AppFormatters.parseDate(p['payment_date']))}',
                    ),
                    trailing: Text(
                      (p['receipt_number'] as String?) ?? '',
                      style: Theme.of(ctx).textTheme.labelSmall,
                    ),
                  )),
          ],
        ),
      ),
    );
  }

  Future<void> _openEditResidentSheet(
    BuildContext context,
    Map<String, dynamic> resident,
  ) async {
    final formKey = GlobalKey<FormState>();
    final nameCtrl =
        TextEditingController(text: (resident['full_name'] as String?) ?? '');
    final mobileCtrl = TextEditingController(
        text: (resident['mobile_number'] as String?) ?? '');
    final emergCtrl = TextEditingController(
        text: (resident['emergency_contact'] as String?) ?? '');
    final feeCtrl =
        TextEditingController(text: '${resident['monthly_fee'] ?? 0}');
    final notesCtrl =
        TextEditingController(text: (resident['notes'] as String?) ?? '');
    String status = (resident['status'] as String?) ?? 'Active';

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
                    'Edit ${resident['resident_code']}',
                    style: Theme.of(ctx)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'Full Name'),
                    validator: (v) =>
                        AppValidators.requiredField(v, 'Full Name'),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: mobileCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Mobile Number'),
                    validator: AppValidators.mobileNumber,
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: emergCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Emergency Contact'),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: feeCtrl,
                    keyboardType: TextInputType.number,
                    decoration:
                        const InputDecoration(labelText: 'Monthly Fee ₹'),
                    validator: (v) =>
                        AppValidators.nonNegativeNumber(v, 'Monthly Fee'),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: status == 'Vacated' ? 'Active' : status,
                    decoration: const InputDecoration(
                        labelText: 'Status (use Vacate button to exit)'),
                    items: const ['Active', 'Notice Given']
                        .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                        .toList(),
                    onChanged: (v) =>
                        setModalState(() => status = v ?? 'Active'),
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
                        await ref
                            .read(supabaseClientProvider)
                            .from('residents')
                            .update({
                          'full_name': nameCtrl.text.trim(),
                          'mobile_number': mobileCtrl.text.trim(),
                          'emergency_contact': emergCtrl.text.trim().isEmpty
                              ? null
                              : emergCtrl.text.trim(),
                          'monthly_fee': double.parse(feeCtrl.text.trim()),
                          'status': status,
                          'notes': notesCtrl.text.trim().isEmpty
                              ? null
                              : notesCtrl.text.trim(),
                        }).eq('id', resident['id']);
                        ref.invalidate(residentsListProvider);
                        if (ctx.mounted) Navigator.pop(ctx);
                      } catch (e) {
                        if (ctx.mounted) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            SnackBar(content: Text(friendlyErrorMessage(e))),
                          );
                        }
                      }
                    },
                    child: const Text('Save Changes'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openTransferBedDialog(
    BuildContext context,
    Map<String, dynamic> resident,
  ) async {
    final client = ref.read(supabaseClientProvider);
    final bedsRaw = await client
        .from('rooms_beds')
        .select('*, branches(name)')
        .eq('status', 'Available')
        .order('bed_code');
    final beds = List<Map<String, dynamic>>.from(bedsRaw);
    if (!context.mounted) return;
    if (beds.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No available beds to transfer to.')),
      );
      return;
    }
    String selectedBedId = beds.first['id'] as String;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text('Transfer ${resident['full_name']}'),
          content: DropdownButtonFormField<String>(
            value: selectedBedId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'New Available Bed'),
            items: beds
                .map((b) => DropdownMenuItem(
                      value: b['id'] as String,
                      child: Text(
                        '${b['bed_code']} · ${(b['branches'] as Map?)?['name'] ?? ''}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ))
                .toList(),
            onChanged: (v) => setDlg(() => selectedBedId = v ?? selectedBedId),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                try {
                  await client.rpc('rpc_transfer_resident_bed', params: {
                    'p_resident_id': resident['id'],
                    'p_new_bed_id': selectedBedId,
                  });
                  ref.invalidate(residentsListProvider);
                  if (ctx.mounted) Navigator.pop(ctx);
                } catch (e) {
                  if (ctx.mounted) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      SnackBar(content: Text(friendlyErrorMessage(e))),
                    );
                  }
                }
              },
              child: const Text('Confirm Transfer'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmVacate(
    BuildContext context,
    Map<String, dynamic> resident,
  ) async {
    DateTime vacatedDate = DateTime.now();
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Vacate Resident'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'This will mark ${resident['full_name']} (${resident['resident_code']}) as Vacated and release bed ${resident['bed_code_snapshot'] ?? ''} back to Available. All payment & resident history will be preserved.',
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: ctx,
                    initialDate: vacatedDate,
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2035),
                  );
                  if (picked != null) setDlg(() => vacatedDate = picked);
                },
                icon: const Icon(Icons.calendar_today_outlined, size: 16),
                label: Text('Exit Date: ${AppFormatters.date(vacatedDate)}'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style:
                  FilledButton.styleFrom(backgroundColor: AppTheme.dangerColor),
              onPressed: () async {
                try {
                  await ref
                      .read(supabaseClientProvider)
                      .rpc('rpc_vacate_resident', params: {
                    'p_resident_id': resident['id'],
                    'p_vacated_date': AppFormatters.isoDate(vacatedDate),
                  });
                  ref.invalidate(residentsListProvider);
                  if (ctx.mounted) Navigator.pop(ctx);
                } catch (e) {
                  if (ctx.mounted) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      SnackBar(content: Text(friendlyErrorMessage(e))),
                    );
                  }
                }
              },
              child: const Text('Confirm Vacate'),
            ),
          ],
        ),
      ),
    );
  }
}

class _DetailKV extends StatelessWidget {
  final String k;
  final String v;
  const _DetailKV(this.k, this.v);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(k,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: Theme.of(context).colorScheme.outline)),
          Text(v, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}
