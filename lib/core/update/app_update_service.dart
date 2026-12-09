import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app_update_models.dart';

abstract class PackageInfoReader {
  Future<InstalledAppVersion> getInstalledVersion();
}

class PlatformPackageInfoReader implements PackageInfoReader {
  const PlatformPackageInfoReader();

  @override
  Future<InstalledAppVersion> getInstalledVersion() async {
    final info = await PackageInfo.fromPlatform();
    final buildCode = int.tryParse(info.buildNumber.trim()) ?? 1;
    return InstalledAppVersion(
      versionName: info.version.trim().isEmpty ? '1.0.0' : info.version.trim(),
      versionCode: buildCode,
      packageName: info.packageName.trim().isEmpty
          ? 'com.centralpg.app'
          : info.packageName.trim(),
    );
  }
}

abstract class RemoteVersionFetcher {
  Future<AppVersionConfig> fetchConfig(String url);
}

class HttpRemoteVersionFetcher implements RemoteVersionFetcher {
  final Duration timeout;

  const HttpRemoteVersionFetcher({
    this.timeout = const Duration(seconds: 12),
  });

  @override
  Future<AppVersionConfig> fetchConfig(String url) async {
    if (!AppVersionConfig.isTrustedHttpsConfigUrl(url)) {
      throw const AppUpdateException(
        'Update configuration URL must use trusted HTTPS.',
      );
    }

    final baseUri = Uri.parse(url);
    final bustedUri = baseUri.replace(
      queryParameters: {
        ...baseUri.queryParameters,
        't': DateTime.now().millisecondsSinceEpoch.toString(),
      },
    );

    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final response = await _getWithTrustedRedirects(client, bustedUri);
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        throw AppUpdateException(
          'Update server returned HTTP ${response.statusCode}.',
        );
      }

      final body = await response.transform(utf8.decoder).join().timeout(timeout);
      final decoded = jsonDecode(body);
      if (decoded is! Map) {
        throw const FormatException('version.json root must be a JSON object.');
      }
      return AppVersionConfig.parseValidated(
        Map<String, dynamic>.from(decoded),
      );
    } on FormatException catch (e) {
      throw AppUpdateException('Invalid update configuration: ${e.message}');
    } on SocketException {
      throw const AppUpdateException(
        'Unable to reach update server. Check your internet connection.',
      );
    } on AppUpdateException {
      rethrow;
    } catch (e) {
      throw AppUpdateException('Failed to check for updates: $e');
    } finally {
      client.close(force: true);
    }
  }
}

abstract class ApkDownloadTransport {
  Future<File> downloadApk({
    required String url,
    required File destinationFile,
    required void Function(int receivedBytes, int? totalBytes) onProgress,
    Future<int?> Function()? availableStorageBytesProvider,
    bool Function()? isCancelled,
  });
}

class HttpApkDownloadTransport implements ApkDownloadTransport {
  final Duration timeout;

  static const int _minApkSizeBytes = 1024 * 1024; // 1 MB sanity threshold
  static const int _safetyMarginBytes = 20 * 1024 * 1024; // 20 MB headroom
  static const int _fallbackRequiredBytes = 85 * 1024 * 1024; // 85 MB

  const HttpApkDownloadTransport({
    this.timeout = const Duration(seconds: 30),
  });

