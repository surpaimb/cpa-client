param(
  [string] $Makensis = "$env:LOCALAPPDATA\electron-builder\Cache\nsis\nsis-3.0.4.1\makensis.exe",
  [string] $LegalSource = "",
  [string] $Output = "$PSScriptRoot\..\..\target\windows-package",
  [switch] $NoticesOnly
)
$ErrorActionPreference = 'Stop'
Push-Location "$PSScriptRoot\..\.."
try {
  $dir=(New-Item -ItemType Directory -Force $Output).FullName
  $version = (Get-Content -LiteralPath "src-tauri/tauri.conf.json" -Raw | ConvertFrom-Json).version
  if ($version -notmatch '^[0-9]+\.[0-9]+\.[0-9]+$') {throw "Invalid CPA version"}
  if ($LegalSource) {
    node scripts\windows\notices.cjs $LegalSource "$dir\THIRD-PARTY.txt"
    if ($LASTEXITCODE) {throw "Notice collection failed"}
  } else {
    node scripts\windows\notice-inputs.cjs
    if ($LASTEXITCODE) {throw "Notice validation failed"}
    Copy-Item -LiteralPath "scripts\windows\THIRD-PARTY.txt" -Destination "$dir\THIRD-PARTY.txt"
  }
  function Set-CpaHeading([string]$Path) {
    $content = [IO.File]::ReadAllText($Path)
    $heading = $content -replace '^CPA [0-9.]+ ', "CPA $version "
    [IO.File]::WriteAllText($Path, $heading, [Text.UTF8Encoding]::new($true))
  }
  Set-CpaHeading "$dir\THIRD-PARTY.txt"
  if ($NoticesOnly) {return}
  $target=if($env:CARGO_TARGET_DIR){$env:CARGO_TARGET_DIR}else{"target"}
  Copy-Item "$target\release\cpa-cloud-employee-config.exe" "$dir\CPA.exe"
  Copy-Item "$target\release\WebView2Loader.dll" $dir
  Copy-Item "src-tauri\icons\icon.ico" $dir
  Copy-Item "$PSScriptRoot\README.txt" $dir
  Copy-Item "$PSScriptRoot\installer.nsi" $dir
  Set-CpaHeading "$dir\README.txt"
  & $Makensis /V2 /INPUTCHARSET UTF8 "/DCPA_VERSION=$version" "$dir\installer.nsi"
  if($LASTEXITCODE){throw "Packaging failed"}
  Get-FileHash "$dir\CPA-$version-windows-x64-setup.exe" -Algorithm SHA256|Select-Object -ExpandProperty Hash
} finally {Pop-Location}
