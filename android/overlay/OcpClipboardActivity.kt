package app.funput.funput

import android.app.Activity
import android.app.AlertDialog
import android.app.DownloadManager
import android.content.BroadcastReceiver
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ColorFilter
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.Drawable
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Bundle
import android.os.Environment
import android.provider.Settings
import android.text.Editable
import android.text.TextWatcher
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.*
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import app.funput.funput.ime.clipboard.model.ClipboardEntry
import app.funput.funput.ime.clipboard.model.OcpClipboardSearch
import app.funput.funput.ime.clipboard.persistence.ClipboardHistoryStore
import app.funput.funput.ime.settings.ClipboardSettings
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.UUID
import java.util.concurrent.Executors
import kotlin.math.roundToInt
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import org.json.JSONArray
import org.json.JSONObject

/** Local-only manager. Shares the existing Funput clipboard store, never reads editor keystrokes. */
class OcpClipboardActivity : Activity() {
    companion object {
        private const val RELEASE_API = "https://api.github.com/repos/trisanghy/open-clipboard-pro/releases?per_page=20"
        private const val APK_MIME = "application/vnd.android.package-archive"
        private const val BG_COLOR = "#11141C"
        private const val CARD_COLOR = "#181C26"
        private const val BORDER_COLOR = "#2A3142"
        private const val SELECTED_COLOR = "#2D2842"
        private const val GOLD_COLOR = "#E2C275"
        private const val VIOLET_COLOR = "#A792FF"
        private const val AUTO_UPDATE_INTERVAL_MS = 24L * 60L * 60L * 1000L
        private val RETENTION_OPTIONS = intArrayOf(50, 100, 200, 500, 1000, 0)
        private val SENSITIVE_REGEX = Regex(
            "(^\\s*\\d{4,8}\\s*$)|(ghp_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|sk-[A-Za-z0-9_-]{20,}|AIza[0-9A-Za-z_-]{20,}|AKIA[0-9A-Z]{16}|-----BEGIN [A-Z ]+PRIVATE KEY-----)"
        )
        private val URL_REGEX = Regex("https?://\\S+", RegexOption.IGNORE_CASE)
    }

