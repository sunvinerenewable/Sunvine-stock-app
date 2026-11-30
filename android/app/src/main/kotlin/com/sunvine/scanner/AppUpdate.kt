package com.sunvine.scanner

import android.app.Activity
import android.content.ClipData
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import androidx.core.content.pm.PackageInfoCompat
import java.io.File
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.atomic.AtomicBoolean
import javax.net.ssl.HttpsURLConnection
import io.flutter.plugin.common.MethodChannel

class AppUpdateFileProvider : FileProvider()

internal class AppUpdate(private val activity: MainActivity, private val channel: MethodChannel) {
    private companion object {
        const val INSTALL_PERMISSION = 9242
    }
    private val preferences = activity.getSharedPreferences("app_update", 0)
    private val busy = AtomicBoolean()
    private val directory = File(activity.cacheDir, "app-update")
    private val installed get() = activity.packageManager.getPackageInfo(activity.packageName, 0)
    private val build get() = PackageInfoCompat.getLongVersionCode(installed)
    private var pendingInstall: MethodChannel.Result? = null

    private fun cleanupObsolete() {
        try {
            val currentBuild = build
            val now = System.currentTimeMillis()
            val editor = preferences.edit()
            var changed = false
            val deferredVersion = preferences.getLong("deferred_version", 0)
            val deferredUntil = preferences.getLong("deferred_until", 0)
            if (deferredVersion in 1..currentBuild || (deferredUntil in 1..now)) {
                editor.remove("deferred_version").remove("deferred_until")
                changed = true
            }
            val required = preferences.getLong("required", 0)
            if (required in 1..currentBuild) {
                editor.remove("required")
                changed = true
                if (!busy.get()) File(directory, "update.apk").delete()
            }
            if (changed) editor.apply()
        } catch (_: Exception) {}
    }

