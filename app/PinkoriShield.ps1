# Pinkori Shield - local Windows hosts-file blocker
# Only modifies the clearly marked section it owns. Does not contact or affect remote servers.
$ErrorActionPreference = "Stop"
$configPath = Join-Path (Split-Path -Parent $PSScriptRoot) "config\domains.txt"
if (-not (Test-Path -LiteralPath $configPath)) { throw "Не найден список доменов: $configPath" }
$domains = @(
    Get-Content -LiteralPath $configPath | ForEach-Object { $_.Trim() } |
    Where-Object { $_ -and -not $_.StartsWith("#") } |
    Sort-Object -Unique
)
if ($domains.Count -eq 0) { throw "Список доменов пуст. Блокировка не запущена." }
foreach ($domain in $domains) {
    if ($domain -notmatch '^(?=.{1,253}$)([a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\.)+[a-zA-Z]{2,63}
$startMarker = "# >>> PINKORI SHIELD MANAGED BLOCK >>>"
$endMarker   = "# <<< PINKORI SHIELD MANAGED BLOCK <<<"
$hostsPath = Join-Path $env:SystemRoot "System32\drivers\etc\hosts"
$dataDir = Join-Path $env:ProgramData "PinkoriShield"
$backupPath = Join-Path $dataDir "hosts.before-pinkori-shield.bak"

# Request administrator rights because Windows protects the hosts file.
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
$isAdmin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    $argList = '-NoProfile -ExecutionPolicy Bypass -File "' + $PSCommandPath + '"'
    Start-Process -FilePath "powershell.exe" -ArgumentList $argList -Verb RunAs
    exit
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

function Read-HostsLines {
    if (-not (Test-Path -LiteralPath $hostsPath)) { throw "Не найден файл hosts: $hostsPath" }
    return [System.IO.File]::ReadAllLines($hostsPath)
}
function Write-HostsLines([string[]]$lines) {
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllLines($hostsPath, $lines, $utf8)
    try { & ipconfig.exe /flushdns | Out-Null } catch {}
}
function Get-ManagedBlock {
    $lines = @(Read-HostsLines)
    $starts = @()
    $ends = @()
    for ($i = 0; $i -lt $lines.Length; $i++) {
        if ($lines[$i] -eq $startMarker) { $starts += $i }
        if ($lines[$i] -eq $endMarker) { $ends += $i }
    }
    if ($starts.Count -eq 0 -and $ends.Count -eq 0) {
        return [pscustomobject]@{ Lines=$lines; Start=-1; End=-1; Exists=$false }
    }
    if ($starts.Count -ne 1 -or $ends.Count -ne 1 -or $ends[0] -le ($starts[0] + 1)) {
        throw "Границы блока Pinkori Shield повреждены или дублируются. Файл hosts не изменён."
    }
    return [pscustomobject]@{ Lines=$lines; Start=$starts[0]; End=$ends[0]; Exists=$true }
}
function Get-BlockState {
    $block = Get-ManagedBlock
    if (-not $block.Exists) { return $false }
    $inside = @($block.Lines[($block.Start + 1)..($block.End - 1)])
    foreach ($domain in $domains) {
        if ($inside -notcontains "0.0.0.0 $domain" -or $inside -notcontains ":: $domain") { return $false }
    }
    return $true
}
function Enable-PinkoriBlock {
    $block = Get-ManagedBlock
    if (Get-BlockState) { return "Блокировка уже включена: проверены все $($domains.Count) доменов." }

    if (-not (Test-Path -LiteralPath $dataDir)) {
        New-Item -ItemType Directory -Path $dataDir -Force | Out-Null
    }
    if (-not (Test-Path -LiteralPath $backupPath)) {
        Copy-Item -LiteralPath $hostsPath -Destination $backupPath
    } else {
        $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
        Copy-Item -LiteralPath $hostsPath -Destination (Join-Path $dataDir "hosts.snapshot-$stamp.bak")
    }

    $newLines = New-Object System.Collections.Generic.List[string]
    if ($block.Exists) {
        for ($i = 0; $i -lt $block.Start; $i++) { $newLines.Add($block.Lines[$i]) }
    } else {
        foreach ($line in $block.Lines) { $newLines.Add($line) }
        if ($newLines.Count -gt 0 -and $newLines[$newLines.Count - 1] -ne "") { $newLines.Add("") }
        $newLines.Add($startMarker)
    }
    foreach ($domain in $domains) {
        $newLines.Add("0.0.0.0 $domain")
        $newLines.Add(":: $domain")
    }
    $newLines.Add($endMarker)
    if ($block.Exists) {
        for ($i = $block.End + 1; $i -lt $block.Lines.Length; $i++) { $newLines.Add($block.Lines[$i]) }
    }
    Write-HostsLines $newLines.ToArray()
    return "Блокировка обновлена: $($domains.Count) доменов, IPv4 и IPv6."
}
function Disable-PinkoriBlock {
    $block = Get-ManagedBlock
    if (-not $block.Exists) { return "Блокировка уже выключена." }
    $newLines = New-Object System.Collections.Generic.List[string]
    for ($i = 0; $i -lt $block.Lines.Length; $i++) {
        if ($i -lt $block.Start -or $i -gt $block.End) { $newLines.Add($block.Lines[$i]) }
    }
    Write-HostsLines $newLines.ToArray()
    return "Блокировка снята. Удалён только блок Pinkori Shield; остальные записи сохранены."
}

function Test-PinkoriBlock {
    $results = New-Object System.Collections.Generic.List[string]
    $blocked = 0
    foreach ($domain in $domains) {
        try {
            $addresses = @([System.Net.Dns]::GetHostAddresses($domain) | ForEach-Object { $_.IPAddressToString })
            $safe = ($addresses.Count -gt 0) -and (@($addresses | Where-Object { $_ -notin @("0.0.0.0", "::") }).Count -eq 0)
            if ($safe) {
                $blocked++
                $results.Add("[OK] $domain -> $($addresses -join ', ')")
            } else {
                $shown = if ($addresses.Count -gt 0) { $addresses -join ', ' } else { "нет ответа DNS" }
                $results.Add("[НЕ ЗАБЛОКИРОВАН] $domain -> $shown")
            }
        } catch {
            $results.Add("[ОШИБКА] $domain -> $($_.Exception.Message)")
        }
    }
    $results.Add("")
    $results.Add("Итог: $blocked из $($domains.Count) доменов возвращают локальный адрес блокировки.")
    return ($results -join [Environment]::NewLine)
}

$form = New-Object System.Windows.Forms.Form
$form.Text = "Pinkori Shield"
$form.Size = New-Object System.Drawing.Size(610, 500)
$form.StartPosition = "CenterScreen"
$form.FormBorderStyle = "FixedDialog"
$form.MaximizeBox = $false
$form.Font = New-Object System.Drawing.Font("Segoe UI", 9)

$title = New-Object System.Windows.Forms.Label
$title.Text = "Pinkori Shield"
$title.Font = New-Object System.Drawing.Font("Segoe UI", 18, [System.Drawing.FontStyle]::Bold)
$title.Location = New-Object System.Drawing.Point(20, 15)
$title.Size = New-Object System.Drawing.Size(550, 38)
$form.Controls.Add($title)

$description = New-Object System.Windows.Forms.Label
$description.Text = "Локальная блокировка доменов на этом компьютере. Не отключает чужие серверы."
$description.Location = New-Object System.Drawing.Point(22, 58)
$description.Size = New-Object System.Drawing.Size(550, 36)
$form.Controls.Add($description)

$status = New-Object System.Windows.Forms.Label
$status.Location = New-Object System.Drawing.Point(22, 100)
$status.Size = New-Object System.Drawing.Size(550, 28)
$status.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$form.Controls.Add($status)

$enable = New-Object System.Windows.Forms.Button
$enable.Text = "Включить блокировку"
$enable.Location = New-Object System.Drawing.Point(22, 140)
$enable.Size = New-Object System.Drawing.Size(250, 42)
$form.Controls.Add($enable)

$disable = New-Object System.Windows.Forms.Button
$disable.Text = "Снять блокировку"
$disable.Location = New-Object System.Drawing.Point(292, 140)
$disable.Size = New-Object System.Drawing.Size(250, 42)
$form.Controls.Add($disable)

$check = New-Object System.Windows.Forms.Button
$check.Text = "Проверить блокировку"
$check.Location = New-Object System.Drawing.Point(22, 195)
$check.Size = New-Object System.Drawing.Size(520, 38)
$form.Controls.Add($check)

$listLabel = New-Object System.Windows.Forms.Label
$listLabel.Text = "Домены, добавляемые в локальный блок:"
$listLabel.Location = New-Object System.Drawing.Point(22, 245)
$listLabel.Size = New-Object System.Drawing.Size(550, 22)
$form.Controls.Add($listLabel)

$list = New-Object System.Windows.Forms.TextBox
$list.Multiline = $true
$list.ReadOnly = $true
$list.ScrollBars = "Vertical"
$list.Location = New-Object System.Drawing.Point(22, 270)
$list.Size = New-Object System.Drawing.Size(550, 105)
$list.Font = New-Object System.Drawing.Font("Consolas", 9)
$list.Text = $domains -join [Environment]::NewLine
$form.Controls.Add($list)

$log = New-Object System.Windows.Forms.TextBox
$log.Multiline = $true
$log.ReadOnly = $true
$log.ScrollBars = "Vertical"
$log.Location = New-Object System.Drawing.Point(22, 385)
$log.Size = New-Object System.Drawing.Size(550, 65)
$form.Controls.Add($log)

function Refresh-Status {
    try {
        if (Get-BlockState) {
            $status.Text = "Статус: блокировка включена"
            $status.ForeColor = [System.Drawing.Color]::DarkGreen
        } else {
            $status.Text = "Статус: блокировка выключена"
            $status.ForeColor = [System.Drawing.Color]::DarkRed
        }
    } catch {
        $status.Text = "Статус: не удалось проверить hosts"
        $status.ForeColor = [System.Drawing.Color]::DarkRed
        $log.Text = $_.Exception.Message
    }
}
$enable.Add_Click({
    try { $log.Text = Enable-PinkoriBlock; Refresh-Status }
    catch { [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, "Pinkori Shield", "OK", "Error") | Out-Null }
})
$disable.Add_Click({
    try { $log.Text = Disable-PinkoriBlock; Refresh-Status }
    catch { [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, "Pinkori Shield", "OK", "Error") | Out-Null }
})
$check.Add_Click({
    try { $log.Text = Test-PinkoriBlock }
    catch { [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, "Pinkori Shield", "OK", "Error") | Out-Null }
})
Refresh-Status
[void]$form.ShowDialog()
) {
        throw "Некорректное доменное имя в config/domains.txt: $domain"
    }
}
$startMarker = "# >>> PINKORI SHIELD MANAGED BLOCK >>>"
$endMarker   = "# <<< PINKORI SHIELD MANAGED BLOCK <<<"
$hostsPath = Join-Path $env:SystemRoot "System32\drivers\etc\hosts"
$dataDir = Join-Path $env:ProgramData "PinkoriShield"
$backupPath = Join-Path $dataDir "hosts.before-pinkori-shield.bak"

