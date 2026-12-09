import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:csv/csv.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'formatters.dart';

class ExportService {
  static String _pdfRs(num value) => 'Rs. ${value.toStringAsFixed(0)}';

  static String buildCsvString({
    required List<String> headers,
    required List<List<dynamic>> rows,
  }) {
    return const ListToCsvConverter().convert([headers, ...rows]);
  }

  static Future<Uint8List> buildPaymentReceiptPdfBytes({
    required String receiptNumber,
    required String paymentCode,
    required DateTime paymentDate,
    required String residentCode,
    required String residentName,
    required String branchName,
    required String feeMonth,
    required num amountReceived,
    required String paymentMode,
    required String receivedByName,
    String? notes,
  }) async {
    final doc = pw.Document();
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a5,
        margin: const pw.EdgeInsets.all(24),
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              'SHREE RAM HOME PG',
              style: pw.TextStyle(
                fontSize: 16,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.teal800,
              ),
            ),
            pw.SizedBox(height: 4),
            pw.Text(
              'OFFICIAL FEE PAYMENT RECEIPT',
              style: pw.TextStyle(
                fontSize: 12,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
            pw.Divider(thickness: 1.5),
            pw.SizedBox(height: 10),
            _pdfRow('Receipt Number', receiptNumber),
            _pdfRow('Payment ID', paymentCode),
            _pdfRow('Payment Date', AppFormatters.date(paymentDate)),
            _pdfRow('PG Branch', branchName),
            pw.Divider(),
            _pdfRow('Resident ID', residentCode),
            _pdfRow('Resident Name', residentName),
            _pdfRow('Fee For Month', AppFormatters.monthDisplay(feeMonth)),
            _pdfRow('Payment Mode', paymentMode),
            pw.Divider(),
            pw.Container(
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                color: PdfColors.teal50,
                borderRadius: pw.BorderRadius.circular(6),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    'AMOUNT RECEIVED',
                    style: pw.TextStyle(
                      fontSize: 12,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.Text(
                    _pdfRs(amountReceived),
                    style: pw.TextStyle(
                      fontSize: 14,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.teal900,
                    ),
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 12),
            _pdfRow('Received By', receivedByName),
            if (notes != null && notes.isNotEmpty) _pdfRow('Notes', notes),
            pw.Spacer(),
            pw.Divider(),
            pw.Text(
              'Generated on ${AppFormatters.dateTime(DateTime.now())}',
              style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
            ),
          ],
        ),
      ),
    );
    return doc.save();
  }

  /// Generates and opens/prints a single Fee Payment Receipt PDF.
  static Future<void> sharePaymentReceiptPdf({
    required String receiptNumber,
    required String paymentCode,
    required DateTime paymentDate,
    required String residentCode,
    required String residentName,
    required String branchName,
    required String feeMonth,
    required num amountReceived,
    required String paymentMode,
    required String receivedByName,
    String? notes,
  }) async {
    final bytes = await buildPaymentReceiptPdfBytes(
      receiptNumber: receiptNumber,
      paymentCode: paymentCode,
      paymentDate: paymentDate,
      residentCode: residentCode,
      residentName: residentName,
      branchName: branchName,
      feeMonth: feeMonth,
      amountReceived: amountReceived,
      paymentMode: paymentMode,
      receivedByName: receivedByName,
      notes: notes,
    );
    await Printing.sharePdf(
      bytes: bytes,
      filename: 'Receipt_$receiptNumber.pdf',
    );
  }

  static Future<Uint8List> buildExpensesPdfBytes({
    required String monthKey,
    required String branchLabel,
    required num totalExpenses,
    required List<Map<String, dynamic>> expenses,
  }) async {
    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (context) => [
          pw.Text(
            'Shree Ram Home PG - Expense Register (${AppFormatters.monthDisplay(monthKey)})',
            style: pw.TextStyle(
              fontSize: 16,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.teal900,
            ),
          ),
          pw.SizedBox(height: 4),
          pw.Text('Branch Scope: $branchLabel  |  Total: ${_pdfRs(totalExpenses)}'),
          pw.SizedBox(height: 12),
          if (expenses.isEmpty)
            pw.Text('No expenses recorded for this filter.')
          else
            pw.TableHelper.fromTextArray(
              headers: ['ID', 'Date', 'Branch', 'Category', 'Paid To', 'Mode', 'Amount'],
              data: expenses
                  .map((e) => [
                        e['expense_code'] ?? '',
                        e['expense_date'] ?? '',
                        (e['branches'] as Map?)?['name'] ?? '',
                        e['category'] ?? '',
                        e['paid_to'] ?? '',
                        e['payment_mode'] ?? '',
                        _pdfRs((e['amount'] as num?) ?? 0),
                      ])
                  .toList(),
            ),
        ],
      ),
    );
    return doc.save();
  }

  static Future<void> shareExpensesPdf({
    required String monthKey,
    required String branchLabel,
    required num totalExpenses,
    required List<Map<String, dynamic>> expenses,
  }) async {
    final bytes = await buildExpensesPdfBytes(
      monthKey: monthKey,
      branchLabel: branchLabel,
      totalExpenses: totalExpenses,
      expenses: expenses,
    );
    await Printing.sharePdf(
      bytes: bytes,
      filename: 'Expenses_${monthKey}_$branchLabel.pdf',
    );
  }

  /// Generates a Monthly Financial Summary PDF (Income vs Expenses).
  static Future<void> shareMonthlyFinancialPdf({
    required String monthKey,
    required String branchLabel,
    required num totalIncome,
    required num totalExpenses,
    required List<Map<String, dynamic>> payments,
    required List<Map<String, dynamic>> expenses,
  }) async {
    final doc = pw.Document();
    final net = totalIncome - totalExpenses;

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (context) => [
          pw.Text(
            'Shree Ram Home PG - Financial Summary (${AppFormatters.monthDisplay(monthKey)})',
            style: pw.TextStyle(
              fontSize: 16,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.teal900,
            ),
          ),
          pw.SizedBox(height: 4),
          pw.Text('Branch Scope: $branchLabel'),
          pw.SizedBox(height: 12),
          pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.grey400),
              borderRadius: pw.BorderRadius.circular(6),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
              children: [
                pw.Column(children: [
                  pw.Text('Collected Fees'),
                  pw.Text(_pdfRs(totalIncome),
                      style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                ]),
                pw.Column(children: [
                  pw.Text('Total Expenses'),
                  pw.Text(_pdfRs(totalExpenses),
                      style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                ]),
                pw.Column(children: [
                  pw.Text('Net Balance'),
                  pw.Text(_pdfRs(net),
                      style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                ]),
              ],
            ),
          ),
          pw.SizedBox(height: 16),
          pw.Text('Fee Payments (${payments.length})',
              style:
                  pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 6),
          if (payments.isEmpty)
            pw.Text('No fee payments recorded for this period.')
          else
            pw.TableHelper.fromTextArray(
              headers: ['ID', 'Date', 'Resident', 'Mode', 'Month', 'Amount'],
              data: payments
                  .map((p) => [
                        p['payment_code'] ?? '',
                        p['payment_date'] ?? '',
                        p['resident_name_snapshot'] ?? '',
                        p['payment_mode'] ?? '',
                        p['fee_month'] ?? '',
                        _pdfRs((p['amount_received'] as num?) ?? 0),
                      ])
                  .toList(),
            ),
          pw.SizedBox(height: 16),
          pw.Text('Expenses (${expenses.length})',
              style:
                  pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 6),
          if (expenses.isEmpty)
            pw.Text('No expenses recorded for this period.')
          else
            pw.TableHelper.fromTextArray(
              headers: ['ID', 'Date', 'Category', 'Paid To', 'Mode', 'Amount'],
              data: expenses
                  .map((e) => [
                        e['expense_code'] ?? '',
                        e['expense_date'] ?? '',
                        e['category'] ?? '',
                        e['paid_to'] ?? '',
                        e['payment_mode'] ?? '',
                        _pdfRs((e['amount'] as num?) ?? 0),
                      ])
                  .toList(),
            ),
        ],
      ),
    );

    final bytes = await doc.save();
    await Printing.sharePdf(
      bytes: bytes,
      filename: 'PG_Finance_${monthKey}_$branchLabel.pdf',
    );
  }

  /// Generates and shares a Daily Operational Report PDF (App Setup Rule #7).
  static Future<void> shareDailyReportPdf({
    required DateTime reportDate,
    required num feesToday,
    required num expensesToday,
    required int mealsLoggedToday,
    required int attendanceMarkedToday,
    required int openComplaintsCount,
    required List<Map<String, dynamic>> branchSummaries,
  }) async {
    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (context) => [
          pw.Text(
            'Shree Ram Home PG Daily Report - ${AppFormatters.date(reportDate)}',
            style: pw.TextStyle(
              fontSize: 16,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.teal900,
            ),
          ),
          pw.SizedBox(height: 12),
          _pdfRow('Fees Collected Today', _pdfRs(feesToday)),
          _pdfRow('Expenses Recorded Today', _pdfRs(expensesToday)),
          _pdfRow('Meal Entries Today', mealsLoggedToday.toString()),
          _pdfRow('Staff Attendance Marked Today',
              attendanceMarkedToday.toString()),
          _pdfRow('Total Open Complaints', openComplaintsCount.toString()),
          pw.SizedBox(height: 14),
          pw.Text('Branch Occupancy & Month Snapshot',
              style:
                  pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headers: [
              'Branch',
              'Capacity',
              'Occupied',
              'Available',
              'Active Res.',
              'Open Cmp.'
            ],
            data: branchSummaries
                .map((b) => [
                      b['branch_name'] ?? '',
                      '${b['total_beds'] ?? 0}',
                      '${b['occupied_beds'] ?? 0}',
                      '${b['available_beds'] ?? 0}',
                      '${b['active_residents'] ?? 0}',
                      '${b['open_complaints'] ?? 0}',
                    ])
                .toList(),
          ),
        ],
      ),
    );

    final bytes = await doc.save();
    await Printing.sharePdf(
      bytes: bytes,
      filename: 'PG_Daily_Report_${AppFormatters.isoDate(reportDate)}.pdf',
    );
  }

  /// Exports tabular data as a UTF-8 CSV file and opens the native share sheet.
  static Future<String> exportCsvFile({
    required String fileName,
    required List<String> headers,
    required List<List<dynamic>> rows,
  }) async {
    final csvData = buildCsvString(headers: headers, rows: rows);
    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/$fileName');
    await file.writeAsString(csvData, encoding: utf8);
    await Share.shareXFiles([XFile(file.path)], text: fileName);
    return file.path;
  }

  /// Exports a full JSON backup snapshot file and opens the native share sheet.
  static Future<String> exportJsonBackup({
    required Map<String, dynamic> backupJson,
  }) async {
    final stamp = AppFormatters.isoDate(DateTime.now());
    final fileName = 'Central_PG_Backup_$stamp.json';
    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/$fileName');
    const encoder = JsonEncoder.withIndent('  ');
    await file.writeAsString(encoder.convert(backupJson), encoding: utf8);
    await Share.shareXFiles([XFile(file.path)], text: 'Central PG Backup $stamp');
    return file.path;
  }

  static pw.Widget _pdfRow(String label, String value) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 3),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(label, style: const pw.TextStyle(color: PdfColors.grey800)),
          pw.Text(value, style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
        ],
      ),
    );
  }
}
