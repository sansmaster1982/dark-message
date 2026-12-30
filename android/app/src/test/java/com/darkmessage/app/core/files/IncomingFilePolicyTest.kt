package com.darkmessage.app.core.files

import org.junit.Assert.*
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.InputStream

class IncomingFilePolicyTest {
    @Test fun encryptedExtensionAndMimeRouteToDecrypt() {
        assertTrue(shouldDecryptSharedFile("notes.DARKM", "application/octet-stream"))
        assertTrue(shouldDecryptSharedFile("attachment", "application/x-darkm"))
        assertFalse(shouldDecryptSharedFile("photo.jpg", "image/jpeg"))
        assertFalse(shouldDecryptSharedFile("document.pdf", "application/pdf"))
        assertFalse(shouldDecryptSharedFile("report.darkm.pdf", "application/octet-stream"))
        assertFalse(shouldDecryptSharedFile(null, null))
    }

    @Test fun exactLimitReadsAllBytes() {
        val bytes = ByteArray(32) { it.toByte() }
        assertArrayEquals(bytes, ByteArrayInputStream(bytes).use { it.readLimitedBytes(32) })
    }

    @Test fun emptyFileIsPreserved() {
        assertArrayEquals(byteArrayOf(), ByteArrayInputStream(byteArrayOf()).use { it.readLimitedBytes(32) })
    }

    @Test(expected = SharedFileTooLargeException::class)
    fun doesNotTrustAProvidersReportedLength() {
        // An open-ended provider, with no usable available()/SIZE metadata.
        val stream = object : InputStream() {
            override fun available() = 0
            override fun read() = 1
            override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
                val count = minOf(length, 7)
                buffer.fill(1, offset, offset + count)
                return count
            }
        }
        stream.use { it.readLimitedBytes(32) }
    }

    @Test(expected = SharedFileTooLargeException::class)
    fun oneByteOverLimitIsRejected() {
        ByteArrayInputStream(ByteArray(33)).use { it.readLimitedBytes(32) }
    }
}