# Request administrator rights because Windows protects the hosts file.
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
$isAdmin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    $argList = '-NoProfile -ExecutionPolicy Bypass -File "' + $PSCommandPath + '"'
    Start-Process -FilePath "powershell.exe" -ArgumentList $argList -Verb RunAs
    exit
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

function Read-HostsLines {
    if (-not (Test-Path -LiteralPath $hostsPath)) { throw "Не найден файл hosts: $hostsPath" }
    return [System.IO.File]::ReadAllLines($hostsPath)
}
function Write-HostsLines([string[]]$lines) {
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllLines($hostsPath, $lines, $utf8)
    try { & ipconfig.exe /flushdns | Out-Null } catch {}
}
function Get-BlockState {
    $lines = Read-HostsLines
    return (($lines -contains $startMarker) -and ($lines -contains $endMarker))
}
function Enable-PinkoriBlock {
    $lines = @(Read-HostsLines)
    $hasStart = $lines -contains $startMarker
    $hasEnd = $lines -contains $endMarker
    if ($hasStart -and $hasEnd) { return "Блокировка уже включена." }
    if ($hasStart -or $hasEnd) { throw "В hosts найден неполный блок Pinkori Shield. Ничего не изменено — проверь файл hosts вручную." }

    if (-not (Test-Path -LiteralPath $dataDir)) {
        New-Item -ItemType Directory -Path $dataDir -Force | Out-Null
    }
    if (-not (Test-Path -LiteralPath $backupPath)) {
        Copy-Item -LiteralPath $hostsPath -Destination $backupPath
    }

    $newLines = New-Object System.Collections.Generic.List[string]
    foreach ($line in $lines) { $newLines.Add($line) }
    if ($newLines.Count -gt 0 -and $newLines[$newLines.Count - 1] -ne "") { $newLines.Add("") }
    $newLines.Add($startMarker)
    foreach ($domain in $domains) {
        $newLines.Add("0.0.0.0 $domain")
        $newLines.Add(":: $domain")
    }
    $newLines.Add($endMarker)
    Write-HostsLines $newLines.ToArray()
    return "Блокировка включена для $($domains.Count) доменов Pinkori."
}
function Disable-PinkoriBlock {
    $lines = @(Read-HostsLines)
    $start = [Array]::IndexOf($lines, $startMarker)
    $end = [Array]::IndexOf($lines, $endMarker)
    if ($start -lt 0 -and $end -lt 0) { return "Блокировка уже выключена." }
    if ($start -lt 0 -or $end -lt $start) { throw "Не удалось безопасно найти границы блока. Файл не изменён." }

    $newLines = New-Object System.Collections.Generic.List[string]
    for ($i = 0; $i -lt $lines.Length; $i++) {
        if ($i -lt $start -or $i -gt $end) { $newLines.Add($lines[$i]) }
    }
    Write-HostsLines $newLines.ToArray()
    return "Блокировка снята. Остальные записи hosts сохранены."
}

