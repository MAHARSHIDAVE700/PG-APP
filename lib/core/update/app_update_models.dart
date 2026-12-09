import 'package:flutter/foundation.dart';

enum UpdateAvailability {
  upToDate,
  optional,
  mandatory,
}

enum UpdateDownloadPhase {
  idle,
  downloading,
  validating,
  permissionRequired,
  installing,
  cancelled,
  failed,
}

@immutable
class InstalledAppVersion {
  final String versionName;
  final int versionCode;
  final String packageName;

  const InstalledAppVersion({
    required this.versionName,
    required this.versionCode,
    required this.packageName,
  });

  @override
  String toString() => '$versionName ($versionCode)';
}

@immutable
class AppVersionConfig {
  final String latestVersion;
  final int latestVersionCode;
  final String minimumRequiredVersion;
  final int minimumRequiredVersionCode;
  final String apkDownloadUrl;
  final String updateTitle;
  final String updateMessage;
  final bool forceUpdate;

  const AppVersionConfig({
    required this.latestVersion,
    required this.latestVersionCode,
    required this.minimumRequiredVersion,
    required this.minimumRequiredVersionCode,
    required this.apkDownloadUrl,
    required this.updateTitle,
    required this.updateMessage,
    required this.forceUpdate,
  });

  static final RegExp _semverPattern = RegExp(
    r'^\d+\.\d+\.\d+([+-][0-9A-Za-z.-]+)?$',
  );

  static const Set<String> _trustedHosts = {
    'github.com',
    'raw.githubusercontent.com',
    'objects.githubusercontent.com',
    'release-assets.githubusercontent.com',
  };

  static bool isValidSemver(String value) {
    return _semverPattern.hasMatch(value.trim());
  }

  static bool isTrustedHost(String host) {
    final lower = host.toLowerCase();
    if (_trustedHosts.contains(lower)) return true;
    return lower.endsWith('.githubusercontent.com');
  }

  static bool isTrustedHttpsConfigUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null) return false;
    if (uri.scheme.toLowerCase() != 'https') return false;
    if (uri.host.isEmpty || !isTrustedHost(uri.host)) return false;
    return true;
  }

  static bool isTrustedApkUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null) return false;
    if (uri.scheme.toLowerCase() != 'https') return false;
    if (uri.host.isEmpty || !isTrustedHost(uri.host)) return false;
    if (!uri.path.toLowerCase().endsWith('.apk')) return false;
    return true;
  }

  static bool isTrustedRedirectUri(Uri uri) {
    if (uri.scheme.toLowerCase() != 'https') return false;
    if (uri.host.isEmpty || !isTrustedHost(uri.host)) return false;
    return true;
  }

  static AppVersionConfig parseValidated(Map<String, dynamic> map) {
    String readRequiredString(String key) {
      final raw = map[key];
      if (raw is! String || raw.trim().isEmpty) {
        throw FormatException('Missing or invalid "$key" in version.json.');
      }
      return raw.trim();
    }

    int readPositiveInt(String key) {
      final raw = map[key];
      if (raw is! int || raw < 1) {
        throw FormatException(
          'Missing or invalid positive integer "$key" in version.json.',
        );
      }
      return raw;
    }

    final latestVersion = readRequiredString('latest_version');
    if (!isValidSemver(latestVersion)) {
      throw FormatException('Invalid semantic latest_version: "$latestVersion".');
    }

    final latestVersionCode = readPositiveInt('latest_version_code');

    final minVersion = readRequiredString('minimum_required_version');
    if (!isValidSemver(minVersion)) {
      throw FormatException(
        'Invalid semantic minimum_required_version: "$minVersion".',
      );
    }

    final minVersionCode = readPositiveInt('minimum_required_version_code');
    if (minVersionCode > latestVersionCode) {
      throw const FormatException(
        'minimum_required_version_code cannot exceed latest_version_code.',
      );
    }

    final apkDownloadUrl = readRequiredString('apk_download_url');
    if (!isTrustedApkUrl(apkDownloadUrl)) {
      throw const FormatException(
        'apk_download_url must be a trusted HTTPS GitHub .apk URL.',
      );
    }

    final updateTitle = readRequiredString('update_title');
    final updateMessage = readRequiredString('update_message');

    final forceRaw = map['force_update'];
    if (forceRaw is! bool) {
      throw const FormatException('Missing or invalid boolean "force_update".');
    }

    return AppVersionConfig(
      latestVersion: latestVersion,
      latestVersionCode: latestVersionCode,
      minimumRequiredVersion: minVersion,
      minimumRequiredVersionCode: minVersionCode,
      apkDownloadUrl: apkDownloadUrl,
      updateTitle: updateTitle,
      updateMessage: updateMessage,
      forceUpdate: forceRaw,
    );
  }

  static AppVersionConfig? tryParse(dynamic raw) {
    if (raw is! Map) return null;
    try {
      return parseValidated(Map<String, dynamic>.from(raw));
    } on FormatException {
      return null;
    }
  }

  Map<String, dynamic> toJson() => {
        'latest_version': latestVersion,
        'latest_version_code': latestVersionCode,
        'minimum_required_version': minimumRequiredVersion,
        'minimum_required_version_code': minimumRequiredVersionCode,
        'apk_download_url': apkDownloadUrl,
        'update_title': updateTitle,
        'update_message': updateMessage,
        'force_update': forceUpdate,
      };
}

/// Evaluates update status using Android versionCode against minimum required
/// and latest version codes. Never grants bypass by comparing names alone.
UpdateAvailability evaluateUpdateAvailability(
  InstalledAppVersion installed,
  AppVersionConfig config,
) {
  if (installed.versionCode < config.minimumRequiredVersionCode) {
    return UpdateAvailability.mandatory;
  }
  if (installed.versionCode < config.latestVersionCode) {
    return UpdateAvailability.optional;
  }
  return UpdateAvailability.upToDate;
}

@immutable
class UpdateCheckOutcome {
  final InstalledAppVersion installed;
  final AppVersionConfig? config;
  final UpdateAvailability availability;
  final bool showOptionalDialog;
  final bool fromCache;
  final String? errorMessage;

  const UpdateCheckOutcome({
    required this.installed,
    required this.config,
    required this.availability,
    required this.showOptionalDialog,
    this.fromCache = false,
    this.errorMessage,
  });
}

@immutable
class ApkVerificationResult {
  final bool valid;
  final String? packageName;
  final int? versionCode;
  final String? versionName;
  final bool signatureMatches;
  final String? reason;

  const ApkVerificationResult({
    required this.valid,
    this.packageName,
    this.versionCode,
    this.versionName,
    this.signatureMatches = false,
    this.reason,
  });

  factory ApkVerificationResult.fromMap(Map<Object?, Object?> map) {
    final vcRaw = map['versionCode'];
    return ApkVerificationResult(
      valid: map['valid'] == true,
      packageName: map['packageName'] as String?,
      versionCode: vcRaw is num ? vcRaw.toInt() : null,
      versionName: map['versionName'] as String?,
      signatureMatches: map['signatureMatches'] == true,
      reason: map['reason'] as String?,
    );
  }
}

@immutable
class ApkInstallLaunchResult {
  final bool started;
  final String? reason;

  const ApkInstallLaunchResult({
    required this.started,
    this.reason,
  });

  factory ApkInstallLaunchResult.fromMap(Map<Object?, Object?> map) {
    return ApkInstallLaunchResult(
      started: map['started'] == true,
      reason: map['reason'] as String?,
    );
  }
}

class AppUpdateException implements Exception {
  final String message;

  const AppUpdateException(this.message);

  @override
  String toString() => message;
}
