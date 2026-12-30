package com.darkmessage.app.core.files

import java.io.ByteArrayOutputStream
import java.io.InputStream

const val MAX_SHARED_FILE_BYTES = 32 * 1024 * 1024

fun shouldDecryptSharedFile(name: String?, mimeType: String?): Boolean =
    name?.endsWith(".darkm", ignoreCase = true) == true ||
        mimeType.equals("application/x-darkm", ignoreCase = true)

class SharedFileTooLargeException : java.io.IOException()

/** A stream may omit or lie about SIZE, so enforce the limit on bytes actually read. */
fun InputStream.readLimitedBytes(limit: Int = MAX_SHARED_FILE_BYTES): ByteArray {
    val output = ByteArrayOutputStream()
    val buffer = ByteArray(16 * 1024)
    var total = 0
    while (true) {
        val read = read(buffer)
        if (read < 0) break
        if (read == 0) continue
        if (read > limit - total) throw SharedFileTooLargeException()
        output.write(buffer, 0, read)
        total += read
    }
    return output.toByteArray()
}