function Test-PinkoriBlock {
    $results = New-Object System.Collections.Generic.List[string]
    $blocked = 0
    foreach ($domain in $domains) {
        try {
            $addresses = @([System.Net.Dns]::GetHostAddresses($domain) | ForEach-Object { $_.IPAddressToString })
            $safe = ($addresses.Count -gt 0) -and (@($addresses | Where-Object { $_ -notin @("0.0.0.0", "::") }).Count -eq 0)
            if ($safe) {
                $blocked++
                $results.Add("[OK] $domain -> $($addresses -join ', ')")
            } else {
                $shown = if ($addresses.Count -gt 0) { $addresses -join ', ' } else { "нет ответа DNS" }
                $results.Add("[НЕ ЗАБЛОКИРОВАН] $domain -> $shown")
            }
        } catch {
            $results.Add("[ОШИБКА] $domain -> $($_.Exception.Message)")
        }
    }
    $results.Add("")
    $results.Add("Итог: $blocked из $($domains.Count) доменов возвращают локальный адрес блокировки.")
    return ($results -join [Environment]::NewLine)
}

$form = New-Object System.Windows.Forms.Form
$form.Text = "Pinkori Shield"
$form.Size = New-Object System.Drawing.Size(610, 500)
$form.StartPosition = "CenterScreen"
$form.FormBorderStyle = "FixedDialog"
$form.MaximizeBox = $false
$form.Font = New-Object System.Drawing.Font("Segoe UI", 9)

