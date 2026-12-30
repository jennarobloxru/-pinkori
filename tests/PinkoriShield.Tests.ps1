BeforeAll {
 $module=Join-Path $PSScriptRoot "..\app\PinkoriShield.Core.psm1"
 Import-Module $module -Force
 $script:testRoot=Join-Path ([IO.Path]::GetTempPath()) ("PinkoriShieldTests-"+[guid]::NewGuid().ToString("N"))
 New-Item -ItemType Directory -Path $script:testRoot -Force | Out-Null
 $script:hosts=Join-Path $script:testRoot "hosts"
 $script:config=Join-Path $script:testRoot "domains.txt"
 $script:data=Join-Path $script:testRoot "backups"
}
AfterAll { if(Test-Path $script:testRoot){Remove-Item $script:testRoot -Recurse -Force} }

Describe "Configuration validation" {
 It "normalizes valid domains" {
  @("# comment","Example.COM","second.example.org") | Set-Content $script:config
  $result=@(Get-PinkoriDomains -Path $script:config)
  $result.Count | Should -Be 2
  $result | Should -Contain "example.com"
 }
 It "rejects wildcard and path-like names" {
  "*.example.com" | Set-Content $script:config
  {Get-PinkoriDomains -Path $script:config} | Should -Throw
 }
 It "rejects duplicate names" {
  @("example.com","example.com") | Set-Content $script:config
  {Get-PinkoriDomains -Path $script:config} | Should -Throw
 }
 It "rejects empty configuration" {
  "# comment only" | Set-Content $script:config
  {Get-PinkoriDomains -Path $script:config} | Should -Throw
 }
}

Describe "Hosts file operations" {
 BeforeEach { @("127.0.0.1 localhost","# custom entry") | Set-Content -Encoding utf8 $script:hosts }
 It "adds IPv4 and IPv6 entries and preserves unrelated lines" {
  $result=Enable-PinkoriBlock -HostsPath $script:hosts -Domains @("one.example.com","two.example.com") -DataDirectory $script:data
  $result | Should -Match "2 доменов"
  $lines=[IO.File]::ReadAllLines($script:hosts)
  $lines | Should -Contain "127.0.0.1 localhost"
  $lines | Should -Contain "0.0.0.0 one.example.com"
  $lines | Should -Contain ":: two.example.com"
  (Get-PinkoriBlockState -HostsPath $script:hosts -Domains @("one.example.com","two.example.com")) | Should -BeTrue
 }
 It "is idempotent" {
  Enable-PinkoriBlock -HostsPath $script:hosts -Domains @("one.example.com") -DataDirectory $script:data | Out-Null
  Enable-PinkoriBlock -HostsPath $script:hosts -Domains @("one.example.com") -DataDirectory $script:data | Out-Null
  $lines=[IO.File]::ReadAllLines($script:hosts)
  @($lines | Where-Object {$_ -eq "# >>> PINKORI SHIELD MANAGED BLOCK >>>"}).Count | Should -Be 1
 }
 It "updates the existing block when domains change" {
  Enable-PinkoriBlock -HostsPath $script:hosts -Domains @("one.example.com") -DataDirectory $script:data | Out-Null
  Enable-PinkoriBlock -HostsPath $script:hosts -Domains @("two.example.com") -DataDirectory $script:data | Out-Null
  $lines=[IO.File]::ReadAllLines($script:hosts)
  $lines | Should -Contain "0.0.0.0 two.example.com"
  $lines | Should -Not -Contain "0.0.0.0 one.example.com"
 }
 It "refuses damaged markers without changing the file" {
  @("# >>> PINKORI SHIELD MANAGED BLOCK >>>","127.0.0.1 test") | Set-Content $script:hosts
  $before=[IO.File]::ReadAllText($script:hosts)
  {Enable-PinkoriBlock -HostsPath $script:hosts -Domains @("one.example.com") -DataDirectory $script:data} | Should -Throw
  [IO.File]::ReadAllText($script:hosts) | Should -Be $before
 }
 It "removes only its managed block" {
  Enable-PinkoriBlock -HostsPath $script:hosts -Domains @("one.example.com") -DataDirectory $script:data | Out-Null
  Disable-PinkoriBlock -HostsPath $script:hosts | Out-Null
  [IO.File]::ReadAllLines($script:hosts) | Should -Contain "127.0.0.1 localhost"
  [IO.File]::ReadAllText($script:hosts) | Should -Not -Match "PINKORI SHIELD"
 }
 It "creates a backup before changes" {
  Enable-PinkoriBlock -HostsPath $script:hosts -Domains @("one.example.com") -DataDirectory $script:data | Out-Null
  @(Get-ChildItem $script:data -Filter "*.bak").Count | Should -BeGreaterThan 0
 }
 It "supports WhatIf without changing hosts" {
  $before=[IO.File]::ReadAllText($script:hosts)
  Enable-PinkoriBlock -HostsPath $script:hosts -Domains @("one.example.com") -DataDirectory $script:data -WhatIf | Out-Null
  [IO.File]::ReadAllText($script:hosts) | Should -Be $before
 }
}
