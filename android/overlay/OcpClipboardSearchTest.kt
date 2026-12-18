package app.funput.funput.ime.clipboard.model

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class OcpClipboardSearchTest {
    @Test fun vietnamese() {
        assertTrue(OcpClipboardSearch.matches("Đồng bộ dữ liệu", "", "dong bo"))
        assertTrue(OcpClipboardSearch.matches("Nội dung", "Báo giá", "bao gia"))
        assertTrue(OcpClipboardSearch.matches("clipboard", "", "clibpoard"))
        assertFalse(OcpClipboardSearch.matches("clipboard", "", "banana"))
    }
}