$title = New-Object System.Windows.Forms.Label
$title.Text = "Pinkori Shield"
$title.Font = New-Object System.Drawing.Font("Segoe UI", 18, [System.Drawing.FontStyle]::Bold)
$title.Location = New-Object System.Drawing.Point(20, 15)
$title.Size = New-Object System.Drawing.Size(550, 38)
$form.Controls.Add($title)

$description = New-Object System.Windows.Forms.Label
$description.Text = "Локальная блокировка доменов на этом компьютере. Не отключает чужие серверы."
$description.Location = New-Object System.Drawing.Point(22, 58)
$description.Size = New-Object System.Drawing.Size(550, 36)
$form.Controls.Add($description)

$status = New-Object System.Windows.Forms.Label
$status.Location = New-Object System.Drawing.Point(22, 100)
$status.Size = New-Object System.Drawing.Size(550, 28)
$status.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$form.Controls.Add($status)

$enable = New-Object System.Windows.Forms.Button
$enable.Text = "Включить блокировку"
$enable.Location = New-Object System.Drawing.Point(22, 140)
$enable.Size = New-Object System.Drawing.Size(250, 42)
$form.Controls.Add($enable)

$disable = New-Object System.Windows.Forms.Button
$disable.Text = "Снять блокировку"
$disable.Location = New-Object System.Drawing.Point(292, 140)
$disable.Size = New-Object System.Drawing.Size(250, 42)
$form.Controls.Add($disable)

