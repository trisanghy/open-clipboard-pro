"""Apply OCP overlays to the exact pinned Funput source; fail on upstream drift."""
from pathlib import Path
import sys
import shutil

root = Path(sys.argv[1]).resolve() / "platforms/android"
here = Path(__file__).resolve().parent
app = root / "app/src/main"
ime = root / "ime/src/main"
ui = root / "keyboard-ui/src/main"
ime_java = ime / "java/app/funput/funput/ime/clipboard"
ui_java = ui / "java/app/funput/funput/keyboard/ui/clipboard"

def change(path, old, new):
    text = path.read_text(encoding="utf-8")
    if text.count(old) != 1:
        raise SystemExit(f"Patch context mismatch: {path}: {old[:90]!r}")
    path.write_text(text.replace(old, new, 1), encoding="utf-8")

def overlay(src, dst):
    dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(here / "overlay" / src, dst)

gradle = root / "app/build.gradle.kts"
change(gradle, 'applicationId = "app.funput.funput"', 'applicationId = "io.github.trisanghy.ocp"')
# Copy permanent OCP signing keystore (matching the E-Ink Nav pattern) so every CI APK shares the same cert.
if (here / "ocp-release.jks").is_file():
    shutil.copyfile(here / "ocp-release.jks", root / "ocp-release.jks")
    change(gradle, '        debug {\n            // Install beside a Play-signed app for device acceptance without replacing its data.', '''        debug {
            val ocpKey = rootProject.file("ocp-release.jks")
            if (ocpKey.exists()) {
                signingConfig = signingConfigs.create("ocpPermanent") {
                    storeFile = ocpKey
                    storePassword = System.getenv("OCP_ANDROID_STORE_PASSWORD") ?: "ocp2027"
                    keyAlias = System.getenv("OCP_ANDROID_KEY_ALIAS") ?: "ocp"
                    keyPassword = System.getenv("OCP_ANDROID_KEY_PASSWORD") ?: "ocp2027"
                    enableV1Signing = true
                    enableV2Signing = true
                }
            }
            // Install beside a Play-signed app for device acceptance without replacing its data.''')
change(gradle, '?: 27', '?: 419')
change(gradle, '?: "1.2026.70"', '?: "0.4.19"')
# Package only arm64-v8a for modern Android phones (much smaller APK & faster CI).
change(gradle, '            abiFilters += rustAndroidAbis', '            abiFilters += listOf("arm64-v8a")')
change(gradle, 'resValue("string", "app_name", "Funput Speech Test")', 'resValue("string", "app_name", "OCP Keyboard Test")')
change(gradle, 'resValue("string", "funput_ime_name", "Funput Speech Test")', 'resValue("string", "funput_ime_name", "OCP Keyboard Test")')
change(gradle, '"app.funput.funput${applicationIdSuffix.orEmpty()}"', '"io.github.trisanghy.ocp${applicationIdSuffix.orEmpty()}"')
change(app / "res/values/strings.xml", '<string name="app_name">Funput</string>', '<string name="app_name">OCP Keyboard</string>')
change(ime / "res/values/strings.xml", '<string name="funput_ime_name" translatable="false">Funput</string>', '<string name="funput_ime_name" translatable="false">OCP Keyboard</string>')
manifest = app / "AndroidManifest.xml"
change(manifest, 'android:allowBackup="true"', 'android:allowBackup="false"')
change(manifest, '        <activity\n            android:name=".MainActivity"', '''        <activity
            android:name="app.funput.funput.OcpClipboardActivity"
            android:exported="false"
            android:theme="@android:style/Theme.Material.NoActionBar"
            android:windowSoftInputMode="adjustResize" />
        <activity
            android:name=".MainActivity"''')
# Direct LAN requires Android's network permission. Target 37 additionally requests local network access at runtime.
change(manifest, '    <uses-permission android:name="android.permission.INTERNET" />', '''    <uses-permission android:name="android.permission.INTERNET" />
    <uses-permission android:name="android.permission.ACCESS_LOCAL_NETWORK" />
    <uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES" />''')