    private val worker = Executors.newSingleThreadExecutor()
    private lateinit var rows: ListView
    private lateinit var search: EditText
    private lateinit var status: TextView
    private lateinit var selectButton: TextView
    private lateinit var selectActionsBar: LinearLayout
    private val filterButtons = mutableListOf<TextView>()
    private val historyAdapter = HistoryAdapter()
    private var items = emptyList<ClipboardEntry>()
    private var visible = emptyList<ClipboardEntry>()
    private var filter = 0
    private var selecting = false
    private val selected = linkedSetOf<UUID>()
    private val queue = mutableListOf<UUID>()
    private val installedVersionName by lazy {
        packageManager.getPackageInfo(packageName, 0).versionName.orEmpty()
    }
    private val installedVersionCode by lazy {
        val info = packageManager.getPackageInfo(packageName, 0)
        if (android.os.Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong()
    }
    private val queuePrefs by lazy { getSharedPreferences("ocp_queue", MODE_PRIVATE) }
    private val savedQueuesPrefs by lazy { getSharedPreferences("ocp_queues_saved", MODE_PRIVATE) }
    private val settingsPrefs by lazy { getSharedPreferences("ocp_settings", MODE_PRIVATE) }
    private val updatePrefs by lazy { getSharedPreferences("ocp_update", MODE_PRIVATE) }
    private var maxHistoryItems = 200
    private var autoUpdateCheck = true
    private var autoMcpEnabled = false
    private var autoMcpTag = "@g"
    private var updateDownloadId = -1L

    private val downloadReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.getLongExtra(DownloadManager.EXTRA_DOWNLOAD_ID, -1L) != updateDownloadId) return
            val manager = getSystemService(DOWNLOAD_SERVICE) as DownloadManager
            val ok = manager.query(DownloadManager.Query().setFilterById(updateDownloadId)).use { cursor ->
                if (!cursor.moveToFirst()) return@use false
                cursor.getInt(cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS)) == DownloadManager.STATUS_SUCCESSFUL
            }
            updateDownloadId = -1L
            updatePrefs.edit().remove("download_id").apply()
            if (!ok) {
                toast("Tải bản cập nhật thất bại")
                return
            }
            installDownloadedUpdate()
        }
    }

    @Suppress("DEPRECATION")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val bgInt = Color.parseColor(BG_COLOR)
        window.statusBarColor = bgInt
        window.navigationBarColor = bgInt
        updateDownloadId = updatePrefs.getLong("download_id", -1L)
        maxHistoryItems = settingsPrefs.getInt("max_items", 200)
        autoUpdateCheck = settingsPrefs.getBoolean("auto_update_check", true)
        autoMcpEnabled = settingsPrefs.getBoolean("auto_mcp_enabled", false)
        autoMcpTag = settingsPrefs.getString("auto_mcp_tag", "@g").orEmpty().trim().ifEmpty { "@g" }
        queue.addAll(queuePrefs.getString("ids", "").orEmpty().split(",").mapNotNull { runCatching { UUID.fromString(it) }.getOrNull() }.distinct().take(50))

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(bgInt)
            setOnApplyWindowInsetsListener { v, insets ->
                val top: Int
                val bottom: Int
                if (android.os.Build.VERSION.SDK_INT >= 30) {
                    val bars = insets.getInsets(
                        android.view.WindowInsets.Type.systemBars() or
                            android.view.WindowInsets.Type.displayCutout()
                    )
                    top = bars.top
                    bottom = bars.bottom
                } else {
                    @Suppress("DEPRECATION")
                    top = insets.systemWindowInsetTop
                    @Suppress("DEPRECATION")
                    bottom = insets.systemWindowInsetBottom
                }
                v.setPadding(0, top, 0, bottom)
                insets
            }
        }
        val content = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            val p = dp(16)
            setPadding(p, dp(12), p, dp(6))
        }
        root.addView(content, LinearLayout.LayoutParams(-1, 0, 1f))
        fun pill(label: String, strokeColor: String = BORDER_COLOR, bgColor: String = CARD_COLOR, textColor: String = "#F3F4F8", click: () -> Unit) = TextView(this).apply {
            text = label
            setTextColor(Color.parseColor(textColor))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f)
            typeface = Typeface.create("sans", Typeface.BOLD)
            gravity = Gravity.CENTER
            minHeight = dp(38)
            setPadding(dp(12), dp(7), dp(12), dp(7))
            background = cardDrawable(bgColor, 12, strokeColor)
            isClickable = true
            setOnClickListener { click() }
        }
        fun bar(vararg buttons: View) = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setPadding(0, dp(3), 0, dp(3))
            buttons.forEachIndexed { index, view ->
                val lp = LinearLayout.LayoutParams(0, -2, 1f)
                if (index > 0) lp.marginStart = dp(8)
                addView(view, lp)
            }
        }
        val header = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, 0, 0, dp(10))
        }
        val appIcon = ImageView(this).apply {
            setImageDrawable(applicationInfo.loadIcon(packageManager))
            setPadding(dp(6), dp(6), dp(6), dp(6))
            background = cardDrawable(CARD_COLOR, 14, BORDER_COLOR)
            contentDescription = "OCP Keyboard"
        }
        header.addView(appIcon, LinearLayout.LayoutParams(dp(44), dp(44)))
        val title = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(dp(12), 0, 0, 0) }
        title.addView(TextView(this).apply { text = "OCP Keyboard"; setTextColor(Color.parseColor("#F3F4F8")); setTextSize(TypedValue.COMPLEX_UNIT_SP, 18f); typeface = Typeface.DEFAULT_BOLD })
        title.addView(TextView(this).apply { text = "Quản lý clipboard  ·  v$installedVersionName"; setTextColor(Color.parseColor("#98A0B3")); setTextSize(TypedValue.COMPLEX_UNIT_SP, 11.5f) })
        header.addView(title, LinearLayout.LayoutParams(0, -2, 1f))
        val verBadge = TextView(this).apply {
            text = "v$installedVersionName"
            setTextColor(Color.parseColor(GOLD_COLOR))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f)
            typeface = Typeface.DEFAULT_BOLD
            setPadding(dp(9), dp(4), dp(9), dp(4))
            background = rounded("#24E2C275", 99)
        }
        header.addView(verBadge, LinearLayout.LayoutParams(-2, -2).apply { marginEnd = dp(8) })
        val settingsBtn = ImageView(this).apply {
            setImageDrawable(OcpIconDrawable(IconKind.SETTINGS, Color.parseColor("#F3F4F8")))
            scaleType = ImageView.ScaleType.CENTER_INSIDE
            setPadding(dp(10), dp(10), dp(10), dp(10))
            background = cardDrawable(CARD_COLOR, 12, BORDER_COLOR)
            contentDescription = "Cài đặt"
            isClickable = true
            isFocusable = true
            setOnClickListener { settings() }
        }
        header.addView(settingsBtn, LinearLayout.LayoutParams(dp(42), dp(42)))
        content.addView(header)

        search = EditText(this).apply {
            hint = "Tìm nội dung clipboard…"
            setHintTextColor(Color.parseColor("#687085"))
            setTextColor(Color.parseColor("#F3F4F8"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13.5f)
            isSingleLine = true
            background = cardDrawable(CARD_COLOR, 14, BORDER_COLOR)
            setPadding(dp(14), 0, dp(14), 0)
            compoundDrawablePadding = dp(8)
            setCompoundDrawablesWithIntrinsicBounds(android.R.drawable.ic_menu_search, 0, 0, 0)
        }
        val searchLp = LinearLayout.LayoutParams(-1, dp(44)); searchLp.bottomMargin = dp(8); content.addView(search, searchLp)
        val fNames = arrayOf("Tất cả", "Ghim", "Yêu thích", "URL", "Code", "Ghi chú")
        val fScroll = HorizontalScrollView(this).apply { isHorizontalScrollBarEnabled = false }
        val fRow = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL; setPadding(0, dp(4), 0, dp(4)) }
        fNames.forEachIndexed { idx, label ->
            val chip = pill(label) { filter = idx; render() }.apply {
                minHeight = dp(32)
                setPadding(dp(14), dp(6), dp(14), dp(6))
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            }
            filterButtons.add(chip)
            val lp = LinearLayout.LayoutParams(-2, -2)
            if (idx > 0) lp.marginStart = dp(7)
            fRow.addView(chip, lp)
        }
        fScroll.addView(fRow)
        content.addView(fScroll)

        selectButton = pill("Chọn nhiều") {
            selecting = !selecting; selected.clear(); render()
        }.apply {
            minHeight = dp(30)
            setPadding(dp(11), dp(5), dp(11), dp(5))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11.5f)
        }
        val addNoteBtn = pill("+ Ghi chú", "#44E2C275", "#1DE2C275", GOLD_COLOR) { addNote() }.apply {
            minHeight = dp(30)
            setPadding(dp(11), dp(5), dp(11), dp(5))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11.5f)
        }
        val statusRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(2), dp(6), dp(2), dp(4))
        }
        status = TextView(this).apply {
            setTextColor(Color.parseColor("#98A0B3"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11.5f)
        }
        statusRow.addView(status, LinearLayout.LayoutParams(0, -2, 1f))
        statusRow.addView(addNoteBtn, LinearLayout.LayoutParams(-2, -2).apply { marginEnd = dp(6) })
        statusRow.addView(selectButton, LinearLayout.LayoutParams(-2, -2))
        content.addView(statusRow)

        selectActionsBar = bar(
            pill("Chọn hết") { selecting = true; selected.addAll(visible.map { it.id }); render() },
            pill("Copy gộp", "#44A792FF", "#1DA792FF", VIOLET_COLOR) {
                val text = items.filter { it.id in selected }.joinToString("\n") { it.text }
                if (text.isNotEmpty() && text.length <= 100_000) copy(text)
                else toast("Chọn nội dung (tối đa 100.000 ký tự)")
            },
            pill("Xóa chọn", "#44F87171", "#1DF87171", "#F87171") {
                val ids = selected.toSet()
                if (ids.isNotEmpty()) AlertDialog.Builder(this).setMessage("Xóa ${ids.size} mục đã chọn?")
                    .setNegativeButton("Hủy", null).setPositiveButton("Xóa") { _, _ ->
                        selected.clear(); load { it.removeOcp(ids) }
                    }.show()
            }
        ).apply { visibility = View.GONE }
        content.addView(selectActionsBar)
        rows = ListView(this).apply {
            setBackgroundColor(Color.TRANSPARENT)
            divider = ColorDrawable(Color.TRANSPARENT)
            dividerHeight = dp(8)
            setPadding(0, dp(4), 0, dp(8))
            clipToPadding = false
            adapter = historyAdapter
        }
        content.addView(rows, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f))

        // Bottom navigation bar matching ocp_ui_demo.html
        val navDivider = View(this).apply { setBackgroundColor(Color.parseColor(BORDER_COLOR)) }
        root.addView(navDivider, LinearLayout.LayoutParams(-1, dp(1)))
        val bottomNav = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setBackgroundColor(Color.parseColor("#141721"))
            setPadding(dp(6), dp(8), dp(6), dp(10))
        }
        fun navTab(icon: IconKind, label: String, active: Boolean, onClick: () -> Unit): LinearLayout {
            val tint = Color.parseColor(if (active) VIOLET_COLOR else "#687085")
            return LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                gravity = Gravity.CENTER
                isClickable = true
                isFocusable = true
                setPadding(dp(4), dp(4), dp(4), dp(2))
                setOnClickListener { onClick() }
                addView(ImageView(this@OcpClipboardActivity).apply {
                    setImageDrawable(OcpIconDrawable(icon, tint))
                    scaleType = ImageView.ScaleType.CENTER_INSIDE
                }, LinearLayout.LayoutParams(dp(22), dp(22)))
                addView(TextView(this@OcpClipboardActivity).apply {
                    text = label
                    setTextColor(tint)
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, 10.5f)
                    typeface = if (active) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
                    setPadding(0, dp(3), 0, 0)
                    maxLines = 1
                })
            }
        }
        bottomNav.addView(navTab(IconKind.CLIPBOARD, "Clipboard", true) {}, LinearLayout.LayoutParams(0, -2, 1f))
        bottomNav.addView(navTab(IconKind.QUEUE, "Hàng đợi", false) { queueMenu() }, LinearLayout.LayoutParams(0, -2, 1f))
        bottomNav.addView(navTab(IconKind.LAN, "LAN / Tệp", false) { startActivity(Intent(this, OcpTransferActivity::class.java)) }, LinearLayout.LayoutParams(0, -2, 1f))
        bottomNav.addView(navTab(IconKind.SETTINGS, "Cài đặt", false) { settings() }, LinearLayout.LayoutParams(0, -2, 1f))
        root.addView(bottomNav, LinearLayout.LayoutParams(-1, -2))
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
        ContextCompat.registerReceiver(this, downloadReceiver,
            IntentFilter(DownloadManager.ACTION_DOWNLOAD_COMPLETE), ContextCompat.RECEIVER_NOT_EXPORTED)
        setContentView(root)
        render()
        maybeAutoCheckUpdate()
    }

    override fun onResume() { super.onResume(); load() }
    override fun onDestroy() {
        runCatching { unregisterReceiver(downloadReceiver) }
        worker.shutdownNow()
        super.onDestroy()
    }

    private fun retentionLabel(limit: Int): String = if (limit <= 0) "Không giới hạn" else "$limit mục"

    private fun applyOcpRetention(store: ClipboardHistoryStore, loaded: List<ClipboardEntry>): List<ClipboardEntry> {
        if (maxHistoryItems <= 0) return loaded
        val regular = loaded.filterNot { it.isPinned || it.isFavorite }
            .sortedByDescending { it.capturedAt }
        if (regular.size <= maxHistoryItems) return loaded
        val toDrop = regular.drop(maxHistoryItems).map { it.id }.toSet()
        return if (toDrop.isEmpty()) loaded else store.removeOcp(toDrop)
    }

    private fun load(action: (ClipboardHistoryStore) -> List<ClipboardEntry> = { it.load() }) {
        worker.execute {
            val result = runCatching {
                val prefs = runBlocking { ClipboardSettings(applicationContext).preferences.first() }
                val store = ClipboardHistoryStore.from(applicationContext, prefs.expiry)
                applyOcpRetention(store, action(store))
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

    private fun isUrlEntry(entry: ClipboardEntry): Boolean = URL_REGEX.containsMatchIn(entry.text)

    private fun isCodeEntry(entry: ClipboardEntry): Boolean {
        val t = entry.text
        return t.contains("fun ") || t.contains("class ") || t.contains("const ") ||
            t.contains("import ") || t.contains("def ") || t.contains("SELECT ") ||
            t.contains("=>") || t.contains("</") || (t.contains("{") && t.contains("}"))
    }

    private fun isNoteEntry(entry: ClipboardEntry): Boolean = entry.sourceToken.startsWith("ocp-note-")

    private fun isLikelySensitive(text: String): Boolean = SENSITIVE_REGEX.containsMatchIn(text)

    private fun dp(value: Int): Int = (value * resources.displayMetrics.density).roundToInt()

    private fun rounded(color: String, radius: Int): GradientDrawable =
        GradientDrawable().apply { setColor(Color.parseColor(color)); cornerRadius = dp(radius).toFloat() }

    private fun cardDrawable(fillColor: String, radius: Int, strokeColor: String): GradientDrawable =
        GradientDrawable().apply {
            setColor(Color.parseColor(fillColor))
            cornerRadius = dp(radius).toFloat()
            setStroke(dp(1), Color.parseColor(strokeColor))
        }

    private enum class IconKind { SETTINGS, CHECK, PIN, STAR, DOT, CLIPBOARD, QUEUE, LAN }

    private class OcpIconDrawable(
        private val kind: IconKind,
        private val color: Int,
    ) : Drawable() {
        private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = this@OcpIconDrawable.color
            style = Paint.Style.FILL
        }
        private val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = this@OcpIconDrawable.color
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }

        override fun draw(canvas: Canvas) {
            val b = bounds
            val w = b.width().toFloat()
            val h = b.height().toFloat()
            val s = minOf(w, h)
            if (s <= 0f) return
            val cx = b.exactCenterX()
            val cy = b.exactCenterY()
            val scale = s / 24f
            canvas.save()
            canvas.translate(cx - 12f * scale, cy - 12f * scale)
            canvas.scale(scale, scale)
            strokePaint.strokeWidth = 2.1f
            when (kind) {
                IconKind.SETTINGS -> {
                    canvas.drawCircle(12f, 12f, 3.2f, strokePaint)
                    canvas.drawCircle(12f, 12f, 6.8f, strokePaint)
                    for (i in 0 until 8) {
                        canvas.save()
                        canvas.rotate(i * 45f, 12f, 12f)
                        canvas.drawLine(12f, 2.2f, 12f, 5.1f, strokePaint)
                        canvas.restore()
                    }
                }
                IconKind.CHECK -> {
                    val p = Path().apply {
                        moveTo(5f, 12.5f)
                        lineTo(9.8f, 17.3f)
                        lineTo(19f, 7.2f)
                    }
                    strokePaint.strokeWidth = 2.6f
                    canvas.drawPath(p, strokePaint)
                }
                IconKind.PIN -> {
                    val p = Path().apply {
                        moveTo(12f, 3f)
                        lineTo(15f, 8.5f)
                        lineTo(18.5f, 10f)
                        lineTo(18.5f, 12.2f)
                        lineTo(13.2f, 12.2f)
                        lineTo(12f, 21f)
                        lineTo(10.8f, 12.2f)
                        lineTo(5.5f, 12.2f)
                        lineTo(5.5f, 10f)
                        lineTo(9f, 8.5f)
                        close()
                    }
                    canvas.drawPath(p, fillPaint)
                }
                IconKind.STAR -> {
                    val p = Path().apply {
                        moveTo(12f, 2.6f)
                        lineTo(14.9f, 8.5f)
                        lineTo(21.4f, 9.4f)
                        lineTo(16.7f, 14f)
                        lineTo(17.8f, 20.5f)
                        lineTo(12f, 17.4f)
                        lineTo(6.2f, 20.5f)
                        lineTo(7.3f, 14f)
                        lineTo(2.6f, 9.4f)
                        lineTo(9.1f, 8.5f)
                        close()
                    }
                    canvas.drawPath(p, fillPaint)
                }
                IconKind.DOT -> {
                    canvas.drawCircle(12f, 12f, 3.2f, fillPaint)
                }
                IconKind.CLIPBOARD -> {
                    canvas.drawRoundRect(9f, 2f, 15f, 6f, 1f, 1f, strokePaint)
                    val p = Path().apply {
                        moveTo(9f, 4f); lineTo(6f, 4f)
                        quadTo(4f, 4f, 4f, 6f); lineTo(4f, 20f)
                        quadTo(4f, 22f, 6f, 22f); lineTo(18f, 22f)
                        quadTo(20f, 22f, 20f, 20f); lineTo(20f, 6f)
                        quadTo(20f, 4f, 18f, 4f); lineTo(15f, 4f)
                    }
                    canvas.drawPath(p, strokePaint)
                }
                IconKind.QUEUE -> {
                    for (y in floatArrayOf(6.5f, 12f, 17.5f)) {
                        canvas.drawLine(8f, y, 20.5f, y, strokePaint)
                        canvas.drawCircle(4f, y, 1.3f, fillPaint)
                    }
                }
                IconKind.LAN -> {
                    canvas.drawArc(2f, 6f, 22f, 26f, 225f, 90f, false, strokePaint)
                    canvas.drawArc(5.5f, 10f, 18.5f, 23f, 225f, 90f, false, strokePaint)
                    canvas.drawArc(8.5f, 13.5f, 15.5f, 20.5f, 225f, 90f, false, strokePaint)
                    canvas.drawCircle(12f, 19.5f, 1.3f, fillPaint)
                }
            }
            canvas.restore()
        }

        override fun setAlpha(alpha: Int) {
            fillPaint.alpha = alpha
            strokePaint.alpha = alpha
        }

        override fun setColorFilter(colorFilter: ColorFilter?) {
            fillPaint.colorFilter = colorFilter
            strokePaint.colorFilter = colorFilter
        }

        @Deprecated("Deprecated in Java")
        override fun getOpacity(): Int = PixelFormat.TRANSLUCENT
    }

    private class RowHolder(
        val bg: GradientDrawable,
        val mark: ImageView,
        val title: TextView,
        val preview: TextView,
        val meta: TextView,
    )

    private inner class HistoryAdapter : BaseAdapter() {
        private val colorCard = Color.parseColor(CARD_COLOR)
        private val colorSelected = Color.parseColor(SELECTED_COLOR)
        private val colorAccent = Color.parseColor("#BA9CFF")
        private val colorMuted = Color.parseColor("#7F8798")

        override fun getCount() = visible.size
        override fun getItem(position: Int) = visible[position]
        override fun getItemId(position: Int) = position.toLong()
        override fun getView(position: Int, convertView: View?, parent: ViewGroup?): View {
            val entry = getItem(position)
            val holder: RowHolder
            val row: LinearLayout
            if (convertView is LinearLayout && convertView.tag is RowHolder) {
                row = convertView
                holder = convertView.tag as RowHolder
            } else {
                val bg = cardDrawable(CARD_COLOR, 16, BORDER_COLOR)
                val mark = ImageView(this@OcpClipboardActivity).apply {
                    scaleType = ImageView.ScaleType.CENTER_INSIDE
                    setPadding(dp(4), dp(4), dp(4), dp(4))
                }
                val title = TextView(this@OcpClipboardActivity).apply {
                    setTextColor(Color.parseColor("#F4F4F7"))
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
                    typeface = Typeface.DEFAULT_BOLD
                    maxLines = 1
                    ellipsize = android.text.TextUtils.TruncateAt.END
                }
                val preview = TextView(this@OcpClipboardActivity).apply {
                    setTextColor(Color.parseColor("#ADB1BF"))
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
                    maxLines = 2
                    ellipsize = android.text.TextUtils.TruncateAt.END
                    setPadding(0, dp(3), 0, 0)
                }
                val meta = TextView(this@OcpClipboardActivity).apply {
                    setTextColor(colorMuted)
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, 10f)
                    setPadding(0, dp(4), 0, 0)
                }
                val body = LinearLayout(this@OcpClipboardActivity).apply {
                    orientation = LinearLayout.VERTICAL
                    addView(title)
                    addView(preview)
                    addView(meta)
                }
                row = LinearLayout(this@OcpClipboardActivity).apply {
                    orientation = LinearLayout.HORIZONTAL
                    gravity = Gravity.CENTER_VERTICAL
                    setPadding(dp(12), dp(11), dp(12), dp(11))
                    background = bg
                    addView(mark, LinearLayout.LayoutParams(dp(28), dp(28)).apply { marginEnd = dp(4) })
                    addView(body, LinearLayout.LayoutParams(0, -2, 1f))
                }
                holder = RowHolder(bg, mark, title, preview, meta)
                row.tag = holder
            }
            val isSelected = entry.id in selected
            holder.bg.setColor(if (isSelected) colorSelected else colorCard)
            holder.bg.setStroke(dp(1), Color.parseColor(if (isSelected) VIOLET_COLOR else BORDER_COLOR))
            val iconKind = when {
                isSelected -> IconKind.CHECK
                entry.isPinned -> IconKind.PIN
                entry.isFavorite -> IconKind.STAR
                else -> IconKind.DOT
            }
            val iconColor = if (isSelected || entry.isPinned || entry.isFavorite) colorAccent else colorMuted
            holder.mark.setImageDrawable(OcpIconDrawable(iconKind, iconColor))
            val heading = entry.title.ifEmpty { entry.text.lineSequence().firstOrNull().orEmpty() }.ifBlank { "Clipboard item" }
            holder.title.text = heading.take(100)
            holder.preview.text = entry.text.replace("\n", " ").take(180)
            val queueIndex = queue.indexOf(entry.id)
            val queueTag = if (queueIndex >= 0) " · Hàng đợi #${queueIndex + 1}" else ""
            val kindTag = when {
                isNoteEntry(entry) -> " · Ghi chú"
                isUrlEntry(entry) -> " · URL"
                isCodeEntry(entry) -> " · Code"
                else -> ""
            }
            holder.meta.text = entry.capturedAt.toString().replace("T", " ").take(16) + " UTC" + kindTag + queueTag
            return row
        }
    }

    private fun render() {
        if (!::rows.isInitialized) return
        filterButtons.forEachIndexed { idx, btn ->
            val active = idx == filter
            btn.background = cardDrawable(if (active) SELECTED_COLOR else CARD_COLOR, 99, if (active) VIOLET_COLOR else BORDER_COLOR)
            btn.setTextColor(Color.parseColor(if (active) VIOLET_COLOR else "#98A0B3"))
        }
        selectActionsBar.visibility = if (selecting) View.VISIBLE else View.GONE
        selectButton.background = cardDrawable(if (selecting) SELECTED_COLOR else CARD_COLOR, 99, if (selecting) VIOLET_COLOR else BORDER_COLOR)
        selectButton.setTextColor(Color.parseColor(if (selecting) VIOLET_COLOR else "#F3F4F8"))
        visible = items.filter {
            val matchesFilter = when (filter) {
                1 -> it.isPinned
                2 -> it.isFavorite
                3 -> isUrlEntry(it)
                4 -> isCodeEntry(it)
                5 -> isNoteEntry(it)
                else -> true
            }
            matchesFilter && OcpClipboardSearch.matches(it.text, it.title, search.text.toString())
        }
        selectButton.text = if (selecting) "Thoát chọn" else "Chọn nhiều"
        val limitText = if (maxHistoryItems <= 0) "không giới hạn" else "$maxHistoryItems"
        status.text = "${visible.size}/${items.size} mục (giữ $limitText) · ${selected.size} chọn · ${queue.size} chờ"
        historyAdapter.notifyDataSetChanged()
    }

    private fun actions(entry: ClipboardEntry) {
        val labels = arrayOf("Copy", "Xem đầy đủ", "Chia sẻ", "Sửa / đổi tên",
            if (entry.isPinned) "Bỏ ghim" else "Ghim",
            if (entry.isFavorite) "Bỏ yêu thích" else "Yêu thích", "Xóa")
        AlertDialog.Builder(this).setTitle(entry.title.ifEmpty { "Nội dung clipboard" })
            .setItems(labels) { _, which ->
                when (which) {
                    0 -> copy(entry.text)
                    1 -> AlertDialog.Builder(this).setMessage(entry.text).setPositiveButton("Đóng", null).show()
                    2 -> confirmShareIfSensitive(entry.text)
                    3 -> edit(entry)
                    4 -> load { it.setPinned(!entry.isPinned, entry.id) }
                    5 -> load { it.updateOcp(entry.id, entry.text, entry.title, !entry.isFavorite) }
                    6 -> AlertDialog.Builder(this).setMessage("Xóa mục này?").setNegativeButton("Hủy", null)
                        .setPositiveButton("Xóa") { _, _ -> load { it.remove(entry.id) } }.show()
                }
            }.show()
    }

    private fun confirmShareIfSensitive(text: String) {
        if (!isLikelySensitive(text)) {
            shareText(text)
            return
        }
        AlertDialog.Builder(this)
            .setTitle("Cảnh báo nội dung nhạy cảm")
            .setMessage("Mục này có vẻ giống mã OTP hoặc khóa API. Chi có chắc muốn chia sẻ không?")
            .setNegativeButton("Hủy", null)
            .setPositiveButton("Vẫn chia sẻ") { _, _ -> shareText(text) }
            .show()
    }

    private fun shareText(text: String) {
        runCatching {
            startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                putExtra(Intent.EXTRA_TEXT, text)
            }, "Chia sẻ"))
        }.onFailure { toast("Không chia sẻ được") }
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

    private fun copy(text: String): Boolean {
        val ok = runCatching {
            (getSystemService(CLIPBOARD_SERVICE) as ClipboardManager).setPrimaryClip(ClipData.newPlainText("OCP", text))
        }.isSuccess
        toast(if (ok) "Đã sao chép" else "Không sao chép được")
        return ok
    }

    private fun addNote() {
        val title = EditText(this).apply { hint = "Tiêu đề"; isSingleLine = true }
        val body = EditText(this).apply { hint = "Nội dung"; minLines = 3 }
        val form = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; addView(title); addView(body) }
        AlertDialog.Builder(this).setTitle("Ghi chú ghim").setView(form)
            .setNegativeButton("Hủy", null).setPositiveButton("Lưu") { _, _ ->
                val t = body.text.toString(); val name = title.text.toString().ifBlank { "Ghi chú" }
                if (t.isEmpty() || t.length > 100_000 || name.length > 120 || items.any { it.text == t })
                    toast("Nội dung trùng, rỗng hoặc quá dài")
                else load { store ->
                    store.recordCopy(ClipboardEntry(text = t, title = name, isPinned = true,
                        sourceToken = "ocp-note-" + UUID.randomUUID()))
                }
            }.show()
    }

    private fun persistQueue() {
        queuePrefs.edit().putString("ids", queue.joinToString(",")).apply()
        render()
    }

    private fun queueMenu() {
        AlertDialog.Builder(this).setTitle("Hàng đợi sao chép · " + queue.size)
            .setItems(arrayOf(
                "Thêm mục đã chọn",
                "Copy mục tiếp theo",
                "Xem và đổi thứ tự",
                "Lưu thành bộ có tên",
                "Mở / xóa bộ đã lưu",
                "Xóa hàng đợi"
            )) { _, n ->
                when (n) {
                    0 -> {
                        selected.filter { id -> items.any { it.id == id } }.forEach { id ->
                            if (queue.size < 50 && id !in queue) queue.add(id)
                        }
                        persistQueue()
                    }
                    1 -> {
                        while (queue.isNotEmpty() && items.none { it.id == queue.first() }) queue.removeAt(0)
                        val next = queue.firstOrNull()?.let { id -> items.firstOrNull { it.id == id } }
                        if (next == null) toast("Hàng đợi trống hoặc mục đã hết hạn")
                        else if (copy(next.text)) queue.removeAt(0)
                        persistQueue()
                    }
                    2 -> showQueue()
                    3 -> saveCurrentQueueSet()
                    4 -> manageSavedQueueSets()
                    5 -> AlertDialog.Builder(this).setMessage("Xóa hàng đợi, giữ lịch sử?")
                        .setNegativeButton("Hủy", null).setPositiveButton("Xóa") { _, _ -> queue.clear(); persistQueue() }.show()
                }
            }.show()
    }

    private fun saveCurrentQueueSet() {
        if (queue.isEmpty()) { toast("Hàng đợi đang trống"); return }
        val input = EditText(this).apply { hint = "Tên bộ (vd: Mẫu reply)"; isSingleLine = true }
        AlertDialog.Builder(this).setTitle("Lưu bộ hàng đợi").setView(input)
            .setNegativeButton("Hủy", null).setPositiveButton("Lưu") { _, _ ->
                val name = input.text.toString().trim().take(40)
                if (name.isEmpty()) { toast("Nhập tên bộ hợp lệ"); return@setPositiveButton }
                val arr = JSONArray(queue.map { it.toString() })
                savedQueuesPrefs.edit().putString(name, arr.toString()).apply()
                toast("Đã lưu bộ \"$name\"")
            }.show()
    }

    private fun manageSavedQueueSets() {
        val names = savedQueuesPrefs.all.keys.sorted()
        if (names.isEmpty()) { toast("Chưa có bộ hàng đợi nào được lưu"); return }
        AlertDialog.Builder(this).setTitle("Bộ hàng đợi đã lưu")
            .setItems(names.toTypedArray()) { _, idx ->
                val name = names[idx]
                AlertDialog.Builder(this).setTitle(name)
                    .setItems(arrayOf("Nạp vào hàng đợi hiện tại", "Xóa bộ này")) { _, action ->
                        if (action == 0) {
                            val raw = savedQueuesPrefs.getString(name, "[]").orEmpty()
                            val parsed = runCatching {
                                val arr = JSONArray(raw)
                                (0 until arr.length()).mapNotNull { runCatching { UUID.fromString(arr.getString(it)) }.getOrNull() }
                            }.getOrDefault(emptyList())
                            queue.clear()
                            queue.addAll(parsed.distinct().take(50))
                            persistQueue()
                            toast("Đã nạp bộ \"$name\"")
                        } else {
                            savedQueuesPrefs.edit().remove(name).apply()
                            toast("Đã xóa bộ \"$name\"")
                        }
                    }.show()
            }.setNegativeButton("Đóng", null).show()
    }

    private fun showQueue() {
        if (queue.isEmpty()) { toast("Hàng đợi trống"); return }
        val labels = queue.mapIndexed { index, id ->
            (index + 1).toString() + ". " + (items.firstOrNull { it.id == id }?.let { it.title.ifEmpty { it.text }.take(100) } ?: "Mục không còn tồn tại")
        }
        AlertDialog.Builder(this).setTitle("Thứ tự hàng đợi").setItems(labels.toTypedArray()) { _, i ->
            AlertDialog.Builder(this).setItems(arrayOf("Lên", "Xuống", "Bỏ khỏi hàng đợi")) { _, n ->
                when (n) {
                    0 -> if (i > 0) java.util.Collections.swap(queue, i, i - 1)
                    1 -> if (i < queue.lastIndex) java.util.Collections.swap(queue, i, i + 1)
                    2 -> queue.removeAt(i)
                }
                persistQueue()
                showQueue()
            }.show()
        }.setNegativeButton("Đóng", null).show()
    }

    private fun settings() {
        val dialogRef = arrayOfNulls<AlertDialog>(1)
        val scroll = ScrollView(this).apply {
            setBackgroundColor(Color.parseColor(BG_COLOR))
        }
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            val p = dp(18)
            setPadding(p, dp(16), p, dp(16))
        }
        fun sectionLabel(text: String) = TextView(this).apply {
            this.text = text.uppercase()
            setTextColor(Color.parseColor("#687085"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f)
            typeface = Typeface.DEFAULT_BOLD
            setPadding(dp(4), dp(12), 0, dp(6))
        }
        fun card() = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = GradientDrawable().apply {
                setColor(Color.parseColor(CARD_COLOR))
                cornerRadius = dp(16).toFloat()
                setStroke(dp(1), Color.parseColor("#2A3142"))
            }
            setPadding(dp(14), dp(12), dp(14), dp(12))
        }
        fun divider() = View(this).apply {
            setBackgroundColor(Color.parseColor("#2A3142"))
            layoutParams = LinearLayout.LayoutParams(-1, dp(1)).apply {
                topMargin = dp(10)
                bottomMargin = dp(10)
            }
        }
        fun rowText(title: String, sub: String) = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            addView(TextView(this@OcpClipboardActivity).apply {
                text = title
                setTextColor(Color.parseColor("#F3F4F8"))
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
                typeface = Typeface.DEFAULT_BOLD
            })
            addView(TextView(this@OcpClipboardActivity).apply {
                text = sub
                setTextColor(Color.parseColor("#98A0B3"))
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 11.5f)
                setPadding(0, dp(2), 0, 0)
            })
        }

        // Header
        val hdr = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, 0, 0, dp(6))
        }
        hdr.addView(TextView(this).apply {
            text = "Cài đặt OCP Keyboard"
            setTextColor(Color.parseColor("#F3F4F8"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 18f)
            typeface = Typeface.DEFAULT_BOLD
        }, LinearLayout.LayoutParams(0, -2, 1f))
        hdr.addView(TextView(this).apply {
            text = "v$installedVersionName"
            setTextColor(Color.parseColor("#E2C275"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11.5f)
            typeface = Typeface.DEFAULT_BOLD
            setPadding(dp(10), dp(4), dp(10), dp(4))
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#29E2C275"))
                cornerRadius = dp(99).toFloat()
            }
        })
        root.addView(hdr)

        // MCP Card
        root.addView(sectionLabel("Trợ lý & MCP"))
        val mcpCard = card()
        val mcpRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        val mcpToggle = Switch(this).apply { isChecked = autoMcpEnabled }
        mcpRow.addView(rowText("Tự gọi MCP khi ấn Enter", "Nối thẻ vào cuối tin nhắn trước khi gửi"), LinearLayout.LayoutParams(0, -2, 1f))
        mcpRow.addView(mcpToggle)
        mcpCard.addView(mcpRow)
        mcpCard.addView(divider())
        mcpCard.addView(rowText("Thẻ MCP lưu mặc định", "Bỏ qua mật khẩu, URL, email và ô tìm kiếm"))
        val mcpInput = EditText(this).apply {
            hint = "@g"
            isSingleLine = true
            setText(autoMcpTag)
            setTextColor(Color.parseColor("#F3F4F8"))
            setHintTextColor(Color.parseColor("#687085"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
            setPadding(dp(12), dp(10), dp(12), dp(10))
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#11141C"))
                cornerRadius = dp(11).toFloat()
                setStroke(dp(1), Color.parseColor("#2A3142"))
            }
            layoutParams = LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(8) }
        }
        mcpCard.addView(mcpInput)
        val presets = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            layoutParams = LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(8) }
        }
        listOf("@g", "@G", "@ocp").forEachIndexed { idx, preset ->
            val chip = TextView(this).apply {
                text = preset
                setTextColor(Color.parseColor("#E2C275"))
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
                typeface = Typeface.DEFAULT_BOLD
                setPadding(dp(12), dp(6), dp(12), dp(6))
                background = GradientDrawable().apply {
                    setColor(Color.parseColor("#24E2C275"))
                    cornerRadius = dp(99).toFloat()
                    setStroke(dp(1), Color.parseColor("#66E2C275"))
                }
                setOnClickListener { mcpInput.setText(preset); mcpInput.setSelection(preset.length) }
            }
            val lp = LinearLayout.LayoutParams(-2, -2)
            if (idx > 0) lp.marginStart = dp(8)
            presets.addView(chip, lp)
        }
        mcpCard.addView(presets)
        root.addView(mcpCard)

        // History & Update Card
        root.addView(sectionLabel("Lịch sử & Cập nhật"))
        val histCard = card()
        val retRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            isClickable = true
            setOnClickListener { dialogRef[0]?.dismiss(); chooseRetentionLimit() }
        }
        retRow.addView(rowText("Giới hạn lưu trữ", "Luôn bảo vệ mục Ghim & Yêu thích"), LinearLayout.LayoutParams(0, -2, 1f))
        retRow.addView(TextView(this).apply {
            text = retentionLabel(maxHistoryItems)
            setTextColor(Color.parseColor("#A792FF"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f)
            typeface = Typeface.DEFAULT_BOLD
        })
        histCard.addView(retRow)
        histCard.addView(divider())
        val updRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        val updToggle = Switch(this).apply { isChecked = autoUpdateCheck }
        updRow.addView(rowText("Tự kiểm tra cập nhật (24h)", "Chứng chỉ ký cố định đến năm 2054"), LinearLayout.LayoutParams(0, -2, 1f))
        updRow.addView(updToggle)
        histCard.addView(updRow)
        histCard.addView(divider())
        val checkBtn = TextView(this).apply {
            text = "Kiểm tra bản mới ngay"
            setTextColor(Color.parseColor("#11141C"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            setPadding(dp(12), dp(11), dp(12), dp(11))
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#E2C275"))
                cornerRadius = dp(12).toFloat()
            }
            setOnClickListener { dialogRef[0]?.dismiss(); checkForUpdate(silent = false) }
        }
        histCard.addView(checkBtn)
        val clearBtn = TextView(this).apply {
            text = "Xóa tất cả mục không ghim / yêu thích"
            setTextColor(Color.parseColor("#F87171"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            setPadding(dp(12), dp(10), dp(12), dp(10))
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#24F87171"))
                cornerRadius = dp(12).toFloat()
            }
            layoutParams = LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(8) }
            setOnClickListener { dialogRef[0]?.dismiss(); confirmClearRegular() }
        }
        histCard.addView(clearBtn)
        root.addView(histCard)

        // Actions
        val btnRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            layoutParams = LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(14) }
        }
        val cancelBtn = TextView(this).apply {
            text = "Đóng"
            setTextColor(Color.parseColor("#F3F4F8"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13.5f)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            setPadding(0, dp(12), 0, dp(12))
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#202533"))
                cornerRadius = dp(12).toFloat()
            }
            setOnClickListener { dialogRef[0]?.dismiss() }
        }
        val saveBtn = TextView(this).apply {
            text = "Lưu cài đặt"
            setTextColor(Color.parseColor("#11141C"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13.5f)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            setPadding(0, dp(12), 0, dp(12))
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#A792FF"))
                cornerRadius = dp(12).toFloat()
            }
            setOnClickListener {
                val enabled = mcpToggle.isChecked
                val tag = mcpInput.text.toString().trim().take(48).ifEmpty { "@g" }
                autoMcpEnabled = enabled
                autoMcpTag = tag
                autoUpdateCheck = updToggle.isChecked
                settingsPrefs.edit()
                    .putBoolean("auto_mcp_enabled", enabled)
                    .putString("auto_mcp_tag", tag)
                    .putBoolean("auto_update_check", autoUpdateCheck)
                    .apply()
                toast(if (enabled) "Đã lưu MCP: $tag (BẬT)" else "Đã lưu cài đặt (MCP TẮT)")
                dialogRef[0]?.dismiss()
            }
        }
        btnRow.addView(cancelBtn, LinearLayout.LayoutParams(0, -2, 1f))
        btnRow.addView(saveBtn, LinearLayout.LayoutParams(0, -2, 1f).apply { marginStart = dp(10) })
        root.addView(btnRow)
        scroll.addView(root)

        dialogRef[0] = AlertDialog.Builder(this)
            .setView(scroll)
            .create().apply {
                window?.setBackgroundDrawable(ColorDrawable(Color.parseColor(BG_COLOR)))
                show()
            }
    }

    private fun showAutoMcpDialog() {
        val container = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            val p = dp(20)
            setPadding(p, dp(12), p, dp(4))
        }
        val toggle = Switch(this).apply {
            text = "Tự thêm thẻ MCP trước khi gửi"
            isChecked = autoMcpEnabled
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 15f)
            setPadding(0, dp(4), 0, dp(12))
        }
        val inputLabel = TextView(this).apply {
            text = "Thẻ MCP (ví dụ: @g hoặc @G)"
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            setPadding(0, 0, 0, dp(6))
        }
        val input = EditText(this).apply {
            hint = "@g"
            isSingleLine = true
            setText(autoMcpTag)
            setSelection(text.length)
        }
        val note = TextView(this).apply {
            text = "Khi ấn Enter/Gửi trong ô chat, bàn phím sẽ tự nối thẻ này vào cuối tin nhắn nếu chưa có. Không áp dụng cho mật khẩu, URL, email hoặc ô tìm kiếm."
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            setPadding(0, dp(8), 0, 0)
        }
        container.addView(toggle)
        container.addView(inputLabel)
        container.addView(input)
        container.addView(note)
        AlertDialog.Builder(this)
            .setTitle("Tự gọi MCP khi chat")
            .setView(container)
            .setNegativeButton("Hủy", null)
            .setPositiveButton("Lưu") { _, _ ->
                val enabled = toggle.isChecked
                val tag = input.text.toString().trim().take(48).ifEmpty { "@g" }
                autoMcpEnabled = enabled
                autoMcpTag = tag
                settingsPrefs.edit()
                    .putBoolean("auto_mcp_enabled", enabled)
                    .putString("auto_mcp_tag", tag)
                    .apply()
                toast(if (enabled) "Đã bật tự gọi MCP: $tag" else "Đã tắt tự gọi MCP")
            }
            .show()
    }

    private fun chooseRetentionLimit() {
        val labels = RETENTION_OPTIONS.map { retentionLabel(it) }.toTypedArray()
        val checked = RETENTION_OPTIONS.indexOf(maxHistoryItems).coerceAtLeast(0)
        AlertDialog.Builder(this)
            .setTitle("Số lượng clipboard giữ lại")
            .setSingleChoiceItems(labels, checked) { dialog, idx ->
                maxHistoryItems = RETENTION_OPTIONS[idx]
                settingsPrefs.edit().putInt("max_items", maxHistoryItems).apply()
                dialog.dismiss()
                toast("Đã đặt giữ tối đa: ${retentionLabel(maxHistoryItems)}")
                load()
            }
            .setNegativeButton("Hủy", null)
            .show()
    }

    private fun confirmClearRegular() {
        val regularIds = items.filterNot { it.isPinned || it.isFavorite }.map { it.id }.toSet()
        if (regularIds.isEmpty()) { toast("Không có mục thường nào để xóa"); return }
        AlertDialog.Builder(this)
            .setTitle("Xóa lịch sử thường?")
            .setMessage("Sẽ xóa ${regularIds.size} mục và giữ nguyên toàn bộ mục Ghim / Yêu thích.")
            .setNegativeButton("Hủy", null)
            .setPositiveButton("Xóa") { _, _ ->
                selected.removeAll(regularIds)
                load { it.removeOcp(regularIds) }
            }.show()
    }

    private data class UpdateInfo(val version: String, val url: String, val notes: String, val sha256: String)

    private fun maybeAutoCheckUpdate() {
        if (!autoUpdateCheck) return
        val lastCheck = updatePrefs.getLong("last_auto_check_ms", 0L)
        if (System.currentTimeMillis() - lastCheck < AUTO_UPDATE_INTERVAL_MS) return
        updatePrefs.edit().putLong("last_auto_check_ms", System.currentTimeMillis()).apply()
        checkForUpdate(silent = true)
    }

    private fun checkForUpdate(silent: Boolean) {
        if (!silent) toast("Đang kiểm tra bản cập nhật…")
        worker.execute {
            val result = runCatching { fetchLatestUpdate() }
            runOnUiThread {
                if (isFinishing || isDestroyed) return@runOnUiThread
                result.onFailure {
                    if (!silent) toast("Không kiểm tra được bản cập nhật")
                }.onSuccess { update ->
                    if (update == null) {
                        if (!silent) toast("Đang dùng bản mới nhất")
                    } else {
                        AlertDialog.Builder(this)
                            .setTitle("Có bản OCP mới: ${update.version}")
                            .setMessage(update.notes.ifBlank { "Bản cập nhật mới đã sẵn sàng." })
                            .setNegativeButton("Để sau", null)
                            .setPositiveButton("Tải và cài đặt") { _, _ -> downloadUpdate(update) }
                            .show()
                    }
                }
            }
        }
    }

    private fun fetchLatestUpdate(): UpdateInfo? {
        val connection = (URL(RELEASE_API).openConnection() as HttpURLConnection).apply {
            requestMethod = "GET"
            connectTimeout = 10_000
            readTimeout = 15_000
            setRequestProperty("Accept", "application/vnd.github+json")
            setRequestProperty("User-Agent", "Open-Clipboard-Pro-Android")
        }
        return try {
            if (connection.responseCode !in 200..299) return null
            val releases = JSONArray(connection.inputStream.bufferedReader().use { it.readText() })
            var best: UpdateInfo? = null
            for (r in 0 until releases.length()) {
                val release = releases.optJSONObject(r) ?: continue
                if (release.optBoolean("draft", false)) continue
                val rawTag = release.optString("tag_name").trim()
                if (!rawTag.startsWith("android-v") && !rawTag.startsWith("v")) continue
                val version = rawTag.removePrefix("android-v").removePrefix("v").trim()
                if (version.isBlank() || !isNewerVersion(version, installedVersionName)) continue
                val assets = release.optJSONArray("assets") ?: continue
                var apkName: String? = null
                var apkUrl: String? = null
                var apkSha256: String? = null
                var fallbackName: String? = null
                var fallbackUrl: String? = null
                var fallbackSha256: String? = null
                var sumsUrl: String? = null
                for (index in 0 until assets.length()) {
                    val asset = assets.optJSONObject(index) ?: continue
                    val name = asset.optString("name")
                    val url = asset.optString("browser_download_url")
                    if (name.equals("SHA256SUMS", ignoreCase = true) || name.equals("SHA256SUMS.txt", ignoreCase = true)) {
                        if (url.isNotBlank()) sumsUrl = url
                        continue
                    }
                    if (name.endsWith(".apk", ignoreCase = true) && url.isNotBlank()) {
                        val digest = asset.optString("digest").removePrefix("sha256:").lowercase()
                        val validDigest = if (digest.matches(Regex("[a-f0-9]{64}"))) digest else null
                        if (name == "OCP-Android-$version.apk") {
                            apkName = name
                            apkUrl = url
                            apkSha256 = validDigest
                            break
                        }
                        if (fallbackUrl == null) {
                            fallbackName = name
                            fallbackUrl = url
                            fallbackSha256 = validDigest
                        }
                    }
                }
                val chosenName = apkName ?: fallbackName ?: continue
                val url = apkUrl ?: fallbackUrl ?: continue
                val sha256 = apkSha256 ?: fallbackSha256 ?: sumsUrl?.let { fetchHashFromSums(it, chosenName) } ?: continue
                val parsed = URL(url)
                if (parsed.protocol != "https" || !(parsed.host == "github.com" || parsed.host.endsWith(".githubusercontent.com"))) continue
                val candidate = UpdateInfo(version, url, release.optString("body"), sha256)
                if (best == null || isNewerVersion(candidate.version, best.version)) best = candidate
            }
            best
        } finally {
            connection.disconnect()
        }
    }

    private fun fetchHashFromSums(sumsUrl: String, targetName: String): String? {
        val parsed = URL(sumsUrl)
        if (parsed.protocol != "https" || !(parsed.host == "github.com" || parsed.host.endsWith(".githubusercontent.com"))) {
            return null
        }
        val conn = (parsed.openConnection() as HttpURLConnection).apply {
            requestMethod = "GET"
            connectTimeout = 8_000
            readTimeout = 10_000
            setRequestProperty("User-Agent", "Open-Clipboard-Pro-Android")
        }
        return try {
            if (conn.responseCode !in 200..299) return null
            val body = conn.inputStream.bufferedReader().use { reader ->
                val buf = CharArray(64 * 1024)
                val count = reader.read(buf)
                if (count > 0) String(buf, 0, count) else ""
            }
            body.lineSequence()
                .map { it.trim() }
                .firstOrNull { line -> line.endsWith(targetName) }
                ?.split(Regex("\\s+"))
                ?.firstOrNull()
                ?.lowercase()
                ?.takeIf { it.matches(Regex("[a-f0-9]{64}")) }
        } catch (_: Exception) {
            null
        } finally {
            conn.disconnect()
        }
    }

    private fun isNewerVersion(remote: String, local: String): Boolean {
        fun parts(value: String) = value.split('.', '-', '+').map { it.toIntOrNull() ?: 0 }
        val a = parts(remote); val b = parts(local)
        for (index in 0 until maxOf(a.size, b.size)) {
            val left = a.getOrElse(index) { 0 }; val right = b.getOrElse(index) { 0 }
            if (left != right) return left > right
        }
        return false
    }

    private fun downloadUpdate(update: UpdateInfo) {
        if (android.os.Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()) {
            startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
            toast("Hãy bật quyền cài ứng dụng từ nguồn này rồi bấm tải lại")
            return
        }
        val target = File(getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS), "OCP-Android-update.apk")
        target.delete()
        val request = DownloadManager.Request(Uri.parse(update.url))
            .setTitle("OCP Android ${update.version}")
            .setDescription("Đang tải bản cập nhật Open Clipboard Pro")
            .setMimeType(APK_MIME)
            .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
            .setAllowedOverMetered(true)
            .setDestinationInExternalFilesDir(this, Environment.DIRECTORY_DOWNLOADS, target.name)
        val id = (getSystemService(DOWNLOAD_SERVICE) as DownloadManager).enqueue(request)
        updateDownloadId = id
        updatePrefs.edit()
            .putString("sha256", update.sha256)
            .putString("version", update.version)
            .putLong("download_id", id)
            .apply()
        toast("Đã bắt đầu tải bản cập nhật")
    }

    private fun installDownloadedUpdate() {
        val file = File(getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS), "OCP-Android-update.apk")
        if (!file.isFile || file.length() == 0L) {
            toast("Không tìm thấy APK đã tải")
            return
        }
        val error = verifyDownloadedUpdate(file)
        if (error != null) {
            updatePrefs.edit().clear().apply()
            file.delete()
            AlertDialog.Builder(this).setTitle("Không thể cập nhật OCP").setMessage(error)
                .setPositiveButton("Đóng", null).show()
            return
        }
        val uri = FileProvider.getUriForFile(this, "$packageName.ocp.files", file)
        startActivity(Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, APK_MIME)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        })
    }

    private fun verifyDownloadedUpdate(file: File): String? {
        val expectedHash = updatePrefs.getString("sha256", "").orEmpty().lowercase()
        if (!expectedHash.matches(Regex("[a-f0-9]{64}"))) return "Bản cập nhật không có SHA-256 hợp lệ."
        val actualHash = runCatching { sha256(file) }.getOrNull()
            ?: return "Không thể kiểm tra toàn vẹn APK đã tải."
        if (actualHash != expectedHash) return "APK đã tải không khớp SHA-256; đã hủy để bảo vệ dữ liệu."

        val flags = if (android.os.Build.VERSION.SDK_INT >= 28) {
            android.content.pm.PackageManager.GET_SIGNING_CERTIFICATES
        } else {
            @Suppress("DEPRECATION") android.content.pm.PackageManager.GET_SIGNATURES
        }
        val archive = packageManager.getPackageArchiveInfo(file.path, flags)
            ?: return "APK không đọc được hoặc bị hỏng."
        if (archive.packageName != packageName) return "APK không thuộc Open Clipboard Pro."
        val nextCode = if (android.os.Build.VERSION.SDK_INT >= 28) archive.longVersionCode else archive.versionCode.toLong()
        if (nextCode <= installedVersionCode) return "Bản tải về không mới hơn bản đang dùng."
        val installed = packageManager.getPackageInfo(packageName, flags)
        if (certificateDigests(installed) != certificateDigests(archive)) {
            return "Chữ ký APK không trùng bản đang cài. Cần phát hành bằng đúng keystore OCP; không thể cài đè an toàn."
        }
        return null
    }

    private fun certificateDigests(info: android.content.pm.PackageInfo): Set<String> {
        val signatures = if (android.os.Build.VERSION.SDK_INT >= 28) {
            info.signingInfo?.apkContentsSigners
        } else {
            @Suppress("DEPRECATION") info.signatures
        }
        return signatures.orEmpty().map { signature ->
            MessageDigest.getInstance("SHA-256").digest(signature.toByteArray())
                .joinToString("") { byte -> "%02x".format(byte) }
        }.toSet()
    }

    private fun sha256(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buffer = ByteArray(64 * 1024)
            while (true) {
                val read = input.read(buffer)
                if (read < 0) break
                digest.update(buffer, 0, read)
            }
        }
        return digest.digest().joinToString("") { byte -> "%02x".format(byte) }
    }

    private fun toast(message: String) = Toast.makeText(this, message, Toast.LENGTH_SHORT).show()
}
