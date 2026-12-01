package com.yutan123.skytide

import android.annotation.TargetApi
import android.content.ContentValues
import android.content.Context
import android.graphics.BitmapFactory
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.webkit.MimeTypeMap
import java.io.File
import java.io.IOException
import java.util.Locale
import java.util.UUID

internal object ChatMediaGallery {
    private data class Format(val mime: String, val extension: String)

    // Some image sources are stored with a generic extension. Prefer the
    // decoder's MIME type so Gallery gets the format of the exported bytes.
    private fun format(source: File, kind: String): Format {
        val mimeMap = MimeTypeMap.getSingleton()
        val suffix = source.extension.lowercase(Locale.ROOT)
        val fromSuffix = mimeMap.getMimeTypeFromExtension(suffix)
        if (kind == "video") {
            val mime = when (suffix) {
                "m4v" -> "video/mp4"
                "mkv" -> "video/x-matroska"
                "avi" -> "video/x-msvideo"
                else -> fromSuffix
            }
            require(mime?.startsWith("video/") == true) { "不支持的视频格式" }
            return Format(mime, suffix)
        }
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(source.path, bounds)
        val mime = bounds.outMimeType ?: fromSuffix
        require(mime?.startsWith("image/") == true) { "不支持的图片格式" }
        val extension = when (mime) {
            "image/jpeg" -> "jpg"
            else -> if (mime == fromSuffix) suffix else mimeMap.getExtensionFromMimeType(mime)
        }
        require(!extension.isNullOrEmpty()) { "不支持的图片格式" }
        return Format(mime, extension)
    }

    fun save(context: Context, path: String, kind: String, onPublished: (Uri?) -> Unit) {
        require(kind == "image" || kind == "video") { "不支持的媒体类型" }
        val source = File(path)
        require(source.isFile && source.canRead() && source.length() > 0) { "媒体文件不存在或为空" }
        val format = format(source, kind)
        val directory = if (kind == "video") Environment.DIRECTORY_MOVIES else Environment.DIRECTORY_PICTURES
        val name = "skytide_${System.currentTimeMillis()}_${UUID.randomUUID()}.${format.extension}"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val collection = if (kind == "video") {
                MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
            } else {
                MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
            }
            onPublished(publish(context, collection, source, name, directory, format.mime))
        } else {
            scanLegacy(context, source, name, directory, format.mime, onPublished)
        }
    }

    @TargetApi(Build.VERSION_CODES.Q)
    private fun publish(
        context: Context, collection: Uri, source: File, name: String, directory: String, mime: String,
    ): Uri {
        val resolver = context.contentResolver
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, mime)
            put(MediaStore.MediaColumns.RELATIVE_PATH, "$directory/SkyTide/")
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = resolver.insert(collection, values) ?: throw IOException("无法创建相册条目")
        try {
            val output = resolver.openOutputStream(uri, "w") ?: throw IOException("无法写入相册")
            output.use { sink ->
                source.inputStream().use { input ->
                    check(input.copyTo(sink) > 0) { "媒体文件为空" }
                }
            }
            val published = ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }
            check(resolver.update(uri, published, null, null) > 0) { "无法发布相册条目" }
            return uri
        } catch (error: Exception) {
            runCatching { resolver.delete(uri, null, null) }
            throw error
        }
    }

    @Suppress("DEPRECATION") // Android 8–9 do not support MediaStore pending entries.
    private fun scanLegacy(
        context: Context, source: File, name: String, directory: String, mime: String, onPublished: (Uri?) -> Unit,
    ) {
        val album = File(Environment.getExternalStoragePublicDirectory(directory), "SkyTide")
        check(album.isDirectory || album.mkdirs()) { "无法创建相册目录" }
        val target = File(album, name)
        try {
            source.copyTo(target)
            check(target.length() > 0) { "媒体文件为空" }
            MediaScannerConnection.scanFile(context, arrayOf(target.path), arrayOf(mime)) { _, uri ->
                if (uri == null) target.delete()
                onPublished(uri)
            }
        } catch (error: Exception) {
            target.delete()
            throw error
        }
    }
}