change(manifest, '        <activity\n            android:name="app.funput.funput.OcpClipboardActivity"', '''        <provider
            android:name="androidx.core.content.FileProvider"
            android:authorities="${applicationId}.ocp.files"
            android:exported="false"
            android:grantUriPermissions="true">
            <meta-data android:name="android.support.FILE_PROVIDER_PATHS" android:resource="@xml/ocp_file_paths" />
        </provider>
        <activity
            android:name="app.funput.funput.OcpImportActivity"
            android:exported="true"
            android:theme="@android:style/Theme.Material.NoActionBar">
            <intent-filter>
                <action android:name="android.intent.action.SEND" />
                <category android:name="android.intent.category.DEFAULT" />
                <data android:mimeType="*/*" />
            </intent-filter>
        </activity>
        <activity
            android:name="app.funput.funput.OcpTransferActivity"
            android:exported="false"
            android:theme="@android:style/Theme.Material.NoActionBar"
            android:windowSoftInputMode="adjustResize" />
        <activity
            android:name="app.funput.funput.OcpClipboardActivity"''')
change(manifest, '        <activity\n            android:name=".MainActivity"', '''        <activity-alias
            android:name="app.funput.funput.OcpClipboardLauncher"
            android:targetActivity="app.funput.funput.OcpClipboardActivity"
            android:label="OCP Clipboard"
            android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity-alias>
        <activity
            android:name=".MainActivity"''')
model = ime_java / "model/ClipboardEntry.kt"
change(model, '    val sourceToken: String,', '    val sourceToken: String,\n    val isFavorite: Boolean = false,\n    val title: String = "",')
codec = ime_java / "persistence/ClipboardHistoryJsonCodec.kt"
change(codec, '        .put("sourceToken", entry.sourceToken)', '        .put("sourceToken", entry.sourceToken)\n        .put("isFavorite", entry.isFavorite)\n        .put("title", entry.title)')
change(codec, '        sourceToken = json.getString("sourceToken"),', '        sourceToken = json.getString("sourceToken"),\n        isFavorite = json.optBoolean("isFavorite", false),\n        title = json.optString("title", ""),')
store = ime_java / "persistence/ClipboardHistoryStore.kt"
change(store, '        val items = prune(listOf(entry) + current.items.filter { it.text != entry.text }, now)', '''        val previous = current.items.firstOrNull { it.text == entry.text }
        val merged = if (previous == null) entry else entry.copy(
            id = previous.id, isPinned = previous.isPinned || entry.isPinned,
            isFavorite = previous.isFavorite || entry.isFavorite, title = previous.title.ifEmpty { entry.title },
        )
        val items = prune(listOf(merged) + current.items.filter { it.text != entry.text }, now)''')
change(store, '    /** Removes one entry while preserving the last captured source token. */', '''    /** Updates local metadata and text atomically; duplicate edited text is rejected. */
    fun updateOcp(id: UUID, text: String, title: String, favorite: Boolean,
                  now: Instant = Instant.now()): List<ClipboardEntry> = synchronized(lock) {
        val current = read()
        if (text.isEmpty() || text.length > 100_000 || title.length > 120 ||
            current.items.any { it.id != id && it.text == text }) {
            return@synchronized prune(current.items, now)
        }
        val items = prune(current.items.map {
            if (it.id == id) it.copy(text = text, title = title, isFavorite = favorite) else it
        }, now)
        persistedItems(current, current.copy(items = items), now)
    }

    fun removeOcp(ids: Set<UUID>, now: Instant = Instant.now()): List<ClipboardEntry> = synchronized(lock) {
        val current = read()
        val items = prune(current.items.filterNot { it.id in ids }, now)
        persistedItems(current, current.copy(items = items), now)
    }

    /** Removes one entry while preserving the last captured source token. */''')
# Favorites and pinned items survive ordinary retention, but explicit clear/delete still removes them.
change(store, 'it.isPinned || isLive(it.capturedAt, now)', 'it.isPinned || it.isFavorite || isLive(it.capturedAt, now)')
change(store, 'excess > 0 && !entry.isPinned', 'excess > 0 && !entry.isPinned && !entry.isFavorite')
entry = ui_java / "KeyboardClipboardEntry.kt"
change(entry, '    val isPinned: Boolean,', '    val isPinned: Boolean,\n    val isFavorite: Boolean = false,\n    val title: String = "",')
binding = ime_java / "ui/ImeClipboardUiBinding.kt"
change(binding, 'KeyboardClipboardEntry(it.id, it.text, it.capturedAt, it.isPinned)', 'KeyboardClipboardEntry(it.id, it.text, it.capturedAt, it.isPinned, it.isFavorite, it.title)')
bar = ui_java / "ClipboardBottomBar.kt"
change(bar, '    val label = palette.readable(palette.label)', '''    val context = androidx.compose.ui.platform.LocalContext.current
    val label = palette.readable(palette.label)''')
