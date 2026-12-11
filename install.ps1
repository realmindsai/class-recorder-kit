# install.ps1 - sets up OpenCode for the Purpose-Driven Development class on Windows.
#
# Two ways to run it:
#   1. Unzip the kit and double-click install.bat (it runs this file).
#   2. Paste into PowerShell:
#        irm https://raw.githubusercontent.com/realmindsai/class-recorder-kit/main/install.ps1 | iex
#      (with no kit folder next to it, it downloads the kit from GitHub).
#
# What it does, each step safe to run again:
#   Node.js      kept if 20 or newer; otherwise a private copy goes in %LOCALAPPDATA%\Programs\class-node
#                (no admin rights needed, checked against nodejs.org's SHA-256 list)
#   OpenCode     npm install -g opencode-ai@1.18.31 into %APPDATA%\npm
#   AI key       asked for (hidden), checked with OpenRouter, saved as the user variable OPENROUTER_API_KEY
#   Settings     the kit's opencode.json to %USERPROFILE%\.config\opencode\ (an old different one is kept as .bak-<time>)
#   Recorder     class-recorder.js and class-recorder\ to %USERPROFILE%\.config\opencode\plugins\
#   Name         git config --global user.name, when git is installed
#   Class folder %USERPROFILE%\class with Start-OpenCode.bat, plus a desktop shortcut to it
#
# Must stay pure ASCII and Windows PowerShell 5.1 syntax: 5.1 reads a BOM-less file as ANSI.
# tests/install.tests.ps1 dot-sources this file with CLASS_KIT_NO_MAIN=1 to test the functions.

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'   # the 5.1 progress bar makes downloads many times slower

$OpenCodeVersion = '1.18.31'
$KitZipUrl = 'https://github.com/realmindsai/class-recorder-kit/archive/refs/heads/main.zip'
$MinNodeMajor = 20

function Say([string]$text) { Write-Host $text }
function Step([string]$text) { Write-Host ''; Write-Host "== $text" -ForegroundColor Cyan }
function Good([string]$text) { Write-Host "   OK  $text" -ForegroundColor Green }
function Warn([string]$text) { Write-Host "   !!  $text" -ForegroundColor Yellow }

function Use-Tls12 {
  try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }
}

# ---------- AI key ----------

function Format-Key($key) {
  if ($null -eq $key) { return '' }
  return ([string]$key).Trim().Trim('"', "'").Trim()
}

function Test-KeyShape($key) {
  if ([string]::IsNullOrEmpty($key)) { return $false }
  return [bool]($key -cmatch '^sk-or-v1-[A-Za-z0-9]{20,}$')
}

# $true: OpenRouter accepts the key. $false: it refuses it. $null: could not ask (offline, blocked).
function Test-KeyLive([string]$key) {
  Use-Tls12
  try {
    Invoke-RestMethod -Uri 'https://openrouter.ai/api/v1/key' -Headers @{ Authorization = "Bearer $key" } -UseBasicParsing -TimeoutSec 20 | Out-Null
    return $true
  } catch {
    $status = $null
    if ($_.Exception.Response) { $status = [int]$_.Exception.Response.StatusCode }
    if ($status -eq 401 -or $status -eq 403) { return $false }
    return $null
  }
}

