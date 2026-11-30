package com.yutan123.skytide

import android.app.DownloadManager
import android.content.Context
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import org.json.JSONObject
import java.io.File
import java.util.UUID

internal class TideOtaDownloads(private val context: Context) {
    private val manager = context.getSystemService(DownloadManager::class.java)
    private val state = context.getSharedPreferences("skytide_ota_download", Context.MODE_PRIVATE)

    fun status(): Map<String, Any>? {
        val id = state.getLong("id", -1)
        val record = state.getString("record", null) ?: return null
        if (id < 0) return null
        manager.query(DownloadManager.Query().setFilterById(id)).use { cursor ->
            if (!cursor.moveToFirst()) {
                return mapOf("record" to record, "state" to "failed", "bytes" to 0L, "total" to -1L)
            }
            fun column(name: String) = cursor.getLong(cursor.getColumnIndexOrThrow(name))
            val phase = when (column(DownloadManager.COLUMN_STATUS).toInt()) {
                DownloadManager.STATUS_SUCCESSFUL -> "complete"
                DownloadManager.STATUS_FAILED -> "failed"
                DownloadManager.STATUS_PAUSED -> "paused"
                DownloadManager.STATUS_RUNNING -> "running"
                else -> "pending"
            }
            return mapOf("record" to record, "state" to phase,
                "bytes" to column(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR),
                "total" to column(DownloadManager.COLUMN_TOTAL_SIZE_BYTES))
        }
    }

    fun start(raw: String): Map<String, Any>? {
        val record = JSONObject(raw)
        val version = record.getString("versionName")
        require(version.length in 1..80)
        val url = Uri.parse(record.getString("selectedUrl"))
        require(url.scheme == "https" && !url.host.isNullOrBlank() && url.userInfo == null)
        val old = state.getLong("id", -1)
        val filename = "ota/${UUID.randomUUID()}/SkyTide.apk"
        val request = DownloadManager.Request(url)
            .setTitle("SkyTide 更新 $version")
            .setDescription("正在下载更新安装包")
            .setMimeType("application/vnd.android.package-archive")
            .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE)
            .setDestinationInExternalFilesDir(context, null, filename)
        val id = manager.enqueue(request)
        if (!state.edit().putLong("id", id).putString("record", raw)
                .putString("filename", filename).commit()) {
            manager.remove(id)
            error("无法保存下载任务")
        }
        if (old >= 0) manager.remove(old)
        return status()
    }

    fun cancel() {
        val id = state.getLong("id", -1)
        if (id >= 0) manager.remove(id)
        check(state.edit().clear().commit())
    }

    @Suppress("DEPRECATION")
    fun verifiedApk(): String {
        check(status()?.get("state") == "complete") { "安装包尚未下载完成" }
        val record = JSONObject(checkNotNull(state.getString("record", null)))
        val file = File(checkNotNull(context.getExternalFilesDir(null)),
            checkNotNull(state.getString("filename", null)))
        val pm = context.packageManager
        val flags = if (Build.VERSION.SDK_INT >= 28) PackageManager.GET_SIGNING_CERTIFICATES
            else PackageManager.GET_SIGNATURES
        val archive = checkNotNull(pm.getPackageArchiveInfo(file.path, flags)) { "无效安装包" }
        val installed = pm.getPackageInfo(context.packageName, flags)
        val archiveCode = if (Build.VERSION.SDK_INT >= 28) archive.longVersionCode else archive.versionCode.toLong()
        val installedCode = if (Build.VERSION.SDK_INT >= 28) installed.longVersionCode else installed.versionCode.toLong()
        check(archive.packageName == installed.packageName && archiveCode > installedCode &&
            (record.isNull("versionCode") || archiveCode == record.getLong("versionCode")) &&
            (record.getString("versionName").substringBefore('+') ==
                archive.versionName?.substringBefore('+'))) { "安装包包名或版本与当前应用的更新不符" }
        val actual = if (Build.VERSION.SDK_INT >= 28) archive.signingInfo?.apkContentsSigners else archive.signatures
        val expected = if (Build.VERSION.SDK_INT >= 28) installed.signingInfo?.apkContentsSigners else installed.signatures
        check(!actual.isNullOrEmpty() && !expected.isNullOrEmpty() &&
            actual.toSet() == expected.toSet()) { "安装包签名与当前应用不一致" }
        return file.path
    }
}