  @override
  Future<File> downloadApk({
    required String url,
    required File destinationFile,
    required void Function(int receivedBytes, int? totalBytes) onProgress,
    Future<int?> Function()? availableStorageBytesProvider,
    bool Function()? isCancelled,
  }) async {
    if (!AppVersionConfig.isTrustedApkUrl(url)) {
      throw const AppUpdateException(
        'Refusing APK download from untrusted or non-HTTPS URL.',
      );
    }

    await destinationFile.parent.create(recursive: true);
    final partFile = File('${destinationFile.path}.part');
    if (await partFile.exists()) {
      await partFile.delete();
    }

    final client = HttpClient()..connectionTimeout = timeout;
    IOSink? sink;

    try {
      final response = await _getWithTrustedRedirects(client, Uri.parse(url));
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        throw AppUpdateException(
          'APK download failed (HTTP ${response.statusCode}).',
        );
      }

      final contentLength =
          response.contentLength > 0 ? response.contentLength : null;

      if (availableStorageBytesProvider != null) {
        final freeBytes = await availableStorageBytesProvider();
        final neededBytes = contentLength != null
            ? contentLength + _safetyMarginBytes
            : _fallbackRequiredBytes;
        if (freeBytes != null && freeBytes < neededBytes) {
          final neededMb = (neededBytes / (1024 * 1024)).ceil();
          throw AppUpdateException(
            'Insufficient storage space. At least ${neededMb}MB free space is required.',
          );
        }
      }

      sink = partFile.openWrite();
      var received = 0;

      await for (final chunk in response.timeout(timeout)) {
        if (isCancelled != null && isCancelled()) {
          throw const AppUpdateException('Download cancelled.');
        }
        sink.add(chunk);
        received += chunk.length;
        onProgress(received, contentLength);
      }

      await sink.flush();
      await sink.close();
      sink = null;

      if (contentLength != null && received != contentLength) {
        throw AppUpdateException(
          'Incomplete APK download ($received of $contentLength bytes).',
        );
      }
      if (received < _minApkSizeBytes) {
        throw const AppUpdateException(
          'Downloaded APK file is unexpectedly small or corrupted.',
        );
      }

      if (await destinationFile.exists()) {
        await destinationFile.delete();
      }
      return await partFile.rename(destinationFile.path);
    } on FileSystemException catch (e) {
      throw AppUpdateException('Storage write failed: ${e.message}');
    } on SocketException {
      throw const AppUpdateException(
        'Network interrupted while downloading update APK.',
      );
    } on AppUpdateException {
      rethrow;
    } catch (e) {
      throw AppUpdateException('Download failed: $e');
    } finally {
      await sink?.close();
      if (await partFile.exists()) {
        try {
          await partFile.delete();
        } catch (_) {}
      }
      client.close(force: true);
    }
  }
}

Future<HttpClientResponse> _getWithTrustedRedirects(
  HttpClient client,
  Uri initialUri,
) async {
  var currentUri = initialUri;
  for (var hop = 0; hop <= 5; hop++) {
    final request = await client.getUrl(currentUri);
    request.followRedirects = false;
    request.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
    request.headers.set(HttpHeaders.userAgentHeader, 'ShreeRamHomePG-Updater/1.0');
    final response = await request.close();

    if (response.isRedirect ||
        response.statusCode == HttpStatus.movedPermanently ||
        response.statusCode == HttpStatus.found ||
        response.statusCode == HttpStatus.seeOther ||
        response.statusCode == HttpStatus.temporaryRedirect ||
        response.statusCode == HttpStatus.permanentRedirect) {
      final location = response.headers.value(HttpHeaders.locationHeader);
      await response.drain<void>();
      if (location == null || location.isEmpty) {
        throw const AppUpdateException('Redirect missing Location header.');
      }
      final nextUri = currentUri.resolve(location);
      if (!AppVersionConfig.isTrustedRedirectUri(nextUri)) {
        throw const AppUpdateException(
          'Blocked redirect to untrusted or non-HTTPS URL.',
        );
      }
      currentUri = nextUri;
      continue;
    }
    return response;
  }
  throw const AppUpdateException('Too many HTTP redirects while fetching update.');
}

abstract class ApkInstallerPlatform {
  Future<int?> getAvailableStorageBytes(String path);
  Future<ApkVerificationResult> verifyApk(String filePath);
  Future<bool> canRequestPackageInstalls();
  Future<bool> openInstallPermissionSettings();
  Future<ApkInstallLaunchResult> installApk(String filePath);
}

class MethodChannelApkInstaller implements ApkInstallerPlatform {
  static const MethodChannel _channel =
      MethodChannel('com.centralpg.app/app_updater');

  const MethodChannelApkInstaller();

  bool get _isAndroid => !kIsWeb && Platform.isAndroid;

  @override
  Future<int?> getAvailableStorageBytes(String path) async {
    if (!_isAndroid) return null;
    final bytes = await _channel.invokeMethod<num>(
      'getAvailableStorageBytes',
      {'path': path},
    );
    return bytes?.toInt();
  }