$check = New-Object System.Windows.Forms.Button
$check.Text = "Проверить блокировку"
$check.Location = New-Object System.Drawing.Point(22, 195)
$check.Size = New-Object System.Drawing.Size(520, 38)
$form.Controls.Add($check)

$listLabel = New-Object System.Windows.Forms.Label
$listLabel.Text = "Домены, добавляемые в локальный блок:"
$listLabel.Location = New-Object System.Drawing.Point(22, 245)
$listLabel.Size = New-Object System.Drawing.Size(550, 22)
$form.Controls.Add($listLabel)

$list = New-Object System.Windows.Forms.TextBox
$list.Multiline = $true
$list.ReadOnly = $true
$list.ScrollBars = "Vertical"
$list.Location = New-Object System.Drawing.Point(22, 270)
$list.Size = New-Object System.Drawing.Size(550, 105)
$list.Font = New-Object System.Drawing.Font("Consolas", 9)
$list.Text = $domains -join [Environment]::NewLine
$form.Controls.Add($list)

$log = New-Object System.Windows.Forms.TextBox
$log.Multiline = $true
$log.ReadOnly = $true
$log.ScrollBars = "Vertical"
$log.Location = New-Object System.Drawing.Point(22, 385)
$log.Size = New-Object System.Drawing.Size(550, 65)
$form.Controls.Add($log)

function Refresh-Status {
    try {
        if (Get-BlockState) {
            $status.Text = "Статус: блокировка включена"
            $status.ForeColor = [System.Drawing.Color]::DarkGreen
        } else {
            $status.Text = "Статус: блокировка выключена"
            $status.ForeColor = [System.Drawing.Color]::DarkRed
        }
    } catch {
        $status.Text = "Статус: не удалось проверить hosts"
        $status.ForeColor = [System.Drawing.Color]::DarkRed
        $log.Text = $_.Exception.Message
    }
}
$enable.Add_Click({
    try { $log.Text = Enable-PinkoriBlock; Refresh-Status }
    catch { [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, "Pinkori Shield", "OK", "Error") | Out-Null }
})
$disable.Add_Click({
    try { $log.Text = Disable-PinkoriBlock; Refresh-Status }
    catch { [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, "Pinkori Shield", "OK", "Error") | Out-Null }
})
$check.Add_Click({
    try { $log.Text = Test-PinkoriBlock }
    catch { [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, "Pinkori Shield", "OK", "Error") | Out-Null }
})
Refresh-Status
[void]$form.ShowDialog()
