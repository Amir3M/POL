package com.arman.firefoxvpn

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ClipData
import android.content.Context
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.content.pm.Signature
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.SystemClock
import android.provider.Settings
import android.widget.Toast
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodChannel.Result
import java.io.File
import java.io.IOException
import java.lang.ref.WeakReference
import java.net.InetSocketAddress
import java.net.Proxy
import java.net.URI
import java.security.MessageDigest
import java.util.Locale
import java.util.concurrent.Executor
import javax.net.ssl.HttpsURLConnection

class ApkUpdateProvider : FileProvider()

/** Verifies the release APK in private storage before handing it to Android. */
internal class AndroidApkUpdate(
    private val activity: Activity,
    private val worker: Executor,
    private val main: Handler,
) {
    private var inProgress = false

    fun install(
        url: String?,
        version: String?,
        sha256: String?,
        proxyPort: Int?,
        result: Result,
    ) {
        val hash = sha256?.lowercase(Locale.ROOT)
        if (version == null || !VERSION.matches(version) ||
            url == null || url != "$RELEASE_URL/v$version/amir-vpn-android.apk" ||
            hash == null || !SHA256.matches(hash) ||
            (proxyPort != null && proxyPort !in 1..65535)
        ) {
            result.error("invalid_update", "Invalid AMiR VPN release metadata.", null)
            return
        }
        if (inProgress || ApkInstallStatus.hasPendingSession()) {
            result.error("update_busy", "An AMiR VPN update is already in progress.", null)
            return
        }
        try {
            if (requestInstallPermission()) {
                result.success("permissionRequired")
                return
            }
        } catch (_: Exception) {
            result.error("update_installer", "Android could not open installation settings.", null)
            return
        }

        val update = ApkRelease(URI(url), version, hash, proxyPort)
        inProgress = true
        worker.execute {
            try {
                val apk = prepare(update)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    val sessionId = stage(apk)
                    main.post { submit(sessionId, result) }
                } else {
                    main.post { finish(apk, result) }
                }
            } catch (e: UpdateFailure) {
                main.post {
                    inProgress = false
                    result.error("update_verification", e.message, null)
                }
            } catch (_: Exception) {
                main.post {
                    inProgress = false
                    result.error("update_download", "The AMiR VPN update could not be downloaded.", null)
                }
            }
        }
    }

    @android.annotation.TargetApi(Build.VERSION_CODES.S)
    private fun stage(apk: File): Int {
        val installer = activity.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
        params.setAppPackageName(activity.packageName)
        params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
        params.setSize(apk.length())
        val id = installer.createSession(params)
        try {
            installer.openSession(id).use { session ->
                session.openWrite("base.apk", 0, apk.length()).use { output ->
                    apk.inputStream().use { input -> input.copyTo(output) }
                    session.fsync(output)
                }
            }
            return id
        } catch (e: Exception) {
            runCatching { installer.abandonSession(id) }
            throw e
        }
    }

    private fun submit(id: Int, result: Result) {
        inProgress = false
        val installer = activity.packageManager.packageInstaller
        try {
            if (activity.isFinishing || activity.isDestroyed) {
                throw UpdateFailure("Reopen AMiR VPN to install the update.")
            }
            if (requestInstallPermission()) {
                installer.abandonSession(id)
                result.success("permissionRequired")
                return
            }
            val status = Intent(activity, ApkInstallResultReceiver::class.java)
                .setAction(ApkInstallStatus.ACTION)
            val callback = PendingIntent.getBroadcast(
                activity, id, status, PendingIntent.FLAG_CANCEL_CURRENT or PendingIntent.FLAG_MUTABLE,
            )
            ApkInstallStatus.begin(id)
            installer.openSession(id).use { session ->
                session.commit(callback.intentSender)
            }
            result.success("installSubmitted")
        } catch (e: Exception) {
            ApkInstallStatus.end(id)
            runCatching { installer.abandonSession(id) }
            val message = (e as? UpdateFailure)?.message ?: "Android could not start the package installation."
            result.error("update_installer", message, null)
        }
    }

    private fun finish(apk: File, result: Result) {
        inProgress = false
        if (activity.isFinishing || activity.isDestroyed) {
            result.error("update_installer", "Reopen AMiR VPN to install the update.", null)
            return
        }
        try {
            if (requestInstallPermission()) {
                result.success("permissionRequired")
                return
            }
            val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.updates", apk)
            val intent = Intent(Intent.ACTION_VIEW)
                .setDataAndType(uri, APK_MIME)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                .apply { clipData = ClipData.newRawUri("APK", uri) }
            val installer = activity.packageManager
                .queryIntentActivities(intent, PackageManager.MATCH_DEFAULT_ONLY or PackageManager.MATCH_SYSTEM_ONLY)
                .firstOrNull()?.activityInfo
                ?: throw UpdateFailure("Android could not find a system package installer.")
            intent.component = ComponentName(installer.packageName, installer.name)
            activity.startActivity(intent)
            result.success("installerOpened")
        } catch (e: UpdateFailure) {
            result.error("update_installer", e.message, null)
        } catch (_: Exception) {
            result.error("update_installer", "Android could not open the system package installer.", null)
        }
    }

    private fun requestInstallPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            activity.packageManager.canRequestPackageInstalls()
        ) return false
        val source = Uri.fromParts("package", activity.packageName, null)
        activity.startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, source))
        return true
    }

    private fun prepare(update: ApkRelease): File {
        val directory = File(activity.cacheDir, "apk-updates")
        if (!directory.isDirectory && !directory.mkdirs()) {
            throw IOException("Unable to create the update cache")
        }
        val apk = File(directory, "${update.hash}.apk")
        val expireBefore = System.currentTimeMillis() - CACHE_LIFETIME_MILLIS
        directory.listFiles()?.forEach { file ->
            if (file != apk && file.isFile && file.lastModified() < expireBefore) file.delete()
        }

        if (apk.isFile && matchesDigest(apk, update)) {
            verifyPackage(apk, update.version)
            return apk
        }
        val partial = File.createTempFile("update-", ".apk", directory)
        try {
            if (update.proxyPort != null) {
                val proxy = Proxy(Proxy.Type.HTTP, InetSocketAddress("127.0.0.1", update.proxyPort))
                try {
                    download(update.url, partial, proxy)
                } catch (_: IOException) {
                    download(update.url, partial, Proxy.NO_PROXY)
                }
            } else {
                download(update.url, partial, Proxy.NO_PROXY)
            }
            if (!matchesDigest(partial, update)) {
                throw UpdateFailure("The downloaded APK did not match the published SHA-256.")
            }
            verifyPackage(partial, update.version)
            if (!partial.renameTo(apk)) throw IOException("Unable to store the verified APK")
            return apk
        } finally {
            partial.delete()
        }
    }

    private fun download(source: URI, destination: File, proxy: Proxy) {
        var url = source
        val deadline = SystemClock.elapsedRealtime() + DOWNLOAD_TIMEOUT_MILLIS
        repeat(6) {
            val storagePrefix = when (url.host) {
                "release-assets.githubusercontent.com" -> "/github-production-release-asset/1470071874/"
                "objects.githubusercontent.com" -> "/github-production-release-asset-2e65be/1470071874/"
                else -> null
            }
            val allowedTarget = url == source || (storagePrefix != null &&
                url.rawPath?.startsWith(storagePrefix) == true &&
                ASSET_ID.matches(url.rawPath.substring(storagePrefix.length)))
            if (!allowedTarget || url.scheme != "https" || url.fragment != null ||
                url.userInfo != null || (url.port != -1 && url.port != 443)
            ) throw UpdateFailure("GitHub redirected the APK to an unexpected address.")

            val connection = url.toURL().openConnection(proxy) as HttpsURLConnection
            try {
                connection.instanceFollowRedirects = false
                connection.connectTimeout = 20_000
                connection.readTimeout = 25_000
                connection.setRequestProperty("Accept-Encoding", "identity")
                val status = connection.responseCode
                if (status in REDIRECTS) {
                    val location = connection.getHeaderField("Location")
                        ?: throw IOException("GitHub returned a redirect without a location")
                    url = url.resolve(location)
                    return@repeat
                }
                if (status != 200) throw IOException("GitHub returned HTTP $status")
                val size = connection.getHeaderField("Content-Length")?.toLongOrNull()
                if (size != null && size !in 1..MAX_APK_BYTES) {
                    throw UpdateFailure("GitHub returned an unexpected APK size.")
                }
                connection.inputStream.use { input ->
                    destination.outputStream().use { output ->
                        val buffer = ByteArray(64 * 1024)
                        var total = 0L
                        while (true) {
                            if (SystemClock.elapsedRealtime() > deadline) {
                                throw IOException("The APK download timed out")
                            }
                            val count = input.read(buffer)
                            if (count == -1) break
                            total += count
                            if (total > MAX_APK_BYTES) {
                                throw UpdateFailure("The APK exceeded the download size limit.")
                            }
                            output.write(buffer, 0, count)
                        }
                    }
                }
                return
            } finally {
                connection.disconnect()
            }
        }
        throw IOException("GitHub returned too many redirects")
    }

    private fun matchesDigest(apk: File, update: ApkRelease): Boolean {
        if (apk.length() !in 1..MAX_APK_BYTES) return false
        val digest = MessageDigest.getInstance("SHA-256")
        apk.inputStream().use { input ->
            val buffer = ByteArray(64 * 1024)
            while (true) {
                val count = input.read(buffer)
                if (count == -1) break
                digest.update(buffer, 0, count)
            }
        }
        val expected = update.hash.chunked(2).map { it.toInt(16).toByte() }.toByteArray()
        return MessageDigest.isEqual(digest.digest(), expected)
    }

    @Suppress("DEPRECATION")
    private fun verifyPackage(apk: File, version: String) {
        val pm = activity.packageManager
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            PackageManager.GET_SIGNING_CERTIFICATES
        } else {
            PackageManager.GET_SIGNATURES
        }
        val offered = pm.getPackageArchiveInfo(apk.absolutePath, flags)
            ?: throw UpdateFailure("Android could not verify the downloaded APK.")
        val installed = pm.getPackageInfo(activity.packageName, flags)
        if (offered.packageName != installed.packageName || offered.versionName != version ||
            versionCode(offered) <= versionCode(installed)
        ) throw UpdateFailure("The APK does not match the app or the newer release version.")
        val signers = currentSigners(offered)
        if (signers.isEmpty() || signers != currentSigners(installed)) {
            throw UpdateFailure("The APK is not signed with the installed app's certificate.")
        }
    }

    @Suppress("DEPRECATION")
    private fun versionCode(info: PackageInfo): Long =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) info.longVersionCode
        else info.versionCode.toLong()

    @Suppress("DEPRECATION")
    private fun currentSigners(info: PackageInfo): Set<Signature> =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.signingInfo?.apkContentsSigners?.toSet().orEmpty()
        } else {
            info.signatures?.toSet().orEmpty()
        }

    private data class ApkRelease(val url: URI, val version: String, val hash: String, val proxyPort: Int?)
    private class UpdateFailure(message: String) : Exception(message)

    companion object {
        private const val RELEASE_URL = "https://github.com/Amir3M/POL/releases/download"
        private const val APK_MIME = "application/vnd.android.package-archive"
        private const val MAX_APK_BYTES = 192L * 1024 * 1024
        private const val DOWNLOAD_TIMEOUT_MILLIS = 240_000L
        private const val CACHE_LIFETIME_MILLIS = 86_400_000L
        private val VERSION = Regex("[0-9]{1,6}\\.[0-9]{1,6}\\.[0-9]{1,6}")
        private val SHA256 = Regex("[0-9a-f]{64}")
        private val REDIRECTS = setOf(301, 302, 303, 307, 308)
        private val ASSET_ID = Regex("[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}")
    }
}


