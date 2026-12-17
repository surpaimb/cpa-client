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
  if ($LegalSource) {
    node scripts\windows\notices.cjs $LegalSource "$dir\THIRD-PARTY.txt"
    if ($LASTEXITCODE) {throw "Notice collection failed"}
  } else {
    # Reuse the exact inventory distributed with v0.2.2 for its pinned inputs.
    $pins = @{
      "Cargo.lock" = "7b7a057e936c3929f382bd62be0094cafb0445e19a446dcc3b3612bece13e6f1"
      "pnpm-lock.yaml" = "b842eff0d882db2f5ac228185461009c2155187c35b3fc454b12dd7a80644e91"
      "package.json" = "af97605da2f318557c5f1fa22bc306e44ef70f15bc93da426173e36d84e22195"
      "third_party/cc-switch/LICENSE" = "d7205ca3df388956995a2f1bb31c03c10a408e619e4f9588bdbd6b243bec3b1f"
      "scripts/windows/THIRD-PARTY.txt" = "688a727351bcb584ec0738176b49523ceb0502f06dd3d75039600629e77d2541"
    }
    foreach ($file in $pins.Keys) {
      if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $pins[$file]) {
        throw "Changed $file. Specify -LegalSource with updated, reviewed notices."
      }
    }
    Copy-Item -LiteralPath "scripts\windows\THIRD-PARTY.txt" -Destination "$dir\THIRD-PARTY.txt"
  }
  if ($NoticesOnly) {return}
  $target=if($env:CARGO_TARGET_DIR){$env:CARGO_TARGET_DIR}else{"target"}
  Copy-Item "$target\release\cpa-cloud-employee-config.exe" "$dir\CPA.exe"
  Copy-Item "$target\release\WebView2Loader.dll" $dir
  Copy-Item "src-tauri\icons\icon.ico" $dir
  Copy-Item "$PSScriptRoot\README.txt" $dir
  Copy-Item "$PSScriptRoot\installer.nsi" $dir
  & $Makensis /V2 /INPUTCHARSET UTF8 "$dir\installer.nsi"
  if($LASTEXITCODE){throw "Packaging failed"}
  Get-FileHash "$dir\CPA-0.2.2-windows-x64-setup.exe" -Algorithm SHA256|Select-Object -ExpandProperty Hash
} finally {Pop-Location}
