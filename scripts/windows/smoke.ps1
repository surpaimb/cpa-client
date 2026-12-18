# For disposable runners only. Refuse to overwrite any existing installation.
param([Parameter(Mandatory)][string] $Installer, [Parameter(Mandatory)][string] $Version)
$ErrorActionPreference = 'Stop'
$dir = Join-Path $env:LOCALAPPDATA 'Programs\Aishui CPA'
$exe = Join-Path $dir 'CPA.exe'
$schemePath = 'HKCU:\Software\Classes\cpaclient'
if ((Test-Path $schemePath) -or (Test-Path $dir) -or (Get-Process CPA -ErrorAction SilentlyContinue)) {
  throw 'Expected a clean runner'
}
$env:CODEX_HOME = (New-Item -ItemType Directory -Path (Join-Path $env:TEMP ("cpa-test-" + [guid]::NewGuid()))).FullName
$env:CLAUDE_CONFIG_DIR = Join-Path $env:CODEX_HOME ".claude"
$p = Start-Process -FilePath (Resolve-Path $Installer).Path -ArgumentList '/S' -Wait -PassThru
if ($p.ExitCode -ne 0) { throw "Installation failed ($($p.ExitCode))" }
if (!(Test-Path "$dir\WebView2Loader.dll") -or !(Test-Path $exe)) { throw 'Incomplete installation' }
$reg = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\AishuiCPA'
if ($reg.DisplayVersion -ne $Version) { throw 'Unexpected installed version' }
function Test-SetupRegistration {
  $command = (Get-Item "$schemePath\shell\open\command").GetValue('')
  if ($command -ne ('"' + $exe + '" --setup "%1"') -or
      $null -eq (Get-Item $schemePath).GetValue('URL Protocol')) {
    throw 'Unexpected CPA setup link registration'
  }
}
Test-SetupRegistration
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
  if ((Test-Path "$env:CODEX_HOME\config.toml") -or (Test-Path "$env:CODEX_HOME\auth.json") -or (Test-Path "$env:CLAUDE_CONFIG_DIR\settings.json")) {
    throw 'Launch wrote Codex configuration'
  }
  Write-Host "Windows $Version installed; WebView, React and IPC ready. Codex detected: $($state.detected)"
} finally {
  if (!$p.HasExited) { $p.Kill() }
  $p.Dispose()
}

# Use the real silent upgrade path and check that NSIS restarts the installed copy.
$setup = Start-Process -FilePath (Resolve-Path $Installer).Path -ArgumentList '/S','/CPAUPDATE' -PassThru
if (!$setup.WaitForExit(60000) -or $setup.ExitCode -ne 0) { throw 'Silent upgrade failed' }
Start-Sleep -Seconds 5
$app = @(Get-Process CPA -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exe })
if ($app.Count -ne 1 -or $app[0].HasExited -or (Test-Path "$dir\CPA.previous")) {
  throw 'Upgrade did not restart the installed CPA'
}
$app[0].Kill()
Test-SetupRegistration
Write-Host 'Silent upgrade and restart passed'
