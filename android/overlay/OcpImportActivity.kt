package app.funput.funput
import android.app.Activity
import android.app.AlertDialog
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.view.WindowManager
import android.widget.Toast
import app.funput.funput.ime.clipboard.model.ClipboardEntry
import app.funput.funput.ime.clipboard.persistence.ClipboardHistoryStore
import app.funput.funput.ime.settings.ClipboardSettings
import app.funput.funput.ocp.OcpMediaStore
import java.util.UUID
import java.util.concurrent.Executors
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking

/** Sharesheet target: never save an incoming intent until the user explicitly confirms. */
class OcpImportActivity: Activity(){
    private val worker=Executors.newSingleThreadExecutor()
    override fun onCreate(savedInstanceState:Bundle?){
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        if(intent.action!=Intent.ACTION_SEND){finish();return}
        if(intent.clipData?.description?.extras?.getBoolean("android.content.extra.IS_SENSITIVE")==true){finish();return}
        @Suppress("DEPRECATION")
        val uri=intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
        val text=intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
        if(uri?.scheme!="content" && (text.isNullOrEmpty()||text.length>100_000)){finish();return}
        AlertDialog.Builder(this).setTitle("Nhập vào Open Clipboard Pro?")
            .setMessage("Dữ liệu sẽ lưu riêng trên điện thoại, không tự gửi đi. Không nhập mật khẩu hoặc OTP.")
            .setNegativeButton("Hủy"){_,_->finish()}
            .setOnCancelListener{finish()}
            .setPositiveButton("Lưu"){_,_->
                worker.execute{
                    val ok=runCatching{
                        if(uri?.scheme=="content")OcpMediaStore(applicationContext).importUri(contentResolver,uri)
                        else{
                            val value=requireNotNull(text);require(value.length in 1..100_000)
                            val p=runBlocking{ClipboardSettings(applicationContext).preferences.first()}
                            check(p.enabled)
                            check(ClipboardHistoryStore.from(applicationContext,p.expiry)
                                .recordCopy(ClipboardEntry(text=value,sourceToken="ocp-share-"+UUID.randomUUID())).any{it.text==value})
                        }
                    }.isSuccess
                    runOnUiThread{if(!isDestroyed){Toast.makeText(this,if(ok)"Đã lưu vào OCP" else "Không lưu được / vượt giới hạn",Toast.LENGTH_SHORT).show();finish()}}
                }
            }.show()
    }
    override fun onDestroy(){worker.shutdownNow();super.onDestroy()}
}
