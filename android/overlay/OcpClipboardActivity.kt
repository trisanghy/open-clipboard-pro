package app.funput.funput

import android.app.Activity
import android.app.AlertDialog
import android.content.ClipData
import android.content.ClipboardManager
import android.os.Bundle
import android.text.Editable
import android.text.TextWatcher
import android.view.ViewGroup
import android.widget.*
import app.funput.funput.ime.clipboard.model.ClipboardEntry
import app.funput.funput.ime.clipboard.model.OcpClipboardSearch
import app.funput.funput.ime.clipboard.persistence.ClipboardHistoryStore
import app.funput.funput.ime.settings.ClipboardSettings
import java.util.UUID
import java.util.concurrent.Executors
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.flow.first

/** Local-only manager. Shares the existing Funput clipboard store, never reads editor keystrokes. */
class OcpClipboardActivity : Activity() {
    private val worker = Executors.newSingleThreadExecutor()
    private lateinit var rows: ListView
    private lateinit var search: EditText
    private lateinit var status: TextView
    private lateinit var selectButton: Button
    private var items = emptyList<ClipboardEntry>()
    private var visible = emptyList<ClipboardEntry>()
    private var filter = 0
    private var selecting = false
    private val selected = linkedSetOf<UUID>()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(android.view.WindowManager.LayoutParams.FLAG_SECURE)
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            val p = (12 * resources.displayMetrics.density).toInt()
            setPadding(p, p, p, p)
        }
        fun button(label: String, click: () -> Unit) = Button(this).apply {
            text = label
            setOnClickListener { click() }
        }
        fun bar(vararg buttons: Button) = LinearLayout(this).apply {
            buttons.forEach { addView(it, LinearLayout.LayoutParams(0, -2, 1f)) }
        }
        root.addView(TextView(this).apply { text = "OCP Clipboard • 0.2.0"; textSize = 22f })
        root.addView(TextView(this).apply { text = "Lịch sử cục bộ • Bộ gõ Funput (MIT)" })
        search = EditText(this).apply { hint = "Tìm không dấu / gần đúng"; isSingleLine = true }
        root.addView(search)
        root.addView(bar(button("Tất cả") { filter = 0; render() },
            button("Ghim") { filter = 1; render() }, button("Yêu thích") { filter = 2; render() }))
        selectButton = button("Chọn nhiều") {
            selecting = !selecting; selected.clear(); render()
        }
        root.addView(bar(selectButton, button("Chọn hết") {
            selecting = true; selected.addAll(visible.map { it.id }); render()
        }, button("Bỏ chọn") { selected.clear(); render() }))
        root.addView(bar(button("Copy gộp") {
            val text = items.filter { it.id in selected }.joinToString("\n") { it.text }
            if (text.isNotEmpty() && text.length <= 100_000) copy(text)
            else toast("Chọn nội dung (tối đa 100.000 ký tự)")
        }, button("Xóa chọn") {
            val ids = selected.toSet()
            if (ids.isNotEmpty()) AlertDialog.Builder(this).setMessage("Xóa ${ids.size} mục đã chọn?")
                .setNegativeButton("Hủy", null).setPositiveButton("Xóa") { _, _ ->
                    selected.clear(); load { it.removeOcp(ids) }
                }.show()
        }, button("Đóng") { finish() }))
        status = TextView(this)
        root.addView(status)
        rows = ListView(this)
        root.addView(rows, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f))
        rows.setOnItemClickListener { _, _, position, _ ->
            val entry = visible.getOrNull(position) ?: return@setOnItemClickListener
            if (selecting) {
                if (!selected.add(entry.id)) selected.remove(entry.id)
                render()
            } else actions(entry)
        }
        search.addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) = Unit
            override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) = render()
            override fun afterTextChanged(s: Editable?) = Unit
        })
        setContentView(root)
        render()
    }

    override fun onResume() { super.onResume(); load() }
    override fun onDestroy() { worker.shutdownNow(); super.onDestroy() }

    private fun load(action: (ClipboardHistoryStore) -> List<ClipboardEntry> = { it.load() }) {
        worker.execute {
            val result = runCatching {
                val prefs = runBlocking { ClipboardSettings(applicationContext).preferences.first() }
                action(ClipboardHistoryStore.from(applicationContext, prefs.expiry))
            }
            runOnUiThread {
                if (isFinishing || isDestroyed) return@runOnUiThread
                result.onSuccess {
                    items = it.sortedWith(compareByDescending<ClipboardEntry> { item -> item.isPinned }
                        .thenByDescending { item -> item.capturedAt })
                    selected.retainAll(items.map { item -> item.id }.toSet())
                    render()
                }.onFailure { toast("Không đọc được lịch sử") }
            }
        }
    }

    private fun render() {
        if (!::rows.isInitialized) return
        visible = items.filter {
            (filter == 0 || filter == 1 && it.isPinned || filter == 2 && it.isFavorite) &&
                OcpClipboardSearch.matches(it.text, it.title, search.text.toString())
        }
        selectButton.text = if (selecting) "Thoát chọn" else "Chọn nhiều"
        status.text = "${visible.size}/${items.size} mục • ${selected.size} đã chọn"
        val labels = visible.map {
            (if (it.id in selected) "☑ " else if (selecting) "☐ " else "") +
                (if (it.isPinned) "📌 " else "") + (if (it.isFavorite) "★ " else "") +
                (if (it.title.isNotEmpty()) it.title + "\n" else "") +
                it.text.take(240) + "\n" + it.capturedAt.toString().replace("T", " ").take(19) + " UTC"
        }
        rows.adapter = ArrayAdapter(this, android.R.layout.simple_list_item_1, labels)
    }

    private fun actions(entry: ClipboardEntry) {
        val labels = arrayOf("Copy", "Xem đầy đủ", "Sửa / đổi tên",
            if (entry.isPinned) "Bỏ ghim" else "Ghim",
            if (entry.isFavorite) "Bỏ yêu thích" else "Yêu thích", "Xóa")
        AlertDialog.Builder(this).setTitle(entry.title.ifEmpty { "Nội dung clipboard" })
            .setItems(labels) { _, which ->
                when (which) {
                    0 -> copy(entry.text)
                    1 -> AlertDialog.Builder(this).setMessage(entry.text).setPositiveButton("Đóng", null).show()
                    2 -> edit(entry)
                    3 -> load { it.setPinned(!entry.isPinned, entry.id) }
                    4 -> load { it.updateOcp(entry.id, entry.text, entry.title, !entry.isFavorite) }
                    5 -> AlertDialog.Builder(this).setMessage("Xóa mục này?").setNegativeButton("Hủy", null)
                        .setPositiveButton("Xóa") { _, _ -> load { it.remove(entry.id) } }.show()
                }
            }.show()
    }

    private fun edit(entry: ClipboardEntry) {
        val title = EditText(this).apply { hint = "Tên mục"; setText(entry.title); isSingleLine = true }
        val text = EditText(this).apply { setText(entry.text); minLines = 3 }
        val form = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; addView(title); addView(text) }
        AlertDialog.Builder(this).setTitle("Sửa nội dung").setView(form)
            .setNegativeButton("Hủy", null).setPositiveButton("Lưu") { _, _ ->
                val value = text.text.toString()
                val name = title.text.toString()
                if (value.isEmpty() || value.length > 100_000 || name.length > 120 ||
                    items.any { it.id != entry.id && it.text == value }) toast("Nội dung trùng, rỗng hoặc quá dài")
                else load { it.updateOcp(entry.id, value, name, entry.isFavorite) }
            }.show()
    }

    private fun copy(text: String) {
        (getSystemService(CLIPBOARD_SERVICE) as ClipboardManager).setPrimaryClip(ClipData.newPlainText("OCP", text))
        toast("Đã sao chép")
    }

    private fun toast(message: String) = Toast.makeText(this, message, Toast.LENGTH_SHORT).show()
}
