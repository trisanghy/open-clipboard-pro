$ErrorActionPreference = 'Stop'
$script:CurrentArch = ''
function Stage([string]$Name) {
  Write-Host ("STAGE " + $script:CurrentArch + " " + $Name)
  if ($script:CurrentArch) { Set-Content -LiteralPath (Join-Path $PWD ("dist/windows-" + $script:CurrentArch + "-stage.txt")) -Value $Name -Encoding utf8 }
}
if ($env:GITHUB_ACTIONS -ne 'true') { throw 'This smoke test is intended only for an isolated CI runner.' }
Add-Type -AssemblyName System.Drawing
Add-Type @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class OCPTest {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left,Top,Right,Bottom; }
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr FindWindow(string cls,string title);
  [DllImport("user32.dll")] public static extern IntPtr GetDlgItem(IntPtr h,int id);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h,uint m,IntPtr w,IntPtr l);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr SendMessage(IntPtr h,uint m,IntPtr w,IntPtr l);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr SendMessage(IntPtr h,uint m,IntPtr w,string l);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr SendMessage(IntPtr h,uint m,IntPtr w,StringBuilder l);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h,out RECT r);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h,IntPtr dc,uint flags);
}
'@
function Wait-For([scriptblock]$Condition,[string]$What) {
  for ($i=0;$i -lt 50;$i++) {
    if (& $Condition) { return }
    Start-Sleep -Milliseconds 200
  }
  throw "Timed out: $What"
}
function Cmd([IntPtr]$h,[int]$id) {
  if (![OCPTest]::PostMessage($h,0x111,[IntPtr]$id,[IntPtr]::Zero)) { throw "Post command $id failed" }
}
function Copy-Check([IntPtr]$h,[string]$Expected,[string]$What) {
  # SendMessage is synchronous: the test must not read the clipboard before copy finishes.
  [void][OCPTest]::SendMessage($h,0x111,[IntPtr]103,[IntPtr]::Zero)
  try { Wait-For { (Get-Clipboard -Raw) -eq $Expected } $What }
  catch {
    $actual=Get-Clipboard -Raw
    $sel=[OCPTest]::SendMessage([OCPTest]::GetDlgItem($h,101),0x188,[IntPtr]::Zero,[IntPtr]::Zero)
    throw "$What failed. Selected row: $sel. Actual fixture: '$actual'. Expected fixture: '$Expected'."
  }
}
function Count-Items([IntPtr]$h) { [OCPTest]::SendMessage([OCPTest]::GetDlgItem($h,101),0x18B,[IntPtr]::Zero,[IntPtr]::Zero).ToInt64() }
function Editor-Window { [OCPTest]::FindWindow('OpenClipboardProEditor',[NullString]::Value) }
function Capture-Window([IntPtr]$h,[string]$name) {
  try {
    $r=New-Object OCPTest+RECT
    if (![OCPTest]::GetWindowRect($h,[ref]$r)) { throw 'No window bounds' }
    $w=$r.Right-$r.Left; $height=$r.Bottom-$r.Top
    if ($w -lt 200 -or $height -lt 150 -or $w -gt 4096 -or $height -gt 4096) { throw 'Invalid bounds' }
    $bmp=[System.Drawing.Bitmap]::new($w,$height)
    $g=[System.Drawing.Graphics]::FromImage($bmp)
    try {
      $dc=$g.GetHdc()
      try { $printed=[OCPTest]::PrintWindow($h,$dc,0) } finally { $g.ReleaseHdc($dc) }
      if (!$printed) { throw 'PrintWindow unavailable' }
      $colors=[System.Collections.Generic.HashSet[int]]::new()
      for($x=10;$x -lt $w;$x+=13) { for($y=10;$y -lt $height;$y+=13) { [void]$colors.Add($bmp.GetPixel($x,$y).ToArgb()) } }
      if($colors.Count -lt 5) { throw 'Blank window capture' }
      $bmp.Save((Join-Path $PWD "dist/$name.png"),[System.Drawing.Imaging.ImageFormat]::Png)
    } finally { $g.Dispose();$bmp.Dispose() }
  } catch { Write-Warning "Screenshot $name unavailable: $_" }
}
foreach ($arch in @('i686','x86_64')) {
  $script:CurrentArch = $arch
  Stage 'self-test-start'
  $env:OCP_CI_DATA_DIR = Join-Path $env:RUNNER_TEMP ('ocp-' + $arch + '-' + [Guid]::NewGuid().ToString('N'))
  New-Item -ItemType Directory -Path $env:OCP_CI_DATA_DIR | Out-Null
  $exe=(Resolve-Path "dist/OpenClipboardPro-$arch.exe").Path
  Write-Host "BEGIN $arch self-test"
  $test=Start-Process -FilePath $exe -ArgumentList '--self-test' -PassThru
  if (!$test.WaitForExit(30000)) {
    Stop-Process -Id $test.Id -Force -ErrorAction SilentlyContinue
    throw "Serialization/DPAPI test timed out for $arch"
  }
  if ($test.ExitCode -ne 0) { throw "Serialization/DPAPI test failed for $arch : $($test.ExitCode)" }
  Stage 'self-test-pass'
  Write-Host "PASS $arch self-test"
  $p=$null
  try {
    Stage 'ui-process-start'
    Write-Host "BEGIN $arch UI launch"
    $p=Start-Process -FilePath $exe -PassThru
    Wait-For { !$p.HasExited -and [OCPTest]::FindWindow('OpenClipboardProWin32',[NullString]::Value) -ne [IntPtr]::Zero } "launch $arch"
    $h=[OCPTest]::FindWindow('OpenClipboardProWin32',[NullString]::Value)
    Stage 'window-ready'
    Wait-For { (Count-Items $h) -eq 0 } "isolated empty history $arch"
    # QR manager starts closed/inactive and opens as a native themed window without exposing history.
    Stage 'qr-open-command'
    [void][OCPTest]::SendMessage($h,0x111,[IntPtr]615,[IntPtr]::Zero)
    Wait-For { [OCPTest]::FindWindow('OCPPhoneManager',[NullString]::Value) -ne [IntPtr]::Zero } "QR manager $arch"
    $qr=[OCPTest]::FindWindow('OCPPhoneManager',[NullString]::Value)
    Stage 'qr-window-ready'
    foreach($id in @(2800,2801,2802,2803,2804,2805,2806,2807)){if([OCPTest]::GetDlgItem($qr,$id) -eq [IntPtr]::Zero){throw "Missing QR control $id $arch"}}
    Capture-Window $qr "windows-$arch-qr-manager"
    Stage 'qr-captured'
    [void][OCPTest]::SendMessage($qr,0x111,[IntPtr]2807,[IntPtr]::Zero)
    Wait-For { [OCPTest]::FindWindow('OCPPhoneManager',[NullString]::Value) -eq [IntPtr]::Zero } "QR close $arch"
    Stage 'qr-closed'
    # Actual settings window and all eight pages (not tray menu).
    Capture-Window $h "windows-$arch-empty"
    Stage 'empty-captured'
    [void][OCPTest]::SendMessage($h,0x111,[IntPtr]604,[IntPtr]::Zero)
    Wait-For { [OCPTest]::FindWindow('OCPSettings',[NullString]::Value) -ne [IntPtr]::Zero } "settings window $arch"
    $settings=[OCPTest]::FindWindow('OCPSettings',[NullString]::Value)
    Stage 'settings-window-ready'
    $pages=@('general','appearance','sounds','shortcuts','privacy','data','updates','about')
    $controls=@(2011,2030,2100,2140,2160,2180,2184,2188)
    Stage 'settings-pages-start'
    for($page=0;$page -lt 8;$page++){
      [void][OCPTest]::SendMessage($settings,0x111,[IntPtr](2000+$page),[IntPtr]::Zero)
      if ([OCPTest]::GetDlgItem($settings,$controls[$page]) -eq [IntPtr]::Zero){throw "Missing Settings control: $($pages[$page]) $arch"}
      if ($arch -eq 'x86_64'){Capture-Window $settings "windows-$arch-settings-$($pages[$page])"}
    }
    # Exercise the actual appearance action, not just a picture.
    [void][OCPTest]::SendMessage($settings,0x111,[IntPtr]2001,[IntPtr]::Zero)
    [void][OCPTest]::SendMessage($settings,0x111,[IntPtr]2030,[IntPtr]::Zero)
    $theme=(Get-ItemProperty -Path HKCU:\Software\OpenClipboardPro -Name Theme).Theme
    if($theme -ne 0){throw "Appearance setting did not persist $arch"}
    Capture-Window $settings "windows-$arch-settings-light"
    Stage 'settings-light-captured'
    [void][OCPTest]::SendMessage($settings,0x111,[IntPtr]2031,[IntPtr]::Zero)
    [void][OCPTest]::SendMessage($settings,0x111,[IntPtr]2010,[IntPtr]::Zero)
    Wait-For { [OCPTest]::FindWindow('OCPSettings',[NullString]::Value) -eq [IntPtr]::Zero } "settings close $arch"
    Stage 'settings-closed'
    $initial=Count-Items $h
    $token=[Guid]::NewGuid().ToString('N')
    $a="OCP $arch pinned $token — tiếng Việt"
    $b="OCP $arch recent $token"
    $edited="OCP $arch edited $token — ghi chú"
    Stage 'clipboard-first-start'
    Set-Clipboard -Value $a
    Wait-For { (Count-Items $h) -gt $initial } "clipboard capture $arch"
    Cmd $h 111
    Start-Sleep -Milliseconds 700
    $n=Count-Items $h
    Stage 'clipboard-second-start'
    Set-Clipboard -Value $b
    Wait-For { (Count-Items $h) -gt $n } "second clipboard capture $arch"
    Copy-Check $h $a "pinned item remains first $arch"
    Stage 'editor-open-start'
    Cmd $h 112
    Wait-For { (Editor-Window) -ne [IntPtr]::Zero } "editor $arch"
    $editor=Editor-Window
    [void][OCPTest]::SendMessage([OCPTest]::GetDlgItem($editor,1),0xC,[IntPtr]::Zero,$edited)
    Cmd $editor 2
    Wait-For { (Editor-Window) -eq [IntPtr]::Zero } "save edited item $arch"
    Copy-Check $h $edited "edited clipboard payload $arch"
    Stage 'history-capture-start'
    Capture-Window $h "windows-$arch-history"
    [void][OCPTest]::SendMessage($h,0x111,[IntPtr]603,[IntPtr]::Zero)
    Wait-For { [OCPTest]::FindWindow('OCPNativePreview',[NullString]::Value) -ne [IntPtr]::Zero } "native preview $arch"
    $preview=[OCPTest]::FindWindow('OCPNativePreview',[NullString]::Value)
    $previewText=[System.Text.StringBuilder]::new(2048)
    [void][OCPTest]::SendMessage([OCPTest]::GetDlgItem($preview,2),0xD,[IntPtr]2048,$previewText)
    if($previewText.ToString() -ne $edited){throw "Preview payload mismatch $arch"}
    Capture-Window $preview "windows-$arch-preview"
    Stage 'preview-captured'
    [void][OCPTest]::SendMessage($preview,0x111,[IntPtr]1,[IntPtr]::Zero)
    [void][OCPTest]::SendMessage($h,0x111,[IntPtr]118,[IntPtr]::Zero)
    Wait-For { [OCPTest]::FindWindow('OCPNotesManager',[NullString]::Value) -ne [IntPtr]::Zero } "notes manager $arch"
    $manager=[OCPTest]::FindWindow('OCPNotesManager',[NullString]::Value)
    Stage 'notes-manager-ready'
    Capture-Window $manager "windows-$arch-notes-manager"
    Stage 'notes-captured'
    [void][OCPTest]::SendMessage($manager,0x111,[IntPtr]5,[IntPtr]::Zero)
    Stage 'notes-close-command'
    # Validate real clipboard contents after combining two selected rows.
    $list=[OCPTest]::GetDlgItem($h,101)
    [void][OCPTest]::SendMessage($list,0x185,[IntPtr]1,[IntPtr]0)
    [void][OCPTest]::SendMessage($list,0x185,[IntPtr]1,[IntPtr]1)
    if([OCPTest]::SendMessage($list,0x190,[IntPtr]::Zero,[IntPtr]::Zero).ToInt64() -ne 2){throw "Multi-selection count mismatch $arch"}
    Copy-Check $h ($edited + "`r`n" + $b) "combined clipboard text $arch"
    Stage 'multi-selection-pass'
    # Queue integration: add two distinct rows, reorder and remove one via native controls.
    $list=[OCPTest]::GetDlgItem($h,101)
    [void][OCPTest]::SendMessage($list,0x185,[IntPtr]::Zero,[IntPtr](-1))
    [void][OCPTest]::SendMessage($list,0x185,[IntPtr]1,[IntPtr]0)
    [void][OCPTest]::SendMessage($list,0x19E,[IntPtr]0,[IntPtr]::Zero)
    [void][OCPTest]::SendMessage($h,0x111,[IntPtr]115,[IntPtr]::Zero)
    [void][OCPTest]::SendMessage($list,0x185,[IntPtr]::Zero,[IntPtr](-1))
    [void][OCPTest]::SendMessage($list,0x185,[IntPtr]1,[IntPtr]1)
    [void][OCPTest]::SendMessage($list,0x19E,[IntPtr]1,[IntPtr]::Zero)
    [void][OCPTest]::SendMessage($h,0x111,[IntPtr]115,[IntPtr]::Zero)
    Stage 'queue-add-pass'
    # The main queue tab displays a real synchronized list instead of opening a popup.
    [void][OCPTest]::SendMessage($h,0x111,[IntPtr]602,[IntPtr]::Zero)
    $inline=[OCPTest]::GetDlgItem($h,617)
    if($inline -eq [IntPtr]::Zero -or [OCPTest]::SendMessage($inline,0x18B,[IntPtr]::Zero,[IntPtr]::Zero).ToInt64() -ne 2){throw "Inline queue count mismatch $arch"}
    Capture-Window $h "windows-$arch-queue"
    Stage 'queue-captured'
    [void][OCPTest]::SendMessage($h,0x111,[IntPtr]600,[IntPtr]::Zero)
    # FindWindow can see the top-level HWND before WM_CREATE creates its listbox.
    # Complete the open command synchronously, then verify the child HWND and exact contents.
    [void][OCPTest]::SendMessage($h,0x111,[IntPtr]119,[IntPtr]::Zero)
    Wait-For {
      $candidate=[OCPTest]::FindWindow('OCPQueueWindow',[NullString]::Value)
      $candidate -ne [IntPtr]::Zero -and [OCPTest]::GetDlgItem($candidate,800) -ne [IntPtr]::Zero
    } "queue window and listbox $arch"
    $q=[OCPTest]::FindWindow('OCPQueueWindow',[NullString]::Value)
    Stage 'queue-window-ready'
    $ql=[OCPTest]::GetDlgItem($q,800)
    $queueCount=[OCPTest]::SendMessage($ql,0x18B,[IntPtr]::Zero,[IntPtr]::Zero).ToInt64()
    if($queueCount -ne 2){throw "Queue count mismatch ${arch}: expected 2, got $queueCount (list HWND $ql)"}
    $queueFirst=[System.Text.StringBuilder]::new(2048)
    $queueSecond=[System.Text.StringBuilder]::new(2048)
    [void][OCPTest]::SendMessage($ql,0x189,[IntPtr]0,$queueFirst)
    [void][OCPTest]::SendMessage($ql,0x189,[IntPtr]1,$queueSecond)
    if(!$queueFirst.ToString().Contains($edited) -or !$queueSecond.ToString().Contains($b)){throw "Queue initial order/content mismatch $arch"}
    [void][OCPTest]::SendMessage($ql,0x186,[IntPtr]1,[IntPtr]::Zero)
    [void][OCPTest]::SendMessage($q,0x111,[IntPtr]801,[IntPtr]::Zero)
    $queueText=[System.Text.StringBuilder]::new(2048)
    [void][OCPTest]::SendMessage($ql,0x189,[IntPtr]0,$queueText)
    if(!$queueText.ToString().Contains($b)){throw "Queue reorder mismatch $arch"}
    [void][OCPTest]::SendMessage($q,0x111,[IntPtr]803,[IntPtr]::Zero)
    Stage 'queue-remove-pass'
    if([OCPTest]::SendMessage($ql,0x18B,[IntPtr]::Zero,[IntPtr]::Zero).ToInt64() -ne 1){throw "Queue removal mismatch $arch"}

    Stage 'queue-close-command'
    [void][OCPTest]::SendMessage($q,0x111,[IntPtr]806,[IntPtr]::Zero)
    Stage 'queue-close-sent'
    Wait-For { [OCPTest]::FindWindow('OCPQueueWindow',[NullString]::Value) -eq [IntPtr]::Zero } "queue window close $arch"
    [void][OCPTest]::SendMessage($h,0x111,[IntPtr]117,[IntPtr]::Zero)
    [void][OCPTest]::SendMessage($list,0x185,[IntPtr]::Zero,[IntPtr](-1))
    [void][OCPTest]::SendMessage($list,0x185,[IntPtr]1,[IntPtr]0)
    [void][OCPTest]::SendMessage($list,0x19E,[IntPtr]0,[IntPtr]::Zero)

    Stage 'floating-note-start'
    Cmd $h 113
    Wait-For { (Editor-Window) -ne [IntPtr]::Zero } "floating note $arch"
    $editor=Editor-Window

    Stage 'quit-start'
    Cmd $h 500
    Wait-For { $p.HasExited } "clean shutdown $arch"
    Stage 'quit-pass'
    Stage 'restore-start'
    $p=Start-Process -FilePath $exe -PassThru
    Wait-For { (Editor-Window) -ne [IntPtr]::Zero } "floating note restoration $arch"
    $editor=Editor-Window
    $text=[System.Text.StringBuilder]::new(2048)
    [void][OCPTest]::SendMessage([OCPTest]::GetDlgItem($editor,1),0xD,[IntPtr]2048,$text)
    if($text.ToString() -ne $edited) { throw "Restored note content mismatch $arch" }
    Stage 'restore-pass'
    [void][OCPTest]::PostMessage($editor,0x10,[IntPtr]::Zero,[IntPtr]::Zero)
    $h=[OCPTest]::FindWindow('OpenClipboardProWin32',[NullString]::Value)
    Stage 'second-quit-start'
    Cmd $h 500
    Wait-For { $p.HasExited } "second clean shutdown $arch"
    Stage 'second-quit-pass'
    $historyFile=Join-Path $env:OCP_CI_DATA_DIR "history.dat"
    $broken=[byte[]](1,2,3,4,5)
    [System.IO.File]::WriteAllBytes($historyFile,$broken)
    $p=Start-Process -FilePath $exe -PassThru
    Wait-For { [OCPTest]::FindWindow("OpenClipboardProWin32",[NullString]::Value) -ne [IntPtr]::Zero } "corrupt history launch $arch"
    $h=[OCPTest]::FindWindow("OpenClipboardProWin32",[NullString]::Value)
    Cmd $h 500
    Wait-For { $p.HasExited } "corrupt history clean exit $arch"
    if ([Convert]::ToBase64String([System.IO.File]::ReadAllBytes($historyFile)) -ne [Convert]::ToBase64String($broken)) { throw "Corrupt history overwritten $arch" }
    Stage 'complete'
    Write-Host "PASS $arch : serialization, capture, pin, edit, note restore, corrupt history protection, queue reorder/remove, 8 settings pages, appearance persistence, inline queue, notes manager, native preview"
  } finally {
    if ($p -and !$p.HasExited) { Stop-Process -Id $p.Id -Force }
  }
}
