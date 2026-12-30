Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
$modulePath = Join-Path $PSScriptRoot "PinkoriShield.Core.psm1"
$root = Split-Path -Parent $PSScriptRoot
$configPath = Join-Path $root "config\domains.txt"
$hostsPath = Join-Path $env:SystemRoot "System32\drivers\etc\hosts"
$dataDirectory = Join-Path $env:ProgramData "PinkoriShield"

Add-Type -AssemblyName System.Windows.Forms
if (-not (Test-Path -LiteralPath $modulePath -PathType Leaf)) {
 [System.Windows.Forms.MessageBox]::Show("Не найден модуль приложения: $modulePath","Pinkori Shield","OK","Error") | Out-Null
 exit 1
}
Import-Module -Name $modulePath -Force
try { $domains = @(Get-PinkoriDomains -Path $configPath) }
catch {
 [System.Windows.Forms.MessageBox]::Show($_.Exception.Message,"Ошибка конфигурации","OK","Error") | Out-Null
 exit 1
}

$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
$principal=[Security.Principal.WindowsPrincipal]::new($identity)
if(-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
 $arguments="-NoProfile -STA -ExecutionPolicy Bypass -File `"$PSCommandPath`""
 try { Start-Process -FilePath "powershell.exe" -ArgumentList $arguments -Verb RunAs -ErrorAction Stop }
 catch { [System.Windows.Forms.MessageBox]::Show("Для изменения hosts нужны права администратора. Запуск отменён.","Pinkori Shield","OK","Warning") | Out-Null }
 exit
}

Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
$form=[System.Windows.Forms.Form]::new()
$form.Text="Pinkori Shield";$form.Size=[System.Drawing.Size]::new(650,560)
$form.StartPosition="CenterScreen";$form.FormBorderStyle="FixedDialog";$form.MaximizeBox=$false
$form.Font=[System.Drawing.Font]::new("Segoe UI",9)

$title=[System.Windows.Forms.Label]::new()
$title.Text="Pinkori Shield";$title.Font=[System.Drawing.Font]::new("Segoe UI",19,[System.Drawing.FontStyle]::Bold)
$title.Location=[System.Drawing.Point]::new(22,16);$title.Size=[System.Drawing.Size]::new(580,40);$form.Controls.Add($title)

$description=[System.Windows.Forms.Label]::new()
$description.Text="Локальная блокировка выбранных доменов на этом компьютере."
$description.Location=[System.Drawing.Point]::new(24,61);$description.Size=[System.Drawing.Size]::new(590,25);$form.Controls.Add($description)

$status=[System.Windows.Forms.Label]::new()
$status.Location=[System.Drawing.Point]::new(24,96);$status.Size=[System.Drawing.Size]::new(590,30)
$status.Font=[System.Drawing.Font]::new("Segoe UI",10,[System.Drawing.FontStyle]::Bold);$form.Controls.Add($status)

$enable=[System.Windows.Forms.Button]::new()
$enable.Text="Включить / обновить";$enable.Location=[System.Drawing.Point]::new(24,140)
$enable.Size=[System.Drawing.Size]::new(185,42);$form.Controls.Add($enable)
$disable=[System.Windows.Forms.Button]::new()
$disable.Text="Снять блокировку";$disable.Location=[System.Drawing.Point]::new(220,140)
$disable.Size=[System.Drawing.Size]::new(185,42);$form.Controls.Add($disable)
$check=[System.Windows.Forms.Button]::new()
$check.Text="Проверить DNS";$check.Location=[System.Drawing.Point]::new(416,140)
$check.Size=[System.Drawing.Size]::new(190,42);$form.Controls.Add($check)

$listLabel=[System.Windows.Forms.Label]::new()
$listLabel.Text="Домены из config/domains.txt ($($domains.Count)):"
$listLabel.Location=[System.Drawing.Point]::new(24,202);$listLabel.Size=[System.Drawing.Size]::new(580,22);$form.Controls.Add($listLabel)
$list=[System.Windows.Forms.TextBox]::new()
$list.Multiline=$true;$list.ReadOnly=$true;$list.ScrollBars="Vertical"
$list.Location=[System.Drawing.Point]::new(24,228);$list.Size=[System.Drawing.Size]::new(582,155)
$list.Font=[System.Drawing.Font]::new("Consolas",9);$list.Text=$domains -join [Environment]::NewLine;$form.Controls.Add($list)

$logLabel=[System.Windows.Forms.Label]::new()
$logLabel.Text="Журнал действий:";$logLabel.Location=[System.Drawing.Point]::new(24,397)
$logLabel.Size=[System.Drawing.Size]::new(580,22);$form.Controls.Add($logLabel)
$log=[System.Windows.Forms.TextBox]::new()
$log.Multiline=$true;$log.ReadOnly=$true;$log.ScrollBars="Vertical"
$log.Location=[System.Drawing.Point]::new(24,423);$log.Size=[System.Drawing.Size]::new(582,75);$form.Controls.Add($log)

$hint=[System.Windows.Forms.Label]::new()
$hint.Text="Работает только на этом ПК. Не отключает чужие серверы и не блокирует другие устройства."
$hint.ForeColor=[System.Drawing.Color]::DimGray;$hint.Location=[System.Drawing.Point]::new(24,510)
$hint.Size=[System.Drawing.Size]::new(590,25);$form.Controls.Add($hint)

function Update-Status {
 try {
  if(Get-PinkoriBlockState -HostsPath $hostsPath -Domains $domains){
   $status.Text="Статус: все записи конфигурации присутствуют";$status.ForeColor=[System.Drawing.Color]::DarkGreen
  } else {
   $status.Text="Статус: выключена или требует обновления";$status.ForeColor=[System.Drawing.Color]::DarkRed
  }
 } catch {$status.Text="Статус: ошибка чтения hosts";$status.ForeColor=[System.Drawing.Color]::DarkRed;$log.Text=$_.Exception.Message}
}
$enable.Add_Click({
 try {$log.Text=Enable-PinkoriBlock -HostsPath $hostsPath -Domains $domains -DataDirectory $dataDirectory;Update-Status}
 catch {[System.Windows.Forms.MessageBox]::Show($_.Exception.Message,"Не удалось включить","OK","Error")|Out-Null;Update-Status}
})
$disable.Add_Click({
 try {$log.Text=Disable-PinkoriBlock -HostsPath $hostsPath;Update-Status}
 catch {[System.Windows.Forms.MessageBox]::Show($_.Exception.Message,"Не удалось снять блокировку","OK","Error")|Out-Null;Update-Status}
})
$check.Add_Click({
 try {$log.Text=Test-PinkoriBlock -Domains $domains}
 catch {[System.Windows.Forms.MessageBox]::Show($_.Exception.Message,"Ошибка проверки","OK","Error")|Out-Null}
})
Update-Status
[void]$form.ShowDialog()
