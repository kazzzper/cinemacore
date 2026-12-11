package com.cinemacore.app.data

import android.net.Uri
import androidx.media3.common.C
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.BaseDataSource
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DataSpec
import com.cinemacore.app.domain.GrowingFileReader
import java.io.File
import java.io.RandomAccessFile

/**
 * Hands ExoPlayer a `.part` file that is still growing.
 *
 * The engine appends while playback reads, so the platform file source would
 * stop at the length it saw when the file was opened. This one parks at the
 * committed end and resumes as the download publishes more bytes, which is what
 * lets an episode start long before it finishes.
 */
@UnstableApi
class GrowingFileDataSource(
    private val complete: () -> Boolean,
) : BaseDataSource(/* isNetwork= */ false) {
    private var file: RandomAccessFile? = null
    private var reader: GrowingFileReader? = null
    private var uri: Uri? = null
    private var bytesRemaining = C.LENGTH_UNSET.toLong()

    override fun open(dataSpec: DataSpec): Long {
        transferInitializing(dataSpec)
        val path = requireNotNull(dataSpec.uri.path) {
            "A progressive source needs a file path."
        }
        val target = RandomAccessFile(File(path), "r")
        target.seek(dataSpec.position)
        file = target
        uri = dataSpec.uri
        reader = GrowingFileReader(raf = target, complete = complete)
        bytesRemaining = dataSpec.length
        transferStarted(dataSpec)
        return bytesRemaining
    }

    override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
        if (length == 0) return 0
        if (bytesRemaining == 0L) return C.RESULT_END_OF_INPUT
        val read = reader?.read(buffer, offset, length) ?: C.RESULT_END_OF_INPUT
        if (read == C.RESULT_END_OF_INPUT) return C.RESULT_END_OF_INPUT
        if (bytesRemaining != C.LENGTH_UNSET.toLong()) bytesRemaining -= read
        bytesTransferred(read)
        return read
    }

    override fun getUri(): Uri? = uri

    override fun close() {
        reader = null
        file?.close()
        file = null
        uri = null
        transferEnded()
    }

    /** One factory per playback, bound to that item's completion state. */
    class Factory(private val complete: () -> Boolean) : DataSource.Factory {
        override fun createDataSource(): DataSource = GrowingFileDataSource(complete)
    }
}