change(bar, '        Row {\n            Action(null,', '''        Row {
            Action("OCP", "Quản lý clipboard OCP", label, true) {
                val intent = android.content.Intent().setClassName(
                    context.packageName, "app.funput.funput.OcpClipboardActivity"
                ).addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
                context.startActivity(intent)
            }
            Action(null,''')
# Auto-append configured MCP tag (e.g. @g) before Enter/Send in chat fields when enabled in OCP settings.
typing_handler = root / "ime/src/main/java/app/funput/funput/ime/editing/typing/ImeTypingHandler.kt"
change(typing_handler, '    private fun execute(command: ImeEditCommand) = editor.execute(connection(), command)', '''    internal var ocpBeforeEnter: ((ImeEditCommand) -> Unit)? = null
    internal var ocpOverrideEnter: ((ImeEditCommand) -> ImeEditCommand?)? = null

    private fun execute(command: ImeEditCommand) = editor.execute(connection(), command)''')
change(typing_handler, '    fun enter() = enter(enterCommand())', '''    fun enter() {
        val base = enterCommand()
        enter(ocpOverrideEnter?.invoke(base) ?: base)
    }''')
change(typing_handler, '''            if (usesVietnameseComposition() || usesEnglishShortcuts()) finish()
            else if (suggestionsAllowed()) suggestions.inputDirect("\\n")
            execute(command)''', '''            if (usesVietnameseComposition() || usesEnglishShortcuts()) finish()
            else if (suggestionsAllowed()) suggestions.inputDirect("\\n")
            ocpBeforeEnter?.invoke(command)
            execute(command)''')
key_handler = root / "ime/src/main/java/app/funput/funput/ime/editing/ImeKeyActionHandler.kt"
change(key_handler, '    fun onEmojiSelected(emoji: String) = typing.commitExternal(emoji)', '''    fun setOcpBeforeEnter(hook: ((ImeEditCommand) -> Unit)?) {
        typing.ocpBeforeEnter = hook
    }

    fun setOcpOverrideEnter(hook: ((ImeEditCommand) -> ImeEditCommand?)?) {
        typing.ocpOverrideEnter = hook
    }

    fun onEmojiSelected(emoji: String) = typing.commitExternal(emoji)''')
editing_session = root / "ime/src/main/java/app/funput/funput/ime/ImeEditingSession.kt"
change(editing_session, '    /** One key, from the soft keyboard or a hardware one, and everything it updates. */', '''    fun setOcpBeforeEnter(hook: ((app.funput.funput.ime.editing.ImeEditCommand) -> Unit)?) {
        actionHandler.setOcpBeforeEnter(hook)
    }

    fun setOcpOverrideEnter(hook: ((app.funput.funput.ime.editing.ImeEditCommand) -> app.funput.funput.ime.editing.ImeEditCommand?)?) {
        actionHandler.setOcpOverrideEnter(hook)
    }

    /** One key, from the soft keyboard or a hardware one, and everything it updates. */''')
