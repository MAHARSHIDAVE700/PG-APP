class AppEnv {
  static const String supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: '',
  );
  static const String supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: '',
  );
  static const String versionConfigUrl = String.fromEnvironment(
    'APP_VERSION_CONFIG_URL',
    defaultValue:
        'https://raw.githubusercontent.com/MAHARSHIDAVE700/PG-APP/main/version.json',
  );

  static bool get isConfigured =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
}

class ExcelConstants {
  static const String appTitle = 'Shree Ram Home PG';
  static const String storageBucket = 'pg-documents';

  // Exact branch names from Central_PG_Management_System.xlsx (PG શાખાઓ)
  static const List<String> defaultBranchNames = [
    'Shri Ram Home PG – 1',
    'Giradhar – 2',
    'The girls neat– 3',
  ];

  // Sheet 3: રહેવાસીઓ (J5:J204)
  static const List<String> residentStatuses = [
    'Active',
    'Notice Given',
    'Vacated',
  ];

  // Sheet 4: રૂમ અને બેડ (D5:D204)
  static const List<String> bedStatuses = [
    'Available',
    'Occupied',
    'Maintenance',
  ];

  // Sheet 5: ફી ચુકવણી (F5:F504)
  static const List<String> paymentModes = [
    'Cash',
    'UPI',
    'Bank Transfer',
    'Other',
  ];

  // Sheet 6: ખર્ચ (C5:C504)
  static const List<String> expenseCategories = [
    'Food',
    'Grocery',
    'Electricity',
    'Water',
    'Internet',
    'Repairs',
    'Cleaning',
    'Staff Salary',
    'Laundry',
    'Other',
  ];

  // Sheet 7: ભોજન (C5:C204)
  static const List<String> mealSlots = [
    'Breakfast',
    'Lunch',
    'Evening Snacks',
    'Dinner',
  ];

  // Sheet 8: સ્ટાફ (H5:H104)
  static const List<String> staffStatuses = [
    'Active',
    'Inactive',
  ];

  // Sheet 9: સ્ટાફ હાજરી (H5:H204)
  static const List<String> attendanceStatuses = [
    'Present',
    'Absent',
    'Half Day',
    'Leave',
    'Weekly Off',
  ];

  // Sheet 10: ફરિયાદો (G5:G204)
  static const List<String> complaintStatuses = [
    'Open',
    'In Progress',
    'Resolved',
    'Closed',
  ];

  static const List<String> complaintTypes = [
    'Plumbing',
    'Electrical',
    'Cleaning',
    'Food',
    'Wi-Fi/Internet',
    'Furniture',
    'Security',
    'Other',
  ];

  static const List<String> staffShifts = [
    'Full Day',
    'Morning',
    'Evening',
    'Night',
  ];
}
