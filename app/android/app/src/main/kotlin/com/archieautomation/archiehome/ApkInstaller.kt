package com.archieautomation.archiehome

import android.app.Activity
import android.app.PendingIntent
import android.app.admin.DevicePolicyManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Session-based APK install. ACTION_VIEW + FileProvider often ends in a generic
 * "App not installed" on wall tablets (URI grant / same versionCode).
 */
class ApkInstaller(private val activity: Activity) {
    private var pendingResult: MethodChannel.Result? = null
    private var receiver: BroadcastReceiver? = null

    fun install(path: String, result: MethodChannel.Result) {
        // Vorige prompt overgeslagen: sessie vrijgeven, anders blijft elke
        // volgende tik op Installeren op "busy" hangen.
        if (pendingResult != null) {
            completeError("install_aborted", "vervangen")
        }
        abandonOpenSessions()

        val file = File(path)
        if (!file.exists() || file.length() < 1024L) {
            result.error("apk_missing", "APK ontbreekt of is te klein", null)
            return
        }
        if (!fileLooksLikeZip(file)) {
            result.error("apk_invalid", "Gedownload bestand is geen APK", null)
            return
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            if (!activity.packageManager.canRequestPackageInstalls()) {
                (activity as? MainActivity)?.releasePinForInstall()
                activity.startActivity(
                    Intent(
                        Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        Uri.parse("package:${activity.packageName}"),
                    ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                )
                result.error("install_permission_denied", "Installeren uit onbekende bronnen uit", null)
                return
            }
        }

        val incomingCode = archiveVersionCode(file)
        val installedCode = installedVersionCode()
        // 0 of onleesbaar is geen "ouder". Een eerder bestand op hetzelfde pad
        // liet Android de oude versionCode teruggeven en blokkeerde 428 op een 425.
        if (incomingCode != null && incomingCode > 0L && installedCode != null && incomingCode <= installedCode) {
            result.error(
                "apk_not_newer",
                "APK $incomingCode is niet nieuwer dan $installedCode",
                null,
            )
            return
        }
        if (!signingCompatible(file)) {
            result.error(
                "install_conflict",
                "Andere handtekening dan de geïnstalleerde app",
                null,
            )
            return
        }

        pendingResult = result
        try {
            commitSession(file)
        } catch (e: Exception) {
            completeError("install_failed", e.message ?: "session")
        }
    }

    fun hasPending(): Boolean = pendingResult != null

    fun dispose() {
        if (pendingResult != null) {
            completeError("install_aborted", "activity gone")
        }
        abandonOpenSessions()
        unregisterReceiver()
        pendingResult = null
    }

    private fun commitSession(file: File) {
        val installer = activity.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(
            PackageInstaller.SessionParams.MODE_FULL_INSTALL,
        )
        params.setSize(file.length())
        if (Build.VERSION.SDK_INT >= 31) {
            // Device-owner (stille kiosk) installeert zonder popup.
            params.setRequireUserAction(
                if (isDeviceOwner()) {
                    PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED
                } else {
                    PackageInstaller.SessionParams.USER_ACTION_REQUIRED
                },
            )
        }
        val sessionId = installer.createSession(params)
        val session = installer.openSession(sessionId)
        try {
            session.openWrite("package", 0, file.length()).use { out ->
                file.inputStream().use { input ->
                    input.copyTo(out)
                }
                session.fsync(out)
            }
            registerReceiver()
            val pending = PendingIntent.getBroadcast(
                activity,
                sessionId,
                Intent(ACTION).setPackage(activity.packageName),
                pendingFlags(),
            )
            session.commit(pending.intentSender)
        } catch (e: Exception) {
            try {
                session.abandon()
            } catch (_: Exception) {
            }
            throw e
        } finally {
            try {
                session.close()
            } catch (_: Exception) {
            }
        }
    }

    private fun registerReceiver() {
        unregisterReceiver()
        val r = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                handleStatus(intent)
            }
        }
        receiver = r
        val filter = IntentFilter(ACTION)
        if (Build.VERSION.SDK_INT >= 33) {
            activity.registerReceiver(r, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            activity.registerReceiver(r, filter)
        }
    }

    private fun unregisterReceiver() {
        val r = receiver ?: return
        try {
            activity.unregisterReceiver(r)
        } catch (_: Exception) {
        }
        receiver = null
    }