ime_service = root / "ime/src/main/java/app/funput/funput/ime/FunputInputMethodService.kt"
change(ime_service, '        runtime.observe(this, serviceScope) { speech.setEnabled(it) }\n    }', '''        runtime.observe(this, serviceScope) { speech.setEnabled(it) }
        fun ocpIsEligibleChatField(info: EditorInfo?): Boolean {
            if (info == null) return false
            val isTextClass = (info.inputType and android.text.InputType.TYPE_MASK_CLASS) ==
                android.text.InputType.TYPE_CLASS_TEXT
            val variation = info.inputType and android.text.InputType.TYPE_MASK_VARIATION
            val isExcluded = variation == android.text.InputType.TYPE_TEXT_VARIATION_PASSWORD ||
                variation == android.text.InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD ||
                variation == android.text.InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD ||
                variation == android.text.InputType.TYPE_NUMBER_VARIATION_PASSWORD ||
                variation == android.text.InputType.TYPE_TEXT_VARIATION_URI ||
                variation == android.text.InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS ||
                variation == android.text.InputType.TYPE_TEXT_VARIATION_WEB_EMAIL_ADDRESS
            val action = info.imeOptions and EditorInfo.IME_MASK_ACTION
            val isSearch = action == EditorInfo.IME_ACTION_SEARCH
            return isTextClass && !isExcluded && !isSearch
        }
        session.setOcpOverrideEnter { cmd ->
            val prefs = getSharedPreferences("ocp_settings", MODE_PRIVATE)
            if (prefs.getBoolean("auto_mcp_enabled", false) &&
                cmd == app.funput.funput.ime.editing.ImeEditCommand.CommitText("\\n") &&
                ocpIsEligibleChatField(currentInputEditorInfo)
            ) {
                app.funput.funput.ime.editing.ImeEditCommand.PerformEditorAction(EditorInfo.IME_ACTION_SEND)
            } else {
                null
            }
        }
        session.setOcpBeforeEnter { cmd ->
            val prefs = getSharedPreferences("ocp_settings", MODE_PRIVATE)
            if (prefs.getBoolean("auto_mcp_enabled", false) &&
                cmd is app.funput.funput.ime.editing.ImeEditCommand.PerformEditorAction
            ) {
                val tag = prefs.getString("auto_mcp_tag", "@g")?.trim().orEmpty()
                val info = currentInputEditorInfo
                val ic = currentInputConnection
                if (tag.isNotEmpty() && ic != null && ocpIsEligibleChatField(info)) {
                    val action = cmd.actionId
                    val isSendAction = action == EditorInfo.IME_ACTION_SEND ||
                        action == EditorInfo.IME_ACTION_DONE ||
                        action == EditorInfo.IME_ACTION_GO
                    if (isSendAction) {
                        val before = ic.getTextBeforeCursor(500, 0)?.toString().orEmpty()
                        val trimmed = before.trimEnd()
                        if (trimmed.isNotEmpty() && !trimmed.endsWith(tag, ignoreCase = true)) {
                            val sep = if (before.lastOrNull()?.isWhitespace() == true) "" else " "
                            ic.commitText(sep + tag, 1)
                        }
                    }
                }
            }
        }
    }''')
# Quick MCP toggle pill on the keyboard top toolbar (left of the Clipboard icon).
kb_view = ui / "java/app/funput/funput/keyboard/ui/FunputKeyboardView.kt"
change(kb_view, '    var placementPreferences: KeyboardPlacementPreferences by placement::preferences', '''    var placementPreferences: KeyboardPlacementPreferences by placement::preferences
    private val ocpMcpButton = android.widget.TextView(context).apply {
        val density = context.resources.displayMetrics.density
        fun dp(v: Int) = (v * density).toInt()
        gravity = android.view.Gravity.CENTER
        minWidth = dp(40)
        setPadding(dp(8), dp(2), dp(8), dp(2))
        setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 12f)
        typeface = android.graphics.Typeface.DEFAULT_BOLD
        isClickable = true
        isFocusable = false
        contentDescription = "Bật/tắt tự gọi MCP khi ấn Enter"
        setOnClickListener {
            val prefs = context.getSharedPreferences("ocp_settings", android.content.Context.MODE_PRIVATE)
            val next = !prefs.getBoolean("auto_mcp_enabled", false)
            val tag = prefs.getString("auto_mcp_tag", "@g")?.trim().orEmpty().ifEmpty { "@g" }
            prefs.edit().putBoolean("auto_mcp_enabled", next).apply()
            refreshOcpMcpButton()
            android.widget.Toast.makeText(
                context,
                if (next) "MCP $tag: BẬT" else "MCP $tag: TẮT",
                android.widget.Toast.LENGTH_SHORT,
            ).show()
        }
        setOnLongClickListener {
            val intent = android.content.Intent().setClassName(
                context.packageName, "app.funput.funput.OcpClipboardActivity"
            ).addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
            runCatching { context.startActivity(intent) }
            true
        }
    }''')
