package app.funput.funput.ocp
import android.content.Context
import android.content.ContentResolver
import android.net.Uri
import android.provider.OpenableColumns
import java.io.File
import java.io.InputStream
import java.util.UUID

internal class OcpMediaStore(context: Context) {
    private val root = File(context.filesDir,"ocp-media")
    fun list(): List<File> = synchronized(lock) {
        root.listFiles()?.filter { it.isDirectory && runCatching { UUID.fromString(it.name) }.isSuccess }
            ?.flatMap { it.listFiles()?.filter(File::isFile).orEmpty() }
            ?.sortedByDescending(File::lastModified).orEmpty()
    }
    fun save(media: List<OcpWire.Media>): List<File> = synchronized(lock) {
        require(media.isNotEmpty() && media.size <= 32)
        require(media.all { OcpWire.validName(it.name) && it.data.size <= OcpWire.MEDIA })
        require(media.sumOf { it.data.size.toLong() } <= OcpWire.MEDIA)
        val existing = list()
        require(existing.size+media.size<=200 && existing.sumOf(File::length)+media.sumOf { it.data.size.toLong() }<=128L*OcpWire.MIB)
        val dirs = mutableListOf<File>()
        try {
            media.map { item ->
                val dir = File(root,UUID.randomUUID().toString()); check(dir.mkdirs()); dirs.add(dir)
                File(dir,item.name).also { file -> file.outputStream().use { it.write(item.data) } }
            }
        } catch(e: Exception) { dirs.forEach { it.deleteRecursively() }; throw e }
    }
    fun importUri(resolver: ContentResolver, uri: Uri): List<File> {
        require(uri.scheme == "content")
        val name=resolver.query(uri,arrayOf(OpenableColumns.DISPLAY_NAME),null,null,null)
            ?.use{if(it.moveToFirst())it.getString(0)else null}?:"file"
        val safe=if(OcpWire.validName(name))name else "file-"+UUID.randomUUID()
        val bytes=resolver.openInputStream(uri)?.use{readBounded(it,5*OcpWire.MIB)}?:throw IllegalStateException()
        return save(listOf(OcpWire.Media(safe,bytes,false)))
    }
    fun remove(file: File): Boolean = synchronized(lock) {
        if(file !in list()) return@synchronized false
        val dir=file.parentFile ?: return@synchronized false
        file.delete() && dir.delete()
    }
    companion object {
        private val lock=Any()
        fun readBounded(input: InputStream,max: Int): ByteArray {
            val out=java.io.ByteArrayOutputStream();val buffer=ByteArray(8192)
            while(true){ val n=input.read(buffer); if(n<0)break;require(out.size()+n<=max);out.write(buffer,0,n) }
            return out.toByteArray()
        }
    }
}
