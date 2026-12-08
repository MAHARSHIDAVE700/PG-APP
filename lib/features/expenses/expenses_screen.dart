import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/config/app_config.dart';
import '../../core/network/supabase_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/bilingual_labels.dart';
import '../../core/utils/export_service.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common_widgets.dart';

final expensesListProvider =
    FutureProvider<List<Map<String, dynamic>>>((ref) async {
  ref.watch(realtimeSyncTickProvider);
  final client = ref.watch(supabaseClientProvider);
  final data = await client
      .from('expenses')
      .select('*, branches(name)')
      .order('expense_date', ascending: false)
      .order('created_at', ascending: false);
  return List<Map<String, dynamic>>.from(data);
});

class ExpensesScreen extends ConsumerStatefulWidget {
  const ExpensesScreen({super.key});

  @override
  ConsumerState<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends ConsumerState<ExpensesScreen> {
  final _searchCtrl = TextEditingController();
  String _categoryFilter = 'All';
  String _monthFilter = AppFormatters.monthKey(DateTime.now());

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final expensesAsync = ref.watch(expensesListProvider);
    final branchesAsync = ref.watch(branchesListProvider);
    final selectedBranchId = ref.watch(selectedBranchIdProvider);
    final showGu = ref.watch(gujaratiLabelsProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(
            BilingualLabels.titleWithGu('Expenses', 'expenses', showGu)),
        actions: [
          TextButton.icon(
            onPressed: () async {
              final init = DateTime.tryParse('$_monthFilter-01') ?? DateTime.now();
              final picked = await showDatePicker(
                context: context,
                initialDate: init,
                firstDate: DateTime(2022),
                lastDate: DateTime(2035),
              );
              if (picked != null) {
                setState(() => _monthFilter = AppFormatters.monthKey(picked));
              }
            },
            icon: const Icon(Icons.calendar_month_rounded, size: 18),
            label: Text(AppFormatters.monthDisplay(_monthFilter)),
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.download_rounded),
            tooltip: 'Export Expenses',
            onSelected: (val) async {
              final rows = ref.read(expensesListProvider).valueOrNull ?? [];
              final monthRows = _filterRows(rows, selectedBranchId);
              final branches = await ref.read(branchesListProvider.future);
              final branchLabel = selectedBranchId == null
                  ? 'All_3_PGs'
                  : (branches.firstWhere(
                              (b) => b['id'] == selectedBranchId)['branch_code']
                          as String? ??
                      'Branch');
              if (val == 'pdf') {
                final total = FinanceCalculator.totalExpenses(monthRows);
                await ExportService.shareExpensesPdf(
                  monthKey: _monthFilter,
                  branchLabel: branchLabel,
                  totalExpenses: total,
                  expenses: monthRows,
                );
              } else {
                await ExportService.exportCsvFile(
                  fileName: 'Expenses_${_monthFilter}_$branchLabel.csv',
                  headers: [
                    'Expense ID',
                    'Date',
                    'Branch',
                    'Category',
                    'Amount',
                    'Paid To',
                    'Payment Mode',
                    'Bill Reference',
                    'Entered By',
                    'Notes',
                  ],
                  rows: monthRows
                      .map((e) => [
                            e['expense_code'] ?? '',
                            e['expense_date'] ?? '',
                            (e['branches'] as Map?)?['name'] ?? '',
                            e['category'] ?? '',
                            e['amount'] ?? 0,
                            e['paid_to'] ?? '',
                            e['payment_mode'] ?? '',
                            e['bill_reference'] ?? '',
                            e['entered_by_name'] ?? '',
                            e['notes'] ?? '',
                          ])
                      .toList(),
                );
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'pdf',
                child: Text('Export Expenses PDF'),
              ),
              PopupMenuItem(
                value: 'csv',
                child: Text('Export Expenses CSV'),
              ),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openAddExpenseSheet(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add Expense'),
      ),
      body: Column(
        children: [
          SearchFilterHeader(
            controller: _searchCtrl,
            hintText: 'Search Expense ID, payee, bill ref, notes...',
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
              children: ['All', ...ExcelConstants.expenseCategories].map((c) {
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text(c),
                    selected: _categoryFilter == c,
                    onSelected: (_) => setState(() => _categoryFilter = c),
                  ),
                );
              }).toList(),
            ),
          ),
          Expanded(
            child: expensesAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => ErrorStateView(
                error: e,
                onRetry: () => ref.invalidate(expensesListProvider),
              ),
              data: (rows) {
                final filtered = _filterRows(rows, selectedBranchId);
                final total = filtered.fold<num>(
                    0, (s, e) => s + ((e['amount'] as num?) ?? 0));

                if (filtered.isEmpty) {
                  return EmptyStateView(
                    icon: Icons.receipt_outlined,
                    title:
                        'No expenses for ${AppFormatters.monthDisplay(_monthFilter)}',
                    subtitle:
                        'Tap "Add Expense" to log branch bills, groceries, salaries, or repairs.',
                  );
                }

                return RefreshIndicator(
                  onRefresh: () async =>
                      ref.invalidate(expensesListProvider),
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
                    itemCount: filtered.length + 1,
                    itemBuilder: (ctx, idx) {
                      if (idx == 0) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Card(
                            color:
                                AppTheme.warningColor.withValues(alpha: 0.12),
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    '${filtered.length} Expenses (${AppFormatters.monthDisplay(_monthFilter)})',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700),
                                  ),
                                  Text(
                                    AppFormatters.currency(total),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 17,
                                      color: AppTheme.warningColor,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }

                      final e = filtered[idx - 1];
                      final dt = AppFormatters.parseDate(e['expense_date']);
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Card(
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    StatusBadge(
                                      label: (e['category'] as String?) ?? '',
                                      customColor: AppTheme.warningColor,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        (e['paid_to'] as String?) ?? '',
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 15),
                                      ),
                                    ),
                                    Text(
                                      AppFormatters.currency(
                                          e['amount'] as num?),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 16,
                                        color: AppTheme.dangerColor,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  '${e['expense_code']} · ${(e['branches'] as Map?)?['name'] ?? ''} · ${AppFormatters.date(dt)}',
                                  style: Theme.of(ctx).textTheme.bodySmall,
                                ),
                                Text(
                                  'Mode: ${e['payment_mode']} · Ref: ${e['bill_reference'] ?? '-'} · Entered by ${e['entered_by_name']}',
                                  style: Theme.of(ctx).textTheme.bodySmall,
                                ),
                                if ((e['notes'] as String?)?.isNotEmpty == true)
                                  Text('Notes: ${e['notes']}',
                                      style: Theme.of(ctx).textTheme.bodySmall),
                                if (e['bill_attachment_path'] != null)
                                  Align(
                                    alignment: Alignment.centerRight,
                                    child: TextButton.icon(
                                      onPressed: () async {
                                        final url = await ref
                                            .read(supabaseClientProvider)
                                            .storage
                                            .from(ExcelConstants.storageBucket)
                                            .createSignedUrl(
                                                e['bill_attachment_path']
                                                    as String,
                                                300);
                                        await launchUrl(Uri.parse(url),
                                            mode:
                                                LaunchMode.externalApplication);
                                      },
                                      icon: const Icon(Icons.image_outlined,
                                          size: 16),
                                      label: const Text('View Bill'),
                                    ),
                                  ),
                                AuditFooter(
                                  createdByName:
                                      e['created_by_name'] as String?,
                                  createdAt: e['created_at'],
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

  List<Map<String, dynamic>> _filterRows(
    List<Map<String, dynamic>> rows,
    String? selectedBranchId,
  ) {
    final q = _searchCtrl.text.trim().toLowerCase();
    return rows.where((e) {
      if (selectedBranchId != null && e['branch_id'] != selectedBranchId) {
        return false;
      }
      final dt = AppFormatters.parseDate(e['expense_date']);
      if (dt == null || AppFormatters.monthKey(dt) != _monthFilter) {
        return false;
      }
      if (_categoryFilter != 'All' && e['category'] != _categoryFilter) {
        return false;
      }
      if (q.isNotEmpty) {
        final hay = [
          e['expense_code'],
          e['paid_to'],
          e['bill_reference'],
          e['category'],
          e['notes'],
        ].whereType<String>().join(' ').toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();
  }

  Future<void> _openAddExpenseSheet(BuildContext context) async {
    final branches = await ref.read(branchesListProvider.future);
    if (!context.mounted) return;

    final formKey = GlobalKey<FormState>();
    String branchId = ref.read(selectedBranchIdProvider) ??
        (branches.first['id'] as String);
    String category = ExcelConstants.expenseCategories.first;
    String paymentMode = 'UPI';
    DateTime expenseDate = DateTime.now();
    final amountCtrl = TextEditingController();
    final paidToCtrl = TextEditingController();
    final billRefCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    String? billImagePath;
    bool uploading = false;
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
                    'Add Expense (ખર્ચ ઉમેરો)',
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
                  DropdownButtonFormField<String>(
                    value: category,
                    decoration: const InputDecoration(
                        labelText: 'Expense Category (ખર્ચનો પ્રકાર)'),
                    items: ExcelConstants.expenseCategories
                        .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                        .toList(),
                    onChanged: (v) =>
                        setModalState(() => category = v ?? category),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: amountCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Amount ₹'),
                    validator: (v) =>
                        AppValidators.positiveNumber(v, 'Amount'),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: paidToCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Paid To (કોને ચૂકવ્યું)'),
                    validator: (v) =>
                        AppValidators.requiredField(v, 'Paid To'),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: paymentMode,
                          decoration:
                              const InputDecoration(labelText: 'Payment Mode'),
                          items: ExcelConstants.paymentModes
                              .map((m) =>
                                  DropdownMenuItem(value: m, child: Text(m)))
                              .toList(),
                          onChanged: (v) =>
                              setModalState(() => paymentMode = v ?? 'UPI'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: ctx,
                              initialDate: expenseDate,
                              firstDate: DateTime(2022),
                              lastDate: DateTime(2035),
                            );
                            if (picked != null) {
                              setModalState(() => expenseDate = picked);
                            }
                          },
                          icon: const Icon(Icons.event_outlined, size: 18),
                          label: Text(AppFormatters.date(expenseDate)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: billRefCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Bill / Reference Number'),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: uploading
                        ? null
                        : () async {
                            final picker = ImagePicker();
                            final file = await picker.pickImage(
                              source: ImageSource.gallery,
                              imageQuality: 75,
                            );
                            if (file == null) return;
                            setModalState(() => uploading = true);
                            try {
                              final path =
                                  'bills/${DateTime.now().millisecondsSinceEpoch}_${file.name}';
                              await ref
                                  .read(supabaseClientProvider)
                                  .storage
                                  .from(ExcelConstants.storageBucket)
                                  .upload(path, File(file.path));
                              setModalState(() => billImagePath = path);
                            } catch (e) {
                              if (ctx.mounted) {
                                ScaffoldMessenger.of(ctx).showSnackBar(
                                  SnackBar(
                                      content: Text(friendlyErrorMessage(e))),
                                );
                              }
                            } finally {
                              setModalState(() => uploading = false);
                            }
                          },
                    icon: const Icon(Icons.receipt_outlined),
                    label: Text(
                      billImagePath != null
                          ? 'Bill Photo Attached ✓'
                          : uploading
                              ? 'Uploading Bill...'
                              : 'Attach Bill Photo (Optional)',
                    ),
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
                              await ref.read(supabaseClientProvider).rpc(
                                'rpc_record_expense',
                                params: {
                                  'p_branch_id': branchId,
                                  'p_category': category,
                                  'p_amount':
                                      double.parse(amountCtrl.text.trim()),
                                  'p_paid_to': paidToCtrl.text.trim(),
                                  'p_payment_mode': paymentMode,
                                  'p_expense_date':
                                      AppFormatters.isoDate(expenseDate),
                                  'p_bill_reference': billRefCtrl.text.trim(),
                                  'p_bill_attachment_path': billImagePath,
                                  'p_notes': notesCtrl.text.trim().isEmpty
                                      ? null
                                      : notesCtrl.text.trim(),
                                },
                              );
                              ref.invalidate(expensesListProvider);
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
                    child: Text(saving ? 'Saving...' : 'Save Expense'),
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