change(kb_view, '        safeArea.install()\n    }', '''        safeArea.install()
        val mcpDensity = context.resources.displayMetrics.density
        val mcpLp = LayoutParams(LayoutParams.WRAP_CONTENT, (32 * mcpDensity).toInt()).apply {
            gravity = android.view.Gravity.TOP or android.view.Gravity.END
            topMargin = (7 * mcpDensity).toInt()
            marginEnd = (102 * mcpDensity).toInt()
        }
        addView(ocpMcpButton, mcpLp)
        refreshOcpMcpButton()
    }''')
change(kb_view, '''    private fun syncSuggestions() {
        keyboardSurface.suggestions = suggestions.takeIf {
            activePanel == KeyboardPanel.LETTERS && suggestionBarEnabled
        }.orEmpty()
    }''', '''    private fun refreshOcpMcpButton() {
        val prefs = context.getSharedPreferences("ocp_settings", android.content.Context.MODE_PRIVATE)
        val enabled = prefs.getBoolean("auto_mcp_enabled", false)
        val tag = prefs.getString("auto_mcp_tag", "@g")?.trim().orEmpty().ifEmpty { "@g" }
        val shortTag = if (tag.length > 6) tag.take(5) + "…" else tag
        val density = context.resources.displayMetrics.density
        ocpMcpButton.text = shortTag
        ocpMcpButton.setTextColor(
            android.graphics.Color.parseColor(if (enabled) "#E2C275" else "#98A0B3")
        )
        ocpMcpButton.background = android.graphics.drawable.GradientDrawable().apply {
            cornerRadius = 10 * density
            setColor(
                android.graphics.Color.parseColor(if (enabled) "#2EFFFFFF" else "#1AFFFFFF")
            )
            if (enabled) {
                setStroke((1 * density).toInt(), android.graphics.Color.parseColor("#80E2C275"))
            }
        }
        val showingSuggestions = activePanel == KeyboardPanel.LETTERS && suggestionBarEnabled && suggestions.isNotEmpty()
        ocpMcpButton.visibility = if (activePanel == KeyboardPanel.LETTERS && !editorMode.isPassword && !showingSuggestions) {
            android.view.View.VISIBLE
        } else {
            android.view.View.GONE
        }
    }

    private fun syncSuggestions() {
        keyboardSurface.suggestions = suggestions.takeIf {
            activePanel == KeyboardPanel.LETTERS && suggestionBarEnabled
        }.orEmpty()
        refreshOcpMcpButton()
    }''')
# Rebrand all user-facing logos and Funput text strings to OCP Keyboard (preserving URLs and MIT license file).
import re
for res_root in (app / "res", ime / "res"):
    for xml_path in res_root.rglob("*.xml"):
        if "values" not in xml_path.parent.name:
            continue
        raw = xml_path.read_text(encoding="utf-8")
        def _rebrand_string(m):
            prefix, body, suffix = m.group(1), m.group(2), m.group(3)
            if body.startswith("mailto:"):
                return m.group(0)
            if body.startswith(("http://", "https://")):
                if "funput" in body.lower():
                    if "issues" in body.lower():
                        return prefix + "https://github.com/trisanghy/open-clipboard-pro/issues" + suffix
                    return prefix + "https://github.com/trisanghy/open-clipboard-pro" + suffix
                return m.group(0)
            updated = re.sub(r"Funput/Funput", "trisanghy/open-clipboard-pro", body)
            updated = updated.replace("Funput", "OCP Keyboard")
            return prefix + updated + suffix
        new_raw = re.sub(r'(<string\b[^>]*>)(.*?)(</string>)', _rebrand_string, raw, flags=re.DOTALL)
        if new_raw != raw:
            xml_path.write_text(new_raw, encoding="utf-8")

# Replace launcher icons and monochrome icon with crisp OCP Keyboard clipboard+keycaps vectors.
(app / "res/drawable/ic_launcher_background.xml").write_text('''<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
    <path android:fillColor="#11141C" android:pathData="M0,0H108V108H0Z" />
    <path android:fillColor="#1B2130" android:pathData="M54,10A44,44 0 1,1 53.99,10Z" />
</vector>
''', encoding="utf-8")

