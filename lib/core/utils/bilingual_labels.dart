class BilingualLabels {
  static const Map<String, String> gujarati = {
    'dashboard': 'મુખ્ય ડેશબોર્ડ',
    'branches': 'PG શાખાઓ',
    'residents': 'રહેવાસીઓ',
    'rooms_beds': 'રૂમ અને બેડ',
    'fee_payments': 'ફી ચુકવણી',
    'expenses': 'ખર્ચ',
    'food_meals': 'ભોજન',
    'staff': 'સ્ટાફ',
    'staff_attendance': 'સ્ટાફ હાજરી',
    'complaints': 'ફરિયાદો',
    'settings': 'સેટિંગ્સ',
    'app_config': 'એપ સેટઅપ',
    'total_branches': 'કુલ PG શાખાઓ',
    'total_bed_capacity': 'કુલ બેડ ક્ષમતા',
    'occupied_beds': 'ભરેલા બેડ',
    'available_beds': 'ખાલી બેડ',
    'active_residents': 'હાલના રહેવાસીઓ',
    'month_collected_fees': 'આ મહિનાની વસૂલ થયેલી ફી',
    'month_expenses': 'આ મહિનાનો કુલ ખર્ચ',
    'open_complaints': 'બાકી ફરિયાદો',
  };

  static String subtitle(String key, bool showGujarati) {
    if (!showGujarati) return '';
    return gujarati[key] ?? '';
  }

  static String titleWithGu(String english, String key, bool showGujarati) {
    final gu = gujarati[key];
    if (!showGujarati || gu == null) return english;
    return '$english ($gu)';
  }
}
