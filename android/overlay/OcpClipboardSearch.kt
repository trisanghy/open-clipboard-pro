package app.funput.funput.ime.clipboard.model

import java.text.Normalizer
import java.util.Locale

object OcpClipboardSearch {
    fun normalize(s: String): String = Normalizer.normalize(s.lowercase(Locale.ROOT), Normalizer.Form.NFD)
        .replace(Regex("\\p{M}+"), "").replace('đ', 'd')

    fun matches(text: String, title: String, query: String): Boolean {
        val q = normalize(query.trim())
        if (q.isEmpty()) return true
        val haystack = normalize(title + " " + text)
        if (haystack.contains(q)) return true
        if (q.length !in 3..32 || q.any { it.isWhitespace() }) return false
        return Regex("[\\p{L}\\p{N}]+").findAll(haystack).any {
            val word = it.value
            if (word.length !in (q.length - 1)..(q.length + 1)) false
            else withinOne(word, q)
        }
    }

    private fun withinOne(a: String, b: String): Boolean {
        if (a == b) return true
        if (a.length == b.length) {
            val diffs = a.indices.filter { a[it] != b[it] }
            return diffs.size == 1 || (diffs.size == 2 && diffs[1] == diffs[0] + 1 &&
                a[diffs[0]] == b[diffs[1]] && a[diffs[1]] == b[diffs[0]])
        }
        val short = if (a.length < b.length) a else b
        val long = if (a.length < b.length) b else a
        return long.length == short.length + 1 && long.indices.any { long.removeRange(it, it + 1) == short }
    }
}