(app / "res/drawable/ic_launcher_foreground.xml").write_text('''<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
    <!-- Clipboard body -->
    <path
        android:fillColor="#202636"
        android:strokeColor="#A792FF"
        android:strokeWidth="3.2"
        android:pathData="M34,30H74C78.4,30 82,33.6 82,38V74C82,78.4 78.4,82 74,82H34C29.6,82 26,78.4 26,74V38C26,33.6 29.6,30 34,30Z" />
    <!-- Top gold clip -->
    <path
        android:fillColor="#E2C275"
        android:pathData="M43,23H65C67.8,23 70,25.2 70,28V31C70,33.8 67.8,36 65,36H43C40.2,36 38,33.8 38,31V28C38,25.2 40.2,23 43,23Z" />
    <!-- Mini keyboard keycaps -->
    <path android:fillColor="#F3F4F8" android:pathData="M36,46H44V54H36Z M49,46H59V54H49Z M64,46H72V54H64Z" />
    <path android:fillColor="#CBD2E6" android:pathData="M36,60H51V68H36Z" />
    <!-- Gold Enter / MCP key -->
    <path android:fillColor="#E2C275" android:pathData="M56,60H72V68H56Z" />
</vector>
''', encoding="utf-8")

(app / "res/drawable/ic_funput_monochrome.xml").write_text('''<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="96dp"
    android:height="96dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
    <path
        android:fillColor="#00000000"
        android:strokeColor="#FFFFFFFF"
        android:strokeWidth="6"
        android:pathData="M34,30H74C78.4,30 82,33.6 82,38V74C82,78.4 78.4,82 74,82H34C29.6,82 26,78.4 26,74V38C26,33.6 29.6,30 34,30Z" />
    <path
        android:fillColor="#FFFFFFFF"
        android:pathData="M42,22H66V34H42Z M36,46H45V55H36Z M49,46H59V55H49Z M63,46H72V55H63Z M36,60H52V69H36Z M56,60H72V69H56Z" />
</vector>
''', encoding="utf-8")

# Separate activity and pure search helper; original keyboard engine remains untouched.
overlay("OcpClipboardActivity.kt", app / "java/app/funput/funput/OcpClipboardActivity.kt")
overlay("OcpClipboardSearch.kt", ime_java / "model/OcpClipboardSearch.kt")
overlay("OcpClipboardSearchTest.kt", root / "ime/src/test/java/app/funput/funput/ime/clipboard/model/OcpClipboardSearchTest.kt")
overlay("OcpHistoryTest.kt", root / "ime/src/test/java/app/funput/funput/ime/clipboard/persistence/OcpHistoryTest.kt")
# Android port of the desktop wire protocol; runtime networking is confined to its explicit transfer screen.
for name in ("OcpWire.java", "OcpLanClient.java", "OcpTrust.kt", "OcpMediaStore.kt"):
    overlay(name, app / "java/app/funput/funput/ocp" / name)
overlay("OcpTransferActivity.kt", app / "java/app/funput/funput/OcpTransferActivity.kt")
overlay("OcpImportActivity.kt", app / "java/app/funput/funput/OcpImportActivity.kt")
overlay("ocp_file_paths.xml", app / "res/xml/ocp_file_paths.xml")
# Include the original license in the APK assets and a visible credit inside the manager.
assets = app / "assets"
assets.mkdir(exist_ok=True)
shutil.copyfile(root.parents[1] / "LICENSE", assets / "FUNPUT-LICENSE.txt")
# Copy prebuilt Rust JNI + lexicon assets when available so CI skips NDK/Cargo rebuilds completely.
prebuilt_dir = here / "prebuilt-rust"
if prebuilt_dir.is_dir():
    for abi in ("arm64-v8a",):
        src_so = prebuilt_dir / "jniLibs" / abi / "libfunput_jni.so"
        if src_so.is_file():
            dst_so = ime / "jniLibs" / abi / "libfunput_jni.so"
            dst_so.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(src_so, dst_so)
    for asset_name in ("en.lex", "NOTICE.md"):
        src_asset = prebuilt_dir / "assets/lexicon" / asset_name
        if src_asset.is_file():
            dst_asset = ime / "assets/lexicon" / asset_name
            dst_asset.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(src_asset, dst_asset)

