import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/config/app_config.dart';
import '../../core/network/supabase_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/bilingual_labels.dart';
import '../../core/utils/export_service.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common_widgets.dart';

final selectedFeeMonthProvider = StateProvider<String>(
  (ref) => AppFormatters.monthKey(DateTime.now()),
);

final feePaymentsListProvider =
    FutureProvider<List<Map<String, dynamic>>>((ref) async {
  ref.watch(realtimeSyncTickProvider);
  final client = ref.watch(supabaseClientProvider);
  final data = await client
      .from('fee_payments')
      .select('*, branches(name), residents(resident_code)')
      .order('payment_date', ascending: false)
      .order('created_at', ascending: false);
  return List<Map<String, dynamic>>.from(data);
});

final monthlyDuesProvider =
    FutureProvider<List<Map<String, dynamic>>>((ref) async {
  ref.watch(realtimeSyncTickProvider);
  final month = ref.watch(selectedFeeMonthProvider);
  final client = ref.watch(supabaseClientProvider);
  final data = await client.rpc(
    'get_resident_monthly_dues',
    params: {'p_fee_month': month},
  );
  return List<Map<String, dynamic>>.from(data as List);
});

class FeePaymentsScreen extends ConsumerStatefulWidget {
  const FeePaymentsScreen({super.key});

  @override
  ConsumerState<FeePaymentsScreen> createState() => _FeePaymentsScreenState();
}

