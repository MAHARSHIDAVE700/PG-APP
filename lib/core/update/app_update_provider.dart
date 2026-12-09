import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/app_config.dart';
import 'app_update_models.dart';
import 'app_update_service.dart';

@immutable
class AppUpdateState {
  final bool checking;
  final InstalledAppVersion? installed;
  final AppVersionConfig? config;
  final UpdateAvailability availability;
  final bool showOptionalPrompt;
  final UpdateDownloadPhase downloadPhase;
  final double? downloadProgress;
  final int receivedBytes;
  final int? totalBytes;
  final String? downloadedApkPath;
  final String? statusMessage;
  final String? errorMessage;
  final bool fromCache;
  final DateTime? lastCheckedAt;
  final bool awaitingPermissionReturn;
  final bool isSavingDismissal;

  const AppUpdateState({
    this.checking = false,
    this.installed,
    this.config,
    this.availability = UpdateAvailability.upToDate,
    this.showOptionalPrompt = false,
    this.downloadPhase = UpdateDownloadPhase.idle,
    this.downloadProgress,
    this.receivedBytes = 0,
    this.totalBytes,
    this.downloadedApkPath,
    this.statusMessage,
    this.errorMessage,
    this.fromCache = false,
    this.lastCheckedAt,
    this.awaitingPermissionReturn = false,
    this.isSavingDismissal = false,
  });

  bool get isBusy =>
      downloadPhase == UpdateDownloadPhase.downloading ||
      downloadPhase == UpdateDownloadPhase.validating;

  AppUpdateState copyWith({
    bool? checking,
    InstalledAppVersion? installed,
    AppVersionConfig? config,
    bool clearConfig = false,
    UpdateAvailability? availability,
    bool? showOptionalPrompt,
    UpdateDownloadPhase? downloadPhase,
    double? downloadProgress,
    bool clearDownloadProgress = false,
    int? receivedBytes,
    int? totalBytes,
    bool clearTotalBytes = false,
    String? downloadedApkPath,
    bool clearDownloadedApkPath = false,
    String? statusMessage,
    bool clearStatusMessage = false,
    String? errorMessage,
    bool clearErrorMessage = false,
    bool? fromCache,
    DateTime? lastCheckedAt,
    bool? awaitingPermissionReturn,
    bool? isSavingDismissal,
  }) {
    return AppUpdateState(
      checking: checking ?? this.checking,
      installed: installed ?? this.installed,
      config: clearConfig ? null : (config ?? this.config),
      availability: availability ?? this.availability,
      showOptionalPrompt: showOptionalPrompt ?? this.showOptionalPrompt,
      downloadPhase: downloadPhase ?? this.downloadPhase,
      downloadProgress: clearDownloadProgress
          ? null
          : (downloadProgress ?? this.downloadProgress),
      receivedBytes: receivedBytes ?? this.receivedBytes,
      totalBytes: clearTotalBytes ? null : (totalBytes ?? this.totalBytes),
      downloadedApkPath: clearDownloadedApkPath
          ? null
          : (downloadedApkPath ?? this.downloadedApkPath),
      statusMessage:
          clearStatusMessage ? null : (statusMessage ?? this.statusMessage),
      errorMessage:
          clearErrorMessage ? null : (errorMessage ?? this.errorMessage),
      fromCache: fromCache ?? this.fromCache,
      lastCheckedAt: lastCheckedAt ?? this.lastCheckedAt,
      awaitingPermissionReturn:
          awaitingPermissionReturn ?? this.awaitingPermissionReturn,
      isSavingDismissal: isSavingDismissal ?? this.isSavingDismissal,
    );
  }
}

final appUpdateServiceProvider = Provider<AppUpdateService>((ref) {
  return const AppUpdateService(versionConfigUrl: AppEnv.versionConfigUrl);
});

final installedAppVersionProvider =
    FutureProvider<InstalledAppVersion>((ref) async {
  return ref.watch(appUpdateServiceProvider).getInstalledVersion();
});

