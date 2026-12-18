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
change(gradle, '?: 27', '?: 200')
change(gradle, '?: "1.2026.70"', '?: "0.2.0"')
change(gradle, '"app.funput.funput${applicationIdSuffix.orEmpty()}"', '"io.github.trisanghy.ocp${applicationIdSuffix.orEmpty()}"')
change(app / "res/values/strings.xml", '<string name="app_name">Funput</string>', '<string name="app_name">OCP Keyboard</string>')
change(ime / "res/values/strings.xml", '<string name="funput_ime_name" translatable="false">Funput</string>', '<string name="funput_ime_name" translatable="false">OCP Keyboard</string>')
manifest = app / "AndroidManifest.xml"
change(manifest, 'android:allowBackup="true"', 'android:allowBackup="false"')
change(manifest, '        <activity\n            android:name=".MainActivity"', '''        <activity
            android:name="app.funput.funput.OcpClipboardActivity"
            android:exported="false"
            android:theme="@android:style/Theme.Material.Light.NoActionBar"
            android:windowSoftInputMode="adjustResize" />
        <activity
            android:name=".MainActivity"''')
# This version is local-only. Keep upstream IME permission removal and remove app's Internet permission.
change(manifest, '    <uses-permission android:name="android.permission.INTERNET" />', '')
model = ime_java / "model/ClipboardEntry.kt"
change(model, '    val sourceToken: String,', '    val sourceToken: String,\n    val isFavorite: Boolean = false,\n    val title: String = "",')
codec = ime_java / "persistence/ClipboardHistoryJsonCodec.kt"
change(codec, '        .put("sourceToken", entry.sourceToken)', '        .put("sourceToken", entry.sourceToken)\n        .put("isFavorite", entry.isFavorite)\n        .put("title", entry.title)')
change(codec, '        sourceToken = json.getString("sourceToken"),', '        sourceToken = json.getString("sourceToken"),\n        isFavorite = json.optBoolean("isFavorite", false),\n        title = json.optString("title", ""),')
store = ime_java / "persistence/ClipboardHistoryStore.kt"
change(store, '        val items = prune(listOf(entry) + current.items.filter { it.text != entry.text }, now)', '''        val previous = current.items.firstOrNull { it.text == entry.text }
        val merged = if (previous == null) entry else entry.copy(
            id = previous.id, isPinned = previous.isPinned || entry.isPinned,
            isFavorite = previous.isFavorite || entry.isFavorite, title = previous.title,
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
# Separate activity and pure search helper; original keyboard engine remains untouched.
overlay("OcpClipboardActivity.kt", app / "java/app/funput/funput/OcpClipboardActivity.kt")
overlay("OcpClipboardSearch.kt", ime_java / "model/OcpClipboardSearch.kt")
overlay("OcpClipboardSearchTest.kt", root / "ime/src/test/java/app/funput/funput/ime/clipboard/model/OcpClipboardSearchTest.kt")
overlay("OcpHistoryTest.kt", root / "ime/src/test/java/app/funput/funput/ime/clipboard/persistence/OcpHistoryTest.kt")
# Include the original license in the APK assets and a visible credit inside the manager.
assets = app / "assets"
assets.mkdir(exist_ok=True)
shutil.copyfile(root.parents[1] / "LICENSE", assets / "FUNPUT-LICENSE.txt")
print("OCP v0.2.0 overlays applied")
