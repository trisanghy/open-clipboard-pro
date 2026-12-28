$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
function Stop-RunningClipboardPro {
    $running = @(Get-Process -Name 'OpenClipboardPro*' -ErrorAction SilentlyContinue)
    foreach ($process in $running) {
        if (-not $process.HasExited) {
            try { [void]$process.CloseMainWindow() } catch { }
        }
    }
    $deadline = (Get-Date).AddSeconds(15)
    do {
        $remaining = @(Get-Process -Name 'OpenClipboardPro*' -ErrorAction SilentlyContinue)
        if ($remaining.Count -eq 0) { return }
        Start-Sleep -Milliseconds 250
    } while ((Get-Date) -lt $deadline)
    foreach ($process in $remaining) {
        try { Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue } catch { }
    }
    Start-Sleep -Milliseconds 500
    if (@(Get-Process -Name 'OpenClipboardPro*' -ErrorAction SilentlyContinue).Count -gt 0) {
        throw 'Open Clipboard Pro could not be closed for the update.'
    }
}
Stop-RunningClipboardPro
$repo='trisanghy/open-clipboard-pro'
$fresh=[int64]((Get-Date).ToUniversalTime() - [datetime]'1970-01-01').TotalSeconds
$headers=@{'Accept'='application/vnd.github+json';'Cache-Control'='no-cache';'User-Agent'='OpenClipboardPro-Installer'}
try { $r=Invoke-RestMethod -UseBasicParsing -Headers $headers -Uri "https://api.github.com/repos/$repo/releases/latest?fresh=$fresh" } catch { throw 'No official stable release available or GitHub unreachable.' }
if ($r.draft -or $r.prerelease -or $r.tag_name -notmatch '^v?\d+\.\d+\.\d+$') { throw 'No stable release available.' }
$arch=if([Environment]::Is64BitOperatingSystem){'x86_64'}else{'i686'}
$name="OpenClipboardPro-$arch.exe"
$a=@($r.assets | Where-Object { $_.name -eq $name })
if($a.Count -ne 1 -or $a[0].digest -notmatch '^sha256:[a-f0-9]{64}$' -or $a[0].browser_download_url -notlike 'https://github.com/trisanghy/open-clipboard-pro/releases/download/*'){throw 'Verified release asset unavailable.'}
$dir=Join-Path $env:LOCALAPPDATA 'Programs\OpenClipboardPro'
New-Item -ItemType Directory -Path $dir -Force | Out-Null
$tmp=Join-Path $dir ('.install-'+[Guid]::NewGuid().ToString('N')+'.exe')
$bak=Join-Path $dir ('.backup-'+[Guid]::NewGuid().ToString('N')+'.exe')
$dest=Join-Path $dir 'OpenClipboardPro.exe'
try {
 Invoke-WebRequest -UseBasicParsing -Uri $a[0].browser_download_url -OutFile $tmp
 if((Get-FileHash $tmp -Algorithm SHA256).Hash.ToLowerInvariant() -ne $a[0].digest.Substring(7)){throw 'Checksum mismatch'}
 Unblock-File -LiteralPath $tmp -ErrorAction SilentlyContinue
 if(Test-Path -LiteralPath $dest){[System.IO.File]::Replace($tmp,$dest,$bak)}else{[System.IO.File]::Move($tmp,$dest)}
 $ws=New-Object -ComObject WScript.Shell
 $menu=[Environment]::GetFolderPath('Programs')
 $link=$ws.CreateShortcut((Join-Path $menu 'Open Clipboard Pro.lnk'))
 $link.TargetPath=$dest; $link.WorkingDirectory=$dir; $link.IconLocation="$dest,0"; $link.Save()
 $legacyMenuLink=Join-Path $menu 'Open Clipboard Pro\Open Clipboard Pro.lnk'
 if(Test-Path -LiteralPath $legacyMenuLink){
  $lml=$ws.CreateShortcut($legacyMenuLink)
  if(-not $lml.TargetPath -or $lml.TargetPath -match 'OpenClipboardPro[^\\]*\.exe$'){
   $lml.TargetPath=$dest; $lml.WorkingDirectory=$dir; $lml.IconLocation="$dest,0"; $lml.Save()
  }
 }
 $desktop=[Environment]::GetFolderPath('DesktopDirectory')
 if($desktop -and (Test-Path -LiteralPath $desktop)){
  $linkPath=Join-Path $desktop 'Open Clipboard Pro.lnk'
  $desktopLink=$ws.CreateShortcut($linkPath)
  if((Test-Path -LiteralPath $linkPath) -and $desktopLink.TargetPath -and $desktopLink.TargetPath -ne $dest -and $desktopLink.TargetPath -notmatch 'OpenClipboardPro[^\\]*\.exe$'){
   Write-Warning 'Existing desktop shortcut preserved.'
  } else {
   $desktopLink.TargetPath=$dest; $desktopLink.WorkingDirectory=$dir; $desktopLink.IconLocation="$dest,0"; $desktopLink.Save()
  }
 }
 # Keep Start-at-login and any legacy NSIS install location synchronized to the updated binary.
 try {
  $runKey='HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
  $runVal=(Get-ItemProperty -Path $runKey -Name 'OpenClipboardPro' -ErrorAction SilentlyContinue).OpenClipboardPro
  if($runVal -and $runVal -match 'OpenClipboardPro[^\\"]*\.exe'){
   Set-ItemProperty -Path $runKey -Name 'OpenClipboardPro' -Value "`"$dest`" --background"
  }
 } catch { }
 $legacyDest=Join-Path $env:LOCALAPPDATA 'Open Clipboard Pro\OpenClipboardPro.exe'
 if(Test-Path -LiteralPath $legacyDest){
  try { Copy-Item -LiteralPath $dest -Destination $legacyDest -Force } catch { }
 }
 # Permit only this executable on the Private network profile. Windows may show UAC.
 try {
  $ruleName='OpenClipboardPro-Private-In-TCP'
  $rule=Get-NetFirewallRule -Name $ruleName -ErrorAction SilentlyContinue
  $filter=if($rule){$rule | Get-NetFirewallApplicationFilter -ErrorAction SilentlyContinue}
  if(-not $rule -or $filter.Program -ne $dest -or $rule.Enabled -ne 'True' -or $rule.Profile -ne 'Private'){
   $quotedDest="'"+$dest.Replace("'","''")+"'"
   $firewallScript=@"
`$ErrorActionPreference='Stop'
`$name='OpenClipboardPro-Private-In-TCP'
`$program=$quotedDest
`$existing=Get-NetFirewallRule -Name `$name -ErrorAction SilentlyContinue
if(`$existing){Remove-NetFirewallRule -Name `$name}
New-NetFirewallRule -Name `$name -DisplayName 'Open Clipboard Pro (Private LAN)' -Direction Inbound -Action Allow -Profile Private -Protocol TCP -Program `$program | Out-Null
"@
   $encoded=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($firewallScript))
   $permission=Start-Process powershell.exe -Verb RunAs -ArgumentList @('-NoProfile','-NonInteractive','-EncodedCommand',$encoded) -Wait -PassThru
   if($permission.ExitCode -ne 0){Write-Warning 'Private LAN firewall permission was not granted.'}
  }
 } catch { Write-Warning 'Private LAN firewall permission was not granted. LAN sharing may require firewall approval.' }
 Start-Process $dest
 Write-Host "Installed $($r.tag_name): $dest"
} finally {
 if(Test-Path -LiteralPath $tmp){Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue}
 if(Test-Path -LiteralPath $bak){Remove-Item -LiteralPath $bak -Force -ErrorAction SilentlyContinue}
}
