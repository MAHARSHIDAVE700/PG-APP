import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/config/app_config.dart';
import '../../core/network/supabase_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/bilingual_labels.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common_widgets.dart';

final foodMealsListProvider =
    FutureProvider<List<Map<String, dynamic>>>((ref) async {
  ref.watch(realtimeSyncTickProvider);
  final client = ref.watch(supabaseClientProvider);
  final data = await client
      .from('food_meals')
      .select('*, branches(name)')
      .order('meal_date', ascending: false)
      .order('created_at', ascending: false);
  return List<Map<String, dynamic>>.from(data);
});

class FoodMealsScreen extends ConsumerStatefulWidget {
  const FoodMealsScreen({super.key});

  @override
  ConsumerState<FoodMealsScreen> createState() => _FoodMealsScreenState();
}

class _FoodMealsScreenState extends ConsumerState<FoodMealsScreen> {
  final _searchCtrl = TextEditingController();
  String _slotFilter = 'All';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mealsAsync = ref.watch(foodMealsListProvider);
    final branchesAsync = ref.watch(branchesListProvider);
    final selectedBranchId = ref.watch(selectedBranchIdProvider);
    final showGu = ref.watch(gujaratiLabelsProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(BilingualLabels.titleWithGu(
            'Food & Meals', 'food_meals', showGu)),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.invalidate(foodMealsListProvider),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openMealForm(context, null),
        icon: const Icon(Icons.restaurant_menu_rounded),
        label: const Text('Add Meal'),
      ),
      body: Column(
        children: [
          SearchFilterHeader(
            controller: _searchCtrl,
            hintText: 'Search menu, cook/supplier, Meal ID...',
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
              children: ['All', ...ExcelConstants.mealSlots].map((slot) {
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text(slot),
                    selected: _slotFilter == slot,
                    onSelected: (_) => setState(() => _slotFilter = slot),
                  ),
                );
              }).toList(),
            ),
          ),
          Expanded(
            child: mealsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => ErrorStateView(
                error: e,
                onRetry: () => ref.invalidate(foodMealsListProvider),
              ),
              data: (rows) {
                final q = _searchCtrl.text.trim().toLowerCase();
                final filtered = rows.where((m) {
                  if (selectedBranchId != null &&
                      m['branch_id'] != selectedBranchId) {
                    return false;
                  }
                  if (_slotFilter != 'All' && m['meal_slot'] != _slotFilter) {
                    return false;
                  }
                  if (q.isNotEmpty) {
                    final hay = [
                      m['meal_entry_code'],
                      m['menu_items'],
                      m['cook_or_supplier'],
                      m['meal_slot'],
                    ].whereType<String>().join(' ').toLowerCase();
                    if (!hay.contains(q)) return false;
                  }
                  return true;
                }).toList();

                if (filtered.isEmpty) {
                  return EmptyStateView(
                    icon: Icons.restaurant_outlined,
                    title: 'No meal logs yet',
                    subtitle:
                        'Track daily Breakfast, Lunch, Evening Snacks, and Dinner menus, plates, and costs.',
                    action: FilledButton.icon(
                      onPressed: () => _openMealForm(context, null),
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('Add Meal Entry'),
                    ),
                  );
                }

                return RefreshIndicator(
                  onRefresh: () async => ref.invalidate(foodMealsListProvider),
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (ctx, i) {
                      final m = filtered[i];
                      final dt = AppFormatters.parseDate(m['meal_date']);
                      return Card(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () => _openMealForm(context, m),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    StatusBadge(
                                      label: (m['meal_slot'] as String?) ?? '',
                                      customColor: AppTheme.accentColor,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        AppFormatters.date(dt),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                    Text(
                                      AppFormatters.currency(
                                          m['meal_cost'] as num?),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        color: AppTheme.warningColor,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  (m['menu_items'] as String?) ?? '',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 15),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${m['meal_entry_code']} · ${(m['branches'] as Map?)?['name'] ?? ''}',
                                  style: Theme.of(ctx).textTheme.bodySmall,
                                ),
                                Text(
                                  'Required: ${m['plates_required']} plates · Served: ${m['plates_served']} plates · Cook: ${m['cook_or_supplier'] ?? '-'}',
                                  style: Theme.of(ctx).textTheme.bodySmall,
                                ),
                                const SizedBox(height: 6),
                                AuditFooter(
                                  createdByName:
                                      m['created_by_name'] as String?,
                                  createdAt: m['created_at'],
                                  updatedByName:
                                      m['updated_by_name'] as String?,
                                  updatedAt: m['updated_at'],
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

  Future<void> _openMealForm(
    BuildContext context,
    Map<String, dynamic>? existing,
  ) async {
    final branches = await ref.read(branchesListProvider.future);
    if (!context.mounted) return;

    final formKey = GlobalKey<FormState>();
    String branchId = (existing?['branch_id'] as String?) ??
        ref.read(selectedBranchIdProvider) ??
        (branches.first['id'] as String);
    String mealSlot =
        (existing?['meal_slot'] as String?) ?? ExcelConstants.mealSlots.first;
    DateTime mealDate =
        AppFormatters.parseDate(existing?['meal_date']) ?? DateTime.now();

    final menuCtrl =
        TextEditingController(text: (existing?['menu_items'] as String?) ?? '');
    final reqCtrl = TextEditingController(
        text: existing != null ? '${existing['plates_required']}' : '');
    final srvCtrl = TextEditingController(
        text: existing != null ? '${existing['plates_served']}' : '0');
    final costCtrl = TextEditingController(
        text: existing != null ? '${existing['meal_cost']}' : '0');
    final cookCtrl = TextEditingController(
        text: (existing?['cook_or_supplier'] as String?) ?? '');
    final notesCtrl =
        TextEditingController(text: (existing?['notes'] as String?) ?? '');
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
                    existing == null
                        ? 'Add Meal Entry (ભોજન એન્ટ્રી)'
                        : 'Edit ${existing['meal_entry_code']}',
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
                    onChanged: (v) =>
                        setModalState(() => branchId = v ?? branchId),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: ctx,
                              initialDate: mealDate,
                              firstDate: DateTime(2022),
                              lastDate: DateTime(2035),
                            );
                            if (picked != null) {
                              setModalState(() => mealDate = picked);
                            }
                          },
                          icon: const Icon(Icons.event_outlined, size: 18),
                          label: Text(AppFormatters.date(mealDate)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: mealSlot,
                          decoration:
                              const InputDecoration(labelText: 'Meal Slot'),
                          items: ExcelConstants.mealSlots
                              .map((s) =>
                                  DropdownMenuItem(value: s, child: Text(s)))
                              .toList(),
                          onChanged: (v) =>
                              setModalState(() => mealSlot = v ?? mealSlot),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: menuCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Menu Items (મેનુ)'),
                    validator: (v) =>
                        AppValidators.requiredField(v, 'Menu Items'),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: reqCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                              labelText: 'Plates Required'),
                          validator: (v) => AppValidators.nonNegativeInt(
                              v, 'Plates Required'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextFormField(
                          controller: srvCtrl,
                          keyboardType: TextInputType.number,
                          decoration:
                              const InputDecoration(labelText: 'Plates Served'),
                          validator: (v) => AppValidators.nonNegativeInt(
                              v, 'Plates Served'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: costCtrl,
                          keyboardType: TextInputType.number,
                          decoration:
                              const InputDecoration(labelText: 'Meal Cost ₹'),
                          validator: (v) => AppValidators.nonNegativeNumber(
                              v, 'Meal Cost'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextFormField(
                          controller: cookCtrl,
                          decoration: const InputDecoration(
                              labelText: 'Cook / Supplier'),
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
                              final code = existing != null
                                  ? existing['meal_entry_code']
                                  : await client.rpc('next_business_code',
                                      params: {
                                          'p_prefix': 'MEAL',
                                          'p_separator': '-'
                                        });
                              final payload = {
                                'meal_entry_code': code,
                                'meal_date': AppFormatters.isoDate(mealDate),
                                'branch_id': branchId,
                                'meal_slot': mealSlot,
                                'menu_items': menuCtrl.text.trim(),
                                'plates_required':
                                    int.parse(reqCtrl.text.trim()),
                                'plates_served': int.parse(srvCtrl.text.trim()),
                                'meal_cost':
                                    double.parse(costCtrl.text.trim()),
                                'cook_or_supplier': cookCtrl.text.trim().isEmpty
                                    ? null
                                    : cookCtrl.text.trim(),
                                'notes': notesCtrl.text.trim().isEmpty
                                    ? null
                                    : notesCtrl.text.trim(),
                              };
                              if (existing == null) {
                                await client.from('food_meals').insert(payload);
                              } else {
                                await client
                                    .from('food_meals')
                                    .update(payload)
                                    .eq('id', existing['id']);
                              }
                              ref.invalidate(foodMealsListProvider);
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
                    child: Text(saving ? 'Saving...' : 'Save Meal Entry'),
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