  @override
  Future<ApkVerificationResult> verifyApk(String filePath) async {
    if (!_isAndroid) {
      return const ApkVerificationResult(
        valid: false,
        reason: 'In-app APK installation is supported only on Android.',
      );
    }
    final res = await _channel.invokeMethod<Map<Object?, Object?>>(
      'verifyApk',
      {'filePath': filePath},
    );
    if (res == null) {
      return const ApkVerificationResult(
        valid: false,
        reason: 'Unable to verify downloaded APK.',
      );
    }
    return ApkVerificationResult.fromMap(res);
  }

  @override
  Future<bool> canRequestPackageInstalls() async {
    if (!_isAndroid) return false;
    return await _channel.invokeMethod<bool>('canRequestPackageInstalls') ??
        false;
  }

  @override
  Future<bool> openInstallPermissionSettings() async {
    if (!_isAndroid) return false;
    return await _channel.invokeMethod<bool>(
          'openInstallPermissionSettings',
        ) ??
        false;
  }

  @override
  Future<ApkInstallLaunchResult> installApk(String filePath) async {
    if (!_isAndroid) {
      return const ApkInstallLaunchResult(
        started: false,
        reason: 'In-app APK installation is supported only on Android.',
      );
    }
    final res = await _channel.invokeMethod<Map<Object?, Object?>>(
      'installApk',
      {'filePath': filePath},
    );
    if (res == null) {
      return const ApkInstallLaunchResult(
        started: false,
        reason: 'Failed to launch Android package installer.',
      );
    }
    return ApkInstallLaunchResult.fromMap(res);
  }
}

abstract class UpdatePreferencesStore {
  Future<AppVersionConfig?> readCachedConfig();
  Future<void> saveCachedConfig(AppVersionConfig config);
  Future<bool> shouldSuppressOptionalPrompt(
    int latestVersionCode, {
    DateTime? now,
  });
  Future<void> markOptionalPromptDismissed(
    int latestVersionCode, {
    DateTime? now,
  });
  Future<void> clearOptionalDismissal();
}

class SharedPreferencesUpdateStore implements UpdatePreferencesStore {
  static const String _cachedConfigKey = 'app_update_cached_config_v1';
  static const String _dismissalRecordKey = 'app_update_optional_dismissal_v1';
  static const String _legacyDismissedCodeKey =
      'app_update_dismissed_version_code';
  static const String _legacyDismissedAtKey = 'app_update_dismissed_at_ms';
  static const String _durableFileName = 'app_update_dismissal_v1.json';
  static const Duration optionalCooldown = Duration(hours: 24);

  final Future<Directory> Function() supportDirProvider;

  const SharedPreferencesUpdateStore({
    this.supportDirProvider = getApplicationSupportDirectory,
  });