class _FeePaymentsScreenState extends ConsumerState<FeePaymentsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final _searchCtrl = TextEditingController();
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickMonth(BuildContext context) async {
    final currentKey = ref.read(selectedFeeMonthProvider);
    final initial = DateTime.tryParse('$currentKey-01') ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2022),
      lastDate: DateTime(2035),
      helpText: 'Select Any Day in Target Billing Month',
    );
    if (picked != null) {
      ref.read(selectedFeeMonthProvider.notifier).state =
          AppFormatters.monthKey(picked);
    }
  }

  Future<void> _exportMonthlyDuesCsv() async {
    setState(() => _exporting = true);
    try {
      final month = ref.read(selectedFeeMonthProvider);
      final branchId = ref.read(selectedBranchIdProvider);
      final branches = await ref.read(branchesListProvider.future);
      final branchLabel = branchId == null
          ? 'All_3_PGs'
          : (branches.firstWhere((b) => b['id'] == branchId)['branch_code']
                  as String? ??
              'Branch');
      final dues = await ref.read(monthlyDuesProvider.future);
      final filtered = dues
          .where((d) => branchId == null || d['branch_id'] == branchId)
          .toList();
      await ExportService.exportCsvFile(
        fileName: 'Monthly_Dues_${month}_$branchLabel.csv',
        headers: [
          'Resident ID',
          'Full Name',
          'Mobile',
          'Branch',
          'Bed',
          'Status',
          'Due Day',
          'Monthly Fee',
          'Paid Amount',
          'Pending Amount',
          'Payments Count',
        ],
        rows: filtered
            .map((d) => [
                  d['resident_code'] ?? '',
                  d['full_name'] ?? '',
                  d['mobile_number'] ?? '',
                  d['branch_name'] ?? '',
                  d['bed_code'] ?? '',
                  d['status'] ?? '',
                  d['fee_due_day'] ?? 5,
                  d['monthly_fee'] ?? 0,
                  d['paid_amount'] ?? 0,
                  d['pending_amount'] ?? 0,
                  d['payment_count'] ?? 0,
                ])
            .toList(),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyErrorMessage(e))),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _exportMonthlyFinancials({required bool asPdf}) async {
    setState(() => _exporting = true);
    try {
      final client = ref.read(supabaseClientProvider);
      final month = ref.read(selectedFeeMonthProvider);
      final branchId = ref.read(selectedBranchIdProvider);
      final branches = await ref.read(branchesListProvider.future);
      final branchLabel = branchId == null
          ? 'All_3_PGs'
          : (branches.firstWhere((b) => b['id'] == branchId)['branch_code']
                  as String? ??
              'Branch');

      final allPayments = await ref.read(feePaymentsListProvider.future);
      final monthStart = DateTime.parse('$month-01');
      final monthEnd = DateTime(monthStart.year, monthStart.month + 1, 0);

      final filteredPayments = allPayments.where((p) {
        if (branchId != null && p['branch_id'] != branchId) return false;
        return p['fee_month'] == month;
      }).toList();

      var expQuery = client
          .from('expenses')
          .select()
          .gte('expense_date', AppFormatters.isoDate(monthStart))
          .lte('expense_date', AppFormatters.isoDate(monthEnd));
      if (branchId != null) {
        expQuery = expQuery.eq('branch_id', branchId);
      }
      final expenses =
          List<Map<String, dynamic>>.from(await expQuery.order('expense_date'));

      final totalIncome = filteredPayments.fold<num>(
          0, (s, p) => s + ((p['amount_received'] as num?) ?? 0));
      final totalExp =
          expenses.fold<num>(0, (s, e) => s + ((e['amount'] as num?) ?? 0));

      if (asPdf) {
        await ExportService.shareMonthlyFinancialPdf(
          monthKey: month,
          branchLabel: branchLabel,
          totalIncome: totalIncome,
          totalExpenses: totalExp,
          payments: filteredPayments,
          expenses: expenses,
        );
      } else {
        await ExportService.exportCsvFile(
          fileName: 'Fee_Payments_${month}_$branchLabel.csv',
          headers: [
            'Payment ID',
            'Payment Date',
            'Resident ID',
            'Resident Name',
            'Branch',
            'Amount Received',
            'Payment Mode',
            'Fee Month',
            'Receipt Number',
            'Received By',
            'Notes',
          ],
          rows: filteredPayments
              .map((p) => [
                    p['payment_code'] ?? '',
                    p['payment_date'] ?? '',
                    (p['residents'] as Map?)?['resident_code'] ?? '',
                    p['resident_name_snapshot'] ?? '',
                    (p['branches'] as Map?)?['name'] ?? '',
                    p['amount_received'] ?? 0,
                    p['payment_mode'] ?? '',
                    p['fee_month'] ?? '',
                    p['receipt_number'] ?? '',
                    p['received_by_name'] ?? '',
                    p['notes'] ?? '',
                  ])
              .toList(),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyErrorMessage(e))),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final monthKey = ref.watch(selectedFeeMonthProvider);
    final branchesAsync = ref.watch(branchesListProvider);
    final selectedBranchId = ref.watch(selectedBranchIdProvider);
    final showGu = ref.watch(gujaratiLabelsProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(BilingualLabels.titleWithGu(
            'Fee Payments', 'fee_payments', showGu)),
        actions: [
          TextButton.icon(
            onPressed: () => _pickMonth(context),
            icon: const Icon(Icons.calendar_month_rounded, size: 18),
            label: Text(AppFormatters.monthDisplay(monthKey)),
          ),
          PopupMenuButton<String>(
            enabled: !_exporting,
            icon: const Icon(Icons.download_rounded),
            onSelected: (val) {
              if (val == 'dues_csv') {
                _exportMonthlyDuesCsv();
              } else {
                _exportMonthlyFinancials(asPdf: val == 'pdf');
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'pdf',
                child: Text('Export Monthly Income & Expense PDF'),
              ),
              PopupMenuItem(
                value: 'csv',
                child: Text('Export Fee Payments CSV'),
              ),
              PopupMenuItem(
                value: 'dues_csv',
                child: Text('Export Monthly Dues & Pending CSV'),
              ),
            ],
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: 'Payment Register'),
            Tab(text: 'Monthly Dues & Pending'),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openRecordPaymentSheet(context),
        icon: const Icon(Icons.add_card_rounded),
        label: const Text('Record Payment'),
      ),
      body: Column(
        children: [
          SearchFilterHeader(
            controller: _searchCtrl,
            hintText: 'Search resident, receipt, Payment ID...',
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
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _PaymentsRegisterTab(
                  searchQuery: _searchCtrl.text.trim().toLowerCase(),
                  selectedBranchId: selectedBranchId,
                  monthKey: monthKey,
                ),
                _MonthlyDuesTab(
                  searchQuery: _searchCtrl.text.trim().toLowerCase(),
                  selectedBranchId: selectedBranchId,
                  onCollectTap: (residentId, suggestedAmount) =>
                      _openRecordPaymentSheet(
                    context,
                    initialResidentId: residentId,
                    initialAmount: suggestedAmount,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openRecordPaymentSheet(
    BuildContext context, {
    String? initialResidentId,
    num? initialAmount,
  }) async {
    final client = ref.read(supabaseClientProvider);
    final resRaw = initialResidentId != null
        ? await client
            .from('residents')
            .select(
                'id, resident_code, full_name, monthly_fee, status, branches(name)')
            .or('status.neq.Vacated,id.eq.$initialResidentId')
            .order('resident_code')
        : await client
            .from('residents')
            .select(
                'id, resident_code, full_name, monthly_fee, status, branches(name)')
            .neq('status', 'Vacated')
            .order('resident_code');
    final residents = List<Map<String, dynamic>>.from(resRaw);

    if (!context.mounted) return;
    if (residents.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add a resident before recording fees.')),
      );
      return;
    }

    final formKey = GlobalKey<FormState>();
    String selectedResidentId =
        initialResidentId ?? (residents.first['id'] as String);
    final initialRes = residents.firstWhere(
      (r) => r['id'] == selectedResidentId,
      orElse: () => residents.first,
    );
    selectedResidentId = initialRes['id'] as String;

    final amountCtrl = TextEditingController(
      text: initialAmount != null && initialAmount > 0
          ? initialAmount.toStringAsFixed(0)
          : '${initialRes['monthly_fee'] ?? ''}',
    );
    final notesCtrl = TextEditingController();
    String paymentMode = 'UPI';
    String feeMonth = ref.read(selectedFeeMonthProvider);
    DateTime paymentDate = DateTime.now();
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
                    'Record Fee Payment (ફી વસૂલાત)',
                    style: Theme.of(ctx)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Creates a new immutable payment row. Supports partial payments without double counting.',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: selectedResidentId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Resident'),
                    items: residents
                        .map((r) => DropdownMenuItem(
                              value: r['id'] as String,
                              child: Text(
                                '${r['resident_code']} · ${r['full_name']} (${(r['branches'] as Map?)?['name'] ?? ''})',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v == null) return;
                      setModalState(() {
                        selectedResidentId = v;
                        final r =
                            residents.firstWhere((x) => x['id'] == v);
                        if (initialAmount == null) {
                          amountCtrl.text = '${r['monthly_fee'] ?? ''}';
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: amountCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Amount Received ₹ (મળેલી રકમ)',
                    ),
                    validator: (v) =>
                        AppValidators.positiveNumber(v, 'Amount'),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: paymentMode,
                    decoration: const InputDecoration(
                        labelText: 'Payment Mode (ચુકવણીનો પ્રકાર)'),
                    items: ExcelConstants.paymentModes
                        .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                        .toList(),
                    onChanged: (v) =>
                        setModalState(() => paymentMode = v ?? 'UPI'),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: ctx,
                              initialDate: paymentDate,
                              firstDate: DateTime(2022),
                              lastDate: DateTime(2035),
                            );
                            if (picked != null) {
                              setModalState(() => paymentDate = picked);
                            }
                          },
                          icon: const Icon(Icons.event_outlined, size: 18),
                          label: Text(AppFormatters.date(paymentDate)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final initDt =
                                DateTime.tryParse('$feeMonth-01') ??
                                    DateTime.now();
                            final picked = await showDatePicker(
                              context: ctx,
                              initialDate: initDt,
                              firstDate: DateTime(2022),
                              lastDate: DateTime(2035),
                            );
                            if (picked != null) {
                              setModalState(() =>
                                  feeMonth = AppFormatters.monthKey(picked));
                            }
                          },
                          icon: const Icon(Icons.date_range_outlined, size: 18),
                          label: Text(AppFormatters.monthDisplay(feeMonth)),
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
                              await client.rpc(
                                'rpc_record_fee_payment',
                                params: {
                                  'p_resident_id': selectedResidentId,
                                  'p_amount_received':
                                      double.parse(amountCtrl.text.trim()),
                                  'p_payment_mode': paymentMode,
                                  'p_fee_month': feeMonth,
                                  'p_payment_date':
                                      AppFormatters.isoDate(paymentDate),
                                  'p_notes': notesCtrl.text.trim().isEmpty
                                      ? null
                                      : notesCtrl.text.trim(),
                                },
                              );
                              ref.invalidate(feePaymentsListProvider);
                              ref.invalidate(monthlyDuesProvider);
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
                    child: Text(saving ? 'Recording...' : 'Save Payment'),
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

class _PaymentsRegisterTab extends ConsumerWidget {
  final String searchQuery;
  final String? selectedBranchId;
  final String monthKey;

  const _PaymentsRegisterTab({
    required this.searchQuery,
    required this.selectedBranchId,
    required this.monthKey,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final paymentsAsync = ref.watch(feePaymentsListProvider);

    return paymentsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => ErrorStateView(
        error: e,
        onRetry: () => ref.invalidate(feePaymentsListProvider),
      ),
      data: (rows) {
        final filtered = rows.where((p) {
          if (selectedBranchId != null &&
              p['branch_id'] != selectedBranchId) {
            return false;
          }
          if (p['fee_month'] != monthKey) return false;
          if (searchQuery.isNotEmpty) {
            final resCode =
                ((p['residents'] as Map?)?['resident_code'] as String?) ?? '';
            final hay = [
              p['payment_code'],
              p['receipt_number'],
              p['resident_name_snapshot'],
              resCode,
              p['payment_mode'],
            ].whereType<String>().join(' ').toLowerCase();
            if (!hay.contains(searchQuery)) return false;
          }
          return true;
        }).toList();

        final total = filtered.fold<num>(
            0, (s, p) => s + ((p['amount_received'] as num?) ?? 0));

        if (filtered.isEmpty) {
          return EmptyStateView(
            icon: Icons.receipt_long_outlined,
            title:
                'No fee payments for ${AppFormatters.monthDisplay(monthKey)}',
            subtitle:
                'Tap "Record Payment" to log rent or partial fee collections.',
          );
        }

        return RefreshIndicator(
          onRefresh: () async => ref.invalidate(feePaymentsListProvider),
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
            itemCount: filtered.length + 1,
            itemBuilder: (ctx, idx) {
              if (idx == 0) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Card(
                    color: AppTheme.successColor.withValues(alpha: 0.1),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '${filtered.length} Payments (${AppFormatters.monthDisplay(monthKey)})',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            AppFormatters.currency(total),
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 17,
                              color: AppTheme.successColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }

              final p = filtered[idx - 1];
              final payDt = AppFormatters.parseDate(p['payment_date']);
              final resCode =
                  ((p['residents'] as Map?)?['resident_code'] as String?) ??
                      '';
              final branchName =
                  ((p['branches'] as Map?)?['name'] as String?) ?? '';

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
                            Expanded(
                              child: Text(
                                '${p['resident_name_snapshot']} ($resCode)',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 15),
                              ),
                            ),
                            Text(
                              AppFormatters.currency(
                                  p['amount_received'] as num?),
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 16,
                                color: AppTheme.successColor,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${p['payment_code']} · Receipt ${p['receipt_number']} · ${p['payment_mode']}',
                          style: Theme.of(ctx).textTheme.bodySmall,
                        ),
                        Text(
                          '$branchName · Paid on ${AppFormatters.date(payDt)} · Received by ${p['received_by_name']}',
                          style: Theme.of(ctx).textTheme.bodySmall,
                        ),
                        if ((p['notes'] as String?)?.isNotEmpty == true)
                          Text('Notes: ${p['notes']}',
                              style: Theme.of(ctx).textTheme.bodySmall),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            AuditFooter(
                              createdByName: p['created_by_name'] as String?,
                              createdAt: p['created_at'],
                            ),
                            TextButton.icon(
                              onPressed: () =>
                                  ExportService.sharePaymentReceiptPdf(
                                receiptNumber:
                                    (p['receipt_number'] as String?) ?? '',
                                paymentCode:
                                    (p['payment_code'] as String?) ?? '',
                                paymentDate: payDt ?? DateTime.now(),
                                residentCode: resCode,
                                residentName:
                                    (p['resident_name_snapshot'] as String?) ??
                                        '',
                                branchName: branchName,
                                feeMonth: (p['fee_month'] as String?) ?? '',
                                amountReceived:
                                    (p['amount_received'] as num?) ?? 0,
                                paymentMode:
                                    (p['payment_mode'] as String?) ?? 'Cash',
                                receivedByName:
                                    (p['received_by_name'] as String?) ?? '',
                                notes: p['notes'] as String?,
                              ),
                              icon: const Icon(Icons.picture_as_pdf_outlined,
                                  size: 17),
                              label: const Text('Receipt PDF'),
                            ),
                          ],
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
    );
  }
}

class _MonthlyDuesTab extends ConsumerWidget {
  final String searchQuery;
  final String? selectedBranchId;
  final void Function(String residentId, num pendingAmount) onCollectTap;

  const _MonthlyDuesTab({
    required this.searchQuery,
    required this.selectedBranchId,
    required this.onCollectTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final duesAsync = ref.watch(monthlyDuesProvider);
    final monthKey = ref.watch(selectedFeeMonthProvider);

    return duesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => ErrorStateView(
        error: e,
        onRetry: () => ref.invalidate(monthlyDuesProvider),
      ),
      data: (rows) {
        final filtered = rows.where((d) {
          if (selectedBranchId != null &&
              d['branch_id'] != selectedBranchId) {
            return false;
          }
          if (searchQuery.isNotEmpty) {
            final hay = [
              d['resident_code'],
              d['full_name'],
              d['mobile_number'],
              d['bed_code'],
            ].whereType<String>().join(' ').toLowerCase();
            if (!hay.contains(searchQuery)) return false;
          }
          return true;
        }).toList();

        final totalPending = filtered.fold<num>(
            0, (s, d) => s + ((d['pending_amount'] as num?) ?? 0));
        final totalPaid = filtered.fold<num>(
            0, (s, d) => s + ((d['paid_amount'] as num?) ?? 0));

        if (filtered.isEmpty) {
          return EmptyStateView(
            icon: Icons.account_balance_wallet_outlined,
            title: 'No residents due for ${AppFormatters.monthDisplay(monthKey)}',
            subtitle: 'Add active residents to track monthly rent & pending dues.',
          );
        }

        return RefreshIndicator(
          onRefresh: () async => ref.invalidate(monthlyDuesProvider),
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
            itemCount: filtered.length + 1,
            itemBuilder: (ctx, idx) {
              if (idx == 0) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Paid This Month',
                                  style: TextStyle(fontSize: 12)),
                              Text(
                                AppFormatters.currency(totalPaid),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.successColor,
                                  fontSize: 16,
                                ),
                              ),
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              const Text('Total Pending Rent',
                                  style: TextStyle(fontSize: 12)),
                              Text(
                                AppFormatters.currency(totalPending),
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: totalPending > 0
                                      ? AppTheme.dangerColor
                                      : AppTheme.successColor,
                                  fontSize: 16,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }

              final d = filtered[idx - 1];
              final fee = (d['monthly_fee'] as num?) ?? 0;
              final paid = (d['paid_amount'] as num?) ?? 0;
              final pending = (d['pending_amount'] as num?) ?? 0;
              final statusLabel = pending <= 0
                  ? 'Paid'
                  : (paid > 0 ? 'Partial' : 'Pending');
              final statusColor = pending <= 0
                  ? AppTheme.successColor
                  : (paid > 0 ? AppTheme.warningColor : AppTheme.dangerColor);

              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${d['resident_code']} · ${d['full_name']}',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w800),
                                    ),
                                  ),
                                  StatusBadge(
                                    label: statusLabel,
                                    customColor: statusColor,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${d['branch_name']} · Bed ${d['bed_code'] ?? '-'} · Due Day ${d['fee_due_day']}',
                                style: Theme.of(ctx).textTheme.bodySmall,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Fee: ${AppFormatters.currency(fee)}  |  Paid: ${AppFormatters.currency(paid)}  |  Pending: ${AppFormatters.currency(pending)}',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: pending > 0
                                      ? AppTheme.dangerColor
                                      : AppTheme.successColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (pending > 0) ...[
                          const SizedBox(width: 8),
                          FilledButton(
                            onPressed: () => onCollectTap(
                                d['resident_id'] as String, pending),
                            child: const Text('Collect'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}
