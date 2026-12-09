package com.centralpg.app

import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.content.pm.Signature
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.StatFs
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val channelName = "com.centralpg.app/app_updater"
    private val bgExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getAvailableStorageBytes" -> {
                        val path = call.argument<String>("path") ?: cacheDir.absolutePath
                        try {
                            val stat = StatFs(path)
                            result.success(stat.availableBytes)
                        } catch (e: Exception) {
                            result.error("STORAGE_ERROR", e.message, null)
                        }
                    }

                    "canRequestPackageInstalls" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            result.success(packageManager.canRequestPackageInstalls())
                        } else {
                            result.success(true)
                        }
                    }

                    "openInstallPermissionSettings" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                val intent = Intent(
                                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:$packageName")
                                ).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(intent)
                                result.success(true)
                            } else {
                                result.success(true)
                            }
                        } catch (e: Exception) {
                            result.error("PERMISSION_SETTINGS_ERROR", e.message, null)
                        }
                    }

                    "verifyApk" -> {
                        val filePath = call.argument<String>("filePath")
                        if (filePath.isNullOrBlank()) {
                            result.success(
                                mapOf(
                                    "valid" to false,
                                    "reason" to "APK file path is missing."
                                )
                            )
                            return@setMethodCallHandler
                        }
                        bgExecutor.execute {
                            val verification = verifyApkFile(filePath)
                            mainHandler.post { result.success(verification) }
                        }
                    }

                    "installApk" -> {
                        val filePath = call.argument<String>("filePath")
                        if (filePath.isNullOrBlank()) {
                            result.success(
                                mapOf(
                                    "started" to false,
                                    "reason" to "APK file path is missing."
                                )
                            )
                            return@setMethodCallHandler
                        }
                        try {
                            val file = File(filePath)
                            if (!file.exists() || file.length() <= 0L) {
                                result.success(
                                    mapOf(
                                        "started" to false,
                                        "reason" to "Downloaded APK file is missing or empty."
                                    )
                                )
                                return@setMethodCallHandler
                            }
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                                !packageManager.canRequestPackageInstalls()
                            ) {
                                result.success(
                                    mapOf(
                                        "started" to false,
                                        "reason" to "permission_required"
                                    )
                                )
                                return@setMethodCallHandler
                            }
                            val authority = "$packageName.update.fileprovider"
                            val apkUri = FileProvider.getUriForFile(this, authority, file)
                            val intent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(
                                    apkUri,
                                    "application/vnd.android.package-archive"
                                )
                                addFlags(
                                    Intent.FLAG_ACTIVITY_NEW_TASK or
                                        Intent.FLAG_GRANT_READ_URI_PERMISSION
                                )
                            }
                            startActivity(intent)
                            result.success(mapOf("started" to true))
                        } catch (e: Exception) {
                            result.error("INSTALL_INTENT_ERROR", e.message, null)
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private fun verifyApkFile(filePath: String): Map<String, Any?> {
        return try {
            val file = File(filePath)
            if (!file.exists() || file.length() <= 0L) {
                return mapOf(
                    "valid" to false,
                    "reason" to "Downloaded APK file is missing or empty."
                )
            }

            val installedInfo = getInstalledPackageInfoWithSigners()
            val archiveInfo = getArchivePackageInfoWithSigners(filePath)
                ?: return mapOf(
                    "valid" to false,
                    "reason" to "Downloaded file is corrupted or not a valid Android APK."
                )

            val apkPkg = archiveInfo.packageName ?: ""
            val apkVersionCode = getVersionCodeCompat(archiveInfo)
            val apkVersionName = archiveInfo.versionName ?: ""

            if (apkPkg != packageName) {
                return mapOf(
                    "valid" to false,
                    "packageName" to apkPkg,
                    "versionCode" to apkVersionCode,
                    "versionName" to apkVersionName,
                    "signatureMatches" to false,
                    "reason" to "Package ID mismatch: expected $packageName but got $apkPkg."
                )
            }

            val installedCerts = extractCertSha256Set(installedInfo)
            val apkCerts = extractCertSha256Set(archiveInfo)
            if (apkCerts.isEmpty()) {
                return mapOf(
                    "valid" to false,
                    "packageName" to apkPkg,
                    "versionCode" to apkVersionCode,
                    "versionName" to apkVersionName,
                    "signatureMatches" to false,
                    "reason" to "Downloaded APK does not contain a valid signing certificate."
                )
            }

            val signatureMatches = installedCerts.isNotEmpty() && installedCerts == apkCerts
            if (!signatureMatches) {
                return mapOf(
                    "valid" to false,
                    "packageName" to apkPkg,
                    "versionCode" to apkVersionCode,
                    "versionName" to apkVersionName,
                    "signatureMatches" to false,
                    "reason" to "Signing certificate mismatch. The APK was not signed with the Shree Ram Home PG release key."
                )
            }

            mapOf(
                "valid" to true,
                "packageName" to apkPkg,
                "versionCode" to apkVersionCode,
                "versionName" to apkVersionName,
                "signatureMatches" to true,
                "reason" to null
            )
        } catch (e: Exception) {
            mapOf(
                "valid" to false,
                "reason" to (e.message ?: "Failed to verify APK integrity.")
            )
        }
    }

    @Suppress("DEPRECATION")
    private fun getInstalledPackageInfoWithSigners(): PackageInfo {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            packageManager.getPackageInfo(
                packageName,
                PackageManager.PackageInfoFlags.of(
                    PackageManager.GET_SIGNING_CERTIFICATES.toLong()
                )
            )
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNING_CERTIFICATES)
        } else {
            packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNATURES)
        }
    }

    @Suppress("DEPRECATION")
    private fun getArchivePackageInfoWithSigners(filePath: String): PackageInfo? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            packageManager.getPackageArchiveInfo(
                filePath,
                PackageManager.PackageInfoFlags.of(
                    PackageManager.GET_SIGNING_CERTIFICATES.toLong()
                )
            )
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            packageManager.getPackageArchiveInfo(
                filePath,
                PackageManager.GET_SIGNING_CERTIFICATES
            )
        } else {
            packageManager.getPackageArchiveInfo(filePath, PackageManager.GET_SIGNATURES)
        }
    }

    @Suppress("DEPRECATION")
    private fun getVersionCodeCompat(info: PackageInfo): Long {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.longVersionCode
        } else {
            info.versionCode.toLong()
        }
    }

    @Suppress("DEPRECATION")
    private fun extractCertSha256Set(info: PackageInfo): Set<String> {
        val sigs: Array<Signature>? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val signingInfo = info.signingInfo
            if (signingInfo == null) {
                null
            } else if (signingInfo.hasMultipleSigners()) {
                signingInfo.apkContentsSigners
            } else {
                signingInfo.signingCertificateHistory
            }
        } else {
            info.signatures
        }
        if (sigs == null || sigs.isEmpty()) return emptySet()
        val digest = MessageDigest.getInstance("SHA-256")
        return sigs.map { sig ->
            digest.reset()
            digest.digest(sig.toByteArray()).joinToString(":") { b -> "%02X".format(b) }
        }.toSet()
    }

    override fun onDestroy() {
        bgExecutor.shutdownNow()
        super.onDestroy()
    }
}