/** Explicit, private callback target for the Android package installer. */
class ApkInstallResultReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == ApkInstallStatus.ACTION) ApkInstallStatus.receive(context, intent)
    }
}

/** Holds a system confirmation until the activity is again in the foreground. */
internal object ApkInstallStatus {
    const val ACTION = "com.arman.firefoxvpn.APK_INSTALL_STATUS"
    private var activeId: Int? = null
    private var consent: Intent? = null
    private var foreground: WeakReference<Activity>? = null

    fun hasPendingSession(): Boolean = activeId != null

    fun begin(id: Int) {
        activeId = id
        consent = null
    }

    fun end(id: Int) {
        if (activeId == id) {
            activeId = null
            consent = null
        }
    }

    fun resume(activity: Activity) {
        foreground = WeakReference(activity)
        showConsent(activity)
    }

    fun pause(activity: Activity) {
        if (foreground?.get() === activity) foreground = null
    }

    @Suppress("DEPRECATION")
    fun receive(context: Context, status: Intent) {
        val id = status.getIntExtra(PackageInstaller.EXTRA_SESSION_ID, -1)
        if (id < 0 || (activeId != null && activeId != id)) return
        val code = status.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
        if (code == PackageInstaller.STATUS_PENDING_USER_ACTION) {
            val info = context.packageManager.packageInstaller.getSessionInfo(id) ?: return
            if (info.appPackageName != context.packageName) return
            consent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                status.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
            } else {
                status.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
            }
            if (consent == null) {
                end(id)
                runCatching { context.packageManager.packageInstaller.abandonSession(id) }
                notifyFailure(context)
                return
            }
            activeId = id
            foreground?.get()?.let { showConsent(it) }
            return
        }

        end(id)
        if (code != PackageInstaller.STATUS_SUCCESS && code != PackageInstaller.STATUS_FAILURE_ABORTED) {
            notifyFailure(context)
        }
    }

    private fun showConsent(activity: Activity) {
        val intent = consent ?: return
        val id = activeId ?: return
        if (activity.isFinishing || activity.isDestroyed) return
        consent = null
        try {
            activity.startActivity(intent)
        } catch (_: Exception) {
            end(id)
            runCatching { activity.packageManager.packageInstaller.abandonSession(id) }
            notifyFailure(activity)
        }
    }

    private fun notifyFailure(context: Context) {
        Toast.makeText(context, "Android could not install the AMiR VPN update.", Toast.LENGTH_LONG).show()
    }
}
