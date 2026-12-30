Set-StrictMode -Version Latest
$script:PinkoriStartMarker = "# >>> PINKORI SHIELD MANAGED BLOCK >>>"
$script:PinkoriEndMarker = "# <<< PINKORI SHIELD MANAGED BLOCK <<<"

function Get-PinkoriDomains {
 [CmdletBinding()] param([Parameter(Mandatory)][string]$Path)
 if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "Не найден файл конфигурации: $Path" }
 $domains = [System.Collections.Generic.List[string]]::new()
 $seen = @{}
 foreach ($line in @(Get-Content -LiteralPath $Path -ErrorAction Stop)) {
  $value = $line.Trim().ToLowerInvariant()
  if (-not $value -or $value.StartsWith("#")) { continue }
  if ($value -match '[\s/#:*?]' -or $value.Length -gt 253 -or $value -notmatch '^(?=.{1,253}$)([a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$') { throw "Некорректное доменное имя: $value" }
  if ($seen.ContainsKey($value)) { throw "Повтор домена: $value" }
  $seen[$value] = $true
  $domains.Add($value)
 }
 if ($domains.Count -eq 0) { throw "Список доменов пуст." }
 return $domains.ToArray()
}

function Get-PinkoriManagedBlock {
 [CmdletBinding()] param([Parameter(Mandatory)][string]$HostsPath)
 if (-not (Test-Path -LiteralPath $HostsPath -PathType Leaf)) { throw "Не найден файл hosts: $HostsPath" }
 $lines = [System.IO.File]::ReadAllLines($HostsPath)
 $starts = @(); $ends = @()
 for ($i=0; $i -lt $lines.Length; $i++) {
  if ($lines[$i] -ceq $script:PinkoriStartMarker) { $starts += $i }
  if ($lines[$i] -ceq $script:PinkoriEndMarker) { $ends += $i }
 }
 if ($starts.Count -eq 0 -and $ends.Count -eq 0) { return [pscustomobject]@{Lines=$lines;Start=-1;End=-1;Exists=$false} }
 if ($starts.Count -ne 1 -or $ends.Count -ne 1 -or $ends[0] -le ($starts[0]+1)) { throw "Блок Pinkori Shield повреждён или продублирован. Файл не изменён." }
 return [pscustomobject]@{Lines=$lines;Start=$starts[0];End=$ends[0];Exists=$true}
}

function Get-PinkoriBlockState {
 [CmdletBinding()] param([Parameter(Mandatory)][string]$HostsPath,[Parameter(Mandatory)][string[]]$Domains)
 $block=Get-PinkoriManagedBlock -HostsPath $HostsPath
 if (-not $block.Exists) { return $false }
 $inside=@($block.Lines[($block.Start+1)..($block.End-1)])
 foreach ($domain in $Domains) {
  if ($inside -cnotcontains "0.0.0.0 $domain" -or $inside -cnotcontains ":: $domain") { return $false }
 }
 return $true
}

function Save-PinkoriBackup {
 [CmdletBinding()] param([Parameter(Mandatory)][string]$HostsPath,[Parameter(Mandatory)][string]$DataDirectory)
 if (-not (Test-Path -LiteralPath $DataDirectory)) { New-Item -ItemType Directory -Path $DataDirectory -Force -ErrorAction Stop | Out-Null }
 $stamp=Get-Date -Format "yyyyMMdd-HHmmss-fff"
 $backup=Join-Path $DataDirectory "hosts.$stamp.bak"
 Copy-Item -LiteralPath $HostsPath -Destination $backup -ErrorAction Stop
 return $backup
}

function Write-PinkoriHostsAtomic {
 [CmdletBinding()] param([Parameter(Mandatory)][string]$HostsPath,[Parameter(Mandatory)][string[]]$Lines)
 $directory=Split-Path -Parent $HostsPath
 $tempPath=Join-Path $directory (".pinkori-hosts-"+[guid]::NewGuid().ToString("N")+".tmp")
 $encoding=[System.Text.UTF8Encoding]::new($false)
 try {
  [System.IO.File]::WriteAllLines($tempPath,$Lines,$encoding)
  if (Test-Path -LiteralPath $HostsPath) { [System.IO.File]::Replace($tempPath,$HostsPath,$null) }
  else { [System.IO.File]::Move($tempPath,$HostsPath) }
 } finally {
  if (Test-Path -LiteralPath $tempPath) { Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue }
 }
}

