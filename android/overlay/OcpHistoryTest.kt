package app.funput.funput.ime.clipboard.persistence

import app.funput.funput.ime.clipboard.model.ClipboardEntry
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class OcpHistoryTest {
    @Test fun metadataAndBulkDelete() {
        val directory = temporaryClipboardDirectory()
        val store = ClipboardHistoryStore(directory)
        val item = ClipboardEntry(text = "một", capturedAt = ClipboardEpoch, sourceToken = "one")
        store.record(item, ClipboardEpoch)
        store.setPinned(true, item.id, ClipboardEpoch)
        store.updateOcp(item.id, "hai", "Tên", true, ClipboardEpoch)
        store.recordCopy(ClipboardEntry(text = "hai", capturedAt = ClipboardEpoch, sourceToken = "two"), ClipboardEpoch)
        val actual = ClipboardHistoryStore(directory).load(ClipboardEpoch).single()
        assertEquals(item.id, actual.id)
        assertEquals("Tên", actual.title)
        assertTrue(actual.isFavorite && actual.isPinned)
        store.removeOcp(setOf(actual.id), ClipboardEpoch)
        assertTrue(store.load(ClipboardEpoch).isEmpty())
    }
}