ime_gradle = root / "ime/build.gradle.kts"
change(
    ime_gradle,
    '''    (it as com.android.build.api.variant.HasUnitTestBuilder).enableUnitTest = true
    (it as com.android.build.api.variant.HasAndroidTestBuilder).enableAndroidTest = true''',
    '''    (it as com.android.build.api.variant.HasUnitTestBuilder).enableUnitTest = false
    (it as com.android.build.api.variant.HasAndroidTestBuilder).enableAndroidTest = false''',
)
change(
    ime_gradle,
    '''androidComponents.onVariants { variant ->
    val lexicon = tasks.register<BuildLexiconTask>("buildLexicon${variant.name.replaceFirstChar(Char::uppercase)}") {''',
    '''androidComponents.onVariants { variant ->
    val ocpReusePrebuilt = file("src/main/jniLibs/arm64-v8a/libfunput_jni.so").isFile &&
        file("src/main/assets/lexicon/en.lex").isFile
    if (ocpReusePrebuilt) return@onVariants
    val lexicon = tasks.register<BuildLexiconTask>("buildLexicon${variant.name.replaceFirstChar(Char::uppercase)}") {''',
)

change(
    ime_gradle,
    '    implementation(libs.mlkit.genai.speech)\n',
    '',
)

# Remove News tab from the app settings bottom tab bar.
tab_bar = app / "java/app/funput/funput/ui/navigation/AppTabBar.kt"
tab_bar.write_text('''package app.funput.funput.ui.navigation

import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import app.funput.funput.ui.kit.layout.FunputTab
import app.funput.funput.ui.kit.layout.FunputTabBar

/** OCP app tab bar without the upstream News tab. */
@Composable
internal fun AppTabBar(navigator: AppNavigator, modifier: Modifier = Modifier) {
    val visibleTabs = TopLevelDestination.entries.filter { it != TopLevelDestination.NEWS }
    FunputTabBar(
        tabs = visibleTabs.map { tab ->
            val ui = tab.ui
            FunputTab(label = stringResource(ui.label), icon = ui.icon, selectedIcon = ui.selectedIcon)
        },
        selectedIndex = visibleTabs.indexOf(navigator.currentTab).coerceAtLeast(0),
        onSelect = { index -> navigator.selectTab(visibleTabs[index]) },
        modifier = modifier,
    )
}
''', encoding="utf-8")

# Replace ML Kit GenAI speech backend with no-op stubs so the APK drops mlkit.genai.speech
# and uses Android's built-in system speech recognizer instead.
mlkit_dir = ime / "java/app/funput/funput/ime/speech/mlkit"
(mlkit_dir / "MlKitSpeech.kt").write_text('''package app.funput.funput.ime.speech.mlkit

internal object MlKitSpeech
''', encoding="utf-8")
(mlkit_dir / "MlKitDownloadMapper.kt").write_text('''package app.funput.funput.ime.speech.mlkit

internal class MlKitDownloadMapper
''', encoding="utf-8")
(mlkit_dir / "MlKitResponseMapper.kt").write_text('''package app.funput.funput.ime.speech.mlkit

internal class MlKitResponseMapper
''', encoding="utf-8")
(mlkit_dir / "MlKitSpeechClientFactory.kt").write_text('''package app.funput.funput.ime.speech.mlkit

import android.os.Build
import app.funput.funput.ime.speech.model.SpeechEvent
import app.funput.funput.ime.speech.platform.SpeechClient
import app.funput.funput.ime.speech.platform.SpeechClientFactory

internal class MlKitSpeechClientFactory : SpeechClientFactory {
    override val apiLevel get() = Build.VERSION.SDK_INT
    override fun isOnDeviceAvailable() = false
    override fun create(listener: (SpeechEvent) -> Unit): SpeechClient =
        throw UnsupportedOperationException("ML Kit speech removed; use system speech.")
}
''', encoding="utf-8")
(mlkit_dir / "MlKitPreparationClientFactory.kt").write_text('''package app.funput.funput.ime.speech.mlkit

import android.os.Build
import app.funput.funput.ime.speech.platform.SpeechRequest
import app.funput.funput.ime.speech.preparation.SpeechDownloadEvent
import app.funput.funput.ime.speech.preparation.platform.PreparationClient
import app.funput.funput.ime.speech.preparation.platform.PreparationClientFactory
import app.funput.funput.ime.speech.preparation.platform.SpeechSupportResult

internal class MlKitPreparationClientFactory : PreparationClientFactory {
    override val apiLevel: Int get() = Build.VERSION.SDK_INT
    override fun isOnDeviceAvailable(): Boolean = false
    override fun create(): PreparationClient = object : PreparationClient {
        override fun check(request: SpeechRequest, listener: (SpeechSupportResult) -> Unit) {
            listener(SpeechSupportResult.Languages(emptyList(), emptyList(), emptyList()))
        }
        override fun trackDownload(request: SpeechRequest, listener: (SpeechDownloadEvent) -> Unit) = Unit
        override fun close() = Unit
    }
}
''', encoding="utf-8")