    fun bind() {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "installedBuild" -> {
                    cleanupObsolete()
                    result.success(
                        if (activity.packageName == "com.sunvine.scanner") build else null)
                }
                "requiredBuild" -> {
                    cleanupObsolete()
                    result.success(preferences.getLong("required", 0))
                }
                "rememberRequired" -> {
                    val version = (call.argument<Number>("version") ?: 0).toLong()
                    result.success(preferences.edit().putLong("required", version).commit())
                }
                "isDeferred" -> {
                    cleanupObsolete()
                    val version = (call.argument<Number>("version") ?: 0).toLong()
                    val deferredVersion = preferences.getLong("deferred_version", 0)
                    val deferredUntil = preferences.getLong("deferred_until", 0)
                    val now = System.currentTimeMillis()
                    val isDeferred = version > 0 && version == deferredVersion && deferredUntil > now
                    result.success(isDeferred)
                }
                "rememberDeferred" -> {
                    val version = (call.argument<Number>("version") ?: 0).toLong()
                    val until = (call.argument<Number>("until") ?: 0).toLong()
                    val now = System.currentTimeMillis()
                    if (version > build && until > now) {
                        result.success(
                            preferences.edit()
                                .putLong("deferred_version", version)
                                .putLong("deferred_until", until)
                                .commit()
                        )
                    } else {
                        result.success(false)
                    }
                }
                "installUpdate" -> {
                    val url = call.argument<String>("url").orEmpty()
                    val hash = call.argument<String>("sha256").orEmpty()
                    val size = (call.argument<Number>("size") ?: 0).toLong()
                    val target = (call.argument<Number>("version") ?: 0).toLong()
                    if (!busy.compareAndSet(false, true)) {
                        result.error("busy", "An update is already in progress.", null)
                    } else {
                        Thread {
                            try {
                                require(target > build && size in 1..536870912 &&
                                    hash.matches(Regex("[0-9a-f]{64}")))
                                directory.mkdirs()
                                val apk = File(directory, "update.apk")
                                if (apk.length() != size || digest(apk) != hash) {
                                    apk.delete()
                                    download(url, size, hash, apk)
                                } else {
                                    activity.runOnUiThread { channel.invokeMethod("updateProgress", 100) }
                                }
                                try {
                                    verifyPackage(apk, target)
                                } catch (_: Exception) {
                                    apk.delete()
                                    busy.set(false)
                                    activity.runOnUiThread {
                                        result.error("verification", "APK identity, version or signature verification failed.", null)
                                    }
                                    return@Thread
                                }
                                activity.runOnUiThread {
                                    pendingInstall = result
                                    try {
                                        openInstaller(apk)
                                    } catch (_: Exception) {
                                        finishInstall("installer_error")
                                    }
                                }
                            } catch (_: Exception) {
                                busy.set(false)
                                activity.runOnUiThread {
                                    result.error("update", "Could not download or verify the update.", null)
                                }
                            }
                        }.start()
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun download(link: String, size: Long, hash: String, apk: File) {
        val url = URL(link)
        require(url.protocol == "https" && url.authority == "release-assets.githubusercontent.com")
        check(directory.usableSpace >= size)
        val part = File(directory, "update.part")
        val connection = url.openConnection() as HttpsURLConnection
        try {
            connection.instanceFollowRedirects = false
            connection.connectTimeout = 15000
            connection.readTimeout = 20000
            check(connection.responseCode == 200)
            var received = 0L
            var progress = -1
            connection.inputStream.use { input ->
                part.outputStream().use { output ->
                    val buffer = ByteArray(65536)
                    while (true) {
                        val count = input.read(buffer)
                        if (count < 0) break
                        received += count
                        check(received <= size)
                        output.write(buffer, 0, count)
                        val percent = (received * 100 / size).toInt()
                        if (percent != progress) {
                            progress = percent
                            activity.runOnUiThread {
                                channel.invokeMethod("updateProgress", percent)
                            }
                        }
                    }
                }
            }
            check(received == size && digest(part) == hash && part.renameTo(apk))
        } finally {
            connection.disconnect()
            part.delete()
        }
    }

    private fun digest(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buffer = ByteArray(65536)
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                digest.update(buffer, 0, count)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }

    @Suppress("DEPRECATION")
    private fun verifyPackage(apk: File, target: Long) {
        val modern = Build.VERSION.SDK_INT >= Build.VERSION_CODES.P
        val flags = if (modern) PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES
        val info = requireNotNull(activity.packageManager.getPackageArchiveInfo(apk.path, flags))
        check(info.packageName == activity.packageName && PackageInfoCompat.getLongVersionCode(info) == target)
        val signers = if (modern) info.signingInfo?.apkContentsSigners else info.signatures
        val signer = requireNotNull(signers?.singleOrNull())
        val fingerprint = MessageDigest.getInstance("SHA-256").digest(signer.toByteArray())
            .joinToString("") { "%02x".format(it) }
        check(fingerprint == "92ff7d8586f0b30314ad6079f8c0d854516536b3867ec1fe28af6db5d725c407")
    }

    private fun openInstaller(apk: File) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !activity.packageManager.canRequestPackageInstalls()) {
            activity.startActivityForResult(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:" + activity.packageName)), INSTALL_PERMISSION)
            return
        }
        val uri = FileProvider.getUriForFile(activity, activity.packageName + ".updates", apk)
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            clipData = ClipData.newRawUri("Sunvine Scanner update", uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        activity.startActivity(intent)
        finishInstall("installer_opened")
    }

    fun onActivityResult(requestCode: Int, resultCode: Int) {
        if (pendingInstall == null) return
        when (requestCode) {
            INSTALL_PERMISSION -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                    !activity.packageManager.canRequestPackageInstalls()) {
                    finishInstall("permission")
                } else {
                    try {
                        openInstaller(File(directory, "update.apk"))
                    } catch (_: Exception) {
                        finishInstall("installer_error")
                    }
                }
            }
        }
    }

    private fun finishInstall(status: String) {
        val result = pendingInstall ?: return
        pendingInstall = null
        busy.set(false)
        result.success(status)
    }
}
