# For disposable runners only. Refuse to overwrite any existing installation.
param([Parameter(Mandatory)][string] $Installer, [Parameter(Mandatory)][string] $Version)
$ErrorActionPreference = 'Stop'
$dir = Join-Path $env:LOCALAPPDATA 'Programs\Aishui CPA'
$exe = Join-Path $dir 'CPA.exe'
if ((Test-Path $dir) -or (Get-Process CPA -ErrorAction SilentlyContinue)) {
  throw 'Expected a clean runner'
}
$env:CODEX_HOME = (New-Item -ItemType Directory -Path (Join-Path $env:TEMP ("cpa-test-" + [guid]::NewGuid()))).FullName
$p = Start-Process -FilePath (Resolve-Path $Installer).Path -ArgumentList '/S' -Wait -PassThru
if ($p.ExitCode -ne 0) { throw "Installation failed ($($p.ExitCode))" }
if (!(Test-Path "$dir\WebView2Loader.dll") -or !(Test-Path $exe)) { throw 'Incomplete installation' }
$reg = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\AishuiCPA'
if ($reg.DisplayVersion -ne $Version) { throw 'Unexpected installed version' }
$state = & $exe --status | ConvertFrom-Json
if ($LASTEXITCODE -or $null -eq $state -or $state.configured -or $state.detected -isnot [bool]) {
  throw 'Invalid isolated startup status'
}
$p = Start-Process -FilePath $exe -WorkingDirectory $dir -PassThru
try {
  $deadline = [DateTime]::UtcNow.AddSeconds(80)
  do {
    Start-Sleep -Milliseconds 500
    $p.Refresh()
    if ($p.HasExited) { throw "Early exit ($($p.ExitCode))" }
    # React acknowledges the initial native status response by changing the title.
    if ($p.MainWindowHandle -ne 0 -and $p.MainWindowTitle -eq 'CPA' -and $p.Responding) { break }
  } while ([DateTime]::UtcNow -lt $deadline)
  Start-Sleep -Seconds 3
  $p.Refresh()
  if ($p.HasExited -or $p.MainWindowTitle -ne 'CPA' -or !$p.Responding) { throw 'WebView did not become ready' }
  if ((Test-Path "$env:CODEX_HOME\config.toml") -or (Test-Path "$env:CODEX_HOME\auth.json")) {
    throw 'Launch wrote Codex configuration'
  }
  Write-Host "Windows $Version installed; WebView, React and IPC ready. Codex detected: $($state.detected)"
  if (!$p.CloseMainWindow() -or !$p.WaitForExit(15000)) { throw 'Cannot close CPA' }
} finally {
  if (!$p.HasExited) { $p.Kill() }
}