  @override
  Future<AppVersionConfig?> readCachedConfig() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      await prefs.reload();
    } catch (_) {}
    final raw = prefs.getString(_cachedConfigKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      return AppVersionConfig.tryParse(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> saveCachedConfig(AppVersionConfig config) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_cachedConfigKey, jsonEncode(config.toJson()));
  }

  ({int versionCode, int dismissedAtMs})? _parseDismissalRecord(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final vc = decoded['version_code'];
      final ts = decoded['dismissed_at_ms'];
      if (vc is! int || vc < 1 || ts is! int || ts < 0) return null;
      return (versionCode: vc, dismissedAtMs: ts);
    } catch (_) {
      return null;
    }
  }

  String _encodeDismissalRecord(int versionCode, int dismissedAtMs) {
    return jsonEncode({
      'version_code': versionCode,
      'dismissed_at_ms': dismissedAtMs,
    });
  }

  Future<void> _writeDurableFile(String payload) async {
    try {
      final dir = await supportDirProvider();
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      final target = File('${dir.path}${Platform.pathSeparator}$_durableFileName');
      final tmp = File('${target.path}.tmp');
      tmp.writeAsStringSync(payload, flush: true);
      tmp.renameSync(target.path);
    } catch (_) {
      // Isolated unit tests without path_provider fallback cleanly to SharedPreferences.
    }
  }

  Future<String?> _readDurableFile() async {
    try {
      final dir = await supportDirProvider();
      final target = File('${dir.path}${Platform.pathSeparator}$_durableFileName');
      if (!target.existsSync()) return null;
      return target.readAsStringSync();
    } catch (_) {
      return null;
    }
  }

  Future<void> _deleteDurableFile() async {
    try {
      final dir = await supportDirProvider();
      final target = File('${dir.path}${Platform.pathSeparator}$_durableFileName');
      if (target.existsSync()) {
        target.deleteSync();
      }
    } catch (_) {}
  }

  @override
  Future<bool> shouldSuppressOptionalPrompt(
    int latestVersionCode, {
    DateTime? now,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    try {
      await prefs.reload();
    } catch (_) {}

    var record = _parseDismissalRecord(prefs.getString(_dismissalRecordKey));

    if (record == null) {
      final fileRaw = await _readDurableFile();
      final fileRecord = _parseDismissalRecord(fileRaw);
      if (fileRecord != null && fileRaw != null) {
        record = fileRecord;
        await prefs.setString(_dismissalRecordKey, fileRaw);
      }
    }

    if (record == null) {
      final legacyCode = prefs.getInt(_legacyDismissedCodeKey);
      final legacyAt = prefs.getInt(_legacyDismissedAtKey);
      if (legacyCode != null &&
          legacyCode >= 1 &&
          legacyAt != null &&
          legacyAt >= 0) {
        record = (versionCode: legacyCode, dismissedAtMs: legacyAt);
        final migrated = _encodeDismissalRecord(legacyCode, legacyAt);
        await prefs.setString(_dismissalRecordKey, migrated);
        await _writeDurableFile(migrated);
      }
      await prefs.remove(_legacyDismissedCodeKey);
      await prefs.remove(_legacyDismissedAtKey);
    }

    if (record == null) return false;
    if (record.versionCode < latestVersionCode) return false;

    final elapsed =
        (now ?? DateTime.now()).millisecondsSinceEpoch - record.dismissedAtMs;
    return elapsed >= 0 && elapsed < optionalCooldown.inMilliseconds;
  }

  @override
  Future<void> markOptionalPromptDismissed(
    int latestVersionCode, {
    DateTime? now,
  }) async {
    final timestampMs = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final payload = _encodeDismissalRecord(latestVersionCode, timestampMs);

    await _writeDurableFile(payload);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_dismissalRecordKey, payload);
    await prefs.remove(_legacyDismissedCodeKey);
    await prefs.remove(_legacyDismissedAtKey);
  }

  @override
  Future<void> clearOptionalDismissal() async {
    await _deleteDurableFile();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_dismissalRecordKey);
    await prefs.remove(_legacyDismissedCodeKey);
    await prefs.remove(_legacyDismissedAtKey);
  }
}

class AppUpdateService {
  final String versionConfigUrl;
  final PackageInfoReader packageInfoReader;
  final RemoteVersionFetcher versionFetcher;
  final ApkDownloadTransport downloadTransport;
  final ApkInstallerPlatform installerPlatform;
  final UpdatePreferencesStore preferencesStore;
  final Future<Directory> Function() tempDirProvider;

  const AppUpdateService({
    required this.versionConfigUrl,
    this.packageInfoReader = const PlatformPackageInfoReader(),
    this.versionFetcher = const HttpRemoteVersionFetcher(),
    this.downloadTransport = const HttpApkDownloadTransport(),
    this.installerPlatform = const MethodChannelApkInstaller(),
    this.preferencesStore = const SharedPreferencesUpdateStore(),
    this.tempDirProvider = getTemporaryDirectory,
  });

  Future<InstalledAppVersion> getInstalledVersion() {
    return packageInfoReader.getInstalledVersion();
  }

  Future<UpdateCheckOutcome> checkForUpdates({bool manual = false}) async {
    final installed = await packageInfoReader.getInstalledVersion();

    try {
      final config = await versionFetcher.fetchConfig(versionConfigUrl);
      await preferencesStore.saveCachedConfig(config);

      final availability = evaluateUpdateAvailability(installed, config);
      var showOptional = availability == UpdateAvailability.optional;
      if (showOptional && !manual) {
        final suppressed = await preferencesStore.shouldSuppressOptionalPrompt(
          config.latestVersionCode,
        );
        showOptional = !suppressed;
      }

      return UpdateCheckOutcome(
        installed: installed,
        config: config,
        availability: availability,
        showOptionalDialog: showOptional,
        fromCache: false,
      );
    } on AppUpdateException catch (e) {
      final cached = await preferencesStore.readCachedConfig();
      if (cached != null) {
        final cachedAvailability = evaluateUpdateAvailability(installed, cached);
        if (cachedAvailability == UpdateAvailability.mandatory) {
          return UpdateCheckOutcome(
            installed: installed,
            config: cached,
            availability: UpdateAvailability.mandatory,
            showOptionalDialog: false,
            fromCache: true,
            errorMessage: e.message,
          );
        }
      }
      return UpdateCheckOutcome(
        installed: installed,
        config: cached,
        availability: UpdateAvailability.upToDate,
        showOptionalDialog: false,
        fromCache: cached != null,
        errorMessage: e.message,
      );
    }
  }