final appUpdateProvider =
    StateNotifierProvider<AppUpdateController, AppUpdateState>((ref) {
  return AppUpdateController(ref.watch(appUpdateServiceProvider));
});

class AppUpdateController extends StateNotifier<AppUpdateState> {
  final AppUpdateService _service;
  bool _hasCheckedStartup = false;
  bool _downloadCancelled = false;
  Future<void>? _pendingDismissal;

  static const Duration _resumeRecheckInterval = Duration(hours: 6);

  AppUpdateController(this._service) : super(const AppUpdateState());

  Future<void> checkOnStartup() async {
    if (_hasCheckedStartup) return;
    _hasCheckedStartup = true;
    await _runCheck(manual: false);
  }

  Future<UpdateCheckOutcome> checkManually() {
    return _runCheck(manual: true);
  }

  Future<UpdateCheckOutcome> _runCheck({required bool manual}) async {
    final pending = _pendingDismissal;
    if (pending != null) {
      await pending;
    }

    state = state.copyWith(
      checking: true,
      clearErrorMessage: true,
    );

    final outcome = await _service.checkForUpdates(manual: manual);
    state = state.copyWith(
      checking: false,
      installed: outcome.installed,
      config: outcome.config,
      clearConfig: outcome.config == null,
      availability: outcome.availability,
      showOptionalPrompt: outcome.showOptionalDialog,
      fromCache: outcome.fromCache,
      errorMessage: outcome.errorMessage,
      clearErrorMessage: outcome.errorMessage == null,
      lastCheckedAt: DateTime.now(),
    );
    return outcome;
  }

  Future<void> dismissOptional() {
    final existing = _pendingDismissal;
    if (existing != null) return existing;

    final code = state.config?.latestVersionCode;
    // Close the optional dialog immediately while persisting durably.
    state = state.copyWith(
      showOptionalPrompt: false,
      isSavingDismissal: code != null,
      downloadPhase: UpdateDownloadPhase.idle,
      clearDownloadProgress: true,
      clearErrorMessage: true,
      clearStatusMessage: true,
    );

    if (code == null) {
      return Future<void>.value();
    }

    final future = _persistDismissal(code);
    _pendingDismissal = future;
    return future;
  }

  Future<void> _persistDismissal(int code) async {
    try {
      await _service.dismissOptionalUpdate(code);
    } finally {
      _pendingDismissal = null;
      if (mounted) {
        state = state.copyWith(isSavingDismissal: false);
      }
    }
  }

  void cancelDownload() {
    _downloadCancelled = true;
  }

