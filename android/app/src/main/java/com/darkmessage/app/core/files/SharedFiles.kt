package com.darkmessage.app.core.files

import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri
import android.provider.OpenableColumns
import androidx.core.content.FileProvider
import java.io.File
import java.util.UUID

const val MAX_SHARED_FILE_COUNT = 20
private const val SHARE_CACHE_MAX_AGE_MS = 60 * 60 * 1000L

fun sharedFileName(context: Context, uri: Uri): String {
    val name = runCatching {
        context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { cursor ->
                if (cursor.moveToFirst()) cursor.getString(0) else null
            }
    }.getOrNull()
    return sanitizeFileName(name?.takeIf { it.isNotBlank() }
        ?: uri.lastPathSegment?.substringAfterLast('/') ?: "document")
}

fun isDarkMessageFile(context: Context, uri: Uri): Boolean =
    shouldDecryptSharedFile(sharedFileName(context, uri),
        runCatching { context.contentResolver.getType(uri) }.getOrNull())

/** Expired exports are removed on the next launch or export; never touches source documents. */
fun cleanupExportCache(context: Context) {
    val cutoff = System.currentTimeMillis() - SHARE_CACHE_MAX_AGE_MS
    for (directory in listOf("outgoing", "qr_share")) {
        File(context.cacheDir, directory).listFiles()?.forEach { file ->
            if (file.isFile && file.lastModified() < cutoff) {
                runCatching {
                    val uri = FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", file)
                    context.revokeUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    file.delete()
                }
            }
        }
    }
}

fun writeQrShare(context: Context, bitmap: Bitmap): File {
    cleanupExportCache(context)
    val directory = File(context.cacheDir, "qr_share").apply { mkdirs() }
    val file = File(directory, "dark-message-${UUID.randomUUID()}.png")
    file.outputStream().use { stream ->
        check(bitmap.compress(Bitmap.CompressFormat.PNG, 100, stream))
    }
    return file
}

fun shareFileIntent(context: Context, file: File, mimeType: String): Intent {
    val uri = FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", file)
    return Intent(Intent.ACTION_SEND).apply {
        type = mimeType
        putExtra(Intent.EXTRA_STREAM, uri)
        clipData = ClipData.newUri(context.contentResolver, file.name, uri)
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }
}
