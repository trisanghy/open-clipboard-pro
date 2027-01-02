package app.funput.funput

import android.app.Activity
import android.app.AlertDialog
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Looper
import android.text.InputType
import android.util.LruCache
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.*
import androidx.core.content.FileProvider
import app.funput.funput.ime.clipboard.model.ClipboardEntry
import app.funput.funput.ime.clipboard.persistence.ClipboardHistoryStore
import app.funput.funput.ime.settings.ClipboardSettings
import app.funput.funput.ocp.*
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.UUID
import java.util.concurrent.CompletableFuture
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import kotlin.math.roundToInt
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking

/** Explicit foreground sharing. Never monitors editor or overwrites the clipboard on receipt. */
class OcpTransferActivity : Activity() {
    companion object {
        private const val BG_COLOR = "#15171E"
        private const val CARD_COLOR = "#242833"
        private val SENSITIVE_REGEX = Regex(
            "(^\\s*\\d{4,8}\\s*$)|(ghp_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|sk-[A-Za-z0-9_-]{20,}|AIza[0-9A-Za-z_-]{20,}|AKIA[0-9A-Z]{16}|-----BEGIN [A-Z ]+PRIVATE KEY-----)"
        )
    }

    private val network = Executors.newSingleThreadExecutor()
    private val io = Executors.newSingleThreadExecutor()
    private val thumbCache = LruCache<String, Bitmap>(16)
    private val timeFmt = SimpleDateFormat("HH:mm:ss", Locale.US)
    private lateinit var trust: OcpTrust
    private lateinit var media: OcpMediaStore
    private lateinit var ip: EditText
    private lateinit var status: TextView
    private lateinit var list: ListView
    private lateinit var autoButton: TextView
    private val filesAdapter = FilesAdapter()
    private var files = emptyList<File>()
    @Volatile private var client: OcpLanClient? = null
    @Volatile private var lastReceivedText: String? = null
    private var pinWait: CompletableFuture<String?>? = null
    private var pinDialog: AlertDialog? = null
    private var started = false
    private var pendingAction: (() -> Unit)? = null
    private val prefs by lazy { getSharedPreferences("ocp_transfer", MODE_PRIVATE) }
    private var autoSync = false
    private var lastAutoText: String? = null
    private val clipboardListener = ClipboardManager.OnPrimaryClipChangedListener {
        if (!started || !autoSync) return@OnPrimaryClipChangedListener
        val cm = getSystemService(CLIPBOARD_SERVICE) as ClipboardManager
        val clip = runCatching { cm.primaryClip }.getOrNull() ?: return@OnPrimaryClipChangedListener
        if (clip.itemCount != 1 || clip.description.extras?.getBoolean("android.content.extra.IS_SENSITIVE") == true) return@OnPrimaryClipChangedListener
        val text = clip.getItemAt(0).text?.toString() ?: return@OnPrimaryClipChangedListener
        if (text.isEmpty() || text.length > 100_000 || text == lastAutoText || text == lastReceivedText) return@OnPrimaryClipChangedListener
        lastAutoText = text
        val c = client ?: return@OnPrimaryClipChangedListener
        val ok = runCatching { c.offer(OcpWire.encodeText(text)) }.getOrDefault(false)
        notice(if (ok) "Đã xếp hàng đồng bộ clipboard" else "Clipboard mới chưa được gửi (chưa kết nối/hàng đợi đầy)")
    }

