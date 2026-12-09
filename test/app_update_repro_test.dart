import 'dart:async';
import 'package:central_pg_management/core/update/app_update_gate.dart';
import 'package:central_pg_management/core/update/app_update_models.dart';
import 'package:central_pg_management/core/update/app_update_provider.dart';
import 'package:central_pg_management/core/update/app_update_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubVersionFetcher implements RemoteVersionFetcher {
  final AppVersionConfig config;
  _StubVersionFetcher(this.config);

  @override
  Future<AppVersionConfig> fetchConfig(String url) async => config;
}

class _StubPackageInfoReader implements PackageInfoReader {
  final InstalledAppVersion version;
  _StubPackageInfoReader(this.version);

  @override
  Future<InstalledAppVersion> getInstalledVersion() async => version;
}

class _SlowDismissalStore extends SharedPreferencesUpdateStore {
  final Completer<void> writeGate;
  _SlowDismissalStore(this.writeGate);

  @override
  Future<void> markOptionalPromptDismissed(
    int latestVersionCode, {
    DateTime? now,
  }) async {
    await writeGate.future;
    await super.markOptionalPromptDismissed(latestVersionCode, now: now);
  }
}

void main() {
  testWidgets(
      'REPRO: existing implementation blocks dialog close on slow write and pops underlying route on Back',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final writeGate = Completer<void>();
    final store = _SlowDismissalStore(writeGate);

    const installed = InstalledAppVersion(
      versionName: '1.1.0',
      versionCode: 3,
      packageName: 'com.centralpg.app',
    );
    const config = AppVersionConfig(
      latestVersion: '1.1.1',
      latestVersionCode: 4,
      minimumRequiredVersion: '1.1.0',
      minimumRequiredVersionCode: 3,
      apkDownloadUrl:
          'https://github.com/MAHARSHIDAVE700/PG-APP/releases/download/latest/central-pg-manager.apk',
      updateTitle: 'App Update Available',
      updateMessage: 'Update ready.',
      forceUpdate: false,
    );

    final service = AppUpdateService(
      versionConfigUrl:
          'https://raw.githubusercontent.com/MAHARSHIDAVE700/PG-APP/main/version.json',
      packageInfoReader: _StubPackageInfoReader(installed),
      versionFetcher: _StubVersionFetcher(config),
      preferencesStore: store,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appUpdateServiceProvider.overrideWithValue(service)],
        child: const MaterialApp(
          home: AppUpdateGate(
            child: Scaffold(body: Text('Home')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('App Update Available'), findsOneWidget);

    // Tap Later while store write is still pending:
    await tester.tap(find.text('Later'));
    await tester.pump();

    // Expect it closes immediately once fixed; currently it remains open until writeGate completes!
    expect(
      find.text('App Update Available'),
      findsNothing,
      reason: 'Optional dialog should close immediately when Later is tapped.',
    );

    writeGate.complete();
    await tester.pumpAndSettle();
  });

  test('REPRO: existing SharedPreferencesUpdateStore fails when two-key write is split',
      () async {
    // Simulate partial flush of the 2-key legacy schema (only code persisted before kill)
    SharedPreferences.setMockInitialValues({
      'app_update_dismissed_version_code': 4,
    });
    const store = SharedPreferencesUpdateStore();
    expect(
      await store.shouldSuppressOptionalPrompt(4),
      isFalse,
      reason: 'Reproduces 2-key split loss returning false on reopen.',
    );
  });
}