  Future<void> dismissOptionalUpdate(int latestVersionCode) {
    return preferencesStore.markOptionalPromptDismissed(latestVersionCode);
  }

  Future<File> downloadAndVerifyApk({
    required AppVersionConfig config,
    required InstalledAppVersion installed,
    required void Function(int receivedBytes, int? totalBytes) onProgress,
    void Function()? onValidating,
    bool Function()? isCancelled,
  }) async {
    final cacheRoot = await tempDirProvider();
    final updatesDir =
        Directory('${cacheRoot.path}${Platform.pathSeparator}app_updates');
    if (updatesDir.existsSync()) {
      for (final entity in updatesDir.listSync()) {
        if (entity is File && entity.path.endsWith('.apk')) {
          final expectedName = 'update_v${config.latestVersionCode}.apk';
          if (!entity.path.endsWith(expectedName)) {
            try {
              entity.deleteSync();
            } catch (_) {}
          }
        }
      }
    }

    final targetFile = File(
      '${updatesDir.path}${Platform.pathSeparator}update_v${config.latestVersionCode}.apk',
    );

    final downloaded = await downloadTransport.downloadApk(
      url: config.apkDownloadUrl,
      destinationFile: targetFile,
      onProgress: onProgress,
      availableStorageBytesProvider: () =>
          installerPlatform.getAvailableStorageBytes(cacheRoot.path),
      isCancelled: isCancelled,
    );

    onValidating?.call();
    final verification = await installerPlatform.verifyApk(downloaded.path);
    if (!verification.valid) {
      await _safeDelete(downloaded);
      throw AppUpdateException(
        verification.reason ?? 'Downloaded APK failed package verification.',
      );
    }
    if (verification.packageName != null &&
        verification.packageName != installed.packageName) {
      await _safeDelete(downloaded);
      throw AppUpdateException(
        'APK package mismatch (${verification.packageName} != ${installed.packageName}).',
      );
    }
    if (!verification.signatureMatches) {
      await _safeDelete(downloaded);
      throw const AppUpdateException(
        'APK signing certificate does not match the installed application.',
      );
    }
    if (verification.versionCode != null &&
        verification.versionCode! <= installed.versionCode) {
      await _safeDelete(downloaded);
      throw AppUpdateException(
        'Downloaded APK version code (${verification.versionCode}) is not newer than installed (${installed.versionCode}).',
      );
    }

    return downloaded;
  }

  Future<bool> hasVerifiedDownloadedApk({
    required AppVersionConfig config,
    required InstalledAppVersion installed,
    required String? filePath,
  }) async {
    if (filePath == null || filePath.isEmpty) return false;
    final file = File(filePath);
    if (!file.existsSync()) return false;
    if (!filePath.endsWith('update_v${config.latestVersionCode}.apk')) {
      return false;
    }
    final verification = await installerPlatform.verifyApk(filePath);
    if (!verification.valid || !verification.signatureMatches) {
      await _safeDelete(file);
      return false;
    }
    if (verification.versionCode != null &&
        verification.versionCode! <= installed.versionCode) {
      return false;
    }
    return true;
  }

  Future<ApkInstallLaunchResult> launchInstallerOrRequestPermission(
    String apkPath,
  ) async {
    final canInstall = await installerPlatform.canRequestPackageInstalls();
    if (!canInstall) {
      return const ApkInstallLaunchResult(
        started: false,
        reason: 'permission_required',
      );
    }
    return installerPlatform.installApk(apkPath);
  }

  Future<bool> openInstallPermissionSettings() {
    return installerPlatform.openInstallPermissionSettings();
  }

  Future<bool> canRequestPackageInstalls() {
    return installerPlatform.canRequestPackageInstalls();
  }

  Future<void> _safeDelete(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }
}
