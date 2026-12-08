import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final supabaseClientProvider = Provider<SupabaseClient>((ref) {
  return Supabase.instance.client;
});

final authStateChangesProvider = StreamProvider<AuthState>((ref) {
  return ref.watch(supabaseClientProvider).auth.onAuthStateChange;
});

class OwnerProfile {
  final String id;
  final String fullName;
  final String email;
  final String? phone;
  final bool isActive;

  const OwnerProfile({
    required this.id,
    required this.fullName,
    required this.email,
    this.phone,
    required this.isActive,
  });

  factory OwnerProfile.fromMap(Map<String, dynamic> map) {
    return OwnerProfile(
      id: map['id'] as String,
      fullName: (map['full_name'] as String?) ?? 'Owner',
      email: (map['email'] as String?) ?? '',
      phone: map['phone'] as String?,
      isActive: (map['is_active'] as bool?) ?? false,
    );
  }
}

/// Fetches the currently signed-in owner record from `public.owners`.
final currentOwnerProvider = FutureProvider<OwnerProfile?>((ref) async {
  ref.watch(authStateChangesProvider);
  final client = ref.watch(supabaseClientProvider);
  final user = client.auth.currentUser;
  if (user == null) return null;

  final res = await client
      .from('owners')
      .select()
      .eq('id', user.id)
      .maybeSingle();

  if (res == null) return null;
  final profile = OwnerProfile.fromMap(res);
  return profile.isActive ? profile : null;
});

/// Global branch filter (`null` means All 3 PG Branches).
final selectedBranchIdProvider = StateProvider<String?>((ref) => null);

/// Persistent ThemeMode (Light / Dark / System)
class ThemeModeNotifier extends StateNotifier<ThemeMode> {
  ThemeModeNotifier() : super(ThemeMode.system) {
    _load();
  }

  static const _prefKey = 'theme_mode';

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final idx = prefs.getInt(_prefKey);
    if (idx != null && idx >= 0 && idx < ThemeMode.values.length) {
      state = ThemeMode.values[idx];
    }
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    state = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_prefKey, mode.index);
  }
}

final themeModeProvider =
    StateNotifierProvider<ThemeModeNotifier, ThemeMode>((ref) {
  return ThemeModeNotifier();
});

/// Persistent Gujarati bilingual label toggle
class GujaratiLabelsNotifier extends StateNotifier<bool> {
  GujaratiLabelsNotifier() : super(true) {
    _load();
  }

  static const _prefKey = 'show_gujarati_labels';

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    state = prefs.getBool(_prefKey) ?? true;
  }

  Future<void> toggle(bool value) async {
    state = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefKey, value);
  }
}

final gujaratiLabelsProvider =
    StateNotifierProvider<GujaratiLabelsNotifier, bool>((ref) {
  return GujaratiLabelsNotifier();
});

/// Shared branch list provider (used across all 12 modules)
final branchesListProvider =
    FutureProvider<List<Map<String, dynamic>>>((ref) async {
  final client = ref.watch(supabaseClientProvider);
  final data = await client
      .from('branches')
      .select()
      .eq('is_active', true)
      .order('branch_code');
  return List<Map<String, dynamic>>.from(data);
});

/// Realtime synchronization signal: increments whenever any table changes
final realtimeSyncTickProvider = StateProvider<int>((ref) => 0);