function Read-Key {
  while ($true) {
    $secure = Read-Host -AsSecureString '   Paste your key (it stays hidden) and press Enter'
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
    try { $key = Format-Key ([Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
    if (-not (Test-KeyShape $key)) { Warn 'That does not look like a key. It starts with sk-or-v1- . Copy it again from the class bot''s Discord message.'; continue }
    $live = Test-KeyLive $key
    if ($live -eq $false) { Warn 'OpenRouter says this key is not valid. Copy it again, or DM the class bot: new key'; continue }
    if ($null -eq $live) { Warn 'Could not reach OpenRouter to check the key. Saving it anyway.' }
    return $key
  }
}

function Set-StudentKey {
  Step 'Your AI key'
  $existing = [Environment]::GetEnvironmentVariable('OPENROUTER_API_KEY', 'User')
  if ($existing -and (Test-KeyShape $existing)) {
    $ans = Read-Host '   A key is already saved. Keep it? (Y/n)'
    if ($ans -notmatch '^[nN]') { $env:OPENROUTER_API_KEY = $existing; Good 'Kept your saved key.'; return }
  }
  Say '   No key yet? Join a team on the class Discord, then DM the class bot the word: key'
  Say '   Treat your key like a password:'
  Say '   never post it in a channel and never paste it into the OpenCode chat.'
  $key = Read-Key
  [Environment]::SetEnvironmentVariable('OPENROUTER_API_KEY', $key, 'User')
  $env:OPENROUTER_API_KEY = $key
  Good 'Key saved.'
}

# ---------- PATH ----------

function Add-UserPath([string]$dir) {
  $user = [Environment]::GetEnvironmentVariable('Path', 'User')
  if ($null -eq $user) { $user = '' }
  $parts = @($user -split ';' | Where-Object { $_ -ne '' })
  if ($parts -notcontains $dir) { [Environment]::SetEnvironmentVariable('Path', (($parts + $dir) -join ';'), 'User') }
  if (@($env:Path -split ';') -notcontains $dir) { $env:Path = "$dir;$env:Path" }
}

# ---------- Node.js ----------

function Get-NodeMajor([string]$version) {
  if ($version -match '^v?(\d+)\.') { return [int]$Matches[1] }
  return 0
}

# The newest LTS zip for this CPU, with its SHA-256 from nodejs.org's SHASUMS256.txt.
function Get-NodeLtsAsset([string]$arch) {
  Use-Tls12
  $plat = 'win-x64'
  if ($arch -eq 'ARM64') { $plat = 'win-arm64' }
  $index = Invoke-RestMethod -Uri 'https://nodejs.org/dist/index.json' -UseBasicParsing -TimeoutSec 60
  $rel = $index | Where-Object { $_.lts -and ($_.files -contains "$plat-zip") } | Select-Object -First 1
  if (-not $rel) { throw "nodejs.org lists no LTS zip for $plat" }
  $name = "node-$($rel.version)-$plat.zip"
  $base = "https://nodejs.org/dist/$($rel.version)"
  $sums = (Invoke-WebRequest -Uri "$base/SHASUMS256.txt" -UseBasicParsing -TimeoutSec 60).Content
  $line = ($sums -split "`n") | Where-Object { $_ -match "\s$([regex]::Escape($name))\s*$" } | Select-Object -First 1
  if (-not $line) { throw "SHASUMS256.txt has no line for $name" }
  return [pscustomobject]@{ Version = $rel.version; Name = $name; Url = "$base/$name"; Sha256 = ($line.Trim() -split '\s+')[0].ToLower() }
}

function Install-Node {
  Step 'Node.js'
  $node = Get-Command node -ErrorAction SilentlyContinue
  if ($node) {
    $v = (& node --version) 2>$null
    if ((Get-NodeMajor $v) -ge $MinNodeMajor) { Good "Node.js $v is already installed."; return }
    Warn "Node.js $v is too old. Installing a private copy of the current LTS for the class."
  }
  $target = Join-Path $env:LOCALAPPDATA 'Programs\class-node'
  if (Test-Path (Join-Path $target 'node.exe')) {
    Add-UserPath $target
    Good 'Using the class copy of Node.js installed earlier.'
    return
  }
  $asset = Get-NodeLtsAsset $env:PROCESSOR_ARCHITECTURE
  Say "   Downloading Node.js $($asset.Version) (about 35 MB)..."
  $zip = Join-Path $env:TEMP $asset.Name
  Invoke-WebRequest -Uri $asset.Url -OutFile $zip -UseBasicParsing -TimeoutSec 900
  $hash = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower()
  if ($hash -ne $asset.Sha256) { Remove-Item $zip -Force; throw 'The Node.js download is damaged (checksum mismatch). Run the installer again.' }
  $unpack = Join-Path $env:TEMP ('class-node-' + [guid]::NewGuid())
  Expand-Archive -Path $zip -DestinationPath $unpack -Force
  if (Test-Path $target) { Remove-Item $target -Recurse -Force }
  New-Item -ItemType Directory -Force (Split-Path $target) | Out-Null
  Move-Item (Join-Path $unpack ([IO.Path]::GetFileNameWithoutExtension($asset.Name))) $target
  Remove-Item $zip, $unpack -Recurse -Force -ErrorAction SilentlyContinue
  Add-UserPath $target
  Good "Node.js $($asset.Version) installed in $target"
}

# ---------- OpenCode ----------

function Install-OpenCode {
  Step "OpenCode $OpenCodeVersion"
  $prefix = Join-Path $env:APPDATA 'npm'
  New-Item -ItemType Directory -Force $prefix | Out-Null
  Add-UserPath $prefix
  $current = $null
  if (Get-Command opencode -ErrorAction SilentlyContinue) { $current = ((& opencode --version) 2>$null | Select-Object -First 1) }
  if ($current -and $current.Trim() -eq $OpenCodeVersion) { Good "OpenCode $OpenCodeVersion is already installed."; return }
  # npm.cmd, not npm: the .ps1 shim is what PowerShell's script policy blocks.
  $npm = (Get-Command npm.cmd -ErrorAction Stop).Source
  Say '   Installing (about a minute)...'
  & $npm install -g "opencode-ai@$OpenCodeVersion" --prefix $prefix --no-fund --no-audit --loglevel=error
  if ($LASTEXITCODE -ne 0) { throw "npm could not install OpenCode (exit $LASTEXITCODE). Check your internet connection and run the installer again." }
  Good "OpenCode $OpenCodeVersion installed."
}

# ---------- kit files ----------

function Test-KitDir($dir) {
  if ([string]::IsNullOrEmpty($dir)) { return $false }
  foreach ($f in @('class-recorder.js', 'opencode.json', 'Start-OpenCode.bat')) {
    if (-not (Test-Path (Join-Path $dir $f))) { return $false }
  }
  return (Test-Path (Join-Path (Join-Path $dir 'class-recorder') 'index.js'))
}

function Get-KitFromGitHub {
  Use-Tls12
  $tmp = Join-Path ([IO.Path]::GetTempPath()) ('class-kit-' + [guid]::NewGuid())
  New-Item -ItemType Directory $tmp | Out-Null
  $zip = Join-Path $tmp 'kit.zip'
  Invoke-WebRequest -Uri $KitZipUrl -OutFile $zip -UseBasicParsing -TimeoutSec 300
  Expand-Archive -Path $zip -DestinationPath $tmp -Force
  $dir = Get-ChildItem $tmp -Directory | Select-Object -First 1
  if (-not $dir -or -not (Test-KitDir $dir.FullName)) { throw 'The kit downloaded from GitHub is incomplete.' }
  return $dir.FullName
}

function Install-CourseConfig([string]$kit, [string]$configDir) {
  New-Item -ItemType Directory -Force $configDir | Out-Null
  $src = Join-Path $kit 'opencode.json'
  $dst = Join-Path $configDir 'opencode.json'
  if (Test-Path $dst) {
    if ((Get-FileHash $dst).Hash -eq (Get-FileHash $src).Hash) { return }
    Copy-Item $dst ($dst + '.bak-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
  }
  Copy-Item $src $dst -Force
}

function Install-Recorder([string]$kit, [string]$pluginsDir) {
  New-Item -ItemType Directory -Force $pluginsDir | Out-Null
  $folder = Join-Path $pluginsDir 'class-recorder'
  if (Test-Path $folder) { Remove-Item $folder -Recurse -Force }   # no stale files from an older kit
  Copy-Item (Join-Path $kit 'class-recorder') $folder -Recurse
  Copy-Item (Join-Path $kit 'class-recorder.js') (Join-Path $pluginsDir 'class-recorder.js') -Force
}

# Returns the class folder.
function Install-Launcher([string]$kit, [string]$homeDir) {
  $class = Join-Path $homeDir 'class'
  New-Item -ItemType Directory -Force $class | Out-Null
  Copy-Item (Join-Path $kit 'Start-OpenCode.bat') (Join-Path $class 'Start-OpenCode.bat') -Force
  return $class
}

function New-DesktopShortcut([string]$target) {
  $desktop = [Environment]::GetFolderPath('Desktop')
  $shell = New-Object -ComObject WScript.Shell
  $lnk = $shell.CreateShortcut((Join-Path $desktop 'OpenCode (class).lnk'))
  $lnk.TargetPath = $target
  $lnk.WorkingDirectory = (Split-Path $target)
  $lnk.Save()
}

# ---------- name ----------

function Set-StudentName {
  Step 'Your name'
  if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    Warn 'Git is not installed, so Dennis will see your Windows user name.'
    Warn 'To show your real name: install Git from https://git-scm.com, then run the installer again.'
    return
  }
  $current = ((& git config --global user.name) 2>$null)
  if ($current) { $ans = Read-Host "   Dennis will see you as '$current'. Press Enter to keep it, or type your real name" }
  else { $ans = Read-Host '   Type your real name, the way you want Dennis to see it' }
  if ($ans -and $ans.Trim()) { & git config --global user.name $ans.Trim(); $current = $ans.Trim() }
  if ($current) { Good "Dennis will see you as '$current'." } else { Warn 'No name set. Dennis will see your Windows user name.' }
}

# ---------- main ----------

function Invoke-ClassInstall {
  Say ''
  Say 'Setting up OpenCode for the Purpose-Driven Development class.'
  Say 'This takes a few minutes. You can run it again at any time; it fixes what is missing.'

  Step 'The class kit'
  $kit = $null
  if ($PSScriptRoot -and (Test-KitDir $PSScriptRoot)) { $kit = $PSScriptRoot; Good "Using the kit in $kit" }
  else { Say '   Downloading the kit from GitHub...'; $kit = Get-KitFromGitHub; Good 'Kit downloaded.' }

  Install-Node
  Install-OpenCode
  Set-StudentKey

  Step 'Class settings and class recorder'
  $configDir = Join-Path (Join-Path $env:USERPROFILE '.config') 'opencode'
  Install-CourseConfig $kit $configDir
  Good "Settings in $configDir\opencode.json"
  Say '   The class recorder shows Dennis what you do in OpenCode while you work, so Dennis can'
  Say '   message you on Discord with help in the moment. Details: NOTICE.md in the kit.'
  Install-Recorder $kit (Join-Path $configDir 'plugins')
  Good 'Class recorder installed.'

  Set-StudentName

  Step 'Class folder'
  $class = Install-Launcher $kit $env:USERPROFILE
  $launcher = Join-Path $class 'Start-OpenCode.bat'
  try { New-DesktopShortcut $launcher; Good 'Desktop shortcut: OpenCode (class)' } catch { Warn "No desktop shortcut ($($_.Exception.Message))." }
  Good "Class folder: $class"

  Say ''
  Write-Host 'All done.' -ForegroundColor Green
  Say 'Start OpenCode with the "OpenCode (class)" shortcut on your desktop, then type: hello'
  Say "OpenCode works on the files in your class folder, $class. Keep your work there."
  $ans = Read-Host 'Start OpenCode now? (Y/n)'
  if ($ans -notmatch '^[nN]') { Start-Process -FilePath $launcher -WorkingDirectory $class }
}

if ($env:CLASS_KIT_NO_MAIN -ne '1') {
  try { Invoke-ClassInstall }
  catch {
    Write-Host ''
    Write-Host "Setup stopped: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host 'Take a screenshot of this window and send it to Dennis on Discord. Never send your key.'
  }
}
