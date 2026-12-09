import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:central_pg_management/core/network/supabase_providers.dart';
import 'package:central_pg_management/core/update/app_update_gate.dart';
import 'package:central_pg_management/core/update/app_update_models.dart';
import 'package:central_pg_management/core/update/app_update_provider.dart';
import 'package:central_pg_management/core/update/app_update_service.dart';
import 'package:central_pg_management/features/settings/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakePackageInfoReader implements PackageInfoReader {
  InstalledAppVersion current;
  _FakePackageInfoReader(this.current);

  @override
  Future<InstalledAppVersion> getInstalledVersion() async => current;
}

class _FakeVersionFetcher implements RemoteVersionFetcher {
  Future<AppVersionConfig> Function(String url) handler;
  _FakeVersionFetcher(this.handler);

  @override
  Future<AppVersionConfig> fetchConfig(String url) => handler(url);
}

class _FakePrefsStore implements UpdatePreferencesStore {
  AppVersionConfig? cached;
  int? dismissedCode;
  DateTime? dismissedAt;

  @override
  Future<AppVersionConfig?> readCachedConfig() async => cached;

  @override
  Future<void> saveCachedConfig(AppVersionConfig config) async {
    cached = config;
  }

  @override
  Future<void> markOptionalPromptDismissed(
    int latestVersionCode, {
    DateTime? now,
  }) async {
    dismissedCode = latestVersionCode;
    dismissedAt = now ?? DateTime.now();
  }

  @override
  Future<bool> shouldSuppressOptionalPrompt(
    int latestVersionCode, {
    DateTime? now,
  }) async {
    if (dismissedCode == null || dismissedAt == null) return false;
    if (dismissedCode! < latestVersionCode) return false;
    final elapsed = (now ?? DateTime.now()).difference(dismissedAt!);
    return elapsed < const Duration(hours: 24);
  }

  @override
  Future<void> clearOptionalDismissal() async {
    dismissedCode = null;
    dismissedAt = null;
  }
}

class _FakeDownloadTransport implements ApkDownloadTransport {
  Future<File> Function({
    required String url,
    required File destinationFile,
    required void Function(int receivedBytes, int? totalBytes) onProgress,
    Future<int?> Function()? availableStorageBytesProvider,
    bool Function()? isCancelled,
  }) handler;

  _FakeDownloadTransport(this.handler);

  @override
  Future<File> downloadApk({
    required String url,
    required File destinationFile,
    required void Function(int receivedBytes, int? totalBytes) onProgress,
    Future<int?> Function()? availableStorageBytesProvider,
    bool Function()? isCancelled,
  }) {
    return handler(
      url: url,
      destinationFile: destinationFile,
      onProgress: onProgress,
      availableStorageBytesProvider: availableStorageBytesProvider,
      isCancelled: isCancelled,
    );
  }
}

class _FakeInstallerPlatform implements ApkInstallerPlatform {
  int? availableStorageBytes = 500 * 1024 * 1024;
  ApkVerificationResult verificationResult = const ApkVerificationResult(
    valid: true,
    packageName: 'com.centralpg.app',
    versionCode: 4,
    versionName: '2.0.0',
    signatureMatches: true,
  );
  bool canInstall = true;
  bool openedSettings = false;
  bool launchStarted = true;
  int installCalls = 0;

  @override
  Future<int?> getAvailableStorageBytes(String path) async =>
      availableStorageBytes;

  @override
  Future<ApkVerificationResult> verifyApk(String filePath) async =>
      verificationResult;

  @override
  Future<bool> canRequestPackageInstalls() async => canInstall;

  @override
  Future<bool> openInstallPermissionSettings() async {
    openedSettings = true;
    return true;
  }

  @override
  Future<ApkInstallLaunchResult> installApk(String filePath) async {
    installCalls++;
    if (!canInstall) {
      return const ApkInstallLaunchResult(
        started: false,
        reason: 'permission_required',
      );
    }
    return ApkInstallLaunchResult(
      started: launchStarted,
      reason: launchStarted ? null : 'Installer failed',
    );
  }
}