  Future<void> startUpdate() async {
    if (state.isBusy) return;
    final config = state.config;
    if (config == null) return;
    final installed = state.installed ?? await _service.getInstalledVersion();

    _downloadCancelled = false;
    state = state.copyWith(
      installed: installed,
      clearErrorMessage: true,
      clearStatusMessage: true,
      awaitingPermissionReturn: false,
    );

    try {
      var apkPath = state.downloadedApkPath;
      final alreadyValid = await _service.hasVerifiedDownloadedApk(
        config: config,
        installed: installed,
        filePath: apkPath,
      );

      if (!alreadyValid) {
        state = state.copyWith(
          downloadPhase: UpdateDownloadPhase.downloading,
          downloadProgress: 0.0,
          receivedBytes: 0,
          clearTotalBytes: true,
          clearDownloadedApkPath: true,
          statusMessage: 'Downloading Shree Ram Home PG v${config.latestVersion}...',
        );

        final file = await _service.downloadAndVerifyApk(
          config: config,
          installed: installed,
          onProgress: (received, total) {
            if (!mounted) return;
            final progress = (total != null && total > 0)
                ? (received / total).clamp(0.0, 1.0)
                : null;
            state = state.copyWith(
              downloadPhase: UpdateDownloadPhase.downloading,
              downloadProgress: progress,
              clearDownloadProgress: progress == null,
              receivedBytes: received,
              totalBytes: total,
              clearTotalBytes: total == null,
            );
          },
          onValidating: () {
            if (!mounted) return;
            state = state.copyWith(
              downloadPhase: UpdateDownloadPhase.validating,
              downloadProgress: 1.0,
              statusMessage: 'Verifying APK package & release certificate...',
            );
          },
          isCancelled: () => _downloadCancelled,
        );
        apkPath = file.path;
      }

      if (!mounted) return;
      state = state.copyWith(downloadedApkPath: apkPath);

      final launch = await _service.launchInstallerOrRequestPermission(apkPath!);
      if (!mounted) return;

      if (!launch.started && launch.reason == 'permission_required') {
        state = state.copyWith(
          downloadPhase: UpdateDownloadPhase.permissionRequired,
          awaitingPermissionReturn: true,
          statusMessage:
              'Please allow "Install unknown apps" for Shree Ram Home PG in Settings to install the update.',
        );
        await _service.openInstallPermissionSettings();
        return;
      }

      if (!launch.started) {
        state = state.copyWith(
          downloadPhase: UpdateDownloadPhase.failed,
          clearStatusMessage: true,
          errorMessage: launch.reason ?? 'Could not open Android installer.',
        );
        return;
      }

      state = state.copyWith(
        downloadPhase: UpdateDownloadPhase.installing,
        statusMessage:
            'Android package installer opened. Please confirm "Update" when prompted.',
      );
    } on AppUpdateException catch (e) {
      if (!mounted) return;
      state = state.copyWith(
        downloadPhase: _downloadCancelled
            ? UpdateDownloadPhase.cancelled
            : UpdateDownloadPhase.failed,
        clearErrorMessage: _downloadCancelled,
        errorMessage: _downloadCancelled ? null : e.message,
        clearStatusMessage: !_downloadCancelled,
        statusMessage: _downloadCancelled ? 'Download cancelled.' : null,
      );
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(
        downloadPhase: UpdateDownloadPhase.failed,
        clearStatusMessage: true,
        errorMessage: 'Update failed: $e',
      );
    }
  }

  Future<void> openInstallPermissionSettings() async {
    state = state.copyWith(awaitingPermissionReturn: true);
    await _service.openInstallPermissionSettings();
  }

  Future<void> onAppResumed() async {
    final pending = _pendingDismissal;
    if (pending != null) {
      await pending;
    }

    final installed = await _service.getInstalledVersion();
    final config = state.config;

    if (config != null) {
      final newAvailability = evaluateUpdateAvailability(installed, config);
      if (newAvailability == UpdateAvailability.upToDate) {
        state = state.copyWith(
          installed: installed,
          availability: UpdateAvailability.upToDate,
          showOptionalPrompt: false,
          downloadPhase: UpdateDownloadPhase.idle,
          awaitingPermissionReturn: false,
          clearStatusMessage: true,
          clearErrorMessage: true,
        );
        return;
      }
      state = state.copyWith(
        installed: installed,
        availability: newAvailability,
      );
    } else {
      state = state.copyWith(installed: installed);
    }

    if (state.downloadPhase == UpdateDownloadPhase.permissionRequired &&
        state.awaitingPermissionReturn &&
        state.downloadedApkPath != null) {
      final granted = await _service.canRequestPackageInstalls();
      if (!mounted) return;
      if (granted) {
        state = state.copyWith(awaitingPermissionReturn: false);
        await startUpdate();
        return;
      } else {
        state = state.copyWith(
          awaitingPermissionReturn: false,
          statusMessage:
              'Install permission is still disabled. Grant permission in Settings and tap Update Now.',
        );
        return;
      }
    }

    if (state.downloadPhase == UpdateDownloadPhase.installing) {
      state = state.copyWith(
        downloadPhase: UpdateDownloadPhase.cancelled,
        statusMessage:
            'Installation was cancelled or not completed. Tap Update Now to install.',
      );
      return;
    }

    final lastCheck = state.lastCheckedAt;
    if (!state.checking &&
        !state.isBusy &&
        (lastCheck == null ||
            DateTime.now().difference(lastCheck) >= _resumeRecheckInterval)) {
      await _runCheck(manual: false);
    }
  }
}
