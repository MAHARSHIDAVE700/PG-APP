import 'package:central_pg_management/core/config/app_config.dart';
import 'package:central_pg_management/core/utils/bilingual_labels.dart';
import 'package:central_pg_management/core/utils/export_service.dart';
import 'package:central_pg_management/core/utils/formatters.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ExcelConstants alignment', () {
    test('preserves exact 3 branch names from workbook', () {
      expect(ExcelConstants.defaultBranchNames, [
        'Shri Ram Home PG – 1',
        'Giradhar – 2',
        'The girls neat– 3',
      ]);
    });

    test('preserves exact validation lists from workbook', () {
      expect(ExcelConstants.residentStatuses,
          ['Active', 'Notice Given', 'Vacated']);
      expect(ExcelConstants.bedStatuses,
          ['Available', 'Occupied', 'Maintenance']);
      expect(ExcelConstants.paymentModes,
          ['Cash', 'UPI', 'Bank Transfer', 'Other']);
      expect(ExcelConstants.expenseCategories.length, 10);
      expect(ExcelConstants.mealSlots,
          ['Breakfast', 'Lunch', 'Evening Snacks', 'Dinner']);
      expect(ExcelConstants.staffStatuses, ['Active', 'Inactive']);
      expect(ExcelConstants.attendanceStatuses,
          ['Present', 'Absent', 'Half Day', 'Leave', 'Weekly Off']);
      expect(ExcelConstants.complaintStatuses,
          ['Open', 'In Progress', 'Resolved', 'Closed']);
    });
  });

  group('AppFormatters and AppValidators', () {
    test('formats Indian currency and Excel dd-MMM-yyyy dates', () {
      expect(AppFormatters.currency(8500), '₹8,500');
      expect(AppFormatters.date(DateTime(2026, 12, 5)), '05-Dec-2026');
      expect(AppFormatters.monthKey(DateTime(2026, 12, 5)), '2026-12');
      expect(AppFormatters.monthDisplay('2026-12'), 'Dec 2026');
    });

    test('validates required, mobile, numeric, and 24h time fields', () {
      expect(AppValidators.requiredField('', 'Name'), isNotNull);
      expect(AppValidators.requiredField('Ramesh', 'Name'), isNull);
      expect(AppValidators.mobileNumber('12345'), isNotNull);
      expect(AppValidators.mobileNumber('9876543210'), isNull);
      expect(AppValidators.positiveNumber('0'), isNotNull);
      expect(AppValidators.positiveNumber('5500'), isNull);
      expect(AppValidators.nonNegativeInt('-1'), isNotNull);
      expect(AppValidators.nonNegativeInt('0'), isNull);
      expect(AppValidators.time24h('09:00', 'In Time'), isNull);
      expect(AppValidators.time24h('25:99', 'In Time'), isNotNull);
      expect(AppValidators.time24h('', 'In Time'), isNull);
    });

    test('bilingual Gujarati labels cover all 12 modules and toggle works', () {
      expect(
        BilingualLabels.titleWithGu('Main Dashboard', 'dashboard', true),
        'Main Dashboard (મુખ્ય ડેશબોર્ડ)',
      );
      expect(
        BilingualLabels.titleWithGu('Main Dashboard', 'dashboard', false),
        'Main Dashboard',
      );
      for (final key in [
        'dashboard',
        'branches',
        'residents',
        'rooms_beds',
        'fee_payments',
        'expenses',
        'food_meals',
        'staff',
        'staff_attendance',
        'complaints',
        'settings',
        'app_config',
      ]) {
        expect(BilingualLabels.subtitle(key, true).isNotEmpty, true);
      }
    });
  });

  group('FinanceCalculator and ExportService', () {
    test('calculates partial payment pending rent without double-counting', () {
      final payments = [
        {'amount_received': 3000},
        {'amount_received': 2500},
      ];
      final paid = FinanceCalculator.totalCollected(payments);
      expect(paid, 5500);
      expect(
        FinanceCalculator.pendingRent(monthlyFee: 8000, paidAmount: paid),
        2500,
      );
      expect(
        FinanceCalculator.pendingRent(monthlyFee: 5000, paidAmount: paid),
        0,
      );
    });

    test('calculates monthly net balance and bed occupancy rate', () {
      final exp = FinanceCalculator.totalExpenses([
        {'amount': 12000},
        {'amount': 8000},
      ]);
      expect(exp, 20000);
      expect(
        FinanceCalculator.netBalance(totalIncome: 55000, totalExpenses: exp),
        35000,
      );
      expect(
        FinanceCalculator.occupancyRate(occupiedBeds: 23, totalCapacity: 46),
        0.5,
      );
      expect(
        FinanceCalculator.occupancyRate(occupiedBeds: 0, totalCapacity: 0),
        0,
      );
    });

    test('builds CSV strings and non-empty PDF documents', () async {
      final csv = ExportService.buildCsvString(
        headers: ['Payment ID', 'Amount'],
        rows: [
          ['PAY-0001', 8500],
        ],
      );
      expect(csv, contains('PAY-0001,8500'));

      final receiptPdf = await ExportService.buildPaymentReceiptPdfBytes(
        receiptNumber: 'RCP-202612-0001',
        paymentCode: 'PAY-0001',
        paymentDate: DateTime(2026, 12, 5),
        residentCode: 'R001',
        residentName: 'Test Resident',
        branchName: 'Shri Ram Home PG – 1',
        feeMonth: '2026-12',
        amountReceived: 8500,
        paymentMode: 'UPI',
        receivedByName: 'Owner 1',
      );
      expect(receiptPdf.length, greaterThan(500));

      final expensesPdf = await ExportService.buildExpensesPdfBytes(
        monthKey: '2026-12',
        branchLabel: 'All_3_PGs',
        totalExpenses: 4200,
        expenses: [
          {
            'expense_code': 'EXP-0001',
            'expense_date': '2026-12-05',
            'branches': {'name': 'Giradhar – 2'},
            'category': 'Electricity',
            'paid_to': 'UGVCL',
            'payment_mode': 'UPI',
            'amount': 4200,
          },
        ],
      );
      expect(expensesPdf.length, greaterThan(500));
    });
  });
}
