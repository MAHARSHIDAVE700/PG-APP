import 'package:intl/intl.dart';

class AppFormatters {
  static final NumberFormat _inrFormat = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );

  static final NumberFormat _inrDecimalFormat = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 2,
  );

  // Matches Excel workbook format: dd-mmm-yyyy
  static final DateFormat _excelDateFormat = DateFormat('dd-MMM-yyyy');
  static final DateFormat _isoDateFormat = DateFormat('yyyy-MM-dd');
  static final DateFormat _monthKeyFormat = DateFormat('yyyy-MM');
  static final DateFormat _monthDisplayFormat = DateFormat('MMM yyyy');
  static final DateFormat _dateTimeFormat = DateFormat('dd-MMM-yyyy hh:mm a');

  static String currency(num? value, {bool decimals = false}) {
    final v = value ?? 0;
    if (decimals && v % 1 != 0) {
      return _inrDecimalFormat.format(v);
    }
    return _inrFormat.format(v);
  }

  static String date(DateTime? dt) {
    if (dt == null) return '-';
    return _excelDateFormat.format(dt);
  }

  static String isoDate(DateTime dt) => _isoDateFormat.format(dt);

  static String monthKey(DateTime dt) => _monthKeyFormat.format(dt);

  static String monthDisplay(String ym) {
    try {
      final dt = DateTime.parse('$ym-01');
      return _monthDisplayFormat.format(dt);
    } catch (_) {
      return ym;
    }
  }

  static String dateTime(DateTime? dt) {
    if (dt == null) return '-';
    return _dateTimeFormat.format(dt.toLocal());
  }

  static DateTime? parseDate(dynamic raw) {
    if (raw == null) return null;
    if (raw is DateTime) return raw;
    return DateTime.tryParse(raw.toString());
  }
}

class AppValidators {
  static String? requiredField(String? value, [String label = 'This field']) {
    if (value == null || value.trim().isEmpty) {
      return '$label is required';
    }
    return null;
  }

  static String? mobileNumber(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Mobile number is required';
    }
    final digits = value.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 10 || digits.length > 13) {
      return 'Enter a valid 10-digit mobile number';
    }
    return null;
  }

  static String? positiveNumber(String? value, [String label = 'Amount']) {
    if (value == null || value.trim().isEmpty) {
      return '$label is required';
    }
    final numVal = double.tryParse(value.trim());
    if (numVal == null || numVal <= 0) {
      return '$label must be greater than 0';
    }
    return null;
  }

  static String? nonNegativeNumber(String? value, [String label = 'Value']) {
    if (value == null || value.trim().isEmpty) {
      return '$label is required';
    }
    final numVal = double.tryParse(value.trim());
    if (numVal == null || numVal < 0) {
      return '$label cannot be negative';
    }
    return null;
  }

  static String? nonNegativeInt(String? value, [String label = 'Count']) {
    if (value == null || value.trim().isEmpty) {
      return '$label is required';
    }
    final intVal = int.tryParse(value.trim());
    if (intVal == null || intVal < 0) {
      return '$label must be 0 or higher';
    }
    return null;
  }

  static String? time24h(String? value, [String label = 'Time']) {
    if (value == null || value.trim().isEmpty) return null;
    final match = RegExp(r'^([01]?\d|2[0-3]):([0-5]\d)(:[0-5]\d)?$')
        .hasMatch(value.trim());
    if (!match) {
      return '$label must be HH:MM (24h)';
    }
    return null;
  }
}

class FinanceCalculator {
  static num pendingRent({
    required num monthlyFee,
    required num paidAmount,
  }) {
    final diff = monthlyFee - paidAmount;
    return diff > 0 ? diff : 0;
  }

  static num totalCollected(Iterable<Map<String, dynamic>> payments) {
    return payments.fold<num>(
      0,
      (sum, p) => sum + ((p['amount_received'] as num?) ?? 0),
    );
  }

  static num totalExpenses(Iterable<Map<String, dynamic>> expenses) {
    return expenses.fold<num>(
      0,
      (sum, e) => sum + ((e['amount'] as num?) ?? 0),
    );
  }

  static num netBalance({
    required num totalIncome,
    required num totalExpenses,
  }) {
    return totalIncome - totalExpenses;
  }

  static double occupancyRate({
    required int occupiedBeds,
    required int totalCapacity,
  }) {
    if (totalCapacity <= 0) return 0;
    return (occupiedBeds / totalCapacity).clamp(0.0, 1.0);
  }
}
