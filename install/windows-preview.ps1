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
        if ($remaining.Count -eq 0) { break }
        Start-Sleep -Milliseconds 250
    } while ((Get-Date) -lt $deadline)
    $remaining = @(Get-Process -Name 'OpenClipboardPro*' -ErrorAction SilentlyContinue)
    foreach ($process in $remaining) {
        try { Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue } catch { }
    }
    $killDeadline = (Get-Date).AddSeconds(10)
    do {
        $stillRunning = @(Get-Process -Name 'OpenClipboardPro*' -ErrorAction SilentlyContinue)
        if ($stillRunning.Count -eq 0) { break }
        Start-Sleep -Milliseconds 250
    } while ((Get-Date) -lt $killDeadline)
    if (@(Get-Process -Name 'OpenClipboardPro*' -ErrorAction SilentlyContinue).Count -gt 0) {
        throw 'Open Clipboard Pro could not be closed for the update.'
    }
    Start-Sleep -Milliseconds 400
}

function Wait-FileUnlocked {
    param([string]$Path, [int]$TimeoutSeconds = 15)
    if (-not (Test-Path -LiteralPath $Path)) { return }
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    while ($true) {
        try {
            $stream = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
            $stream.Close()
            $stream.Dispose()
            return
        } catch {
            if ((Get-Date) -ge $deadline) {
                throw "Target file is still locked: $Path"
            }
            Start-Sleep -Milliseconds 300
        }
    }
}

Stop-RunningClipboardPro

$repo = 'trisanghy/open-clipboard-pro'
$branch = 'windows-preview-builds'
$fresh = [int64]((Get-Date).ToUniversalTime() - [datetime]'1970-01-01').TotalSeconds
$headers = @{ 'Cache-Control' = 'no-cache'; 'User-Agent' = 'OpenClipboardPro-Preview-Installer' }
$ref = $branch
try {
    $apiHeaders = @{ 'Accept' = 'application/vnd.github+json'; 'Cache-Control' = 'no-cache'; 'User-Agent' = 'OpenClipboardPro-Preview-Installer' }
    $commitInfo = Invoke-RestMethod -UseBasicParsing -Headers $apiHeaders -Uri "https://api.github.com/repos/$repo/commits/${branch}?fresh=$fresh"
    if ($commitInfo -and $commitInfo.sha -match '^[a-f0-9]{40}$') {
        $ref = $commitInfo.sha
    }
} catch { }
$baseUrl = "https://raw.githubusercontent.com/$repo/$ref/windows"

$arch = if ([Environment]::Is64BitOperatingSystem) { 'x86_64' } else { 'i686' }
$name = "OpenClipboardPro-$arch.exe"

try {
    $sumsResponse = Invoke-WebRequest -UseBasicParsing -Headers $headers -Uri "$baseUrl/SHA256SUMS.txt?fresh=$fresh"
    $sumsText = $sumsResponse.Content
    if ($sumsText -is [byte[]]) {
        $sumsText = [System.Text.Encoding]::UTF8.GetString($sumsText)
    }
} catch {
    throw 'Could not download preview SHA256SUMS.txt from GitHub.'
}

$expectedHash = $null
foreach ($line in ($sumsText -split "`r?`n")) {
    $trimmed = $line.Trim()
    if (-not $trimmed) { continue }
    if ($trimmed -match '^([a-fA-F0-9]{64})\s+\*?(.+)$') {
        $fileHash = $Matches[1].ToLowerInvariant()
        $fileName = $Matches[2].Trim()
        if ($fileName -eq $name) {
            $expectedHash = $fileHash
            break
        }
    }
}
if (-not $expectedHash) {
    throw "Checksum entry not found for $name in preview SHA256SUMS.txt."
}

$dir = Join-Path $env:LOCALAPPDATA 'Programs\OpenClipboardPro'
New-Item -ItemType Directory -Path $dir -Force | Out-Null
$tmp = Join-Path $dir ('.install-' + [Guid]::NewGuid().ToString('N') + '.exe')
$bak = Join-Path $dir ('.backup-' + [Guid]::NewGuid().ToString('N') + '.exe')
$dest = Join-Path $dir 'OpenClipboardPro.exe'

