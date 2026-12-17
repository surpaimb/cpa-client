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
$start = [Diagnostics.ProcessStartInfo]::new()
$start.FileName = $exe
$start.WorkingDirectory = $dir
$start.UseShellExecute = $false
$start.Arguments = '--test-launch'
$start.RedirectStandardOutput = $true
$start.RedirectStandardError = $true
$p = [Diagnostics.Process]::Start($start)
$stdout = $p.StandardOutput.ReadToEndAsync()
$stderr = $p.StandardError.ReadToEndAsync()
try {
  $finished = $p.WaitForExit(90000)
  if (!$finished) {
    $p.Refresh()
    Write-Host "Launch timeout in session $($p.SessionId), handle $($p.MainWindowHandle), responding $($p.Responding)"
    $p.Kill()
    $p.WaitForExit()
  }
  if (!$stdout.Wait(10000)) { throw 'No startup report' }
  $report = $stdout.Result
  Write-Host $report
  if (!$finished -or $p.ExitCode -ne 0 -or
      $report -notmatch '(?s)CPA_NATIVE_READY.*CPA_STATUS_READY.*CPA_REACT_READY.*CPA_WINDOW_VISIBLE') {
    if ($stderr.Wait(2000)) { Write-Host $stderr.Result }
    throw 'The installed app did not render, acknowledge status and close normally'
  }
  if ((Test-Path "$env:CODEX_HOME\config.toml") -or (Test-Path "$env:CODEX_HOME\auth.json")) {
    throw 'Launch wrote Codex configuration'
  }
  Write-Host "Windows $Version installed; WebView, React and IPC ready. Codex detected: $($state.detected)"
} finally {
  if (!$p.HasExited) { $p.Kill() }
  $p.Dispose()
}
