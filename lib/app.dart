import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/network/direct_access_gate.dart';
import 'core/network/supabase_providers.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'core/update/app_update_gate.dart';

class CentralPgApp extends ConsumerWidget {
  const CentralPgApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    final themeMode = ref.watch(themeModeProvider);

    return MaterialApp.router(
      title: 'Shree Ram Home PG',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
      routerConfig: router,
      builder: (context, child) => AppUpdateGate(
        child: DirectAccessGate(
          child: child ?? const SizedBox.shrink(),
        ),
      ),
    );
  }
}