    private fun handleStatus(intent: Intent?) {
        if (intent == null) return
        val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
        val message = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)
        when (status) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                val confirm = if (Build.VERSION.SDK_INT >= 33) {
                    intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(Intent.EXTRA_INTENT)
                }
                if (confirm != null) {
                    (activity as? MainActivity)?.releasePinForInstall()
                    confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    activity.startActivity(confirm)
                }
            }
            PackageInstaller.STATUS_SUCCESS -> {
                completeOk()
                (activity as? MainActivity)?.onInstallFinished()
            }
            else -> {
                completeError(statusCode(status), message ?: "status $status")
                (activity as? MainActivity)?.onInstallFinished()
            }
        }
    }

    private fun completeOk() {
        val r = pendingResult
        pendingResult = null
        unregisterReceiver()
        r?.success(true)
    }

    private fun completeError(code: String, message: String) {
        val r = pendingResult
        pendingResult = null
        unregisterReceiver()
        r?.error(code, message, null)
    }

    private fun isDeviceOwner(): Boolean {
        return try {
            val dpm = activity.getSystemService(Context.DEVICE_POLICY_SERVICE) as DevicePolicyManager
            dpm.isDeviceOwnerApp(activity.packageName)
        } catch (_: Exception) {
            false
        }
    }

    private fun abandonOpenSessions() {
        val installer = activity.packageManager.packageInstaller
        for (info in installer.mySessions) {
            try {
                installer.abandonSession(info.sessionId)
            } catch (_: Exception) {
            }
        }
    }

    private fun archiveVersionCode(file: File): Long? {
        val info = activity.packageManager.getPackageArchiveInfo(file.absolutePath, 0)
            ?: return null
        info.applicationInfo?.apply {
            sourceDir = file.absolutePath
            publicSourceDir = file.absolutePath
        }
        val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.longVersionCode
        } else {
            @Suppress("DEPRECATION")
            info.versionCode.toLong()
        }
        return if (code > 0L) code else null
    }

    private fun installedVersionCode(): Long? {
        return try {
            val p = activity.packageManager.getPackageInfo(activity.packageName, 0)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                p.longVersionCode
            } else {
                @Suppress("DEPRECATION")
                p.versionCode.toLong()
            }
        } catch (_: PackageManager.NameNotFoundException) {
            null
        }
    }

    private fun signingCompatible(file: File): Boolean {
        val incoming = archiveSigners(file) ?: return true
        val installed = installedSigners() ?: return true
        if (incoming.isEmpty() || installed.isEmpty()) return true
        return incoming.any { a -> installed.any { b -> a.contentEquals(b) } }
    }

    private fun archiveSigners(file: File): Array<ByteArray>? {
        val flags = signingFlags()
        val info = activity.packageManager.getPackageArchiveInfo(file.absolutePath, flags)
            ?: return null
        return signerBytes(info)
    }

    private fun installedSigners(): Array<ByteArray>? {
        return try {
            signerBytes(
                activity.packageManager.getPackageInfo(activity.packageName, signingFlags()),
            )
        } catch (_: PackageManager.NameNotFoundException) {
            null
        }
    }

    private fun signingFlags(): Int {
        return if (Build.VERSION.SDK_INT >= 28) {
            PackageManager.GET_SIGNING_CERTIFICATES
        } else {
            @Suppress("DEPRECATION")
            PackageManager.GET_SIGNATURES
        }
    }

    private fun signerBytes(info: android.content.pm.PackageInfo): Array<ByteArray>? {
        if (Build.VERSION.SDK_INT >= 28) {
            val si = info.signingInfo ?: return null
            val sigs =
                if (si.hasMultipleSigners()) si.apkContentsSigners
                else si.signingCertificateHistory
            return sigs?.map { it.toByteArray() }?.toTypedArray()
        }
        @Suppress("DEPRECATION")
        return info.signatures?.map { it.toByteArray() }?.toTypedArray()
    }

    private fun pendingFlags(): Int {
        var flags = PendingIntent.FLAG_UPDATE_CURRENT
        if (Build.VERSION.SDK_INT >= 31) {
            flags = flags or PendingIntent.FLAG_MUTABLE
        }
        return flags
    }

    private fun fileLooksLikeZip(file: File): Boolean {
        file.inputStream().use { input ->
            val a = input.read()
            val b = input.read()
            return a == 0x50 && b == 0x4B
        }
    }

    private fun statusCode(status: Int): String = when (status) {
        PackageInstaller.STATUS_FAILURE_ABORTED -> "install_aborted"
        PackageInstaller.STATUS_FAILURE_BLOCKED -> "install_blocked"
        PackageInstaller.STATUS_FAILURE_CONFLICT -> "install_conflict"
        PackageInstaller.STATUS_FAILURE_INCOMPATIBLE -> "install_incompatible"
        PackageInstaller.STATUS_FAILURE_INVALID -> "apk_invalid"
        PackageInstaller.STATUS_FAILURE_STORAGE -> "install_storage"
        else -> "install_failed"
    }

    companion object {
        private const val ACTION = "com.archieautomation.archiehome.APK_INSTALL_STATUS"
    }
}
