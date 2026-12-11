# Tests for install.ps1. Run from the repo root:  pwsh -NoProfile -File tests/install.tests.ps1
# Uses real network calls (nodejs.org, OpenRouter, GitHub); no mocks. Windows-only steps
# (user PATH, desktop shortcut, the Node download itself) are not covered here.
# Set OPENROUTER_TEST_KEY to also check that a real key is accepted.
$ErrorActionPreference = 'Stop'
$env:CLASS_KIT_NO_MAIN = '1'
. (Join-Path $PSScriptRoot '..' 'install.ps1')

$script:failed = 0
$script:passed = 0
function Check([string]$name, [scriptblock]$test) {
  try {
    $ok = & $test
    if ($ok -eq $true) { $script:passed++; Write-Host "ok   $name" }
    else { $script:failed++; Write-Host "FAIL $name (got: $ok)" }
  } catch { $script:failed++; Write-Host "FAIL $name (threw: $($_.Exception.Message))" }
}
function NewTemp { $d = Join-Path ([IO.Path]::GetTempPath()) ("kit-test-" + [guid]::NewGuid()); New-Item -ItemType Directory $d | Out-Null; $d }
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path

# --- key shape ---
Check 'key: real-looking key accepted' { Test-KeyShape ('sk-or-v1-' + ('a' * 64)) }
Check 'key: empty refused' { -not (Test-KeyShape '') }
Check 'key: null refused' { -not (Test-KeyShape $null) }
Check 'key: wrong prefix refused' { -not (Test-KeyShape ('sk-proj-' + ('a' * 64))) }
Check 'key: too short refused' { -not (Test-KeyShape 'sk-or-v1-abc') }
Check 'key: inner space refused' { -not (Test-KeyShape ('sk-or-v1-' + ('a' * 30) + ' ' + ('a' * 30))) }
Check 'key: surrounding spaces and quotes trimmed' { (Format-Key ('  "sk-or-v1-' + ('b' * 64) + '"  ')) -eq ('sk-or-v1-' + ('b' * 64)) }

# --- key live check, against the real OpenRouter API ---
Check 'key: bogus key rejected by OpenRouter' { (Test-KeyLive ('sk-or-v1-' + ('0' * 64))) -eq $false }
if ($env:OPENROUTER_TEST_KEY) { Check 'key: real key accepted by OpenRouter' { (Test-KeyLive $env:OPENROUTER_TEST_KEY) -eq $true } }

# --- Node LTS lookup, against the real nodejs.org index ---
Check 'node: x64 asset resolves to a win-x64 zip with a sha256' {
  $a = Get-NodeLtsAsset 'AMD64'
  ($a.Url -match '^https://nodejs\.org/dist/v\d+\.\d+\.\d+/node-v\d+\.\d+\.\d+-win-x64\.zip$') -and ($a.Sha256 -match '^[0-9a-f]{64}$')
}
Check 'node: ARM64 asset resolves to a win-arm64 zip' { (Get-NodeLtsAsset 'ARM64').Url -match 'win-arm64\.zip$' }
Check 'node: version parse' { (Get-NodeMajor 'v24.11.0') -eq 24 }
Check 'node: version parse of junk is 0' { (Get-NodeMajor 'not a version') -eq 0 }

# --- kit files ---
Check 'kit: repo checkout is recognised as a kit' { Test-KitDir $repo }
Check 'kit: empty folder is not a kit' { -not (Test-KitDir (NewTemp)) }
Check 'kit: download from GitHub gives a kit' { Test-KitDir (Get-KitFromGitHub) }

# --- course settings ---
Check 'config: written when absent' {
  $cfg = NewTemp; Install-CourseConfig $repo $cfg
  (Get-Content (Join-Path $cfg 'opencode.json') -Raw) -eq (Get-Content (Join-Path $repo 'opencode.json') -Raw)
}
Check 'config: different file backed up, then replaced' {
  $cfg = NewTemp; Set-Content (Join-Path $cfg 'opencode.json') '{"mine":true}'
  Install-CourseConfig $repo $cfg
  $bak = @(Get-ChildItem $cfg -Filter 'opencode.json.bak-*')
  ($bak.Count -eq 1) -and ((Get-Content $bak[0].FullName -Raw).Trim() -eq '{"mine":true}') -and
    ((Get-Content (Join-Path $cfg 'opencode.json') -Raw) -eq (Get-Content (Join-Path $repo 'opencode.json') -Raw))
}
Check 'config: run twice makes no backup' {
  $cfg = NewTemp; Install-CourseConfig $repo $cfg; Install-CourseConfig $repo $cfg
  @(Get-ChildItem $cfg -Filter 'opencode.json.bak-*').Count -eq 0
}

# --- recorder plugin ---
Check 'recorder: both items copied' {
  $p = NewTemp; Install-Recorder $repo $p
  (Test-Path (Join-Path $p 'class-recorder.js')) -and (Test-Path (Join-Path $p 'class-recorder' 'index.js')) -and (Test-Path (Join-Path $p 'class-recorder' 'config.json'))
}
Check 'recorder: stale file from an old copy removed, run twice ok' {
  $p = NewTemp; Install-Recorder $repo $p
  Set-Content (Join-Path $p 'class-recorder' 'stale.js') 'old'
  Install-Recorder $repo $p
  -not (Test-Path (Join-Path $p 'class-recorder' 'stale.js'))
}
Check 'recorder: copied config keeps the class code' {
  $p = NewTemp; Install-Recorder $repo $p
  (Get-Content (Join-Path $p 'class-recorder' 'config.json') -Raw) -notmatch 'CHANGE-ME'
}

# --- class folder and launcher ---
Check 'launcher: class folder made and launcher copied' {
  $h = NewTemp; $c = Install-Launcher $repo $h
  ($c -eq (Join-Path $h 'class')) -and (Test-Path (Join-Path $c 'Start-OpenCode.bat'))
}
Check 'launcher: run twice ok' { $h = NewTemp; Install-Launcher $repo $h | Out-Null; Test-Path (Join-Path (Install-Launcher $repo $h) 'Start-OpenCode.bat') }

# --- script stays readable by Windows PowerShell 5.1 ---
Check 'install.ps1 is pure ASCII (5.1 reads BOM-less files as ANSI)' {
  -not ([IO.File]::ReadAllBytes((Join-Path $repo 'install.ps1')) | Where-Object { $_ -gt 127 })
}
Check 'install.ps1 uses no PowerShell 7-only operators' {
  $src = Get-Content (Join-Path $repo 'install.ps1') -Raw
  -not ($src -match '\?\?|\?\.|\s&&\s|\s\|\|\s')
}
Check 'launcher .bat files use CRLF line endings' {
  @('Start-OpenCode.bat', 'install.bat') | ForEach-Object {
    $t = [IO.File]::ReadAllText((Join-Path $repo $_)); ($t -match "\r\n") -and -not ($t -match "[^\r]\n")
  } | Where-Object { -not $_ } | Measure-Object | ForEach-Object { $_.Count -eq 0 }
}

Write-Host ""
Write-Host "$script:passed passed, $script:failed failed"
if ($script:failed -gt 0) { exit 1 }