AppVersionConfig _makeConfig({
  String latestVersion = '1.1.0',
  int latestVersionCode = 3,
  String minVersion = '1.0.0',
  int minVersionCode = 1,
  bool forceUpdate = false,
  String url =
      'https://github.com/MAHARSHIDAVE700/PG-APP/releases/download/latest/central-pg-manager.apk',
  String title = 'App Update Available',
  String message = 'A new release is ready.',
}) {
  return AppVersionConfig(
    latestVersion: latestVersion,
    latestVersionCode: latestVersionCode,
    minimumRequiredVersion: minVersion,
    minimumRequiredVersionCode: minVersionCode,
    apkDownloadUrl: url,
    updateTitle: title,
    updateMessage: message,
    forceUpdate: forceUpdate,
  );
}

void main() {
  const validConfigUrl =
      'https://raw.githubusercontent.com/MAHARSHIDAVE700/PG-APP/main/version.json';

  group('Version comparison, URL validation & schema parsing', () {
    test('9. APK URL validation accepts trusted HTTPS GitHub .apk URLs only',
        () {
      expect(
        AppVersionConfig.isTrustedApkUrl(
          'https://github.com/MAHARSHIDAVE700/PG-APP/releases/download/latest/central-pg-manager.apk',
        ),
        isTrue,
      );
      expect(
        AppVersionConfig.isTrustedApkUrl(
          'http://github.com/MAHARSHIDAVE700/PG-APP/releases/download/latest/central-pg-manager.apk',
        ),
        isFalse,
      );
      expect(
        AppVersionConfig.isTrustedApkUrl('https://evil.example.com/fake.apk'),
        isFalse,
      );
      expect(
        AppVersionConfig.isTrustedApkUrl('file:///sdcard/Download/app.apk'),
        isFalse,
      );
      expect(
        AppVersionConfig.isTrustedApkUrl(
          'https://github.com/MAHARSHIDAVE700/PG-APP/releases/latest',
        ),
        isFalse,
      );
    });

    test('5. Invalid or missing version.json fields fail strict validation', () {
      expect(AppVersionConfig.tryParse({}), isNull);
      expect(
        AppVersionConfig.tryParse({
          'latest_version': 'not-semver',
          'latest_version_code': 3,
          'minimum_required_version': '1.0.0',
          'minimum_required_version_code': 1,
          'apk_download_url':
              'https://github.com/MAHARSHIDAVE700/PG-APP/releases/download/latest/central-pg-manager.apk',
          'update_title': 'Title',
          'update_message': 'Body',
          'force_update': false,
        }),
        isNull,
      );
      expect(
        AppVersionConfig.tryParse({
          'latest_version': '1.1.0',
          'latest_version_code': 2,
          'minimum_required_version': '2.0.0',
          'minimum_required_version_code': 5, // exceeds latest_version_code
          'apk_download_url':
              'https://github.com/MAHARSHIDAVE700/PG-APP/releases/download/latest/central-pg-manager.apk',
          'update_title': 'Title',
          'update_message': 'Body',
          'force_update': true,
        }),
        isNull,
      );
      expect(
        AppVersionConfig.tryParse({
          'latest_version': '1.1.0',
          'latest_version_code': 3,
          'minimum_required_version': '1.0.0',
          'minimum_required_version_code': 1,
          'apk_download_url': 'http://github.com/a/b/c.apk', // non-HTTPS
          'update_title': 'Title',
          'update_message': 'Body',
          'force_update': false,
        }),
        isNull,
      );
    });

    test('10. Version code comparison enforces Rules A, B, and C accurately',
        () {
      const v1 = InstalledAppVersion(
        versionName: '1.0.0',
        versionCode: 1,
        packageName: 'com.centralpg.app',
      );
      const v2 = InstalledAppVersion(
        versionName: '2.0.0',
        versionCode: 2,
        packageName: 'com.centralpg.app',
      );
      const v10NameSameCode = InstalledAppVersion(
        versionName: '1.10.0',
        versionCode: 3,
        packageName: 'com.centralpg.app',
      );

      // Installed 1, Latest 2, Min 1 -> Optional
      expect(
        evaluateUpdateAvailability(
          v1,
          _makeConfig(
            latestVersion: '1.1.0',
            latestVersionCode: 2,
            minVersion: '1.0.0',
            minVersionCode: 1,
          ),
        ),
        UpdateAvailability.optional,
      );

      // Installed 1, Latest 3, Min 2 -> Mandatory
      expect(
        evaluateUpdateAvailability(
          v1,
          _makeConfig(
            latestVersion: '2.1.0',
            latestVersionCode: 3,
            minVersion: '2.0.0',
            minVersionCode: 2,
            forceUpdate: true,
          ),
        ),
        UpdateAvailability.mandatory,
      );

      // Installed 2, Latest 3, Min 2 -> Optional (meets min 2)
      expect(
        evaluateUpdateAvailability(
          v2,
          _makeConfig(
            latestVersion: '2.1.0',
            latestVersionCode: 3,
            minVersion: '2.0.0',
            minVersionCode: 2,
          ),
        ),
        UpdateAvailability.optional,
      );

      // Installed 3, Latest 3, Min 2 -> Up to date
      expect(
        evaluateUpdateAvailability(
          v10NameSameCode,
          _makeConfig(
            latestVersion: '1.10.0',
            latestVersionCode: 3,
            minVersion: '1.9.0',
            minVersionCode: 2,
          ),
        ),
        UpdateAvailability.upToDate,
      );
    });
  });

  group('AppUpdateService behavior & offline fallback', () {
    late Directory tempRoot;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('pg_app_update_test_');
    });

    tearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test('1. App already up to date returns upToDate without prompting',
        () async {
      final service = AppUpdateService(
        versionConfigUrl: validConfigUrl,
        packageInfoReader: _FakePackageInfoReader(const InstalledAppVersion(
          versionName: '1.1.0',
          versionCode: 3,
          packageName: 'com.centralpg.app',
        )),
        versionFetcher: _FakeVersionFetcher(
          (_) async => _makeConfig(latestVersion: '1.1.0', latestVersionCode: 3),
        ),
        preferencesStore: _FakePrefsStore(),
        tempDirProvider: () async => tempRoot,
      );

      final outcome = await service.checkForUpdates();
      expect(outcome.availability, UpdateAvailability.upToDate);
      expect(outcome.showOptionalDialog, isFalse);
    });

    test('2. Optional update prompts once then respects Later cooldown',
        () async {
      final prefs = _FakePrefsStore();
      final service = AppUpdateService(
        versionConfigUrl: validConfigUrl,
        packageInfoReader: _FakePackageInfoReader(const InstalledAppVersion(
          versionName: '1.0.0',
          versionCode: 1,
          packageName: 'com.centralpg.app',
        )),
        versionFetcher: _FakeVersionFetcher(
          (_) async => _makeConfig(
            latestVersion: '1.1.0',
            latestVersionCode: 2,
            minVersion: '1.0.0',
            minVersionCode: 1,
          ),
        ),
        preferencesStore: prefs,
        tempDirProvider: () async => tempRoot,
      );

      final first = await service.checkForUpdates();
      expect(first.availability, UpdateAvailability.optional);
      expect(first.showOptionalDialog, isTrue);

      await service.dismissOptionalUpdate(2);

      final repeatedAuto = await service.checkForUpdates(manual: false);
      expect(repeatedAuto.availability, UpdateAvailability.optional);
      expect(repeatedAuto.showOptionalDialog, isFalse);

      // Manual check from Settings overrides dismissal cooldown
      final manualCheck = await service.checkForUpdates(manual: true);
      expect(manualCheck.showOptionalDialog, isTrue);
    });

    test('6. Network unavailable never locks out user without cached mandatory config',
        () async {
      final service = AppUpdateService(
        versionConfigUrl: validConfigUrl,
        packageInfoReader: _FakePackageInfoReader(const InstalledAppVersion(
          versionName: '1.0.1',
          versionCode: 2,
          packageName: 'com.centralpg.app',
        )),
        versionFetcher: _FakeVersionFetcher(
          (_) async => throw const AppUpdateException('No internet'),
        ),
        preferencesStore: _FakePrefsStore(),
        tempDirProvider: () async => tempRoot,
      );

      final outcome = await service.checkForUpdates();
      expect(outcome.availability, UpdateAvailability.upToDate);
      expect(outcome.showOptionalDialog, isFalse);
      expect(outcome.errorMessage, 'No internet');
    });

    test('4 & 6. Cached mandatory requirement remains enforced when offline',
        () async {
      final prefs = _FakePrefsStore();
      var online = true;
      final service = AppUpdateService(
        versionConfigUrl: validConfigUrl,
        packageInfoReader: _FakePackageInfoReader(const InstalledAppVersion(
          versionName: '1.0.0',
          versionCode: 1,
          packageName: 'com.centralpg.app',
        )),
        versionFetcher: _FakeVersionFetcher((_) async {
          if (!online) throw const AppUpdateException('Offline');
          return _makeConfig(
            latestVersion: '2.0.0',
            latestVersionCode: 4,
            minVersion: '2.0.0',
            minVersionCode: 4,
            forceUpdate: true,
          );
        }),
        preferencesStore: prefs,
        tempDirProvider: () async => tempRoot,
      );

      final first = await service.checkForUpdates();
      expect(first.availability, UpdateAvailability.mandatory);

      online = false;
      final offlineOutcome = await service.checkForUpdates();
      expect(offlineOutcome.availability, UpdateAvailability.mandatory);
      expect(offlineOutcome.fromCache, isTrue);
    });
  });

  group('AppUpdateGate UI, download progress, retry & cancellation', () {
    late Directory tempRoot;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('pg_app_gate_test_');
    });

    tearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    testWidgets(
        '3, 7 & 8. Mandatory update blocks app, shows progress, retries on failure, and handles cancellation',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final prefs = _FakePrefsStore();
      final installer = _FakeInstallerPlatform();
      final progressCompleter = Completer<void>();
      var attempt = 0;

      final service = AppUpdateService(
        versionConfigUrl: validConfigUrl,
        packageInfoReader: _FakePackageInfoReader(const InstalledAppVersion(
          versionName: '1.0.0',
          versionCode: 1,
          packageName: 'com.centralpg.app',
        )),
        versionFetcher: _FakeVersionFetcher(
          (_) async => _makeConfig(
            latestVersion: '2.0.0',
            latestVersionCode: 4,
            minVersion: '2.0.0',
            minVersionCode: 4,
            forceUpdate: true,
            title: 'Critical Update 2.0',
            message: 'Please install v2.0.0 to continue.',
          ),
        ),
        downloadTransport: _FakeDownloadTransport(({
          required url,
          required destinationFile,
          required onProgress,
          availableStorageBytesProvider,
          isCancelled,
        }) async {
          attempt++;
          if (attempt == 1) {
            onProgress(25 * 1024 * 1024, 100 * 1024 * 1024);
            throw const AppUpdateException('Connection timed out');
          }
          onProgress(50 * 1024 * 1024, 100 * 1024 * 1024);
          await progressCompleter.future;
          onProgress(100 * 1024 * 1024, 100 * 1024 * 1024);
          destinationFile.parent.createSync(recursive: true);
          destinationFile.writeAsBytesSync(List<int>.filled(1024, 1));
          return destinationFile;
        }),
        installerPlatform: installer,
        preferencesStore: prefs,
        tempDirProvider: () async => tempRoot,
      );

      late AppUpdateController controller;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appUpdateServiceProvider.overrideWithValue(service),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                controller = ref.read(appUpdateProvider.notifier);
                return const AppUpdateGate(
                  child: Scaffold(body: Text('Protected Dashboard')),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Mandatory screen displayed with NO Later button
      expect(find.text('Critical Update 2.0'), findsOneWidget);
      expect(find.text('Please install v2.0.0 to continue.'), findsOneWidget);
      expect(find.text('Update Now'), findsOneWidget);
      expect(find.text('Later'), findsNothing);
      expect(find.text('Close'), findsNothing);

      // Underlying dashboard touches are blocked
      expect(find.text('Protected Dashboard').hitTestable(), findsNothing);

      // Attempt 1 fails -> Retry Download appears
      await tester.ensureVisible(find.text('Update Now'));
      await tester.tap(find.text('Update Now'));
      await tester.pumpAndSettle();
      expect(find.text('Connection timed out'), findsOneWidget);
      expect(find.text('Retry Download'), findsOneWidget);

      // Attempt 2 -> shows 50% progress, then completes and launches installer
      await tester.ensureVisible(find.text('Retry Download'));
      await tester.tap(find.text('Retry Download'));
      await tester.pump();
      expect(find.textContaining('50%'), findsOneWidget);

      progressCompleter.complete();
      await tester.pumpAndSettle();
      expect(installer.installCalls, 1);

      // User cancels system installer and resumes app -> remains locked on MandatoryUpdateScreen
      await controller.onAppResumed();
      await tester.pumpAndSettle();
      expect(find.text('Critical Update 2.0'), findsOneWidget);
      expect(
        find.textContaining('Installation was cancelled'),
        findsOneWidget,
      );
    });

    testWidgets(
        '2. Optional update dialog renders Update Now and Later, and Later unlocks app',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final service = AppUpdateService(
        versionConfigUrl: validConfigUrl,
        packageInfoReader: _FakePackageInfoReader(const InstalledAppVersion(
          versionName: '1.1.0',
          versionCode: 3,
          packageName: 'com.centralpg.app',
        )),
        versionFetcher: _FakeVersionFetcher(
          (_) async => _makeConfig(
            latestVersion: '1.2.0',
            latestVersionCode: 4,
            minVersion: '1.0.0',
            minVersionCode: 1,
            forceUpdate: false,
            title: 'Optional Release 1.2.0',
            message: 'Includes speed improvements.',
          ),
        ),
        preferencesStore: _FakePrefsStore(),
        tempDirProvider: () async => tempRoot,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appUpdateServiceProvider.overrideWithValue(service),
          ],
          child: const MaterialApp(
            home: AppUpdateGate(
              child: Scaffold(body: Text('Main Dashboard Content')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Optional Release 1.2.0'), findsOneWidget);
      expect(find.text('Update Now'), findsOneWidget);
      expect(find.text('Later'), findsOneWidget);

      await tester.tap(find.text('Later'));
      await tester.pumpAndSettle();

      expect(find.text('Optional Release 1.2.0'), findsNothing);
      expect(find.text('Main Dashboard Content'), findsOneWidget);
    });
  });

  group('Durable optional dismissal persistence & simulated app restart', () {
    late Directory supportDir;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      supportDir = await Directory.systemTemp.createTemp('pg_support_dir_');
    });

    tearDown(() async {
      if (await supportDir.exists()) {
        await supportDir.delete(recursive: true);
      }
    });

    test(
        'stores version code & timestamp as one atomic record with 24h cooldown and recovery',
        () async {
      final store = SharedPreferencesUpdateStore(
        supportDirProvider: () async => supportDir,
      );
      final t0 = DateTime.utc(2026, 12, 9, 10, 0, 0);

      await store.markOptionalPromptDismissed(4, now: t0);

      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('app_update_optional_dismissal_v1');
      expect(raw, isNotNull);
      final decoded = jsonDecode(raw!) as Map<String, dynamic>;
      expect(decoded['version_code'], 4);
      expect(decoded['dismissed_at_ms'], t0.millisecondsSinceEpoch);

      final durableFile =
          File('${supportDir.path}${Platform.pathSeparator}app_update_dismissal_v1.json');
      expect(durableFile.existsSync(), isTrue);

      // Same version within 24h -> suppressed
      expect(
        await store.shouldSuppressOptionalPrompt(
          4,
          now: t0.add(const Duration(hours: 23)),
        ),
        isTrue,
      );

      // Same version after 24h -> re-prompts
      expect(
        await store.shouldSuppressOptionalPrompt(
          4,
          now: t0.add(const Duration(hours: 24, minutes: 1)),
        ),
        isFalse,
      );

      // Higher version code -> re-prompts immediately even within 24h
      expect(
        await store.shouldSuppressOptionalPrompt(
          5,
          now: t0.add(const Duration(minutes: 5)),
        ),
        isFalse,
      );

      // Simulate SharedPreferences XML loss while durable file remains flushed
      SharedPreferences.setMockInitialValues({});
      expect(
        await store.shouldSuppressOptionalPrompt(
          4,
          now: t0.add(const Duration(minutes: 10)),
        ),
        isTrue,
      );

      // Verify incomplete legacy 2-key entry without timestamp never suppresses falsely
      await store.clearOptionalDismissal();
      SharedPreferences.setMockInitialValues({
        'app_update_dismissed_version_code': 4,
      });
      expect(await store.shouldSuppressOptionalPrompt(4, now: t0), isFalse);
    });

    testWidgets(
        'Later closes dialog immediately, persists across simulated restart, and allows manual re-check',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final writeGate = Completer<void>();
      var latestCode = 4;
      var latestName = '1.1.1';

      final delayedStore = _DelayedRealPrefsStore(
        supportDirProvider: () async => supportDir,
        delayFuture: writeGate.future,
      );

      final service1 = AppUpdateService(
        versionConfigUrl: validConfigUrl,
        packageInfoReader: _FakePackageInfoReader(const InstalledAppVersion(
          versionName: '1.1.0',
          versionCode: 3,
          packageName: 'com.centralpg.app',
        )),
        versionFetcher: _FakeVersionFetcher(
          (_) async => _makeConfig(
            latestVersion: latestName,
            latestVersionCode: latestCode,
            minVersion: '1.1.0',
            minVersionCode: 3,
            title: 'Optional Release $latestName',
          ),
        ),
        preferencesStore: delayedStore,
        tempDirProvider: () async => supportDir,
      );

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('session_1'),
          overrides: [appUpdateServiceProvider.overrideWithValue(service1)],
          child: const MaterialApp(
            home: AppUpdateGate(
              child: Scaffold(body: Text('Dashboard Session 1')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Optional Release 1.1.1'), findsOneWidget);

      // Tap Later while disk write is still in progress:
      await tester.tap(find.text('Later'));
      await tester.pump();

      // Dialog must close immediately, before persistence completes:
      expect(find.text('Optional Release 1.1.1'), findsNothing);
      expect(find.text('Dashboard Session 1'), findsOneWidget);

      // Attempting Android Back during in-progress save must be intercepted cleanly:
      final handledBackDuringSave = await tester.binding.handlePopRoute();
      expect(handledBackDuringSave, isTrue);
      expect(find.text('Dashboard Session 1'), findsOneWidget);

      // Finish saving before restarting app:
      writeGate.complete();
      await tester.pumpAndSettle();

      // Simulate full app close & reopen with fresh ProviderScope + SharedPreferencesUpdateStore:
      final realStoreSession2 = SharedPreferencesUpdateStore(
        supportDirProvider: () async => supportDir,
      );
      final service2 = AppUpdateService(
        versionConfigUrl: validConfigUrl,
        packageInfoReader: _FakePackageInfoReader(const InstalledAppVersion(
          versionName: '1.1.0',
          versionCode: 3,
          packageName: 'com.centralpg.app',
        )),
        versionFetcher: _FakeVersionFetcher(
          (_) async => _makeConfig(
            latestVersion: latestName,
            latestVersionCode: latestCode,
            minVersion: '1.1.0',
            minVersionCode: 3,
            title: 'Optional Release $latestName',
          ),
        ),
        preferencesStore: realStoreSession2,
        tempDirProvider: () async => supportDir,
      );

      late AppUpdateController controller2;
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('session_2'),
          overrides: [appUpdateServiceProvider.overrideWithValue(service2)],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                controller2 = ref.read(appUpdateProvider.notifier);
                return const AppUpdateGate(
                  child: Scaffold(body: Text('Dashboard Session 2')),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Suppressed on reopen for same latest_version_code (4):
      expect(find.text('Optional Release 1.1.1'), findsNothing);
      expect(find.text('Dashboard Session 2'), findsOneWidget);

      // Manual check bypasses cooldown:
      await controller2.checkManually();
      await tester.pumpAndSettle();
      expect(find.text('Optional Release 1.1.1'), findsOneWidget);

      // Back button dismisses optional dialog cleanly without popping route:
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Optional Release 1.1.1'), findsNothing);
      expect(find.text('Dashboard Session 2'), findsOneWidget);

      // Higher latest_version_code (5) shows new optional update on next restart:
      latestCode = 5;
      latestName = '1.1.2';
      final service3 = AppUpdateService(
        versionConfigUrl: validConfigUrl,
        packageInfoReader: _FakePackageInfoReader(const InstalledAppVersion(
          versionName: '1.1.0',
          versionCode: 3,
          packageName: 'com.centralpg.app',
        )),
        versionFetcher: _FakeVersionFetcher(
          (_) async => _makeConfig(
            latestVersion: latestName,
            latestVersionCode: latestCode,
            minVersion: '1.1.0',
            minVersionCode: 3,
            title: 'Optional Release $latestName',
          ),
        ),
        preferencesStore: SharedPreferencesUpdateStore(
          supportDirProvider: () async => supportDir,
        ),
        tempDirProvider: () async => supportDir,
      );

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('session_3'),
          overrides: [appUpdateServiceProvider.overrideWithValue(service3)],
          child: const MaterialApp(
            home: AppUpdateGate(
              child: Scaffold(body: Text('Dashboard Session 3')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Optional Release 1.1.2'), findsOneWidget);
    });

    testWidgets(
        'Settings screen displays installed version and build number accurately',
        (tester) async {
      final mockClient = SupabaseClient(
        'https://example.supabase.co',
        'sb_publishable_test_key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      final service = AppUpdateService(
        versionConfigUrl: validConfigUrl,
        packageInfoReader: _FakePackageInfoReader(const InstalledAppVersion(
          versionName: '1.1.0',
          versionCode: 3,
          packageName: 'com.centralpg.app',
        )),
        versionFetcher: _FakeVersionFetcher(
          (_) async => _makeConfig(
            latestVersion: '1.1.0',
            latestVersionCode: 3,
            minVersion: '1.1.0',
            minVersionCode: 3,
          ),
        ),
        preferencesStore: _FakePrefsStore(),
        tempDirProvider: () async => supportDir,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            supabaseClientProvider.overrideWithValue(mockClient),
            appUpdateServiceProvider.overrideWithValue(service),
            currentOwnerProvider.overrideWith((_) async => null),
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

      expect(find.text('App Version & Updates'), findsOneWidget);
      expect(find.text('Installed: v1.1.0 (Build 3)'), findsOneWidget);
      expect(find.text('Check Updates'), findsOneWidget);
    });
  });
}

class _DelayedRealPrefsStore extends SharedPreferencesUpdateStore {
  final Future<void> delayFuture;

  const _DelayedRealPrefsStore({
    required super.supportDirProvider,
    required this.delayFuture,
  });

  @override
  Future<void> markOptionalPromptDismissed(
    int latestVersionCode, {
    DateTime? now,
  }) async {
    await delayFuture;
    await super.markOptionalPromptDismissed(latestVersionCode, now: now);
  }
}
