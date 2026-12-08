import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'app.dart';
import 'core/config/app_config.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize Supabase (falls back to safe placeholder URL if --dart-define is not set yet)
  await Supabase.initialize(
    url: AppEnv.isConfigured
        ? AppEnv.supabaseUrl
        : 'https://placeholder.supabase.co',
    publishableKey: AppEnv.isConfigured
        ? AppEnv.supabaseAnonKey
        : 'placeholder-anon-key',
  );

  runApp(
    const ProviderScope(
      child: CentralPgApp(),
    ),
  );
}