    @Suppress("DEPRECATION")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val bgInt = Color.parseColor(BG_COLOR)
        window.statusBarColor = bgInt
        window.navigationBarColor = bgInt
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        trust = OcpTrust(this); media = OcpMediaStore(this)
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(bgInt)
            val p = dp(16); setPadding(p, p, p, p)
        }
        fun btn(label: String, click: () -> Unit) = TextView(this).apply {
            text = label; setTextColor(Color.parseColor("#F4F4F7")); setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            typeface = Typeface.DEFAULT_BOLD; gravity = Gravity.CENTER; minHeight = dp(42); setPadding(dp(10), dp(8), dp(10), dp(8))
            background = rounded(CARD_COLOR, 12); setOnClickListener { click() }
        }
        fun bar(vararg buttons: TextView) = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL; setPadding(0, dp(4), 0, dp(4))
            buttons.forEachIndexed { index, view -> val lp = LinearLayout.LayoutParams(0, -2, 1f); if (index > 0) lp.marginStart = dp(8); addView(view, lp) }
        }
        val header = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL }
        val icon = ImageView(this).apply { setImageDrawable(applicationInfo.loadIcon(packageManager)); setPadding(dp(7), dp(7), dp(7), dp(7)); background = rounded(CARD_COLOR, 14) }
        header.addView(icon, LinearLayout.LayoutParams(dp(48), dp(48)))
        val heading = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(dp(12), 0, 0, 0) }
        heading.addView(TextView(this).apply { text = "LAN và tệp"; setTextColor(Color.parseColor("#F4F4F7")); setTextSize(TypedValue.COMPLEX_UNIT_SP, 20f); typeface = Typeface.DEFAULT_BOLD })
        heading.addView(TextView(this).apply { text = "Kết nối bảo mật với Open Clipboard Pro"; setTextColor(Color.parseColor("#ADB1BF")); setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f) })
        header.addView(heading, LinearLayout.LayoutParams(0, -2, 1f)); root.addView(header)
        root.addView(TextView(this).apply { text = "Ghép đôi trong mạng nội bộ · không tự gửi lịch sử"; setTextColor(Color.parseColor("#ADB1BF")); setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f); setPadding(0, dp(14), 0, dp(6)) })
        ip = EditText(this).apply { hint = "Địa chỉ IP máy tính · 192.168.x.x"; setHintTextColor(Color.parseColor("#7F8798")); setTextColor(Color.parseColor("#F4F4F7")); setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f); isSingleLine = true; inputType = InputType.TYPE_CLASS_PHONE; background = rounded(CARD_COLOR, 13); setPadding(dp(14), 0, dp(14), 0) }
        root.addView(ip, LinearLayout.LayoutParams(-1, dp(48)))
        status = TextView(this).apply { text = "Chưa kết nối"; setTextColor(Color.parseColor("#ADB1BF")); setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f); setPadding(dp(4), dp(10), dp(4), dp(4)) }; root.addView(status)
        root.addView(bar(btn("Ghép đôi") { permitted { pair() } }, btn("Kết nối lại") { permitted { reconnect() } }))
        autoSync = prefs.getBoolean("auto_sync", false)
        autoButton = btn(autoLabel()) { autoSync = !autoSync; prefs.edit().putBoolean("auto_sync", autoSync).apply(); autoButton.text = autoLabel() }
        root.addView(autoButton)
        root.addView(bar(btn("Dừng") { stopLink("Đã dừng · xóa hàng đợi") }, btn("Quên máy") { forget() }))
        root.addView(bar(btn("Gửi chữ") { chooseText() }, btn("Nhập tệp/ảnh") { pick() }))
        root.addView(btn("Nhập clipboard hiện tại") { importClipboard() })
        root.addView(TextView(this).apply { text = "Tệp đã lưu · chạm để xem, copy, chia sẻ, gửi hoặc xóa"; setTextColor(Color.parseColor("#ADB1BF")); setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f); setPadding(dp(4), dp(10), 0, dp(4)) })
        list = ListView(this).apply {
            setBackgroundColor(Color.TRANSPARENT)
            divider = ColorDrawable(Color.TRANSPARENT)
            dividerHeight = dp(8)
            clipToPadding = false
            setPadding(0, dp(4), 0, dp(8))
            adapter = filesAdapter
        }
        root.addView(list, LinearLayout.LayoutParams(-1, 0, 1f))
        list.setOnItemClickListener { _, _, position, _ -> files.getOrNull(position)?.let(::fileActions) }
        setContentView(root)
        io.execute {
            val savedIp = runCatching { trust.load()?.also { it.secret.fill(0) }?.ip }.getOrNull()
            if (!savedIp.isNullOrBlank()) {
                runOnUiThread {
                    if (!isFinishing && !isDestroyed && ip.text.isNullOrBlank()) ip.setText(savedIp)
                }
            }
        }
    }

    override fun onStart() { super.onStart(); started = true; (getSystemService(CLIPBOARD_SERVICE) as ClipboardManager).addPrimaryClipChangedListener(clipboardListener); refresh() }
    override fun onStop() { (getSystemService(CLIPBOARD_SERVICE) as ClipboardManager).removePrimaryClipChangedListener(clipboardListener); started = false; pendingAction = null; stopLink("Đã dừng"); super.onStop() }
    override fun onDestroy() { network.shutdownNow(); io.shutdownNow(); thumbCache.evictAll(); super.onDestroy() }

    private fun notice(text: String) {
        if (isFinishing || isDestroyed) return
        val formatted = if (text.contains("ACK")) "$text · ${timeFmt.format(Date())}" else text
        if (Looper.myLooper() == Looper.getMainLooper()) {
            if (started) status.text = formatted
        } else {
            runOnUiThread { if (started && !isFinishing && !isDestroyed) status.text = formatted }
        }
    }

    private fun autoLabel() = if (autoSync) "Tự đồng bộ clipboard: BẬT (chỉ khi màn hình mở)" else "Tự đồng bộ clipboard: TẮT"
    private fun post(c: OcpLanClient, text: String) = runOnUiThread { if (started && client === c) notice(text) }
    private fun permitted(action: () -> Unit) {
        val permission = "android.permission.ACCESS_LOCAL_NETWORK"
        if (Build.VERSION.SDK_INT >= 37 && checkSelfPermission(permission) != PackageManager.PERMISSION_GRANTED) {
            pendingAction = action; requestPermissions(arrayOf(permission), 37)
        } else action()
    }
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != 37) return
        val action = pendingAction; pendingAction = null
        if (started && grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) action?.invoke()
        else notice("Chưa cấp quyền mạng cục bộ.")
    }
    private fun stopLink(message: String) {
        val old = client; client = null
        pinWait?.complete(null); pinWait = null; pinDialog?.dismiss(); pinDialog = null
        old?.close(); notice(message)
    }
    private fun newLink(): OcpLanClient { stopLink("Đang chuẩn bị…"); return OcpLanClient().also { client = it } }
    private fun pair() {
        val address = ip.text.toString().trim()
        if (runCatching { OcpWire.privateIp(address) }.isFailure) { notice("Cần IPv4 nội bộ hợp lệ."); return }
        AlertDialog.Builder(this).setTitle("Ghép đôi với máy tính?")
            .setMessage("Chỉ ghép với máy bạn tin cậy. Có thể nhận mục yêu thích từ máy đó. Android không tự gửi lịch sử. Ghép đôi mới thay khóa cũ.")
            .setNegativeButton("Hủy", null).setPositiveButton("Tiếp tục") { _, _ ->
                val c = newLink()
                network.execute {
                    try {
                        post(c, "Đang ghép đôi…")
                        val result = c.pair(address) { attempts, deadline -> prompt(c, attempts, deadline) }
                        try {
                            if (client !== c) return@execute
                            trust.save(address, result.trust)
                            if (result.favorites.isNotEmpty()) {
                                runCatching { saveTexts(OcpWire.decodeTexts(result.favorites, 4 * OcpWire.MIB), true) }
                                    .onFailure { post(c, "Không nhập được mục yêu thích") }
                            }
                            c.live(address, result.trust, { receive(c, it) }, { post(c, it) })
                        } finally { result.trust.fill(0) }
                    } catch (_: Exception) { c.close(); post(c, "Ghép đôi thất bại hoặc hết hạn. Thử lại.") }
                }
            }.show()
    }
    private fun prompt(c: OcpLanClient, attempts: Int, deadline: Long): String? {
        val future = CompletableFuture<String?>()
        runOnUiThread {
            if (!started || client !== c) { future.complete(null); return@runOnUiThread }
            pinWait = future
            val field = EditText(this).apply {
                inputType = InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_VARIATION_PASSWORD
                filters = arrayOf(android.text.InputFilter.LengthFilter(6)); isSingleLine = true
                importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO
            }
            pinDialog = AlertDialog.Builder(this).setTitle("PIN trên máy tính · còn " + attempts + " lượt")
                .setView(field).setNegativeButton("Hủy") { _, _ -> future.complete(null) }
                .setPositiveButton("Xác nhận") { _, _ -> future.complete(field.text.toString()) }
                .setOnCancelListener { future.complete(null) }.show()
        }
        return try { future.get((deadline - System.currentTimeMillis()).coerceAtLeast(1), TimeUnit.MILLISECONDS) }
        catch (_: Exception) { null }
        finally { runOnUiThread { if (pinWait === future) { pinDialog?.dismiss(); pinWait = null; pinDialog = null } } }
    }
    private fun reconnect() {
        val c = newLink()
        network.execute {
            try {
                val peer = trust.load() ?: throw IllegalStateException()
                try {
                    if (client !== c) return@execute
                    runOnUiThread { if (client === c) ip.setText(peer.ip) }
                    c.live(peer.ip, peer.secret, { receive(c, it) }, { post(c, it) })
                } finally { peer.secret.fill(0) }
            } catch (_: Exception) { c.close(); post(c, "Chưa có khóa hợp lệ. Hãy ghép đôi lại.") }
        }
    }
    private fun forget() {
        stopLink("Đã dừng")
        network.execute {
            val ok = runCatching { trust.forget() }.isSuccess
            runOnUiThread {
                if (ok) ip.setText("")
                notice(if (ok) "Đã quên máy. Xóa ghép đôi ở máy tính nữa." else "Không xóa được khóa.")
            }
        }
    }
    private fun history(): ClipboardHistoryStore {
        val p = runBlocking { ClipboardSettings(applicationContext).preferences.first() }
        check(p.enabled); return ClipboardHistoryStore.from(applicationContext, p.expiry)
    }
    private fun saveTexts(texts: List<String>, favorite: Boolean) {
        val store = history()
        for (text in texts.filter { it.length in 1..100_000 }) {
            val result = store.recordCopy(ClipboardEntry(text = text, sourceToken = "ocp-lan-" + UUID.randomUUID(), isFavorite = favorite))
            check(result.any { it.text == text })
        }
    }
    private fun receive(c: OcpLanClient, packet: ByteArray): Boolean {
        if (client !== c) return false
        try {
            if (OcpWire.isMedia(packet)) {
                media.save(OcpWire.decodeMedia(packet)); post(c, "Đã lưu tệp từ LAN"); runOnUiThread { refresh() }
            } else {
                val texts = OcpWire.decodeTexts(packet, OcpWire.MIB)
                if (texts.size != 1 || texts[0].length > 100_000) { post(c, "Bỏ qua văn bản vượt giới hạn Android"); return true }
                lastReceivedText = texts[0]
                saveTexts(texts, false); post(c, "Đã lưu chữ từ LAN; không ghi đè clipboard")
            }
            return true
        } catch (_: Exception) { post(c, "Không lưu được dữ liệu LAN · kiểm tra dung lượng/lịch sử"); return false }
    }
    private fun chooseText() {
        val c = client ?: run { notice("Kết nối LAN trước."); return }
        io.execute {
            val result = runCatching { history().load() }
            runOnUiThread {
                if (!started || client !== c) return@runOnUiThread
                val items = result.getOrNull().orEmpty()
                if (items.isEmpty()) { notice("Không có lịch sử chữ hoặc lịch sử bị tắt."); return@runOnUiThread }
                AlertDialog.Builder(this).setTitle("Chọn văn bản để gửi")
                    .setItems(items.map { it.title.ifEmpty { it.text }.take(100) }.toTypedArray()) { _, index ->
                        val payload = items[index].text
                        val warn = if (SENSITIVE_REGEX.containsMatchIn(payload)) {
                            "Cảnh báo: nội dung giống mã OTP hoặc khóa API. Vẫn gửi đến máy tính đã ghép?"
                        } else "Gửi nội dung này đến máy tính đã ghép?"
                        AlertDialog.Builder(this).setMessage(warn)
                            .setNegativeButton("Hủy", null).setPositiveButton("Gửi") { _, _ ->
                                val ok = runCatching { c.offer(OcpWire.encodeText(payload)) }.getOrDefault(false)
                                notice(if (ok) "Đã xếp hàng gửi" else "Không thể xếp hàng gửi")
                            }.show()
                    }.show()
            }
        }
    }
    private fun pick() { startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply { type = "*/*"; addCategory(Intent.CATEGORY_OPENABLE) }, 20) }
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != 20 || resultCode != RESULT_OK) return
        val uri = data?.data ?: return
        importUri(uri)
    }
    private fun importClipboard() {
        val cm = getSystemService(CLIPBOARD_SERVICE) as ClipboardManager
        val clip = runCatching { cm.primaryClip }.getOrNull()
        if (clip == null || clip.itemCount != 1) { notice("Không có nội dung đơn lẻ có thể nhập."); return }
        if (clip.description.extras?.getBoolean("android.content.extra.IS_SENSITIVE") == true) {
            notice("Không nhập clipboard được đánh dấu nhạy cảm."); return
        }
        val item = clip.getItemAt(0)
        val source = item.uri
        if (source != null && source.scheme == "content") { importUri(source); return }
        val text = item.text?.toString()
        if (text.isNullOrEmpty() || text.length > 100_000) { notice("Nội dung không hỗ trợ hoặc quá dài."); return }
        io.execute {
            val ok = runCatching { saveTexts(listOf(text), false) }.isSuccess
            runOnUiThread { notice(if (ok) "Đã nhập văn bản" else "Không lưu được văn bản") }
        }
    }
    private fun importUri(uri: Uri) {
        if (uri.scheme != "content") { notice("Chỉ hỗ trợ URI nội dung Android."); return }
        io.execute {
            val ok = runCatching {
                media.importUri(contentResolver, uri)
            }.isSuccess
            runOnUiThread { notice(if (ok) "Đã lưu tệp" else "Không đọc được hoặc vượt 5 MiB / quota"); refresh() }
        }
    }

    private fun formatSize(bytes: Long): String = when {
        bytes < 1024L -> "$bytes B"
        bytes < 1024L * 1024L -> String.format(Locale.US, "%.1f KB", bytes / 1024.0)
        else -> String.format(Locale.US, "%.2f MB", bytes / (1024.0 * 1024.0))
    }

    private class FileRowHolder(val thumb: ImageView, val label: TextView)

    private inner class FilesAdapter : BaseAdapter() {
        override fun getCount() = files.size
        override fun getItem(position: Int) = files[position]
        override fun getItemId(position: Int) = position.toLong()
        override fun getView(position: Int, convertView: View?, parent: ViewGroup?): View {
            val holder: FileRowHolder
            val row: LinearLayout
            if (convertView is LinearLayout && convertView.tag is FileRowHolder) {
                row = convertView
                holder = convertView.tag as FileRowHolder
            } else {
                val thumb = ImageView(this@OcpTransferActivity).apply {
                    scaleType = ImageView.ScaleType.CENTER_CROP
                    background = rounded(BG_COLOR, 8)
                }
                val label = TextView(this@OcpTransferActivity).apply {
                    setTextColor(Color.parseColor("#F4F4F7"))
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
                    setPadding(dp(10), 0, 0, 0)
                }
                row = LinearLayout(this@OcpTransferActivity).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                    setPadding(dp(12), dp(10), dp(12), dp(10))
                    background = rounded(CARD_COLOR, 13)
                    addView(thumb, LinearLayout.LayoutParams(dp(40), dp(40)))
                    addView(label, LinearLayout.LayoutParams(0, -2, 1f))
                }
                holder = FileRowHolder(thumb, label)
                row.tag = holder
            }
            val file = files[position]
            holder.label.text = "${file.name}\n${formatSize(file.length())}"
            val key = file.absolutePath
            holder.thumb.tag = key
            if (mime(file).startsWith("image/")) {
                val cached = thumbCache.get(key)
                if (cached != null) {
                    holder.thumb.setImageBitmap(cached)
                    holder.thumb.visibility = View.VISIBLE
                } else {
                    holder.thumb.setImageDrawable(null)
                    holder.thumb.visibility = View.VISIBLE
                    io.execute {
                        val bmp = decodeThumb(file)
                        if (bmp != null) {
                            thumbCache.put(key, bmp)
                            runOnUiThread {
                                if (!isDestroyed && holder.thumb.tag == key) holder.thumb.setImageBitmap(bmp)
                            }
                        }
                    }
                }
            } else {
                holder.thumb.setImageDrawable(null)
                holder.thumb.visibility = View.GONE
            }
            return row
        }
    }

    private fun decodeThumb(file: File): Bitmap? = runCatching {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(file.path, bounds)
        if (bounds.outWidth !in 1..8192 || bounds.outHeight !in 1..8192) return@runCatching null
        if (bounds.outWidth.toLong() * bounds.outHeight > 16_000_000L) return@runCatching null
        var sample = 1
        while (bounds.outWidth / sample > 160 || bounds.outHeight / sample > 160) sample *= 2
        BitmapFactory.decodeFile(file.path, BitmapFactory.Options().apply { inSampleSize = sample })
    }.getOrNull()

    private fun refresh() {
        if (!started) return
        io.execute {
            val snapshot = media.list()
            runOnUiThread {
                if (!started || isDestroyed) return@runOnUiThread
                files = snapshot
                filesAdapter.notifyDataSetChanged()
            }
        }
    }
    private fun fileActions(file: File) {
        AlertDialog.Builder(this).setTitle(file.name).setItems(arrayOf("Xem ảnh / mở tệp", "Copy tệp", "Chia sẻ", "Gửi qua LAN", "Xóa")) { _, n ->
            when (n) {
                0 -> openFile(file)
                1 -> copyFile(file)
                2 -> shareFile(file)
                3 -> sendFile(file)
                4 -> AlertDialog.Builder(this).setMessage("Xóa tệp đã lưu?").setNegativeButton("Hủy", null)
                    .setPositiveButton("Xóa") { _, _ ->
                        thumbCache.remove(file.absolutePath)
                        runCatching { revokeUriPermission(uri(file), Intent.FLAG_GRANT_READ_URI_PERMISSION) }
                        io.execute { val ok = media.remove(file); runOnUiThread { notice(if (ok) "Đã xóa" else "Không xóa được"); refresh() } }
                    }.show()
            }
        }.show()
    }
    private fun uri(file: File): Uri = FileProvider.getUriForFile(this, packageName + ".ocp.files", file)
    private fun mime(file: File): String = android.webkit.MimeTypeMap.getSingleton()
        .getMimeTypeFromExtension(file.extension.lowercase(Locale.ROOT)) ?: "application/octet-stream"
    private fun openFile(file: File) {
        if (mime(file).startsWith("image/")) {
            io.execute {
                val bitmap = runCatching {
                    val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }; BitmapFactory.decodeFile(file.path, bounds)
                    require(bounds.outWidth in 1..8192 && bounds.outHeight in 1..8192 && bounds.outWidth.toLong() * bounds.outHeight <= 16_000_000)
                    var sample = 1; while (bounds.outWidth / sample > 1000 || bounds.outHeight / sample > 1000) sample *= 2
                    BitmapFactory.decodeFile(file.path, BitmapFactory.Options().apply { inSampleSize = sample })
                }.getOrNull()
                runOnUiThread {
                    if (!started) return@runOnUiThread
                    if (bitmap == null) notice("Không xem trước được ảnh") else AlertDialog.Builder(this).setTitle(file.name)
                        .setView(ImageView(this).apply { setImageBitmap(bitmap); adjustViewBounds = true }).setPositiveButton("Đóng", null).show()
                }
            }; return
        }
        runCatching { startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(uri(file), mime(file)).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)) }
            .onFailure { notice("Không có ứng dụng mở loại tệp này.") }
    }
    private fun copyFile(file: File) {
        runCatching { (getSystemService(CLIPBOARD_SERVICE) as ClipboardManager).setPrimaryClip(ClipData.newUri(contentResolver, file.name, uri(file))) }
            .onSuccess { notice("Đã copy URI tệp; ứng dụng đích phải hỗ trợ.") }.onFailure { notice("Không copy được tệp.") }
    }
    private fun shareFile(file: File) {
        runCatching {
            val u = uri(file); startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).apply {
                type = mime(file); putExtra(Intent.EXTRA_STREAM, u); clipData = ClipData.newUri(contentResolver, file.name, u)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }, "Chia sẻ"))
        }.onFailure { notice("Không chia sẻ được.") }
    }
    private fun sendFile(file: File) {
        val c = client ?: run { notice("Kết nối LAN trước."); return }
        AlertDialog.Builder(this).setMessage("Gửi " + file.name + " đến máy đã ghép?")
            .setNegativeButton("Hủy", null).setPositiveButton("Gửi") { _, _ ->
                io.execute {
                    val ok = runCatching {
                        val bytes = file.inputStream().use { OcpMediaStore.readBounded(it, 5 * OcpWire.MIB) }
                        c.offer(OcpWire.encodeMedia(OcpWire.Media(file.name, bytes, OcpWire.validPng(bytes))))
                    }.getOrDefault(false)
                    post(c, if (ok) "Đã xếp hàng gửi" else "Tệp quá lớn hoặc hàng đợi đầy")
                }
            }.show()
    }
    private fun dp(value: Int): Int = (value * resources.displayMetrics.density).roundToInt()
    private fun rounded(color: String, radius: Int) = GradientDrawable().apply { setColor(Color.parseColor(color)); cornerRadius = dp(radius).toFloat() }
}
