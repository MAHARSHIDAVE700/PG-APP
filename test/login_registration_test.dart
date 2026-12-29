import 'package:central_pg_management/core/network/direct_access_gate.dart';
import 'package:central_pg_management/core/network/supabase_providers.dart';
import 'package:central_pg_management/core/router/app_router.dart';
import 'package:central_pg_management/core/update/app_update_models.dart';
import 'package:central_pg_management/core/update/app_update_provider.dart';
import 'package:central_pg_management/core/update/app_update_service.dart';
import 'package:central_pg_management/features/settings/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _StubVersionFetcher implements RemoteVersionFetcher {
  @override
  Future<AppVersionConfig> fetchConfig(String url) async =>
      const AppVersionConfig(
        latestVersion: '1.1.3',
        latestVersionCode: 6,
        minimumRequiredVersion: '1.1.0',
        minimumRequiredVersionCode: 3,
        apkDownloadUrl:
            'https://github.com/MAHARSHIDAVE700/PG-APP/releases/download/latest/central-pg-manager.apk',
        updateTitle: 'App Update',
        updateMessage: 'Up to date',
        forceUpdate: false,
      );
}

class _StubPackageInfoReader implements PackageInfoReader {
  @override
  Future<InstalledAppVersion> getInstalledVersion() async =>
      const InstalledAppVersion(
        versionName: '1.1.3',
        versionCode: 6,
        packageName: 'com.centralpg.app',
      );
}

void main() {
  test('App router starts at /dashboard and has no /login route', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final router = container.read(appRouterProvider);
    expect(router.routeInformationProvider.value.uri.path, '/dashboard');
    final hasLoginRoute = router.configuration.routes.any(
      (r) => r is GoRoute && r.path == '/login',
    );
    expect(hasLoginRoute, isFalse);
  });

  testWidgets(
      'DirectAccessGate opens app content directly without login or signup UI',
      (tester) async {
    final mockClient = SupabaseClient(
      'https://example.supabase.co',
      'sb_publishable_test_key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );

    final controller = DirectAccessController(
      client: mockClient,
      fetcher: (_) async => throw Exception('No network'),
      onSessionReady: () {},
    );
    controller.state = const DirectAccessState(ready: true, loading: false);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          supabaseClientProvider.overrideWithValue(mockClient),
          directAccessProvider.overrideWith((_) => controller),
        ],
        child: const MaterialApp(
          home: DirectAccessGate(
            child: Scaffold(body: Text('Direct Dashboard Content')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Direct Dashboard Content'), findsOneWidget);
    expect(find.text('Sign In'), findsNothing);
    expect(find.text('Owner Sign Up'), findsNothing);
    expect(find.text('Owner Verification Code'), findsNothing);
  });

  testWidgets(
      'DirectAccessGate shows retry UI without login fields if initial session fetch fails',
      (tester) async {
    final mockClient = SupabaseClient(
      'https://example.supabase.co',
      'sb_publishable_test_key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          supabaseClientProvider.overrideWithValue(mockClient),
          directSessionFetcherProvider.overrideWithValue(
            (_) async => throw Exception('Network unavailable'),
          ),
        ],
        child: const MaterialApp(
          home: DirectAccessGate(
            child: Scaffold(body: Text('Direct Dashboard Content')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Shree Ram Home PG'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('Sign In'), findsNothing);
    expect(find.text('Owner Sign Up'), findsNothing);
    expect(find.byType(TextFormField), findsNothing);
  });

  testWidgets(
      'Settings screen hides Sign Out and Change Password when login is removed',
      (tester) async {
    final mockClient = SupabaseClient(
      'https://example.supabase.co',
      'sb_publishable_test_key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    final updateService = AppUpdateService(
      versionConfigUrl:
          'https://raw.githubusercontent.com/MAHARSHIDAVE700/PG-APP/main/version.json',
      packageInfoReader: _StubPackageInfoReader(),
      versionFetcher: _StubVersionFetcher(),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          supabaseClientProvider.overrideWithValue(mockClient),
          appUpdateServiceProvider.overrideWithValue(updateService),
          currentOwnerProvider.overrideWith(
            (_) async => const OwnerProfile(
              id: 'owner-1',
              fullName: 'PG Owner',
              email: 'owner@example.com',
              isActive: true,
            ),
          ),
          branchesListProvider.overrideWith((_) async => const []),
          idSequencesProvider.overrideWith((_) async => const []),
          activityLogsProvider.overrideWith((_) async => const []),
        ],
        child: const MaterialApp(
          home: SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('PG Owner'), findsOneWidget);
    expect(find.text('Sign Out'), findsNothing);
    expect(find.text('Change Password'), findsNothing);
  });
}