function Enable-PinkoriBlock {
 [CmdletBinding(SupportsShouldProcess)] param([Parameter(Mandatory)][string]$HostsPath,[Parameter(Mandatory)][string[]]$Domains,[Parameter(Mandatory)][string]$DataDirectory)
 $block=Get-PinkoriManagedBlock -HostsPath $HostsPath
 if (Get-PinkoriBlockState -HostsPath $HostsPath -Domains $Domains) { return "Блокировка уже включена: $($Domains.Count) доменов." }
 if (-not $PSCmdlet.ShouldProcess($HostsPath,"Обновить локальный блок доменов Pinkori")) { return "Изменение отменено (WhatIf)." }
 $null=Save-PinkoriBackup -HostsPath $HostsPath -DataDirectory $DataDirectory
 $output=[System.Collections.Generic.List[string]]::new()
 if ($block.Exists) { for ($i=0;$i -lt $block.Start;$i++) {$output.Add($block.Lines[$i])} }
 else { foreach($line in $block.Lines){$output.Add($line)}; if($output.Count -gt 0 -and $output[$output.Count-1] -ne ""){$output.Add("")}; $output.Add($script:PinkoriStartMarker) }
 foreach($domain in $Domains){$output.Add("0.0.0.0 $domain");$output.Add(":: $domain")}
 $output.Add($script:PinkoriEndMarker)
 if($block.Exists){for($i=$block.End+1;$i -lt $block.Lines.Length;$i++){$output.Add($block.Lines[$i])}}
 Write-PinkoriHostsAtomic -HostsPath $HostsPath -Lines $output.ToArray()
 return "Блокировка обновлена: $($Domains.Count) доменов (IPv4 и IPv6). Резервная копия сохранена."
}

function Disable-PinkoriBlock {
 [CmdletBinding(SupportsShouldProcess)] param([Parameter(Mandatory)][string]$HostsPath)
 $block=Get-PinkoriManagedBlock -HostsPath $HostsPath
 if(-not $block.Exists){return "Блокировка уже выключена."}
 if(-not $PSCmdlet.ShouldProcess($HostsPath,"Удалить только управляемый блок Pinkori Shield")){return "Изменение отменено (WhatIf)."}
 $output=[System.Collections.Generic.List[string]]::new()
 for($i=0;$i -lt $block.Lines.Length;$i++){if($i -lt $block.Start -or $i -gt $block.End){$output.Add($block.Lines[$i])}}
 Write-PinkoriHostsAtomic -HostsPath $HostsPath -Lines $output.ToArray()
 return "Блокировка снята. Остальные записи hosts сохранены."
}

function Test-PinkoriBlock {
 [CmdletBinding()] param([Parameter(Mandatory)][string[]]$Domains)
 $results=[System.Collections.Generic.List[string]]::new();$blocked=0
 foreach($domain in $Domains){
  try {
   $addresses=@([System.Net.Dns]::GetHostAddresses($domain)|ForEach-Object{$_.IPAddressToString})
   $valid=($addresses.Count -gt 0) -and (@($addresses|Where-Object{$_ -notin @("0.0.0.0","::")}).Count -eq 0)
   if($valid){$blocked++;$results.Add("[OK] $domain -> $($addresses -join ', ')")}
   else{$shown=if($addresses.Count){$addresses -join ", "}else{"нет ответа DNS"};$results.Add("[НЕ ПОДТВЕРЖДЕНО] $domain -> $shown")}
  } catch {$results.Add("[ОШИБКА DNS] $domain -> $($_.Exception.Message)")}
 }
 $results.Add("");$results.Add("Результат: $blocked/$($Domains.Count) доменов возвращают локальные адреса.")
 $results.Add("Проверяется системный DNS; VPN, прокси и DNS-over-HTTPS могут обходить hosts.")
 return $results -join [Environment]::NewLine
}
Export-ModuleMember -Function Get-PinkoriDomains,Get-PinkoriManagedBlock,Get-PinkoriBlockState,Save-PinkoriBackup,Write-PinkoriHostsAtomic,Enable-PinkoriBlock,Disable-PinkoriBlock,Test-PinkoriBlock
