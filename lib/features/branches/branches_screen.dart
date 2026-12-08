import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/network/supabase_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/bilingual_labels.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common_widgets.dart';

final branchesDetailProvider =
    FutureProvider<List<Map<String, dynamic>>>((ref) async {
  ref.watch(realtimeSyncTickProvider);
  final client = ref.watch(supabaseClientProvider);
  final data = await client
      .from('branches')
      .select()
      .order('branch_code');
  return List<Map<String, dynamic>>.from(data);
});

class BranchesScreen extends ConsumerWidget {
  const BranchesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final branchesAsync = ref.watch(branchesDetailProvider);
    final showGu = ref.watch(gujaratiLabelsProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(BilingualLabels.titleWithGu(
            'PG Branches', 'branches', showGu)),
        actions: [
          IconButton(
            icon: const Icon(Icons.add_business_rounded),
            tooltip: 'Add Branch',
            onPressed: () => _openBranchForm(context, ref, null),
          ),
        ],
      ),
      body: branchesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorStateView(
          error: e,
          onRetry: () => ref.invalidate(branchesDetailProvider),
        ),
        data: (branches) {
          final totalCap = branches.fold<int>(
              0, (sum, b) => sum + ((b['bed_capacity'] as num?)?.toInt() ?? 0));

          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(branchesDetailProvider),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  color: Theme.of(context)
                      .colorScheme
                      .primaryContainer
                      .withValues(alpha: 0.4),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '${branches.length} PG Branches',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          'Total Capacity: $totalCap beds',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                ...branches.map((b) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .primaryContainer,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    (b['branch_code'] as String?) ?? '',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    (b['name'] as String?) ?? '',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w800),
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.edit_outlined),
                                  onPressed: () =>
                                      _openBranchForm(context, ref, b),
                                ),
                              ],
                            ),
                            const Divider(height: 18),
                            _InfoRow('Bed Capacity',
                                '${b['bed_capacity'] ?? 0} beds'),
                            _InfoRow('Manager',
                                (b['manager_name'] as String?) ?? '-'),
                            _InfoRow('Contact',
                                (b['contact_number'] as String?) ?? '-'),
                            _InfoRow(
                                'Address', (b['address'] as String?) ?? '-'),
                            if ((b['notes'] as String?)?.isNotEmpty == true)
                              _InfoRow('Notes', b['notes'] as String),
                            const SizedBox(height: 8),
                            AuditFooter(
                              createdByName: b['created_by_name'] as String?,
                              createdAt: b['created_at'],
                              updatedByName: b['updated_by_name'] as String?,
                              updatedAt: b['updated_at'],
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

  Future<void> _openBranchForm(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic>? existing,
  ) async {
    final formKey = GlobalKey<FormState>();
    final codeCtrl =
        TextEditingController(text: (existing?['branch_code'] as String?) ?? '');
    final nameCtrl =
        TextEditingController(text: (existing?['name'] as String?) ?? '');
    final capCtrl = TextEditingController(
        text: existing != null ? '${existing['bed_capacity']}' : '');
    final mgrCtrl = TextEditingController(
        text: (existing?['manager_name'] as String?) ?? 'Common Manager');
    final phoneCtrl = TextEditingController(
        text: (existing?['contact_number'] as String?) ?? '');
    final addrCtrl =
        TextEditingController(text: (existing?['address'] as String?) ?? '');
    final notesCtrl =
        TextEditingController(text: (existing?['notes'] as String?) ?? '');

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => Padding(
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
                  existing == null ? 'Add PG Branch' : 'Edit PG Branch',
                  style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: codeCtrl,
                  enabled: existing == null,
                  decoration: const InputDecoration(
                    labelText: 'Branch Code (e.g. PG4)',
                  ),
                  validator: (v) =>
                      AppValidators.requiredField(v, 'Branch Code'),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'PG Branch Name (PGનું નામ)',
                  ),
                  validator: (v) =>
                      AppValidators.requiredField(v, 'Branch Name'),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: capCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Bed Capacity (બેડની સંખ્યા)',
                  ),
                  validator: (v) =>
                      AppValidators.nonNegativeInt(v, 'Bed Capacity'),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: mgrCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Manager (મેનેજર)',
                  ),
                  validator: (v) => AppValidators.requiredField(v, 'Manager'),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Contact Number (સંપર્ક નંબર)',
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: addrCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Address (સરનામું)',
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: notesCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Notes (નોંધ)',
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () async {
                    if (!formKey.currentState!.validate()) return;
                    try {
                      final client = ref.read(supabaseClientProvider);
                      final payload = {
                        'branch_code': codeCtrl.text.trim().toUpperCase(),
                        'name': nameCtrl.text.trim(),
                        'bed_capacity': int.parse(capCtrl.text.trim()),
                        'manager_name': mgrCtrl.text.trim(),
                        'contact_number': phoneCtrl.text.trim().isEmpty
                            ? null
                            : phoneCtrl.text.trim(),
                        'address': addrCtrl.text.trim().isEmpty
                            ? null
                            : addrCtrl.text.trim(),
                        'notes': notesCtrl.text.trim().isEmpty
                            ? null
                            : notesCtrl.text.trim(),
                      };

                      if (existing == null) {
                        await client.from('branches').insert(payload);
                      } else {
                        await client
                            .from('branches')
                            .update(payload)
                            .eq('id', existing['id']);
                      }

                      ref.invalidate(branchesDetailProvider);
                      ref.invalidate(branchesListProvider);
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
                  child: Text(
                      existing == null ? 'Create Branch' : 'Save Changes'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _InfoRow(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.outline,
                  ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