try {
    Invoke-WebRequest -UseBasicParsing -Headers $headers -Uri "$baseUrl/${name}?fresh=$fresh" -OutFile $tmp
    $actualHash = (Get-FileHash -LiteralPath $tmp -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actualHash -ne $expectedHash) {
        throw "Checksum mismatch for $name (expected $expectedHash, got $actualHash)."
    }
    Unblock-File -LiteralPath $tmp -ErrorAction SilentlyContinue

    Stop-RunningClipboardPro
    Wait-FileUnlocked -Path $dest -TimeoutSeconds 15

    if (Test-Path -LiteralPath $dest) {
        [System.IO.File]::Replace($tmp, $dest, $bak)
    } else {
        [System.IO.File]::Move($tmp, $dest)
    }

    $ws = New-Object -ComObject WScript.Shell
    $menu = [Environment]::GetFolderPath('Programs')
    $link = $ws.CreateShortcut((Join-Path $menu 'Open Clipboard Pro.lnk'))
    $link.TargetPath = $dest
    $link.WorkingDirectory = $dir
    $link.IconLocation = "$dest,0"
    $link.Save()

    $legacyMenuLink = Join-Path $menu 'Open Clipboard Pro\Open Clipboard Pro.lnk'
    if (Test-Path -LiteralPath $legacyMenuLink) {
        $lml = $ws.CreateShortcut($legacyMenuLink)
        if (-not $lml.TargetPath -or $lml.TargetPath -match 'OpenClipboardPro[^\\]*\.exe$') {
            $lml.TargetPath = $dest
            $lml.WorkingDirectory = $dir
            $lml.IconLocation = "$dest,0"
            $lml.Save()
        }
    }

    $desktop = [Environment]::GetFolderPath('DesktopDirectory')
    if ($desktop -and (Test-Path -LiteralPath $desktop)) {
        $linkPath = Join-Path $desktop 'Open Clipboard Pro.lnk'
        $desktopLink = $ws.CreateShortcut($linkPath)
        if ((Test-Path -LiteralPath $linkPath) -and $desktopLink.TargetPath -and $desktopLink.TargetPath -ne $dest -and $desktopLink.TargetPath -notmatch 'OpenClipboardPro[^\\]*\.exe$') {
            Write-Warning 'Existing desktop shortcut preserved.'
        } else {
            $desktopLink.TargetPath = $dest
            $desktopLink.WorkingDirectory = $dir
            $desktopLink.IconLocation = "$dest,0"
            $desktopLink.Save()
        }
    }

    # Keep Start-at-login synchronized and remove stale legacy NSIS copy.
    try {
        $runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
        $runVal = (Get-ItemProperty -Path $runKey -Name 'OpenClipboardPro' -ErrorAction SilentlyContinue).OpenClipboardPro
        if ($runVal -and $runVal -match 'OpenClipboardPro[^\\"]*\.exe') {
            Set-ItemProperty -Path $runKey -Name 'OpenClipboardPro' -Value "`"$dest`" --background"
        }
    } catch { }

    $legacyDest = Join-Path $env:LOCALAPPDATA 'Open Clipboard Pro\OpenClipboardPro.exe'
    if (Test-Path -LiteralPath $legacyDest) {
        try {
            Wait-FileUnlocked -Path $legacyDest -TimeoutSeconds 5
            Remove-Item -LiteralPath $legacyDest -Force -ErrorAction SilentlyContinue
        } catch { }
    }

    # Refresh Windows Explorer icon cache so updated app icons appear immediately.
    try {
        $sig = '[DllImport("shell32.dll")] public static extern void SHChangeNotify(int wEventId, uint uFlags, IntPtr dwItem1, IntPtr dwItem2);'
        $shell32 = Add-Type -MemberDefinition $sig -Name 'OCPShell32Preview' -Namespace 'Win32' -PassThru -ErrorAction SilentlyContinue
        if ($shell32) { $shell32::SHChangeNotify(0x08000000, 0, [IntPtr]::Zero, [IntPtr]::Zero) }
        $ie4 = Join-Path $env:SystemRoot 'System32\ie4uinit.exe'
        if (Test-Path -LiteralPath $ie4) { Start-Process -FilePath $ie4 -ArgumentList '-show' -WindowStyle Hidden -ErrorAction SilentlyContinue }
    } catch { }

    # Permit only this executable on LocalSubnet (Private + Public Wi-Fi profiles). Windows may show UAC.
    try {
        $ruleName = 'OpenClipboardPro-LAN-In-TCP'
        $rule = Get-NetFirewallRule -Name $ruleName -ErrorAction SilentlyContinue
        $filter = if ($rule) { $rule | Get-NetFirewallApplicationFilter -ErrorAction SilentlyContinue }
        if (-not $rule -or $filter.Program -ne $dest -or $rule.Enabled -ne 'True') {
            $quotedDest = "'" + $dest.Replace("'", "''") + "'"
            $firewallScript = @"
`$ErrorActionPreference='Stop'
`$name='OpenClipboardPro-LAN-In-TCP'
`$program=$quotedDest
foreach(`$old in @('OpenClipboardPro-Private-In-TCP','OpenClipboardPro-LAN-In-TCP')){
 `$existing=Get-NetFirewallRule -Name `$old -ErrorAction SilentlyContinue
 if(`$existing){Remove-NetFirewallRule -Name `$old}
}
New-NetFirewallRule -Name `$name -DisplayName 'Open Clipboard Pro (LAN)' -Direction Inbound -Action Allow -Profile Private,Public -RemoteAddress LocalSubnet -Protocol TCP -Program `$program | Out-Null
"@
            $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($firewallScript))
            $permission = Start-Process powershell.exe -Verb RunAs -ArgumentList @('-NoProfile', '-NonInteractive', '-EncodedCommand', $encoded) -Wait -PassThru
            if ($permission.ExitCode -ne 0) { Write-Warning 'LAN firewall permission was not granted.' }
        }
    } catch {
        Write-Warning 'LAN firewall permission was not granted. Local QR sharing may require firewall approval.'
    }

    Start-Process $dest
    Write-Host "Installed Windows Preview ($arch, $ref): $dest"
} finally {
    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
    if (Test-Path -LiteralPath $bak) { Remove-Item -LiteralPath $bak -Force -ErrorAction SilentlyContinue }
}