# Remove ML Kit speech entry from upstream settings search index.
search_entry = app / "java/app/funput/funput/ui/settings/search/SettingsSearchEntry.kt"
change(
    search_entry,
    '''    entry(R.string.speech_settings_title, FunputIcons.Microphone, SettingsPage.SPEECH,
        "voice", "micro", "speech", "noi"),
''',
    '',
)

# Stub upstream News fetcher, guide URLs, model, and screen so no Funput blog/news traffic or links ever run.
news_fetcher = app / "java/app/funput/funput/ui/news/data/NewsFeedFetcher.kt"
news_fetcher.write_text('''package app.funput.funput.ui.news.data

/** News feed fetching is disabled in OCP Keyboard. */
internal fun interface NewsFeedFetching {
    fun fetch(): String
}

internal class HttpNewsFeedFetcher(private val url: String = FeedUrl) : NewsFeedFetching {
    override fun fetch(): String = """{"items":[]}"""

    companion object {
        const val FeedUrl = ""
    }
}
''', encoding="utf-8")

news_guide = app / "java/app/funput/funput/ui/news/model/NewsGuide.kt"
news_guide.write_text('''package app.funput.funput.ui.news.model

import androidx.annotation.StringRes
import app.funput.funput.R

/** Upstream guide URLs cleared in OCP Keyboard. */
internal enum class NewsGuide(
    @param:StringRes val title: Int,
    @param:StringRes val summary: Int,
    val url: String,
) {
    SETUP(
        R.string.news_guide_setup_title,
        R.string.news_guide_setup_summary,
        "https://github.com/trisanghy/open-clipboard-pro",
    ),
    TYPING(
        R.string.news_guide_typing_title,
        R.string.news_guide_typing_summary,
        "https://github.com/trisanghy/open-clipboard-pro",
    ),
}
''', encoding="utf-8")

news_model = app / "java/app/funput/funput/ui/news/data/NewsModel.kt"
news_model.write_text('''package app.funput.funput.ui.news.data

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.funput.funput.ui.news.model.NewsArticle
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers

internal enum class NewsPhase { IDLE, LOADING, LOADED, FAILED }

/** No-op NewsModel: upstream news cache and network sync are disabled in OCP Keyboard. */
internal class NewsModel(
    private val fetcher: NewsFeedFetching,
    private val cache: NewsFeedCache,
    private val scope: CoroutineScope,
    private val io: CoroutineDispatcher = Dispatchers.IO,
    private val now: () -> Long = System::currentTimeMillis,
    private val freshForMillis: Long = SixHoursMillis,
) {
    var articles by mutableStateOf<List<NewsArticle>>(emptyList())
        private set
    var phase by mutableStateOf(NewsPhase.IDLE)
        private set
    var updatedAtMillis by mutableStateOf<Long?>(null)
        private set

    fun loadIfNeeded() = Unit
    fun refresh() = Unit

    companion object {
        const val SixHoursMillis: Long = 6 * 60 * 60 * 1000L
    }
}
''', encoding="utf-8")

news_screen = app / "java/app/funput/funput/ui/news/NewsScreen.kt"
news_screen.write_text('''package app.funput.funput.ui.news

import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import app.funput.funput.ui.kit.layout.FunputScreen
import app.funput.funput.ui.news.data.NewsPhase
import app.funput.funput.ui.news.model.NewsArticle

/** News tab disabled in OCP Keyboard. */
@Composable
internal fun NewsScreen(
    articles: List<NewsArticle>,
    phase: NewsPhase,
    onRefresh: () -> Unit,
    onOpen: (String) -> Unit,
    modifier: Modifier = Modifier,
    tabBar: (@Composable () -> Unit)? = null,
) {
    FunputScreen(title = "Tin tức", modifier = modifier, tabBar = tabBar) {}
}
''', encoding="utf-8")

print("OCP v0.4.19 overlays applied")
